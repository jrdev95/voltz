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

/// Pergunta ao GitHub se há versão mais nova para este aparelho. Com `manual`
/// (botão em Ajustes), ignora o "Depois" de antes.
pub async fn check_app_update(manual: bool) -> anyhow::Result<Option<AppUpdate>> {
    on_runtime(async move {
        let Some(u) = up::check().await? else {
            return Ok(None);
        };
        if !manual && up::snoozed(&u.version).await {
            return Ok(None);
        }
        Ok(Some(AppUpdate {
            version: u.version,
            notes: u.notes,
            size_bytes: u.file.size,
        }))
    })
    .await
}

/// "Depois": não oferece esta versão de novo por um dia.
pub async fn snooze_app_update(version: String) -> anyhow::Result<()> {
    on_runtime(async move { up::snooze(&version).await }).await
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
