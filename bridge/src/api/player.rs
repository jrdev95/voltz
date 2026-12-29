//! Reprodução de torrents pelo motor (librqbit), visto pelo Dart.
//!
//! Fluxo: `start_stream` devolve o hash na hora e conecta em segundo plano;
//! a tela consulta `stream_status` (fase + números reais) até ficar "ready"
//! e entrega a `url` local ao player; `stop_stream` fecha e apaga o cache.

use std::collections::HashMap;
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

use trackerboost_core::magnet::InfoHash;
use trackerboost_engine::{OpenRequest, Opened};

use crate::state::{
    engine, on_runtime, peer_cache, runtime, session_log, source_history, tracker_preset, updater,
    updater_with_list, TrackerPreset,
};
use trackerboost_probe::peer_cache::MAX_PEERS_PER_TORRENT;

/// Tempo máximo para achar pares e receber a lista de arquivos do torrent.
const OPEN_TIMEOUT: Duration = Duration::from_secs(120);

enum Phase {
    Connecting,
    Ready(Opened),
    Failed(String),
}

fn sessions() -> &'static Mutex<HashMap<String, Phase>> {
    static S: OnceLock<Mutex<HashMap<String, Phase>>> = OnceLock::new();
    S.get_or_init(|| Mutex::new(HashMap::new()))
}

/// A abertura em andamento de cada reprodução, para `stop_stream` cancelar.
fn opening() -> &'static Mutex<HashMap<String, tokio::task::JoinHandle<()>>> {
    static O: OnceLock<Mutex<HashMap<String, tokio::task::JoinHandle<()>>>> = OnceLock::new();
    O.get_or_init(|| Mutex::new(HashMap::new()))
}

/// O vídeo aberto numa reprodução, se já estiver pronto.
pub(crate) fn ready_video(hash: &str) -> Option<(InfoHash, Opened)> {
    let info = InfoHash::parse(hash).ok()?;
    match sessions().lock().unwrap().get(&info.to_string()) {
        Some(Phase::Ready(opened)) => Some((info, opened.clone())),
        _ => None,
    }
}

/// O que se mede de cada reprodução para o histórico de fontes.
struct Metrics {
    started: Instant,
    ready_after: Option<Duration>,
    speed_sum: f64,
    speed_samples: u32,
    /// Melhores pares vistos (atualizado de tempos em tempos), para o cache.
    best_peers: Vec<std::net::SocketAddr>,
    // Para o registro de sessões (Painel).
    name: String,
    started_at: u64,
    peak_peers: u32,
    trackers: u32,
    playback: Option<trackerboost_probe::Playback>,
}

fn metrics() -> &'static Mutex<HashMap<String, Metrics>> {
    static M: OnceLock<Mutex<HashMap<String, Metrics>>> = OnceLock::new();
    M.get_or_init(|| Mutex::new(HashMap::new()))
}

/// Estado de um torrent sendo tocado. Todos os números vêm do librqbit.
pub struct StreamStatus {
    /// "connecting", "ready" ou "error".
    pub state: String,
    /// URL local para o player (só quando "ready").
    pub url: Option<String>,
    pub file_name: Option<String>,
    pub file_len: i64,
    pub error: Option<String>,
    pub trackers_from_addon: u32,
    pub trackers_added: u32,
    pub peers_live: u32,
    pub peers_seen: u32,
    pub seeders: u32,
    /// MiB/s.
    pub down_speed: f64,
    pub progress_bytes: i64,
    pub total_bytes: i64,
}

