//! What the simulator remembers, and its answer to each request. Paths, statuses and error types are
//! those of the Pix API 2.11.0; `/simulador` is ours.

use super::clock::{now, today};
use super::forms::{COB, COBR, COBV, Form, REC, REFUND, SOLICREC, merged};
use super::payments::refunds;
use super::record::{Record, checked, no_endpoint, problem, set, text, violation};
use crate::http::{Answer, Notice, Request, local, pairs};

use brasil_interface::{pix_charge, pix_key};
use serde_json::{Value, json};
use std::collections::BTreeMap;

/// The institution in the ids of the simulator.
pub const ISPB: &str = "99999999";
const ENDED: [&str; 4] = [
    "CONCLUIDA",
    "REJEITADA",
    "CANCELADA",
    "REMOVIDA_PELO_USUARIO_RECEBEDOR",
];

/// The records by id, the payments by end-to-end id, and the webhooks by path.
#[derive(Default)]
pub struct Bank {
    pub records: BTreeMap<String, Record>,
    pub payments: BTreeMap<String, Value>,
    webhooks: BTreeMap<String, Value>,
    pub notices: Vec<Notice>,
    last: u32,
}

pub type Reply = Result<Answer, Answer>;

impl Bank {
    /// The answer to a request, and the notices to send after it.
    pub fn answer(&mut self, request: &Request) -> (Answer, Vec<Notice>) {
        let path: Vec<&str> = request.path.iter().map(String::as_str).collect();
        let answer = self.route(request, &path).unwrap_or_else(|problem| problem);
        (answer, std::mem::take(&mut self.notices))
    }

    fn route(&mut self, request: &Request, path: &[&str]) -> Reply {
        let body = || {
            serde_json::from_slice::<Value>(&request.body)
                .map_err(|_| problem(400, "RequisicaoInvalida", "O corpo não é JSON."))
        };
        match (request.method.as_str(), path) {
            ("POST", ["oauth", "token"]) => Ok(Answer {
                status: 200,
                body: json!({ "access_token": "simulador", "token_type": "Bearer", "expires_in": 3600 }),
            }),
            ("PUT", ["cob", id]) => self.put_charge(&COB, id, &body()?),
            ("PUT", ["cobv", id]) => self.put_charge(&COBV, id, &body()?),
            ("PUT", ["cobr", id]) => self.create_recurring(id, &body()?),
            ("POST", ["cob"]) => {
                let id = self.txid();
                self.put_charge(&COB, &id, &body()?)
            }
            ("POST", ["cobr"]) => {
                let id = self.txid();
                self.create_recurring(&id, &body()?)
            }
            ("POST", ["rec"]) => self.create_recurrence(&body()?),
            ("POST", ["solicrec"]) => self.create_confirmation(&body()?),
            ("GET", ["pix"]) => self.list_payments(&pairs(&request.query)),
            ("GET", ["pix", id]) => Ok(Answer {
                status: 200,
                body: self.payment(id)?.clone(),
            }),
            ("PUT", ["pix", id, "devolucao", refund]) => self.refund(id, refund, &body()?),
            ("GET", ["pix", id, "devolucao", refund]) => {
                let refunds = refunds(self.payment(id)?);
                let one = refunds.iter().find(|r| text(r, "/id") == *refund);
                let missing = || problem(404, REFUND.missing, "Devolução não encontrada.");
                Ok(Answer {
                    status: 200,
                    body: one.ok_or_else(missing)?.clone(),
                })
            }
            (method, ["webhook", key]) => {
                if !pix_key::is_valid(key) {
                    let detail = "O endereço não tem uma chave Pix válida.";
                    return Err(problem(400, "WebhookOperacaoInvalida", detail));
                }
                self.webhook(method, &format!("webhook/{key}"), body)
            }
            (method, [name @ ("webhookcob" | "webhookcobv" | "webhookrec" | "webhookcobr")]) => {
                self.webhook(method, name, body)
            }
            ("POST", ["simulador", "pagar", id]) => self.pay(id),
            ("POST", ["simulador", "rec", id, "aprovar"]) => self.decide(id, true),
            ("POST", ["simulador", "rec", id, "rejeitar"]) => self.decide(id, false),
            ("GET", [name, id]) => {
                self.record(form(name)?, id)?;
                Ok(Answer {
                    status: 200,
                    body: self.shown(id),
                })
            }
            ("PATCH", [name, id]) => self.revise(form(name)?, id, &body()?),
            _ => Err(no_endpoint()),
        }
    }

    /// A number that no other id has, as 11 characters.
    pub fn next(&mut self) -> String {
        self.last += 1;
        format!("{:011}", self.last)
    }

    fn txid(&mut self) -> String {
        format!("simulador{:0>23}", self.next())
    }

    fn record(&self, form: &Form, id: &str) -> Result<&Record, Answer> {
        let record = self.records.get(id).filter(|r| r.form == form);
        record.ok_or_else(|| problem(404, form.missing, "Não há registro com este id."))
    }

