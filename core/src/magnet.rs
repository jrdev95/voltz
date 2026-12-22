//! Montagem de links magnet a partir do que os addons do ecossistema Stremio
//! devolvem: `infoHash` + `sources` (`tracker:<url>` e `dht:<hash>`).

use std::fmt;

use thiserror::Error;
use url::{form_urlencoded, Url};

use crate::trackers;

#[derive(Debug, Error, PartialEq, Eq)]
pub enum MagnetError {
    #[error("infoHash inválido: esperado 40 caracteres hex ou 32 em base32, recebido {0:?}")]
    InvalidInfoHash(String),
}

/// Info hash BitTorrent v1 (SHA-1, 20 bytes).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub struct InfoHash([u8; 20]);

impl InfoHash {
    /// Aceita hex (40 caracteres, maiúsculas ou minúsculas) ou base32 (32
    /// caracteres, RFC 4648), as duas formas válidas em `xt=urn:btih:`.
    pub fn parse(raw: &str) -> Result<Self, MagnetError> {
        let s = raw.trim();
        let bytes = match s.len() {
            40 => decode_hex(s),
            32 => decode_base32(s),
            _ => None,
        };
        bytes
            .map(InfoHash)
            .ok_or_else(|| MagnetError::InvalidInfoHash(raw.to_owned()))
    }

    pub fn as_bytes(&self) -> &[u8; 20] {
        &self.0
    }
}

/// Sempre exibe em hex minúsculo: a forma canônica.
impl fmt::Display for InfoHash {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        self.0.iter().try_for_each(|b| write!(f, "{b:02x}"))
    }
}

fn decode_hex(s: &str) -> Option<[u8; 20]> {
    let mut out = [0u8; 20];
    let raw = s.as_bytes();
    for (i, byte) in out.iter_mut().enumerate() {
        let hi = (raw[2 * i] as char).to_digit(16)?;
        let lo = (raw[2 * i + 1] as char).to_digit(16)?;
        *byte = (hi * 16 + lo) as u8;
    }
    Some(out)
}

/// 32 símbolos de 5 bits = 160 bits = exatamente 20 bytes, sem padding.
fn decode_base32(s: &str) -> Option<[u8; 20]> {
    let mut out = [0u8; 20];
    let (mut buffer, mut bits, mut pos) = (0u32, 0u32, 0usize);
    for c in s.chars() {
        let value = match c.to_ascii_uppercase() {
            c @ 'A'..='Z' => c as u32 - 'A' as u32,
            c @ '2'..='7' => c as u32 - '2' as u32 + 26,
            _ => return None,
        };
        buffer = (buffer << 5) | value;
        bits += 5;
        if bits >= 8 {
            bits -= 8;
            out[pos] = (buffer >> bits) as u8;
            pos += 1;
            buffer &= (1 << bits) - 1;
        }
    }
    Some(out)
}

/// O que foi extraído dos `sources` de um stream.
#[derive(Debug, Default, Clone, PartialEq, Eq)]
pub struct SourcesReport {
    /// Trackers válidos, normalizados, sem repetição, na ordem original.
    pub trackers: Vec<Url>,
    /// Entradas `dht:` (o motor já usa DHT por conta própria; só contamos).
    pub dht_entries: usize,
    /// Entradas descartadas: tracker inválido ou prefixo desconhecido.
    pub ignored: Vec<String>,
}

/// Lê `sources` no formato do protocolo de addons:
/// `tracker:udp://host:porta/announce`, `tracker:http://...`, `dht:<hash>`.
pub fn parse_sources<S: AsRef<str>>(sources: &[S]) -> SourcesReport {
    let mut report = SourcesReport::default();
    for entry in sources.iter().map(|s| s.as_ref().trim()) {
        if let Some(tracker) = entry.strip_prefix("tracker:") {
            match trackers::normalize(tracker) {
                Ok(url) if !report.trackers.contains(&url) => report.trackers.push(url),
                Ok(_) => {} // repetido: simplesmente não entra de novo
                Err(_) => report.ignored.push(entry.to_owned()),
            }
        } else if entry.starts_with("dht:") {
            report.dht_entries += 1;
        } else if !entry.is_empty() {
            report.ignored.push(entry.to_owned());
        }
    }
    report
}

/// Monta `magnet:?xt=urn:btih:<hex>[&dn=<nome>][&tr=<tracker>...]`.
///
/// Nome e trackers vão percent-encoded. O espaço vira `%20` (e não `+`),
/// porque nem todo cliente trata `+` como espaço em magnets.
pub fn build(hash: &InfoHash, name: Option<&str>, trackers: &[Url]) -> String {
    let mut magnet = format!("magnet:?xt=urn:btih:{hash}");
    if let Some(name) = name.map(str::trim).filter(|n| !n.is_empty()) {
        magnet.push_str("&dn=");
        magnet.push_str(&encode(name));
    }
    for tracker in trackers {
        magnet.push_str("&tr=");
        magnet.push_str(&encode(tracker.as_str()));
    }
    magnet
}

fn encode(value: &str) -> String {
    form_urlencoded::byte_serialize(value.as_bytes())
        .collect::<String>()
        .replace('+', "%20")
}

/// Resultado do enriquecimento, com números reais para o painel.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Enriched {
    pub magnet: String,
    pub hash: InfoHash,
    /// Trackers que vieram do addon.
    pub from_addon: usize,
    /// Trackers acrescentados pela lista do Voltz.
    pub added: usize,
    pub ignored_sources: usize,
}

/// Fluxo completo de um stream: valida o hash, lê os `sources` do addon,
/// mescla com a lista local (no máximo `max_added` extras) e monta o magnet.
pub fn enrich_stream<S: AsRef<str>>(
    info_hash: &str,
    sources: &[S],
    name: Option<&str>,
    extra: &[Url],
    max_added: usize,
) -> Result<Enriched, MagnetError> {
    let hash = InfoHash::parse(info_hash)?;
    let parsed = parse_sources(sources);
    let merged = trackers::merge(&parsed.trackers, extra, max_added);
    Ok(Enriched {
        magnet: build(&hash, name, &merged),
        hash,
        from_addon: parsed.trackers.len(),
        added: merged.len() - parsed.trackers.len(),
        ignored_sources: parsed.ignored.len(),
    })
}
