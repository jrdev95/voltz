use std::collections::HashMap;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Arc;
use std::time::Duration;

use tokio::sync::watch;
use trackerboost_updater::fetch::{FetchError, Fetcher, HttpFetcher};
use trackerboost_updater::store::Store;
use trackerboost_updater::updater::now_unix;
use trackerboost_updater::{Config, Source, UpdateError, Updater};
use url::Url;

/// Fonte falsa: cada URL devolve um texto fixo ou um erro. Conta as chamadas.
#[derive(Default)]
struct Fake {
    answers: HashMap<String, Result<String, u16>>,
    delay: Duration,
    calls: AtomicUsize,
}

impl Fake {
    fn with(mut self, url: &str, answer: Result<&str, u16>) -> Self {
        self.answers.insert(url.into(), answer.map(str::to_owned));
        self
    }
}

impl Fetcher for Fake {
    async fn fetch(&self, url: &Url) -> Result<String, FetchError> {
        self.calls.fetch_add(1, Ordering::SeqCst);
        tokio::time::sleep(self.delay).await;
        match self.answers.get(url.as_str()) {
            Some(Ok(text)) => Ok(text.clone()),
            Some(Err(code)) => Err(FetchError::Status(*code)),
            None => Err(FetchError::Network("sem resposta".into())),
        }
    }
}

const A: &str = "https://a.example/list.txt";
const B: &str = "https://b.example/list.txt";
const C: &str = "https://c.example/list.txt";

fn list(n: usize) -> String {
    (0..n)
        .map(|i| format!("udp://t{i}.example:1337/announce\n\n"))
        .collect()
}

/// Uma fonte com dois espelhos (A e B).
fn cfg() -> Config {
    Config {
        sources: vec![Source::new("teste", &[A, B])],
        min_trackers: 5,
        ..Config::default()
    }
}

/// Lista com trackers t{from}..t{to}.
fn range(from: usize, to: usize) -> String {
    (from..to)
        .map(|i| format!("udp://t{i}.example:1337/announce\n\n"))
        .collect()
}

async fn updater(dir: &tempfile::TempDir, fake: Fake) -> Updater<Fake> {
    let store = Store::open(dir.path()).await.unwrap();
    Updater::load(cfg(), fake, store).await.unwrap()
}

#[tokio::test]
async fn primeira_execucao_comeca_vazia_e_ja_esta_na_hora() {
    let dir = tempfile::tempdir().unwrap();
    let up = updater(&dir, Fake::default()).await;
    assert!(up.trackers().is_empty());
    assert!(up.is_due(now_unix()));
}

#[tokio::test]
async fn atualiza_salva_em_disco_e_recarrega() {
    let dir = tempfile::tempdir().unwrap();
    let text = format!("{}wss://ignorado.example\n", list(8));
    let up = updater(&dir, Fake::default().with(A, Ok(&text))).await;

    let out = up.update_now().await.unwrap();
    assert_eq!((out.trackers, out.discarded), (8, 1));
    assert_eq!(up.trackers().len(), 8);
    let s = up.status();
    assert!(s.last_success.is_some() && s.last_error.is_none());
    assert_eq!(s.sources[0].mirror.as_deref(), Some(A));

    // Um "novo boot" do app lê a lista e o status do disco, sem rede.
    let again = updater(&dir, Fake::default()).await;
    assert_eq!(*again.trackers(), *up.trackers());
    assert_eq!(again.status(), s);
    assert!(
        !again.is_due(now_unix()),
        "acabou de atualizar, só daqui a 24 h"
    );
}

#[tokio::test]
async fn cai_para_o_segundo_espelho_quando_o_primeiro_falha() {
    let dir = tempfile::tempdir().unwrap();
    let fake = Fake::default().with(A, Err(503)).with(B, Ok(&list(6)));
    let up = updater(&dir, fake).await;
    let out = up.update_now().await.unwrap();
    assert_eq!(out.sources[0].mirror.as_deref(), Some(B));
    assert_eq!(out.trackers, 6);
}

