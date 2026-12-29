//! Estado interno da ponte: não é exportado para o Dart.
//!
//! - Um runtime Tokio próprio: o flutter_rust_bridge executa as funções async
//!   no executor dele, mas reqwest/librqbit precisam do Tokio. Cada chamada
//!   async da API roda a tarefa aqui com [`on_runtime`].
//! - Uma única instância do atualizador de trackers, criada na primeira vez.

use std::future::Future;
use std::path::{Path, PathBuf};
use std::sync::{Arc, OnceLock};
use std::time::Duration;

use tokio::sync::OnceCell;
use trackerboost_updater::fetch::HttpFetcher;
use trackerboost_updater::store::Store;
use trackerboost_updater::{Config, Updater};

pub(crate) type TrackerUpdater = Updater<HttpFetcher>;

pub(crate) fn runtime() -> &'static tokio::runtime::Runtime {
    static RT: OnceLock<tokio::runtime::Runtime> = OnceLock::new();
    RT.get_or_init(|| {
        tokio::runtime::Builder::new_multi_thread()
            .worker_threads(2)
            .thread_name("voltz")
            .enable_all()
            .build()
            .expect("não foi possível criar o runtime Tokio")
    })
}

/// Roda `fut` no runtime Tokio da ponte e espera o resultado.
pub(crate) async fn on_runtime<F, T>(fut: F) -> anyhow::Result<T>
where
    F: Future<Output = anyhow::Result<T>> + Send + 'static,
    T: Send + 'static,
{
    runtime()
        .spawn(fut)
        .await
        .map_err(|e| anyhow::anyhow!("tarefa interna falhou: {e}"))?
}

/// Pasta de dados do app.
static DATA_DIR: OnceLock<PathBuf> = OnceLock::new();

/// Fixa a pasta de dados. Só a primeira chamada vale: precisa vir antes de
/// qualquer outra função do core.
pub(crate) fn set_data_dir(dir: PathBuf) {
    let _ = DATA_DIR.set(dir);
}

/// Windows: `%LOCALAPPDATA%\Voltz`. Linux: `~/.local/share/voltz`.
/// Android: a pasta particular do app, informada pelo Dart ao iniciar.
/// `VOLTZ_DATA` sobrescreve, útil para testes.
pub(crate) fn data_dir() -> PathBuf {
    DATA_DIR
        .get_or_init(|| {
            if let Some(dir) = std::env::var_os("VOLTZ_DATA") {
                return dir.into();
            }
            if let Some(local) = std::env::var_os("LOCALAPPDATA") {
                let local = PathBuf::from(local);
                return adopt_old_dir(&local.join("TrackerBoost"), local.join("Voltz"));
            }
            if let Some(home) = std::env::var_os("HOME") {
                let share = PathBuf::from(home).join(".local/share");
                return adopt_old_dir(&share.join("trackerboost"), share.join("voltz"));
            }
            std::env::temp_dir().join("voltz")
        })
        .clone()
}

/// O app já se chamou TrackerBoost: na primeira abertura com o nome novo, a pasta
/// antiga (continuar assistindo, addons, ajustes, cache) passa a ser a nova.
/// Se não der para renomear, continua na antiga em vez de perder os dados.
fn adopt_old_dir(old: &Path, new: PathBuf) -> PathBuf {
    if new.exists() || !old.is_dir() {
        return new;
    }
    match std::fs::rename(old, &new) {
        Ok(()) => new,
        Err(_) => old.to_owned(),
    }
}

#[cfg(test)]
mod adopt_tests {
    use super::*;

    #[test]
    fn leva_os_dados_da_pasta_antiga_uma_vez_so() {
        let tmp = tempfile::tempdir().unwrap();
        let (old, new) = (tmp.path().join("antiga"), tmp.path().join("nova"));
        // Nada instalado antes.
        assert_eq!(adopt_old_dir(&old, new.clone()), new);
        assert!(!new.exists());
        // Dados do nome antigo passam para o novo.
        std::fs::create_dir(&old).unwrap();
        std::fs::write(old.join("history.json"), "x").unwrap();
        assert_eq!(adopt_old_dir(&old, new.clone()), new);
        assert!(new.join("history.json").exists() && !old.exists());
        // Com as duas, a nova nunca é sobrescrita.
        std::fs::create_dir(&old).unwrap();
        assert_eq!(adopt_old_dir(&old, new.clone()), new);
        assert!(new.join("history.json").exists() && old.exists());
    }
}

