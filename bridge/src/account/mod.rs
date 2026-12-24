//! Conta: leva o Continuar assistindo, os addons, os trackers e as preferências
//! de um aparelho para o outro, pelo Google Drive da própria pessoa.
//!
//! Uma sincronização tem três passos, para nada mudar no meio:
//! 1. [`begin`]: busca o que está na nuvem (rede).
//! 2. [`merge_app`]: junta com o que o Dart tem agora. É imediato, então o Dart
//!    aplica o resultado antes de qualquer outra mudança.
//! 3. [`finish`]: junta e aplica addons e trackers, envia e guarda a base.

mod google;
mod merge;

use std::path::PathBuf;
use std::sync::{Arc, Mutex, OnceLock};

use anyhow::{bail, Context};
use serde::{Deserialize, Serialize};
use serde_json::Value;

use google::{Access, CloudFile, Code, Google, SignedOut};
use merge::{merge_items, merge_order, newer, remote_wins, Items};

use crate::state::{addon_client, data_dir, registry, updater};

/// O addon que vem de fábrica.
const CINEMETA_ID: &str = "com.linvo.cinemeta";
const HISTORY_MAX: usize = 30;

// ---------- O que é sincronizado ----------

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
struct Doc {
    v: u32,
    #[serde(flatten)]
    app: AppData,
    /// Id do addon → endereço do manifesto.
    #[serde(default)]
    addons: Items,
    #[serde(default)]
    addon_order: Vec<String>,
    /// Endereço → `true`.
    #[serde(default)]
    trackers: Items,
    #[serde(default)]
    tracker_lists: Items,
}

impl Default for Doc {
    fn default() -> Self {
        Self {
            v: 1,
            app: AppData::default(),
            addons: Items::new(),
            addon_order: Vec::new(),
            trackers: Items::new(),
            tracker_lists: Items::new(),
        }
    }
}

/// A parte que mora no Dart.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
struct AppData {
    /// Id do título → entrada do Continuar assistindo, com `updatedAt`.
    #[serde(default)]
    history: Items,
    /// Id do vídeo → quando terminou.
    #[serde(default)]
    watched: Items,
    #[serde(default)]
    prefs: Items,
}

impl AppData {
    fn merged(base: &Self, local: &Self, remote: &Self) -> Self {
        let mut history = merge_items(&base.history, &local.history, &remote.history, newer);
        if history.len() > HISTORY_MAX {
            let mut at: Vec<i64> = history
                .values()
                .map(|v| v["updatedAt"].as_i64().unwrap_or(0))
                .collect();
            at.sort_unstable_by(|a, b| b.cmp(a));
            let oldest = at[HISTORY_MAX - 1];
            history.retain(|_, v| v["updatedAt"].as_i64().unwrap_or(0) >= oldest);
        }
        Self {
            history,
            watched: merge_items(&base.watched, &local.watched, &remote.watched, newer),
            prefs: merge_items(&base.prefs, &local.prefs, &remote.prefs, remote_wins),
        }
    }
}

// ---------- O que fica neste aparelho ----------

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
struct Saved {
    refresh_token: Option<String>,
    /// O convite da primeira abertura já apareceu.
    #[serde(default)]
    invited: bool,
    /// Segundos desde 1970.
    last_sync: Option<i64>,
}

fn saved_path() -> PathBuf {
    data_dir().join("conta.json")
}

fn base_path() -> PathBuf {
    data_dir().join("conta-base.json")
}

fn saved() -> &'static Mutex<Saved> {
    static S: OnceLock<Mutex<Saved>> = OnceLock::new();
    S.get_or_init(|| {
        let read = std::fs::read(saved_path()).ok();
        Mutex::new(
            read.and_then(|b| serde_json::from_slice(&b).ok())
                .unwrap_or_default(),
        )
    })
}

fn update_saved(change: impl FnOnce(&mut Saved)) -> anyhow::Result<()> {
    let mut s = saved().lock().unwrap();
    change(&mut s);
    write_private(&saved_path(), &serde_json::to_vec(&*s)?)
}