/// Começa a conectar e devolve o hash (hex) que identifica a reprodução.
/// `sources` são os `tracker:`/`dht:` do addon; os trackers do Voltz
/// entram conforme a quantidade escolhida (Leve/Equilibrado/Máximo).
pub async fn start_stream(
    info_hash: String,
    file_idx: Option<u32>,
    sources: Vec<String>,
    name: Option<String>,
) -> anyhow::Result<String> {
    on_runtime(async move {
        let hash = InfoHash::parse(&info_hash)?.to_string();
        let up = updater_with_list().await?;
        let max_added = match tracker_preset() {
            TrackerPreset::Light => 20,
            TrackerPreset::Balanced => 60,
            TrackerPreset::Max => usize::MAX,
        };
        let req = OpenRequest {
            info_hash: hash.clone(),
            sources,
            name,
            file_idx: file_idx.map(|i| i as usize),
            extra_trackers: up.trackers().as_ref().clone(),
            max_added,
            // Pares que entregaram dados da última vez: tentados de cara,
            // antes de trackers e DHT responderem.
            initial_peers: peer_cache().get(&hash),
        };
        sessions()
            .lock()
            .unwrap()
            .insert(hash.clone(), Phase::Connecting);
        metrics().lock().unwrap().insert(
            hash.clone(),
            Metrics {
                started: Instant::now(),
                ready_after: None,
                speed_sum: 0.0,
                speed_samples: 0,
                best_peers: Vec::new(),
                name: req.name.clone().unwrap_or_else(|| hash.clone()),
                started_at: trackerboost_probe::sessions::now_secs(),
                peak_peers: 0,
                trackers: 0,
                playback: None,
            },
        );
        // Sem atualizar a lista de trackers durante a reprodução.
        up.set_playback_active(true);

        let key = hash.clone();
        let task = runtime().spawn(async move {
            let phase = match engine().await {
                Ok(engine) => match tokio::time::timeout(OPEN_TIMEOUT, engine.open(&req)).await {
                    Ok(Ok(opened)) => Phase::Ready(opened),
                    Ok(Err(e)) => Phase::Failed(format!("{e:#}")),
                    Err(_) => Phase::Failed(
                        "nenhum par respondeu em 2 minutos (torrent sem seeders?)".into(),
                    ),
                },
                Err(e) => Phase::Failed(format!("{e:#}")),
            };
            // Histórico: quanto demorou para ficar pronto, ou que falhou.
            let failed = matches!(phase, Phase::Failed(_));
            if let Some(m) = metrics().lock().unwrap().get_mut(&key) {
                if let Phase::Ready(o) = &phase {
                    m.ready_after = Some(m.started.elapsed());
                    m.trackers =
                        (o.trackers_from_addon + o.trackers_added).min(u32::MAX as usize) as u32;
                }
            }
            if failed {
                let gone = metrics().lock().unwrap().remove(&key);
                source_history().record_failure(&key).await;
                if let Some(m) = gone {
                    session_log()
                        .push(trackerboost_probe::Session {
                            name: m.name,
                            info_hash: key.clone(),
                            started_at: m.started_at,
                            peak_peers: m.peak_peers,
                            failed: true,
                            ..Default::default()
                        })
                        .await;
                }
            }
            // Decide com o lock e o solta antes de qualquer espera.
            let orphan = {
                let mut map = sessions().lock().unwrap();
                match map.get_mut(&key) {
                    Some(slot) => {
                        *slot = phase;
                        None
                    }
                    None => match phase {
                        Phase::Ready(opened) => Some(opened.hash),
                        _ => None,
                    },
                }
            };
            // A tela fechou enquanto conectava: fecha o torrent que acabou de abrir.
            if let Some(hash) = orphan {
                if let Ok(engine) = engine().await {
                    let _ = engine.close(&hash, true).await;
                }
            }
        });
        opening().lock().unwrap().insert(hash.clone(), task);
        Ok(hash)
    })
    .await
}

