//! The requests the simulator takes. Each body becomes the fields of the library function that
//! builds it, so the rules are the library's, and what that function builds must match the body.

use crate::call::{self, Failure};

use serde_json::{Map, Value};

/// One kind of request body.
#[derive(Debug, PartialEq, Eq)]
pub struct Form {
    /// The library function that builds this body.
    pub function: &'static str,
    /// The name of the object in the API's messages, such as `cob`.
    pub name: &'static str,
    /// The error types for a wrong request and for an id that does not exist.
    pub invalid: &'static str,
    pub missing: &'static str,
    /// Each field of the function, and where the body has it. A field can have two places.
    fields: &'static [(&'static str, &'static str)],
}

pub static COB: Form = Form {
    function: "pixCharge.buildImmediate",
    name: "cob",
    invalid: "CobOperacaoInvalida",
    missing: "CobNaoEncontrado",
    fields: &[
        ("receiver", "/chave"),
        ("amount", "/valor/original"),
        ("payerTaxId", "/devedor/cpf"),
        ("payerTaxId", "/devedor/cnpj"),
        ("payerName", "/devedor/nome"),
        ("expiration", "/calendario/expiracao"),
        ("message", "/solicitacaoPagador"),
    ],
};

pub static COBV: Form = Form {
    function: "pixCharge.buildDue",
    name: "cobv",
    invalid: "CobVOperacaoInvalida",
    missing: "CobVNaoEncontrada",
    fields: &[
        ("receiver", "/chave"),
        ("amount", "/valor/original"),
        ("dueDate", "/calendario/dataDeVencimento"),
        ("payerTaxId", "/devedor/cpf"),
        ("payerTaxId", "/devedor/cnpj"),
        ("payerName", "/devedor/nome"),
        ("validityDays", "/calendario/validadeAposVencimento"),
        ("fineType", "/valor/multa/modalidade"),
        ("fineValue", "/valor/multa/valorPerc"),
        ("interestType", "/valor/juros/modalidade"),
        ("interestValue", "/valor/juros/valorPerc"),
        ("rebateType", "/valor/abatimento/modalidade"),
        ("rebateValue", "/valor/abatimento/valorPerc"),
        ("discountType", "/valor/desconto/modalidade"),
        ("discountValue", "/valor/desconto/valorPerc"),
        (
            "discountValue",
            "/valor/desconto/descontoDataFixa/0/valorPerc",
        ),
        ("discountDate", "/valor/desconto/descontoDataFixa/0/data"),
        ("message", "/solicitacaoPagador"),
    ],
};

pub static REFUND: Form = Form {
    function: "pixPayment.buildRefund",
    name: "devolucao",
    invalid: "PixDevolucaoInvalida",
    missing: "PixDevolucaoNaoEncontrada",
    fields: &[
        ("amount", "/valor"),
        ("nature", "/natureza"),
        ("description", "/descricao"),
    ],
};

pub static REC: Form = Form {
    function: "pixAutomatic.buildRecurrence",
    name: "rec",
    invalid: "RecOperacaoInvalida",
    missing: "RecNaoEncontrada",
    fields: &[
        ("contract", "/vinculo/contrato"),
        ("payerTaxId", "/vinculo/devedor/cpf"),
        ("payerTaxId", "/vinculo/devedor/cnpj"),
        ("payerName", "/vinculo/devedor/nome"),
        ("startDate", "/calendario/dataInicial"),
        ("frequency", "/calendario/periodicidade"),
        ("retryPolicy", "/politicaRetentativa"),
        ("endDate", "/calendario/dataFinal"),
        ("description", "/vinculo/objeto"),
        ("amount", "/valor/valorRec"),
        ("minimumAmount", "/valor/valorMinimoRecebedor"),
        ("location", "/loc"),
        ("txid", "/ativacao/dadosJornada/txid"),
    ],
};

pub static SOLICREC: Form = Form {
    function: "pixAutomatic.buildConfirmation",
    name: "solicrec",
    invalid: "SolicRecOperacaoInvalida",
    missing: "SolicRecNaoEncontrada",
    fields: &[
        ("recurrenceId", "/idRec"),
        ("expiresAt", "/calendario/dataExpiracaoSolicitacao"),
        ("payerTaxId", "/destinatario/cpf"),
        ("payerTaxId", "/destinatario/cnpj"),
        ("ispb", "/destinatario/ispbParticipante"),
        ("account", "/destinatario/conta"),
        ("branch", "/destinatario/agencia"),
    ],
};

pub static COBR: Form = Form {
    function: "pixAutomatic.buildCharge",
    name: "cobr",
    invalid: "CobROperacaoInvalida",
    missing: "CobRNaoEncontrada",
    fields: &[
        ("recurrenceId", "/idRec"),
        ("amount", "/valor/original"),
        ("dueDate", "/calendario/dataDeVencimento"),
        ("account", "/recebedor/conta"),
        ("accountType", "/recebedor/tipoConta"),
        ("branch", "/recebedor/agencia"),
        ("adjustToBusinessDay", "/ajusteDiaUtil"),
        ("message", "/infoAdicional"),
    ],
};

impl Form {
    /// The body with the values the API fills in, or the path of the first field that is wrong.
    pub fn check(&self, body: &Value) -> Result<Value, String> {
        let mut fields = Map::new();
        for (field, path) in self.fields {
            let text = match body.pointer(path) {
                None | Some(Value::Null) => continue,
                Some(Value::String(text)) => text.clone(),
                Some(value @ (Value::Number(_) | Value::Bool(_))) => value.to_string(),
                // The empty text is refused in every field.
                Some(_) => String::new(),
            };
            if fields.insert((*field).to_owned(), text.into()).is_some() {
                return Err(self.property(path));
            }
        }
        let request = call::Request {
            id: self.function,
            args: &[Value::Object(fields)],
            options: &Map::new(),
        };
        let built = call::run(&request).map_err(|failure| {
            let wrong = match &failure {
                Failure::Request { field, .. } => field.as_deref(),
                other => other.field(),
            };
            let place = self.fields.iter().find(|(field, _)| Some(*field) == wrong);
            self.property(place.map_or("", |(_, path)| path))
        })?;
        let built = serde_json::from_str(built.as_str().unwrap_or_default()).unwrap_or_default();
        filled(body, &built).map_err(|path| self.property(&path))
    }

    /// A path as the API names a property: `/valor/original` of a charge is `cob.valor.original`.
    fn property(&self, path: &str) -> String {
        format!("{}{}", self.name, path.replace('/', "."))
    }
}

/// `given` with what only `built` has, or the path of the first value the two write differently,
/// such as an amount without its cents or a number written as text.
fn filled(given: &Value, built: &Value) -> Result<Value, String> {
    let (Value::Object(given), Value::Object(built)) = (given, built) else {
        return if given == built {
            Ok(given.clone())
        } else {
            Err(String::new())
        };
    };
    let mut all = given.clone();
    for (name, value) in built {
        let value = match given.get(name) {
            None => value.clone(),
            Some(own) => filled(own, value).map_err(|path| format!("/{name}{path}"))?,
        };
        all.insert(name.clone(), value);
    }
    Ok(Value::Object(all))
}

/// `base` with the fields of `change` over it, for a revision.
pub fn merged(base: &Value, change: &Value) -> Value {
    let (Value::Object(base), Value::Object(change)) = (base, change) else {
        return change.clone();
    };
    let mut all = base.clone();
    for (name, value) in change {
        let value = base
            .get(name)
            .map_or_else(|| value.clone(), |own| merged(own, value));
        all.insert(name.clone(), value);
    }
    Value::Object(all)
}
