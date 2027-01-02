//! `brasili pix-server`, over real connections on this computer: charges, payments, refunds, Pix
//! Automático, the notices it sends, and what it refuses.

mod refusals;
mod support;

use serde_json::{Value, json};
use std::net::TcpListener;
use support::{
    FAR, Hook, Outcome, Server, TXID, charge, confirmation, due, recurrence, recurring, text,
};

#[test]
fn a_charge_is_created_revised_paid_and_refunded_with_notices() -> Outcome {
    let server = Server::start()?;
    let (hook, url) = Hook::start()?;
    let webhook = json!({ "webhookUrl": url });
    server.ok("PUT", "/webhook/cobranca%40example.com", &webhook)?;
    server.ok("PUT", "/webhookcob", &webhook)?;

    let path = format!("/cob/{TXID}");
    let made = server.ok("PUT", &path, &charge())?;
    assert_eq!(
        (text(&made, "/status"), text(&made, "/txid")),
        ("ATIVA", TXID)
    );
    assert_eq!(
        made.pointer("/infoAdicionais"),
        charge().pointer("/infoAdicionais")
    );
    assert_eq!(
        text(&made, "/pixCopiaECola"),
        format!("SIMULADOR-SEM-VALOR-{TXID}")
    );
    let revised = server.ok("PATCH", &path, &json!({ "valor": { "original": "40.00" } }))?;
    assert_eq!(revised.pointer("/revisao"), Some(&json!(1)));
    assert_eq!(text(&revised, "/valor/original"), "40.00");
    let again = server.ok("PUT", &path, &charge())?;
    assert_eq!(again.pointer("/revisao"), Some(&json!(2)));

    let payment = server.ok("POST", &format!("/simulador/pagar/{TXID}"), &Value::Null)?;
    let id = text(&payment, "/endToEndId");
    assert_eq!((id.len(), text(&payment, "/valor")), (32, "37.00"));
    let (to, body) = hook.next()?;
    assert_eq!(
        (to.as_str(), text(&body, "/cobs/0/status")),
        ("/avisos/cob", "CONCLUIDA")
    );
    let (to, body) = hook.next()?;
    assert_eq!(
        (to.as_str(), body.pointer("/pix/0")),
        ("/avisos/pix", Some(&payment))
    );
    let paid = server.ok("GET", &path, &Value::Null)?;
    assert_eq!(
        (
            text(&paid, "/pix/0/endToEndId"),
            text(&paid, "/pixCopiaECola")
        ),
        (id, "")
    );

    let refund = format!("/pix/{id}/devolucao/1");
    let asked = server.ok("PUT", &refund, &json!({ "valor": "30.00" }))?;
    assert_eq!(text(&asked, "/status"), "EM_PROCESSAMENTO");
    let (_, body) = hook.next()?;
    assert_eq!(text(&body, "/pix/0/devolucoes/0/status"), "DEVOLVIDO");
    assert_eq!(
        text(&server.ok("GET", &refund, &Value::Null)?, "/status"),
        "DEVOLVIDO"
    );
    let shown = server.ok("GET", &format!("/pix/{id}"), &Value::Null)?;
    assert_eq!(body.pointer("/pix/0"), Some(&shown));

    let whole = server.ok(
        "GET",
        "/pix?inicio=2020-01-01T00:00:00Z&fim=2999-01-01T00:00:00Z",
        &Value::Null,
    )?;
    assert_eq!(whole.pointer("/pix/0"), Some(&shown));
    let old = server.ok(
        "GET",
        "/pix?inicio=2020-01-01T00:00:00Z&fim=2020-01-02T00:00:00Z",
        &Value::Null,
    )?;
    assert_eq!(old.pointer("/pix"), Some(&json!([])));

    refuses_after_payment(&server, id)
}

