//! Histórico local do que cada fonte entregou de verdade quando foi tocada:
//! velocidade média, espera até começar e falhas. Fica em
//! `fontes.json` na pasta de dados; nada sai do computador.

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, Default, PartialEq, Serialize, Deserialize)]
pub struct Record {
    /// Vezes que tocou até o fim do carregamento.
    pub sessions: u32,
    /// Vezes que não conseguiu nem começar.
    pub failures: u32,
    /// Velocidade média observada (MiB/s), média móvel entre sessões.
    pub avg_speed_mibs: Option<f64>,
    /// Espera até o vídeo ficar pronto na última vez (ms).
    pub last_wait_ms: Option<u64>,
    /// Segundos desde 1970 da última atualização.
    pub updated: u64,
    /// Tempo até o primeiro quadro (ms), média móvel entre sessões.
    #[serde(default)]
    pub ttff_ms: Option<u64>,
    /// Tempo assistido somado (ms) e travamentos nesse tempo.
    #[serde(default)]
    pub watched_ms: u64,
    #[serde(default)]
    pub stalls: u32,
    #[serde(default)]
    pub stall_ms: u64,
    /// Tempo médio para voltar a tocar depois de avançar/voltar (ms).
    #[serde(default)]
    pub seek_ms: Option<u64>,
}

impl Record {
    /// Fração do tempo assistido que ficou travado (0 a 1). `None` com pouco
    /// tempo assistido (menos de 1 min), que não diz nada.
    pub fn stall_ratio(&self) -> Option<f64> {
        (self.watched_ms >= 60_000)
            .then(|| self.stall_ms as f64 / (self.watched_ms + self.stall_ms) as f64)
    }
}

/// O que o player mediu numa sessão.
#[derive(Debug, Clone, Copy, Default, PartialEq)]
pub struct Playback {
    pub ttff: Option<Duration>,
    pub watched: Duration,
    pub stalls: u32,
    pub stall_time: Duration,
    /// Média do tempo de resposta aos avanços (se houve algum).
    pub seek_avg: Option<Duration>,
}

const MAX_ENTRIES: usize = 500;
/// Peso da sessão nova na média: as recentes contam mais (enxames mudam).
const EMA_WEIGHT: f64 = 0.5;

pub struct History {
    path: PathBuf,
    map: Mutex<HashMap<String, Record>>,
}

fn now_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

impl History {
    /// Abre o arquivo; ausente ou corrompido começa vazio (é só uma dica).
    pub fn open(path: impl AsRef<Path>) -> Self {
        let path = path.as_ref().to_path_buf();
        let map = std::fs::read(&path)
            .ok()
            .and_then(|b| serde_json::from_slice(&b).ok())
            .unwrap_or_default();
        Self {
            path,
            map: Mutex::new(map),
        }
    }

    /// Apaga tudo (arquivo incluído).
    pub async fn clear(&self) {
        self.map.lock().unwrap().clear();
        let tmp = self.path.with_extension("json.tmp");
        if tokio::fs::write(&tmp, b"{}").await.is_ok() {
            let _ = tokio::fs::rename(&tmp, &self.path).await;
        }
    }

    pub fn get(&self, hash: &str) -> Option<Record> {
        self.map
            .lock()
            .unwrap()
            .get(&hash.to_ascii_lowercase())
            .copied()
    }

    /// Sessão que chegou a tocar: velocidade média (se medida) e espera.
    pub async fn record_session(
        &self,
        hash: &str,
        avg_speed_mibs: Option<f64>,
        wait: Option<Duration>,
    ) {
        self.update(hash, |r| {
            r.sessions += 1;
            if let Some(speed) = avg_speed_mibs.filter(|s| s.is_finite() && *s >= 0.0) {
                r.avg_speed_mibs = Some(match r.avg_speed_mibs {
                    Some(old) => old * (1.0 - EMA_WEIGHT) + speed * EMA_WEIGHT,
                    None => speed,
                });
            }
            if let Some(w) = wait {
                r.last_wait_ms = Some(w.as_millis().min(u64::MAX as u128) as u64);
            }
        })
        .await;
    }

