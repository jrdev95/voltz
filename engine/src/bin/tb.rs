//! `tb`: programa de terminal da etapa 5.
//!
//!   tb play  --hash <infohash> [--file N] [--source tracker:...]... [--sem-extras]
//!   tb bench --hash <infohash> [--file N] [--source ...]... [--segundos 60] [--rodadas 1]
//!   tb versus --hash <infohash> [--file N] [--source ...]... [--segundos 90] [--rodadas 3]
//!             [--stremio http://127.0.0.1:11470]
//!     Mesmo torrent no motor do Voltz (como o app usa) e no servidor de
//!     streaming do Stremio (abra o Stremio antes), medindo os dois pelo stream.
//!
//! Opções comuns: --max N (trackers extras por torrent, padrão 60), --utp, --sem-upnp,
//! --atualizar (baixa a lista de trackers agora, sem esperar 24 h), --dir PASTA

use std::path::PathBuf;
use std::sync::Arc;
use std::time::{Duration, Instant};

use anyhow::{bail, Context};
use trackerboost_core::magnet::InfoHash;
use trackerboost_engine::{Engine, EngineConfig, OpenRequest, Snapshot};
use trackerboost_updater::fetch::HttpFetcher;
use trackerboost_updater::store::Store;
use trackerboost_updater::{Config, Updater};
use url::Url;

struct Args {
    command: String,
    hash: String,
    file: Option<usize>,
    sources: Vec<String>,
    no_extras: bool,
    max: usize,
    seconds: u64,
    rounds: usize,
    utp: bool,
    upnp: bool,
    force_update: bool,
    dir: PathBuf,
    stremio: String,
}

fn parse_args() -> anyhow::Result<Args> {
    let mut it = std::env::args().skip(1);
    let command = it.next().unwrap_or_default();
    if !matches!(command.as_str(), "play" | "bench" | "versus") {
        bail!(
            "uso: tb play|bench|versus --hash <infohash> [opções]  (veja o topo de src/bin/tb.rs)"
        );
    }
    let mut a = Args {
        command,
        hash: String::new(),
        file: None,
        sources: Vec::new(),
        no_extras: false,
        max: 60,
        seconds: 60,
        rounds: 1,
        utp: false,
        upnp: true,
        force_update: false,
        dir: std::env::temp_dir().join("voltz"),
        stremio: "http://127.0.0.1:11470".into(),
    };
    while let Some(flag) = it.next() {
        let mut value = || {
            it.next()
                .with_context(|| format!("{flag} precisa de um valor"))
        };
        match flag.as_str() {
            "--hash" => a.hash = value()?,
            "--file" => a.file = Some(value()?.parse()?),
            "--source" => a.sources.push(value()?),
            "--max" => a.max = value()?.parse()?,
            "--segundos" => a.seconds = value()?.parse()?,
            "--rodadas" => a.rounds = value()?.parse()?,
            "--dir" => a.dir = value()?.into(),
            "--sem-extras" => a.no_extras = true,
            "--utp" => a.utp = true,
            "--sem-upnp" => a.upnp = false,
            "--atualizar" => a.force_update = true,
            "--stremio" => a.stremio = value()?.trim_end_matches('/').to_owned(),
            other => bail!("opção desconhecida: {other}"),
        }
    }
    InfoHash::parse(&a.hash).context("--hash inválido ou ausente")?;
    Ok(a)
}

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    let args = parse_args()?;
    let trackers = load_trackers(&args).await?;
    match args.command.as_str() {
        "play" => play(&args, trackers).await,
        "versus" => versus::run(&args, trackers).await,
        _ => bench(&args, trackers).await,
    }
}

