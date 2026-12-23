//! Orquestração da atualização da lista de trackers.

use std::io;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, RwLock};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use thiserror::Error;
use tokio::sync::watch;
use trackerboost_core::trackers;
use url::Url;

use crate::fetch::Fetcher;
use crate::store::{SourceStatus, Status, Store};

/// Uma lista de trackers e os endereços onde ela pode ser baixada.
/// Os espelhos são tentados em ordem até um responder.
#[derive(Debug, Clone)]
pub struct Source {
    pub name: String,
    pub mirrors: Vec<Url>,
}

impl Source {
    pub fn new(name: &str, mirrors: &[&str]) -> Self {
        Self {
            name: name.to_owned(),
            mirrors: mirrors
                .iter()
                .map(|m| Url::parse(m).expect("URL fixa válida"))
                .collect(),
        }
    }
}

/// Fontes padrão, **em ordem de qualidade**. Todas são baixadas; a lista final
/// junta todas sem repetição, nesta ordem. Como o limite por torrent corta do
/// fim, os trackers das listas "best" e do newTrackon sempre entram primeiro.
pub fn default_sources() -> Vec<Source> {
    vec![
        Source::new(
            "ngosang best",
            &[
                "https://raw.githubusercontent.com/ngosang/trackerslist/master/trackers_best.txt",
                "https://ngosang.github.io/trackerslist/trackers_best.txt",
                "https://cdn.jsdelivr.net/gh/ngosang/trackerslist@master/trackers_best.txt",
            ],
        ),
        // Testados a cada poucos minutos; só os com alta disponibilidade.
        Source::new("newTrackon stable", &["https://newtrackon.com/api/stable"]),
        Source::new(
            "XIU2 best",
            &[
                "https://raw.githubusercontent.com/XIU2/TrackersListCollection/master/best.txt",
                "https://cdn.jsdelivr.net/gh/XIU2/TrackersListCollection@master/best.txt",
            ],
        ),
        Source::new(
            "ngosang all",
            &[
                "https://raw.githubusercontent.com/ngosang/trackerslist/master/trackers_all.txt",
                "https://ngosang.github.io/trackerslist/trackers_all.txt",
                "https://cdn.jsdelivr.net/gh/ngosang/trackerslist@master/trackers_all.txt",
            ],
        ),
        Source::new(
            "XIU2 all",
            &[
                "https://raw.githubusercontent.com/XIU2/TrackersListCollection/master/all.txt",
                "https://cdn.jsdelivr.net/gh/XIU2/TrackersListCollection@master/all.txt",
            ],
        ),
    ]
}

#[derive(Debug, Clone)]
pub struct Config {
    pub sources: Vec<Source>,
    /// De quanto em quanto tempo buscar uma lista nova (padrão: 24 h).
    pub interval: Duration,
    /// Depois de uma falha, espera isto antes de tentar de novo (padrão: 30 min).
    pub retry_after: Duration,
    /// Frequência com que o laço de fundo verifica se é hora (padrão: 10 min).
    pub check_every: Duration,
    /// Uma fonte que devolve menos trackers válidos que isto é tratada como
    /// suspeita (página de erro, arquivo truncado) e ignorada. A lista final
    /// também precisa ter pelo menos isto.
    pub min_trackers: usize,
}

impl Default for Config {
    fn default() -> Self {
        Self {
            sources: default_sources(),
            interval: Duration::from_secs(24 * 60 * 60),
            retry_after: Duration::from_secs(30 * 60),
            check_every: Duration::from_secs(10 * 60),
            min_trackers: 5,
        }
    }
}

