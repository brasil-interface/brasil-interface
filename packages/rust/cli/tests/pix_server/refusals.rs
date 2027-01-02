//! What the simulator refuses, with the error types of the API.

use super::support::{Outcome, Server, TXID, charge, confirmation, due, text};
use crate::recurrence;

use serde_json::{Value, json};
use std::net::TcpListener;
use std::process::Command;

#[test]
fn a_due_charge_is_checked_by_the_rules_of_the_library() -> Outcome {
    let server = Server::start()?;
    let path = format!("/cobv/{TXID}");
    let made = server.ok("PUT", &path, &due())?;
    assert_eq!(
        made.pointer("/calendario/validadeAposVencimento"),
        Some(&json!(30))
    );
    assert_eq!(text(&made, "/recebedor/uf"), "DF");
    for (place, value) in [
        ("/chave", json!("x")),
        ("/valor/original", json!("100")),
        ("/valor/original", json!(100.5)),
        ("/valor/original", json!({})),
        ("/valor/multa/valorPerc", json!("2")),
        ("/valor/multa/modalidade", json!("2")),
        ("/valor/multa/modalidade", json!(9)),
        ("/devedor/cpf", json!("123.456.789-09")),
    ] {
        let mut body = due();
        *body.pointer_mut(place).ok_or("no place")? = value;
        let property = format!("cobv{}", place.replace('/', "."));
        server.refuses(
            ("PUT", &path, &body),
            (400, "CobVOperacaoInvalida", &property),
        )?;
    }
    let past = json!({
        "calendario": { "dataDeVencimento": "2020-01-01" }, "valor": { "original": "1.00" },
        "devedor": due().pointer("/devedor"), "chave": "cobranca@example.com",
    });
    let place = "cobv.calendario.dataDeVencimento";
    server.refuses(("PUT", &path, &past), (400, "CobVOperacaoInvalida", place))?;
    let mut both = due();
    *both.pointer_mut("/devedor").ok_or("no payer")? =
        json!({ "cpf": "12345678909", "cnpj": "11222333000181", "nome": "x" });
    let wrong = "CobVOperacaoInvalida";
    server.refuses(("PUT", &path, &both), (400, wrong, "cobv.devedor.cnpj"))?;
    server.refuses(("PUT", "/cobv/curto", &due()), (400, wrong, "txid"))?;
    server.refuses(
        ("PUT", &format!("/cob/{TXID}"), &charge()),
        (400, "CobOperacaoInvalida", "txid"),
    )?;
    server.refuses(
        ("GET", &format!("/cob/{TXID}"), &Value::Null),
        (404, "CobNaoEncontrado", ""),
    )?;

    let mixed = json!({ "status": "REMOVIDA_PELO_USUARIO_RECEBEDOR", "chave": "a@example.com" });
    server.refuses(("PATCH", &path, &mixed), (400, wrong, "cobv.status"))?;
    let removed = server.ok(
        "PATCH",
        &path,
        &json!({ "status": "REMOVIDA_PELO_USUARIO_RECEBEDOR" }),
    )?;
    assert_eq!(text(&removed, "/status"), "REMOVIDA_PELO_USUARIO_RECEBEDOR");
    Ok(())
}

/// The day of the simulator, which it writes in the id of a recurrence.
fn today(server: &Server) -> Outcome<String> {
    let made = server.ok("POST", "/rec", &recurrence("NAO_PERMITE"))?;
    let part = |from, to| text(&made, "/idRec").get(from..to).ok_or("no day");
    Ok(format!(
        "{}-{}-{}",
        part(10, 14)?,
        part(14, 16)?,
        part(16, 18)?
    ))
}

#[test]
fn a_charge_can_be_due_on_the_day_it_is_created() -> Outcome {
    let server = Server::start()?;
    let mut body = due();
    body["valor"] = json!({ "original": "1.00" });
    loop {
        let day = today(&server)?;
        body["calendario"]["dataDeVencimento"] = json!(day);
        let (status, answer) = server.ask("PUT", &format!("/cobv/{TXID}"), &body)?;
        // At midnight the day can change between the two requests: ask again.
        if today(&server)? == day {
            assert_eq!(status, 201, "{answer}");
            return Ok(());
        }
    }
}