/// Grava inteiro ou nada; no Linux e no Android, só o dono lê.
fn write_private(path: &std::path::Path, data: &[u8]) -> anyhow::Result<()> {
    use std::io::Write;
    if let Some(dir) = path.parent() {
        std::fs::create_dir_all(dir)?;
    }
    let tmp = path.with_extension("tmp");
    let _ = std::fs::remove_file(&tmp);
    let mut options = std::fs::OpenOptions::new();
    options.write(true).create_new(true);
    #[cfg(unix)]
    std::os::unix::fs::OpenOptionsExt::mode(&mut options, 0o600);
    let mut f = options.open(&tmp)?;
    f.write_all(data)?;
    f.sync_all()?;
    drop(f);
    std::fs::rename(&tmp, path)?;
    Ok(())
}

fn load_base() -> Option<Doc> {
    serde_json::from_slice(&std::fs::read(base_path()).ok()?).ok()
}

// ---------- Login ----------

pub(crate) struct State {
    pub(crate) available: bool,
    pub(crate) signed_in: bool,
    pub(crate) invited: bool,
    pub(crate) last_sync: Option<i64>,
}

const CLIENT_ID: &str = env!("VOLTZ_GOOGLE_ID");
const CLIENT_SECRET: &str = env!("VOLTZ_GOOGLE_SECRET");

pub(crate) fn state() -> State {
    let s = saved().lock().unwrap();
    State {
        available: !CLIENT_ID.is_empty(),
        signed_in: s.refresh_token.is_some(),
        invited: s.invited,
        last_sync: s.last_sync,
    }
}

pub(crate) fn set_invited() -> anyhow::Result<()> {
    update_saved(|s| s.invited = true)
}

fn google() -> anyhow::Result<&'static Google> {
    static G: OnceLock<Google> = OnceLock::new();
    if let Some(g) = G.get() {
        return Ok(g);
    }
    if CLIENT_ID.is_empty() {
        bail!("conta: esta versão do app não tem o login com o Google");
    }
    let g = Google::new(CLIENT_ID, CLIENT_SECRET)?;
    Ok(G.get_or_init(|| g))
}

#[derive(Default)]
struct Login {
    code: Option<Code>,
    /// Avisa a espera em andamento que a pessoa desistiu.
    cancel: Arc<tokio::sync::Notify>,
}

fn login() -> &'static Mutex<Login> {
    static L: OnceLock<Mutex<Login>> = OnceLock::new();
    L.get_or_init(Default::default)
}

fn access() -> &'static tokio::sync::Mutex<Option<Access>> {
    static A: OnceLock<tokio::sync::Mutex<Option<Access>>> = OnceLock::new();
    A.get_or_init(Default::default)
}

pub(crate) async fn login_start() -> anyhow::Result<(String, String, u64)> {
    login_cancel();
    let code = google()?.start_login().await?;
    let shown = (
        code.user_code.clone(),
        code.verification_url.clone(),
        code.expires_in,
    );
    login().lock().unwrap().code = Some(code);
    Ok(shown)
}

/// `false` se a pessoa desistiu.
pub(crate) async fn login_wait() -> anyhow::Result<bool> {
    let (code, cancel) = {
        let l = login().lock().unwrap();
        match &l.code {
            Some(c) => (c.clone(), l.cancel.clone()),
            None => return Ok(false),
        }
    };
    let (refresh, fresh) = tokio::select! {
        _ = cancel.notified() => return Ok(false),
        done = google()?.finish_login(&code) => done?,
    };
    // Base de outra conta faria parecer que tudo dela foi apagado aqui.
    let _ = std::fs::remove_file(base_path());
    *access().lock().await = Some(fresh);
    update_saved(|s| {
        s.refresh_token = Some(refresh);
        s.invited = true;
        s.last_sync = None;
    })?;
    login().lock().unwrap().code = None;
    Ok(true)
}

pub(crate) fn login_cancel() {
    let old = std::mem::take(&mut *login().lock().unwrap());
    // `notify_one` guarda o aviso, se a espera ainda não começou.
    old.cancel.notify_one();
}

/// Só neste aparelho: tirar o acesso no Google desconectaria todos.
pub(crate) async fn logout() -> anyhow::Result<()> {
    *access().lock().await = None;
    *pending().lock().unwrap() = None;
    let _ = std::fs::remove_file(base_path());
    update_saved(|s| {
        s.refresh_token = None;
        s.last_sync = None;
    })
}