    /// Métricas de reprodução medidas pelo player.
    pub async fn record_playback(&self, hash: &str, p: Playback) {
        let ms = |d: Duration| d.as_millis().min(u64::MAX as u128) as u64;
        let ema = |old: Option<u64>, new: u64| {
            Some(match old {
                Some(o) => (o as f64 * (1.0 - EMA_WEIGHT) + new as f64 * EMA_WEIGHT) as u64,
                None => new,
            })
        };
        self.update(hash, |r| {
            if let Some(t) = p.ttff {
                r.ttff_ms = ema(r.ttff_ms, ms(t));
            }
            if let Some(s) = p.seek_avg {
                r.seek_ms = ema(r.seek_ms, ms(s));
            }
            r.watched_ms = r.watched_ms.saturating_add(ms(p.watched));
            r.stalls = r.stalls.saturating_add(p.stalls);
            r.stall_ms = r.stall_ms.saturating_add(ms(p.stall_time));
        })
        .await;
    }

    /// Não achou pares / deu erro antes de tocar.
    pub async fn record_failure(&self, hash: &str) {
        self.update(hash, |r| r.failures += 1).await;
    }

    async fn update(&self, hash: &str, f: impl FnOnce(&mut Record)) {
        let json = {
            let mut map = self.map.lock().unwrap();
            let r = map.entry(hash.to_ascii_lowercase()).or_default();
            f(r);
            r.updated = now_secs();
            if map.len() > MAX_ENTRIES {
                // Remove os mais antigos.
                let mut by_age: Vec<(String, u64)> =
                    map.iter().map(|(k, v)| (k.clone(), v.updated)).collect();
                by_age.sort_by_key(|(_, t)| *t);
                for (k, _) in by_age.into_iter().take(map.len() - MAX_ENTRIES) {
                    map.remove(&k);
                }
            }
            serde_json::to_vec(&*map).unwrap_or_default()
        };
        let tmp = self.path.with_extension("json.tmp");
        if tokio::fs::write(&tmp, json).await.is_ok() {
            let _ = tokio::fs::rename(&tmp, &self.path).await;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn guarda_media_e_falhas_e_relê() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("fontes.json");
        let h = History::open(&path);
        h.record_session("ABC", Some(4.0), Some(Duration::from_millis(2500)))
            .await;
        h.record_session("abc", Some(2.0), None).await;
        h.record_failure("def").await;

        let again = History::open(&path);
        let r = again.get("abc").unwrap();
        assert_eq!(r.sessions, 2);
        assert_eq!(r.avg_speed_mibs, Some(3.0));
        assert_eq!(r.last_wait_ms, Some(2500));
        assert_eq!(again.get("def").unwrap().failures, 1);
        assert_eq!(again.get("zzz"), None);
    }

    #[tokio::test]
    async fn guarda_metricas_de_reproducao() {
        let dir = tempfile::tempdir().unwrap();
        let h = History::open(dir.path().join("fontes.json"));
        let p = Playback {
            ttff: Some(Duration::from_secs(4)),
            watched: Duration::from_secs(90),
            stalls: 2,
            stall_time: Duration::from_secs(10),
            seek_avg: Some(Duration::from_millis(800)),
        };
        h.record_playback("abc", p).await;
        h.record_playback(
            "abc",
            Playback {
                ttff: Some(Duration::from_secs(2)),
                ..Playback::default()
            },
        )
        .await;
        let r = h.get("abc").unwrap();
        assert_eq!(r.ttff_ms, Some(3000));
        assert_eq!(r.seek_ms, Some(800));
        assert_eq!((r.stalls, r.stall_ms, r.watched_ms), (2, 10_000, 90_000));
        assert_eq!(r.stall_ratio(), Some(0.1));
        assert_eq!(Record::default().stall_ratio(), None);
    }

    #[test]
    fn arquivo_corrompido_vira_vazio() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("fontes.json");
        std::fs::write(&path, b"{lixo").unwrap();
        assert_eq!(History::open(&path).get("abc"), None);
    }
}
