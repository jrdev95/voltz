//! Cliente HTTP do protocolo de addons.
//!
//! Rotas: `{base}/manifest.json`, `{base}/catalog/{type}/{id}[/{extra}].json`,
//! `{base}/meta/{type}/{id}.json`, `{base}/stream/{type}/{id}.json`.
//! `base` pode conter configuração no caminho (ex.: `https://x.com/opcoes=a|b/`).

use std::sync::Arc;
use std::time::Duration;

use percent_encoding::{utf8_percent_encode, AsciiSet, CONTROLS};
use serde::de::DeserializeOwned;
use thiserror::Error;
use tokio::task::JoinSet;
use url::Url;

use crate::model::{
    CatalogResponse, Manifest, Meta, MetaPreview, MetaResponse, Stream, StreamResponse, Subtitle,
    SubtitleResponse,
};
use crate::safety::{check_url, is_internal, NetPolicy, SafeResolver, SafetyError};

/// Addon oficial de metadados (capas, sinopses, temporadas). Vem instalado.
pub const CINEMETA_URL: &str = "https://v3-cinemeta.strem.io/manifest.json";

/// Addon oficial de legendas do Stremio. Vem instalado.
pub const OPENSUBTITLES_URL: &str = "https://opensubtitles-v3.strem.io/manifest.json";

/// Uma legenda de texto passa longe disso.
const MAX_SUBTITLE_BYTES: usize = 4 << 20;

/// Caracteres codificados num pedaço do caminho. `:` fica como está
/// (`tt0944947:1:2` é o formato de episódio que todo addon espera).
const SEGMENT: &AsciiSet = &CONTROLS
    .add(b' ')
    .add(b'"')
    .add(b'#')
    .add(b'%')
    .add(b'/')
    .add(b'<')
    .add(b'>')
    .add(b'?')
    .add(b'\\')
    .add(b'`')
    .add(b'{')
    .add(b'}');

/// Valores dos argumentos extras (`search=...&skip=...`): também `&`, `=` e `+`.
const EXTRA_VALUE: &AsciiSet = &SEGMENT.add(b'&').add(b'=').add(b'+');

#[derive(Debug, Clone)]
pub struct ClientConfig {
    /// Tempo máximo para manifesto e streams (padrão: 10 s).
    pub timeout: Duration,
    /// Tempo máximo para catálogos e páginas de título (padrão: 30 s). Addons
    /// de metadados como o TMDB montam cada catálogo consultando item por item
    /// e costumam levar vários segundos.
    pub catalog_timeout: Duration,
    /// Tamanho máximo de uma resposta (padrão: 4 MiB).
    pub max_bytes: usize,
    pub policy: NetPolicy,
}

impl Default for ClientConfig {
    fn default() -> Self {
        Self {
            timeout: Duration::from_secs(10),
            catalog_timeout: Duration::from_secs(30),
            max_bytes: 4 << 20,
            policy: NetPolicy::default(),
        }
    }
}

