//! The payments of the simulator, and their refunds.

use super::bank::{Bank, ISPB, Reply};
use super::clock::{instant, now};
use super::forms::{COBR, REFUND};
use super::record::{checked, problem, set, text, violation};
use crate::http::Answer;

use serde_json::{Value, json};

/// The refunds of a payment.
pub fn refunds(payment: &Value) -> &[Value] {
    let list = payment.pointer("/devolucoes").and_then(Value::as_array);
    list.map_or(&[], Vec::as_slice)
}

/// An amount in cents. The amounts here were checked before.
fn cents(value: &Value) -> u64 {
    text(value, "/valor")
        .replace('.', "")
        .parse()
        .unwrap_or_default()
}

impl Bank {
    pub fn payment(&self, id: &str) -> Result<&Value, Answer> {
        let payment = self.payments.get(id);
        payment.ok_or_else(|| problem(404, "PixNaoEncontrado", "Não há Pix com este endToEndId."))
    }

    /// `/simulador/pagar/{txid}`: the payer pays the original amount, with no fine or discount.
    pub fn pay(&mut self, id: &str) -> Reply {
        let Some(record) = self.records.get(id) else {
            return Err(problem(
                404,
                "NaoEncontrado",
                "Não há cobrança com este txid.",
            ));
        };
        let form = record.form;
        let refused = |reason| Err(violation(form, &format!("{}.status", form.name), reason));
        if record.is_charge() && record.status() != "ATIVA" {
            return refused("A cobrança não está ATIVA.");
        }
        if !record.is_charge() {
            let recurrence = self.records.get(text(&record.request, "/idRec"));
            let approved = recurrence.is_some_and(|r| r.status() == "APROVADA");
            if form != &COBR || record.status() != "CRIADA" || !approved {
                return refused(
                    "A cobrança não está CRIADA, ou o pagador não aprovou a recorrência.",
                );
            }
        }
        let mut payment = json!({
            "txid": id,
            "valor": text(&record.request, "/valor/original"),
            "horario": now(),
        });
        let key = text(&record.request, "/chave").to_owned();
        if !key.is_empty() {
            set(&mut payment, "/chave", key.as_str());
        }
        let end_to_end = self.transaction('E');
        set(&mut payment, "/endToEndId", end_to_end.as_str());
        self.payments.insert(end_to_end.clone(), payment.clone());
        self.records
            .entry(id.to_owned())
            .and_modify(|record| record.payment = Some(end_to_end));
        self.finish(form, id, "CONCLUIDA", Value::Null);
        self.tell(
            &format!("webhook/{key}"),
            "pix",
            json!({ "pix": [payment] }),
        );
        Ok(Answer {
            status: 200,
            body: payment,
        })
    }

    /// An id of the Pix system: 32 characters, with the time.
    fn transaction(&mut self, first: char) -> String {
        let time: String = now()
            .chars()
            .filter(char::is_ascii_digit)
            .take(12)
            .collect();
        format!("{first}{ISPB}{time}{}", self.next())
    }

    /// Takes a refund, answers that it is being processed, and settles it at once.
    pub fn refund(&mut self, id: &str, refund: &str, body: &Value) -> Reply {
        let mut payment = self.payment(id)?.clone();
        let mut shown = checked(&REFUND, body)?;
        let earlier = refunds(&payment).to_vec();
        let letters = refund.chars().all(|c| c.is_ascii_alphanumeric());
        if !letters
            || !(1..=35).contains(&refund.len())
            || earlier.iter().any(|r| text(r, "/id") == refund)
        {
            let reason = "O id tem de 1 a 35 letras e dígitos, e não pode repetir neste Pix.";
            return Err(violation(&REFUND, "id", reason));
        }
        if earlier.iter().map(cents).sum::<u64>() + cents(&shown) > cents(&payment) {
            let reason = "As devoluções passariam do valor do Pix.";
            return Err(violation(&REFUND, "devolucao.valor", reason));
        }
        set(&mut shown, "/id", refund);
        set(&mut shown, "/rtrId", json!(self.transaction('D')));
        set(&mut shown, "/horario", json!({ "solicitacao": now() }));
        set(&mut shown, "/status", "EM_PROCESSAMENTO");
        let mut settled = shown.clone();
        set(&mut settled, "/horario/liquidacao", now());
        set(&mut settled, "/status", "DEVOLVIDO");
        let all: Vec<Value> = earlier.into_iter().chain([settled]).collect();
        set(&mut payment, "/devolucoes", all);
        self.payments.insert(id.to_owned(), payment.clone());
        let webhook = format!("webhook/{}", text(&payment, "/chave"));
        self.tell(&webhook, "pix", json!({ "pix": [payment] }));
        Ok(Answer {
            status: 201,
            body: shown,
        })
    }

    /// `GET /pix?inicio&fim`: every payment between the two times, in one page.
    pub fn list_payments(&self, query: &[(String, String)]) -> Reply {
        let of = |wanted: &str| {
            query
                .iter()
                .find(|(name, _)| name == wanted)
                .map(|(_, v)| v)
        };
        let invalid = |detail| Err(problem(400, "PixConsultaInvalida", detail));
        let (Some(from), Some(to)) = (of("inicio"), of("fim")) else {
            return invalid("Faltam os parâmetros inicio e fim.");
        };
        let (Some(start), Some(end)) = (instant(from), instant(to)) else {
            return invalid("Os parâmetros inicio e fim seguem a RFC 3339: 2026-01-31T12:00:00Z.");
        };
        if end < start {
            return invalid("O parâmetro fim é anterior a inicio.");
        }
        let inside = |payment: &&Value| {
            instant(text(payment, "/horario")).is_some_and(|at| (start..=end).contains(&at))
        };
        let pix: Vec<&Value> = self.payments.values().filter(inside).collect();
        let pages = json!({
            "paginaAtual": 0, "itensPorPagina": 100, "quantidadeDePaginas": 1, "quantidadeTotalDeItens": pix.len(),
        });
        Ok(Answer {
            status: 200,
            body: json!({ "parametros": { "inicio": from, "fim": to, "paginacao": pages }, "pix": pix }),
        })
    }
}
