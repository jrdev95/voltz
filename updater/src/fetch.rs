//! Download da lista de trackers.

use std::future::Future;
use std::time::Duration;

use thiserror::Error;
use url::Url;

#[derive(Debug, Error)]
pub enum FetchError {
    #[error("só HTTPS é aceito: {0}")]
    NotHttps(Url),
    #[error("falha de rede: {0}")]
    Network(String),
    #[error("servidor respondeu HTTP {0}")]
    Status(u16),
    #[error("resposta maior que o limite de {0} bytes")]
    TooLarge(usize),
    #[error("resposta não é texto UTF-8")]
    NotUtf8,
}

/// Qualquer coisa que saiba buscar o texto de uma URL.
/// A versão real é [`HttpFetcher`]; os testes usam uma falsa.
pub trait Fetcher: Send + Sync {
    fn fetch(&self, url: &Url) -> impl Future<Output = Result<String, FetchError>> + Send;
}

/// Busca via HTTPS com proteções:
/// - só `https://`, inclusive nos redirecionamentos (no máximo 3);
/// - timeout total por requisição;
/// - corpo lido em pedaços e cortado ao passar de `max_bytes`, para um
///   servidor malicioso ou quebrado não encher a memória.
pub struct HttpFetcher {
    client: reqwest::Client,
    max_bytes: usize,
}

impl HttpFetcher {
    pub fn new(timeout: Duration, max_bytes: usize) -> Result<Self, FetchError> {
        let redirects = reqwest::redirect::Policy::custom(|attempt| {
            if attempt.previous().len() >= 3 {
                attempt.error("redirecionamentos demais")
            } else if attempt.url().scheme() != "https" {
                attempt.error("redirecionamento para fora do HTTPS")
            } else {
                attempt.follow()
            }
        });
        let client = trackerboost_net::client_builder()
            .https_only(true)
            .redirect(redirects)
            .timeout(timeout)
            .user_agent(concat!("Voltz/", env!("CARGO_PKG_VERSION")))
            .build()
            .map_err(|e| FetchError::Network(e.to_string()))?;
        Ok(Self { client, max_bytes })
    }
}

impl Fetcher for HttpFetcher {
    async fn fetch(&self, url: &Url) -> Result<String, FetchError> {
        if url.scheme() != "https" {
            return Err(FetchError::NotHttps(url.clone()));
        }
        let net = |e: reqwest::Error| FetchError::Network(e.to_string());

        let mut response = self.client.get(url.clone()).send().await.map_err(net)?;
        let status = response.status();
        if !status.is_success() {
            return Err(FetchError::Status(status.as_u16()));
        }
        // Se o servidor já avisa o tamanho, recusa antes de baixar.
        if response
            .content_length()
            .is_some_and(|n| n > self.max_bytes as u64)
        {
            return Err(FetchError::TooLarge(self.max_bytes));
        }
        // E confere de novo durante a leitura, porque o cabeçalho pode mentir.
        let mut body = Vec::new();
        while let Some(chunk) = response.chunk().await.map_err(net)? {
            if body.len() + chunk.len() > self.max_bytes {
                return Err(FetchError::TooLarge(self.max_bytes));
            }
            body.extend_from_slice(&chunk);
        }
        String::from_utf8(body).map_err(|_| FetchError::NotUtf8)
    }
}