#[derive(Debug, Error)]
pub enum UpdateError {
    #[error("já existe uma atualização em andamento")]
    AlreadyRunning,
    #[error("todas as fontes falharam: {0}")]
    AllSourcesFailed(String),
    #[error("erro ao salvar no disco: {0}")]
    Io(#[from] io::Error),
}

/// Por que um tracker ou lista personalizada foi recusado.
#[derive(Debug, Error)]
pub enum CustomError {
    #[error("tracker inválido: {0:?}")]
    InvalidTracker(trackers::Discard),
    #[error("a lista precisa ser uma URL https:// válida")]
    InvalidSource,
    #[error("já está na lista")]
    AlreadyExists,
    #[error("erro ao salvar no disco: {0}")]
    Io(#[from] io::Error),
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct UpdateOutcome {
    /// Trackers únicos na lista final.
    pub trackers: usize,
    /// Entradas descartadas (inválidas ou repetidas entre fontes).
    pub discarded: usize,
    /// Resultado de cada fonte, na ordem da configuração.
    pub sources: Vec<SourceStatus>,
}

pub struct Updater<F: Fetcher> {
    cfg: Config,
    fetcher: F,
    store: Store,
    /// Lista em uso. `Arc` para leitores pegarem uma cópia barata e soltarem o lock na hora.
    current: RwLock<Arc<Vec<Url>>>,
    /// Trackers adicionados pelo usuário: entram sempre, na frente dos baixados.
    custom_trackers: RwLock<Vec<Url>>,
    /// Listas adicionadas pelo usuário: baixadas junto com as fontes padrão.
    custom_sources: RwLock<Vec<Url>>,
    status: Mutex<Status>,
    /// Garante uma atualização por vez (`try_lock`: quem chega depois desiste).
    running: tokio::sync::Mutex<()>,
    playback_active: AtomicBool,
}

impl<F: Fetcher> Updater<F> {
    /// Carrega a última lista válida do disco (ou começa vazia, na primeira execução).
    /// Não acessa a rede: o app abre instantaneamente mesmo offline.
    pub async fn load(cfg: Config, fetcher: F, store: Store) -> io::Result<Self> {
        let list = store.load_trackers().await?.unwrap_or_default();
        let custom_trackers = store.load_custom_trackers().await?;
        let custom_sources = store.load_custom_sources().await?;
        let status = store.load_status().await;
        Ok(Self {
            cfg,
            fetcher,
            store,
            current: RwLock::new(Arc::new(list)),
            custom_trackers: RwLock::new(custom_trackers),
            custom_sources: RwLock::new(custom_sources),
            status: Mutex::new(status),
            running: tokio::sync::Mutex::new(()),
            playback_active: AtomicBool::new(false),
        })
    }

    /// Lista em uso agora: os personalizados primeiro, depois os baixados,
    /// sem repetição. Nunca bloqueia esperando a rede.
    pub fn trackers(&self) -> Arc<Vec<Url>> {
        let custom = self.custom_trackers.read().unwrap().clone();
        let downloaded = self.current.read().unwrap().clone();
        if custom.is_empty() {
            return downloaded;
        }
        Arc::new(trackers::merge(&custom, &downloaded, usize::MAX))
    }

    /// Quantos trackers vieram das listas baixadas (sem os personalizados).
    pub fn downloaded_count(&self) -> usize {
        self.current.read().unwrap().len()
    }

    pub fn custom_trackers(&self) -> Vec<Url> {
        self.custom_trackers.read().unwrap().clone()
    }

    pub fn custom_sources(&self) -> Vec<Url> {
        self.custom_sources.read().unwrap().clone()
    }

    /// Adiciona um tracker seu. Vale na hora, sem esperar atualização.
    pub async fn add_custom_tracker(&self, raw: &str) -> Result<Url, CustomError> {
        let url = trackers::normalize(raw).map_err(CustomError::InvalidTracker)?;
        let list = {
            let mut list = self.custom_trackers.write().unwrap();
            if list.contains(&url) {
                return Err(CustomError::AlreadyExists);
            }
            list.push(url.clone());
            list.clone()
        };
        self.store.save_custom_trackers(&list).await?;
        Ok(url)
    }

    /// Remove um tracker seu (aceita a URL como foi digitada ou já normalizada).
    pub async fn remove_custom_tracker(&self, raw: &str) -> io::Result<bool> {
        let target = trackers::normalize(raw).ok();
        let list = {
            let mut list = self.custom_trackers.write().unwrap();
            let before = list.len();
            list.retain(|u| Some(u) != target.as_ref() && u.as_str() != raw.trim());
            if list.len() == before {
                return Ok(false);
            }
            list.clone()
        };
        self.store.save_custom_trackers(&list).await?;
        Ok(true)
    }

    /// Adiciona uma lista sua (URL https de um arquivo com um tracker por linha).
    /// Entra na próxima atualização.
    pub async fn add_custom_source(&self, raw: &str) -> Result<Url, CustomError> {
        let url = Url::parse(raw.trim()).map_err(|_| CustomError::InvalidSource)?;
        if url.scheme() != "https" || url.host_str().is_none() {
            return Err(CustomError::InvalidSource);
        }
        let list = {
            let mut list = self.custom_sources.write().unwrap();
            if list.contains(&url) {
                return Err(CustomError::AlreadyExists);
            }
            list.push(url.clone());
            list.clone()
        };
        self.store.save_custom_sources(&list).await?;
        Ok(url)
    }

    pub async fn remove_custom_source(&self, raw: &str) -> io::Result<bool> {
        let list = {
            let mut list = self.custom_sources.write().unwrap();
            let before = list.len();
            list.retain(|u| u.as_str() != raw.trim());
            if list.len() == before {
                return Ok(false);
            }
            list.clone()
        };
        self.store.save_custom_sources(&list).await?;
        Ok(true)
    }

    /// Fontes desta atualização: as padrão e, depois, as listas do usuário.
    fn all_sources(&self) -> Vec<Source> {
        let mut sources = self.cfg.sources.clone();
        for url in self.custom_sources() {
            sources.push(Source {
                name: format!("Sua lista ({})", url.host_str().unwrap_or("?")),
                mirrors: vec![url],
            });
        }
        sources
    }

    pub fn status(&self) -> Status {
        self.status.lock().unwrap().clone()
    }

    /// O player avisa quando começa e termina de tocar.
    /// Enquanto estiver tocando, o laço de fundo não atualiza.
    pub fn set_playback_active(&self, active: bool) {
        self.playback_active.store(active, Ordering::Relaxed);
    }

    /// Já está na hora de atualizar? (`now` em segundos Unix.)
    pub fn is_due(&self, now: u64) -> bool {
        let s = self.status.lock().unwrap();
        if let (Some(_), Some(attempt)) = (&s.last_error, s.last_attempt) {
            // Última tentativa falhou: respeita o intervalo de nova tentativa.
            return now >= attempt + self.cfg.retry_after.as_secs();
        }
        match s.last_success {
            None => true,
            Some(ok) => now >= ok + self.cfg.interval.as_secs(),
        }
    }

    /// Atualiza agora. Baixa **todas** as fontes em paralelo e junta as que
    /// responderam, sem repetição, na ordem da configuração. Fontes que falharam
    /// ficam registradas, mas não impedem a atualização. Só se nenhuma fonte
    /// servir a lista atual continua em uso.
    pub async fn update_now(&self) -> Result<UpdateOutcome, UpdateError> {
        let _guard = self
            .running
            .try_lock()
            .map_err(|_| UpdateError::AlreadyRunning)?;
        let now = now_unix();

        let sources = self.all_sources();
        let results =
            futures_util::future::join_all(sources.iter().map(|s| self.fetch_source(s))).await;

        let mut merged = Vec::new();
        let mut seen = std::collections::HashSet::new();
        let mut discarded = 0;
        let mut statuses = Vec::with_capacity(results.len());
        for (source, result) in sources.iter().zip(results) {
            match result {
                Ok((mirror, list, bad)) => {
                    let before = merged.len();
                    for url in list {
                        if seen.insert(url.clone()) {
                            merged.push(url);
                        } else {
                            discarded += 1; // repetido de uma fonte anterior
                        }
                    }
                    discarded += bad;
                    statuses.push(SourceStatus {
                        name: source.name.clone(),
                        mirror: Some(mirror.to_string()),
                        new_trackers: merged.len() - before,
                        error: None,
                    });
                }
                Err(e) => statuses.push(SourceStatus {
                    name: source.name.clone(),
                    mirror: None,
                    new_trackers: 0,
                    error: Some(e),
                }),
            }
        }

        if merged.len() < self.cfg.min_trackers.max(1) {
            let message = statuses
                .iter()
                .filter_map(|s| s.error.as_ref().map(|e| format!("{}: {e}", s.name)))
                .collect::<Vec<_>>()
                .join("; ");
            let message = if message.is_empty() {
                format!("lista final com só {} trackers", merged.len())
            } else {
                message
            };
            self.record(|s| {
                s.last_attempt = Some(now);
                s.last_error = Some(message.clone());
            })
            .await?;
            return Err(UpdateError::AllSourcesFailed(message));
        }

        // Salva no disco ANTES de trocar na memória: se salvar falhar, nada muda.
        self.store.save_trackers(&merged).await?;
        let outcome = UpdateOutcome {
            trackers: merged.len(),
            discarded,
            sources: statuses,
        };
        *self.current.write().unwrap() = Arc::new(merged);
        self.record(|s| {
            s.last_attempt = Some(now);
            s.last_success = Some(now);
            s.last_error = None;
            s.trackers = outcome.trackers;
            s.discarded = outcome.discarded;
            s.sources = outcome.sources.clone();
        })
        .await?;
        Ok(outcome)
    }

    /// Espera a atualização em andamento, se houver.
    pub async fn wait_running(&self) {
        drop(self.running.lock().await);
    }

    /// Primeira execução: sem lista nenhuma, espera ela chegar (ou baixa agora)
    /// por no máximo `limit`. Com lista, volta na hora, mesmo vencida.
    pub async fn ensure_list(&self, limit: Duration) {
        if self.downloaded_count() > 0 {
            return;
        }
        let _ = tokio::time::timeout(limit, async {
            self.wait_running().await;
            if self.downloaded_count() == 0 {
                // Falha já fica registrada no status.
                let _ = self.update_now().await;
            }
        })
        .await;
    }

    /// Tenta os espelhos de uma fonte em ordem. Devolve o espelho que funcionou,
    /// os trackers válidos e quantas entradas da própria fonte foram descartadas.
    async fn fetch_source(&self, source: &Source) -> Result<(Url, Vec<Url>, usize), String> {
        let mut errors = Vec::new();
        for mirror in &source.mirrors {
            let text = match self.fetcher.fetch(mirror).await {
                Ok(t) => t,
                Err(e) => {
                    errors.push(format!("{}: {e}", mirror.host_str().unwrap_or("?")));
                    continue;
                }
            };
            let report = trackers::parse_list(&text);
            if report.trackers.len() < self.cfg.min_trackers {
                errors.push(format!(
                    "{}: lista suspeita, só {} trackers válidos (mínimo {})",
                    mirror.host_str().unwrap_or("?"),
                    report.trackers.len(),
                    self.cfg.min_trackers
                ));
                continue;
            }
            return Ok((mirror.clone(), report.trackers, report.discarded.len()));
        }
        Err(errors.join(", "))
    }

    async fn record(&self, change: impl FnOnce(&mut Status)) -> io::Result<()> {
        let snapshot = {
            let mut s = self.status.lock().unwrap();
            change(&mut s);
            s.clone()
        };
        self.store.save_status(&snapshot).await
    }

    /// Laço de fundo. Roda até `shutdown` virar `true`.
    /// A cada `check_every`: se estiver na hora e nada estiver tocando, atualiza.
    pub async fn run(self: Arc<Self>, mut shutdown: watch::Receiver<bool>) {
        let mut tick = tokio::time::interval(self.cfg.check_every);
        tick.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Delay);
        loop {
            tokio::select! {
                _ = tick.tick() => {
                    let playing = self.playback_active.load(Ordering::Relaxed);
                    if !playing && self.is_due(now_unix()) {
                        // Falha já fica registrada no status; o laço só segue em frente.
                        let _ = self.update_now().await;
                    }
                }
                changed = shutdown.changed() => {
                    if changed.is_err() || *shutdown.borrow() {
                        break;
                    }
                }
            }
        }
    }
}

pub fn now_unix() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}
