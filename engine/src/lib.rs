//! Motor de torrent do Voltz.
//!
//! Fluxo: `Engine::start` sobe a sessão librqbit e o servidor de streaming em
//! 127.0.0.1. `Engine::open` monta o magnet com os trackers do Voltz,
//! adiciona o torrent baixando só o arquivo escolhido e devolve a URL local
//! que qualquer player (mpv, VLC, media_kit) consegue tocar e avançar.

pub mod server;

use std::collections::HashSet;
use std::net::{Ipv4Addr, Ipv6Addr, SocketAddr};
use std::path::PathBuf;
use std::sync::Arc;
use std::time::{Duration, Instant};

use anyhow::{bail, Context};
use librqbit::api::TorrentIdOrHash;
use librqbit::dht::{DhtPersistenceConfig, Id20};
use librqbit::{
    AddTorrent, AddTorrentOptions, AddTorrentResponse, DhtSessionConfig, ListenerMode,
    ListenerOptions, ManagedTorrent, Session, SessionOptions,
};
use tokio::io::{AsyncReadExt, AsyncSeekExt};
use trackerboost_core::magnet::{enrich_stream, InfoHash};
use url::Url;

/// Extensões consideradas vídeo na escolha automática do arquivo.
const VIDEO_EXT: [&str; 8] = ["mkv", "mp4", "avi", "mov", "webm", "m4v", "ts", "wmv"];

#[derive(Debug, Clone)]
pub struct EngineConfig {
    /// Onde os pedaços baixados ficam (o cache de vídeo).
    pub data_dir: PathBuf,
    /// Porta BitTorrent de entrada. 0 = aleatória.
    pub listen_port: u16,
    /// Pede ao roteador para abrir a porta (UPnP). Sem porta aberta, metade
    /// dos pares (os que também estão atrás de NAT) fica inalcançável.
    pub upnp: bool,
    /// Também aceita uTP, além de TCP. O librqbit ainda marca como experimental.
    pub utp: bool,
    /// Máximo de pares conectados por torrent. `None` = padrão do librqbit.
    pub peer_limit: Option<usize>,
    /// Liga a DHT (rede sem tracker para achar pares). Padrão: ligada.
    pub dht: bool,
    /// Onde guardar os contatos da DHT entre execuções (começa mais rápido).
    /// `None` = não guarda. Sempre explícito: o padrão do librqbit usa uma
    /// pasta de configuração que não existe no Android, e a sessão nem abre.
    pub dht_file: Option<PathBuf>,
    /// Limites de velocidade em bytes/s (`None` = sem limite). Mudam também
    /// com o motor rodando ([`Engine::set_rate_limits`]).
    pub upload_bps: Option<u32>,
    pub download_bps: Option<u32>,
}

impl EngineConfig {
    pub fn new(data_dir: impl Into<PathBuf>) -> Self {
        Self {
            data_dir: data_dir.into(),
            listen_port: 0,
            upnp: true,
            utp: false,
            peer_limit: None,
            dht: true,
            dht_file: None,
            upload_bps: None,
            download_bps: None,
        }
    }
}

/// O que o player precisa saber para pedir um torrent.
#[derive(Debug, Clone, Default)]
pub struct OpenRequest {
    pub info_hash: String,
    /// `sources` do addon (`tracker:...`, `dht:...`).
    pub sources: Vec<String>,
    pub name: Option<String>,
    /// `fileIdx` do addon. Sem ele, escolhe o maior arquivo de vídeo.
    pub file_idx: Option<usize>,
    /// Lista do Voltz (vazia = só os trackers do addon).
    pub extra_trackers: Vec<Url>,
    pub max_added: usize,
    /// Pares já conhecidos para tentar de cara (usado no teste com enxame local).
    pub initial_peers: Vec<SocketAddr>,
}

#[derive(Debug, Clone)]
pub struct Opened {
    pub hash: InfoHash,
    pub file_idx: usize,
    pub file_name: String,
    pub file_len: u64,
    pub stream_url: String,
    pub trackers_from_addon: usize,
    pub trackers_added: usize,
    /// Tempo até ter os metadados (lista de arquivos) do torrent.
    pub time_to_metadata: Duration,
}

/// Números reais do librqbit para o painel e para o bench.
#[derive(Debug, Clone, Copy, Default, PartialEq)]
pub struct Snapshot {
    pub peers_live: u32,
    pub peers_seeders: u32,
    pub peers_connecting: u32,
    /// Endereços de pares descobertos (por trackers, DHT e PEX).
    pub peers_seen: u32,
    pub down_mbps: f64,
    pub progress_bytes: u64,
    pub total_bytes: u64,
}

