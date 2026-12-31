//! A charge, recurrence or confirmation request the simulator keeps, its errors, and how the API
//! shows them.

use super::clock::{now, today};
use super::forms::{COB, COBV, Form};
use crate::http::Answer;

use serde_json::{Value, json};

const ERRORS: &str = "https://pix.bcb.gov.br/api/v2/error/";

/// A charge, a recurrence or a confirmation request.
pub struct Record {
    pub form: &'static Form,
    /// The last request, with the values the API fills in.
    pub request: Value,
    pub created: String,
    pub revision: u32,
    /// Each status and when it came. The last one is the current.
    pub history: Vec<(&'static str, String)>,
    /// The `encerramento` of a recurrence or recurring charge that ended.
    pub end: Value,
    /// The end-to-end id of its payment.
    pub payment: Option<String>,
}

impl Record {
    pub fn status(&self) -> &'static str {
        self.history.last().map_or("", |(status, _)| status)
    }

    pub fn set(&mut self, status: &'static str) {
        self.history.push((status, now()));
    }

    pub fn is_charge(&self) -> bool {
        self.form == &COB || self.form == &COBV
    }

    /// The record as the API shows it.
    pub fn shown(&self, id: &str, payment: Option<&Value>, recurrence: Option<&Self>) -> Value {
        let mut shown = self.request.clone();
        let own = match self.form.name {
            "rec" => "/idRec",
            "solicrec" => "/idSolicRec",
            _ => "/txid",
        };
        set(&mut shown, own, id);
        set(&mut shown, "/status", self.status());
        if self.is_charge() {
            set(&mut shown, "/calendario/criacao", self.created.as_str());
            set(&mut shown, "/revisao", self.revision);
            set(
                &mut shown,
                "/location",
                format!("simulador.invalid/qr/v2/{id}"),
            );
            if self.status() == "ATIVA" {
                set(
                    &mut shown,
                    "/pixCopiaECola",
                    format!("SIMULADOR-SEM-VALOR-{id}"),
                );
            }
            if let Some(payment) = payment {
                set(&mut shown, "/pix", json!([payment]));
            }
        } else {
            let history = self.history.iter();
            let history = history.map(|(status, at)| json!({ "status": status, "data": at }));
            set(&mut shown, "/atualizacao", history.collect::<Value>());
            if !self.end.is_null() {
                set(&mut shown, "/encerramento", self.end.clone());
            }
        }
        match self.form.name {
            "cobv" => {
                let receiver = json!({
                    "nome": "Recebedor do Simulador", "cnpj": "11222333000181",
                    "logradouro": "Rua de Teste", "cidade": "Brasília", "uf": "DF", "cep": "70000000",
                });
                set(&mut shown, "/recebedor", receiver);
            }
            "rec" => {
                let receiver =
                    json!({ "nome": "Recebedor do Simulador", "cnpj": "11222333000181" });
                set(&mut shown, "/recebedor", receiver);
            }
            "cobr" => {
                set(&mut shown, "/calendario/criacao", self.created.get(..10));
                let policy = recurrence.map(|r| text(&r.request, "/politicaRetentativa"));
                set(&mut shown, "/politicaRetentativa", policy);
            }
            _ => {}
        }
        shown
    }
}

/// The answer to bytes that are not a request.
pub fn unreadable() -> Answer {
    problem(
        400,
        "RequisicaoInvalida",
        "A requisição não é HTTP, passa de 1 MiB, vem de uma página web ou usa um Host que não é deste computador.",
    )
}

pub fn problem(status: u16, kind: &str, detail: &str) -> Answer {
    let title = if status == 404 {
        "Não encontrado."
    } else {
        "Operação inválida."
    };
    let body = json!({ "type": format!("{ERRORS}{kind}"), "title": title, "status": status, "detail": detail });
    Answer { status, body }
}

/// A 400 that names the property at fault.
pub fn violation(form: &Form, property: &str, reason: &str) -> Answer {
    let mut answer = problem(
        400,
        form.invalid,
        "A requisição não respeita o schema ou não faz sentido.",
    );
    let violation = json!([{ "razao": reason, "propriedade": property }]);
    set(&mut answer.body, "/violacoes", violation);
    answer
}

pub fn no_endpoint() -> Answer {
    problem(404, "NaoEncontrado", "O simulador não tem este endpoint.")
}

/// Puts a value at a path whose last part can be new, when what holds it is an object.
pub fn set(target: &mut Value, path: &str, value: impl Into<Value>) {
    let (parent, name) = path.rsplit_once('/').unwrap_or_default();
    let fields = target.pointer_mut(parent).and_then(Value::as_object_mut);
    _ = fields.map(|fields| fields.insert(name.to_owned(), value.into()));
}

pub fn text<'a>(value: &'a Value, path: &str) -> &'a str {
    value
        .pointer(path)
        .and_then(Value::as_str)
        .unwrap_or_default()
}

/// The body with the values the API fills in. The first date of the charge or recurrence cannot be
/// past.
pub fn checked(form: &'static Form, body: &Value) -> Result<Value, Answer> {
    let request = form.check(body).map_err(|property| {
        violation(
            form,
            &property,
            "O campo não respeita o schema, ou o simulador não o aceita.",
        )
    })?;
    for path in ["dataDeVencimento", "dataInicial"] {
        let date = text(&request, &format!("/calendario/{path}"));
        if !date.is_empty() && date.get(..10) < Some(today().as_str()) {
            let property = format!("{}.calendario.{path}", form.name);
            return Err(violation(form, &property, "A data já passou."));
        }
    }
    let expires = text(&request, "/calendario/dataExpiracaoSolicitacao");
    if !expires.is_empty() && super::clock::instant(expires) < super::clock::instant(&now()) {
        let property = format!("{}.calendario.dataExpiracaoSolicitacao", form.name);
        return Err(violation(form, &property, "A data já passou."));
    }
    Ok(request)
}
