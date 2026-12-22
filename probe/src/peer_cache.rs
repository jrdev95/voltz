//! Cache de pares por torrent: os pares que mais entregaram dados da última
//! vez são tentados primeiro quando o mesmo torrent abre de novo
//! (continuar assistindo, próximo episódio do mesmo pacote). Fica em
//! `pares.json` na pasta de dados; nada sai do computador.

use std::collections::HashMap;
use std::net::SocketAddr;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::{SystemTime, UNIX_EPOCH};

use serde::{Deserialize, Serialize};

/// Pares guardados por torrent (os melhores primeiro).
pub const MAX_PEERS_PER_TORRENT: usize = 50;
const MAX_TORRENTS: usize = 300;
/// Depois disso os endereços provavelmente mudaram (IP dinâmico).
const MAX_AGE_SECS: u64 = 14 * 24 * 3600;

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
struct Entry {
    peers: Vec<SocketAddr>,
    updated: u64,
}

pub struct PeerCache {
    path: PathBuf,
    map: Mutex<HashMap<String, Entry>>,
}

fn now_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

impl PeerCache {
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

    /// Pares guardados (vazio se não há ou se estão velhos demais).
    /// Apaga tudo (arquivo incluído).
    pub async fn clear(&self) {
        self.map.lock().unwrap().clear();
        let tmp = self.path.with_extension("json.tmp");
        if tokio::fs::write(&tmp, b"{}").await.is_ok() {
            let _ = tokio::fs::rename(&tmp, &self.path).await;
        }
    }

    pub fn get(&self, hash: &str) -> Vec<SocketAddr> {
        let map = self.map.lock().unwrap();
        match map.get(&hash.to_ascii_lowercase()) {
            Some(e) if now_secs().saturating_sub(e.updated) <= MAX_AGE_SECS => e.peers.clone(),
            _ => Vec::new(),
        }
    }

    /// Guarda os melhores pares desta sessão na frente; os antigos que não
    /// apareceram agora ficam atrás, até o limite.
    pub async fn remember(&self, hash: &str, best_first: &[SocketAddr]) {
        if best_first.is_empty() {
            return;
        }
        let json = {
            let mut map = self.map.lock().unwrap();
            let entry = map.entry(hash.to_ascii_lowercase()).or_default();
            let mut merged: Vec<SocketAddr> = Vec::with_capacity(MAX_PEERS_PER_TORRENT);
            for a in best_first.iter().chain(entry.peers.iter()) {
                if merged.len() >= MAX_PEERS_PER_TORRENT {
                    break;
                }
                if !merged.contains(a) {
                    merged.push(*a);
                }
            }
            entry.peers = merged;
            entry.updated = now_secs();
            if map.len() > MAX_TORRENTS {
                let mut by_age: Vec<(String, u64)> =
                    map.iter().map(|(k, v)| (k.clone(), v.updated)).collect();
                by_age.sort_by_key(|(_, t)| *t);
                for (k, _) in by_age.into_iter().take(map.len() - MAX_TORRENTS) {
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

    fn addr(s: &str) -> SocketAddr {
        s.parse().unwrap()
    }

    #[tokio::test]
    async fn guarda_melhores_na_frente_e_rele() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("pares.json");
        let c = PeerCache::open(&path);
        assert!(c.get("ABC").is_empty());
        c.remember("ABC", &[addr("1.2.3.4:6881"), addr("5.6.7.8:51413")])
            .await;
        c.remember("abc", &[addr("9.9.9.9:1"), addr("1.2.3.4:6881")])
            .await;
        let again = PeerCache::open(&path);
        assert_eq!(
            again.get("abc"),
            vec![
                addr("9.9.9.9:1"),
                addr("1.2.3.4:6881"),
                addr("5.6.7.8:51413")
            ]
        );
    }

    #[tokio::test]
    async fn limite_por_torrent() {
        let dir = tempfile::tempdir().unwrap();
        let c = PeerCache::open(dir.path().join("pares.json"));
        let many: Vec<SocketAddr> = (0..80u16)
            .map(|i| SocketAddr::from(([10, 0, 0, 1], 1000 + i)))
            .collect();
        c.remember("x", &many).await;
        assert_eq!(c.get("x").len(), MAX_PEERS_PER_TORRENT);
        assert_eq!(c.get("x")[0], many[0]);
    }
}