/// Quanto se baixa por vez para uma prévia: um quadro chave costuma caber.
const PREVIEW_BYTES: u64 = 2 * 1024 * 1024;

pub struct Engine {
    session: Arc<Session>,
    stream_addr: SocketAddr,
    token: String,
    server: tokio::task::JoinHandle<()>,
    miss: server::FirstMiss,
    /// Avisa a busca em andamento que a prévia mudou de ponto.
    preview_changed: tokio::sync::Notify,
}

impl Engine {
    pub async fn start(cfg: EngineConfig) -> anyhow::Result<Self> {
        tokio::fs::create_dir_all(&cfg.data_dir).await?;
        // uTP falhando (porta UDP ocupada, firewall estranho) não pode deixar o
        // app sem motor: tenta de novo só com TCP.
        let first = start_session(&cfg).await;
        let first = match first {
            Err(e) if cfg.utp && !is_no_ipv6(&e) => {
                tracing::warn!("uTP indisponível ({e:#}); seguindo só com TCP");
                let tcp_only = EngineConfig {
                    utp: false,
                    ..cfg.clone()
                };
                start_session(&tcp_only).await
            }
            other => other,
        };
        let session = first.map_err(|e| {
            if is_no_ipv6(&e) {
                // O librqbit abre o cliente de trackers UDP em [::] fixo, mesmo com
                // `ipv4_only`. Windows 10+, Android e Linux comuns têm a pilha IPv6
                // (mesmo sem conexão IPv6); só kernels com IPv6 removido falham aqui.
                e.context("o sistema não tem suporte a sockets IPv6, que o motor exige")
            } else {
                e.context("falha ao iniciar a sessão BitTorrent")
            }
        })?;

        let token = server::random_token()?;
        let listener = tokio::net::TcpListener::bind((Ipv4Addr::LOCALHOST, 0)).await?;
        let stream_addr = listener.local_addr()?;
        let miss = server::FirstMiss::default();
        let app = server::router(session.clone(), token.clone(), miss.clone());
        let server = tokio::spawn(async move {
            let _ = axum::serve(listener, app).await;
        });

        Ok(Self {
            session,
            stream_addr,
            token,
            server,
            miss,
            preview_changed: tokio::sync::Notify::new(),
        })
    }

    /// Adiciona o torrent e devolve a URL de streaming quando os metadados chegam.
    pub async fn open(&self, req: &OpenRequest) -> anyhow::Result<Opened> {
        let enriched = enrich_stream(
            &req.info_hash,
            &req.sources,
            req.name.as_deref(),
            &req.extra_trackers,
            req.max_added,
        )?;

        let started = Instant::now();
        let opts = AddTorrentOptions {
            // Retoma o que já estiver no cache em vez de recusar.
            overwrite: true,
            // Com fileIdx, baixa só aquele arquivo desde o início.
            only_files: req.file_idx.map(|i| vec![i]),
            initial_peers: (!req.initial_peers.is_empty()).then(|| req.initial_peers.clone()),
            ..AddTorrentOptions::default()
        };
        let added = self
            .session
            .add_torrent(AddTorrent::from_url(enriched.magnet.clone()), Some(opts))
            .await
            .context("falha ao adicionar o torrent")?;
        // Já aberto (temporada num torrent só): as opções acima são ignoradas, e
        // o arquivo escolhido continuaria sendo o do episódio anterior.
        let reused = matches!(added, AddTorrentResponse::AlreadyManaged(..));
        let handle = added.into_handle().context("o torrent não foi iniciado")?;

        handle
            .wait_until_initialized()
            .await
            .context("falha ao obter os metadados do torrent")?;
        let time_to_metadata = started.elapsed();

        let files = file_list(&handle)?;
        let file_idx = match req.file_idx {
            Some(i) if i < files.len() => {
                if reused {
                    self.session.update_only_files(&handle, &[i].into()).await?;
                }
                i
            }
            Some(i) => bail!(
                "fileIdx {i} não existe (o torrent tem {} arquivos)",
                files.len()
            ),
            None => {
                let i = pick_video_file(&files).context("torrent sem arquivos")?;
                let only: HashSet<usize> = [i].into();
                self.session.update_only_files(&handle, &only).await?;
                i
            }
        };
        let (file_name, file_len) = files[file_idx].clone();

        Ok(Opened {
            hash: enriched.hash,
            file_idx,
            file_name,
            file_len,
            stream_url: format!(
                "http://{}/{}/{}/{}",
                self.stream_addr, self.token, enriched.hash, file_idx
            ),
            trackers_from_addon: enriched.from_addon,
            trackers_added: enriched.added,
            time_to_metadata,
        })
    }

