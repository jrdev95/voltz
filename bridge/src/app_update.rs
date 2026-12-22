//! Atualização do próprio app pelas versões publicadas no GitHub.
//!
//! Cada versão publicada (installer/publicar.ps1) leva um `update.json` com o
//! número, as novidades e, para cada sistema, o arquivo, o tamanho e o SHA-256.
//! O app só baixa do GitHub, por HTTPS, e só entrega para instalar um arquivo
//! que bate com o `update.json`. No Android, o sistema ainda exige a mesma
//! chave de assinatura da versão instalada.

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use anyhow::{bail, Context};
use serde::Deserialize;
use sha2::{Digest, Sha256};
use tokio::io::AsyncWriteExt;
use tokio::sync::Mutex;

/// Versão deste app (de app/pubspec.yaml, ver build.rs).
pub(crate) const CURRENT: &str = env!("VOLTZ_VERSION");

const RELEASES: &str = "https://github.com/jrdev95/voltz/releases";
const MAX_MANIFEST: usize = 64 << 10;
const MAX_FILE: u64 = 400 << 20;
const SNOOZE: Duration = Duration::from_secs(24 * 3600);

/// Nome deste sistema no `update.json`.
const TARGET: &str = if cfg!(all(target_os = "android", target_arch = "aarch64")) {
    "android-arm64-v8a"
} else if cfg!(all(target_os = "android", target_arch = "arm")) {
    "android-armeabi-v7a"
} else if cfg!(target_os = "android") {
    "android-x86_64"
} else if cfg!(windows) {
    "windows"
} else {
    "linux"
};

#[derive(Debug, Deserialize)]
struct Manifest {
    version: String,
    #[serde(default)]
    notes: String,
    files: HashMap<String, UpdateFile>,
}

#[derive(Debug, Clone, Deserialize)]
pub(crate) struct UpdateFile {
    name: String,
    pub(crate) size: u64,
    sha256: String,
}

#[derive(Debug)]
pub(crate) struct Update {
    pub(crate) version: String,
    pub(crate) notes: String,
    pub(crate) file: UpdateFile,
}

fn client() -> anyhow::Result<reqwest::Client> {
    // O GitHub manda os arquivos de outro endereço dele; nenhum outro vale.
    let redirects = reqwest::redirect::Policy::custom(|a| {
        let host = a.url().host_str().unwrap_or_default();
        let ours = host == "github.com" || host.ends_with(".githubusercontent.com");
        if a.previous().len() > 5 || a.url().scheme() != "https" || !ours {
            a.error("a atualização foi desviada para um endereço que não é do GitHub")
        } else {
            a.follow()
        }
    });
    Ok(trackerboost_net::client_builder()
        .redirect(redirects)
        .connect_timeout(Duration::from_secs(15))
        .read_timeout(Duration::from_secs(30))
        .user_agent(concat!("Voltz/", env!("VOLTZ_VERSION")))
        .build()?)
}

/// `1.10.0` é maior que `1.9.3`. Texto que não é versão não vale.
fn parse_version(v: &str) -> Option<[u32; 3]> {
    let mut parts = v.split('.').map(|p| p.parse::<u32>().ok());
    let out = [parts.next()??, parts.next()??, parts.next()??];
    parts.next().is_none().then_some(out)
}

/// O que este aparelho deve instalar, se houver algo mais novo.
fn pick(manifest: Manifest, current: &str, target: &str) -> anyhow::Result<Option<Update>> {
    let new = parse_version(&manifest.version).context("update.json com versão inválida")?;
    let cur = parse_version(current).context("versão deste app inválida")?;
    if new <= cur {
        return Ok(None);
    }
    let Some(file) = manifest.files.get(target).cloned() else {
        return Ok(None); // publicada, mas não para este sistema
    };
    let safe = |c: char| c.is_ascii_alphanumeric() || matches!(c, '.' | '-' | '_');
    if file.name.is_empty() || file.name.starts_with('.') || !file.name.chars().all(safe) {
        bail!("update.json com nome de arquivo inválido");
    }
    if file.size == 0 || file.size > MAX_FILE || file.sha256.len() != 64 {
        bail!("update.json com tamanho ou SHA-256 inválido");
    }
    Ok(Some(Update {
        version: manifest.version,
        notes: manifest.notes,
        file,
    }))
}

