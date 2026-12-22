use trackerboost_addons::{Addon, Manifest, Registry};
use url::Url;

fn addon(id: &str, version: &str) -> Addon {
    let manifest: Manifest = serde_json::from_str(&format!(
        r#"{{"id":"{id}","version":"{version}","name":"{id}","resources":["stream"],"types":["movie"]}}"#
    ))
    .unwrap();
    let url = Url::parse(&format!("https://{id}.example/cfg=x/manifest.json")).unwrap();
    Addon::from_parts(url, manifest).unwrap()
}

#[tokio::test]
async fn instala_remove_e_persiste_entre_aberturas() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("addons.json");

    let mut reg = Registry::open(&path).await.unwrap();
    assert!(reg.list().is_empty());
    assert_eq!(reg.defaults_version(), 0);

    reg.add(addon("a", "1")).await.unwrap();
    reg.add(addon("b", "1")).await.unwrap();
    reg.set_defaults_version(2).await.unwrap();

    // Reabrir lê tudo do disco, sem rede, com a base recalculada.
    let reg = Registry::open(&path).await.unwrap();
    let ids: Vec<&str> = reg.list().iter().map(|a| a.manifest.id.as_str()).collect();
    assert_eq!(ids, ["a", "b"]);
    assert_eq!(reg.defaults_version(), 2);
    assert_eq!(
        reg.get("a").unwrap().base.as_str(),
        "https://a.example/cfg=x/"
    );
}

#[tokio::test]
async fn reinstalar_atualiza_no_lugar_sem_duplicar() {
    let dir = tempfile::tempdir().unwrap();
    let mut reg = Registry::open(dir.path().join("addons.json"))
        .await
        .unwrap();
    reg.add(addon("a", "1")).await.unwrap();
    reg.add(addon("b", "1")).await.unwrap();
    reg.add(addon("a", "2")).await.unwrap();
    let list = reg.list();
    assert_eq!(list.len(), 2);
    assert_eq!(list[0].manifest.id, "a", "mantém a posição");
    assert_eq!(list[0].manifest.version, "2");
}

#[tokio::test]
async fn remover() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("addons.json");
    let mut reg = Registry::open(&path).await.unwrap();
    reg.add(addon("a", "1")).await.unwrap();
    assert!(reg.remove("a").await.unwrap());
    assert!(
        !reg.remove("a").await.unwrap(),
        "segunda vez: não estava instalado"
    );
    assert!(Registry::open(&path).await.unwrap().list().is_empty());
}

#[tokio::test]
async fn arquivo_corrompido_comeca_vazio_e_guarda_copia() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("addons.json");
    std::fs::write(&path, b"{ isso nao e json").unwrap();
    let reg = Registry::open(&path).await.unwrap();
    assert!(reg.list().is_empty());
    assert!(dir.path().join("addons.json.corrompido").exists());
}

#[tokio::test]
async fn formato_antigo_vira_versao_1_e_add_front_entra_no_comeco() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("addons.json");
    // Arquivo como a etapa 7 gravava: só Cinemeta, `defaults_installed: true`.
    let mut reg = Registry::open(&path).await.unwrap();
    reg.add(addon("cinemeta", "1")).await.unwrap();
    drop(reg);
    let json = std::fs::read_to_string(&path).unwrap();
    let old = json.replace("\"defaults_version\": 0", "\"defaults_installed\": true");
    std::fs::write(&path, old).unwrap();

    let mut reg = Registry::open(&path).await.unwrap();
    assert_eq!(reg.defaults_version(), 1, "formato antigo reconhecido");

    reg.add_front(addon("tmdb", "1")).await.unwrap();
    let ids: Vec<&str> = reg.list().iter().map(|a| a.manifest.id.as_str()).collect();
    assert_eq!(ids, ["tmdb", "cinemeta"]);
}

#[tokio::test]
async fn mudar_ordem() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("addons.json");
    let mut reg = Registry::open(&path).await.unwrap();
    for id in ["a", "b", "c"] {
        reg.add(addon(id, "1")).await.unwrap();
    }
    assert!(reg.move_by("c", -1).await.unwrap());
    assert!(!reg.move_by("a", -1).await.unwrap(), "já é o primeiro");
    assert!(reg.move_by("a", 5).await.unwrap(), "vai até o fim");
    assert!(!reg.move_by("zzz", 1).await.unwrap());
    let ids: Vec<String> = Registry::open(&path)
        .await
        .unwrap()
        .list()
        .iter()
        .map(|a| a.manifest.id.clone())
        .collect();
    assert_eq!(ids, ["c", "b", "a"]);
}