/// O atualizador de trackers, criado (e carregado do disco) na primeira chamada.
pub(crate) async fn updater() -> anyhow::Result<Arc<TrackerUpdater>> {
    static CELL: OnceCell<Arc<TrackerUpdater>> = OnceCell::const_new();
    CELL.get_or_try_init(|| async {
        let store = Store::open(data_dir().join("trackers")).await?;
        let fetcher = HttpFetcher::new(Duration::from_secs(20), 1 << 20)?;
        let up = Arc::new(Updater::load(Config::default(), fetcher, store).await?);
        // Renova a lista sozinho enquanto o app estiver aberto. Nos testes não,
        // para eles controlarem quando a rede é usada.
        if !cfg!(test) {
            let (alive, shutdown) = tokio::sync::watch::channel(false);
            let background = up.clone();
            tokio::spawn(async move {
                background.run(shutdown).await;
                drop(alive); // solto antes, encerraria o laço
            });
        }
        anyhow::Ok(up)
    })
    .await
    .cloned()
}

/// O atualizador já com alguma lista, para medir e tocar: na primeira execução
/// espera ela chegar, sem travar quem está sem internet.
pub(crate) async fn updater_with_list() -> anyhow::Result<Arc<TrackerUpdater>> {
    let up = updater().await?;
    up.ensure_list(Duration::from_secs(8)).await;
    Ok(up)
}

// ---------- Addons ----------

use tokio::sync::Mutex;
use trackerboost_addons::{AddonClient, ClientConfig, Registry, CINEMETA_URL, OPENSUBTITLES_URL};

/// Versões do conjunto de addons de fábrica:
/// 1 = Cinemeta.
/// 2 = + TMDB em português (instância comunitária) na frente.
/// 3 = só Cinemeta de novo: o TMDB comunitário levava vários segundos por
///     catálogo e por título; estabilidade vale mais que o idioma. Quem estava
///     na versão 2 tem o TMDB removido uma vez (instalar de novo pela aba
///     Addons continua possível, e aí ele fica).
/// 4 = + OpenSubtitles, o addon de legendas do Stremio. Quem remover não o vê
///     voltar.
const DEFAULTS_VERSION: u32 = 4;

/// Id do addon TMDB instalado de fábrica na versão 2.
const TMDB_ADDON_ID: &str = "tmdb-addon";

/// Cliente HTTP dos addons (com proteção SSRF e timeouts da etapa 4).
pub(crate) fn addon_client() -> anyhow::Result<AddonClient> {
    static CLIENT: OnceLock<AddonClient> = OnceLock::new();
    if let Some(c) = CLIENT.get() {
        return Ok(c.clone());
    }
    let c = AddonClient::new(ClientConfig::default())?;
    Ok(CLIENT.get_or_init(|| c).clone())
}

/// Registro de addons instalados. Na primeira vez, instala o Cinemeta.
/// Sem internet, o registro abre vazio e a instalação é tentada de novo depois.
pub(crate) async fn registry() -> anyhow::Result<&'static Mutex<Registry>> {
    static CELL: OnceCell<Mutex<Registry>> = OnceCell::const_new();
    let reg = CELL
        .get_or_try_init(|| async {
            let r = Registry::open(data_dir().join("addons.json")).await?;
            anyhow::Ok(Mutex::new(r))
        })
        .await?;
    // Aplica os addons de fábrica que faltam, uma vez por execução do app
    // (sem internet, cada chamada esperaria o timeout de novo). Cada versão só
    // é marcada depois de instalar: se falhar, tenta de novo na próxima abertura.
    static DEFAULTS_TRIED: std::sync::atomic::AtomicBool =
        std::sync::atomic::AtomicBool::new(false);
    if !DEFAULTS_TRIED.swap(true, std::sync::atomic::Ordering::SeqCst) {
        let client = addon_client()?;
        let mut guard = reg.lock().await;
        if guard.defaults_version() < 1 {
            if let Ok(cinemeta) = client.install(CINEMETA_URL).await {
                guard.add(cinemeta).await?;
                guard.set_defaults_version(1).await?;
            }
        }
        if guard.defaults_version() == 2 {
            guard.remove(TMDB_ADDON_ID).await?;
            // Garante que o Cinemeta continue instalado (e primeiro).
            if guard.get("com.linvo.cinemeta").is_none() {
                if let Ok(cinemeta) = client.install(CINEMETA_URL).await {
                    guard.add_front(cinemeta).await?;
                }
            }
        }
        if (1..3).contains(&guard.defaults_version()) {
            guard.set_defaults_version(3).await?;
        }
        if guard.defaults_version() == 3 {
            if let Ok(subtitles) = client.install(OPENSUBTITLES_URL).await {
                guard.add(subtitles).await?;
                guard.set_defaults_version(DEFAULTS_VERSION).await?;
            }
        }
    }
    Ok(reg)
}

