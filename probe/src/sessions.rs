//! Registro das últimas reproduções, para o Painel: o que tocou, quanto
//! demorou para começar, se travou, a velocidade e os pares. Fica em
//! `sessoes.json` na pasta de dados; nada sai do computador.

use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::{SystemTime, UNIX_EPOCH};

use serde::{Deserialize, Serialize};

const MAX_SESSIONS: usize = 200;

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct Session {
    pub name: String,
    pub info_hash: String,
    /// Segundos desde 1970.
    pub started_at: u64,
    /// Até o motor ter a lista de arquivos e a URL (ms).
    pub ready_ms: Option<u64>,
    /// Até o primeiro quadro na tela (ms).
    pub ttff_ms: Option<u64>,
    pub watched_ms: u64,
    pub stalls: u32,
    pub stall_ms: u64,
    pub avg_speed_mibs: Option<f64>,
    pub peak_peers: u32,
    /// Trackers usados (do addon + do Voltz).
    pub trackers: u32,
    /// Não chegou a tocar (sem pares, erro).
    pub failed: bool,
}

/// Resumo para os cartões do Painel.
#[derive(Debug, Clone, Copy, Default, PartialEq)]
pub struct Summary {
    pub sessions: u32,
    pub failed: u32,
    /// Mediana do tempo até o primeiro quadro (ms).
    pub median_ttff_ms: Option<u64>,
    pub watched_ms: u64,
    /// Fração do tempo assistido que ficou travado.
    pub stall_ratio: Option<f64>,
    pub median_speed_mibs: Option<f64>,
    pub median_peak_peers: Option<u32>,
}

pub struct SessionLog {
    path: PathBuf,
    list: Mutex<Vec<Session>>,
}

pub fn now_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

impl SessionLog {
    pub fn open(path: impl AsRef<Path>) -> Self {
        let path = path.as_ref().to_path_buf();
        let list = std::fs::read(&path)
            .ok()
            .and_then(|b| serde_json::from_slice(&b).ok())
            .unwrap_or_default();
        Self {
            path,
            list: Mutex::new(list),
        }
    }

    /// Mais recentes primeiro.
    pub fn list(&self) -> Vec<Session> {
        self.list.lock().unwrap().clone()
    }

    pub async fn push(&self, s: Session) {
        let json = {
            let mut list = self.list.lock().unwrap();
            list.insert(0, s);
            list.truncate(MAX_SESSIONS);
            serde_json::to_vec(&*list).unwrap_or_default()
        };
        self.write(json).await;
    }

    /// Junta as métricas do player à sessão mais recente desse torrent (que
    /// começou há no máximo `max_age_secs` e ainda não tem métricas). Serve
    /// para quando o aviso do player chega depois do fim da sessão.
    pub async fn attach_playback(
        &self,
        hash: &str,
        max_age_secs: u64,
        f: impl FnOnce(&mut Session),
    ) -> bool {
        let json = {
            let mut list = self.list.lock().unwrap();
            let now = now_secs();
            let Some(s) = list
                .iter_mut()
                .find(|s| s.info_hash.eq_ignore_ascii_case(hash))
            else {
                return false;
            };
            if s.ttff_ms.is_some() || now.saturating_sub(s.started_at) > max_age_secs {
                return false;
            }
            f(s);
            serde_json::to_vec(&*list).unwrap_or_default()
        };
        self.write(json).await;
        true
    }

    pub async fn clear(&self) {
        self.list.lock().unwrap().clear();
        self.write(b"[]".to_vec()).await;
    }

    async fn write(&self, json: Vec<u8>) {
        let tmp = self.path.with_extension("json.tmp");
        if tokio::fs::write(&tmp, json).await.is_ok() {
            let _ = tokio::fs::rename(&tmp, &self.path).await;
        }
    }

    pub fn summary(&self) -> Summary {
        let list = self.list.lock().unwrap();
        fn median<T: Copy + PartialOrd>(mut v: Vec<T>) -> Option<T> {
            if v.is_empty() {
                return None;
            }
            v.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
            Some(v[v.len() / 2])
        }
        let ok: Vec<&Session> = list.iter().filter(|s| !s.failed).collect();
        let watched: u64 = ok.iter().map(|s| s.watched_ms).sum();
        let stall: u64 = ok.iter().map(|s| s.stall_ms).sum();
        Summary {
            sessions: list.len() as u32,
            failed: list.iter().filter(|s| s.failed).count() as u32,
            median_ttff_ms: median(ok.iter().filter_map(|s| s.ttff_ms).collect()),
            watched_ms: watched,
            stall_ratio: (watched >= 60_000).then(|| stall as f64 / (watched + stall) as f64),
            median_speed_mibs: median(ok.iter().filter_map(|s| s.avg_speed_mibs).collect()),
            median_peak_peers: median(ok.iter().map(|s| s.peak_peers).filter(|p| *p > 0).collect()),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn session(name: &str, ttff: u64, speed: f64) -> Session {
        Session {
            name: name.into(),
            info_hash: format!("{name}hash"),
            started_at: now_secs(),
            ttff_ms: Some(ttff),
            watched_ms: 60_000,
            avg_speed_mibs: Some(speed),
            peak_peers: 30,
            ..Session::default()
        }
    }

    #[tokio::test]
    async fn guarda_resume_e_limpa() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("sessoes.json");
        let log = SessionLog::open(&path);
        log.push(session("a", 3000, 2.0)).await;
        log.push(session("b", 5000, 8.0)).await;
        log.push(session("c", 1000, 4.0)).await;
        log.push(Session {
            failed: true,
            ..session("d", 0, 0.0)
        })
        .await;

        let again = SessionLog::open(&path);
        assert_eq!(again.list().len(), 4);
        assert_eq!(again.list()[0].name, "d"); // mais recente primeiro
        let s = again.summary();
        assert_eq!((s.sessions, s.failed), (4, 1));
        assert_eq!(s.median_ttff_ms, Some(3000));
        assert_eq!(s.median_speed_mibs, Some(4.0));
        assert_eq!(s.watched_ms, 180_000);
        assert_eq!(s.stall_ratio, Some(0.0));

        again.clear().await;
        assert!(SessionLog::open(&path).list().is_empty());
    }

    #[tokio::test]
    async fn junta_metricas_que_chegam_depois() {
        let dir = tempfile::tempdir().unwrap();
        let log = SessionLog::open(dir.path().join("sessoes.json"));
        log.push(Session {
            ttff_ms: None,
            ..session("x", 0, 1.0)
        })
        .await;
        let ok = log
            .attach_playback("XHASH", 3600, |s| {
                s.ttff_ms = Some(2500);
                s.stalls = 1;
            })
            .await;
        assert!(ok);
        assert_eq!(log.list()[0].ttff_ms, Some(2500));
        // Já tem métricas: não sobrescreve.
        assert!(!log.attach_playback("xhash", 3600, |s| s.stalls = 9).await);
        assert!(!log.attach_playback("outro", 3600, |_| {}).await);
    }
}