// ---------- Sincronização ----------

struct Pending {
    base: Option<Doc>,
    remote: Option<Doc>,
    file: CloudFile,
    app: Option<AppData>,
}

fn pending() -> &'static Mutex<Option<Pending>> {
    static P: OnceLock<Mutex<Option<Pending>>> = OnceLock::new();
    P.get_or_init(Default::default)
}

/// Um acesso válido, renovado se preciso.
async fn fresh_access(google: &Google) -> anyhow::Result<Access> {
    let mut slot = access().lock().await;
    if let Some(a) = slot.as_ref().filter(|a| a.valid()) {
        return Ok(a.clone());
    }
    let refresh = saved().lock().unwrap().refresh_token.clone();
    let fresh = google.refresh(&refresh.ok_or(SignedOut)?).await?;
    Ok(slot.insert(fresh).clone())
}

/// O acesso acabou do lado do Google: este aparelho volta a ficar sem conta.
async fn noting_sign_out<T>(result: anyhow::Result<T>) -> anyhow::Result<T> {
    if let Err(e) = &result {
        if e.is::<SignedOut>() {
            logout().await?;
        }
    }
    result
}

pub(crate) async fn begin() -> anyhow::Result<()> {
    noting_sign_out(begin_with(google()?).await).await
}

async fn begin_with(google: &Google) -> anyhow::Result<()> {
    let access = fresh_access(google).await?;
    let file = google.find(&access).await?;
    let remote = google.read(&access, &file).await?;
    let remote = remote.map(read_doc).transpose()?;
    *pending().lock().unwrap() = Some(Pending {
        // O arquivo sumiu do Drive: não é a pessoa apagando cada item. Sem a base,
        // este aparelho envia tudo de novo em vez de se esvaziar.
        base: remote.as_ref().and_then(|_| load_base()),
        remote,
        file,
        app: None,
    });
    Ok(())
}

fn read_doc(v: Value) -> anyhow::Result<Doc> {
    if v["v"].as_u64().unwrap_or(0) > 1 {
        bail!("conta: outro aparelho usa uma versão mais nova do app; atualize este");
    }
    serde_json::from_value(v).context("conta: o arquivo na nuvem está ilegível")
}

/// Recebe a parte do Dart como está agora e devolve como ela deve ficar.
pub(crate) fn merge_app(local: &str) -> anyhow::Result<String> {
    let local: AppData = serde_json::from_str(local)?;
    let mut slot = pending().lock().unwrap();
    let p = slot.as_mut().context("conta: sincronização não iniciada")?;
    let empty = Doc::default();
    let merged = AppData::merged(
        &p.base.as_ref().unwrap_or(&empty).app,
        &local,
        &p.remote.as_ref().unwrap_or(&empty).app,
    );
    let json = serde_json::to_string(&merged)?;
    p.app = Some(merged);
    Ok(json)
}

pub(crate) struct Outcome {
    /// Outro aparelho gravou no meio: começar de novo.
    pub(crate) retry: bool,
    pub(crate) addons_changed: bool,
}

pub(crate) async fn finish() -> anyhow::Result<Outcome> {
    noting_sign_out(finish_with(google()?).await).await
}

