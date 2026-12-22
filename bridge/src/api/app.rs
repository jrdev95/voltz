//! Funções gerais do app, visíveis no Dart.

use flutter_rust_bridge::frb;

/// Chamada automaticamente pelo `RustLib.init()` do Dart.
#[frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}

/// Versão do core em Rust (para a tela "sobre" e diagnóstico).
#[frb(sync)]
pub fn core_version() -> String {
    env!("CARGO_PKG_VERSION").to_owned()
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