/// Lista do Voltz: do cache, atualizando se já passou o intervalo.
async fn load_trackers(args: &Args) -> anyhow::Result<Vec<Url>> {
    let store = Store::open(args.dir.join("trackers")).await?;
    let fetcher = HttpFetcher::new(Duration::from_secs(20), 1 << 20)?;
    let updater = Updater::load(Config::default(), fetcher, store).await?;
    if args.force_update || updater.is_due(trackerboost_updater::updater::now_unix()) {
        match updater.update_now().await {
            Ok(o) => {
                println!(
                    "lista de trackers atualizada: {} trackers únicos",
                    o.trackers
                );
                for s in &o.sources {
                    match &s.error {
                        None => println!("  {:<18} +{} novos", s.name, s.new_trackers),
                        Some(e) => println!("  {:<18} falhou ({e})", s.name),
                    }
                }
            }
            Err(e) => println!("aviso: não deu para atualizar a lista ({e}); usando o cache"),
        }
    }
    let list = updater.trackers().as_ref().clone();
    println!("trackers do Voltz disponíveis: {}", list.len());
    Ok(list)
}

fn engine_config(args: &Args, dir: PathBuf) -> EngineConfig {
    EngineConfig {
        utp: args.utp,
        upnp: args.upnp,
        ..EngineConfig::new(dir)
    }
}

fn request(args: &Args, trackers: &[Url], with_extras: bool) -> OpenRequest {
    OpenRequest {
        info_hash: args.hash.clone(),
        sources: args.sources.clone(),
        name: None,
        file_idx: args.file,
        extra_trackers: if with_extras {
            trackers.to_vec()
        } else {
            Vec::new()
        },
        max_added: args.max,
        initial_peers: Vec::new(),
    }
}

// ---------------- play ----------------

async fn play(args: &Args, trackers: Vec<Url>) -> anyhow::Result<()> {
    let engine = Engine::start(engine_config(args, args.dir.join("cache"))).await?;
    println!("buscando metadados do torrent...");
    let opened = engine
        .open(&request(args, &trackers, !args.no_extras))
        .await?;
    println!(
        "\narquivo: {} ({:.1} GB)\ntrackers: {} do addon + {} do Voltz\nmetadados em {:.1} s",
        opened.file_name,
        opened.file_len as f64 / 1e9,
        opened.trackers_from_addon,
        opened.trackers_added,
        opened.time_to_metadata.as_secs_f64()
    );
    println!(
        "\nabra no player:\n  mpv \"{}\"\n  (ou VLC: Mídia > Abrir fluxo de rede)\n",
        opened.stream_url
    );
    println!("Ctrl+C para encerrar.\n");

    let mut tick = tokio::time::interval(Duration::from_secs(2));
    loop {
        tokio::select! {
            _ = tick.tick() => {
                if let Some(s) = engine.snapshot(&opened.hash) {
                    println!(
                        "pares: {} conectados ({} seeders), {} descobertos | {:.2} MiB/s | {:.1}%",
                        s.peers_live, s.peers_seeders, s.peers_seen, s.down_mbps,
                        100.0 * s.progress_bytes as f64 / s.total_bytes.max(1) as f64
                    );
                }
            }
            _ = tokio::signal::ctrl_c() => break,
        }
    }
    println!("encerrando e limpando o cache...");
    let _ = engine.close(&opened.hash, true).await;
    engine.shutdown().await;
    Ok(())
}

// ---------------- bench ----------------

/// Leitura de vídeo: quanto tempo até o player receber o 1º byte e os primeiros 4 MiB.
const READ_TARGET: u64 = 4 << 20;

#[derive(Debug, Default, Clone)]
struct Measure {
    metadata: Option<Duration>,
    first_peer: Option<Duration>,
    five_peers: Option<Duration>,
    first_byte: Option<Duration>,
    four_mib: Option<Duration>,
    peak_live: u32,
    peak_seen: u32,
    trackers: usize,
    error: Option<String>,
}