    fn insert(
        &mut self,
        id: &str,
        form: &'static Form,
        request: Value,
        status: &'static str,
    ) -> Answer {
        let record = Record {
            form,
            request,
            created: now(),
            revision: 0,
            history: vec![(status, now())],
            end: Value::Null,
            payment: None,
        };
        self.records.insert(id.to_owned(), record);
        Answer {
            status: 201,
            body: self.shown(id),
        }
    }

    /// Creates a charge, or revises one that is still active.
    fn put_charge(&mut self, form: &'static Form, id: &str, body: &Value) -> Reply {
        let request = checked(form, body)?;
        if !pix_charge::is_valid_txid(id) {
            return Err(violation(
                form,
                "txid",
                "O txid tem de 26 a 35 letras e dígitos.",
            ));
        }
        let Some(record) = self.records.get_mut(id) else {
            return Ok(self.insert(id, form, request, "ATIVA"));
        };
        if record.form != form || record.status() != "ATIVA" {
            return Err(violation(form, "txid", "O txid já está em uso."));
        }
        record.request = request;
        record.revision += 1;
        Ok(Answer {
            status: 201,
            body: self.shown(id),
        })
    }

    fn create_recurring(&mut self, id: &str, body: &Value) -> Reply {
        let request = checked(&COBR, body)?;
        if !pix_charge::is_valid_txid(id) || self.records.contains_key(id) {
            return Err(violation(
                &COBR,
                "cobr.txid",
                "O txid é inválido ou já está em uso.",
            ));
        }
        self.open_recurrence(&COBR, text(&request, "/idRec"), &["CRIADA", "APROVADA"])?;
        let due = text(&request, "/calendario/dataDeVencimento");
        let same = |r: &Record| {
            r.form == &COBR
                && !["REJEITADA", "CANCELADA"].contains(&r.status())
                && text(&r.request, "/idRec") == text(&request, "/idRec")
                && text(&r.request, "/calendario/dataDeVencimento") == due
        };
        if self.records.values().any(same) {
            let reason = "A recorrência já tem uma cobrança com este vencimento.";
            return Err(violation(&COBR, "cobr.calendario.dataDeVencimento", reason));
        }
        Ok(self.insert(id, &COBR, request, "CRIADA"))
    }

    fn create_recurrence(&mut self, body: &Value) -> Reply {
        let request = checked(&REC, body)?;
        let retry = if text(&request, "/politicaRetentativa") == "NAO_PERMITE" {
            'N'
        } else {
            'R'
        };
        let id = format!("R{retry}{ISPB}{}{}", today().replace('-', ""), self.next());
        Ok(self.insert(&id, &REC, request, "CRIADA"))
    }

    fn create_confirmation(&mut self, body: &Value) -> Reply {
        let request = checked(&SOLICREC, body)?;
        let recurrence = text(&request, "/idRec");
        self.open_recurrence(&SOLICREC, recurrence, &["CRIADA"])?;
        if self.confirmation_of(recurrence).is_some() {
            let reason = "Já há uma solicitação ativa para esta recorrência.";
            return Err(violation(&SOLICREC, "solicrec.idRec", reason));
        }
        let id = format!("SC{ISPB}{}{}", today().replace('-', ""), self.next());
        Ok(self.insert(&id, &SOLICREC, request, "CRIADA"))
    }

    /// Refuses a request about a recurrence that does not exist or is past these statuses.
    fn open_recurrence(&self, form: &Form, id: &str, statuses: &[&str]) -> Result<(), Answer> {
        let record = self.records.get(id).filter(|r| r.form == &REC);
        if record.is_some_and(|r| statuses.contains(&r.status())) {
            return Ok(());
        }
        let reason = "A recorrência não existe ou o status dela não permite a operação.";
        Err(violation(form, &format!("{}.idRec", form.name), reason))
    }

    fn confirmation_of(&mut self, recurrence: &str) -> Option<&mut Record> {
        self.records.values_mut().find(|r| {
            r.form == &SOLICREC
                && r.status() == "CRIADA"
                && text(&r.request, "/idRec") == recurrence
        })
    }

    /// `PATCH`: an end status alone, or other fields of a record that did not end.
    fn revise(&mut self, form: &'static Form, id: &str, body: &Value) -> Reply {
        let record = self.record(form, id)?;
        let (status, given) = (record.status(), merged(&record.request, body));
        if ENDED.contains(&status) || status == "ACEITA" {
            let reason = "O status atual não permite a alteração.";
            return Err(violation(form, &format!("{}.status", form.name), reason));
        }
        let charge = form == &COB || form == &COBV;
        let end = if charge {
            "REMOVIDA_PELO_USUARIO_RECEBEDOR"
        } else {
            "CANCELADA"
        };
        if *body == json!({ "status": end }) {
            let by_receiver = json!({ "cancelamento": {
                "solicitante": "USUARIO_RECEBEDOR",
                "codigo": "SLCR",
                "descricao": "Cancelada pelo recebedor no simulador.",
            } });
            let why = if form == &REC || form == &COBR {
                by_receiver
            } else {
                Value::Null
            };
            self.finish(form, id, end, why);
            if form == &REC
                && let Some(confirmation) = self.confirmation_of(id)
            {
                confirmation.set("CANCELADA");
            }
            return Ok(Answer {
                status: 200,
                body: self.shown(id),
            });
        }
        if !charge && form != &REC
            || body.get("status").is_some()
            || (form == &REC && status == "APROVADA")
        {
            let reason = "O status não é aceito, ou veio com outras alterações.";
            return Err(violation(form, &format!("{}.status", form.name), reason));
        }
        if form == &REC && body.get("politicaRetentativa").is_some() {
            let reason = "A política de retentativa não pode ser alterada.";
            return Err(violation(form, "rec.politicaRetentativa", reason));
        }
        let request = checked(form, &given)?;
        self.records.entry(id.to_owned()).and_modify(|record| {
            record.request = request;
            record.revision += 1;
        });
        Ok(Answer {
            status: 200,
            body: self.shown(id),
        })
    }

