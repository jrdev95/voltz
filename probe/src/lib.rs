//! Seleção inteligente de fontes.
//!
//! Em vez de confiar no número de seeders que o addon anuncia (muitas vezes
//! velho ou inflado), pergunta aos trackers quantos pares cada torrent tem
//! agora (scrape), junta com o que já se viu tocando cada fonte neste PC e
//! dá uma nota para ordenar a lista.

pub mod bencode;
pub mod history;
pub mod peer_cache;
mod score;
pub mod scrape;
pub mod sessions;

pub use history::{History, Playback, Record};
pub use peer_cache::PeerCache;
pub use score::{announced_seeders, score, Verdict};
pub use sessions::{Session, SessionLog, Summary};

use std::collections::{HashMap, HashSet};
use std::sync::Arc;
use std::time::Duration;

use tokio::sync::Semaphore;
use tokio::task::JoinSet;
use url::Url;

pub use scrape::{Hash, Stats};

/// Um torrent a verificar, com os trackers que vieram com ele (do addon).
#[derive(Debug, Clone)]
pub struct Target {
    pub hash: Hash,
    pub trackers: Vec<Url>,
}

/// Disponibilidade medida agora, juntando todos os trackers que responderam.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct Availability {
    /// Maior número informado (cada tracker vê só parte do enxame).
    pub seeders: u32,
    pub leechers: u32,
    /// Trackers que conhecem o torrent (responderam com algum par ou download).
    pub trackers_known: u32,
    /// Trackers que responderam (conhecendo ou não).
    pub trackers_ok: u32,
    /// Resposta mais rápida entre os que conhecem o torrent.
    pub best_latency: Option<Duration>,
}

#[derive(Debug, Clone, Copy)]
pub struct ProbeConfig {
    pub per_tracker_timeout: Duration,
    /// Quantos trackers da lista geral consultar (os primeiros = os melhores).
    pub max_common: usize,
    /// Quantos trackers próprios de cada torrent consultar.
    pub max_own_per_target: usize,
    /// Teto de trackers diferentes numa verificação.
    pub max_total: usize,
    pub concurrency: usize,
    pub allow_private: bool,
}

impl Default for ProbeConfig {
    fn default() -> Self {
        Self {
            per_tracker_timeout: Duration::from_secs(3),
            max_common: 20,
            max_own_per_target: 4,
            max_total: 48,
            concurrency: 24,
            allow_private: false,
        }
    }
}

fn scrapeable(url: &Url) -> bool {
    match url.scheme() {
        "udp" => url.port().is_some(),
        "http" | "https" => scrape::http_scrape_url(url).is_some(),
        _ => false,
    }
}