#[derive(Debug, Error)]
pub enum AddonError {
    #[error(transparent)]
    Unsafe(#[from] SafetyError),
    #[error("a URL do addon deve terminar em /manifest.json")]
    NotManifestUrl,
    #[error("URL inválida: {0}")]
    BadUrl(String),
    #[error("o addon não oferece este recurso para este tipo/id")]
    Unsupported,
    #[error("este catálogo exige o argumento \"{0}\"")]
    MissingExtra(String),
    #[error("o addon demorou demais para responder")]
    Timeout,
    /// Nem este endereço nem outros conhecidos foram encontrados.
    #[error("sem conexão com a internet")]
    Offline,
    /// A internet funciona, mas o DNS da rede não achou este endereço.
    #[error("DNS não encontrou {0}")]
    Dns(String),
    #[error("falha de rede: {0}")]
    Network(String),
    #[error("o addon respondeu HTTP {0}")]
    Status(u16),
    #[error("resposta maior que o limite de {0} bytes")]
    TooLarge(usize),
    #[error("resposta inválida: {0}")]
    Json(String),
}

/// Um addon instalado: de onde veio e o que declara.
#[derive(Debug, Clone, PartialEq)]
pub struct Addon {
    /// A URL que o usuário colou (`.../manifest.json`).
    pub manifest_url: Url,
    /// Base para as rotas, sempre terminando em `/`.
    pub base: Url,
    pub manifest: Manifest,
}

impl Addon {
    /// Monta o addon a partir da URL do manifesto e do manifesto já baixado
    /// (por exemplo, lido do registro em disco). Não acessa a rede.
    pub fn from_parts(mut manifest_url: Url, manifest: Manifest) -> Result<Self, AddonError> {
        manifest_url.set_query(None);
        manifest_url.set_fragment(None);
        if !manifest_url.path().ends_with("/manifest.json") {
            return Err(AddonError::NotManifestUrl);
        }
        let mut base = manifest_url.clone();
        let path = manifest_url
            .path()
            .trim_end_matches("manifest.json")
            .to_owned();
        base.set_path(&path);
        Ok(Addon {
            manifest_url,
            base,
            manifest,
        })
    }
}

#[derive(Clone)]
pub struct AddonClient {
    http: reqwest::Client,
    cfg: Arc<ClientConfig>,
}

impl AddonClient {
    pub fn new(cfg: ClientConfig) -> Result<Self, AddonError> {
        let policy = cfg.policy;
        // Cada redirecionamento passa pela mesma checagem da URL original.
        let redirects = reqwest::redirect::Policy::custom(move |attempt| {
            if attempt.previous().len() >= 3 {
                attempt.error("redirecionamentos demais")
            } else if let Err(e) = check_url(attempt.url(), policy) {
                attempt.error(e)
            } else {
                attempt.follow()
            }
        });
        let http = trackerboost_net::client_builder()
            .dns_resolver(Arc::new(SafeResolver { policy }))
            .redirect(redirects)
            .timeout(cfg.timeout.max(cfg.catalog_timeout))
            .user_agent(concat!("Voltz/", env!("CARGO_PKG_VERSION")))
            .build()
            .map_err(|e| AddonError::Network(e.to_string()))?;
        Ok(Self {
            http,
            cfg: Arc::new(cfg),
        })
    }

    /// Valida a URL, baixa o manifesto e devolve o addon pronto para uso.
    pub async fn install(&self, manifest_url: &str) -> Result<Addon, AddonError> {
        let mut url =
            Url::parse(manifest_url.trim()).map_err(|e| AddonError::BadUrl(e.to_string()))?;
        url.set_query(None);
        url.set_fragment(None);
        if !url.path().ends_with("/manifest.json") {
            return Err(AddonError::NotManifestUrl);
        }
        let manifest: Manifest = self.get_json(url.clone(), self.cfg.timeout).await?;
        Addon::from_parts(url, manifest)
    }

    /// Itens de um catálogo. `extra` são os argumentos opcionais (`search`, `skip`, `genre`).
    pub async fn catalog(
        &self,
        addon: &Addon,
        kind: &str,
        id: &str,
        extra: &[(&str, &str)],
    ) -> Result<Vec<MetaPreview>, AddonError> {
        let decl = addon
            .manifest
            .catalogs
            .iter()
            .find(|c| c.kind == kind && c.id == id)
            .ok_or(AddonError::Unsupported)?;
        // Alguns catálogos exigem um argumento (ex.: Cinemeta "year" exige `genre`).
        if let Some(req) = decl
            .extra
            .iter()
            .find(|e| e.is_required && !extra.iter().any(|(k, _)| *k == e.name))
        {
            return Err(AddonError::MissingExtra(req.name.clone()));
        }
        let url = resource_url(&addon.base, "catalog", kind, id, extra)?;
        Ok(self
            .get_json::<CatalogResponse>(url, self.cfg.catalog_timeout)
            .await?
            .metas)
    }

