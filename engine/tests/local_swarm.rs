//! Teste de ponta a ponta sem internet: um "seeder" librqbit nesta mesma
//! máquina compartilha um arquivo; o Engine do Voltz baixa os metadados
//! e os dados dele e serve o vídeo pelo servidor de streaming local.

use std::net::{Ipv4Addr, SocketAddr};
use std::time::Duration;

use librqbit::spawn_utils::BlockingSpawner;
use librqbit::{
    create_torrent, AddTorrent, AddTorrentOptions, CreateTorrentOptions, ListenerOptions, Session,
    SessionOptions,
};
use trackerboost_engine::{Engine, EngineConfig, OpenRequest};

const SIZE: usize = 3 * 1024 * 1024 + 12_345; // tamanho "quebrado" de propósito

fn content() -> Vec<u8> {
    (0..SIZE).map(|i| ((i * 31 + i / 7) % 251) as u8).collect()
}

#[tokio::test(flavor = "multi_thread", worker_threads = 4)]
async fn baixa_de_um_seeder_local_e_serve_com_range() {
    // O librqbit exige sockets IPv6 (veja Engine::start). Em máquinas sem
    // IPv6 no kernel, o teste é pulado em vez de falhar pelo motivo errado.
    if std::net::UdpSocket::bind("[::]:0").is_err() {
        eprintln!("PULADO: este sistema não tem suporte a IPv6, que o librqbit exige");
        return;
    }
    let seed_dir = tempfile::tempdir().unwrap();
    let leech_dir = tempfile::tempdir().unwrap();
    let file = seed_dir.path().join("Filme.Teste.2026.mp4");
    std::fs::write(&file, content()).unwrap();

    // 1) Cria o .torrent do arquivo.
    let created = create_torrent(
        &file,
        CreateTorrentOptions {
            name: None,
            trackers: vec![],
            piece_length: Some(256 * 1024),
        },
        &BlockingSpawner::new(2),
    )
    .await
    .unwrap();
    let info_hash = created.info_hash().as_string();
    let torrent_bytes = created.as_bytes().unwrap();

    // 2) Seeder: sem DHT, sem UPnP, escutando só em 127.0.0.1.
    let seeder = Session::new_with_opts(
        seed_dir.path().to_path_buf(),
        SessionOptions {
            dht: None,
            ipv4_only: true,
            disable_local_service_discovery: true,
            listen: Some(ListenerOptions {
                listen_addr: (Ipv4Addr::LOCALHOST, 0).into(),
                enable_upnp_port_forwarding: false,
                ipv4_only: true,
                ..ListenerOptions::default()
            }),
            ..SessionOptions::default()
        },
    )
    .await
    .unwrap();
    let seeding = seeder
        .add_torrent(
            AddTorrent::from_bytes(torrent_bytes),
            Some(AddTorrentOptions {
                overwrite: true,
                output_folder: Some(seed_dir.path().to_string_lossy().into_owned()),
                ..AddTorrentOptions::default()
            }),
        )
        .await
        .unwrap()
        .into_handle()
        .unwrap();
    seeding.wait_until_initialized().await.unwrap();
    assert!(
        seeding.stats().finished,
        "o seeder precisa ter o arquivo inteiro"
    );
    // announce_port() fica vazio quando a sessão só escuta em 127.0.0.1 (não há
    // o que anunciar para fora); o endereço real do socket está em listen_addr().
    let seed_port = seeder
        .listen_addr()
        .expect("seeder sem socket de escuta")
        .port();
    let seed_addr: SocketAddr = (Ipv4Addr::LOCALHOST, seed_port).into();

    // 3) Engine do Voltz, só com o seeder como par conhecido.
    let engine = Engine::start(EngineConfig {
        dht: false,
        upnp: false,
        ..EngineConfig::new(leech_dir.path())
    })
    .await
    .unwrap();
    let opened = tokio::time::timeout(
        Duration::from_secs(30),
        engine.open(&OpenRequest {
            info_hash: info_hash.clone(),
            initial_peers: vec![seed_addr],
            max_added: 30,
            ..OpenRequest::default()
        }),
    )
    .await
    .expect("metadados devem chegar do seeder local")
    .unwrap();
    assert_eq!(opened.file_idx, 0);
    assert_eq!(opened.file_len, SIZE as u64);
    assert!(opened.file_name.ends_with(".mp4"));

    let http = reqwest::Client::builder().no_proxy().build().unwrap();
    let expected = content();

    // 4) Arquivo inteiro, como um player começando do zero.
    let full = tokio::time::timeout(Duration::from_secs(60), async {
        http.get(&opened.stream_url).send().await.unwrap()
    })
    .await
    .unwrap();
    assert_eq!(full.status(), 200);
    assert_eq!(full.headers()["content-type"], "video/mp4");
    assert_eq!(full.headers()["accept-ranges"], "bytes");
    let body = full.bytes().await.unwrap();
    assert_eq!(body.len(), SIZE);
    assert!(body == expected, "conteúdo baixado difere do original");

    // 5) Range: o que o player faz ao avançar o vídeo.
    let part = http
        .get(&opened.stream_url)
        .header("range", "bytes=1000000-1000999")
        .send()
        .await
        .unwrap();
    assert_eq!(part.status(), 206);
    assert_eq!(
        part.headers()["content-range"],
        format!("bytes 1000000-1000999/{SIZE}").as_str()
    );
    assert_eq!(
        &part.bytes().await.unwrap()[..],
        &expected[1_000_000..1_001_000]
    );

    let tail = http
        .get(&opened.stream_url)
        .header("range", "bytes=-10")
        .send()
        .await
        .unwrap();
    assert_eq!(&tail.bytes().await.unwrap()[..], &expected[SIZE - 10..]);

    let beyond = http
        .get(&opened.stream_url)
        .header("range", format!("bytes={SIZE}-"))
        .send()
        .await
        .unwrap();
    assert_eq!(beyond.status(), 416);

    let head = http.head(&opened.stream_url).send().await.unwrap();
    assert_eq!(head.status(), 200);
    assert_eq!(head.headers()["content-length"], SIZE.to_string().as_str());

    // 6) Token errado não revela nada.
    let token_pos = opened.stream_url.find("127.0.0.1:").unwrap();
    let path_start = opened.stream_url[token_pos..].find('/').unwrap() + token_pos + 1;
    let mut wrong = opened.stream_url.clone();
    wrong.replace_range(path_start..path_start + 32, &"0".repeat(32));
    assert_eq!(http.get(&wrong).send().await.unwrap().status(), 404);

    // 7) Estatísticas reais saíram do librqbit.
    let snap = engine.snapshot(&opened.hash).unwrap();
    assert_eq!(snap.total_bytes, SIZE as u64);
    assert_eq!(snap.progress_bytes, SIZE as u64);
    assert!(snap.peers_seen >= 1, "{snap:?}");

    engine.close(&opened.hash, true).await.unwrap();
    engine.shutdown().await;
    seeder.stop().await;
}