/// Consulta os trackers em paralelo e devolve a disponibilidade de cada hash.
/// Hash sem nenhuma resposta fica fora do mapa (= não verificado).
pub async fn probe(
    targets: &[Target],
    common: &[Url],
    cfg: ProbeConfig,
) -> HashMap<Hash, Availability> {
    // tracker -> hashes a perguntar a ele
    let mut plan: Vec<(Url, Vec<Hash>)> = Vec::new();
    let mut index: HashMap<String, usize> = HashMap::new();
    let all: Vec<Hash> = {
        let mut seen = HashSet::new();
        targets
            .iter()
            .map(|t| t.hash)
            .filter(|h| seen.insert(*h))
            .collect()
    };
    let mut add = |url: &Url, hashes: &[Hash], plan: &mut Vec<(Url, Vec<Hash>)>| {
        let key = url.as_str().trim_end_matches('/').to_ascii_lowercase();
        match index.get(&key) {
            Some(&i) => {
                for h in hashes {
                    if !plan[i].1.contains(h) {
                        plan[i].1.push(*h);
                    }
                }
            }
            None if plan.len() < cfg.max_total => {
                index.insert(key, plan.len());
                plan.push((url.clone(), hashes.to_vec()));
            }
            None => {}
        }
    };
    // Primeiro os trackers do próprio torrent (os que mais sabem dele)...
    for t in targets {
        for url in t
            .trackers
            .iter()
            .filter(|u| scrapeable(u))
            .take(cfg.max_own_per_target)
        {
            add(url, &[t.hash], &mut plan);
        }
    }
    // ...depois os melhores da lista geral, para todos.
    for url in common.iter().filter(|u| scrapeable(u)).take(cfg.max_common) {
        add(url, &all, &mut plan);
    }

    let http = scrape::http_client(cfg.allow_private);
    let gate = Arc::new(Semaphore::new(cfg.concurrency.max(1)));
    let mut tasks = JoinSet::new();
    for (url, hashes) in plan {
        let gate = gate.clone();
        let http = http.clone();
        tasks.spawn(async move {
            let _permit = gate.acquire_owned().await.ok()?;
            let result: Vec<(Hash, Stats)>;
            let latency;
            if url.scheme() == "udp" {
                let (stats, lat) =
                    scrape::udp(&url, &hashes, cfg.per_tracker_timeout, cfg.allow_private)
                        .await
                        .ok()?;
                result = hashes.into_iter().zip(stats).collect();
                latency = lat;
            } else {
                let (map, lat) = scrape::http(
                    &http,
                    &url,
                    &hashes,
                    cfg.per_tracker_timeout,
                    cfg.allow_private,
                )
                .await
                .ok()?;
                result = hashes
                    .into_iter()
                    .map(|h| (h, map.get(&h).copied().unwrap_or_default()))
                    .collect();
                latency = lat;
            }
            Some((result, latency))
        });
    }

    let mut out: HashMap<Hash, Availability> = HashMap::new();
    while let Some(joined) = tasks.join_next().await {
        let Ok(Some((result, latency))) = joined else {
            continue;
        };
        for (hash, s) in result {
            let a = out.entry(hash).or_default();
            a.trackers_ok += 1;
            let known = s.seeders > 0 || s.leechers > 0 || s.completed > 0;
            if known {
                a.trackers_known += 1;
                a.seeders = a.seeders.max(s.seeders);
                a.leechers = a.leechers.max(s.leechers);
                a.best_latency = Some(a.best_latency.map_or(latency, |b| b.min(latency)));
            }
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use tokio::net::UdpSocket;

    /// Tracker UDP falso: responde `seeders` para o hash [1;20] e zero para o resto.
    async fn fake(seeders: u32) -> Url {
        let sock = UdpSocket::bind("127.0.0.1:0").await.unwrap();
        let addr = sock.local_addr().unwrap();
        tokio::spawn(async move {
            let mut buf = [0u8; 2048];
            loop {
                let Ok((n, from)) = sock.recv_from(&mut buf).await else {
                    return;
                };
                let action = u32::from_be_bytes(buf[8..12].try_into().unwrap());
                let tid = buf[12..16].to_vec();
                let mut resp = Vec::new();
                if action == 0 {
                    resp.extend_from_slice(&0u32.to_be_bytes());
                    resp.extend_from_slice(&tid);
                    resp.extend_from_slice(&9u64.to_be_bytes());
                } else {
                    resp.extend_from_slice(&2u32.to_be_bytes());
                    resp.extend_from_slice(&tid);
                    for i in 0..(n - 16) / 20 {
                        let h = &buf[16 + 20 * i..36 + 20 * i];
                        let s = if h == [1u8; 20] { seeders } else { 0 };
                        resp.extend_from_slice(&s.to_be_bytes());
                        resp.extend_from_slice(&0u32.to_be_bytes());
                        resp.extend_from_slice(&(s / 2).to_be_bytes());
                    }
                }
                let _ = sock.send_to(&resp, from).await;
            }
        });
        Url::parse(&format!("udp://{addr}")).unwrap()
    }

    #[tokio::test]
    async fn junta_varios_trackers_pelo_maior_numero() {
        let a = fake(10).await;
        let b = fake(40).await;
        let mute = UdpSocket::bind("127.0.0.1:0").await.unwrap(); // nunca responde
        let dead = Url::parse(&format!("udp://{}", mute.local_addr().unwrap())).unwrap();
        let targets = [
            Target {
                hash: [1; 20],
                trackers: vec![a.clone()],
            },
            Target {
                hash: [2; 20],
                trackers: vec![],
            },
        ];
        let cfg = ProbeConfig {
            allow_private: true,
            per_tracker_timeout: Duration::from_millis(500),
            ..ProbeConfig::default()
        };
        let out = probe(&targets, &[b, dead, a], cfg).await;
        let one = out[&[1; 20]];
        assert_eq!(one.seeders, 40);
        assert_eq!(one.leechers, 20);
        assert_eq!(one.trackers_known, 2);
        assert_eq!(one.trackers_ok, 2); // o mudo não conta; o "a" repetido não duplica
        let two = out[&[2; 20]];
        assert_eq!(
            (two.trackers_ok, two.trackers_known, two.seeders),
            (2, 0, 0)
        );
    }
}
