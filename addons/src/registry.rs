//! Addons instalados, salvos em disco.
//!
//! Guarda a URL **e o manifesto** de cada addon: assim o app abre e sabe o
//! que cada addon oferece mesmo sem internet. Formato (`addons.json`):
//!
//! ```json
//! { "version": 1, "defaults_version": 2,
//!   "addons": [ { "manifest_url": "https://...", "manifest": { ... } } ] }
//! ```

use std::io;
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};
use tokio::fs;
use url::Url;

use crate::client::Addon;
use crate::model::Manifest;

#[derive(Debug, Default, Serialize, Deserialize)]
struct File {
    version: u32,
    /// Formato antigo (só Cinemeta): equivale a `defaults_version = 1`.
    #[serde(default, skip_serializing)]
    defaults_installed: bool,
    /// Até qual versão do conjunto de addons de fábrica já foi instalada.
    /// Cada versão só é aplicada uma vez: o que o usuário remover não volta.
    #[serde(default)]
    defaults_version: u32,
    #[serde(default)]
    addons: Vec<Stored>,
}

#[derive(Debug, Serialize, Deserialize)]
struct Stored {
    manifest_url: String,
    manifest: Manifest,
}

pub struct Registry {
    path: PathBuf,
    defaults_version: u32,
    addons: Vec<Addon>,
}

impl Registry {
    /// Abre o registro. Arquivo inexistente = registro vazio. Arquivo corrompido
    /// também começa vazio (e é renomeado para `.corrompido`, para não se perder).
    pub async fn open(path: impl Into<PathBuf>) -> io::Result<Self> {
        let path = path.into();
        if let Some(dir) = path.parent() {
            fs::create_dir_all(dir).await?;
        }
        let file = match fs::read(&path).await {
            Ok(bytes) => match serde_json::from_slice::<File>(&bytes) {
                Ok(f) => f,
                Err(_) => {
                    let _ = fs::rename(&path, path.with_extension("json.corrompido")).await;
                    File::default()
                }
            },
            Err(e) if e.kind() == io::ErrorKind::NotFound => File::default(),
            Err(e) => return Err(e),
        };
        // Entradas que não formam um addon válido (URL ruim) são ignoradas.
        let addons = file
            .addons
            .into_iter()
            .filter_map(|s| {
                let url = Url::parse(&s.manifest_url).ok()?;
                Addon::from_parts(url, s.manifest).ok()
            })
            .collect();
        let defaults_version = file
            .defaults_version
            .max(u32::from(file.defaults_installed));
        Ok(Self {
            path,
            defaults_version,
            addons,
        })
    }

    /// Na ordem de instalação (é a ordem em que os resultados aparecem).
    pub fn list(&self) -> &[Addon] {
        &self.addons
    }

    pub fn get(&self, id: &str) -> Option<&Addon> {
        self.addons.iter().find(|a| a.manifest.id == id)
    }

    pub fn defaults_version(&self) -> u32 {
        self.defaults_version
    }

    pub async fn set_defaults_version(&mut self, version: u32) -> io::Result<()> {
        self.defaults_version = version;
        self.save().await
    }

    /// Instala ou atualiza. Mesmo `id` de manifesto = mesmo addon: substitui
    /// no lugar (mantém a posição), em vez de duplicar.
    pub async fn add(&mut self, addon: Addon) -> io::Result<()> {
        match self
            .addons
            .iter_mut()
            .find(|a| a.manifest.id == addon.manifest.id)
        {
            Some(existing) => *existing = addon,
            None => self.addons.push(addon),
        }
        self.save().await
    }

    /// Como [`add`](Self::add), mas um addon novo entra **no começo** da lista
    /// (é consultado primeiro). Se já existe, só atualiza no lugar.
    pub async fn add_front(&mut self, addon: Addon) -> io::Result<()> {
        match self
            .addons
            .iter_mut()
            .find(|a| a.manifest.id == addon.manifest.id)
        {
            Some(existing) => *existing = addon,
            None => self.addons.insert(0, addon),
        }
        self.save().await
    }

    /// Move o addon `delta` posições (negativo = para cima, consultado antes).
    /// Devolve `false` se não está instalado ou já está no limite.
    pub async fn move_by(&mut self, id: &str, delta: i32) -> io::Result<bool> {
        let Some(from) = self.addons.iter().position(|a| a.manifest.id == id) else {
            return Ok(false);
        };
        let last = self.addons.len() as i64 - 1;
        let to = (from as i64 + delta as i64).clamp(0, last) as usize;
        if to == from {
            return Ok(false);
        }
        let addon = self.addons.remove(from);
        self.addons.insert(to, addon);
        self.save().await?;
        Ok(true)
    }

    /// Põe os addons na ordem de `ids`. Os que não estão nela ficam no fim, na
    /// ordem em que estavam.
    pub async fn reorder(&mut self, ids: &[String]) -> io::Result<()> {
        let place = |a: &Addon| {
            ids.iter()
                .position(|id| *id == a.manifest.id)
                .unwrap_or(usize::MAX)
        };
        if self.addons.is_sorted_by_key(place) {
            return Ok(());
        }
        self.addons.sort_by_key(place);
        self.save().await
    }

    /// Remove pelo `id` do manifesto. Devolve `false` se não estava instalado.
    pub async fn remove(&mut self, id: &str) -> io::Result<bool> {
        let before = self.addons.len();
        self.addons.retain(|a| a.manifest.id != id);
        if self.addons.len() == before {
            return Ok(false);
        }
        self.save().await?;
        Ok(true)
    }

    async fn save(&self) -> io::Result<()> {
        let file = File {
            version: 1,
            defaults_installed: false,
            defaults_version: self.defaults_version,
            addons: self
                .addons
                .iter()
                .map(|a| Stored {
                    manifest_url: a.manifest_url.to_string(),
                    manifest: a.manifest.clone(),
                })
                .collect(),
        };
        let json = serde_json::to_vec_pretty(&file).map_err(io::Error::other)?;
        write_atomic(&self.path, &json).await
    }
}

/// Grava num `.tmp` e renomeia por cima: nunca deixa o arquivo pela metade.
async fn write_atomic(path: &Path, data: &[u8]) -> io::Result<()> {
    use tokio::io::AsyncWriteExt;
    let tmp = path.with_extension("tmp");
    let mut file = fs::File::create(&tmp).await?;
    file.write_all(data).await?;
    file.sync_all().await?;
    drop(file);
    fs::rename(&tmp, path).await
}
