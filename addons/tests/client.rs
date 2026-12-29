//! Cliente contra um servidor falso local (rede de verdade só em 127.0.0.1).

mod common;

use std::time::{Duration, Instant};

use common::{ok, serve, Route};
use trackerboost_addons::{AddonClient, AddonError, ClientConfig, NetPolicy, CINEMETA_URL};

fn manifest(id: &str, types: &str) -> String {
    format!(
        r#"{{"id":"{id}","version":"1.0.0","name":"{id}",
            "resources":["catalog","meta","stream"],"types":{types},"idPrefixes":["tt"],
            "catalogs":[{{"type":"movie","id":"top","name":"Top",
                          "extra":[{{"name":"search"}},{{"name":"skip"}}]}}]}}"#
    )
}

/// Os testes rodam em 127.0.0.1, então liberam "addons locais".
fn client(timeout_ms: u64) -> AddonClient {
    AddonClient::new(ClientConfig {
        timeout: Duration::from_millis(timeout_ms),
        catalog_timeout: Duration::from_millis(timeout_ms),
        max_bytes: 64 * 1024,
        policy: NetPolicy {
            allow_private: true,
        },
    })
    .unwrap()
}

#[tokio::test]
async fn instala_addon_com_configuracao_no_caminho() {
    let mock = serve(vec![(
        "/cfg=abc/manifest.json",
        ok(&manifest("a", r#"["movie"]"#)),
    )])
    .await;
    let addon = client(2000)
        .install(&format!("{}?lixo=1#x", mock.url("/cfg=abc/manifest.json")))
        .await
        .unwrap();
    assert_eq!(addon.manifest.id, "a");
    assert_eq!(addon.base.path(), "/cfg=abc/");
    assert_eq!(addon.manifest_url.query(), None);
}

#[tokio::test]
async fn recusa_url_que_nao_e_manifesto() {
    let err = client(2000)
        .install("https://addon.example/qualquer")
        .await
        .unwrap_err();
    assert!(matches!(err, AddonError::NotManifestUrl));
}

#[tokio::test]
async fn catalogo_meta_e_streams() {
    let mock = serve(vec![
        ("/manifest.json", ok(&manifest("a", r#"["movie","series"]"#))),
        (
            "/catalog/movie/top/search=duna%202&skip=0.json",
            ok(r#"{"metas":[{"id":"tt15239678","type":"movie","name":"Duna: Parte 2","poster":"https://img/p.jpg"}]}"#),
        ),
        (
            "/meta/series/tt0944947.json",
            ok(r#"{"meta":{"id":"tt0944947","type":"series","name":"GoT",
                  "videos":[{"id":"tt0944947:1:1","title":"Winter Is Coming","season":1,"episode":1}]}}"#),
        ),
        (
            "/stream/series/tt0944947:1:1.json",
            ok(r#"{"streams":[{"name":"1080p","infoHash":"c9e15763f722f23e98a29decdfae341b98d53056","fileIdx":0}]}"#),
        ),
    ])
    .await;
    let c = client(2000);
    let addon = c.install(&mock.url("/manifest.json")).await.unwrap();

    let found = c
        .catalog(
            &addon,
            "movie",
            "top",
            &[("search", "duna 2"), ("skip", "0")],
        )
        .await
        .unwrap();
    assert_eq!(found[0].name, "Duna: Parte 2");

    let meta = c.meta(&addon, "series", "tt0944947").await.unwrap();
    assert_eq!(meta.videos[0].episode, Some(1));

    let streams = c.streams(&addon, "series", "tt0944947:1:1").await.unwrap();
    assert!(streams[0].is_torrent());

    // Catálogo não declarado: erro sem nem fazer a requisição.
    let before = mock.hits().len();
    assert!(matches!(
        c.catalog(&addon, "series", "top", &[]).await,
        Err(AddonError::Unsupported)
    ));
    assert_eq!(mock.hits().len(), before);
}

#[tokio::test]
async fn um_addon_ruim_nao_derruba_os_outros() {
    let slow = Route {
        status: 200,
        body: r#"{"streams":[]}"#.into(),
        delay: Duration::from_secs(3),
    };
    let mock = serve(vec![
        ("/bom/manifest.json", ok(&manifest("bom", r#"["movie"]"#))),
        (
            "/bom/stream/movie/tt1.json",
            ok(r#"{"streams":[{"url":"https://v/1.mp4"}]}"#),
        ),
        (
            "/lento/manifest.json",
            ok(&manifest("lento", r#"["movie"]"#)),
        ),
        ("/lento/stream/movie/tt1.json", slow),
        (
            "/quebrado/manifest.json",
            ok(&manifest("quebrado", r#"["movie"]"#)),
        ),
        ("/quebrado/stream/movie/tt1.json", ok("isso não é json")),
        ("/erro/manifest.json", ok(&manifest("erro", r#"["movie"]"#))),
        (
            "/erro/stream/movie/tt1.json",
            Route {
                status: 500,
                body: "{}".into(),
                delay: Duration::ZERO,
            },
        ),
        (
            "/series/manifest.json",
            ok(&manifest("so-series", r#"["series"]"#)),
        ),
    ])
    .await;

    let c = client(400);
    let mut addons = Vec::new();
    for p in ["bom", "lento", "quebrado", "erro", "series"] {
        addons.push(
            c.install(&mock.url(&format!("/{p}/manifest.json")))
                .await
                .unwrap(),
        );
    }

    let start = Instant::now();
    let results = c.streams_from_all(&addons, "movie", "tt1").await;
    let elapsed = start.elapsed();

    let ids: Vec<&str> = results
        .iter()
        .map(|(a, _)| a.manifest.id.as_str())
        .collect();
    assert_eq!(
        ids,
        ["bom", "lento", "quebrado", "erro"],
        "ordem de instalação; só-séries pulado"
    );
    assert_eq!(results[0].1.as_ref().unwrap().len(), 1);
    assert!(matches!(results[1].1, Err(AddonError::Timeout)));
    assert!(matches!(results[2].1, Err(AddonError::Json(_))));
    assert!(matches!(results[3].1, Err(AddonError::Status(500))));
    assert!(
        elapsed < Duration::from_millis(1500),
        "em paralelo, limitado pelo timeout: {elapsed:?}"
    );
    assert!(
        !mock.hits().iter().any(|h| h.starts_with("/series/stream")),
        "addon incompatível não é consultado"
    );
}

#[tokio::test]
async fn recusa_resposta_grande_demais() {
    let huge = format!(r#"{{"streams":[{{"name":"{}"}}]}}"#, "x".repeat(100 * 1024));
    let mock = serve(vec![
        ("/manifest.json", ok(&manifest("a", r#"["movie"]"#))),
        ("/stream/movie/tt1.json", ok(&huge)),
    ])
    .await;
    let c = client(2000);
    let addon = c.install(&mock.url("/manifest.json")).await.unwrap();
    assert!(matches!(
        c.streams(&addon, "movie", "tt1").await,
        Err(AddonError::TooLarge(_))
    ));
}

#[tokio::test]
async fn politica_padrao_bloqueia_addon_local() {
    let mock = serve(vec![("/manifest.json", ok(&manifest("a", r#"["movie"]"#)))]).await;
    let c = AddonClient::new(ClientConfig::default()).unwrap();
    let err = c.install(&mock.url("/manifest.json")).await.unwrap_err();
    assert!(matches!(err, AddonError::Unsafe(_)), "{err}");
    assert!(mock.hits().is_empty(), "nenhuma conexão chegou ao servidor");
}

/// Contra o Cinemeta de verdade. Rode com `cargo test -- --ignored`.
#[tokio::test]
#[ignore]
async fn rede_real_cinemeta() {
    let c = AddonClient::new(ClientConfig::default()).unwrap();
    let cinemeta = c
        .install(CINEMETA_URL)
        .await
        .expect("manifesto do Cinemeta");
    println!(
        "addon: {} v{}",
        cinemeta.manifest.name, cinemeta.manifest.version
    );

    let top = c
        .catalog(&cinemeta, "movie", "top", &[])
        .await
        .expect("catálogo top");
    println!(
        "top filmes: {} itens, primeiro = {}",
        top.len(),
        top[0].name
    );
    assert!(!top.is_empty());

    let found = c
        .catalog(&cinemeta, "series", "top", &[("search", "game of thrones")])
        .await
        .expect("busca");
    println!("busca: primeiro = {} ({})", found[0].name, found[0].id);

    let meta = c
        .meta(&cinemeta, "series", "tt0944947")
        .await
        .expect("meta");
    println!("meta: {} com {} episódios", meta.name, meta.videos.len());
    assert!(meta.videos.len() > 50);
}

/// Manifesto com a mesma estrutura do Cinemeta real (conferida em 20/12/2026).
const CINEMETA_SHAPE: &str = r#"{
  "id":"com.linvo.cinemeta","version":"3.0.0","name":"Cinemeta","description":"x",
  "resources":["catalog","meta","addon_catalog"],"types":["movie","series"],"idPrefixes":["tt"],
  "addonCatalogs":[{"type":"all","id":"official","name":"Official"}],
  "catalogs":[
    {"type":"movie","id":"top","name":"Popular","extra":[{"name":"genre","options":["Action"]},{"name":"search"},{"name":"skip"}]},
    {"type":"movie","id":"year","name":"New","extra":[{"name":"genre","isRequired":true,"options":["2026"]},{"name":"skip"}]}
  ],
  "behaviorHints":{"newEpisodeNotifications":true}
}"#;

#[tokio::test]
async fn entende_manifesto_no_formato_do_cinemeta() {
    let mock = serve(vec![
        ("/manifest.json", ok(CINEMETA_SHAPE)),
        ("/catalog/movie/year/genre=2026.json", ok(r#"{"metas":[]}"#)),
    ])
    .await;
    let c = client(2000);
    let cm = c.install(&mock.url("/manifest.json")).await.unwrap();

    assert!(cm.manifest.supports("meta", "series", "tt0944947"));
    assert!(
        !cm.manifest.supports("stream", "movie", "tt1"),
        "Cinemeta não fornece streams"
    );
    assert!(cm.manifest.catalogs[0].supports_search());
    assert!(
        cm.manifest.extra.contains_key("addonCatalogs"),
        "campo desconhecido preservado"
    );

    let err = c.catalog(&cm, "movie", "year", &[]).await.unwrap_err();
    assert!(
        matches!(err, AddonError::MissingExtra(ref n) if n == "genre"),
        "{err}"
    );
    assert!(c
        .catalog(&cm, "movie", "year", &[("genre", "2026")])
        .await
        .is_ok());
}

#[tokio::test]
async fn catalogo_lento_tem_mais_tempo_que_stream() {
    let slow = |body: &str| Route {
        status: 200,
        body: body.into(),
        delay: Duration::from_millis(600),
    };
    let mock = serve(vec![
        ("/manifest.json", ok(&manifest("a", r#"["movie"]"#))),
        ("/catalog/movie/top.json", slow(r#"{"metas":[]}"#)),
        ("/stream/movie/tt1.json", slow(r#"{"streams":[]}"#)),
    ])
    .await;
    let c = AddonClient::new(ClientConfig {
        timeout: Duration::from_millis(300),
        catalog_timeout: Duration::from_millis(3000),
        max_bytes: 64 * 1024,
        policy: NetPolicy {
            allow_private: true,
        },
    })
    .unwrap();
    let addon = c.install(&mock.url("/manifest.json")).await.unwrap();
    assert!(
        c.catalog(&addon, "movie", "top", &[]).await.is_ok(),
        "catálogo: 600 ms < 3 s"
    );
    assert!(
        matches!(
            c.streams(&addon, "movie", "tt1").await,
            Err(AddonError::Timeout)
        ),
        "stream: 600 ms > 300 ms"
    );
}

#[tokio::test]
async fn legendas_de_varios_addons() {
    let subs = |id: &str| {
        format!(
            r#"{{"id":"{id}","version":"1.0.0","name":"{id}","resources":["subtitles"],
                "types":["movie","series"],"idPrefixes":["tt"],"catalogs":[]}}"#
        )
    };
    let good = serve(vec![
        ("/manifest.json", ok(&subs("bom"))),
        (
            "/subtitles/series/tt1:1:2/filename=Serie.mkv&videoSize=99.json",
            ok(r#"{"subtitles":[
                {"id":"1","url":"https://x.example/1.srt","lang":"pob","SubEncoding":"UTF-8"},
                {"sem_url":true},
                {"id":7,"url":"https://x.example/2.srt","lang":"eng"}]}"#),
        ),
        ("/legenda.srt", ok("1\n00:00:01,000 --> 00:00:02,000\nOi\n")),
    ])
    .await;
    let broken = serve(vec![("/manifest.json", ok(&subs("quebrado")))]).await;
    let c = client(2000);
    let addons = [
        c.install(&broken.url("/manifest.json")).await.unwrap(),
        c.install(&good.url("/manifest.json")).await.unwrap(),
    ];
    let extra = [("filename", "Serie.mkv"), ("videoSize", "99")];
    let found = c
        .subtitles_from_all(&addons, "series", "tt1:1:2", &extra)
        .await;
    assert_eq!(found.len(), 2);
    assert!(found[0].1.is_empty());
    let langs: Vec<_> = found[1].1.iter().map(|s| s.lang.as_str()).collect();
    assert_eq!(langs, ["pob", "eng"]);

    let file = c.subtitle_file(&good.url("/legenda.srt")).await.unwrap();
    assert!(String::from_utf8(file).unwrap().contains("-->"));
}