async fn bench(args: &Args, trackers: Vec<Url>) -> anyhow::Result<()> {
    if trackers.is_empty() {
        bail!("a lista de trackers está vazia; sem ela não há o que comparar");
    }
    let hash = InfoHash::parse(&args.hash)?;
    println!(
        "\nbench: {} rodada(s) de {} s por modo, mesmo torrent ({hash})\n",
        args.rounds, args.seconds
    );

    let mut without = Vec::new();
    let mut with = Vec::new();
    for round in 0..args.rounds {
        // Alterna a ordem para nenhum modo sempre se beneficiar de ir depois.
        let order = if round % 2 == 0 {
            [false, true]
        } else {
            [true, false]
        };
        for with_extras in order {
            let label = if with_extras {
                "COM extras"
            } else {
                "SEM extras"
            };
            println!("— rodada {} / {label} —", round + 1);
            let m = run_once(args, &trackers, &hash, with_extras, round).await;
            if let Some(e) = &m.error {
                println!("  erro: {e}");
            }
            if with_extras {
                with.push(m)
            } else {
                without.push(m)
            }
            // Pausa curta para o sistema liberar as conexões da rodada anterior.
            tokio::time::sleep(Duration::from_secs(3)).await;
        }
    }
    print_table(&without, &with, args);
    Ok(())
}

async fn run_once(
    args: &Args,
    trackers: &[Url],
    hash: &InfoHash,
    with_extras: bool,
    round: usize,
) -> Measure {
    let dir = args.dir.join("bench").join(format!(
        "{}-{round}",
        if with_extras { "com" } else { "sem" }
    ));
    let _ = tokio::fs::remove_dir_all(&dir).await;
    let mut m = Measure::default();

    let engine = match Engine::start(engine_config(args, dir.clone())).await {
        Ok(e) => Arc::new(e),
        Err(e) => {
            m.error = Some(format!("{e:#}"));
            return m;
        }
    };
    let t0 = Instant::now();
    let deadline = t0 + Duration::from_secs(args.seconds);

    let req = request(args, trackers, with_extras);
    let opener = {
        let engine = engine.clone();
        tokio::spawn(async move { engine.open(&req).await })
    };
    let mut opener = Some(opener);
    let mut reader: Option<tokio::task::JoinHandle<(Option<Duration>, Option<Duration>)>> = None;
    let mut last_print = Instant::now();

    while Instant::now() < deadline {
        tokio::time::sleep(Duration::from_millis(250)).await;

        if opener.as_ref().is_some_and(|o| o.is_finished()) {
            match opener.take().unwrap().await {
                Ok(Ok(opened)) => {
                    m.metadata = Some(opened.time_to_metadata);
                    m.trackers = opened.trackers_from_addon + opened.trackers_added;
                    println!(
                        "  metadados em {:.1} s, {} trackers, arquivo {}",
                        opened.time_to_metadata.as_secs_f64(),
                        m.trackers,
                        opened.file_name
                    );
                    reader = Some(tokio::spawn(read_like_player(opened.stream_url, t0)));
                }
                Ok(Err(e)) => m.error = Some(format!("{e:#}")),
                Err(e) => m.error = Some(e.to_string()),
            }
        }

        if let Some(s) = engine.snapshot(hash) {
            track(&mut m, &s, t0.elapsed());
            if last_print.elapsed() >= Duration::from_secs(5) {
                last_print = Instant::now();
                println!(
                    "  {:>3.0} s: {} pares conectados, {} descobertos, {:.2} MiB/s",
                    t0.elapsed().as_secs_f64(),
                    s.peers_live,
                    s.peers_seen,
                    s.down_mbps
                );
            }
        }
    }

    if let Some(r) = reader {
        if r.is_finished() {
            if let Ok((fb, four)) = r.await {
                m.first_byte = fb;
                m.four_mib = four;
            }
        } else {
            r.abort();
        }
    }
    let fmt = |d: Option<Duration>| {
        d.map(|d| format!("{:.1} s", d.as_secs_f64()))
            .unwrap_or_else(|| "não chegou".into())
    };
    println!(
        "  vídeo: 1º byte em {}, 4 MiB em {} | pico: {} pares conectados",
        fmt(m.first_byte),
        fmt(m.four_mib),
        m.peak_live
    );
    if let Some(o) = opener {
        o.abort();
        m.error
            .get_or_insert_with(|| "metadados não chegaram dentro do tempo".into());
    }
    match Arc::try_unwrap(engine) {
        Ok(e) => e.shutdown().await,
        Err(_) => tokio::time::sleep(Duration::from_millis(200)).await,
    }
    let _ = tokio::fs::remove_dir_all(&dir).await;
    m
}