#[tokio::test]
async fn junta_varias_fontes_sem_repetir_e_em_ordem() {
    let dir = tempfile::tempdir().unwrap();
    let store = Store::open(dir.path()).await.unwrap();
    let cfg = Config {
        sources: vec![
            Source::new("melhor", &[A]),   // t0..t10
            Source::new("média", &[B]),    // t5..t20: t5..t9 repetidos
            Source::new("completa", &[C]), // t0..t30: só t20..t29 são novos
        ],
        min_trackers: 5,
        ..Config::default()
    };
    let fake = Fake::default()
        .with(A, Ok(&range(0, 10)))
        .with(B, Ok(&range(5, 20)))
        .with(C, Ok(&range(0, 30)));
    let up = Updater::load(cfg, fake, store).await.unwrap();
    let out = up.update_now().await.unwrap();

    assert_eq!(out.trackers, 30);
    assert_eq!(out.discarded, 5 + 20, "repetidos entre fontes");
    let novos: Vec<usize> = out.sources.iter().map(|s| s.new_trackers).collect();
    assert_eq!(novos, [10, 10, 10]);
    // Ordem de qualidade: os da fonte "melhor" vêm primeiro.
    let list = up.trackers();
    assert_eq!(list[0].host_str(), Some("t0.example"));
    assert_eq!(list[10].host_str(), Some("t10.example"));
    assert_eq!(list[29].host_str(), Some("t29.example"));
}

#[tokio::test]
async fn fonte_que_falha_nao_impede_as_outras() {
    let dir = tempfile::tempdir().unwrap();
    let store = Store::open(dir.path()).await.unwrap();
    let cfg = Config {
        sources: vec![
            Source::new("fora do ar", &[A]),
            Source::new("html", &[B]),
            Source::new("ok", &[C]),
        ],
        min_trackers: 5,
        ..Config::default()
    };
    let fake = Fake::default()
        .with(A, Err(500))
        .with(B, Ok("<html>erro</html>"))
        .with(C, Ok(&range(0, 12)));
    let up = Updater::load(cfg, fake, store).await.unwrap();
    let out = up.update_now().await.unwrap();

    assert_eq!(out.trackers, 12);
    assert!(out.sources[0].error.as_deref().unwrap().contains("500"));
    assert!(out.sources[1]
        .error
        .as_deref()
        .unwrap()
        .contains("lista suspeita"));
    assert!(out.sources[2].error.is_none());
    // O status salvo guarda o resultado por fonte, para o painel.
    let again = updater(&dir, Fake::default()).await;
    assert_eq!(again.status().sources.len(), 3);
}

#[tokio::test]
async fn falha_total_mantem_a_lista_anterior() {
    let dir = tempfile::tempdir().unwrap();
    updater(&dir, Fake::default().with(A, Ok(&list(7))))
        .await
        .update_now()
        .await
        .unwrap();

    // Próximo boot: internet caiu.
    let up = updater(&dir, Fake::default()).await;
    let err = up.update_now().await.unwrap_err();
    assert!(matches!(err, UpdateError::AllSourcesFailed(_)));
    assert_eq!(up.trackers().len(), 7, "lista antiga continua em uso");

    let s = up.status();
    assert!(s.last_error.is_some());
    assert_eq!(s.trackers, 7);
    // Respeita o intervalo de nova tentativa (30 min), sem martelar a rede.
    let now = now_unix();
    assert!(!up.is_due(now));
    assert!(up.is_due(now + 31 * 60));
}

#[tokio::test]
async fn recusa_lista_suspeita() {
    let dir = tempfile::tempdir().unwrap();
    let html = "<html><body>503 Service Unavailable</body></html>";
    let fake = Fake::default().with(A, Ok(html)).with(B, Ok(&list(3)));
    let up = updater(&dir, fake).await;
    let err = up.update_now().await.unwrap_err().to_string();
    assert!(err.contains("lista suspeita"), "{err}");
    assert!(up.trackers().is_empty());
}