/// Temporada num torrent só: com o episódio 1 aberto, abrir o 2 precisa baixar o
/// arquivo do 2.
#[tokio::test(flavor = "multi_thread", worker_threads = 4)]
async fn segundo_episodio_do_mesmo_torrent() {
    if std::net::UdpSocket::bind("[::]:0").is_err() {
        eprintln!("PULADO: este sistema não tem suporte a IPv6, que o librqbit exige");
        return;
    }
    let seed_dir = tempfile::tempdir().unwrap();
    let leech_dir = tempfile::tempdir().unwrap();
    let season = seed_dir.path().join("Serie.S01");
    std::fs::create_dir(&season).unwrap();
    let second: Vec<u8> = content().iter().map(|b| b ^ 0x5a).collect();
    std::fs::write(season.join("S01E01.mp4"), content()).unwrap();
    std::fs::write(season.join("S01E02.mp4"), &second).unwrap();
    let subtitle = "1\n00:00:01,000 --> 00:00:02,000\nNão é?\n".repeat(9000);
    std::fs::write(season.join("legenda.S01E02.pt-BR.srt"), &subtitle).unwrap();
    let created = create_torrent(
        &season,
        CreateTorrentOptions {
            name: None,
            trackers: vec![],
            piece_length: Some(256 * 1024),
        },
        &BlockingSpawner::new(2),
    )
    .await
    .unwrap();
    let info_hash = created.info_hash().as_string();
    let seeder = Session::new_with_opts(
        seed_dir.path().to_path_buf(),
        SessionOptions {
            dht: None,
            ipv4_only: true,
            disable_local_service_discovery: true,
            listen: Some(ListenerOptions {
                listen_addr: (Ipv4Addr::LOCALHOST, 0).into(),
                enable_upnp_port_forwarding: false,
                ipv4_only: true,
                ..ListenerOptions::default()
            }),
            ..SessionOptions::default()
        },
    )
    .await
    .unwrap();
    let seeding = seeder
        .add_torrent(
            AddTorrent::from_bytes(created.as_bytes().unwrap()),
            Some(AddTorrentOptions {
                overwrite: true,
                output_folder: Some(season.to_string_lossy().into_owned()),
                ..AddTorrentOptions::default()
            }),
        )
        .await
        .unwrap()
        .into_handle()
        .unwrap();
    seeding.wait_until_initialized().await.unwrap();
    assert!(seeding.stats().finished);
    let seed_addr: SocketAddr = (Ipv4Addr::LOCALHOST, seeder.listen_addr().unwrap().port()).into();

    let engine = Engine::start(EngineConfig {
        dht: false,
        upnp: false,
        ..EngineConfig::new(leech_dir.path())
    })
    .await
    .unwrap();
    let request = |i: usize| OpenRequest {
        info_hash: info_hash.clone(),
        initial_peers: vec![seed_addr],
        file_idx: Some(i),
        max_added: 30,
        ..OpenRequest::default()
    };
    let http = reqwest::Client::builder().no_proxy().build().unwrap();
    // (com o anterior ainda aberto, depois com ele fechado, como o app faz)
    for reopen in [false, true] {
        let first = engine.open(&request(0)).await.unwrap();
        if reopen {
            engine.close(&first.hash, true).await.unwrap();
        }
        let next = tokio::time::timeout(Duration::from_secs(30), engine.open(&request(1)))
            .await
            .expect("o segundo episódio precisa abrir")
            .unwrap();
        assert_eq!(next.file_idx, 1);
        let selected = engine.snapshot(&next.hash).unwrap().total_bytes;
        assert!(selected < 2 * SIZE as u64, "só um episódio selecionado");
        // A legenda solta do episódio, pedida com o vídeo ainda por baixar.
        let found = engine.subtitle_files(&next.hash, next.file_idx);
        assert_eq!(found.len(), 1, "{found:?}");
        let text = engine
            .read_subtitle(&next.hash, 1, found[0].0, Duration::from_secs(30))
            .await
            .unwrap();
        assert!(text == subtitle.as_bytes(), "a legenda veio diferente");
        // O código do vídeo, também antes de ele estar baixado.
        let code = engine
            .video_hash(&next.hash, 1, Duration::from_secs(30))
            .await;
        let edge = 64 * 1024;
        let expected = trackerboost_engine::open_subtitles_hash(
            second.len() as u64,
            &second[..edge],
            &second[second.len() - edge..],
        );
        assert_eq!(code, Some(expected));
        let body = tokio::time::timeout(Duration::from_secs(60), async {
            let r = http.get(&next.stream_url).send().await.unwrap();
            r.bytes().await.unwrap()
        })
        .await
        .unwrap();
        assert!(body[..] == second[..], "veio outro arquivo");
        engine.close(&next.hash, true).await.unwrap();
    }
    engine.shutdown().await;
    seeder.stop().await;
}

