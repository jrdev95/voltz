//! Persistência local: a última lista válida e o status das atualizações.
//!
//! Arquivos dentro da pasta de dados do app:
//! - `trackers.txt`: uma URL por linha (mesmo formato do ngosang);
//! - `status.json`: data e resultado da última tentativa.

use std::io;
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};
use tokio::fs;
use trackerboost_core::trackers;
use url::Url;

const TRACKERS_FILE: &str = "trackers.txt";
const STATUS_FILE: &str = "status.json";
/// Trackers que o usuário adicionou à mão (uma URL por linha).
const CUSTOM_TRACKERS_FILE: &str = "custom_trackers.txt";
/// Listas de trackers (URLs) que o usuário adicionou como fontes extras.
const CUSTOM_SOURCES_FILE: &str = "custom_sources.txt";

/// Registro das atualizações. Tudo em segundos Unix (UTC), sem dependência de fuso.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct Status {
    /// Última tentativa, com ou sem sucesso.
    pub last_attempt: Option<u64>,
    /// Última vez em que uma lista nova foi aceita e salva.
    pub last_success: Option<u64>,
    /// `None` se a última tentativa deu certo; senão, a mensagem de erro.
    pub last_error: Option<String>,
    /// Quantos trackers a lista em uso tem.
    pub trackers: usize,
    /// Quantas entradas foram descartadas na última lista aceita.
    pub discarded: usize,
    /// Resultado de cada fonte na última atualização bem-sucedida.
    #[serde(default)]
    pub sources: Vec<SourceStatus>,
}

/// Como foi uma fonte na última atualização (para o painel).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct SourceStatus {
    pub name: String,
    /// Espelho que respondeu; `None` se a fonte falhou.
    pub mirror: Option<String>,
    /// Trackers que esta fonte acrescentou e que nenhuma fonte anterior tinha.
    pub new_trackers: usize,
    pub error: Option<String>,
}

pub struct Store {
    dir: PathBuf,
}

impl Store {
    pub async fn open(dir: impl Into<PathBuf>) -> io::Result<Self> {
        let dir = dir.into();
        fs::create_dir_all(&dir).await?;
        Ok(Self { dir })
    }

    pub fn dir(&self) -> &Path {
        &self.dir
    }

    /// Lê a lista salva. O arquivo é validado de novo ao carregar: se alguém
    /// editou à mão ou ele corrompeu, entradas ruins são simplesmente ignoradas.
    /// `Ok(None)` = ainda não existe lista salva.
    pub async fn load_trackers(&self) -> io::Result<Option<Vec<Url>>> {
        match fs::read_to_string(self.dir.join(TRACKERS_FILE)).await {
            Ok(text) => Ok(Some(trackers::parse_list(&text).trackers)),
            Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(None),
            Err(e) => Err(e),
        }
    }

    pub async fn save_trackers(&self, list: &[Url]) -> io::Result<()> {
        let mut text = String::with_capacity(list.len() * 48);
        for url in list {
            text.push_str(url.as_str());
            text.push('\n');
        }
        write_atomic(&self.dir.join(TRACKERS_FILE), text.as_bytes()).await
    }

    /// Trackers personalizados (validados de novo ao carregar).
    pub async fn load_custom_trackers(&self) -> io::Result<Vec<Url>> {
        Ok(self
            .read_lines(CUSTOM_TRACKERS_FILE)
            .await?
            .iter()
            .filter_map(|l| trackers::normalize(l).ok())
            .collect())
    }

    pub async fn save_custom_trackers(&self, list: &[Url]) -> io::Result<()> {
        self.write_lines(CUSTOM_TRACKERS_FILE, list).await
    }

    /// Listas personalizadas (só https).
    pub async fn load_custom_sources(&self) -> io::Result<Vec<Url>> {
        Ok(self
            .read_lines(CUSTOM_SOURCES_FILE)
            .await?
            .iter()
            .filter_map(|l| Url::parse(l).ok())
            .filter(|u| u.scheme() == "https")
            .collect())
    }

    pub async fn save_custom_sources(&self, list: &[Url]) -> io::Result<()> {
        self.write_lines(CUSTOM_SOURCES_FILE, list).await
    }

    async fn read_lines(&self, name: &str) -> io::Result<Vec<String>> {
        match fs::read_to_string(self.dir.join(name)).await {
            Ok(text) => Ok(text
                .lines()
                .map(str::trim)
                .filter(|l| !l.is_empty() && !l.starts_with('#'))
                .map(str::to_owned)
                .collect()),
            Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(Vec::new()),
            Err(e) => Err(e),
        }
    }

    async fn write_lines(&self, name: &str, list: &[Url]) -> io::Result<()> {
        let mut text = String::new();
        for url in list {
            text.push_str(url.as_str());
            text.push('\n');
        }
        write_atomic(&self.dir.join(name), text.as_bytes()).await
    }

    /// Status salvo. Se o arquivo não existe ou está ilegível, começa do zero:
    /// perder o status nunca deve impedir o app de funcionar.
    pub async fn load_status(&self) -> Status {
        match fs::read(self.dir.join(STATUS_FILE)).await {
            Ok(bytes) => serde_json::from_slice(&bytes).unwrap_or_default(),
            Err(_) => Status::default(),
        }
    }

    pub async fn save_status(&self, status: &Status) -> io::Result<()> {
        let json = serde_json::to_vec_pretty(status).map_err(io::Error::other)?;
        write_atomic(&self.dir.join(STATUS_FILE), &json).await
    }
}

/// Grava em `<arquivo>.tmp`, força para o disco e renomeia por cima do original.
/// Renomear é atômico no mesmo disco (Windows e Linux), então quem lê sempre
/// vê o arquivo antigo inteiro ou o novo inteiro.
async fn write_atomic(path: &Path, data: &[u8]) -> io::Result<()> {
    let tmp = path.with_extension("tmp");
    let file = fs::File::create(&tmp).await?;
    {
        use tokio::io::AsyncWriteExt;
        let mut file = file;
        file.write_all(data).await?;
        file.sync_all().await?;
    }
    fs::rename(&tmp, path).await
}
