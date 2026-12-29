//! Cliente de addons do ecossistema Stremio.
//!
//! - [`model`]: manifesto, catálogo, meta e stream (com campos desconhecidos preservados).
//! - [`safety`]: proteção SSRF em duas camadas (URL e DNS).
//! - [`registry`]: addons instalados, salvos em disco com o manifesto.
//! - [`client`]: busca manifestos e recursos com timeout, limite de tamanho e
//!   isolamento de falhas entre addons.

pub mod client;
pub mod model;
pub mod registry;
pub mod safety;

pub use client::{Addon, AddonClient, AddonError, ClientConfig, CINEMETA_URL, OPENSUBTITLES_URL};
pub use model::{Manifest, Meta, MetaPreview, Stream, Subtitle};
pub use registry::Registry;
pub use safety::NetPolicy;
