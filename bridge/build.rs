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
}