/// Cópia da lista de addons (para não segurar o lock durante a rede).
pub(crate) async fn installed_addons() -> anyhow::Result<Vec<trackerboost_addons::Addon>> {
    Ok(registry().await?.lock().await.list().to_vec())
}

// ---------- Motor de torrent ----------

use trackerboost_engine::{Engine, EngineConfig};

/// O motor (sessão librqbit + servidor de streaming local), criado na primeira
/// reprodução. O cache de uma execução anterior é apagado antes: cada vídeo
/// baixado é removido ao fechar, mas um fechamento forçado do app deixaria sobras.
pub(crate) async fn engine() -> anyhow::Result<&'static Engine> {
    engine_cell()
        .get_or_try_init(|| async {
            let net = engine_settings();
            let cache = net.cache_path();
            let _ = tokio::fs::remove_dir_all(&cache).await;
            let cfg = EngineConfig {
                utp: net.utp,
                upnp: net.upnp,
                listen_port: net.listen_port,
                peer_limit: Some(net.peer_limit as usize),
                upload_bps: kib_to_bps(net.upload_limit_kib),
                download_bps: kib_to_bps(net.download_limit_kib),
                dht_file: Some(data_dir().join("dht.json")),
                ..EngineConfig::new(cache)
            };
            Engine::start(cfg).await
        })
        .await
}

fn engine_cell() -> &'static OnceCell<Engine> {
    static CELL: OnceCell<Engine> = OnceCell::const_new();
    &CELL
}

/// O motor, se já foi iniciado (sem iniciar).
pub(crate) fn engine_if_started() -> Option<&'static Engine> {
    engine_cell().get()
}

fn kib_to_bps(kib: u32) -> Option<u32> {
    (kib > 0).then(|| kib.saturating_mul(1024))
}

/// Ajustes do motor (salvos em `settings.json`).
#[derive(Debug, Clone, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub(crate) struct NetSettings {
    /// KiB/s; 0 = sem limite.
    pub upload_limit_kib: u32,
    pub download_limit_kib: u32,
    pub utp: bool,
    pub upnp: bool,
    /// 0 = porta aleatória.
    pub listen_port: u16,
    pub peer_limit: u32,
    /// Pasta escolhida para o cache (o app usa uma subpasta dela). Vazio = padrão.
    pub cache_dir: String,
}

impl Default for NetSettings {
    fn default() -> Self {
        // No app: TCP + uTP (muitos clientes, como o qBittorrent, preferem uTP)
        // e mais pares por torrent que o padrão do librqbit (128), para ter
        // reserva quando pares parados forem trocados.
        Self {
            upload_limit_kib: 0,
            download_limit_kib: 0,
            utp: true,
            upnp: true,
            listen_port: 0,
            // Aparelhos de 32 bits (a maioria das TVs): menos pares, para sobrar
            // processador para o vídeo.
            peer_limit: if cfg!(target_arch = "arm") { 60 } else { 200 },
            cache_dir: String::new(),
        }
    }
}

/// Subpasta que o app cria (e apaga) dentro da pasta escolhida: nunca apaga a
/// pasta do usuário em si.
pub(crate) const CACHE_SUBDIR: &str = "Voltz-cache";

impl NetSettings {
    pub(crate) fn cache_path(&self) -> PathBuf {
        if self.cache_dir.trim().is_empty() {
            data_dir().join("cache")
        } else {
            PathBuf::from(self.cache_dir.trim()).join(CACHE_SUBDIR)
        }
    }
}

pub(crate) fn engine_settings() -> NetSettings {
    settings_cell()
        .read()
        .unwrap()
        .net
        .clone()
        .unwrap_or_default()
}

pub(crate) async fn save_engine_settings(net: NetSettings) -> anyhow::Result<()> {
    save_settings(|s| s.net = Some(net)).await
}