pub(crate) async fn check() -> anyhow::Result<Option<Update>> {
    let url = format!("{RELEASES}/latest/download/update.json");
    let mut r = client()?.get(url).send().await.map_err(net)?;
    if r.status() == reqwest::StatusCode::NOT_FOUND {
        return Ok(None); // nenhuma versão publicada ainda
    }
    if !r.status().is_success() {
        bail!("o GitHub respondeu HTTP {}", r.status().as_u16());
    }
    let mut body = Vec::new();
    while let Some(chunk) = r.chunk().await.map_err(net)? {
        if body.len() + chunk.len() > MAX_MANIFEST {
            bail!("update.json grande demais");
        }
        body.extend_from_slice(&chunk);
    }
    let manifest = serde_json::from_slice(&body).context("update.json inválido")?;
    let update = pick(manifest, CURRENT, TARGET)?;
    if update.is_none() {
        // Atualizado: o arquivo que serviu para isso só ocupa espaço.
        let _ = tokio::fs::remove_dir_all(dir()).await;
    }
    Ok(update)
}

/// Falha de rede com a causa, que `Display` do reqwest não mostra.
fn net(e: reqwest::Error) -> anyhow::Error {
    let mut msg = format!("falha de rede: {e}");
    let mut src = std::error::Error::source(&e);
    while let Some(s) = src {
        msg.push_str(&format!(": {s}"));
        src = s.source();
    }
    anyhow::anyhow!(msg)
}

static DONE: AtomicU64 = AtomicU64::new(0);
static TOTAL: AtomicU64 = AtomicU64::new(0);

pub(crate) fn progress() -> f64 {
    match TOTAL.load(Ordering::Relaxed) {
        0 => 0.0,
        total => (DONE.load(Ordering::Relaxed) as f64 / total as f64).min(1.0),
    }
}

fn dir() -> PathBuf {
    crate::state::data_dir().join("update")
}

pub(crate) async fn download_latest() -> anyhow::Result<PathBuf> {
    static ONE: Mutex<()> = Mutex::const_new(());
    let _one = ONE.lock().await;
    let up = check().await?.context("você já está na versão mais nova")?;
    let url = format!("{RELEASES}/download/v{}/{}", up.version, up.file.name);
    download(&client()?, &url, &up.file, &dir()).await
}

/// Baixa para um `.part` e só dá o nome final depois de conferir tudo.
async fn download(
    http: &reqwest::Client,
    url: &str,
    file: &UpdateFile,
    dir: &Path,
) -> anyhow::Result<PathBuf> {
    let path = dir.join(&file.name);
    TOTAL.store(file.size, Ordering::Relaxed);
    DONE.store(0, Ordering::Relaxed);
    if matches(&path, file).await {
        DONE.store(file.size, Ordering::Relaxed);
        return Ok(path); // baixado antes, mas não instalado
    }
    // Sobras de versões anteriores.
    let _ = tokio::fs::remove_dir_all(dir).await;
    tokio::fs::create_dir_all(dir).await?;

    let mut r = http.get(url).send().await.map_err(net)?;
    if !r.status().is_success() {
        bail!("o GitHub respondeu HTTP {}", r.status().as_u16());
    }
    let part = dir.join(format!("{}.part", file.name));
    let mut out = tokio::fs::File::create(&part).await?;
    let (mut hash, mut size) = (Sha256::new(), 0u64);
    while let Some(chunk) = r.chunk().await.map_err(net)? {
        size += chunk.len() as u64;
        if size > file.size {
            break;
        }
        hash.update(&chunk);
        out.write_all(&chunk).await?;
        DONE.store(size, Ordering::Relaxed);
    }
    out.sync_all().await?;
    drop(out);
    if size != file.size || !file.sha256.eq_ignore_ascii_case(&hex(&hash.finalize())) {
        let _ = tokio::fs::remove_file(&part).await;
        bail!("o arquivo da atualização chegou corrompido");
    }
    tokio::fs::rename(&part, &path).await?;
    Ok(path)
}

async fn matches(path: &Path, file: &UpdateFile) -> bool {
    match tokio::fs::metadata(path).await {
        Ok(m) if m.len() == file.size => {}
        _ => return false,
    }
    let path = path.to_owned();
    let hash = tokio::task::spawn_blocking(move || {
        let mut h = Sha256::new();
        std::io::copy(&mut std::fs::File::open(path)?, &mut h)?;
        Ok::<_, std::io::Error>(hex(&h.finalize()))
    })
    .await;
    matches!(hash, Ok(Ok(h)) if h.eq_ignore_ascii_case(&file.sha256))
}

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_secs())
}

