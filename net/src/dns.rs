//! Procura de endereços que não depende só do DNS da rede.
//!
//! O DNS do provedor ou do roteador às vezes não acha um endereço que existe,
//! demora demais ou responde um IP interno para bloquear. Só nesses casos, a
//! pergunta vai para o Cloudflare e o Google por HTTPS (DNS seguro), pelo IP
//! deles. Eles ficam sabendo só o nome do site, nunca o resto do endereço.
//!
//! Nomes da rede local (`nas.local`, `servidor`) nunca saem dela.

use std::collections::HashMap;
use std::net::{IpAddr, Ipv4Addr, Ipv6Addr, SocketAddr};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

use serde::Deserialize;

/// Servidores de DNS seguro que respondem em JSON e têm certificado para o IP.
const SERVERS: [&str; 2] = ["https://1.1.1.1/dns-query", "https://8.8.8.8/resolve"];

/// O DNS da rede costuma responder em milissegundos.
const SYSTEM_TIMEOUT: Duration = Duration::from_secs(3);
const SECURE_TIMEOUT: Duration = Duration::from_secs(5);
const MIN_TTL: u64 = 60;
const MAX_TTL: u64 = 3600;

#[derive(Debug, PartialEq, Eq)]
pub enum DnsError {
    /// Ninguém conhece o nome, ou não há internet.
    NotFound,
    /// Há resposta, mas nenhum IP que quem perguntou aceite.
    OnlyRefused,
}

impl std::fmt::Display for DnsError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(match self {
            Self::NotFound => "endereço não encontrado, nem pelo DNS seguro",
            Self::OnlyRefused => "o DNS só respondeu endereços que não valem",
        })
    }
}

impl std::error::Error for DnsError {}

/// Os IPs de `host` que `accept` aprova: do DNS da rede ou, se ele não der
/// nenhum, do DNS seguro.
pub async fn lookup(host: &str, accept: impl Fn(IpAddr) -> bool) -> Result<Vec<IpAddr>, DnsError> {
    lookup_with(host, accept, &SERVERS).await
}

async fn lookup_with(
    host: &str,
    accept: impl Fn(IpAddr) -> bool,
    servers: &[&str],
) -> Result<Vec<IpAddr>, DnsError> {
    let host = host.trim_end_matches('.').to_ascii_lowercase();
    // O DNS da rede já falhou há pouco para este nome: não espera de novo.
    if let Some(ips) = cached(&host) {
        let ips: Vec<IpAddr> = ips.into_iter().filter(|ip| accept(*ip)).collect();
        if !ips.is_empty() {
            return Ok(ips);
        }
    }
    let system = system(&host).await;
    let refused = !system.is_empty();
    let good: Vec<IpAddr> = system.into_iter().filter(|ip| accept(*ip)).collect();
    if !good.is_empty() {
        return Ok(good);
    }
    let error = if refused {
        DnsError::OnlyRefused
    } else {
        DnsError::NotFound
    };
    if !is_public_name(&host) {
        return Err(error);
    }
    let Some((ips, ttl)) = secure(&host, servers).await else {
        return Err(error);
    };
    let good: Vec<IpAddr> = ips.into_iter().filter(|ip| accept(*ip)).collect();
    if good.is_empty() {
        return Err(DnsError::OnlyRefused);
    }
    remember(&host, &good, ttl);
    Ok(good)
}

async fn system(host: &str) -> Vec<IpAddr> {
    let ask = tokio::net::lookup_host((host, 0));
    match tokio::time::timeout(SYSTEM_TIMEOUT, ask).await {
        Ok(Ok(found)) => {
            let mut ips = Vec::new();
            for ip in found.map(|a| a.ip()) {
                if !ips.contains(&ip) {
                    ips.push(ip);
                }
            }
            ips
        }
        _ => Vec::new(),
    }
}

/// Um nome que pode existir na internet, e não só nesta rede.
fn is_public_name(host: &str) -> bool {
    let Some((_, last)) = host.rsplit_once('.') else {
        return false;
    };
    const LOCAL: [&str; 9] = [
        "local",
        "localhost",
        "lan",
        "home",
        "internal",
        "intranet",
        "corp",
        "arpa",
        "test",
    ];
    host.parse::<IpAddr>().is_err()
        && !LOCAL.contains(&last)
        && host.len() <= 253
        && host
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'.' | b'-' | b'_'))
}