/// What a paid charge and a payment with a refund of 30.00 no longer take.
fn refuses_after_payment(server: &Server, id: &str) -> Outcome {
    let path = format!("/cob/{TXID}");
    let wrong = "PixDevolucaoInvalida";
    for (id_, value, property) in [
        ("2", "7.01", "devolucao.valor"),
        ("2", "7", "devolucao.valor"),
        ("1", "1.00", "id"),
        ("a-b", "1.00", "id"),
        ("", "1.00", "id"),
    ] {
        let path = format!("/pix/{id}/devolucao/{id_}");
        server.refuses(
            ("PUT", &path, &json!({ "valor": value })),
            (400, wrong, property),
        )?;
    }
    let null = &Value::Null;
    let gone = format!("/pix/{id}/devolucao/9");
    server.refuses(("GET", &gone, null), (404, "PixDevolucaoNaoEncontrada", ""))?;
    server.refuses(("GET", "/pix/E1", null), (404, "PixNaoEncontrado", ""))?;
    for query in [
        "inicio=2020",
        "inicio=2020-01-01&fim=2020-01-02",
        "inicio=2020-01-02T00:00:00Z&fim=2020-01-01T00:00:00Z",
    ] {
        server.refuses(
            ("GET", &format!("/pix?{query}"), null),
            (400, "PixConsultaInvalida", ""),
        )?;
    }
    let pay = format!("/simulador/pagar/{TXID}");
    server.refuses(
        ("POST", &pay, null),
        (400, "CobOperacaoInvalida", "cob.status"),
    )?;
    let change = json!({ "chave": "outra@example.com" });
    server.refuses(
        ("PATCH", &path, &change),
        (400, "CobOperacaoInvalida", "cob.status"),
    )?;
    server.refuses(
        ("PUT", &path, &charge()),
        (400, "CobOperacaoInvalida", "txid"),
    )?;
    // Many refunds can add up to the whole payment, and no more.
    server.ok(
        "PUT",
        &format!("/pix/{id}/devolucao/2"),
        &json!({ "valor": "7.00" }),
    )?;
    server.refuses(
        (
            "PUT",
            &format!("/pix/{id}/devolucao/3"),
            &json!({ "valor": "0.01" }),
        ),
        (400, wrong, "devolucao.valor"),
    )
}

#[test]
fn a_due_charge_sends_its_own_notice_when_paid() -> Outcome {
    let server = Server::start()?;
    let (hook, url) = Hook::start()?;
    let webhook = json!({ "webhookUrl": url });
    server.ok("PUT", "/webhookcobv", &webhook)?;
    // The payment sends a second notice, so a missing first one fails here and does not wait.
    server.ok("PUT", "/webhook/cobranca%40example.com", &webhook)?;
    server.ok("PUT", &format!("/cobv/{TXID}"), &due())?;
    server.ok("POST", &format!("/simulador/pagar/{TXID}"), &Value::Null)?;
    let (to, body) = hook.next()?;
    assert_eq!(
        (
            to.as_str(),
            text(&body, "/cobsv/0/txid"),
            text(&body, "/cobsv/0/status")
        ),
        ("/avisos/cobv", TXID, "CONCLUIDA")
    );
    Ok(())
}

#[test]
fn each_recurrence_has_its_own_confirmation() -> Outcome {
    let server = Server::start()?;
    let mut asked = Vec::new();
    for _ in 0..2 {
        let made = server.ok("POST", "/rec", &recurrence("NAO_PERMITE"))?;
        let id = text(&made, "/idRec").to_owned();
        let made = server.ok("POST", "/solicrec", &confirmation(&id))?;
        asked.push((id, format!("/solicrec/{}", text(&made, "/idSolicRec"))));
    }
    let [(_, first), (id, second)] = asked.as_slice() else {
        return Err("two recurrences".into());
    };
    server.ok(
        "POST",
        &format!("/simulador/rec/{id}/aprovar"),
        &Value::Null,
    )?;
    for (path, status) in [(first, "CRIADA"), (second, "ACEITA")] {
        let shown = server.ok("GET", path, &Value::Null)?;
        assert_eq!(text(&shown, "/status"), status);
    }
    Ok(())
}