fn track(m: &mut Measure, s: &Snapshot, t: Duration) {
    m.peak_live = m.peak_live.max(s.peers_live);
    m.peak_seen = m.peak_seen.max(s.peers_seen);
    if s.peers_live >= 1 && m.first_peer.is_none() {
        m.first_peer = Some(t);
    }
    if s.peers_live >= 5 && m.five_peers.is_none() {
        m.five_peers = Some(t);
    }
}

/// Lê o stream do mesmo jeito que um player: GET simples, do início.
async fn read_like_player(url: String, t0: Instant) -> (Option<Duration>, Option<Duration>) {
    let Ok(client) = reqwest::Client::builder().no_proxy().build() else {
        return (None, None);
    };
    let Ok(mut resp) = client.get(&url).send().await else {
        return (None, None);
    };
    let (mut first, mut read) = (None, 0u64);
    while let Ok(Some(chunk)) = resp.chunk().await {
        if first.is_none() && !chunk.is_empty() {
            first = Some(t0.elapsed());
        }
        read += chunk.len() as u64;
        if read >= READ_TARGET {
            return (first, Some(t0.elapsed()));
        }
    }
    (first, None)
}

// ---------------- relatório ----------------

fn median_d(v: &[Option<Duration>]) -> Option<Duration> {
    let mut ok: Vec<Duration> = v.iter().flatten().copied().collect();
    if ok.len() * 2 <= v.len() {
        return None; // falhou na maioria das rodadas
    }
    ok.sort();
    Some(ok[ok.len() / 2])
}

fn median_n(v: &[u32]) -> u32 {
    let mut s = v.to_vec();
    s.sort_unstable();
    s.get(s.len() / 2).copied().unwrap_or(0)
}

fn print_table(without: &[Measure], with: &[Measure], args: &Args) {
    let d = |f: fn(&Measure) -> Option<Duration>, v: &[Measure]| {
        median_d(&v.iter().map(f).collect::<Vec<_>>())
            .map(|x| format!("{:.1} s", x.as_secs_f64()))
            .unwrap_or_else(|| "não chegou".into())
    };
    let n = |f: fn(&Measure) -> u32, v: &[Measure]| {
        median_n(&v.iter().map(f).collect::<Vec<_>>()).to_string()
    };
    let rows: [(&str, String, String); 8] = [
        (
            "trackers usados",
            n(|m| m.trackers as u32, without),
            n(|m| m.trackers as u32, with),
        ),
        (
            "metadados do torrent",
            d(|m| m.metadata, without),
            d(|m| m.metadata, with),
        ),
        (
            "1º par conectado",
            d(|m| m.first_peer, without),
            d(|m| m.first_peer, with),
        ),
        (
            "5 pares conectados",
            d(|m| m.five_peers, without),
            d(|m| m.five_peers, with),
        ),
        (
            "1º byte do vídeo",
            d(|m| m.first_byte, without),
            d(|m| m.first_byte, with),
        ),
        (
            "4 MiB do vídeo",
            d(|m| m.four_mib, without),
            d(|m| m.four_mib, with),
        ),
        (
            "pico de pares conectados",
            n(|m| m.peak_live, without),
            n(|m| m.peak_live, with),
        ),
        (
            "pares descobertos (pico)",
            n(|m| m.peak_seen, without),
            n(|m| m.peak_seen, with),
        ),
    ];
    println!(
        "\n=== resultado (mediana de {} rodada(s), janela de {} s) ===",
        args.rounds, args.seconds
    );
    println!("{:<26} {:>14} {:>14}", "", "SEM extras", "COM extras");
    for (label, a, b) in rows {
        println!("{label:<26} {a:>14} {b:>14}");
    }
    println!("\nTempos menores e números de pares maiores = melhor.");
    if args.rounds < 3 {
        println!("Uma rodada varia muito com o enxame; para uma conclusão firme use --rodadas 3 ou mais.");
    }
}

