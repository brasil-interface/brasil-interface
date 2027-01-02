use super::*;

fn valid() -> SidraQuery {
    SidraQuery {
        table: "1612".to_owned(),
        territory_level: "1".to_owned(),
        territory: "all".to_owned(),
        variable: "214".to_owned(),
        period: "2023".to_owned(),
        classifications: None,
    }
}

#[test]
fn validates_query_fields() {
    let too_many = (1..=11)
        .map(|i| SidraClassificationFilter {
            id: i.to_string(),
            categories: "all".to_owned(),
        })
        .collect();
    for bad in [
        SidraQuery {
            table: "1".repeat(257),
            ..valid()
        },
        SidraQuery {
            table: "  ".to_owned(),
            ..valid()
        },
        SidraQuery {
            table: "abc".to_owned(),
            ..valid()
        },
        SidraQuery {
            territory: "1,".to_owned(),
            ..valid()
        },
        SidraQuery {
            territory: String::new(),
            ..valid()
        },
        SidraQuery {
            period: "last 0".to_owned(),
            ..valid()
        },
        SidraQuery {
            territory_level: "x".to_owned(),
            ..valid()
        },
        SidraQuery {
            variable: "x".to_owned(),
            ..valid()
        },
        SidraQuery {
            classifications: Some(too_many),
            ..valid()
        },
        SidraQuery {
            classifications: Some(vec![SidraClassificationFilter {
                id: "x".to_owned(),
                categories: "all".to_owned(),
            }]),
            ..valid()
        },
        SidraQuery {
            classifications: Some(vec![SidraClassificationFilter {
                id: "81".to_owned(),
                categories: "x".to_owned(),
            }]),
            ..valid()
        },
    ] {
        assert!(query(&bad).is_err());
    }
    assert!(is_variable("allxp"));
    assert!(is_variable("all"));
    assert!(!is_variable("1-2"));
    let bad_opts = ClientOptions {
        base_url: Some("not-a-url".to_owned()),
        ..ClientOptions::default()
    };
    assert!(query_with(&valid(), bad_opts).is_err());
}

#[test]
fn grammar_and_body_helpers() {
    assert!(!is_code_list("", true));
    assert!(is_territory("1-3,5"));
    assert!(!is_territory("1/3"));
    assert!(is_period("202301-202312"));
    assert!(is_period("all"));
    assert!(is_period("last"));
    assert!(is_period("first"));
    assert!(is_period("last 2"));
    assert!(is_period("first 1"));
    assert!(!is_period("last 0"));
    assert!(is_decimal("-0.08"));
    assert!(is_decimal("12.50"));
    assert!(!is_decimal("abc"));
    assert!(!is_decimal("12."));
    assert!(!is_decimal(".5"));
    assert_eq!(dim_index("DN"), None);
    assert_eq!(dim_index("D2N"), None);
    assert!(!is_range_code("X"));
    assert_eq!(dim_index("D4C"), None);
    assert_eq!(dim_index("D4N"), Some(4));
    assert_eq!(dim_index("D10N"), Some(10));
    let client = Client::new(FUNCTION, BASE_URL, ClientOptions::default()).unwrap();
    let hdr =
        r#"{"NC":"Nível Territorial (Código)","V":"Valor","D10N":"Dez","D4N":"Sexo","D2N":"Var"}"#;
    let bad_hdr_dim = r#"[{"NC":"Nível Territorial (Código)","V":"Valor","D4N":123}]"#;
    for body in [
        "{",
        "{}",
        "[]",
        "[1]",
        r#"[{"NC":"bad","V":"Valor"}]"#,
        bad_hdr_dim,
    ] {
        assert!(parse_body(&client, body).is_err(), "{body}");
    }
    assert!(parse_body(&client, &format!("[{hdr},1]")).is_err());
    let base_row = r#"{"NC":"1","NN":"B","MC":"","MN":null,"V":"-","D1C":"1","D1N":"B","D2C":"2","D2N":"V","D3C":"2023","D3N":"2023","D4C":"4","D4N":"Homens","D10C":"1","D10N":"Um"}"#;
    for key in [
        "V", "NC", "NN", "D1C", "D1N", "D2C", "D2N", "D3C", "D3N", "MC", "MN", "D4C", "D4N",
    ] {
        let mut row: Map<String, Value> = serde_json::from_str(base_row).unwrap();
        row.insert(key.to_owned(), Value::from(1));
        assert!(
            parse_body(&client, &format!("[{hdr},{}]", Value::Object(row))).is_err(),
            "{key}"
        );
    }
    let bad_v = format!(
        r#"[{hdr},{{"NC":"1","NN":"B","V":"a","D1C":"1","D1N":"B","D2C":"2","D2N":"V","D3C":"2023","D3N":"2023","D4C":"4","D4N":"H","D10C":"1","D10N":"U"}}]"#
    );
    assert!(parse_body(&client, &bad_v).is_err());
    let range_v = format!(
        r#"[{hdr},{{"NC":"1","NN":"B","V":"A","D1C":"1","D1N":"B","D2C":"2","D2N":"V","D3C":"2023","D3N":"2023","D4C":"4","D4N":"H","D10C":"1","D10N":"U"}}]"#
    );
    let range_rows = parse_body(&client, &range_v).unwrap();
    assert_eq!(range_rows[0].value, None);
    assert_eq!(range_rows[0].status.as_deref(), Some("range"));
    assert_eq!(range_rows[0].range_code.as_deref(), Some("A"));
    let ok = parse_body(
        &client,
        &format!(
            r#"[{hdr},{base_row},{{"NC":"1","NN":"B","MC":"3","MN":"Un","V":"12.50","D1C":"1","D1N":"B","D2C":"2","D2N":"V","D3C":"2023","D3N":"2023","D4C":"4","D4N":"H","D10C":"1","D10N":"U"}},{{"NC":"1","NN":"B","V":"...","D1C":"1","D1N":"B","D2C":"2","D2N":"V","D3C":"2023","D3N":"2023","D4C":"4","D4N":"H","D10C":"1","D10N":"U"}},{{"NC":"1","NN":"B","V":"X","D1C":"1","D1N":"B","D2C":"2","D2N":"V","D3C":"2023","D3N":"2023","D4C":"4","D4N":"H","D10C":"1","D10N":"U"}}]"#
        ),
    )
    .unwrap();
    assert_eq!(ok[0].status.as_deref(), Some("zero"));
    assert_eq!(
        ok[0]
            .classifications
            .iter()
            .map(|c| c.classification.as_str())
            .collect::<Vec<_>>(),
        vec!["Sexo", "Dez"]
    );
    assert_eq!(ok[1].value.as_deref(), Some("12.50"));
    assert_eq!(ok[2].status.as_deref(), Some("not_available"));
    assert_eq!(ok[3].status.as_deref(), Some("suppressed"));
}