    pub async fn meta(&self, addon: &Addon, kind: &str, id: &str) -> Result<Meta, AddonError> {
        if !addon.manifest.supports("meta", kind, id) {
            return Err(AddonError::Unsupported);
        }
        let url = resource_url(&addon.base, "meta", kind, id, &[])?;
        Ok(self
            .get_json::<MetaResponse>(url, self.cfg.catalog_timeout)
            .await?
            .meta)
    }

    pub async fn streams(
        &self,
        addon: &Addon,
        kind: &str,
        id: &str,
    ) -> Result<Vec<Stream>, AddonError> {
        if !addon.manifest.supports("stream", kind, id) {
            return Err(AddonError::Unsupported);
        }
        let url = resource_url(&addon.base, "stream", kind, id, &[])?;
        Ok(self
            .get_json::<StreamResponse>(url, self.cfg.timeout)
            .await?
            .streams)
    }

    /// Pede streams a todos os addons compatíveis **em paralelo**.
    ///
    /// Cada addon tem seu próprio resultado: um addon lento (timeout) ou quebrado
    /// não afeta os outros. Addons que não atendem o tipo/id nem são consultados.
    /// A ordem do resultado é a ordem de instalação.
    pub async fn streams_from_all(
        &self,
        addons: &[Addon],
        kind: &str,
        id: &str,
    ) -> Vec<(Addon, Result<Vec<Stream>, AddonError>)> {
        let mut tasks = JoinSet::new();
        for (i, addon) in addons.iter().enumerate() {
            if !addon.manifest.supports("stream", kind, id) {
                continue;
            }
            let (client, addon, kind, id) =
                (self.clone(), addon.clone(), kind.to_owned(), id.to_owned());
            tasks.spawn(async move {
                let result = client.streams(&addon, &kind, &id).await;
                (i, addon, result)
            });
        }
        let mut results = Vec::with_capacity(tasks.len());
        while let Some(joined) = tasks.join_next().await {
            // Uma tarefa só "quebra" se der panic; nesse caso o addon some do resultado.
            if let Ok(item) = joined {
                results.push(item);
            }
        }
        results.sort_by_key(|(i, ..)| *i);
        results.into_iter().map(|(_, a, r)| (a, r)).collect()
    }

    /// Legendas de todos os addons compatíveis, em paralelo, na ordem de
    /// instalação. Addon lento ou quebrado só fica de fora. `extra` ajuda a achar
    /// a legenda feita para este arquivo (`videoHash`, `videoSize`, `filename`).
    pub async fn subtitles_from_all(
        &self,
        addons: &[Addon],
        kind: &str,
        id: &str,
        extra: &[(&str, &str)],
    ) -> Vec<(Addon, Vec<Subtitle>)> {
        let mut tasks = JoinSet::new();
        for (i, addon) in addons.iter().enumerate() {
            if !addon.manifest.supports("subtitles", kind, id) {
                continue;
            }
            let Ok(url) = resource_url(&addon.base, "subtitles", kind, id, extra) else {
                continue;
            };
            let (client, addon) = (self.clone(), addon.clone());
            tasks.spawn(async move {
                let found = client
                    .get_json::<SubtitleResponse>(url, client.cfg.timeout)
                    .await
                    .map(|r| r.subtitles)
                    .unwrap_or_default();
                let list = found
                    .into_iter()
                    .filter_map(|v| serde_json::from_value(v).ok())
                    .collect();
                (i, addon, list)
            });
        }
        let mut results = Vec::with_capacity(tasks.len());
        while let Some(joined) = tasks.join_next().await {
            results.extend(joined.ok());
        }
        results.sort_by_key(|(i, ..)| *i);
        results.into_iter().map(|(_, a, l)| (a, l)).collect()
    }

    /// Baixa o arquivo de uma legenda, com as mesmas proteções dos addons.
    pub async fn subtitle_file(&self, url: &str) -> Result<Vec<u8>, AddonError> {
        let url = Url::parse(url).map_err(|e| AddonError::BadUrl(e.to_string()))?;
        self.get_bytes(url, self.cfg.timeout, MAX_SUBTITLE_BYTES)
            .await
    }