/// A prévia da barra de tempo: na parte que falta ela é recusada na hora (sem
/// segurar o player nem pedir nada), e a busca traz só a peça daquele ponto.
#[tokio::test(flavor = "multi_thread", worker_threads = 4)]
async fn previa_nao_espera_e_busca_so_a_peca() {
    if std::net::UdpSocket::bind("[::]:0").is_err() {
        eprintln!("PULADO: este sistema não tem suporte a IPv6, que o librqbit exige");
        return;
    }
    const BIG: usize = 48 * 1024 * 1024;
    let seed_dir = tempfile::tempdir().unwrap();
    let leech_dir = tempfile::tempdir().unwrap();
    let file = seed_dir.path().join("Filme.Grande.2026.mp4");
    let bytes: Vec<u8> = (0..BIG).map(|i| ((i * 31 + i / 7) % 251) as u8).collect();
    std::fs::write(&file, &bytes).unwrap();
    let created = create_torrent(
        &file,
        CreateTorrentOptions {
            name: None,
            trackers: vec![],
            piece_length: Some(256 * 1024),
        },
        &BlockingSpawner::new(2),
    )
    .await
    .unwrap();
    let info_hash = created.info_hash().as_string();
    let seeder = Session::new_with_opts(
        seed_dir.path().to_path_buf(),
        SessionOptions {
            dht: None,
            ipv4_only: true,
            disable_local_service_discovery: true,
            listen: Some(ListenerOptions {
                listen_addr: (Ipv4Addr::LOCALHOST, 0).into(),
                enable_upnp_port_forwarding: false,
                ipv4_only: true,
                ..ListenerOptions::default()
            }),
            ..SessionOptions::default()
        },
    )
    .await
    .unwrap();
    let seeding = seeder
        .add_torrent(
            AddTorrent::from_bytes(created.as_bytes().unwrap()),
            Some(AddTorrentOptions {
                overwrite: true,
                output_folder: Some(seed_dir.path().to_string_lossy().into_owned()),
                ..AddTorrentOptions::default()
            }),
        )
        .await
        .unwrap()
        .into_handle()
        .unwrap();
    seeding.wait_until_initialized().await.unwrap();
    let seed_addr: SocketAddr = (Ipv4Addr::LOCALHOST, seeder.listen_addr().unwrap().port()).into();

    // Internet lenta: o arquivo inteiro levaria uns 50 s.
    let engine = Engine::start(EngineConfig {
        dht: false,
        upnp: false,
        download_bps: Some(1024 * 1024),
        ..EngineConfig::new(leech_dir.path())
    })
    .await
    .unwrap();
    let opened = tokio::time::timeout(
        Duration::from_secs(30),
        engine.open(&OpenRequest {
            info_hash: info_hash.clone(),
            initial_peers: vec![seed_addr],
            max_added: 30,
            ..OpenRequest::default()
        }),
    )
    .await
    .unwrap()
    .unwrap();
    let hash = opened.hash;

    let at = BIG - 5_000_000;
    let preview = format!("{}?preview", opened.stream_url);
    let http = reqwest::Client::builder().no_proxy().build().unwrap();
    let ask = || async {
        let sent = http
            .get(&preview)
            .header("range", format!("bytes={at}-{}", at + 999))
            .send()
            .await?;
        sent.bytes().await
    };
    // Sem nada anotado, não há o que buscar.
    assert!(!engine.preview_fetch(&hash, Duration::from_secs(5)).await);

    let refused = tokio::time::timeout(Duration::from_secs(2), ask()).await;
    assert!(refused.expect("não pode esperar a peça").is_err());
    assert!(engine.preview_missed());

    // Mudou de ponto no meio da busca: ela para.
    let (gave_up, _) = tokio::join!(
        engine.preview_fetch(&hash, Duration::from_secs(20)),
        async {
            tokio::task::yield_now().await;
            engine.preview_clear();
        }
    );
    assert!(!gave_up);

    // De novo, agora esperando a peça chegar.
    assert!(ask().await.is_err());
    assert!(engine.preview_fetch(&hash, Duration::from_secs(20)).await);
    assert!(ask().await.unwrap()[..] == bytes[at..at + 1000]);
    assert!(!engine.preview_missed());
    let progress = engine.snapshot(&hash).unwrap().progress_bytes;
    assert!(
        progress < BIG as u64 / 2,
        "veio mais do que a peça: {progress}"
    );
    engine.close(&hash, true).await.unwrap();
}
