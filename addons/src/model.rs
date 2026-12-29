//! Tipos do protocolo de addons.
//!
//! Regra: campos que o app usa são tipados; todo o resto vai para `extra`
//! (`#[serde(flatten)]`) e volta intacto se for reserializado. Nada que o
//! addon mandou se perde.

use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};

pub type Extra = Map<String, Value>;

// ---------- Manifesto ----------

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Manifest {
    pub id: String,
    pub version: String,
    pub name: String,
    #[serde(default)]
    pub description: Option<String>,
    pub resources: Vec<ResourceDecl>,
    #[serde(default)]
    pub types: Vec<String>,
    #[serde(default)]
    pub id_prefixes: Option<Vec<String>>,
    #[serde(default)]
    pub catalogs: Vec<CatalogDecl>,
    #[serde(default)]
    pub logo: Option<String>,
    #[serde(flatten)]
    pub extra: Extra,
}

/// Um recurso aparece como `"stream"` ou como objeto com tipos/prefixos próprios.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(untagged)]
pub enum ResourceDecl {
    Short(String),
    #[serde(rename_all = "camelCase")]
    Full {
        name: String,
        #[serde(default)]
        types: Option<Vec<String>>,
        #[serde(default)]
        id_prefixes: Option<Vec<String>>,
    },
}

impl ResourceDecl {
    pub fn name(&self) -> &str {
        match self {
            Self::Short(n) | Self::Full { name: n, .. } => n,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CatalogDecl {
    #[serde(rename = "type")]
    pub kind: String,
    pub id: String,
    #[serde(default)]
    pub name: Option<String>,
    #[serde(default)]
    pub extra: Vec<CatalogExtra>,
    #[serde(flatten)]
    pub other: Extra,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CatalogExtra {
    pub name: String,
    #[serde(default)]
    pub is_required: bool,
    #[serde(default)]
    pub options: Option<Vec<String>>,
}

impl CatalogDecl {
    pub fn supports_search(&self) -> bool {
        self.extra.iter().any(|e| e.name == "search")
    }
}

impl Manifest {
    /// Este addon atende `resource` para este `kind` e `id`?
    ///
    /// Regra do protocolo: tipos e prefixos declarados no próprio recurso têm
    /// prioridade sobre os do manifesto; sem prefixos declarados, aceita qualquer id.
    pub fn supports(&self, resource: &str, kind: &str, id: &str) -> bool {
        self.resources.iter().any(|decl| {
            if decl.name() != resource {
                return false;
            }
            let (types, prefixes) = match decl {
                ResourceDecl::Short(_) => (&self.types, self.id_prefixes.as_ref()),
                ResourceDecl::Full {
                    types, id_prefixes, ..
                } => (
                    types.as_ref().unwrap_or(&self.types),
                    id_prefixes.as_ref().or(self.id_prefixes.as_ref()),
                ),
            };
            let type_ok = types.iter().any(|t| t == kind);
            let id_ok =
                prefixes.is_none_or(|p| p.is_empty() || p.iter().any(|x| id.starts_with(x)));
            type_ok && id_ok
        })
    }
}

// ---------- Respostas ----------

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MetaPreview {
    pub id: String,
    #[serde(rename = "type")]
    pub kind: String,
    pub name: String,
    #[serde(default)]
    pub poster: Option<String>,
    #[serde(default)]
    pub poster_shape: Option<String>,
    #[serde(flatten)]
    pub extra: Extra,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Meta {
    pub id: String,
    #[serde(rename = "type")]
    pub kind: String,
    pub name: String,
    #[serde(default)]
    pub poster: Option<String>,
    #[serde(default)]
    pub background: Option<String>,
    #[serde(default)]
    pub logo: Option<String>,
    #[serde(default)]
    pub description: Option<String>,
    #[serde(default)]
    pub release_info: Option<String>,
    #[serde(default)]
    pub videos: Vec<Video>,
    #[serde(flatten)]
    pub extra: Extra,
}

/// Episódio (séries) ou vídeo de um canal.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Video {
    pub id: String,
    #[serde(default)]
    pub title: Option<String>,
    #[serde(default)]
    pub season: Option<u32>,
    #[serde(default)]
    pub episode: Option<u32>,
    #[serde(default)]
    pub released: Option<String>,
    #[serde(default)]
    pub thumbnail: Option<String>,
    #[serde(flatten)]
    pub extra: Extra,
}

#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Stream {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub name: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub title: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub description: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub url: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub info_hash: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub file_idx: Option<u32>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub sources: Vec<String>,
    #[serde(flatten)]
    pub extra: Extra,
}

impl Stream {
    /// É um torrent que o motor do app consegue tocar?
    pub fn is_torrent(&self) -> bool {
        self.info_hash.is_some()
    }
}

#[derive(Debug, Deserialize)]
pub(crate) struct CatalogResponse {
    #[serde(default)]
    pub metas: Vec<MetaPreview>,
}

#[derive(Debug, Deserialize)]
pub(crate) struct MetaResponse {
    pub meta: Meta,
}

/// Uma legenda oferecida por um addon.
#[derive(Debug, Clone, PartialEq, Deserialize)]
pub struct Subtitle {
    /// Código de idioma (`pob`, `por`, `eng`...) ou o texto que o addon quiser.
    #[serde(default)]
    pub lang: String,
    pub url: String,
}

#[derive(Debug, Deserialize)]
pub(crate) struct SubtitleResponse {
    /// Uma por uma: um item estranho não derruba os outros.
    #[serde(default)]
    pub subtitles: Vec<serde_json::Value>,
}

#[derive(Debug, Deserialize)]
pub(crate) struct StreamResponse {
    #[serde(default)]
    pub streams: Vec<Stream>,
}
