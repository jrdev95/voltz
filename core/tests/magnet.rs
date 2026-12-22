use trackerboost_core::magnet::{build, enrich_stream, parse_sources, InfoHash, MagnetError};
use url::Url;

const HEX: &str = "c9e15763f722f23e98a29decdfae341b98d53056";
const B32: &str = "ZHQVOY7XELZD5GFCTXWN7LRUDOMNKMCW";

fn u(s: &str) -> Url {
    Url::parse(s).unwrap()
}

#[test]
fn hash_hex_e_base32_viram_o_mesmo_hex_minusculo() {
    let a = InfoHash::parse(&HEX.to_uppercase()).unwrap();
    let b = InfoHash::parse(B32).unwrap();
    let c = InfoHash::parse(&B32.to_lowercase()).unwrap();
    assert_eq!(a, b);
    assert_eq!(b, c);
    assert_eq!(a.to_string(), HEX);
}

#[test]
fn hash_invalido_e_recusado() {
    for bad in [
        "",
        "abc",
        &HEX[..39],
        &format!("{}z", &HEX[..39]),
        "1QVOY7XELZD5GFCTXWN7LRUDOMNKMCW0",
    ] {
        assert!(
            matches!(InfoHash::parse(bad), Err(MagnetError::InvalidInfoHash(_))),
            "{bad:?}"
        );
    }
}

#[test]
fn le_sources_do_addon() {
    let r = parse_sources(&[
        "tracker:udp://open.example:1337/announce",
        "tracker:UDP://OPEN.example:1337/announce/", // mesmo tracker
        "dht:c9e15763f722f23e98a29decdfae341b98d53056",
        "tracker:wss://web.example", // protocolo sem suporte
        "coisa:desconhecida",
        "",
    ]);
    assert_eq!(r.trackers, vec![u("udp://open.example:1337/announce")]);
    assert_eq!(r.dht_entries, 1);
    assert_eq!(
        r.ignored,
        vec!["tracker:wss://web.example", "coisa:desconhecida"]
    );
}

#[test]
fn monta_magnet_com_codificacao_correta() {
    let hash = InfoHash::parse(HEX).unwrap();
    let m = build(
        &hash,
        Some("Filme + Teste (2026)"),
        &[u("udp://t.example:1337/announce")],
    );
    assert_eq!(
        m,
        format!(
            "magnet:?xt=urn:btih:{HEX}&dn=Filme%20%2B%20Teste%20%282026%29\
             &tr=udp%3A%2F%2Ft.example%3A1337%2Fannounce"
        )
    );
}

#[test]
fn magnet_sem_nome_nem_trackers() {
    let hash = InfoHash::parse(HEX).unwrap();
    assert_eq!(
        build(&hash, Some("   "), &[]),
        format!("magnet:?xt=urn:btih:{HEX}")
    );
}

#[test]
fn enriquecimento_completo_com_estatisticas() {
    let extra = vec![
        u("udp://open.example:1337/announce"), // o addon já mandou este
        u("udp://extra1.example:6969/announce"),
        u("http://extra2.example/announce"),
    ];
    let e = enrich_stream(
        HEX,
        &["tracker:udp://open.example:1337/announce", "dht:x", "lixo"],
        None,
        &extra,
        10,
    )
    .unwrap();
    assert_eq!(e.from_addon, 1);
    assert_eq!(e.added, 2);
    assert_eq!(e.ignored_sources, 1);
    assert_eq!(e.magnet.matches("&tr=").count(), 3);
}

#[test]
fn enriquecimento_e_deterministico() {
    let extra = vec![u("udp://a.example:1/a"), u("udp://b.example:1/a")];
    let srcs: [&str; 0] = [];
    let a = enrich_stream(HEX, &srcs, Some("x"), &extra, 5).unwrap();
    let b = enrich_stream(HEX, &srcs, Some("x"), &extra, 5).unwrap();
    assert_eq!(a, b);
}

#[test]
fn hash_invalido_vira_erro_e_nao_panic() {
    let srcs: [&str; 0] = [];
    assert!(enrich_stream("nao-e-hash", &srcs, None, &[], 5).is_err());
}