/// Fase e números atuais. Barato: a tela chama a cada segundo.
pub async fn stream_status(hash: String) -> anyhow::Result<StreamStatus> {
    on_runtime(async move {
        let info = InfoHash::parse(&hash)?;
        let mut status = StreamStatus {
            state: "connecting".into(),
            url: None,
            file_name: None,
            file_len: 0,
            error: None,
            trackers_from_addon: 0,
            trackers_added: 0,
            peers_live: 0,
            peers_seen: 0,
            seeders: 0,
            down_speed: 0.0,
            progress_bytes: 0,
            total_bytes: 0,
        };
        match sessions().lock().unwrap().get(&hash) {
            None => {
                status.state = "error".into();
                status.error = Some("reprodução encerrada".into());
            }
            Some(Phase::Connecting) => {}
            Some(Phase::Failed(e)) => {
                status.state = "error".into();
                status.error = Some(e.clone());
            }
            Some(Phase::Ready(o)) => {
                status.state = "ready".into();
                status.url = Some(o.stream_url.clone());
                status.file_name = Some(o.file_name.clone());
                status.file_len = o.file_len as i64;
                status.trackers_from_addon = o.trackers_from_addon as u32;
                status.trackers_added = o.trackers_added as u32;
            }
        }
        if let Ok(engine) = engine().await {
            if let Some(s) = engine.snapshot(&info) {
                status.peers_live = s.peers_live;
                status.peers_seen = s.peers_seen;
                status.seeders = s.peers_seeders;
                status.down_speed = s.down_mbps;
                status.progress_bytes = s.progress_bytes as i64;
                status.total_bytes = s.total_bytes as i64;
                if let Some(m) = metrics().lock().unwrap().get_mut(&hash) {
                    m.peak_peers = m.peak_peers.max(s.peers_live);
                }
                // Velocidade só conta depois de pronto (antes é só metadados).
                if status.state == "ready" {
                    let refresh_peers = {
                        let mut map = metrics().lock().unwrap();
                        match map.get_mut(&hash) {
                            Some(m) => {
                                m.speed_sum += s.down_mbps;
                                m.speed_samples += 1;
                                m.speed_samples % 15 == 1 // a cada ~15 s
                            }
                            None => false,
                        }
                    };
                    if refresh_peers {
                        let best = engine.best_peers(&info, MAX_PEERS_PER_TORRENT);
                        if let Some(m) = metrics().lock().unwrap().get_mut(&hash) {
                            if !best.is_empty() {
                                m.best_peers = best;
                            }
                        }
                    }
                }
            }
        }
        Ok(status)
    })
    .await
}

/// Para a reprodução, fecha o torrent e apaga o que foi baixado.
pub async fn stop_stream(hash: String) -> anyhow::Result<()> {
    on_runtime(async move {
        let info = InfoHash::parse(&hash)?;
        let (connecting, empty) = {
            let mut map = sessions().lock().unwrap();
            let last = map.remove(&hash);
            (matches!(last, Some(Phase::Connecting)), map.is_empty())
        };
        // Ainda conectando: cancela e espera parar. Solta, a abertura terminaria
        // depois e valeria para outro episódio do mesmo torrent.
        let task = opening().lock().unwrap().remove(&hash);
        if let Some(task) = task {
            if connecting {
                task.abort();
            }
            let _ = task.await;
        }
        // Os pares de agora (antes de fechar) são os mais atuais.
        let final_peers = match engine().await {
            Ok(engine) => engine.best_peers(&info, MAX_PEERS_PER_TORRENT),
            Err(_) => Vec::new(),
        };
        if let Ok(engine) = engine().await {
            let _ = engine.close(&info, true).await;
        }
        let measured = metrics().lock().unwrap().remove(&hash);
        let peers = match (&measured, final_peers.is_empty()) {
            (_, false) => final_peers,
            (Some(m), true) => m.best_peers.clone(),
            (None, true) => Vec::new(),
        };
        peer_cache().remember(&hash, &peers).await;
        if let Some(m) = measured.filter(|m| m.ready_after.is_some()) {
            // Poucas amostras (fechou logo) não dizem nada sobre a velocidade.
            let avg = (m.speed_samples >= 5).then(|| m.speed_sum / m.speed_samples as f64);
            source_history()
                .record_session(&hash, avg, m.ready_after)
                .await;
            let ms = |d: Duration| d.as_millis().min(u64::MAX as u128) as u64;
            let pb = m.playback.unwrap_or_default();
            session_log()
                .push(trackerboost_probe::Session {
                    name: m.name,
                    info_hash: hash.clone(),
                    started_at: m.started_at,
                    ready_ms: m.ready_after.map(ms),
                    ttff_ms: pb.ttff.map(ms),
                    watched_ms: ms(pb.watched),
                    stalls: pb.stalls,
                    stall_ms: ms(pb.stall_time),
                    avg_speed_mibs: avg,
                    peak_peers: m.peak_peers,
                    trackers: m.trackers,
                    failed: false,
                })
                .await;
        }
        if empty {
            updater().await?.set_playback_active(false);
        }
        Ok(())
    })
    .await
}

