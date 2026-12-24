//! Servidor de streaming local: `GET /{token}/{infohash}/{fileIdx}`.
//!
//! - Só escuta em 127.0.0.1.
//! - Exige um token aleatório de 128 bits no caminho: outros programas e páginas
//!   abertas no navegador não conseguem adivinhar a URL para ler o que você assiste.
//! - Só lê arquivos de torrents já abertos pelo app. Não adiciona, não apaga, não lista.
//! - Suporta `Range`, que é o que permite avançar/voltar no player.
//! - `?preview`: para as prévias da barra de tempo. Só entrega o que já foi
//!   baixado e não pede nada aos pares; se falta uma peça, anota onde e corta a
//!   conexão, para o vídeo que está tocando não perder velocidade.

use std::sync::{Arc, Mutex};

use axum::body::Body;
use axum::extract::{Path, RawQuery, State};
use axum::http::{header, HeaderMap, HeaderValue, Method, StatusCode};
use axum::response::{IntoResponse, Response};
use axum::routing::get;
use axum::Router;
use librqbit::api::TorrentIdOrHash;
use librqbit::dht::Id20;
use librqbit::Session;
use tokio::io::{AsyncReadExt, AsyncSeekExt};
use tokio_stream::StreamExt;
use tokio_util::io::ReaderStream;
use trackerboost_core::magnet::InfoHash;

/// Onde uma prévia parou por falta de dados.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Miss {
    pub hash: InfoHash,
    pub file_idx: usize,
    pub offset: u64,
}

/// A primeira falta desde a última limpeza: as seguintes são tentativas do
/// player de se recuperar, longe do ponto que interessa.
pub type FirstMiss = Arc<Mutex<Option<Miss>>>;

struct AppState {
    session: Arc<Session>,
    token: String,
    miss: FirstMiss,
}

pub fn router(session: Arc<Session>, token: String, miss: FirstMiss) -> Router {
    Router::new()
        .route("/{token}/{hash}/{file_idx}", get(stream).head(stream))
        .with_state(Arc::new(AppState {
            session,
            token,
            miss,
        }))
}

/// 16 bytes aleatórios do sistema operacional, em hex.
pub fn random_token() -> anyhow::Result<String> {
    let mut bytes = [0u8; 16];
    getrandom::fill(&mut bytes).map_err(|e| anyhow::anyhow!("sem fonte de aleatoriedade: {e}"))?;
    Ok(bytes.iter().map(|b| format!("{b:02x}")).collect())
}

/// Comparação em tempo constante: não revela quantos caracteres do token acertaram.
fn token_matches(given: &str, expected: &str) -> bool {
    given.len() == expected.len()
        && given
            .bytes()
            .zip(expected.bytes())
            .fold(0u8, |acc, (a, b)| acc | (a ^ b))
            == 0
}

/// Intervalo pedido fica fora do arquivo (HTTP 416).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Unsatisfiable;

/// Interpreta o cabeçalho `Range` para um arquivo de `len` bytes.
///
/// - `Ok(None)`: sem Range (ou formato que não suportamos, como vários
///   intervalos): manda o arquivo inteiro com 200.
/// - `Ok(Some((início, fim)))`: intervalo inclusivo válido, responde 206.
/// - `Err(Unsatisfiable)`: intervalo fora do arquivo, responde 416.
pub fn parse_range(value: Option<&str>, len: u64) -> Result<Option<(u64, u64)>, Unsatisfiable> {
    let Some(spec) = value.and_then(|v| v.trim().strip_prefix("bytes=")) else {
        return Ok(None);
    };
    if spec.contains(',') || len == 0 {
        return Ok(None);
    }
    let (start, end) = spec.split_once('-').ok_or(Unsatisfiable)?;
    let (start, end) = (start.trim(), end.trim());
    let range = if start.is_empty() {
        // "bytes=-500": os últimos 500 bytes.
        let suffix: u64 = end.parse().map_err(|_| Unsatisfiable)?;
        if suffix == 0 {
            return Err(Unsatisfiable);
        }
        (len.saturating_sub(suffix), len - 1)
    } else {
        let s: u64 = start.parse().map_err(|_| Unsatisfiable)?;
        let e = if end.is_empty() {
            len - 1
        } else {
            end.parse::<u64>().map_err(|_| Unsatisfiable)?.min(len - 1)
        };
        (s, e)
    };
    if range.0 >= len || range.0 > range.1 {
        return Err(Unsatisfiable);
    }
    Ok(Some(range))
}

fn content_type(name: &str) -> &'static str {
    match name
        .rsplit('.')
        .next()
        .map(str::to_ascii_lowercase)
        .as_deref()
    {
        Some("mp4" | "m4v") => "video/mp4",
        Some("mkv") => "video/x-matroska",
        Some("webm") => "video/webm",
        Some("avi") => "video/x-msvideo",
        Some("mov") => "video/quicktime",
        Some("ts") => "video/mp2t",
        Some("srt") => "application/x-subrip",
        _ => "application/octet-stream",
    }
}