// ---------------- versus (Voltz x Stremio) ----------------

mod versus {
    use super::*;

    /// O que se mede nos dois, do mesmo jeito: pelo stream HTTP, como um player.
    #[derive(Debug, Default, Clone)]
    pub struct StreamMeasure {
        pub first_byte: Option<Duration>,
        pub four_mib: Option<Duration>,
        /// Avanço para o meio do arquivo: até o 1º byte e até 1 MiB.
        pub seek_first_byte: Option<Duration>,
        pub seek_one_mib: Option<Duration>,
        /// Velocidade de leitura depois do avanço até o fim da janela (MiB/s).
        pub sustained_mibs: Option<f64>,
        pub peak_peers: Option<u32>,
        pub error: Option<String>,
    }

    pub async fn run(args: &Args, trackers: Vec<Url>) -> anyhow::Result<()> {
        let hash = InfoHash::parse(&args.hash)?;
        let client = reqwest::Client::builder().no_proxy().build()?;
        // O Stremio está aberto?
        if client
            .get(format!("{}/stats.json", args.stremio))
            .timeout(Duration::from_secs(3))
            .send()
            .await
            .is_err()
        {
            bail!(
                "o servidor do Stremio não respondeu em {} — abra o Stremio (ele sobe o servidor) e tente de novo",
                args.stremio
            );
        }
        let window = if args.seconds == 60 { 90 } else { args.seconds };
        println!(
            "\nversus: {} rodada(s) de {window} s por motor, torrent {hash}\n\
             Voltz como no app: TCP+uTP, até 200 pares, {} trackers extras.\n",
            args.rounds,
            trackers.len().min(args.max)
        );

        let mut file_idx = args.file;
        let mut ours = Vec::new();
        let mut theirs = Vec::new();
        for round in 0..args.rounds {
            // A 1ª rodada começa pelo nosso (descobre o arquivo); depois alterna.
            let order = if round % 2 == 0 {
                [true, false]
            } else {
                [false, true]
            };
            for is_ours in order {
                if is_ours {
                    println!("— rodada {} / Voltz —", round + 1);
                    let (m, idx) = run_ours(args, &trackers, round, window).await;
                    file_idx = file_idx.or(idx);
                    report(&m);
                    ours.push(m);
                } else {
                    println!("— rodada {} / Stremio —", round + 1);
                    let Some(idx) = file_idx else {
                        println!("  pulado: não deu para descobrir o arquivo (use --file N)");
                        continue;
                    };
                    let m = run_stremio(args, &client, &hash, idx, window).await;
                    report(&m);
                    theirs.push(m);
                }
                tokio::time::sleep(Duration::from_secs(3)).await;
            }
        }
        print_versus(&ours, &theirs, args.rounds, window);
        Ok(())
    }

    async fn run_ours(
        args: &Args,
        trackers: &[Url],
        round: usize,
        window: u64,
    ) -> (StreamMeasure, Option<usize>) {
        let dir = args.dir.join("versus").join(format!("tb-{round}"));
        let _ = tokio::fs::remove_dir_all(&dir).await;
        let mut m = StreamMeasure::default();
        let cfg = EngineConfig {
            utp: true,
            peer_limit: Some(200),
            upnp: args.upnp,
            ..EngineConfig::new(dir.clone())
        };
        let engine = match Engine::start(cfg).await {
            Ok(e) => Arc::new(e),
            Err(e) => {
                m.error = Some(format!("{e:#}"));
                return (m, None);
            }
        };
        let t0 = Instant::now();
        let deadline = t0 + Duration::from_secs(window);
        let opened = tokio::time::timeout(
            Duration::from_secs(window),
            engine.open(&request(args, trackers, true)),
        )
        .await;
        let mut idx = None;
        match opened {
            Ok(Ok(o)) => {
                idx = Some(o.file_idx);
                let peers = Arc::new(std::sync::atomic::AtomicU32::new(0));
                let sampler = {
                    let (engine, peers, h) = (engine.clone(), peers.clone(), o.hash);
                    tokio::spawn(async move {
                        loop {
                            if let Some(s) = engine.snapshot(&h) {
                                peers.fetch_max(s.peers_live, std::sync::atomic::Ordering::Relaxed);
                            }
                            tokio::time::sleep(Duration::from_millis(500)).await;
                        }
                    })
                };
                m = measure_stream(&o.stream_url, t0, deadline).await;
                sampler.abort();
                m.peak_peers = Some(peers.load(std::sync::atomic::Ordering::Relaxed));
                let _ = engine.close(&o.hash, true).await;
            }
            Ok(Err(e)) => m.error = Some(format!("{e:#}")),
            Err(_) => m.error = Some("metadados não chegaram dentro do tempo".into()),
        }
        match Arc::try_unwrap(engine) {
            Ok(e) => e.shutdown().await,
            Err(_) => tokio::time::sleep(Duration::from_millis(200)).await,
        }
        let _ = tokio::fs::remove_dir_all(&dir).await;
        (m, idx)
    }