    /// Sets the last status of a record and tells its webhook. The simulator cancels for the receiver.
    pub fn finish(&mut self, form: &Form, id: &str, status: &'static str, end: Value) {
        self.records.entry(id.to_owned()).and_modify(|record| {
            record.set(status);
            record.end = end;
        });
        let list = match form.name {
            "cob" => "cobs",
            "cobv" => "cobsv",
            "rec" => "recs",
            "cobr" => "cobsr",
            _ => return,
        };
        let body = json!({ list: [self.shown(id)] });
        self.tell(&format!("webhook{}", form.name), form.name, body);
    }

    /// Adds a notice when the webhook is registered. The API adds the name of the list to its address.
    pub fn tell(&mut self, webhook: &str, name: &str, body: Value) {
        if let Some(webhook) = self.webhooks.get(webhook) {
            let raw = text(webhook, "/webhookUrl");
            let (base, query) = raw.split_once('?').unwrap_or((raw, ""));
            let url = if query.is_empty() {
                format!("{}/{name}", base.trim_end_matches('/'))
            } else {
                format!("{}/{name}?{query}", base.trim_end_matches('/'))
            };
            self.notices.push(Notice { url, body });
        }
    }

    /// A record as the API shows it, with its payment or the retry policy of its recurrence.
    fn shown(&self, id: &str) -> Value {
        self.records.get(id).map_or(Value::Null, |record| {
            let payment = record.payment.as_ref().and_then(|p| self.payments.get(p));
            let recurrence = self.records.get(text(&record.request, "/idRec"));
            record.shown(id, payment, recurrence)
        })
    }

    /// `/simulador/rec/{idRec}/aprovar` or `rejeitar`: the payer answers.
    fn decide(&mut self, id: &str, approved: bool) -> Reply {
        if self.record(&REC, id)?.status() != "CRIADA" {
            return Err(violation(
                &REC,
                "rec.status",
                "A recorrência não está CRIADA.",
            ));
        }
        let (status, asked, end) = if approved {
            ("APROVADA", "ACEITA", Value::Null)
        } else {
            let end =
                json!({ "codigo": "AP13", "descricao": "Rejeitada pelo pagador no simulador." });
            ("REJEITADA", "REJEITADA", json!({ "rejeicao": end }))
        };
        if let Some(confirmation) = self.confirmation_of(id) {
            confirmation.set(asked);
        }
        self.finish(&REC, id, status, end);
        Ok(Answer {
            status: 200,
            body: self.shown(id),
        })
    }

    fn webhook(
        &mut self,
        method: &str,
        path: &str,
        body: impl Fn() -> Result<Value, Answer>,
    ) -> Reply {
        let missing = || {
            problem(
                404,
                "WebhookNaoEncontrado",
                "Não há webhook neste endereço.",
            )
        };
        match method {
            "PUT" => {
                let url = text(&body()?, "/webhookUrl").to_owned();
                if local(&url).is_none() {
                    let detail = "O simulador só avisa um endereço http:// deste computador, como http://localhost:3000.";
                    return Err(problem(400, "WebhookOperacaoInvalida", detail));
                }
                let mut webhook = json!({ "webhookUrl": url, "criacao": now() });
                if let Some((_, key)) = path.split_once('/') {
                    set(&mut webhook, "/chave", key);
                }
                self.webhooks.insert(path.to_owned(), webhook);
                Ok(Answer {
                    status: 200,
                    body: Value::Null,
                })
            }
            "GET" => Ok(Answer {
                status: 200,
                body: self.webhooks.get(path).ok_or_else(missing)?.clone(),
            }),
            "DELETE" => {
                self.webhooks.remove(path).ok_or_else(missing)?;
                Ok(Answer {
                    status: 204,
                    body: Value::Null,
                })
            }
            _ => Err(no_endpoint()),
        }
    }
}

fn form(name: &str) -> Result<&'static Form, Answer> {
    let forms = [&COB, &COBV, &REC, &SOLICREC, &COBR];
    let form = forms.into_iter().find(|form| form.name == name);
    form.ok_or_else(no_endpoint)
}
