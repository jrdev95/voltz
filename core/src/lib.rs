//! Núcleo do Voltz.
//!
//! - [`trackers`]: lê, valida, normaliza e mescla listas de trackers.
//! - [`magnet`]: monta links magnet a partir de `infoHash` + `sources` de addons.
//!
//! Tudo aqui é lógica pura: sem rede, sem disco, sem estado global.

pub mod magnet;
pub mod trackers;
