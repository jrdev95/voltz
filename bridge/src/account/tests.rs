//! O login e a sincronização contra um Google de mentira, na mesma máquina.
//! Um teste só: a pasta de dados e o registro de addons são globais ao processo.

use std::sync::{Arc, Mutex};

use serde_json::{json, Value};
use tokio::io::{AsyncReadExt, AsyncWriteExt};

use super::*;

#[derive(Default)]
struct Cloud {
    content: Option<String>,
    /// Perguntas pelo login até a pessoa confirmar.
    pending: u32,
    revoked: bool,
    writes: u32,
    /// Outro aparelho grava isto logo depois da próxima leitura.
    race: Option<String>,
    paths: Vec<String>,
}

fn answer(c: &mut Cloud, line: &str, auth: bool, body: &str) -> (u16, String) {
    c.paths.push(line.to_owned());
    if line.starts_with("POST /device/code") {
        assert!(body.contains("client_id=meu-app") && body.contains("drive.file"));
        return (
            200,
            json!({"device_code": "dc", "user_code": "ABCD-EFGH", "expires_in": 30, "interval": 0,
                   "verification_url": "https://www.google.com/device"})
            .to_string(),
        );
    }
    if line.starts_with("POST /token") {
        assert!(body.contains("client_secret=segredo"));
        if c.revoked {
            return (400, r#"{"error":"invalid_grant"}"#.into());
        }
        if body.contains("device_code") && c.pending > 0 {
            c.pending -= 1;
            return (428, r#"{"error":"authorization_pending"}"#.into());
        }
        return (
            200,
            json!({"access_token": "at", "expires_in": 3600, "refresh_token": "rt",
                   "scope": "https://www.googleapis.com/auth/drive.file"})
            .to_string(),
        );
    }
    assert!(auth, "sem o acesso: {line}");
    let mark = |s: &String| {
        format!(
            "{:x}",
            s.len() * 31 + s.bytes().map(usize::from).sum::<usize>()
        )
    };
    if line.starts_with("GET /drive/v3/files?") {
        let files = c
            .content
            .as_ref()
            .map(|s| json!({"id": "f1", "md5Checksum": mark(s)}));
        return (
            200,
            json!({"files": files.into_iter().collect::<Vec<_>>()}).to_string(),
        );
    }
    if line.starts_with("GET /drive/v3/files/f1?alt=media") {
        let now = c.content.clone().unwrap();
        if let Some(other) = c.race.take() {
            c.content = Some(other);
        }
        return (200, now);
    }
    if line.starts_with("POST /drive/v3/files?") {
        assert!(body.contains("VoltzCine.json") && !body.contains("parents"));
        c.content = Some(String::new());
        return (200, r#"{"id":"f1"}"#.into());
    }
    if line.starts_with("PATCH /upload/drive/v3/files/f1?") {
        c.content = Some(body.to_owned());
        c.writes += 1;
        return (200, r#"{"id":"f1"}"#.into());
    }
    panic!("pedido inesperado: {line}");
}

async fn fake_google(cloud: Arc<Mutex<Cloud>>) -> String {
    let l = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let url = format!("http://{}", l.local_addr().unwrap());
    tokio::spawn(async move {
        while let Ok((mut s, _)) = l.accept().await {
            let cloud = cloud.clone();
            tokio::spawn(async move {
                let (mut raw, mut buf) = (Vec::new(), [0u8; 4096]);
                let (head, body) = loop {
                    let n = s.read(&mut buf).await.unwrap();
                    if n == 0 {
                        return;
                    }
                    raw.extend_from_slice(&buf[..n]);
                    let text = String::from_utf8_lossy(&raw).into_owned();
                    let Some((head, body)) = text.split_once("\r\n\r\n") else {
                        continue;
                    };
                    let len = head
                        .lines()
                        .find_map(|l| {
                            l.to_ascii_lowercase()
                                .strip_prefix("content-length: ")?
                                .parse()
                                .ok()
                        })
                        .unwrap_or(0);
                    if body.len() >= len {
                        break (head.to_owned(), body.to_owned());
                    }
                };
                let auth = head
                    .to_ascii_lowercase()
                    .contains("authorization: bearer at");
                let (code, out) = answer(
                    &mut cloud.lock().unwrap(),
                    head.lines().next().unwrap(),
                    auth,
                    &body,
                );
                let r = format!(
                    "HTTP/1.1 {code} X\r\ncontent-length: {}\r\nconnection: close\r\n\r\n{out}",
                    out.len()
                );
                let _ = s.write_all(r.as_bytes()).await;
            });
        }
    });
    url
}

/// O que o Dart faz: três passos, repetindo se outro aparelho gravou no meio.
async fn sync(g: &Google, local: Value) -> Value {
    let mut local = local;
    for _ in 0..3 {
        begin_with(g).await.unwrap();
        local = serde_json::from_str(&merge_app(&local.to_string()).unwrap()).unwrap();
        if !finish_with(g).await.unwrap().retry {
            return local;
        }
    }
    panic!("não terminou");
}

fn addon(id: &str) -> trackerboost_addons::Addon {
    let manifest = serde_json::from_value(
        json!({"id": id, "name": id, "version": "1.0.0", "resources": [], "types": []}),
    )
    .unwrap();
    let url = format!("https://{id}.exemplo.invalid/manifest.json");
    trackerboost_addons::Addon::from_parts(url.parse().unwrap(), manifest).unwrap()
}

#[test]
fn login_e_sincronizacao_de_ponta_a_ponta() {
    let dir = std::env::temp_dir().join(format!("tb-conta-{}", std::process::id()));
    std::env::set_var("VOLTZ_DATA", &dir);
    if data_dir() != dir {
        crate::state::set_data_dir(dir.clone());
    }
    let dir = data_dir();
    crate::state::runtime().block_on(async {
        let cloud = Arc::new(Mutex::new(Cloud { pending: 2, ..Default::default() }));
        let url = fake_google(cloud.clone()).await;
        let g = Google::at("meu-app", "segredo", &url, &url).unwrap();
        let doc = || -> Value {
            serde_json::from_str(cloud.lock().unwrap().content.as_ref().unwrap()).unwrap()
        };

        // Sem conta: nem tenta falar com o Drive.
        assert!(begin_with(&g).await.unwrap_err().is::<SignedOut>());

        // Login: a pessoa demora duas perguntas para confirmar.
        let code = g.start_login().await.unwrap();
        assert_eq!(code.user_code, "ABCD-EFGH");
        let (refresh, fresh) = g.finish_login(&code).await.unwrap();
        *access().lock().await = Some(fresh);
        update_saved(|s| s.refresh_token = Some(refresh)).unwrap();

        // Este aparelho tem dois addons e um tracker.
        {
            let mut reg = registry().await.unwrap().lock().await;
            reg.add(addon("a")).await.unwrap();
            reg.add(addon("b")).await.unwrap();
        }
        let up = updater().await.unwrap();
        up.add_custom_tracker("udp://meu.exemplo.invalid:80/announce").await.unwrap();

        // 1) Primeira vez: a nuvem estava vazia e recebe tudo.
        let mine = json!({"history": {"s1": {"updatedAt": 10, "p": 1}}, "watched": {"s1:1": 5}, "prefs": {"color": "white"}});
        assert_eq!(sync(&g, mine.clone()).await, mine);
        assert_eq!(doc()["addon_order"], json!(["a", "b"]));
        assert_eq!(doc()["trackers"].as_object().unwrap().len(), 1);

        // 2) Nada mudou: não grava de novo.
        let writes = cloud.lock().unwrap().writes;
        sync(&g, mine.clone()).await;
        assert_eq!(cloud.lock().unwrap().writes, writes);

        // 3) Outro aparelho: avançou a série, viu outro título, removeu "b",
        //    trouxe "c" (que está fora do ar aqui) e tirou o tracker.
        let mut other = doc();
        other["history"]["s1"] = json!({"updatedAt": 20, "p": 2});
        other["history"]["f1"] = json!({"updatedAt": 15});
        other["prefs"]["color"] = json!("yellow");
        other["addons"].as_object_mut().unwrap().remove("b");
        other["addons"]["c"] = json!("https://c.exemplo.invalid/manifest.json");
        other["addon_order"] = json!(["c", "a"]);
        other["trackers"] = json!({});
        cloud.lock().unwrap().content = Some(other.to_string());
        let mut mine = sync(&g, mine).await;
        assert_eq!(mine["history"]["s1"]["p"], 2);
        assert_eq!(mine["prefs"]["color"], "yellow");
        assert!(up.custom_trackers().is_empty());
        let (have, _) = local_addons().await.unwrap();
        assert!(have.contains_key("a") && !have.contains_key("b") && !have.contains_key("c"));

        // 4) O "c" não abriu aqui, mas isso não pode apagá-lo dos outros.
        mine["history"].as_object_mut().unwrap().remove("f1"); // tirado da lista aqui
        mine["watched"]["s1:2"] = json!(30);
        let mine = sync(&g, mine).await;
        assert!(doc()["addons"].get("c").is_some());
        assert!(doc()["history"].get("f1").is_none());
        assert_eq!(doc()["watched"]["s1:2"], 30);

        // 5) Outro grava bem no meio: nada dele se perde, nem daqui.
        let mut race = doc();
        race["watched"]["s1:3"] = json!(40);
        cloud.lock().unwrap().race = Some(race.to_string());
        let mut mine = mine;
        mine["watched"]["s1:4"] = json!(50);
        let mine = sync(&g, mine).await;
        for id in ["s1:3", "s1:4"] {
            assert!(mine["watched"].get(id).is_some(), "{id} aqui");
            assert!(doc()["watched"].get(id).is_some(), "{id} na nuvem");
        }

        // 5b) Apagaram o arquivo no Drive: nada some daqui, e ele é refeito.
        cloud.lock().unwrap().content = None;
        let again = sync(&g, mine.clone()).await;
        assert_eq!(again, mine);
        assert!(local_addons().await.unwrap().0.contains_key("a"));
        assert_eq!(doc()["watched"], mine["watched"]);

        // 6) Versão mais nova do app gravou: não mexe no que não entende.
        cloud.lock().unwrap().content = Some(r#"{"v":2}"#.into());
        assert!(begin_with(&g).await.unwrap_err().to_string().contains("mais nova"));

        // 7) A pessoa tirou o acesso no Google: o aparelho fica sem conta.
        cloud.lock().unwrap().revoked = true;
        *access().lock().await = None;
        assert!(noting_sign_out(begin_with(&g).await).await.is_err());
        assert!(!state().signed_in);
        assert!(!base_path().exists());
        // E o que já estava aqui continua.
        assert!(local_addons().await.unwrap().0.contains_key("a"));

        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let mode = std::fs::metadata(saved_path()).unwrap().permissions().mode();
            assert_eq!(mode & 0o777, 0o600);
        }
    });
    let _ = std::fs::remove_dir_all(dir);
}
