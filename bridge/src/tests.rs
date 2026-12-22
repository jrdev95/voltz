//! Chama a API da ponte como o Dart chamaria (mesmas funções async).
//! Um único teste: o estado da ponte (runtime e atualizador) é global ao processo.

use crate::api::{app, trackers};

#[test]
#[ignore] // usa a internet; rode com `cargo test -p rust_lib_app -- --ignored`
fn status_e_atualizacao_pela_ponte() {
    let dir = std::env::temp_dir().join(format!("tb-bridge-{}", std::process::id()));
    std::env::set_var("VOLTZ_DATA", &dir);
    assert_eq!(app::data_dir(), dir.to_string_lossy());

    // Executor qualquer (como o do flutter_rust_bridge): a ponte usa o próprio Tokio por dentro.
    let rt = tokio::runtime::Builder::new_current_thread()
        .build()
        .unwrap();

    let before = rt.block_on(trackers::tracker_status()).unwrap();
    assert_eq!(before.total, 0, "primeira execução: sem lista salva");
    assert!(before.update_due);

    let after = rt.block_on(trackers::update_trackers()).unwrap();
    println!(
        "total: {} trackers, {} descartados",
        after.total, after.discarded
    );
    for s in &after.sources {
        println!(
            "  {:<18} ok={} +{} {:?}",
            s.name, s.ok, s.new_trackers, s.error
        );
    }
    assert!(after.total >= 5);
    assert!(after.last_success.is_some());
    assert!(!after.update_due);

    let _ = std::fs::remove_dir_all(dir);
}

#[test]
fn opcoes_de_trackers_por_video() {
    use crate::state::TrackerPreset;
    for p in [
        TrackerPreset::Light,
        TrackerPreset::Balanced,
        TrackerPreset::Max,
    ] {
        assert_eq!(TrackerPreset::parse(p.as_str()), Some(p));
    }
    assert_eq!(TrackerPreset::parse("turbo"), None);
}

#[test]
fn trailer_e_elenco_do_meta() {
    let meta: trackerboost_addons::Meta = serde_json::from_str(
        r#"{"id":"tt1","type":"series","name":"X","cast":["A","B"],"director":["D"],
            "trailers":[{"source":"antigo","type":"Trailer"}],
            "trailerStreams":[{"title":"T","ytId":"novo"}]}"#,
    )
    .unwrap();
    let d = crate::api::catalog::detail_for_test(meta);
    assert_eq!(d.cast, ["A", "B"]);
    assert_eq!(d.director, ["D"]);
    assert_eq!(
        d.trailer_yt_id.as_deref(),
        Some("novo"),
        "trailerStreams tem prioridade"
    );
}