async fn stream(
    State(st): State<Arc<AppState>>,
    Path((token, hash, file_idx)): Path<(String, String, usize)>,
    RawQuery(query): RawQuery,
    method: Method,
    headers: HeaderMap,
) -> Response {
    if !token_matches(&token, &st.token) {
        return StatusCode::NOT_FOUND.into_response();
    }
    let Ok(hash) = InfoHash::parse(&hash) else {
        return StatusCode::NOT_FOUND.into_response();
    };
    let Some(handle) = st
        .session
        .get(TorrentIdOrHash::Hash(Id20::new(*hash.as_bytes())))
    else {
        return StatusCode::NOT_FOUND.into_response();
    };
    let name = handle
        .with_metadata(|m| {
            m.file_infos
                .get(file_idx)
                .map(|f| f.relative_filename.to_string_lossy().into_owned())
        })
        .ok()
        .flatten();
    let Some(name) = name else {
        return StatusCode::NOT_FOUND.into_response();
    };

    let preview = query.as_deref() == Some("preview");
    let lookahead = preview.then_some(0);
    let mut file = match handle
        .clone()
        .stream_with(file_idx, lookahead, preview)
        .await
    {
        Ok(f) => f,
        Err(e) => return (StatusCode::INTERNAL_SERVER_ERROR, format!("{e:#}")).into_response(),
    };
    let len = file.len();

    let range_header = headers.get(header::RANGE).and_then(|v| v.to_str().ok());
    let (status, start, end) = match parse_range(range_header, len) {
        Ok(Some((s, e))) => (StatusCode::PARTIAL_CONTENT, s, e),
        Ok(None) => (StatusCode::OK, 0, len.saturating_sub(1)),
        Err(Unsatisfiable) => {
            let mut r = StatusCode::RANGE_NOT_SATISFIABLE.into_response();
            if let Ok(v) = HeaderValue::from_str(&format!("bytes */{len}")) {
                r.headers_mut().insert(header::CONTENT_RANGE, v);
            }
            return r;
        }
    };
    let count = if len == 0 { 0 } else { end - start + 1 };

    let mut out = HeaderMap::new();
    out.insert(header::ACCEPT_RANGES, HeaderValue::from_static("bytes"));
    out.insert(
        header::CONTENT_TYPE,
        HeaderValue::from_static(content_type(&name)),
    );
    out.insert(header::CONTENT_LENGTH, HeaderValue::from(count));
    if status == StatusCode::PARTIAL_CONTENT {
        if let Ok(v) = HeaderValue::from_str(&format!("bytes {start}-{end}/{len}")) {
            out.insert(header::CONTENT_RANGE, v);
        }
    }

    if method == Method::HEAD {
        return (status, out).into_response();
    }
    if let Err(e) = file.seek(std::io::SeekFrom::Start(start)).await {
        return (StatusCode::INTERNAL_SERVER_ERROR, e.to_string()).into_response();
    }
    if preview {
        let mut sent = start;
        let chunks = ReaderStream::with_capacity(file.take(count), 64 * 1024).map(move |chunk| {
            match &chunk {
                Ok(bytes) => sent += bytes.len() as u64,
                Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                    st.miss.lock().unwrap().get_or_insert(Miss {
                        hash,
                        file_idx,
                        offset: sent,
                    });
                }
                Err(_) => {}
            }
            chunk
        });
        return (status, out, Body::from_stream(chunks)).into_response();
    }
    // O librqbit bloqueia a leitura até as peças chegarem e prioriza as que
    // estão sendo lidas; aqui só repassamos em pedaços de 64 KiB.
    let body = Body::from_stream(ReaderStream::with_capacity(file.take(count), 64 * 1024));
    (status, out, body).into_response()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ranges() {
        let len = 1000;
        assert_eq!(parse_range(None, len), Ok(None));
        assert_eq!(parse_range(Some("bytes=0-"), len), Ok(Some((0, 999))));
        assert_eq!(
            parse_range(Some("bytes=100-199"), len),
            Ok(Some((100, 199)))
        );
        assert_eq!(
            parse_range(Some("bytes=900-5000"), len),
            Ok(Some((900, 999))),
            "fim cortado"
        );
        assert_eq!(parse_range(Some("bytes=-100"), len), Ok(Some((900, 999))));
        assert_eq!(parse_range(Some("bytes=-5000"), len), Ok(Some((0, 999))));
        assert_eq!(
            parse_range(Some("bytes=1000-"), len),
            Err(Unsatisfiable),
            "começa depois do fim"
        );
        assert_eq!(parse_range(Some("bytes=500-100"), len), Err(Unsatisfiable));
        assert_eq!(parse_range(Some("bytes=abc-"), len), Err(Unsatisfiable));
        assert_eq!(parse_range(Some("bytes=-0"), len), Err(Unsatisfiable));
        assert_eq!(
            parse_range(Some("bytes=0-1,5-9"), len),
            Ok(None),
            "vários intervalos: arquivo inteiro"
        );
        assert_eq!(parse_range(Some("items=0-1"), len), Ok(None));
    }

    #[test]
    fn token() {
        let t = random_token().unwrap();
        assert_eq!(t.len(), 32);
        assert_ne!(t, random_token().unwrap());
        assert!(token_matches(&t, &t));
        assert!(!token_matches(&t[..31], &t));
        assert!(!token_matches(&"0".repeat(32), &t) || t == "0".repeat(32));
    }

    #[test]
    fn tipos() {
        assert_eq!(content_type("Filme.2026.MKV"), "video/x-matroska");
        assert_eq!(content_type("a/b.mp4"), "video/mp4");
        assert_eq!(content_type("sem-extensao"), "application/octet-stream");
    }
}