#[test]
fn a_recurrence_is_confirmed_charged_and_cancelled_with_notices() -> Outcome {
    let server = Server::start()?;
    let (hook, url) = Hook::start()?;
    let webhook = json!({ "webhookUrl": url });
    server.ok("PUT", "/webhookrec", &webhook)?;
    server.ok("PUT", "/webhookcobr", &webhook)?;
    let made = server.ok("POST", "/rec", &recurrence("PERMITE_3R_7D"))?;
    let id = text(&made, "/idRec").to_owned();
    assert_eq!((id.len(), id.get(..2)), (29, Some("RR")));
    let path = format!("/rec/{id}");
    server.ok(
        "PATCH",
        &path,
        &json!({ "vinculo": { "devedor": { "nome": "Outro Nome" } } }),
    )?;

    let asked = server.ok("POST", "/solicrec", &confirmation(&id))?;
    let twice = (400, "SolicRecOperacaoInvalida", "solicrec.idRec");
    server.refuses(("POST", "/solicrec", &confirmation(&id)), twice)?;
    let made = server.ok("POST", "/cobr", &recurring(&id, FAR))?;
    let txid = text(&made, "/txid").to_owned();
    assert_eq!(text(&made, "/politicaRetentativa"), "PERMITE_3R_7D");
    let pay = format!("/simulador/pagar/{txid}");
    let wrong = "CobROperacaoInvalida";
    server.refuses(("POST", &pay, &Value::Null), (400, wrong, "cobr.status"))?;

    server.ok("POST", &format!("/simulador{path}/aprovar"), &Value::Null)?;
    let (to, body) = hook.next()?;
    assert_eq!(
        (to.as_str(), text(&body, "/recs/0/status")),
        ("/avisos/rec", "APROVADA")
    );
    assert_eq!(text(&body, "/recs/0/vinculo/devedor/nome"), "Outro Nome");
    let confirmed = format!("/solicrec/{}", text(&asked, "/idSolicRec"));
    let shown = server.ok("GET", &confirmed, &Value::Null)?;
    assert_eq!(text(&shown, "/status"), "ACEITA");
    let cancel = json!({ "status": "CANCELADA" });
    server.refuses(
        ("PATCH", &confirmed, &cancel),
        (400, "SolicRecOperacaoInvalida", "solicrec.status"),
    )?;
    let approve = format!("/simulador{path}/aprovar");
    server.refuses(
        ("POST", &approve, &Value::Null),
        (400, "RecOperacaoInvalida", "rec.status"),
    )?;

    server.ok("POST", &pay, &Value::Null)?;
    let (to, body) = hook.next()?;
    assert_eq!(
        (to.as_str(), text(&body, "/cobsr/0/status")),
        ("/avisos/cobr", "CONCLUIDA")
    );

    let place = "cobr.calendario.dataDeVencimento";
    server.refuses(("POST", "/cobr", &recurring(&id, FAR)), (400, wrong, place))?;
    let next = format!("/cobr/{TXID}");
    let body = recurring(&id, "2999-02-10");
    server.ok("PUT", &next, &body)?;
    server.refuses(("PUT", &next, &body), (400, wrong, "cobr.txid"))?;
    let change = json!({ "valor": { "original": "1.00" } });
    server.refuses(("PATCH", &next, &change), (400, wrong, "cobr.status"))?;
    server.ok("PATCH", &next, &cancel)?;
    let (_, body) = hook.next()?;
    assert_eq!(
        text(&body, "/cobsr/0/encerramento/cancelamento/codigo"),
        "SLCR"
    );
    server.ok("PATCH", &path, &cancel)?;
    server.refuses(
        ("POST", "/cobr", &recurring(&id, FAR)),
        (400, wrong, "cobr.idRec"),
    )
}

#[test]
fn a_payer_can_reject_a_recurrence() -> Outcome {
    let server = Server::start()?;
    let made = server.ok("POST", "/rec", &recurrence("NAO_PERMITE"))?;
    let id = text(&made, "/idRec");
    assert_eq!(id.get(..2), Some("RN"));
    let asked = server.ok("POST", "/solicrec", &confirmation(id))?;
    let asked = format!("/solicrec/{}", text(&asked, "/idSolicRec"));
    let cancelled = server.ok("PATCH", &asked, &json!({ "status": "CANCELADA" }))?;
    assert_eq!(cancelled.pointer("/encerramento"), None);
    let answer = server.ok(
        "POST",
        &format!("/simulador/rec/{id}/rejeitar"),
        &Value::Null,
    )?;
    assert_eq!(text(&answer, "/encerramento/rejeicao/codigo"), "AP13");
    Ok(())
}

#[test]
fn a_webhook_is_kept_and_removed_and_a_dead_one_stops_nothing() -> Outcome {
    let server = Server::start()?;
    let null = &Value::Null;
    let free = TcpListener::bind("127.0.0.1:0")?.local_addr()?.port();
    let url = format!("http://127.0.0.1:{free}");
    server.ok("PUT", "/webhookcob", &json!({ "webhookUrl": url }))?;
    let made = server.ok("POST", "/cob", &charge())?;
    let id = text(&made, "/txid");
    assert_eq!(id.len(), 32);
    server.ok("POST", &format!("/simulador/pagar/{id}"), null)?;

    // A server that hangs up without an answer.
    let (hook, url) = Hook::start()?;
    server.ok("PUT", "/webhookcob", &json!({ "webhookUrl": url }))?;
    let made = server.ok("POST", "/cob", &charge())?;
    server.ok(
        "POST",
        &format!("/simulador/pagar/{}", text(&made, "/txid")),
        null,
    )?;
    drop(hook.0.accept()?);

    assert_eq!(
        text(&server.ok("GET", "/webhookcob", null)?, "/webhookUrl"),
        url
    );
    assert_eq!(
        server.ask("DELETE", "/webhookcob", null)?,
        (204, Value::Null)
    );
    let missing = (404, "WebhookNaoEncontrado", "");
    server.refuses(("DELETE", "/webhookcob", null), missing)?;
    server.refuses(("GET", "/webhookcob", null), missing)?;
    server.refuses(("PATCH", "/webhookcob", null), (404, "NaoEncontrado", ""))?;
    let outside = json!({ "webhookUrl": "https://example.com/" });
    let wrong = (400, "WebhookOperacaoInvalida", "");
    server.refuses(("PUT", "/webhookcob", &outside), wrong)?;
    server.refuses(("PUT", "/webhook/x", &outside), wrong)
}