#[test]
fn what_it_does_not_have_is_an_error_of_the_api() -> Outcome {
    let server = Server::start()?;
    let null = &Value::Null;
    server.refuses(("GET", "/loc", null), (404, "NaoEncontrado", ""))?;
    server.refuses(
        ("GET", "/pix/x/devolucao/1", null),
        (404, "PixNaoEncontrado", ""),
    )?;
    server.refuses(("GET", "/loc/1", null), (404, "NaoEncontrado", ""))?;
    server.refuses(
        ("POST", "/simulador/pagar/x", null),
        (404, "NaoEncontrado", ""),
    )?;
    server.refuses(
        ("POST", "/simulador/rec/x/aprovar", null),
        (404, "RecNaoEncontrada", ""),
    )?;
    server.refuses(
        ("PUT", "/pix/x/devolucao/1", null),
        (404, "PixNaoEncontrado", ""),
    )?;
    server.refuses(
        ("PUT", "/cob/x", null),
        (400, "CobOperacaoInvalida", "cob.chave"),
    )?;
    server.refuses(("PUT", "/cob/x", &json!({ "chave": "a@example.com", "valor": { "original": "1.00" }, "solicitacaoPagador": [] })), (400, "CobOperacaoInvalida", "cob.solicitacaoPagador"))?;
    let (head, answer) = server.send("PUT", "/cob/x", "{")?;
    assert!(head.starts_with("HTTP/1.1 400 ") && head.contains("application/problem+json"));
    assert!(text(&answer, "/type").ends_with("/RequisicaoInvalida"));
    let (head, _) = server.send("x\r\n", "", "")?;
    assert!(head.starts_with("HTTP/1.1 400 "), "{head}");
    let (head, token) = server.send("POST", "/oauth/token", "grant_type=client_credentials")?;
    assert!(head.contains("X-Simulador: brasil-interface"));
    assert_eq!(text(&token, "/token_type"), "Bearer");
    Ok(())
}

#[test]
fn a_page_with_its_own_name_for_this_computer_is_refused_with_an_answer() -> Outcome {
    let server = Server::start()?;
    let body = "x".repeat(900_000);
    let (head, answer) = server.send_from("example.com", "POST", "/cob", &body)?;
    assert!(head.starts_with("HTTP/1.1 400 "), "{head}");
    assert!(text(&answer, "/type").ends_with("/RequisicaoInvalida"));
    Ok(())
}

#[test]
fn a_port_in_use_ends_the_command() -> Outcome {
    let busy = TcpListener::bind("127.0.0.1:0")?;
    let port = busy.local_addr()?.port().to_string();
    let out = Command::new(env!("CARGO_BIN_EXE_brasili"))
        .args(["pix-server", "--port", &port])
        .output()?;
    assert_eq!((out.status.code(), out.stdout.len()), (Some(1), 0));
    assert!(String::from_utf8(out.stderr)?.contains("cannot listen on port"));
    Ok(())
}

#[test]
fn a_body_that_is_not_json_is_refused_everywhere() -> Outcome {
    let server = Server::start()?;
    for (method, path) in [
        ("PUT", "/cob/x"),
        ("PUT", "/cobv/x"),
        ("PUT", "/cobr/x"),
        ("POST", "/cob"),
        ("POST", "/cobr"),
        ("POST", "/rec"),
        ("POST", "/solicrec"),
        ("PUT", "/pix/x/devolucao/1"),
        ("PATCH", "/cob/x"),
        ("PUT", "/webhookcob"),
    ] {
        let (head, answer) = server.send(method, path, "{")?;
        assert!(head.starts_with("HTTP/1.1 400 "), "{method} {path}");
        assert!(text(&answer, "/type").ends_with("/RequisicaoInvalida"));
    }
    Ok(())
}