    /// A prévia da barra de tempo mudou de ponto (ou sumiu): esquece o que
    /// faltava e larga a busca em andamento.
    pub fn preview_clear(&self) {
        *self.miss.lock().unwrap() = None;
        self.preview_changed.notify_waiters();
    }

    /// Faltou algum pedaço do vídeo desde o último [`Self::preview_clear`]? Então
    /// o quadro que o player mostrou pode ser de outro ponto.
    pub fn preview_missed(&self) -> bool {
        self.miss.lock().unwrap().is_some()
    }

    /// Baixa só o trecho que faltou na última tentativa de prévia. `true` quando
    /// ele chegou; `false` se nada faltava, se demorou ou se a prévia mudou.
    pub async fn preview_fetch(&self, hash: &InfoHash, timeout: Duration) -> bool {
        let changed = self.preview_changed.notified();
        tokio::pin!(changed);
        changed.as_mut().enable();
        let Some(miss) = self.miss.lock().unwrap().take() else {
            return false;
        };
        if miss.hash != *hash {
            return false;
        }
        let Some(handle) = self.handle(hash) else {
            return false;
        };
        let fetch = async {
            let mut file = handle
                .stream_with(miss.file_idx, Some(PREVIEW_BYTES), false)
                .await?;
            file.seek(std::io::SeekFrom::Start(miss.offset)).await?;
            tokio::io::copy(&mut file.take(PREVIEW_BYTES), &mut tokio::io::sink()).await?;
            anyhow::Ok(())
        };
        tokio::select! {
            _ = changed => false,
            got = tokio::time::timeout(timeout, fetch) => matches!(got, Ok(Ok(()))),
        }
    }

    pub fn snapshot(&self, hash: &InfoHash) -> Option<Snapshot> {
        let handle = self.handle(hash)?;
        let stats = handle.stats();
        let mut snap = Snapshot {
            progress_bytes: stats.progress_bytes,
            total_bytes: stats.total_bytes,
            ..Snapshot::default()
        };
        if let Some(live) = stats.live {
            let p = live.snapshot.peer_stats;
            snap.peers_live = p.live;
            snap.peers_seeders = p.live_seeders;
            snap.peers_connecting = p.connecting;
            snap.peers_seen = p.seen;
            snap.down_mbps = live.download_speed.mbps;
        }
        Some(snap)
    }

    /// Pares conectados agora que mais entregaram dados (os melhores primeiro).
    /// Vazio se o torrent não está ativo. Para o cache de pares.
    pub fn best_peers(&self, hash: &InfoHash, max: usize) -> Vec<SocketAddr> {
        let Some(live) = self.handle(hash).and_then(|h| h.live()) else {
            return Vec::new();
        };
        let snapshot = live.per_peer_stats_snapshot(Default::default());
        let mut peers: Vec<(SocketAddr, u64)> = snapshot
            .peers
            .iter()
            .filter(|(_, p)| p.counters.fetched_bytes > 0)
            .filter_map(|(addr, p)| Some((addr.parse().ok()?, p.counters.fetched_bytes)))
            .collect();
        peers.sort_by_key(|p| std::cmp::Reverse(p.1));
        peers.into_iter().take(max).map(|(a, _)| a).collect()
    }

    /// Muda os limites de velocidade na hora (bytes/s; `None` ou 0 = sem limite).
    pub fn set_rate_limits(&self, upload_bps: Option<u32>, download_bps: Option<u32>) {
        let nz = |v: Option<u32>| v.and_then(std::num::NonZeroU32::new);
        self.session.ratelimits.set_upload_bps(nz(upload_bps));
        self.session.ratelimits.set_download_bps(nz(download_bps));
    }

    /// Fecha o torrent. `delete_files` apaga o que foi baixado.
    pub async fn close(&self, hash: &InfoHash, delete_files: bool) -> anyhow::Result<()> {
        let id = TorrentIdOrHash::Hash(Id20::new(*hash.as_bytes()));
        self.session.delete(id, delete_files).await
    }

    pub async fn shutdown(self) {
        self.server.abort();
        self.session.stop().await;
    }