async fn finish_with(google: &Google) -> anyhow::Result<Outcome> {
    let p = pending()
        .lock()
        .unwrap()
        .take()
        .context("conta: sincronização não iniciada")?;
    let app = p.app.context("conta: sincronização não iniciada")?;
    let first = p.base.is_none();
    let base = p.base.unwrap_or_default();
    let remote = p.remote.clone().unwrap_or_default();

    let (mut here, order) = local_addons().await?;
    if first && !remote.addons.is_empty() && !remote.addons.contains_key(CINEMETA_ID) {
        // Veio de fábrica neste aparelho, e a pessoa já o tinha removido.
        here.remove(CINEMETA_ID);
    }
    let addons = merge_items(&base.addons, &here, &remote.addons, remote_wins);
    let addon_order = merge_order(&base.addon_order, &order, &remote.addon_order, &addons);
    let addons_changed = apply_addons(&addons, &addon_order).await?;

    let up = updater().await?;
    let trackers = merge_items(
        &base.trackers,
        &set(up.custom_trackers()),
        &remote.trackers,
        remote_wins,
    );
    let tracker_lists = merge_items(
        &base.tracker_lists,
        &set(up.custom_sources()),
        &remote.tracker_lists,
        remote_wins,
    );
    apply_trackers(&trackers, &tracker_lists).await?;

    let doc = Doc {
        v: 1,
        app,
        addons,
        addon_order,
        trackers,
        tracker_lists,
    };
    if p.remote.as_ref() != Some(&doc) {
        let access = fresh_access(google).await?;
        if google.find(&access).await?.mark != p.file.mark {
            return Ok(Outcome {
                retry: true,
                addons_changed,
            });
        }
        google
            .write(&access, &p.file, &serde_json::to_value(&doc)?)
            .await?;
    }

    // A base diz o que este aparelho *tem*. Um addon que não abriu agora fica
    // fora dela: senão, pareceria removido aqui e sumiria de todos.
    let (have, _) = local_addons().await?;
    let mut base = doc;
    let only = |items: &mut Items, have: &Items| items.retain(|k, v| have.get(k) == Some(&*v));
    only(&mut base.addons, &have);
    base.addon_order.retain(|id| have.contains_key(id));
    only(&mut base.trackers, &set(up.custom_trackers()));
    only(&mut base.tracker_lists, &set(up.custom_sources()));
    write_private(&base_path(), &serde_json::to_vec(&base)?)?;
    let now = trackerboost_updater::updater::now_unix() as i64;
    update_saved(|s| s.last_sync = Some(now))?;
    Ok(Outcome {
        retry: false,
        addons_changed,
    })
}

fn set(urls: Vec<url::Url>) -> Items {
    urls.iter()
        .map(|u| (u.to_string(), Value::Bool(true)))
        .collect()
}

async fn local_addons() -> anyhow::Result<(Items, Vec<String>)> {
    let reg = registry().await?.lock().await;
    let items = reg
        .list()
        .iter()
        .map(|a| (a.manifest.id.clone(), a.manifest_url.to_string().into()))
        .collect();
    let order = reg.list().iter().map(|a| a.manifest.id.clone()).collect();
    Ok((items, order))
}

/// Instala os que faltam, remove os que saíram e arruma a ordem. Um addon fora
/// do ar não impede os outros: fica para a próxima vez.
async fn apply_addons(want: &Items, order: &[String]) -> anyhow::Result<bool> {
    let (have, before) = local_addons().await?;
    let client = addon_client()?;
    let missing = want
        .iter()
        .filter(|(id, url)| have.get(*id) != Some(url))
        .filter_map(|(id, url)| Some((id, url.as_str()?)))
        .map(|(id, url)| {
            let client = client.clone();
            async move {
                let addon = client.install(url).await.ok()?;
                // Outro id no mesmo endereço entraria e sairia a cada vez.
                (addon.manifest.id == *id).then_some(addon)
            }
        });
    let found = futures_util::future::join_all(missing).await;
    let mut reg = registry().await?.lock().await;
    let mut changed = false;
    for addon in found.into_iter().flatten() {
        reg.add(addon).await?;
        changed = true;
    }
    for id in have.keys().filter(|id| !want.contains_key(*id)) {
        changed |= reg.remove(id).await?;
    }
    reg.reorder(order).await?;
    let after: Vec<String> = reg.list().iter().map(|a| a.manifest.id.clone()).collect();
    Ok(changed || after != before)
}

async fn apply_trackers(trackers: &Items, lists: &Items) -> anyhow::Result<()> {
    let up = updater().await?;
    let (have, have_lists) = (set(up.custom_trackers()), set(up.custom_sources()));
    // Um endereço recusado não impede os outros.
    for url in trackers.keys().filter(|u| !have.contains_key(*u)) {
        let _ = up.add_custom_tracker(url).await;
    }
    for url in have.keys().filter(|u| !trackers.contains_key(*u)) {
        up.remove_custom_tracker(url).await?;
    }
    for url in lists.keys().filter(|u| !have_lists.contains_key(*u)) {
        let _ = up.add_custom_source(url).await;
    }
    for url in have_lists.keys().filter(|u| !lists.contains_key(*u)) {
        up.remove_custom_source(url).await?;
    }
    Ok(())
}

#[cfg(test)]
mod tests;
