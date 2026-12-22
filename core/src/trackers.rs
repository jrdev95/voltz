//! Listas de trackers: leitura, validação, normalização e mescla.

use std::collections::HashSet;

use url::Url;

/// Protocolos aceitos. `ws`/`wss` (WebTorrent) ficam de fora: o motor
/// (librqbit) não fala WebRTC, então seriam trackers inúteis.
const SCHEMES: [&str; 3] = ["udp", "http", "https"];

/// Por que uma entrada foi descartada. Serve para estatísticas reais no painel.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Discard {
    /// Não é uma URL válida.
    Malformed,
    /// Protocolo fora de [`SCHEMES`].
    UnsupportedScheme(String),
    /// Sem host, ou UDP sem porta.
    MissingHostOrPort,
    /// Contém usuário/senha embutidos.
    HasCredentials,
    /// Igual a uma entrada anterior depois de normalizada.
    Duplicate,
}

/// Valida e normaliza um tracker.
///
/// Normalizar significa: host em minúsculas (inclusive em `udp://`), sem fragmento
/// (`#...`), sem barra no fim do caminho e sem porta padrão explícita
/// (`http://x:80` vira `http://x`). Assim, entradas que apontam para o mesmo
/// tracker viram exatamente a mesma URL.
pub fn normalize(raw: &str) -> Result<Url, Discard> {
    let mut url = Url::parse(raw.trim()).map_err(|_| Discard::Malformed)?;

    let scheme = url.scheme().to_owned();
    if !SCHEMES.contains(&scheme.as_str()) {
        return Err(Discard::UnsupportedScheme(scheme));
    }
    if url.host_str().is_none_or(str::is_empty) {
        return Err(Discard::MissingHostOrPort);
    }
    // UDP não tem porta padrão: sem porta, não há como contatar o tracker.
    if scheme == "udp" && url.port().is_none() {
        return Err(Discard::MissingHostOrPort);
    }
    if !url.username().is_empty() || url.password().is_some() {
        return Err(Discard::HasCredentials);
    }

    // O crate `url` só põe o host em minúsculas em esquemas "especiais"
    // (http/https). Em `udp://` ele preserva o que veio, então fazemos à mão.
    let host = url.host_str().unwrap_or_default().to_ascii_lowercase();
    url.set_host(Some(&host)).map_err(|_| Discard::Malformed)?;

    url.set_fragment(None);
    let path = url.path();
    if path.len() > 1 && path.ends_with('/') {
        let trimmed = path.trim_end_matches('/').to_owned();
        url.set_path(&trimmed);
    }
    Ok(url)
}

/// Resultado da leitura de uma lista: o que entrou e o que foi descartado.
#[derive(Debug, Default, Clone)]
pub struct ParseReport {
    pub trackers: Vec<Url>,
    pub discarded: Vec<(String, Discard)>,
}

/// Lê uma lista de trackers: uma URL por linha (formato do ngosang, XIU2 e
/// newTrackon, com linhas em branco entre elas) ou separadas por vírgula
/// (formato do aria2). Linhas começando com `#` são comentários.
///
/// A ordem original é preservada (a lista "best" já vem ordenada por qualidade).
pub fn parse_list(text: &str) -> ParseReport {
    let mut report = ParseReport::default();
    let mut seen = HashSet::new();

    let entries = text
        .lines()
        .map(str::trim)
        .filter(|l| !l.starts_with('#'))
        .flat_map(|l| l.split(','))
        .map(str::trim)
        .filter(|e| !e.is_empty());
    for line in entries {
        match normalize(line) {
            Ok(url) if seen.insert(url.clone()) => report.trackers.push(url),
            Ok(_) => report.discarded.push((line.to_owned(), Discard::Duplicate)),
            Err(why) => report.discarded.push((line.to_owned(), why)),
        }
    }
    report
}

/// Mescla os trackers que já vieram com o torrent (`existing`) com os extras.
///
/// - Os existentes nunca são removidos e mantêm a ordem.
/// - Dos extras, considera só os `max_added` primeiros **distintos** da lista
///   e acrescenta os que ainda não estão presentes.
/// - Nada é duplicado.
///
/// É idempotente: `merge(&merge(a, b, n), b, n) == merge(a, b, n)`. Na segunda
/// rodada, os mesmos `n` primeiros extras são considerados, todos já presentes,
/// e nada é acrescentado. (Contar só os "acrescentados" quebraria isso: a
/// segunda rodada pularia os presentes e puxaria os próximos da lista.)
pub fn merge(existing: &[Url], extra: &[Url], max_added: usize) -> Vec<Url> {
    // Nunca mais do que os extras disponíveis: `max_added` pode ser
    // `usize::MAX` ("sem limite"), e somar isso estouraria.
    let room = max_added.min(extra.len());
    let mut out = Vec::with_capacity(existing.len() + room);
    let mut present: HashSet<&Url> = HashSet::with_capacity(existing.len() + room);
    for url in existing {
        if present.insert(url) {
            out.push(url.clone());
        }
    }

    let mut considered: HashSet<&Url> = HashSet::with_capacity(room);
    for url in extra {
        if considered.len() == max_added {
            break;
        }
        if !considered.insert(url) {
            continue; // repetido dentro da própria lista de extras
        }
        if present.insert(url) {
            out.push(url.clone());
        }
    }
    out
}