#[tokio::test]
async fn nao_roda_duas_atualizacoes_ao_mesmo_tempo() {
    let dir = tempfile::tempdir().unwrap();
    let fake = Fake {
        delay: Duration::from_millis(200),
        ..Fake::default().with(A, Ok(&list(5)))
    };
    let up = updater(&dir, fake).await;
    let (first, second) = tokio::join!(up.update_now(), async {
        tokio::time::sleep(Duration::from_millis(20)).await;
        up.update_now().await
    });
    assert!(first.is_ok());
    assert!(matches!(second, Err(UpdateError::AlreadyRunning)));
}

#[tokio::test]
async fn primeira_vez_espera_a_lista_em_andamento() {
    let dir = tempfile::tempdir().unwrap();
    let fake = Fake {
        delay: Duration::from_millis(200),
        ..Fake::default().with(A, Ok(&list(5)))
    };
    let store = Store::open(dir.path()).await.unwrap();
    let up = Arc::new(Updater::load(cfg(), fake, store).await.unwrap());
    let (alive, shutdown) = watch::channel(false);
    tokio::spawn(up.clone().run(shutdown));
    tokio::time::sleep(Duration::from_millis(20)).await;
    // O laço já está baixando: espera a lista dele, sem baixar outra.
    up.ensure_list(Duration::from_secs(5)).await;
    assert_eq!(up.trackers().len(), 5);
    drop(alive);
}

#[tokio::test]
async fn primeira_vez_nao_trava_sem_internet() {
    let dir = tempfile::tempdir().unwrap();
    let slow = Fake {
        delay: Duration::from_secs(60),
        ..Fake::default()
    };
    let up = updater(&dir, slow).await;
    let start = std::time::Instant::now();
    up.ensure_list(Duration::from_millis(100)).await;
    assert!(start.elapsed() < Duration::from_secs(5));
    assert!(up.trackers().is_empty());
}

#[tokio::test]
async fn status_corrompido_nao_impede_o_app() {
    let dir = tempfile::tempdir().unwrap();
    std::fs::write(dir.path().join("status.json"), b"{ isso nao e json").unwrap();
    std::fs::write(dir.path().join("trackers.txt"), list(5) + "lixo\n").unwrap();
    let up = updater(&dir, Fake::default()).await;
    assert_eq!(
        up.trackers().len(),
        5,
        "linha inválida ignorada ao carregar"
    );
    assert!(up.is_due(now_unix()));
}

#[tokio::test]
async fn laco_de_fundo_respeita_reproducao_e_desligamento() {
    let dir = tempfile::tempdir().unwrap();
    let store = Store::open(dir.path()).await.unwrap();
    let cfg = Config {
        check_every: Duration::from_millis(30),
        ..cfg()
    };
    let up = Arc::new(
        Updater::load(cfg, Fake::default().with(A, Ok(&list(5))), store)
            .await
            .unwrap(),
    );

    up.set_playback_active(true);
    let (stop, rx) = watch::channel(false);
    let task = tokio::spawn(up.clone().run(rx));

    tokio::time::sleep(Duration::from_millis(150)).await;
    assert!(up.trackers().is_empty(), "não atualiza enquanto toca");

    up.set_playback_active(false);
    tokio::time::sleep(Duration::from_millis(150)).await;
    assert_eq!(
        up.trackers().len(),
        5,
        "atualiza quando a reprodução termina"
    );

    stop.send(true).unwrap();
    tokio::time::timeout(Duration::from_secs(1), task)
        .await
        .expect("laço encerra ao receber o sinal")
        .unwrap();
}

#[tokio::test]
async fn http_fetcher_recusa_http_sem_tls() {
    let f = HttpFetcher::new(Duration::from_secs(5), 1 << 20).unwrap();
    let err = f
        .fetch(&Url::parse("http://example.com/x").unwrap())
        .await
        .unwrap_err();
    assert!(matches!(err, FetchError::NotHttps(_)));
}

