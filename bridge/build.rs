//! A versão do app fica num lugar só: app/pubspec.yaml.
fn main() {
    let pubspec = "../app/pubspec.yaml";
    println!("cargo:rerun-if-changed={pubspec}");
    let text = std::fs::read_to_string(pubspec).expect("não li app/pubspec.yaml");
    let version = text
        .lines()
        .find_map(|l| l.strip_prefix("version:"))
        .and_then(|v| v.trim().split('+').next())
        .expect("app/pubspec.yaml sem a linha version:");
    println!("cargo:rustc-env=VOLTZ_VERSION={version}");

    // Login com o Google: a credencial fica fora do git. Sem ela, o app compila do
    // mesmo jeito e só não mostra o login.
    let login = "../google-login.json";
    println!("cargo:rerun-if-changed={login}");
    let (id, secret) = match std::fs::read_to_string(login) {
        Ok(json) => (field(&json, "client_id"), field(&json, "client_secret")),
        Err(_) => {
            println!("cargo:warning=sem google-login.json: o app fica sem o login com o Google");
            Default::default()
        }
    };
    println!("cargo:rustc-env=VOLTZ_GOOGLE_ID={id}");
    println!("cargo:rustc-env=VOLTZ_GOOGLE_SECRET={secret}");
}

/// O valor de um campo de texto do JSON do Google, que só tem letras, números e
/// `.`, `-` e `_`. Nunca mostra o conteúdo do arquivo num erro.
fn field(json: &str, name: &str) -> String {
    let value = json
        .split_once(&format!("\"{name}\""))
        .and_then(|(_, rest)| rest.split('"').nth(1))
        .unwrap_or_default();
    let ok = |c: char| c.is_ascii_alphanumeric() || ".-_".contains(c);
    assert!(
        !value.is_empty() && value.chars().all(ok),
        "google-login.json sem um {name} válido: baixe o JSON de novo no Google Cloud"
    );
    value.to_owned()
}
