use trackerboost_core::trackers::{merge, normalize, parse_list, Discard};
use url::Url;

fn u(s: &str) -> Url {
    Url::parse(s).unwrap()
}

#[test]
fn normaliza_host_barra_final_fragmento_e_porta_padrao() {
    assert_eq!(
        normalize("  HTTP://Tracker.Example.com:80/announce/#x ")
            .unwrap()
            .as_str(),
        "http://tracker.example.com/announce"
    );
    assert_eq!(
        normalize("udp://OPEN.Example.org:1337/announce")
            .unwrap()
            .as_str(),
        "udp://open.example.org:1337/announce"
    );
}

#[test]
fn rejeita_protocolos_sem_suporte_e_entradas_invalidas() {
    assert_eq!(
        normalize("wss://tracker.webtorrent.dev"),
        Err(Discard::UnsupportedScheme("wss".into()))
    );
    assert_eq!(normalize("isso não é url"), Err(Discard::Malformed));
    assert_eq!(
        normalize("udp://sem-porta.example/announce"),
        Err(Discard::MissingHostOrPort)
    );
    assert_eq!(
        normalize("http://user:pw@x.example/announce"),
        Err(Discard::HasCredentials)
    );
}

#[test]
fn le_lista_no_formato_ngosang_com_estatisticas() {
    let text = "udp://a.example:1337/announce\n\n\
                udp://A.example:1337/announce/\n\n\
                # comentário\n\
                wss://w.example\n\n\
                http://b.example:6969/announce\n";
    let r = parse_list(text);
    assert_eq!(
        r.trackers,
        vec![
            u("udp://a.example:1337/announce"),
            u("http://b.example:6969/announce")
        ]
    );
    assert_eq!(r.discarded.len(), 2);
    assert_eq!(r.discarded[0].1, Discard::Duplicate);
    assert!(matches!(r.discarded[1].1, Discard::UnsupportedScheme(_)));
}

#[test]
fn merge_preserva_existentes_e_respeita_limite() {
    let existing = vec![u("udp://addon.example:1/a")];
    let extra = vec![
        u("udp://x.example:1/a"),
        u("udp://addon.example:1/a"), // já existe: conta no limite, não duplica
        u("udp://y.example:1/a"),
        u("udp://z.example:1/a"),
    ];
    let out = merge(&existing, &extra, 3);
    assert_eq!(
        out,
        vec![
            u("udp://addon.example:1/a"),
            u("udp://x.example:1/a"),
            u("udp://y.example:1/a")
        ]
    );
}

#[test]
fn merge_e_idempotente() {
    let existing = vec![u("udp://addon.example:1/a")];
    let extra: Vec<Url> = (0..10)
        .map(|i| u(&format!("udp://t{i}.example:1/a")))
        .collect();
    let once = merge(&existing, &extra, 4);
    let twice = merge(&once, &extra, 4);
    assert_eq!(once, twice);
    assert_eq!(once.len(), 5);
}

#[test]
fn merge_com_limite_zero_nao_acrescenta_nada() {
    let existing = vec![u("udp://addon.example:1/a")];
    assert_eq!(merge(&existing, &[u("udp://x.example:1/a")], 0), existing);
}

#[test]
fn aceita_lista_separada_por_virgula() {
    let r = parse_list("# aria2, com vírgula no comentário\nudp://a.example:1/announce,http://b.example/announce, ,udp://a.example:1/announce\n");
    assert_eq!(
        r.trackers,
        vec![
            u("udp://a.example:1/announce"),
            u("http://b.example/announce")
        ]
    );
    assert_eq!(r.discarded.len(), 1, "só a repetida");
}

#[test]
fn merge_sem_limite_nao_estoura() {
    let existing = vec![u("udp://a.example:1/a")];
    let extra = vec![u("udp://b.example:1/a"), u("udp://a.example:1/a")];
    assert_eq!(merge(&existing, &extra, usize::MAX).len(), 2);
}