/// Teste com a rede de verdade, contra as fontes padrão.
/// Fica fora do `cargo test` normal; rode com `cargo test -- --ignored`.
#[tokio::test]
#[ignore]
async fn rede_real_baixa_lista_do_ngosang() {
    let dir = tempfile::tempdir().unwrap();
    let store = Store::open(dir.path()).await.unwrap();
    let fetcher = HttpFetcher::new(Duration::from_secs(20), 1 << 20).unwrap();
    let up = Updater::load(Config::default(), fetcher, store)
        .await
        .unwrap();
    let out = up.update_now().await.expect("alguma fonte deve responder");
    for s in &out.sources {
        match &s.error {
            None => println!(
                "  {:<18} +{} novos ({})",
                s.name,
                s.new_trackers,
                s.mirror.as_deref().unwrap_or("")
            ),
            Some(e) => println!("  {:<18} FALHOU: {e}", s.name),
        }
    }
    println!(
        "total: {} trackers únicos, {} descartados",
        out.trackers, out.discarded
    );
    assert!(out.trackers >= 5);
}

#[tokio::test]
async fn tracker_personalizado_vale_na_hora_e_vem_primeiro() {
    let dir = tempfile::tempdir().unwrap();
    let up = updater(&dir, Fake::default().with(A, Ok(&range(0, 6)))).await;
    up.update_now().await.unwrap();

    // Um novo e um que já veio da lista baixada (t3).
    up.add_custom_tracker("udp://MEU.example:1337/announce/")
        .await
        .unwrap();
    up.add_custom_tracker("udp://t3.example:1337/announce")
        .await
        .unwrap();

    let list = up.trackers();
    assert_eq!(
        list[0].as_str(),
        "udp://meu.example:1337/announce",
        "normalizado e na frente"
    );
    assert_eq!(list[1].host_str(), Some("t3.example"));
    assert_eq!(list.len(), 7, "t3 não aparece duas vezes");
    assert_eq!(up.downloaded_count(), 6);

    // Persistência: reabrir sem rede mantém os seus.
    let again = updater(&dir, Fake::default()).await;
    assert_eq!(again.custom_trackers().len(), 2);
    assert_eq!(again.trackers().len(), 7);
}

#[tokio::test]
async fn recusa_tracker_invalido_ou_repetido_e_remove() {
    use trackerboost_updater::CustomError;
    let dir = tempfile::tempdir().unwrap();
    let up = updater(&dir, Fake::default()).await;

    assert!(matches!(
        up.add_custom_tracker("wss://web.example").await,
        Err(CustomError::InvalidTracker(_))
    ));
    up.add_custom_tracker("udp://a.example:1/announce")
        .await
        .unwrap();
    assert!(matches!(
        up.add_custom_tracker("UDP://A.example:1/announce/").await,
        Err(CustomError::AlreadyExists)
    ));
    assert!(up
        .remove_custom_tracker("udp://A.EXAMPLE:1/announce")
        .await
        .unwrap());
    assert!(!up
        .remove_custom_tracker("udp://a.example:1/announce")
        .await
        .unwrap());
    assert!(up.trackers().is_empty());
}

#[tokio::test]
async fn lista_personalizada_entra_na_atualizacao() {
    use trackerboost_updater::CustomError;
    let dir = tempfile::tempdir().unwrap();
    let mine = "https://minha.example/trackers.txt";
    let fake = Fake::default()
        .with(A, Ok(&range(0, 5)))
        .with(mine, Ok(&range(100, 110)));
    let up = updater(&dir, fake).await;

    assert!(matches!(
        up.add_custom_source("http://sem-tls.example/x.txt").await,
        Err(CustomError::InvalidSource)
    ));
    up.add_custom_source(mine).await.unwrap();

    let out = up.update_now().await.unwrap();
    assert_eq!(out.trackers, 15);
    let last = out.sources.last().unwrap();
    assert_eq!(last.name, "Sua lista (minha.example)");
    assert_eq!(last.new_trackers, 10);

    assert!(up.remove_custom_source(mine).await.unwrap());
    let again = updater(&dir, Fake::default()).await;
    assert!(again.custom_sources().is_empty());
}
