//! Modelos, montagem de URL e regras de SSRF. Sem rede.

use std::net::IpAddr;
use std::str::FromStr;

use reqwest::dns::Resolve;
use trackerboost_addons::client::resource_url;
use trackerboost_addons::safety::{check_url, is_internal, SafeResolver, SafetyError};
use trackerboost_addons::{Manifest, NetPolicy, Stream};
use url::Url;

fn manifest(json: &str) -> Manifest {
    serde_json::from_str(json).unwrap()
}

#[test]
fn supports_segue_as_regras_do_protocolo() {
    let m = manifest(
        r#"{"id":"x","version":"1","name":"X",
            "resources":["catalog","meta",
              {"name":"stream","types":["movie","series"],"idPrefixes":["tt","kitsu:"]}],
            "types":["movie"],"catalogs":[]}"#,
    );
    assert!(m.supports("stream", "series", "tt0944947:1:2"));
    assert!(m.supports("stream", "movie", "kitsu:123"));
    assert!(
        !m.supports("stream", "tv", "tt1"),
        "tipo não declarado no recurso"
    );
    assert!(!m.supports("stream", "movie", "yt_abc"), "prefixo errado");
    assert!(
        m.supports("meta", "movie", "qualquer"),
        "sem prefixos = qualquer id"
    );
    assert!(
        !m.supports("meta", "series", "tt1"),
        "meta herda types do manifesto"
    );
    assert!(!m.supports("subtitles", "movie", "tt1"));
}

#[test]
fn stream_preserva_campos_desconhecidos() {
    let json = r#"{"name":"1080p","infoHash":"abc","fileIdx":2,
                   "sources":["tracker:udp://t.example:1/a","dht:abc"],
                   "behaviorHints":{"bingeGroup":"x-1080p","videoSize":123},
                   "campoDoFuturo":[1,2,3]}"#;
    let s: Stream = serde_json::from_str(json).unwrap();
    assert!(s.is_torrent());
    assert_eq!(s.file_idx, Some(2));
    assert_eq!(s.sources.len(), 2);
    assert_eq!(s.extra["behaviorHints"]["bingeGroup"], "x-1080p");
    // Ida e volta sem perder nada.
    let back: serde_json::Value = serde_json::to_value(&s).unwrap();
    let orig: serde_json::Value = serde_json::from_str(json).unwrap();
    assert_eq!(back, orig);
}

#[test]
fn monta_urls_de_recurso_corretamente() {
    let base = Url::parse("https://addon.example/cfg=abc/").unwrap();
    assert_eq!(
        resource_url(&base, "stream", "series", "tt0944947:1:2", &[])
            .unwrap()
            .as_str(),
        "https://addon.example/cfg=abc/stream/series/tt0944947:1:2.json"
    );
    assert_eq!(
        resource_url(&base, "catalog", "movie", "top", &[("search", "game of thrones & co"), ("skip", "100")])
            .unwrap()
            .as_str(),
        "https://addon.example/cfg=abc/catalog/movie/top/search=game%20of%20thrones%20%26%20co&skip=100.json"
    );
    // "/" e "?" dentro do id viram texto comum: não criam pastas nem query.
    let evil = resource_url(&base, "meta", "movie", "../../admin?x", &[]).unwrap();
    assert_eq!(
        evil.as_str(),
        "https://addon.example/cfg=abc/meta/movie/..%2F..%2Fadmin%3Fx.json"
    );
    assert_eq!(evil.query(), None);
    // "." e ".." sozinhos são recusados (o padrão de URL trataria até %2E%2E como "..").
    for bad in [".", "..", ""] {
        assert!(
            resource_url(&base, "meta", bad, "tt1", &[]).is_err(),
            "tipo {bad:?}"
        );
        assert!(
            resource_url(&base, "meta", "movie", bad, &[]).is_err(),
            "id {bad:?}"
        );
    }
}

#[test]
fn bloqueia_ips_internos() {
    for ip in [
        "127.0.0.1",
        "10.1.2.3",
        "172.16.0.1",
        "192.168.0.1",
        "169.254.169.254",
        "100.64.0.1",
        "0.0.0.0",
        "255.255.255.255",
        "::1",
        "fd00::1",
        "fe80::1",
        "::ffff:192.168.1.1",
        "64:ff9b::a9fe:a9fe",
    ] {
        assert!(
            is_internal(IpAddr::from_str(ip).unwrap()),
            "{ip} deveria ser interno"
        );
    }
    for ip in ["8.8.8.8", "1.1.1.1", "100.128.0.1", "2606:4700:4700::1111"] {
        assert!(
            !is_internal(IpAddr::from_str(ip).unwrap()),
            "{ip} deveria ser público"
        );
    }
}

#[test]
fn check_url_aplica_a_politica() {
    let def = NetPolicy::default();
    let local = NetPolicy {
        allow_private: true,
    };
    let u = |s: &str| Url::parse(s).unwrap();

    assert_eq!(
        check_url(&u("https://addon.example/manifest.json"), def),
        Ok(())
    );
    assert_eq!(
        check_url(&u("http://addon.example/manifest.json"), def),
        Err(SafetyError::PlainHttpPublic)
    );
    assert!(matches!(
        check_url(&u("http://192.168.0.10:7000/manifest.json"), def),
        Err(SafetyError::Internal(_))
    ));
    assert!(matches!(
        check_url(&u("https://LOCALHOST./manifest.json"), def),
        Err(SafetyError::Internal(_))
    ));
    assert!(matches!(
        check_url(&u("https://[::1]/x"), def),
        Err(SafetyError::Internal(_))
    ));
    assert!(matches!(
        check_url(&u("ftp://addon.example/x"), def),
        Err(SafetyError::Scheme(_))
    ));
    assert_eq!(
        check_url(&u("https://u:p@addon.example/x"), def),
        Err(SafetyError::Credentials)
    );
    // Com "addons locais" liberado, http na rede local passa; http público continua barrado.
    assert_eq!(
        check_url(&u("http://192.168.0.10:7000/manifest.json"), local),
        Ok(())
    );
    assert_eq!(
        check_url(&u("http://addon.example/x"), local),
        Err(SafetyError::PlainHttpPublic)
    );
}

#[tokio::test]
async fn resolvedor_descarta_ips_internos() {
    let name = || reqwest::dns::Name::from_str("localhost").unwrap();
    let blocked = SafeResolver {
        policy: NetPolicy::default(),
    }
    .resolve(name())
    .await;
    let err = blocked
        .err()
        .expect("localhost deve ser bloqueado no DNS")
        .to_string();
    assert!(err.contains("endereços internos"), "{err}");

    let allowed = SafeResolver {
        policy: NetPolicy {
            allow_private: true,
        },
    }
    .resolve(name())
    .await
    .expect("liberado quando addons locais estão ativos");
    assert!(allowed.into_iter().all(|a| a.ip().is_loopback()));
}