    async fn run_stremio(
        args: &Args,
        client: &reqwest::Client,
        hash: &InfoHash,
        file_idx: usize,
        window: u64,
    ) -> StreamMeasure {
        let base = &args.stremio;
        // Começa limpo (sem o que sobrou de rodadas anteriores).
        let _ = client
            .get(format!("{base}/{hash}/remove"))
            .timeout(Duration::from_secs(5))
            .send()
            .await;
        let t0 = Instant::now();
        let deadline = t0 + Duration::from_secs(window);
        // Como o app do Stremio faz: cria o torrent com as fontes do addon.
        let mut sources: Vec<String> = args.sources.clone();
        sources.push(format!("dht:{hash}"));
        let body = serde_json::json!({
            "torrent": { "infoHash": hash.to_string() },
            "peerSearch": { "sources": sources, "min": 40, "max": 200 },
        });
        let _ = client
            .post(format!("{base}/{hash}/create"))
            .json(&body)
            .timeout(Duration::from_secs(10))
            .send()
            .await;

        let peers = Arc::new(std::sync::atomic::AtomicU32::new(0));
        let seen_peers_field = Arc::new(std::sync::atomic::AtomicBool::new(false));
        let sampler = {
            let (client, peers, seen) = (client.clone(), peers.clone(), seen_peers_field.clone());
            let url = format!("{base}/{hash}/{file_idx}/stats.json");
            tokio::spawn(async move {
                loop {
                    if let Ok(r) = client
                        .get(&url)
                        .timeout(Duration::from_secs(3))
                        .send()
                        .await
                    {
                        if let Ok(v) = r.json::<serde_json::Value>().await {
                            if let Some(n) = v.get("peers").and_then(|p| p.as_u64()) {
                                seen.store(true, std::sync::atomic::Ordering::Relaxed);
                                peers.fetch_max(
                                    n.min(u32::MAX as u64) as u32,
                                    std::sync::atomic::Ordering::Relaxed,
                                );
                            }
                        }
                    }
                    tokio::time::sleep(Duration::from_secs(1)).await;
                }
            })
        };
        let mut m = measure_stream(&format!("{base}/{hash}/{file_idx}"), t0, deadline).await;
        sampler.abort();
        if seen_peers_field.load(std::sync::atomic::Ordering::Relaxed) {
            m.peak_peers = Some(peers.load(std::sync::atomic::Ordering::Relaxed));
        }
        let _ = client
            .get(format!("{base}/{hash}/remove"))
            .timeout(Duration::from_secs(5))
            .send()
            .await;
        m
    }

