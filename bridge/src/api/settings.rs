//! Ajustes (tela Ajustes) e estatísticas das sessões (tela Painel).

use std::path::Path;

use crate::state::{
    data_dir, engine_if_started, engine_settings, on_runtime, peer_cache, save_engine_settings,
    session_log, source_history, NetSettings, CACHE_SUBDIR,
};

/// Ajustes do motor como a tela vê.
pub struct EngineSettings {
    /// KiB/s; 0 = sem limite. Muda na hora, mesmo com vídeo tocando.
    pub upload_limit_kib: u32,
    pub download_limit_kib: u32,
    /// Os campos abaixo valem ao reabrir o app (o motor já está rodando).
    pub utp: bool,
    pub upnp: bool,
    /// 0 = aleatória.
    pub listen_port: u16,
    pub peer_limit: u32,
    /// Pasta escolhida para o cache (vazio = padrão do app).
    pub cache_dir: String,
}

/// Onde as coisas ficam e quanto ocupam.
pub struct StorageInfo {
    pub data_dir: String,
    /// Pasta que o cache usa de fato (a padrão ou a subpasta da escolhida).
    pub cache_path: String,
    pub cache_bytes: i64,
    /// Nome da subpasta criada dentro da pasta escolhida.
    pub cache_subdir: String,
}

pub struct SaveResult {
    /// Alguma mudança só vale ao reabrir o app.
    pub needs_restart: bool,
}

#[flutter_rust_bridge::frb(sync)]
pub fn get_engine_settings() -> EngineSettings {
    let n = engine_settings();
    EngineSettings {
        upload_limit_kib: n.upload_limit_kib,
        download_limit_kib: n.download_limit_kib,
        utp: n.utp,
        upnp: n.upnp,
        listen_port: n.listen_port,
        peer_limit: n.peer_limit,
        cache_dir: n.cache_dir,
    }
}

/// Valores padrão (para o botão "Restaurar padrão").
#[flutter_rust_bridge::frb(sync)]
pub fn default_engine_settings() -> EngineSettings {
    let n = NetSettings::default();
    EngineSettings {
        upload_limit_kib: n.upload_limit_kib,
        download_limit_kib: n.download_limit_kib,
        utp: n.utp,
        upnp: n.upnp,
        listen_port: n.listen_port,
        peer_limit: n.peer_limit,
        cache_dir: n.cache_dir,
    }
}

/// Confere e salva. Os limites de velocidade valem na hora; o resto, ao
/// reabrir o app (se o motor já estiver rodando).
pub async fn set_engine_settings(settings: EngineSettings) -> anyhow::Result<SaveResult> {
    on_runtime(async move {
        let new = validate(settings)?;
        let old = engine_settings();
        save_engine_settings(new.clone()).await?;
        let mut needs_restart = false;
        if let Some(engine) = engine_if_started() {
            let bps = |kib: u32| (kib > 0).then(|| kib.saturating_mul(1024));
            engine.set_rate_limits(bps(new.upload_limit_kib), bps(new.download_limit_kib));
            needs_restart = (
                new.utp,
                new.upnp,
                new.listen_port,
                new.peer_limit,
                new.cache_path(),
            ) != (
                old.utp,
                old.upnp,
                old.listen_port,
                old.peer_limit,
                old.cache_path(),
            );
        }
        Ok(SaveResult { needs_restart })
    })
    .await
}

fn validate(s: EngineSettings) -> anyhow::Result<NetSettings> {
    if !(20..=500).contains(&s.peer_limit) {
        anyhow::bail!("pares por vídeo: use de 20 a 500");
    }
    if s.listen_port != 0 && s.listen_port < 1024 {
        anyhow::bail!("porta: use 0 (aleatória) ou de 1024 a 65535");
    }
    let cache_dir = s.cache_dir.trim().to_owned();
    if !cache_dir.is_empty() {
        let p = Path::new(&cache_dir);
        if !p.is_absolute() {
            anyhow::bail!("pasta do cache: use o caminho completo (ex.: D:\\Videos)");
        }
        if !p.is_dir() {
            anyhow::bail!("pasta do cache não encontrada: {cache_dir}");
        }
        // Confere se dá para escrever lá (cria e apaga a subpasta do app).
        let probe = p.join(CACHE_SUBDIR).join(".teste-escrita");
        std::fs::create_dir_all(probe.parent().unwrap())
            .and_then(|_| std::fs::write(&probe, b"ok"))
            .and_then(|_| std::fs::remove_file(&probe))
            .map_err(|e| anyhow::anyhow!("sem permissão para gravar em {cache_dir}: {e}"))?;
    }
    Ok(NetSettings {
        upload_limit_kib: s.upload_limit_kib,
        download_limit_kib: s.download_limit_kib,
        utp: s.utp,
        upnp: s.upnp,
        listen_port: s.listen_port,
        peer_limit: s.peer_limit,
        cache_dir,
    })
}

fn dir_size(path: &Path) -> u64 {
    let Ok(entries) = std::fs::read_dir(path) else {
        return 0;
    };
    entries
        .flatten()
        .map(|e| match e.metadata() {
            Ok(m) if m.is_dir() => dir_size(&e.path()),
            Ok(m) => m.len(),
            Err(_) => 0,
        })
        .sum()
}

