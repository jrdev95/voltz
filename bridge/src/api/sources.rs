//! Seleção inteligente de fontes, vista pelo Dart.
//!
//! A tela manda os torrents de um título/episódio; aqui cada um é verificado
//! nos trackers (scrape), cruzado com o histórico local e recebe uma nota.

use trackerboost_core::magnet::{parse_sources, InfoHash};
use trackerboost_probe::{announced_seeders, probe, score, ProbeConfig, Target};

use crate::state::{
    on_runtime, probe_sources_enabled, save_probe_sources, source_history, updater_with_list,
};

/// Um stream de torrent da lista.
pub struct SourceInput {
    pub info_hash: String,
    /// `sources` do addon (`tracker:...`).
    pub sources: Vec<String>,
    /// Nome + descrição do stream, para ler os seeders anunciados ("👤 43").
    pub text: String,
}

/// Resultado de uma fonte. Números negativos = não medido.
pub struct SourceRank {
    /// Hash em hex minúsculo (igual ao `infoHash` normalizado).
    pub info_hash: String,
    /// Seeders medidos agora nos trackers (-1 = nenhum tracker respondeu).
    pub seeders: i32,
    pub leechers: i32,
    /// Quantos trackers conhecem o torrent.
    pub trackers_known: i32,
    /// Seeders anunciados pelo addon (-1 = não informado).
    pub announced: i32,
    /// Resposta mais rápida de tracker (ms, -1 = sem medida).
    pub latency_ms: i32,
    /// Velocidade média quando foi tocada neste PC (MiB/s).
    pub past_speed_mibs: Option<f64>,
    /// Espera até começar a tocar na última vez (ms).
    pub past_wait_ms: Option<i64>,
    pub past_sessions: i32,
    pub past_failures: i32,
    /// Tempo até o primeiro quadro neste PC (ms, média).
    pub past_ttff_ms: Option<i64>,
    /// Fração do tempo assistido que ficou travado (0 a 1).
    pub past_stall_ratio: Option<f64>,
    /// Maior = melhor. Só serve para ordenar.
    pub score: f64,
    /// "excelente", "boa", "fraca", "sem seeders" ou "não verificada".
    pub verdict: String,
}

/// Verifica as fontes e devolve uma nota para cada uma, na ordem recebida
/// (quem chama ordena). Com a verificação desligada, usa só o histórico e o
/// número anunciado. Leva no máximo ~3 s (tempo limite por tracker).
pub async fn rank_sources(items: Vec<SourceInput>) -> anyhow::Result<Vec<SourceRank>> {
    on_runtime(async move {
        let parsed: Vec<(Option<InfoHash>, &SourceInput)> = items
            .iter()
            .map(|i| (InfoHash::parse(&i.info_hash).ok(), i))
            .collect();

        let measured = if probe_sources_enabled() {
            let targets: Vec<Target> = parsed
                .iter()
                .filter_map(|(h, i)| {
                    h.as_ref().map(|h| Target {
                        hash: *h.as_bytes(),
                        trackers: parse_sources(&i.sources).trackers,
                    })
                })
                .collect();
            // Os primeiros da lista do Voltz são os mais estáveis.
            let common = updater_with_list().await?.trackers();
            probe(&targets, &common, ProbeConfig::default()).await
        } else {
            Default::default()
        };

        let history = source_history();
        Ok(parsed
            .into_iter()
            .map(|(hash, input)| {
                let hex = hash
                    .map(|h| h.to_string())
                    .unwrap_or_else(|| input.info_hash.to_ascii_lowercase());
                let avail = hash.and_then(|h| measured.get(h.as_bytes()).copied());
                let announced = announced_seeders(&input.text);
                let past = history.get(&hex);
                let (points, verdict) = score(avail.as_ref(), announced, past.as_ref());
                let measured_ok = avail.filter(|a| a.trackers_ok > 0);
                SourceRank {
                    info_hash: hex,
                    seeders: measured_ok.map_or(-1, |a| clamp_i32(a.seeders)),
                    leechers: measured_ok.map_or(-1, |a| clamp_i32(a.leechers)),
                    trackers_known: measured_ok.map_or(0, |a| clamp_i32(a.trackers_known)),
                    announced: announced.map_or(-1, clamp_i32),
                    latency_ms: measured_ok
                        .and_then(|a| a.best_latency)
                        .map_or(-1, |d| d.as_millis().min(i32::MAX as u128) as i32),
                    past_speed_mibs: past.and_then(|p| p.avg_speed_mibs),
                    past_wait_ms: past
                        .and_then(|p| p.last_wait_ms)
                        .map(|w| w.min(i64::MAX as u64) as i64),
                    past_sessions: past.map_or(0, |p| clamp_i32(p.sessions)),
                    past_failures: past.map_or(0, |p| clamp_i32(p.failures)),
                    past_ttff_ms: past
                        .and_then(|p| p.ttff_ms)
                        .map(|t| t.min(i64::MAX as u64) as i64),
                    past_stall_ratio: past.and_then(|p| p.stall_ratio()),
                    score: points,
                    verdict: verdict.as_str().to_owned(),
                }
            })
            .collect())
    })
    .await
}

fn clamp_i32(n: u32) -> i32 {
    n.min(i32::MAX as u32) as i32
}

/// Verificação nos trackers ligada? (padrão: sim)
#[flutter_rust_bridge::frb(sync)]
pub fn get_probe_sources() -> bool {
    probe_sources_enabled()
}

pub async fn set_probe_sources(enabled: bool) -> anyhow::Result<()> {
    on_runtime(async move { save_probe_sources(enabled).await }).await
}