fn snooze_file() -> PathBuf {
    crate::state::data_dir().join("atualizar-depois.txt")
}

pub(crate) async fn snooze(version: &str) -> anyhow::Result<()> {
    let until = now() + SNOOZE.as_secs();
    Ok(tokio::fs::write(snooze_file(), format!("{version} {until}")).await?)
}

pub(crate) async fn snoozed(version: &str) -> bool {
    let text = tokio::fs::read_to_string(snooze_file())
        .await
        .unwrap_or_default();
    let (v, until) = text.split_once(' ').unwrap_or_default();
    let until: u64 = until.trim().parse().unwrap_or(0);
    // Relógio atrasado não pode adiar para sempre.
    v == version && now() < until && until <= now() + SNOOZE.as_secs()
}

#[cfg(test)]
mod tests {
    use super::*;
    use tokio::io::AsyncReadExt;

    fn manifest(version: &str, name: &str) -> Manifest {
        serde_json::from_value(serde_json::json!({
            "version": version,
            "notes": "novidades",
            "files": { "android-armeabi-v7a": { "name": name, "size": 5, "sha256": "a".repeat(64) } }
        }))
        .unwrap()
    }

    #[test]
    fn so_oferece_versao_maior_e_para_este_sistema() {
        let tv = "android-armeabi-v7a";
        let get = |v: &str, cur: &str, t: &str| pick(manifest(v, "Voltz.apk"), cur, t).unwrap();
        assert_eq!(get("1.10.0", "1.9.3", tv).unwrap().version, "1.10.0");
        assert!(get("1.9.3", "1.9.3", tv).is_none());
        assert!(get("1.0.0", "1.9.3", tv).is_none());
        assert!(get("2.0.0", "1.9.3", "windows").is_none());
    }

    #[test]
    fn recusa_versao_e_nome_estranhos() {
        assert!(pick(manifest("nova", "Voltz.apk"), "1.0.0", "x").is_err());
        for name in ["../Voltz.apk", "a/b.apk", "a\\b.exe", "", ".apk", "a b"] {
            assert!(
                pick(manifest("2.0.0", name), "1.0.0", "android-armeabi-v7a").is_err(),
                "{name:?}"
            );
        }
    }

    #[test]
    fn versao_deste_app_e_valida() {
        assert!(parse_version(CURRENT).is_some(), "{CURRENT}");
    }

    /// Servidor de um arquivo só.
    async fn serve(body: &'static [u8]) -> String {
        let l = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let url = format!("http://{}/x", l.local_addr().unwrap());
        tokio::spawn(async move {
            while let Ok((mut s, _)) = l.accept().await {
                let _ = s.read(&mut [0; 2048]).await;
                let head = format!(
                    "HTTP/1.1 200 OK\r\ncontent-length: {}\r\nconnection: close\r\n\r\n",
                    body.len()
                );
                let _ = s.write_all(head.as_bytes()).await;
                let _ = s.write_all(body).await;
            }
        });
        url
    }

    #[tokio::test]
    async fn baixa_confere_e_recusa_arquivo_trocado() {
        let tmp = tempfile::tempdir().unwrap();
        let http = reqwest::Client::builder().no_proxy().build().unwrap();
        let good = UpdateFile {
            name: "Voltz.apk".into(),
            size: 5,
            sha256: hex(&Sha256::digest(b"voltz")),
        };
        let url = serve(b"voltz").await;
        let path = download(&http, &url, &good, tmp.path()).await.unwrap();
        assert_eq!(std::fs::read(&path).unwrap(), b"voltz");
        // Já baixado e íntegro: não baixa de novo.
        assert!(download(&http, "http://127.0.0.1:1/", &good, tmp.path())
            .await
            .is_ok());

        std::fs::write(&path, b"xxxxx").unwrap();
        for body in [&b"volts"[..], b"voltz e mais", b"vol"] {
            let url = serve(body).await;
            assert!(download(&http, &url, &good, tmp.path()).await.is_err());
            assert!(!path.exists());
        }
    }
}