/// Tempo máximo esperando a peça de uma prévia.
const PREVIEW_TIMEOUT: Duration = Duration::from_secs(20);

/// A prévia da barra de tempo mudou de ponto ou sumiu: larga o que ela buscava.
pub async fn preview_clear() -> anyhow::Result<()> {
    on_runtime(async move {
        engine().await?.preview_clear();
        Ok(())
    })
    .await
}

/// Faltou algum pedaço do vídeo na última prévia? Então o quadro não vale.
pub async fn preview_missed() -> anyhow::Result<bool> {
    on_runtime(async move { Ok(engine().await?.preview_missed()) }).await
}

/// Busca só o pedaço do vídeo que faltou na última prévia. `true` se chegou.
pub async fn preview_fetch(hash: String) -> anyhow::Result<bool> {
    on_runtime(async move {
        let info = InfoHash::parse(&hash)?;
        Ok(engine().await?.preview_fetch(&info, PREVIEW_TIMEOUT).await)
    })
    .await
}

/// Métricas de reprodução medidas pelo player, para o histórico da fonte (e
/// a nota dela na próxima vez). Tempos em ms; negativo = não medido.
pub async fn report_playback(
    info_hash: String,
    ttff_ms: i64,
    watched_ms: i64,
    stalls: u32,
    stall_ms: i64,
    seek_avg_ms: i64,
) -> anyhow::Result<()> {
    on_runtime(async move {
        let hash = InfoHash::parse(&info_hash)?.to_string();
        let d = |ms: i64| (ms >= 0).then(|| Duration::from_millis(ms as u64));
        let report = trackerboost_probe::Playback {
            ttff: d(ttff_ms),
            watched: d(watched_ms).unwrap_or_default(),
            stalls,
            stall_time: d(stall_ms).unwrap_or_default(),
            seek_avg: d(seek_avg_ms),
        };
        source_history().record_playback(&hash, report).await;
        // Painel: guarda na sessão em andamento; se ela já terminou (o aviso
        // chegou depois do fim), completa o registro dela.
        let stored = match metrics().lock().unwrap().get_mut(&hash) {
            Some(m) => {
                m.playback = Some(report);
                true
            }
            None => false,
        };
        if !stored {
            let ms = |d: Duration| d.as_millis().min(u64::MAX as u128) as u64;
            session_log()
                .attach_playback(&hash, 6 * 3600, |s| {
                    s.ttff_ms = report.ttff.map(ms);
                    s.watched_ms = ms(report.watched);
                    s.stalls = report.stalls;
                    s.stall_ms = ms(report.stall_time);
                })
                .await;
        }
        Ok(())
    })
    .await
}

/// Quantos trackers do Voltz entram em cada vídeo: "light" (20),
/// "balanced" (60) ou "max" (todos, padrão).
#[flutter_rust_bridge::frb(sync)]
pub fn get_tracker_preset() -> String {
    tracker_preset().as_str().to_owned()
}

pub async fn set_tracker_preset(preset: String) -> anyhow::Result<()> {
    let preset =
        TrackerPreset::parse(&preset).ok_or_else(|| anyhow::anyhow!("opção inválida: {preset}"))?;
    on_runtime(async move { crate::state::save_tracker_preset(preset).await }).await
}
