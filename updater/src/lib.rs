//! Atualizador da lista de trackers do Voltz.
//!
//! - [`fetch`]: baixa a lista por HTTPS, com timeout, limite de tamanho e de redirecionamentos.
//! - [`store`]: guarda a última lista válida e o status em disco, com escrita atômica.
//! - [`updater`]: orquestra tudo, em segundo plano, sem rodar duas vezes ao mesmo tempo
//!   e sem atualizar durante a reprodução.

pub mod fetch;
pub mod store;
pub mod updater;

pub use updater::{
    default_sources, Config, CustomError, Source, UpdateError, UpdateOutcome, Updater,
};
