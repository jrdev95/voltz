//! Conta (login com o Google) e sincronização, vistas pelo Dart.

use flutter_rust_bridge::frb;

use crate::account;
use crate::state::on_runtime;

pub struct AccountState {
    /// Esta versão do app foi compilada com o login.
    pub available: bool,
    pub signed_in: bool,
    /// O convite da primeira abertura já apareceu.
    pub invited: bool,
    /// Segundos desde 1970.
    pub last_sync: Option<i64>,
}

#[frb(sync)]
pub fn account_state() -> AccountState {
    let s = account::state();
    AccountState {
        available: s.available,
        signed_in: s.signed_in,
        invited: s.invited,
        last_sync: s.last_sync,
    }
}

/// O convite da primeira abertura não aparece mais.
#[frb(sync)]
pub fn account_set_invited() -> anyhow::Result<()> {
    account::set_invited()
}

pub struct LoginCode {
    pub code: String,
    /// Onde digitar o código.
    pub url: String,
    pub expires_in_secs: u32,
}

pub async fn account_login_start() -> anyhow::Result<LoginCode> {
    on_runtime(async {
        let (code, url, secs) = account::login_start().await?;
        Ok(LoginCode {
            code,
            url,
            expires_in_secs: secs.min(u32::MAX as u64) as u32,
        })
    })
    .await
}

/// Espera a pessoa confirmar no Google. `false` se ela desistiu.
pub async fn account_login_wait() -> anyhow::Result<bool> {
    on_runtime(account::login_wait()).await
}

#[frb(sync)]
pub fn account_login_cancel() {
    account::login_cancel();
}

/// Sai só neste aparelho. O que já veio continua aqui.
pub async fn account_logout() -> anyhow::Result<()> {
    on_runtime(account::logout()).await
}

/// Passo 1: busca o que está na nuvem.
pub async fn sync_begin() -> anyhow::Result<()> {
    on_runtime(account::begin()).await
}

/// Passo 2: recebe histórico, vistos e preferências como estão agora e devolve
/// como devem ficar. Aplicar na mesma hora.
#[frb(sync)]
pub fn sync_merge(local: String) -> anyhow::Result<String> {
    account::merge_app(&local)
}

pub struct SyncOutcome {
    /// Outro aparelho gravou no meio: repetir desde o passo 1.
    pub retry: bool,
    pub addons_changed: bool,
}

/// Passo 3: addons, trackers e envio.
pub async fn sync_finish() -> anyhow::Result<SyncOutcome> {
    on_runtime(async {
        let o = account::finish().await?;
        Ok(SyncOutcome {
            retry: o.retry,
            addons_changed: o.addons_changed,
        })
    })
    .await
}
