//! Lista de trackers do Voltz, vista pelo Dart.
//!
//! Tudo aqui sai do atualizador real (etapa 3): nenhum número é inventado.

use trackerboost_updater::updater::now_unix;
use trackerboost_updater::{CustomError, UpdateError};

use crate::state::{on_runtime, updater, TrackerUpdater};

/// Resultado de uma fonte na última atualização bem-sucedida.
pub struct SourceInfo {
    pub name: String,
    pub ok: bool,
    /// Trackers que só esta fonte trouxe (as anteriores não tinham).
    pub new_trackers: u32,
    /// Espelho que respondeu.
    pub mirror: Option<String>,
    pub error: Option<String>,
}

pub struct TrackerStatus {
    /// Trackers na lista em uso agora (seus + baixados, sem repetição).
    pub total: u32,
    /// Quantos vieram das listas baixadas.
    pub downloaded: u32,
    /// Trackers que você adicionou (entram sempre, na frente).
    pub custom_trackers: Vec<String>,
    /// Listas que você adicionou (baixadas a cada atualização).
    pub custom_sources: Vec<String>,
    /// Entradas descartadas na última atualização (inválidas ou repetidas).
    pub discarded: u32,
    /// Segundos Unix (UTC) da última tentativa e do último sucesso.
    pub last_attempt: Option<i64>,
    pub last_success: Option<i64>,
    /// Erro da última tentativa, se ela falhou.
    pub last_error: Option<String>,
    pub sources: Vec<SourceInfo>,
    /// Já passou do intervalo de atualização (24 h, ou 30 min após falha).
    pub update_due: bool,
}

fn snapshot(up: &TrackerUpdater) -> TrackerStatus {
    let s = up.status();
    TrackerStatus {
        total: up.trackers().len() as u32,
        downloaded: up.downloaded_count() as u32,
        custom_trackers: up.custom_trackers().iter().map(|u| u.to_string()).collect(),
        custom_sources: up.custom_sources().iter().map(|u| u.to_string()).collect(),
        discarded: s.discarded as u32,
        last_attempt: s.last_attempt.map(|t| t as i64),
        last_success: s.last_success.map(|t| t as i64),
        last_error: s.last_error,
        sources: s
            .sources
            .into_iter()
            .map(|src| SourceInfo {
                ok: src.error.is_none(),
                name: src.name,
                new_trackers: src.new_trackers as u32,
                mirror: src.mirror,
                error: src.error,
            })
            .collect(),
        update_due: up.is_due(now_unix()),
    }
}

/// Status atual, lido do disco na primeira chamada. Não acessa a rede.
pub async fn tracker_status() -> anyhow::Result<TrackerStatus> {
    on_runtime(async {
        let up = updater().await?;
        Ok(snapshot(&up))
    })
    .await
}

/// Baixa as listas agora e devolve o status novo.
///
/// Falha de rede não vira erro no Dart: ela aparece em `last_error` e nas
/// fontes, e a lista anterior continua em uso. Só erro de disco é erro.
pub async fn update_trackers() -> anyhow::Result<TrackerStatus> {
    on_runtime(async {
        let up = updater().await?;
        match up.update_now().await {
            Ok(_) | Err(UpdateError::AllSourcesFailed(_)) => Ok(snapshot(&up)),
            Err(UpdateError::AlreadyRunning) => {
                // O laço de fundo chegou antes: mostra o resultado dele.
                up.wait_running().await;
                Ok(snapshot(&up))
            }
            Err(UpdateError::Io(e)) => Err(anyhow::anyhow!("erro ao salvar a lista: {e}")),
        }
    })
    .await
}

/// Adiciona um tracker seu (`udp://`, `http://` ou `https://`). Vale na hora.
pub async fn add_custom_tracker(url: String) -> anyhow::Result<TrackerStatus> {
    on_runtime(async move {
        let up = updater().await?;
        up.add_custom_tracker(&url).await.map_err(custom_error)?;
        Ok(snapshot(&up))
    })
    .await
}

pub async fn remove_custom_tracker(url: String) -> anyhow::Result<TrackerStatus> {
    on_runtime(async move {
        let up = updater().await?;
        up.remove_custom_tracker(&url).await?;
        Ok(snapshot(&up))
    })
    .await
}

/// Adiciona uma lista sua (URL `https://` de um arquivo com um tracker por linha).
/// Já baixa as listas de novo, para os trackers dela entrarem na hora.
pub async fn add_custom_source(url: String) -> anyhow::Result<TrackerStatus> {
    on_runtime(async move {
        let up = updater().await?;
        up.add_custom_source(&url).await.map_err(custom_error)?;
        match up.update_now().await {
            Ok(_) | Err(UpdateError::AllSourcesFailed(_)) | Err(UpdateError::AlreadyRunning) => {}
            Err(UpdateError::Io(e)) => return Err(anyhow::anyhow!("erro ao salvar a lista: {e}")),
        }
        Ok(snapshot(&up))
    })
    .await
}

pub async fn remove_custom_source(url: String) -> anyhow::Result<TrackerStatus> {
    on_runtime(async move {
        let up = updater().await?;
        up.remove_custom_source(&url).await?;
        Ok(snapshot(&up))
    })
    .await
}

fn custom_error(e: CustomError) -> anyhow::Error {
    match e {
        CustomError::InvalidTracker(_) => {
            anyhow::anyhow!("endereço inválido: use udp://host:porta, http:// ou https://")
        }
        other => anyhow::anyhow!("{other}"),
    }
}
