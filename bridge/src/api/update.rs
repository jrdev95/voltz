//! Atualização do próprio app, vista pelo Dart.

use flutter_rust_bridge::frb;

use crate::app_update as up;
use crate::state::on_runtime;

/// Uma versão nova publicada para este aparelho.
pub struct AppUpdate {
    pub version: String,
    /// O que mudou, escrito na publicação.
    pub notes: String,
    pub size_bytes: u64,
}

/// Pergunta ao GitHub se há versão mais nova para este aparelho.
pub async fn check_app_update() -> anyhow::Result<Option<AppUpdate>> {
    on_runtime(async {
        let Some(u) = up::check().await? else {
            return Ok(None);
        };
        Ok(Some(AppUpdate {
            version: u.version,
            notes: u.notes,
            size_bytes: u.file.size,
        }))
    })
    .await
}

/// Baixa a versão nova, confere o arquivo e devolve onde ele ficou.
pub async fn download_app_update() -> anyhow::Result<String> {
    on_runtime(async {
        let path = up::download_latest().await?;
        Ok(path.to_string_lossy().into_owned())
    })
    .await
}

/// Quanto já baixou, de 0 a 1.
#[frb(sync)]
pub fn app_update_progress() -> f64 {
    up::progress()
}