#[test]
fn query_with_local_server() {
    use std::io::{Read, Write};
    use std::net::TcpListener;

    let hdr = r#"{"NC":"Nível Territorial (Código)","V":"Valor"}"#;
    let body = format!(
        r#"[{hdr},{{"NC":"1","NN":"B","V":"..","D1C":"1","D1N":"B","D2C":"2","D2N":"V","D3C":"2023","D3N":"2023"}}]"#
    );
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let addr = listener.local_addr().unwrap();
    let handle = std::thread::spawn(move || {
        for (status, payload) in [("200 OK", body.as_str()), ("404 Not Found", "missing")] {
            let (mut stream, _) = listener.accept().unwrap();
            let mut buf = [0u8; 1024];
            let _ = stream.read(&mut buf);
            let resp = format!(
                "HTTP/1.1 {status}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{payload}",
                payload.len()
            );
            stream.write_all(resp.as_bytes()).unwrap();
        }
    });
    let q = SidraQuery {
        classifications: Some(vec![SidraClassificationFilter {
            id: "81".to_owned(),
            categories: "2711".to_owned(),
        }]),
        ..valid()
    };
    let opts = ClientOptions {
        base_url: Some(format!("http://{addr}")),
        ..ClientOptions::default()
    };
    let rows = query_with(&q, opts.clone()).unwrap();
    assert!(query_with(&valid(), opts).is_err());
    handle.join().unwrap();
    assert_eq!(rows[0].status.as_deref(), Some("not_applicable"));
}

#[test]
fn takes_at_most_10_classifications() {
    // The last entry is wrong, so a list of an accepted length fails on that entry, before any request.
    let field = |count: usize| {
        let mut filters = vec![
            SidraClassificationFilter {
                id: "81".to_owned(),
                categories: "all".to_owned(),
            };
            count
        ];
        filters[count - 1].categories = "x".to_owned();
        let bad = SidraQuery {
            classifications: Some(filters),
            ..valid()
        };
        query(&bad).unwrap_err().field
    };
    assert_eq!(field(10), Some("categories"));
    assert_eq!(field(11), Some("classifications"));
}