    /// Lê como um player: do início até 4 MiB; depois avança para o meio do
    /// arquivo (Range) e continua lendo até o fim da janela.
    pub async fn measure_stream(url: &str, t0: Instant, deadline: Instant) -> StreamMeasure {
        let mut m = StreamMeasure::default();
        let client = match reqwest::Client::builder().no_proxy().build() {
            Ok(c) => c,
            Err(e) => {
                m.error = Some(e.to_string());
                return m;
            }
        };
        let left = |d: Instant| d.saturating_duration_since(Instant::now());
        let mut resp = match client.get(url).timeout(left(deadline)).send().await {
            Ok(r) if r.status().is_success() => r,
            Ok(r) => {
                m.error = Some(format!("HTTP {}", r.status().as_u16()));
                return m;
            }
            Err(e) => {
                m.error = Some(format!("{e}"));
                return m;
            }
        };
        let total = resp.content_length();
        let mut read = 0u64;
        while let Ok(Some(chunk)) = resp.chunk().await {
            if m.first_byte.is_none() && !chunk.is_empty() {
                m.first_byte = Some(t0.elapsed());
            }
            read += chunk.len() as u64;
            if read >= READ_TARGET {
                m.four_mib = Some(t0.elapsed());
                break;
            }
            if Instant::now() >= deadline {
                break;
            }
        }
        drop(resp);
        let (Some(total), Some(_)) = (total, m.four_mib) else {
            return m;
        };

        // Avanço para o meio.
        let seek_start = Instant::now();
        let range = format!("bytes={}-", total / 2);
        let mut resp = match client
            .get(url)
            .header(reqwest::header::RANGE, range)
            .timeout(left(deadline))
            .send()
            .await
        {
            Ok(r) => r,
            Err(_) => return m,
        };
        let mut read = 0u64;
        let mut after_mib: Option<(Instant, u64)> = None;
        while let Ok(Some(chunk)) = resp.chunk().await {
            if m.seek_first_byte.is_none() && !chunk.is_empty() {
                m.seek_first_byte = Some(seek_start.elapsed());
            }
            read += chunk.len() as u64;
            if read >= 1 << 20 && m.seek_one_mib.is_none() {
                m.seek_one_mib = Some(seek_start.elapsed());
                after_mib = Some((Instant::now(), read));
            }
            if Instant::now() >= deadline {
                break;
            }
        }
        if let Some((since, base)) = after_mib {
            let secs = since.elapsed().as_secs_f64();
            if secs >= 5.0 {
                m.sustained_mibs = Some((read - base) as f64 / (1 << 20) as f64 / secs);
            }
        }
        m
    }

    fn fmt_d(d: Option<Duration>) -> String {
        d.map(|d| format!("{:.1} s", d.as_secs_f64()))
            .unwrap_or_else(|| "—".into())
    }

    fn report(m: &StreamMeasure) {
        if let Some(e) = &m.error {
            println!("  erro: {e}");
        }
        println!(
            "  1º byte {} · 4 MiB {} · avanço: 1º byte {} / 1 MiB {} · depois {} · pico de pares {}",
            fmt_d(m.first_byte),
            fmt_d(m.four_mib),
            fmt_d(m.seek_first_byte),
            fmt_d(m.seek_one_mib),
            m.sustained_mibs.map(|v| format!("{v:.1} MiB/s")).unwrap_or_else(|| "—".into()),
            m.peak_peers.map(|p| p.to_string()).unwrap_or_else(|| "—".into()),
        );
    }