    async fn get_json<T: DeserializeOwned>(
        &self,
        url: Url,
        timeout: Duration,
    ) -> Result<T, AddonError> {
        let body = self.get_bytes(url, timeout, self.cfg.max_bytes).await?;
        serde_json::from_slice(&body).map_err(|e| AddonError::Json(e.to_string()))
    }

    async fn get_bytes(
        &self,
        url: Url,
        timeout: Duration,
        max: usize,
    ) -> Result<Vec<u8>, AddonError> {
        check_url(&url, self.cfg.policy)?;
        let host = url.host_str().unwrap_or_default().to_owned();
        let net = |e: reqwest::Error| {
            // O endereço completo pode ter chaves pessoais: não vai para a tela.
            let e = e.without_url();
            if e.is_timeout() {
                AddonError::Timeout
            } else {
                // Inclui a causa (ex.: "só resolve para endereços internos").
                let mut msg = e.to_string();
                let mut src = std::error::Error::source(&e);
                while let Some(s) = src {
                    msg.push_str(": ");
                    msg.push_str(&s.to_string());
                    src = s.source();
                }
                AddonError::Network(msg)
            }
        };
        let is_dns = |e: &reqwest::Error| {
            let mut src = std::error::Error::source(e);
            while let Some(s) = src {
                if s.to_string() == "dns error" {
                    return !format!("{s:?}").contains("(bloqueado)");
                }
                src = s.source();
            }
            false
        };

        let mut response = match self.http.get(url).timeout(timeout).send().await {
            Ok(r) => r,
            Err(e) if is_dns(&e) => return Err(explain_dns(host).await),
            Err(e) => return Err(net(e)),
        };
        let status = response.status();
        if !status.is_success() {
            return Err(AddonError::Status(status.as_u16()));
        }
        if response.content_length().is_some_and(|n| n > max as u64) {
            return Err(AddonError::TooLarge(max));
        }
        let mut body = Vec::new();
        while let Some(chunk) = response.chunk().await.map_err(net)? {
            if body.len() + chunk.len() > max {
                return Err(AddonError::TooLarge(max));
            }
            body.extend_from_slice(&chunk);
        }
        Ok(body)
    }
}

/// O DNS falhou para `host`: é só ele ou a internet toda? Procura do
/// mesmo jeito dois endereços que o app já usa.
async fn explain_dns(host: String) -> AddonError {
    for known in ["v3-cinemeta.strem.io", "raw.githubusercontent.com"] {
        if known == host {
            continue;
        }
        if trackerboost_net::dns::lookup(known, |ip| !is_internal(ip))
            .await
            .is_ok()
        {
            return AddonError::Dns(host);
        }
    }
    AddonError::Offline
}

/// Monta `{base}{resource}/{type}/{id}[/{extra}].json` com cada pedaço codificado.
pub fn resource_url(
    base: &Url,
    resource: &str,
    kind: &str,
    id: &str,
    extra: &[(&str, &str)],
) -> Result<Url, AddonError> {
    // `.` e `..` sozinhos seriam lidos como "esta pasta"/"pasta acima" e
    // escapariam do recurso. Codificar não adianta: o padrão de URLs trata
    // `%2E%2E` igual a `..`. Nenhum tipo ou id legítimo é assim, então recusa.
    for part in [kind, id] {
        if matches!(part, "" | "." | "..") {
            return Err(AddonError::BadUrl(format!("tipo/id inválido: {part:?}")));
        }
    }
    let enc = |s: &str| utf8_percent_encode(s, SEGMENT).to_string();
    let mut path = format!("{resource}/{}/{}", enc(kind), enc(id));
    if !extra.is_empty() {
        let args: Vec<String> = extra
            .iter()
            .map(|(k, v)| {
                format!(
                    "{}={}",
                    utf8_percent_encode(k, EXTRA_VALUE),
                    utf8_percent_encode(v, EXTRA_VALUE)
                )
            })
            .collect();
        path.push('/');
        path.push_str(&args.join("&"));
    }
    path.push_str(".json");
    base.join(&path)
        .map_err(|e| AddonError::BadUrl(e.to_string()))
}