// ---------- Configurações ----------

/// Quantos trackers do Voltz entram em cada vídeo.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum TrackerPreset {
    Light,
    Balanced,
    Max,
}

impl TrackerPreset {
    pub(crate) fn parse(s: &str) -> Option<Self> {
        match s {
            "light" => Some(Self::Light),
            "balanced" => Some(Self::Balanced),
            "max" => Some(Self::Max),
            _ => None,
        }
    }

    pub(crate) fn as_str(self) -> &'static str {
        match self {
            Self::Light => "light",
            Self::Balanced => "balanced",
            Self::Max => "max",
        }
    }
}

#[derive(Debug, Clone, Default, serde::Serialize, serde::Deserialize)]
struct Settings {
    #[serde(default)]
    tracker_preset: Option<String>,
    /// Verificar a disponibilidade real das fontes nos trackers (scrape).
    #[serde(default)]
    probe_sources: Option<bool>,
    #[serde(default)]
    net: Option<NetSettings>,
}

fn settings_cell() -> &'static std::sync::RwLock<Settings> {
    static CELL: OnceLock<std::sync::RwLock<Settings>> = OnceLock::new();
    CELL.get_or_init(|| {
        let settings = std::fs::read(data_dir().join("settings.json"))
            .ok()
            .and_then(|b| serde_json::from_slice::<Settings>(&b).ok())
            .unwrap_or_default();
        std::sync::RwLock::new(settings)
    })
}

async fn save_settings(change: impl FnOnce(&mut Settings)) -> anyhow::Result<()> {
    let snapshot = {
        let mut s = settings_cell().write().unwrap();
        change(&mut s);
        s.clone()
    };
    tokio::fs::create_dir_all(data_dir()).await?;
    let path = data_dir().join("settings.json");
    let tmp = path.with_extension("tmp");
    tokio::fs::write(&tmp, serde_json::to_vec_pretty(&snapshot)?).await?;
    tokio::fs::rename(&tmp, &path).await?;
    Ok(())
}

/// Padrão "max": nos testes, mais trackers sempre acharam mais pares.
pub(crate) fn tracker_preset() -> TrackerPreset {
    settings_cell()
        .read()
        .unwrap()
        .tracker_preset
        .as_deref()
        .and_then(TrackerPreset::parse)
        .unwrap_or(TrackerPreset::Max)
}

pub(crate) async fn save_tracker_preset(preset: TrackerPreset) -> anyhow::Result<()> {
    save_settings(|s| s.tracker_preset = Some(preset.as_str().to_owned())).await
}

/// Padrão: ligado. Perguntar aos trackers é o mesmo que o player já faz ao
/// tocar, só que antes, para escolher a melhor fonte.
pub(crate) fn probe_sources_enabled() -> bool {
    settings_cell()
        .read()
        .unwrap()
        .probe_sources
        .unwrap_or(true)
}

pub(crate) async fn save_probe_sources(enabled: bool) -> anyhow::Result<()> {
    save_settings(|s| s.probe_sources = Some(enabled)).await
}

/// O que cada fonte entregou ao ser tocada neste PC (`fontes.json`).
pub(crate) fn source_history() -> &'static trackerboost_probe::History {
    static H: OnceLock<trackerboost_probe::History> = OnceLock::new();
    H.get_or_init(|| {
        let _ = std::fs::create_dir_all(data_dir());
        trackerboost_probe::History::open(data_dir().join("fontes.json"))
    })
}

/// Pares que entregaram dados em cada torrent (`pares.json`).
pub(crate) fn peer_cache() -> &'static trackerboost_probe::PeerCache {
    static C: OnceLock<trackerboost_probe::PeerCache> = OnceLock::new();
    C.get_or_init(|| {
        let _ = std::fs::create_dir_all(data_dir());
        trackerboost_probe::PeerCache::open(data_dir().join("pares.json"))
    })
}

/// Registro das últimas reproduções, para o Painel (`sessoes.json`).
pub(crate) fn session_log() -> &'static trackerboost_probe::SessionLog {
    static L: OnceLock<trackerboost_probe::SessionLog> = OnceLock::new();
    L.get_or_init(|| {
        let _ = std::fs::create_dir_all(data_dir());
        trackerboost_probe::SessionLog::open(data_dir().join("sessoes.json"))
    })
}