    fn print_versus(ours: &[StreamMeasure], theirs: &[StreamMeasure], rounds: usize, window: u64) {
        let d = |f: fn(&StreamMeasure) -> Option<Duration>, v: &[StreamMeasure]| {
            median_d(&v.iter().map(f).collect::<Vec<_>>())
                .map(|x| format!("{:.1} s", x.as_secs_f64()))
                .unwrap_or_else(|| "não chegou".into())
        };
        let speed = |v: &[StreamMeasure]| {
            let mut s: Vec<f64> = v.iter().filter_map(|m| m.sustained_mibs).collect();
            if s.len() * 2 <= v.len() {
                return "—".to_string();
            }
            s.sort_by(f64::total_cmp);
            format!("{:.1} MiB/s", s[s.len() / 2])
        };
        let peers = |v: &[StreamMeasure]| {
            let p: Vec<u32> = v.iter().filter_map(|m| m.peak_peers).collect();
            if p.is_empty() {
                "—".to_string()
            } else {
                median_n(&p).to_string()
            }
        };
        println!("\n=== Voltz x Stremio (mediana de {rounds} rodada(s), janela de {window} s) ===");
        println!("{:<28} {:>14} {:>14}", "", "Voltz", "Stremio");
        let rows = [
            (
                "1º byte do vídeo",
                d(|m| m.first_byte, ours),
                d(|m| m.first_byte, theirs),
            ),
            (
                "4 MiB do vídeo",
                d(|m| m.four_mib, ours),
                d(|m| m.four_mib, theirs),
            ),
            (
                "avanço: 1º byte",
                d(|m| m.seek_first_byte, ours),
                d(|m| m.seek_first_byte, theirs),
            ),
            (
                "avanço: 1 MiB",
                d(|m| m.seek_one_mib, ours),
                d(|m| m.seek_one_mib, theirs),
            ),
            ("velocidade depois", speed(ours), speed(theirs)),
            ("pico de pares conectados", peers(ours), peers(theirs)),
        ];
        for (label, a, b) in rows {
            println!("{label:<28} {a:>14} {b:>14}");
        }
        println!(
            "\nTempos menores e velocidade/pares maiores = melhor. O Stremio guarda cache no disco:\n\
             o teste pede para ele apagar o torrent entre rodadas, mas se ele mantiver dados,\n\
             as rodadas dele ficam mais rápidas do que seriam (a comparação nos desfavorece)."
        );
    }
}

#[cfg(test)]
mod tests {
    use super::versus::measure_stream;
    use std::time::{Duration, Instant};
    use tokio::io::{AsyncReadExt, AsyncWriteExt};

    /// Servidor falso: arquivo de 16 MiB, aceita Range "bytes=N-".
    async fn fake_stream() -> String {
        const TOTAL: u64 = 16 << 20;
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        tokio::spawn(async move {
            loop {
                let Ok((mut s, _)) = listener.accept().await else {
                    return;
                };
                tokio::spawn(async move {
                    let mut buf = vec![0u8; 4096];
                    let n = s.read(&mut buf).await.unwrap_or(0);
                    let req = String::from_utf8_lossy(&buf[..n]).to_lowercase();
                    let start = req
                        .split("range: bytes=")
                        .nth(1)
                        .and_then(|r| r.split('-').next())
                        .and_then(|v| v.trim().parse::<u64>().ok());
                    let (status, from) = match start {
                        Some(f) => ("206 Partial Content", f),
                        None => ("200 OK", 0),
                    };
                    let len = TOTAL - from;
                    let head = format!(
                        "HTTP/1.1 {status}\r\nContent-Length: {len}\r\nConnection: close\r\n\r\n"
                    );
                    if s.write_all(head.as_bytes()).await.is_err() {
                        return;
                    }
                    let chunk = vec![7u8; 64 * 1024];
                    let mut sent = 0;
                    while sent < len {
                        let k = chunk.len().min((len - sent) as usize);
                        if s.write_all(&chunk[..k]).await.is_err() {
                            return;
                        }
                        sent += k as u64;
                    }
                });
            }
        });
        format!("http://{addr}/video")
    }

    #[tokio::test]
    async fn mede_inicio_avanco_e_velocidade() {
        let url = fake_stream().await;
        let t0 = Instant::now();
        let m = measure_stream(&url, t0, t0 + Duration::from_secs(6)).await;
        assert!(m.error.is_none(), "{:?}", m.error);
        assert!(m.first_byte.is_some() && m.four_mib.is_some());
        assert!(m.seek_first_byte.is_some() && m.seek_one_mib.is_some());
        // O arquivo acaba antes de 5 s de leitura: sem velocidade sustentada.
        assert!(m.sustained_mibs.is_none());
    }

    #[tokio::test]
    async fn servidor_fora_do_ar_vira_erro() {
        let t0 = Instant::now();
        let m = measure_stream("http://127.0.0.1:9/x", t0, t0 + Duration::from_secs(2)).await;
        assert!(m.error.is_some());
        assert!(m.first_byte.is_none());
    }
}