/// Pergunta a todos ao mesmo tempo; vale a primeira resposta com endereço.
async fn secure(host: &str, servers: &[&str]) -> Option<(Vec<IpAddr>, u64)> {
    let mut tasks = tokio::task::JoinSet::new();
    for server in servers {
        let (server, host) = (server.to_string(), host.to_owned());
        tasks.spawn(async move {
            // IPv4 primeiro: é o que toda rede tem.
            for kind in ["A", "AAAA"] {
                let ask = ask(&server, &host, kind);
                match tokio::time::timeout(SECURE_TIMEOUT, ask).await {
                    Ok(Some(found)) if !found.0.is_empty() => return Some(found),
                    Ok(Some(_)) => {} // existe, mas sem este tipo de IP
                    _ => return None, // servidor inacessível
                }
            }
            None
        });
    }
    while let Some(answer) = tasks.join_next().await {
        if let Ok(Some(found)) = answer {
            return Some(found); // as outras perguntas são canceladas
        }
    }
    None
}

#[derive(Deserialize)]
struct Answer {
    #[serde(rename = "Answer", default)]
    records: Vec<Record>,
}

#[derive(Deserialize)]
struct Record {
    #[serde(rename = "TTL", default)]
    ttl: u64,
    /// O IP, ou outro nome (CNAME), que é ignorado: o IP dele vem junto.
    data: String,
}

async fn ask(server: &str, host: &str, kind: &str) -> Option<(Vec<IpAddr>, u64)> {
    static HTTP: OnceLock<Option<reqwest::Client>> = OnceLock::new();
    let http = HTTP
        .get_or_init(|| {
            // Raízes embutidas em todo sistema: o certificado é de um IP, e nem
            // todo verificador de sistema aceita isso.
            reqwest::Client::builder()
                .tls_certs_only(crate::mozilla_roots())
                .redirect(reqwest::redirect::Policy::none())
                .build()
                .ok()
        })
        .as_ref()?;
    // `is_public_name` já garantiu que o nome só tem letras, números, `.`, `-` e `_`.
    let mut response = http
        .get(format!("{server}?name={host}&type={kind}"))
        .header("accept", "application/dns-json")
        .send()
        .await
        .ok()?
        .error_for_status()
        .ok()?;
    let mut body = Vec::new();
    while let Some(chunk) = response.chunk().await.ok()? {
        body.extend_from_slice(&chunk);
        if body.len() > 64 << 10 {
            return None;
        }
    }
    let answer: Answer = serde_json::from_slice(&body).ok()?;
    let mut ttl = MAX_TTL;
    let mut ips = Vec::new();
    for r in answer.records {
        ttl = ttl.min(r.ttl);
        ips.extend(r.data.parse::<IpAddr>());
    }
    Some((ips, ttl.max(MIN_TTL)))
}

type Cache = Mutex<HashMap<String, (Vec<IpAddr>, Instant)>>;

fn cache() -> &'static Cache {
    static CACHE: OnceLock<Cache> = OnceLock::new();
    CACHE.get_or_init(Default::default)
}

fn cached(host: &str) -> Option<Vec<IpAddr>> {
    let mut cache = cache().lock().unwrap();
    cache.retain(|_, (_, until)| *until > Instant::now());
    cache.get(host).map(|(ips, _)| ips.clone())
}

fn remember(host: &str, ips: &[IpAddr], ttl: u64) {
    let until = Instant::now() + Duration::from_secs(ttl);
    cache()
        .lock()
        .unwrap()
        .insert(host.to_owned(), (ips.to_vec(), until));
}

/// IPs que um bloqueio de DNS responde no lugar do verdadeiro.
fn is_block_page(ip: IpAddr) -> bool {
    match ip {
        IpAddr::V4(ip) => ip.is_unspecified() || ip.is_loopback() || ip == Ipv4Addr::BROADCAST,
        IpAddr::V6(ip) => ip.is_unspecified() || ip == Ipv6Addr::LOCALHOST,
    }
}

