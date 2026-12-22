//! "Scrape": pergunta a um tracker quantos seeders/leechers um torrent tem,
//! sem entrar no enxame. UDP (BEP 15) e HTTP (BEP 48).

use std::collections::HashMap;
use std::net::SocketAddr;
use std::time::{Duration, Instant};

use thiserror::Error;
use tokio::net::UdpSocket;
use url::Url;

use trackerboost_addons::safety::is_internal;

use crate::bencode;

/// Números de um torrent num tracker.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct Stats {
    pub seeders: u32,
    pub leechers: u32,
    pub completed: u32,
}

pub type Hash = [u8; 20];

#[derive(Debug, Error)]
pub enum ScrapeError {
    #[error("tracker não suporta scrape ({0})")]
    Unsupported(String),
    #[error("endereço do tracker bloqueado ou não resolvido")]
    Blocked,
    #[error("tempo esgotado")]
    Timeout,
    #[error("resposta inválida do tracker")]
    BadResponse,
    #[error("tracker recusou: {0}")]
    Refused(String),
    #[error("rede: {0}")]
    Io(#[from] std::io::Error),
    #[error("http: {0}")]
    Http(#[from] reqwest::Error),
}

/// UDP aceita até ~74 hashes por pacote; usamos lotes menores por folga.
pub const UDP_BATCH: usize = 64;
/// HTTP: URLs muito longas são recusadas por muitos servidores.
pub const HTTP_BATCH: usize = 32;
const MAX_HTTP_BODY: usize = 256 * 1024;
const PROTOCOL_ID: u64 = 0x0417_2710_1980;

/// Resolve o host do tracker, descartando IPs internos (a não ser em testes).
async fn resolve(url: &Url, allow_private: bool) -> Result<SocketAddr, ScrapeError> {
    let host = url.host_str().ok_or(ScrapeError::Blocked)?;
    let host = host.trim_start_matches('[').trim_end_matches(']');
    let port = url.port_or_known_default().ok_or(ScrapeError::Blocked)?;
    let addrs = tokio::net::lookup_host((host, port)).await?;
    let mut fallback = None;
    for a in addrs {
        if !allow_private && is_internal(a.ip()) {
            continue;
        }
        // IPv4 primeiro: funciona em qualquer rede; IPv6 fica de reserva.
        if a.is_ipv4() {
            return Ok(a);
        }
        fallback.get_or_insert(a);
    }
    fallback.ok_or(ScrapeError::Blocked)
}

fn transaction_id() -> u32 {
    let mut b = [0u8; 4];
    // Sem aleatoriedade do sistema, um contador baseado no relógio basta: o id
    // só serve para casar pergunta e resposta.
    if getrandom::fill(&mut b).is_err() {
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.subsec_nanos())
            .unwrap_or(0);
        return nanos;
    }
    u32::from_be_bytes(b)
}

/// Espera a resposta com o id certo (ignora pacotes velhos ou de outros).
async fn recv_matching(
    sock: &UdpSocket,
    buf: &mut [u8],
    tid: u32,
    deadline: Instant,
) -> Result<usize, ScrapeError> {
    loop {
        let left = deadline.saturating_duration_since(Instant::now());
        if left.is_zero() {
            return Err(ScrapeError::Timeout);
        }
        let n = tokio::time::timeout(left, sock.recv(buf))
            .await
            .map_err(|_| ScrapeError::Timeout)??;
        if n >= 8 && u32::from_be_bytes(buf[4..8].try_into().unwrap()) == tid {
            let action = u32::from_be_bytes(buf[0..4].try_into().unwrap());
            if action == 3 {
                let msg = String::from_utf8_lossy(&buf[8..n])
                    .chars()
                    .take(120)
                    .collect();
                return Err(ScrapeError::Refused(msg));
            }
            return Ok(n);
        }
    }
}

/// Scrape UDP. Devolve os números na mesma ordem dos hashes e o tempo de resposta.
pub async fn udp(
    tracker: &Url,
    hashes: &[Hash],
    timeout: Duration,
    allow_private: bool,
) -> Result<(Vec<Stats>, Duration), ScrapeError> {
    let started = Instant::now();
    let deadline = started + timeout;
    let addr = tokio::time::timeout(timeout, resolve(tracker, allow_private))
        .await
        .map_err(|_| ScrapeError::Timeout)??;
    let bind: SocketAddr = if addr.is_ipv4() {
        ([0, 0, 0, 0], 0).into()
    } else {
        (std::net::Ipv6Addr::UNSPECIFIED, 0).into()
    };
    let sock = UdpSocket::bind(bind).await?;
    sock.connect(addr).await?;
    let mut buf = vec![0u8; 8 + 12 * UDP_BATCH + 64];

    // 1) connect: pega o connection_id.
    let tid = transaction_id();
    let mut req = Vec::with_capacity(16);
    req.extend_from_slice(&PROTOCOL_ID.to_be_bytes());
    req.extend_from_slice(&0u32.to_be_bytes());
    req.extend_from_slice(&tid.to_be_bytes());
    sock.send(&req).await?;
    let n = recv_matching(&sock, &mut buf, tid, deadline).await?;
    if n < 16 || buf[0..4] != 0u32.to_be_bytes() {
        return Err(ScrapeError::BadResponse);
    }
    let conn_id: [u8; 8] = buf[8..16].try_into().unwrap();

    // 2) scrape em lotes.
    let mut out = Vec::with_capacity(hashes.len());
    for batch in hashes.chunks(UDP_BATCH) {
        let tid = transaction_id();
        let mut req = Vec::with_capacity(16 + 20 * batch.len());
        req.extend_from_slice(&conn_id);
        req.extend_from_slice(&2u32.to_be_bytes());
        req.extend_from_slice(&tid.to_be_bytes());
        for h in batch {
            req.extend_from_slice(h);
        }
        sock.send(&req).await?;
        let n = recv_matching(&sock, &mut buf, tid, deadline).await?;
        if buf[0..4] != 2u32.to_be_bytes() || n < 8 + 12 * batch.len() {
            return Err(ScrapeError::BadResponse);
        }
        for i in 0..batch.len() {
            let o = 8 + 12 * i;
            let num = |k: usize| u32::from_be_bytes(buf[o + k..o + k + 4].try_into().unwrap());
            out.push(Stats {
                seeders: num(0),
                completed: num(4),
                leechers: num(8),
            });
        }
    }
    Ok((out, started.elapsed()))
}

/// URL de scrape de um tracker HTTP: troca o último trecho "announce..." por
/// "scrape..." (BEP 48). Sem "announce" no fim, o tracker não tem scrape.
pub fn http_scrape_url(announce: &Url) -> Option<Url> {
    let mut segments: Vec<String> = announce.path_segments()?.map(str::to_owned).collect();
    let last = segments.last_mut()?;
    let rest = last.strip_prefix("announce")?.to_owned();
    *last = format!("scrape{rest}");
    let mut url = announce.clone();
    url.set_path(&segments.join("/"));
    Some(url)
}

fn percent_encode_bytes(bytes: &[u8]) -> String {
    let mut s = String::with_capacity(bytes.len() * 3);
    for &b in bytes {
        if b.is_ascii_alphanumeric() || matches!(b, b'-' | b'.' | b'_' | b'~') {
            s.push(b as char);
        } else {
            s.push_str(&format!("%{b:02X}"));
        }
    }
    s
}

/// Cliente HTTP do scrape: sem redirecionamentos e com o resolvedor que barra IPs internos.
pub fn http_client(allow_private: bool) -> reqwest::Client {
    trackerboost_net::client_builder()
        .redirect(reqwest::redirect::Policy::none())
        .dns_resolver(std::sync::Arc::new(
            trackerboost_addons::safety::SafeResolver {
                policy: trackerboost_addons::NetPolicy { allow_private },
            },
        ))
        .user_agent(concat!("Voltz/", env!("CARGO_PKG_VERSION")))
        .build()
        .expect("cliente HTTP do scrape")
}

/// Scrape HTTP. Hashes que o tracker não conhece ficam fora do mapa.
pub async fn http(
    client: &reqwest::Client,
    tracker: &Url,
    hashes: &[Hash],
    timeout: Duration,
    allow_private: bool,
) -> Result<(HashMap<Hash, Stats>, Duration), ScrapeError> {
    let started = Instant::now();
    // IP escrito direto na URL não passa pelo resolvedor: confere aqui.
    if let Some(url::Host::Ipv4(ip)) = tracker.host() {
        if !allow_private && is_internal(ip.into()) {
            return Err(ScrapeError::Blocked);
        }
    }
    if let Some(url::Host::Ipv6(ip)) = tracker.host() {
        if !allow_private && is_internal(ip.into()) {
            return Err(ScrapeError::Blocked);
        }
    }
    let base =
        http_scrape_url(tracker).ok_or_else(|| ScrapeError::Unsupported(tracker.to_string()))?;
    let mut out = HashMap::new();
    for batch in hashes.chunks(HTTP_BATCH) {
        let mut url = base.clone();
        let extra: Vec<String> = batch
            .iter()
            .map(|h| format!("info_hash={}", percent_encode_bytes(h)))
            .collect();
        let query = match base.query() {
            Some(q) if !q.is_empty() => format!("{q}&{}", extra.join("&")),
            _ => extra.join("&"),
        };
        url.set_query(Some(&query));
        let left = (started + timeout).saturating_duration_since(Instant::now());
        if left.is_zero() {
            return Err(ScrapeError::Timeout);
        }
        let mut resp = client.get(url).timeout(left).send().await?;
        if !resp.status().is_success() {
            return Err(ScrapeError::Refused(format!(
                "HTTP {}",
                resp.status().as_u16()
            )));
        }
        let mut body = Vec::new();
        while let Some(chunk) = resp.chunk().await? {
            if body.len() + chunk.len() > MAX_HTTP_BODY {
                return Err(ScrapeError::BadResponse);
            }
            body.extend_from_slice(&chunk);
        }
        let value = bencode::decode(&body).ok_or(ScrapeError::BadResponse)?;
        if let Some(bencode::Value::Bytes(reason)) = value.get(b"failure reason") {
            return Err(ScrapeError::Refused(
                String::from_utf8_lossy(reason).chars().take(120).collect(),
            ));
        }
        let Some(bencode::Value::Dict(files)) = value.get(b"files") else {
            return Err(ScrapeError::BadResponse);
        };
        for (k, v) in files {
            let Ok(hash) = <Hash>::try_from(k.as_slice()) else {
                continue;
            };
            let n = |key: &[u8]| {
                v.get(key)
                    .and_then(bencode::Value::as_int)
                    .unwrap_or(0)
                    .clamp(0, u32::MAX as i64) as u32
            };
            out.insert(
                hash,
                Stats {
                    seeders: n(b"complete"),
                    leechers: n(b"incomplete"),
                    completed: n(b"downloaded"),
                },
            );
        }
    }
    Ok((out, started.elapsed()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn url_de_scrape() {
        let u = |s: &str| http_scrape_url(&Url::parse(s).unwrap()).map(|u| u.to_string());
        assert_eq!(
            u("http://t.example.com:80/announce").as_deref(),
            Some("http://t.example.com/scrape")
        );
        assert_eq!(
            u("https://t.example.com/x/announce.php?k=1").as_deref(),
            Some("https://t.example.com/x/scrape.php?k=1")
        );
        assert_eq!(u("http://t.example.com/a"), None);
        assert_eq!(u("http://t.example.com/announce/x"), None);
    }

    #[test]
    fn codifica_bytes_do_hash() {
        assert_eq!(percent_encode_bytes(&[0x00, b'A', 0xff, b'~']), "%00A%FF~");
    }

    /// Tracker UDP falso no 127.0.0.1 que responde connect e scrape.
    async fn fake_udp_tracker(seeders: u32) -> SocketAddr {
        let sock = UdpSocket::bind("127.0.0.1:0").await.unwrap();
        let addr = sock.local_addr().unwrap();
        tokio::spawn(async move {
            let mut buf = [0u8; 2048];
            loop {
                let Ok((n, from)) = sock.recv_from(&mut buf).await else {
                    return;
                };
                let action = u32::from_be_bytes(buf[8..12].try_into().unwrap());
                let tid = &buf[12..16];
                let mut resp = Vec::new();
                if n == 16 && action == 0 {
                    resp.extend_from_slice(&0u32.to_be_bytes());
                    resp.extend_from_slice(tid);
                    resp.extend_from_slice(&42u64.to_be_bytes());
                } else if action == 2 {
                    assert_eq!(&buf[0..8], &42u64.to_be_bytes(), "connection_id");
                    let count = (n - 16) / 20;
                    resp.extend_from_slice(&2u32.to_be_bytes());
                    resp.extend_from_slice(tid);
                    for i in 0..count {
                        resp.extend_from_slice(&(seeders + i as u32).to_be_bytes());
                        resp.extend_from_slice(&100u32.to_be_bytes());
                        resp.extend_from_slice(&7u32.to_be_bytes());
                    }
                }
                let _ = sock.send_to(&resp, from).await;
            }
        });
        addr
    }

    #[tokio::test]
    async fn scrape_udp_com_tracker_local() {
        let addr = fake_udp_tracker(30).await;
        let url = Url::parse(&format!("udp://{addr}")).unwrap();
        let hashes: Vec<Hash> = (0..70u8).map(|i| [i; 20]).collect(); // 2 lotes
        let (stats, _) = udp(&url, &hashes, Duration::from_secs(2), true)
            .await
            .unwrap();
        assert_eq!(stats.len(), 70);
        assert_eq!(
            stats[0],
            Stats {
                seeders: 30,
                leechers: 7,
                completed: 100
            }
        );
        assert_eq!(stats[69].seeders, 30 + 5); // 2º lote recomeça a contagem
    }

    #[tokio::test]
    async fn udp_bloqueia_endereco_interno() {
        let addr = fake_udp_tracker(1).await;
        let url = Url::parse(&format!("udp://{addr}")).unwrap();
        let err = udp(&url, &[[1; 20]], Duration::from_secs(1), false)
            .await
            .unwrap_err();
        assert!(matches!(err, ScrapeError::Blocked), "{err:?}");
    }

    #[tokio::test]
    async fn udp_tempo_esgotado() {
        // Porta sem ninguém respondendo (socket aberto que nunca responde).
        let mute = UdpSocket::bind("127.0.0.1:0").await.unwrap();
        let url = Url::parse(&format!("udp://{}", mute.local_addr().unwrap())).unwrap();
        let err = udp(&url, &[[1; 20]], Duration::from_millis(300), true)
            .await
            .unwrap_err();
        assert!(matches!(err, ScrapeError::Timeout), "{err:?}");
    }

    #[tokio::test]
    async fn scrape_http_com_servidor_local() {
        use tokio::io::{AsyncReadExt, AsyncWriteExt};
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        tokio::spawn(async move {
            let (mut s, _) = listener.accept().await.unwrap();
            let mut req = vec![0u8; 4096];
            let n = s.read(&mut req).await.unwrap();
            let head = String::from_utf8_lossy(&req[..n]).to_string();
            assert!(head.starts_with("GET /scrape?info_hash=%07%07"), "{head}");
            let mut body = b"d5:filesd20:".to_vec();
            body.extend_from_slice(&[7u8; 20]);
            body.extend_from_slice(b"d8:completei12e10:downloadedi50e10:incompletei3eeee");
            let mut resp = format!(
                "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                body.len()
            )
            .into_bytes();
            resp.extend_from_slice(&body);
            s.write_all(&resp).await.unwrap();
        });
        let url = Url::parse(&format!("http://{addr}/announce")).unwrap();
        let client = http_client(true);
        let (map, _) = http(
            &client,
            &url,
            &[[7; 20], [8; 20]],
            Duration::from_secs(2),
            true,
        )
        .await
        .unwrap();
        assert_eq!(
            map.get(&[7; 20]),
            Some(&Stats {
                seeders: 12,
                leechers: 3,
                completed: 50
            })
        );
        assert_eq!(map.get(&[8; 20]), None);
    }

    #[tokio::test]
    async fn http_bloqueia_ip_interno_na_url() {
        let url = Url::parse("http://127.0.0.1:9/announce").unwrap();
        let err = http(
            &http_client(false),
            &url,
            &[[1; 20]],
            Duration::from_secs(1),
            false,
        )
        .await
        .unwrap_err();
        assert!(matches!(err, ScrapeError::Blocked), "{err:?}");
    }
}