pub async fn storage_info() -> anyhow::Result<StorageInfo> {
    on_runtime(async move {
        let cache = engine_settings().cache_path();
        let bytes = tokio::task::spawn_blocking({
            let cache = cache.clone();
            move || dir_size(&cache)
        })
        .await
        .unwrap_or(0);
        Ok(StorageInfo {
            data_dir: data_dir().display().to_string(),
            cache_path: cache.display().to_string(),
            cache_bytes: bytes.min(i64::MAX as u64) as i64,
            cache_subdir: CACHE_SUBDIR.to_owned(),
        })
    })
    .await
}

/// Esquece velocidade, espera e travamentos de cada fonte (a nota volta a
/// depender só dos trackers e do addon).
pub async fn clear_source_history() -> anyhow::Result<()> {
    on_runtime(async move {
        source_history().clear().await;
        Ok(())
    })
    .await
}

/// Esquece os pares guardados de cada torrent.
pub async fn clear_peer_cache() -> anyhow::Result<()> {
    on_runtime(async move {
        peer_cache().clear().await;
        Ok(())
    })
    .await
}

// ---------- Painel ----------

/// Uma reprodução. Tempos em ms; negativo = não medido.
pub struct SessionEntry {
    pub name: String,
    pub info_hash: String,
    /// Segundos desde 1970.
    pub started_at: i64,
    pub ready_ms: i64,
    pub ttff_ms: i64,
    pub watched_ms: i64,
    pub stalls: u32,
    pub stall_ms: i64,
    /// MiB/s; negativo = não medido.
    pub avg_speed_mibs: f64,
    pub peak_peers: u32,
    pub trackers: u32,
    pub failed: bool,
}

pub struct SessionSummary {
    pub sessions: u32,
    pub failed: u32,
    pub median_ttff_ms: i64,
    pub watched_ms: i64,
    /// 0 a 1; negativo = pouco tempo assistido para medir.
    pub stall_ratio: f64,
    pub median_speed_mibs: f64,
    pub median_peak_peers: i32,
}

fn ms(v: Option<u64>) -> i64 {
    v.map_or(-1, |v| v.min(i64::MAX as u64) as i64)
}

/// Últimas reproduções (mais recentes primeiro).
#[flutter_rust_bridge::frb(sync)]
pub fn session_list() -> Vec<SessionEntry> {
    session_log()
        .list()
        .into_iter()
        .map(|s| SessionEntry {
            name: s.name,
            info_hash: s.info_hash,
            started_at: s.started_at.min(i64::MAX as u64) as i64,
            ready_ms: ms(s.ready_ms),
            ttff_ms: ms(s.ttff_ms),
            watched_ms: ms(Some(s.watched_ms)),
            stalls: s.stalls,
            stall_ms: ms(Some(s.stall_ms)),
            avg_speed_mibs: s.avg_speed_mibs.unwrap_or(-1.0),
            peak_peers: s.peak_peers,
            trackers: s.trackers,
            failed: s.failed,
        })
        .collect()
}

#[flutter_rust_bridge::frb(sync)]
pub fn session_summary() -> SessionSummary {
    let s = session_log().summary();
    SessionSummary {
        sessions: s.sessions,
        failed: s.failed,
        median_ttff_ms: ms(s.median_ttff_ms),
        watched_ms: ms(Some(s.watched_ms)),
        stall_ratio: s.stall_ratio.unwrap_or(-1.0),
        median_speed_mibs: s.median_speed_mibs.unwrap_or(-1.0),
        median_peak_peers: s
            .median_peak_peers
            .map_or(-1, |p| p.min(i32::MAX as u32) as i32),
    }
}

pub async fn clear_session_log() -> anyhow::Result<()> {
    on_runtime(async move {
        session_log().clear().await;
        Ok(())
    })
    .await
}

#[cfg(test)]
mod tests {
    use super::*;

    fn base() -> EngineSettings {
        default_engine_settings()
    }

    #[test]
    fn valida_limites() {
        assert!(validate(EngineSettings {
            peer_limit: 5,
            ..base()
        })
        .is_err());
        assert!(validate(EngineSettings {
            peer_limit: 900,
            ..base()
        })
        .is_err());
        assert!(validate(EngineSettings {
            listen_port: 80,
            ..base()
        })
        .is_err());
        assert!(validate(EngineSettings {
            listen_port: 51413,
            ..base()
        })
        .is_ok());
        assert!(validate(EngineSettings {
            cache_dir: "relativa/pasta".into(),
            ..base()
        })
        .is_err());
        assert!(validate(EngineSettings {
            cache_dir: "/nao/existe/mesmo".into(),
            ..base()
        })
        .is_err());
    }

    #[test]
    fn pasta_escolhida_usa_subpasta_e_nao_apaga_nada_do_usuario() {
        let dir = tempfile::tempdir().unwrap();
        std::fs::write(dir.path().join("meu-filme.mkv"), b"x").unwrap();
        let n = validate(EngineSettings {
            cache_dir: dir.path().display().to_string(),
            ..base()
        })
        .unwrap();
        // O cache é a subpasta do app, não a pasta escolhida.
        assert_eq!(n.cache_path(), dir.path().join(CACHE_SUBDIR));
        // A checagem de escrita não deixa lixo nem mexe no que já existia.
        assert!(dir.path().join("meu-filme.mkv").exists());
        assert!(!dir
            .path()
            .join(CACHE_SUBDIR)
            .join(".teste-escrita")
            .exists());
        // Vazio = pasta padrão do app.
        assert_eq!(
            validate(base()).unwrap().cache_path(),
            data_dir().join("cache")
        );
    }
}