    fn handle(&self, hash: &InfoHash) -> Option<Arc<ManagedTorrent>> {
        self.session
            .get(TorrentIdOrHash::Hash(Id20::new(*hash.as_bytes())))
    }
}

async fn start_session(cfg: &EngineConfig) -> anyhow::Result<Arc<Session>> {
    // [::] aceita conexões IPv6 e IPv4 (dual-stack).
    let listen_addr: SocketAddr = (Ipv6Addr::UNSPECIFIED, cfg.listen_port).into();
    let listen = ListenerOptions {
        mode: if cfg.utp {
            ListenerMode::TcpAndUtp
        } else {
            ListenerMode::TcpOnly
        },
        listen_addr,
        enable_upnp_port_forwarding: cfg.upnp,
        ..ListenerOptions::default()
    };
    let opts = SessionOptions {
        listen: Some(listen),
        peer_limit: cfg.peer_limit,
        ratelimits: librqbit::limits::LimitsConfig {
            upload_bps: cfg.upload_bps.and_then(std::num::NonZeroU32::new),
            download_bps: cfg.download_bps.and_then(std::num::NonZeroU32::new),
        },
        // Sem persistência entre execuções: cada sessão começa limpa.
        // (Necessário para o bench ser justo; o app decide isso depois.)
        persistence: None,
        fastresume: false,
        client_name_and_version: Some(concat!("Voltz/", env!("CARGO_PKG_VERSION")).into()),
        ..SessionOptions::default()
    };
    let opts = if cfg.dht {
        SessionOptions {
            dht: Some(DhtSessionConfig {
                persistence: cfg.dht_file.clone().map(|f| DhtPersistenceConfig {
                    config_filename: Some(f),
                    ..Default::default()
                }),
                ..Default::default()
            }),
            ..opts
        }
    } else {
        SessionOptions { dht: None, ..opts }
    };
    Session::new_with_opts(cfg.data_dir.clone(), opts).await
}

/// O erro (ou alguma causa dele) é "família de endereço não suportada"?
fn is_no_ipv6(e: &anyhow::Error) -> bool {
    e.chain().any(|c| {
        let msg = c.to_string().to_ascii_lowercase();
        // Linux/Android: EAFNOSUPPORT (97); Windows: WSAEAFNOSUPPORT (10047).
        msg.contains("address family not supported")
            || msg.contains("os error 97")
            || msg.contains("os error 10047")
            || c.downcast_ref::<std::io::Error>()
                .is_some_and(|io| matches!(io.raw_os_error(), Some(97) | Some(10047)))
    })
}

fn file_list(handle: &ManagedTorrent) -> anyhow::Result<Vec<(String, u64)>> {
    handle.with_metadata(|m| {
        m.file_infos
            .iter()
            .map(|f| (f.relative_filename.to_string_lossy().into_owned(), f.len))
            .collect()
    })
}

/// Maior arquivo de vídeo; se não houver nenhum com extensão de vídeo, o maior arquivo.
pub fn pick_video_file(files: &[(String, u64)]) -> Option<usize> {
    let is_video = |name: &str| {
        name.rsplit('.')
            .next()
            .is_some_and(|ext| VIDEO_EXT.contains(&ext.to_ascii_lowercase().as_str()))
    };
    let largest = |only_video: bool| {
        files
            .iter()
            .enumerate()
            .filter(|(_, (n, _))| !only_video || is_video(n))
            .max_by_key(|(_, (_, len))| *len)
            .map(|(i, _)| i)
    };
    largest(true).or_else(|| largest(false))
}

#[cfg(test)]
mod tests {
    use super::pick_video_file;

    fn f(list: &[(&str, u64)]) -> Vec<(String, u64)> {
        list.iter().map(|(n, l)| (n.to_string(), *l)).collect()
    }

    #[test]
    fn escolhe_o_maior_video_e_ignora_extras() {
        let files = f(&[
            ("Filme/amostra.mkv", 50),
            ("Filme/extras.zip", 9_000),
            ("Filme/Filme.2026.1080p.MKV", 4_000),
            ("Filme/legenda.srt", 1),
        ]);
        assert_eq!(pick_video_file(&files), Some(2));
    }

    #[test]
    fn sem_video_pega_o_maior_arquivo() {
        assert_eq!(pick_video_file(&f(&[("a.txt", 1), ("b.bin", 9)])), Some(1));
        assert_eq!(pick_video_file(&[]), None);
    }
}
