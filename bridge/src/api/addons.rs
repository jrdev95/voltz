//! Gerenciar addons instalados, visto pelo Dart.

use trackerboost_addons::Addon;

use crate::state::{addon_client, installed_addons, on_runtime, registry};

pub struct CatalogInfo {
    pub kind: String,
    pub id: String,
    pub name: String,
    pub supports_search: bool,
}

pub struct AddonInfo {
    pub id: String,
    pub name: String,
    pub version: String,
    pub description: Option<String>,
    pub logo: Option<String>,
    pub manifest_url: String,
    pub types: Vec<String>,
    /// Nomes dos recursos ("catalog", "meta", "stream", ...).
    pub resources: Vec<String>,
    pub catalogs: Vec<CatalogInfo>,
    /// Fornece links de vídeo (sem isso, o addon só traz capas e informações).
    pub provides_streams: bool,
}

pub(crate) fn info(a: &Addon) -> AddonInfo {
    let m = &a.manifest;
    let resources: Vec<String> = m.resources.iter().map(|r| r.name().to_owned()).collect();
    AddonInfo {
        id: m.id.clone(),
        name: m.name.clone(),
        version: m.version.clone(),
        description: m.description.clone(),
        logo: m.logo.clone(),
        manifest_url: a.manifest_url.to_string(),
        types: m.types.clone(),
        provides_streams: resources.iter().any(|r| r == "stream"),
        resources,
        catalogs: m
            .catalogs
            .iter()
            .map(|c| CatalogInfo {
                kind: c.kind.clone(),
                id: c.id.clone(),
                name: c.name.clone().unwrap_or_else(|| c.id.clone()),
                supports_search: c.supports_search(),
            })
            .collect(),
    }
}

/// Addons instalados, na ordem de instalação.
pub async fn list_addons() -> anyhow::Result<Vec<AddonInfo>> {
    on_runtime(async { Ok(installed_addons().await?.iter().map(info).collect()) }).await
}

/// Instala (ou atualiza) um addon pela URL do manifesto.
/// A URL passa pela proteção SSRF; o manifesto é validado antes de salvar.
pub async fn install_addon(manifest_url: String) -> anyhow::Result<AddonInfo> {
    on_runtime(async move {
        let addon = addon_client()?.install(&manifest_url).await?;
        let result = info(&addon);
        registry().await?.lock().await.add(addon).await?;
        Ok(result)
    })
    .await
}

/// Remove pelo id. Devolve `false` se não estava instalado.
pub async fn remove_addon(id: String) -> anyhow::Result<bool> {
    on_runtime(async move { Ok(registry().await?.lock().await.remove(&id).await?) }).await
}

/// Muda a posição do addon (negativo = sobe). A ordem decide quem é consultado
/// primeiro para informações dos títulos e a ordem dos resultados.
pub async fn move_addon(id: String, delta: i32) -> anyhow::Result<Vec<AddonInfo>> {
    on_runtime(async move {
        let reg = registry().await?;
        let mut guard = reg.lock().await;
        guard.move_by(&id, delta).await?;
        Ok(guard.list().iter().map(info).collect())
    })
    .await
}