/// Endereços para uma conexão comum do app. Nomes locais podem ser deste
/// aparelho mesmo.
pub async fn resolve(host: &str) -> Result<Vec<IpAddr>, DnsError> {
    let public = is_public_name(&host.trim_end_matches('.').to_ascii_lowercase());
    lookup(host, |ip| !public || !is_block_page(ip)).await
}

/// O DNS de todo cliente HTTPS do app (os addons usam o deles, mais rigoroso).
#[derive(Debug, Clone, Copy)]
pub struct Resolver;

impl reqwest::dns::Resolve for Resolver {
    fn resolve(&self, name: reqwest::dns::Name) -> reqwest::dns::Resolving {
        Box::pin(async move {
            let ips = resolve(name.as_str()).await?;
            let addrs: reqwest::dns::Addrs =
                Box::new(ips.into_iter().map(|ip| SocketAddr::from((ip, 0))));
            Ok(addrs)
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use tokio::io::{AsyncReadExt, AsyncWriteExt};

    /// Um DNS seguro de mentira; devolve o endereço e conta as perguntas.
    async fn server(
        json: &'static str,
    ) -> (String, std::sync::Arc<std::sync::atomic::AtomicUsize>) {
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let url = format!("http://{}/dns-query", listener.local_addr().unwrap());
        let count = std::sync::Arc::new(std::sync::atomic::AtomicUsize::new(0));
        let asked = count.clone();
        tokio::spawn(async move {
            while let Ok((mut s, _)) = listener.accept().await {
                asked.fetch_add(1, std::sync::atomic::Ordering::SeqCst);
                let _ = s.read(&mut [0; 2048]).await;
                let head = format!(
                    "HTTP/1.1 200 OK\r\ncontent-length: {}\r\nconnection: close\r\n\r\n{json}",
                    json.len()
                );
                let _ = s.write_all(head.as_bytes()).await;
            }
        });
        (url, count)
    }

    const FOUND: &str = r#"{"Status":0,"Answer":[
        {"name":"a","type":5,"TTL":300,"data":"outro.exemplo.invalid."},
        {"name":"b","type":1,"TTL":300,"data":"93.184.215.14"}]}"#;

    #[tokio::test]
    async fn dns_da_rede_falhou_pergunta_ao_seguro_e_guarda() {
        let (url, count) = server(FOUND).await;
        // `.invalid` nunca existe em DNS nenhum.
        let host = "bloqueado.voltz.invalid";
        for _ in 0..3 {
            let ips = lookup_with(host, |_| true, &[&url]).await.unwrap();
            assert_eq!(ips, ["93.184.215.14".parse::<IpAddr>().unwrap()]);
        }
        assert_eq!(count.load(std::sync::atomic::Ordering::SeqCst), 1);
    }

    #[tokio::test]
    async fn um_servidor_fora_do_ar_nao_atrapalha() {
        let (url, _) = server(FOUND).await;
        let servers = ["http://127.0.0.1:1/", &url];
        let found = lookup_with("outro.voltz.invalid", |_| true, &servers);
        assert!(found.await.is_ok());
        let none = lookup_with("nenhum.voltz.invalid", |_| true, &["http://127.0.0.1:1/"]);
        assert_eq!(none.await, Err(DnsError::NotFound));
    }

    #[tokio::test]
    async fn resposta_que_quem_pergunta_nao_aceita_e_recusada() {
        let (url, _) = server(r#"{"Answer":[{"TTL":1,"data":"192.168.0.1"}]}"#).await;
        let public = |ip: IpAddr| !matches!(ip, IpAddr::V4(v) if v.is_private());
        let got = lookup_with("rebind.voltz.invalid", public, &[&url]).await;
        assert_eq!(got, Err(DnsError::OnlyRefused));
    }

    #[tokio::test]
    async fn nome_da_rede_local_nao_sai_dela() {
        let (url, count) = server(FOUND).await;
        for host in [
            "nas-voltz.local",
            "servidor-voltz",
            "tv-voltz.lan",
            "a b.com",
        ] {
            assert!(
                lookup_with(host, |_| false, &[&url]).await.is_err(),
                "{host}"
            );
        }
        assert_eq!(count.load(std::sync::atomic::Ordering::SeqCst), 0);
    }

    #[tokio::test]
    async fn localhost_continua_valendo() {
        assert!(resolve("localhost").await.is_ok());
    }
}
