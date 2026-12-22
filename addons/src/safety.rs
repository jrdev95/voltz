//! Proteção contra SSRF.
//!
//! O app busca URLs que o usuário colou (addons). Sem proteção, um addon
//! malicioso poderia fazer o app acessar o roteador, outro serviço da rede
//! local ou o próprio PC, e depois ler a resposta.
//!
//! Duas camadas:
//! 1. [`check_url`]: esquema, credenciais e host escrito direto como IP ou `localhost`.
//! 2. [`SafeResolver`]: resolve o DNS por conta própria e descarta IPs internos.
//!    Como a conexão usa só os IPs que sobraram, isso também barra o
//!    "DNS rebinding" (um nome que muda de IP público para interno).
//!
//! Limitação: quando há um proxy configurado, o proxy resolve os nomes e a
//! camada 2 não se aplica; a camada 1 continua valendo.

use std::net::{IpAddr, Ipv4Addr, Ipv6Addr, SocketAddr};

use thiserror::Error;
use url::{Host, Url};

/// Política de rede para URLs de addons.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct NetPolicy {
    /// Libera addons rodando no próprio PC ou na rede local (ex.: um addon
    /// self-hosted em 192.168.0.10). Desligado por padrão.
    pub allow_private: bool,
}

#[derive(Debug, Error, PartialEq, Eq)]
pub enum SafetyError {
    #[error("protocolo não permitido: {0}")]
    Scheme(String),
    #[error("http sem TLS só é aceito para endereços locais liberados")]
    PlainHttpPublic,
    #[error("URL com usuário/senha embutidos não é aceita")]
    Credentials,
    #[error("endereço interno bloqueado: {0} (libere \"addons locais\" se for intencional)")]
    Internal(String),
    #[error("URL sem host")]
    NoHost,
}

/// Endereços que nunca devem ser acessados por padrão.
pub fn is_internal(ip: IpAddr) -> bool {
    match ip {
        IpAddr::V4(v4) => is_internal_v4(v4),
        IpAddr::V6(v6) => is_internal_v6(v6),
    }
}

fn is_internal_v4(ip: Ipv4Addr) -> bool {
    let [a, b, c, _] = ip.octets();
    ip.is_private()            // 10/8, 172.16/12, 192.168/16
        || ip.is_loopback()    // 127/8
        || ip.is_link_local()  // 169.254/16, inclui metadados de nuvem
        || ip.is_unspecified() // 0.0.0.0
        || ip.is_broadcast()
        || ip.is_multicast()
        || ip.is_documentation()
        || a == 0                                  // 0/8
        || (a == 100 && (64..128).contains(&b))    // 100.64/10, CGNAT
        || (a == 192 && b == 0 && c == 0)          // 192.0.0/24
        || (a == 198 && (b == 18 || b == 19))      // 198.18/15, testes
        || a >= 240 // 240/4, reservado
}

fn is_internal_v6(ip: Ipv6Addr) -> bool {
    // IPv4 embutido em IPv6 (::ffff:a.b.c.d, NAT64 64:ff9b::/96): julga o IPv4 de dentro.
    if let Some(v4) = ip.to_ipv4_mapped() {
        return is_internal_v4(v4);
    }
    let seg = ip.segments();
    if seg[0] == 0x64 && seg[1] == 0xff9b && seg[2..6] == [0, 0, 0, 0] {
        let v4 = Ipv4Addr::new(
            (seg[6] >> 8) as u8,
            seg[6] as u8,
            (seg[7] >> 8) as u8,
            seg[7] as u8,
        );
        return is_internal_v4(v4);
    }
    ip.is_loopback()
        || ip.is_unspecified()
        || ip.is_multicast()
        || (seg[0] & 0xfe00) == 0xfc00 // fc00::/7, unique local
        || (seg[0] & 0xffc0) == 0xfe80 // fe80::/10, link-local
        || (seg[0] == 0x2001 && seg[1] == 0x0db8) // documentação
}

/// O host é local por definição (IP interno ou `localhost`)?
fn host_is_internal(host: &Host<&str>) -> bool {
    match host {
        Host::Ipv4(ip) => is_internal_v4(*ip),
        Host::Ipv6(ip) => is_internal_v6(*ip),
        Host::Domain(d) => {
            let d = d.trim_end_matches('.').to_ascii_lowercase();
            d == "localhost" || d.ends_with(".localhost")
        }
    }
}

/// Camada 1: valida a URL antes de qualquer conexão (e a cada redirecionamento).
pub fn check_url(url: &Url, policy: NetPolicy) -> Result<(), SafetyError> {
    let scheme = url.scheme();
    if scheme != "https" && scheme != "http" {
        return Err(SafetyError::Scheme(scheme.to_owned()));
    }
    if !url.username().is_empty() || url.password().is_some() {
        return Err(SafetyError::Credentials);
    }
    let host = url.host().ok_or(SafetyError::NoHost)?;
    let internal = host_is_internal(&host);

    if internal && !policy.allow_private {
        return Err(SafetyError::Internal(host.to_string()));
    }
    // http puro expõe o tráfego; só faz sentido para algo rodando localmente.
    if scheme == "http" && !internal {
        return Err(SafetyError::PlainHttpPublic);
    }
    Ok(())
}

/// Camada 2: resolvedor de DNS que filtra IPs internos.
#[derive(Debug, Clone, Copy)]
pub struct SafeResolver {
    pub policy: NetPolicy,
}

impl reqwest::dns::Resolve for SafeResolver {
    fn resolve(&self, name: reqwest::dns::Name) -> reqwest::dns::Resolving {
        let policy = self.policy;
        Box::pin(async move {
            let host = name.as_str().to_owned();
            // TVs e celulares às vezes falham na primeira consulta (Wi-Fi
            // acordando): tenta de novo antes de desistir.
            let mut attempt = 0;
            let all: Vec<SocketAddr> = loop {
                match tokio::net::lookup_host((host.as_str(), 0)).await {
                    Ok(found) => break found.collect(),
                    Err(e) if attempt == 2 => return Err(e.into()),
                    Err(_) => attempt += 1,
                }
                tokio::time::sleep(std::time::Duration::from_millis(400)).await;
            };
            let allowed: Vec<SocketAddr> = all
                .into_iter()
                .filter(|a| policy.allow_private || !is_internal(a.ip()))
                .collect();
            if allowed.is_empty() {
                return Err(
                    format!("{host} só resolve para endereços internos (bloqueado)").into(),
                );
            }
            let addrs: reqwest::dns::Addrs = Box::new(allowed.into_iter());
            Ok(addrs)
        })
    }
}