#[test]
fn each_request_names_the_property_at_fault() -> Outcome {
    let server = Server::start()?;
    let empty = &json!({});
    for (method, path, kind, property) in [
        ("POST", "/cob", "CobOperacaoInvalida", "cob.chave"),
        (
            "POST",
            "/rec",
            "RecOperacaoInvalida",
            "rec.vinculo.contrato",
        ),
        (
            "POST",
            "/solicrec",
            "SolicRecOperacaoInvalida",
            "solicrec.idRec",
        ),
        ("POST", "/cobr", "CobROperacaoInvalida", "cobr.idRec"),
    ] {
        server.refuses((method, path, empty), (400, kind, property))?;
    }
    let unknown = confirmation("RR9999999920260101abcdefghijk");
    let wrong = (400, "SolicRecOperacaoInvalida", "solicrec.idRec");
    server.refuses(("POST", "/solicrec", &unknown), wrong)?;
    let path = format!("/cob/{TXID}");
    server.refuses(("PATCH", &path, empty), (404, "CobNaoEncontrado", ""))?;
    server.refuses(("PATCH", "/loc/1", empty), (404, "NaoEncontrado", ""))?;
    server.ok("PUT", &path, &charge())?;
    let message = json!({ "solicitacaoPagador": "Obrigado" });
    let revised = server.ok("PATCH", &path, &message)?;
    assert_eq!(text(&revised, "/solicitacaoPagador"), "Obrigado");
    let bad = json!({ "valor": { "original": "0.00" } });
    server.refuses(
        ("PATCH", &path, &bad),
        (400, "CobOperacaoInvalida", "cob.valor.original"),
    )
}

#[test]
fn recurrence_patch_and_expired_confirmation_are_refused() -> Outcome {
    let server = Server::start()?;
    let rec = server.ok("POST", "/rec", &recurrence("NAO_PERMITE"))?;
    let id = text(&rec, "/idRec").to_owned();
    let rec_path = format!("/rec/{id}");

    // Expired confirmation timestamp is refused by instant, not only date prefix.
    let mut expired = confirmation(&id);
    expired["calendario"]["dataExpiracaoSolicitacao"] = json!("2020-01-01T00:00:00Z");
    server.refuses(
        ("POST", "/solicrec", &expired),
        (
            400,
            "SolicRecOperacaoInvalida",
            "solicrec.calendario.dataExpiracaoSolicitacao",
        ),
    )?;

    // Changing politicaRetentativa on PATCH /rec is refused.
    server.refuses(
        (
            "PATCH",
            &rec_path,
            &json!({ "politicaRetentativa": "PERMITE_3R_7D" }),
        ),
        (400, "RecOperacaoInvalida", "rec.politicaRetentativa"),
    )?;

    // Cancelling a CRIADA recurrence also cancels its active solicrec.
    let solic = server.ok("POST", "/solicrec", &confirmation(&id))?;
    let solic_id = text(&solic, "/idSolicRec").to_owned();
    server.ok("PATCH", &rec_path, &json!({ "status": "CANCELADA" }))?;
    let got_solic = server.ok("GET", &format!("/solicrec/{solic_id}"), &json!({}))?;
    assert_eq!(text(&got_solic, "/status"), "CANCELADA");

    // Editing an APROVADA recurrence is refused, and uppercase/query webhookUrl is accepted.
    let rec2 = server.ok("POST", "/rec", &recurrence("NAO_PERMITE"))?;
    let id2 = text(&rec2, "/idRec").to_owned();
    server.ok("POST", &format!("/simulador/rec/{id2}/aprovar"), &json!({}))?;
    server.refuses(
        (
            "PATCH",
            &format!("/rec/{id2}"),
            &json!({ "vinculo": { "objeto": "Outro" } }),
        ),
        (400, "RecOperacaoInvalida", "rec.status"),
    )?;
    server.ok(
        "PUT",
        "/webhookrec",
        &json!({ "webhookUrl": "http://LocalHost:9/avisos?k=1" }),
    )?;
    server.ok(
        "PATCH",
        &format!("/rec/{id2}"),
        &json!({ "status": "CANCELADA" }),
    )?;
    Ok(())
}
