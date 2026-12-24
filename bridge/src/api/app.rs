//! Funções gerais do app, visíveis no Dart.

use flutter_rust_bridge::frb;

/// Chamada automaticamente pelo `RustLib.init()` do Dart.
#[frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}

/// Versão do Voltz (a linha `version:` de app/pubspec.yaml).
#[frb(sync)]
pub fn app_version() -> String {
    crate::app_update::CURRENT.to_owned()
}

/// Onde o app guarda cache e configurações.
#[frb(sync)]
pub fn data_dir() -> String {
    crate::state::data_dir().to_string_lossy().into_owned()
}

/// Android: informa a pasta particular do app. Chamar logo depois do
/// `RustLib.init()`, antes de qualquer outra função.
#[frb(sync)]
pub fn set_data_dir(path: String) {
    crate::state::set_data_dir(path.into());
}

/// Os IPs de um site, contornando o DNS da rede quando ele falha ou bloqueia.
/// Vazio se ninguém conhece o nome.
pub async fn resolve_host(host: String) -> anyhow::Result<Vec<String>> {
    crate::state::on_runtime(async move {
        let ips = trackerboost_net::dns::resolve(&host)
            .await
            .unwrap_or_default();
        Ok(ips.iter().map(|ip| ip.to_string()).collect())
    })
    .await
}
