//! Login com o Google por código e um arquivo só no Google Drive da pessoa. A
//! permissão pedida só alcança arquivos que o próprio app criou: nenhum outro,
//! nem o nome ou o e-mail.
//!
//! A área escondida do Drive (`drive.appdata`) seria melhor, mas o login por
//! código a recusa com `invalid_scope`, embora a documentação diga que aceita.

use std::time::{Duration, Instant};

use anyhow::{bail, Context};
use serde::Deserialize;
use serde_json::{json, Value};

const SCOPE: &str = "https://www.googleapis.com/auth/drive.file";
const FILE_NAME: &str = "VoltzCine.json";
const MAX_FILE: usize = 8 << 20;

pub(crate) struct Google {
    http: reqwest::Client,
    id: String,
    secret: String,
    oauth: String,
    api: String,
}

/// O que a pessoa digita em `url`.
#[derive(Debug, Clone, Deserialize)]
pub(crate) struct Code {
    device_code: String,
    pub(crate) user_code: String,
    #[serde(alias = "verification_uri")]
    pub(crate) verification_url: String,
    pub(crate) expires_in: u64,
    #[serde(default = "five")]
    interval: u64,
}

fn five() -> u64 {
    5
}

#[derive(Debug, Deserialize)]
struct Tokens {
    access_token: String,
    #[serde(default)]
    expires_in: u64,
    refresh_token: Option<String>,
    #[serde(default)]
    scope: String,
}

#[derive(Clone)]
pub(crate) struct Access {
    token: String,
    until: Instant,
}

impl Access {
    pub(crate) fn valid(&self) -> bool {
        self.until > Instant::now()
    }

    fn new(t: &Tokens) -> Self {
        // Renova um minuto antes de vencer.
        let secs = t.expires_in.saturating_sub(60);
        Self {
            token: t.access_token.clone(),
            until: Instant::now() + Duration::from_secs(secs),
        }
    }
}

/// O arquivo na nuvem. `mark` muda quando o conteúdo muda.
#[derive(Debug, Clone, Default)]
pub(crate) struct CloudFile {
    pub(crate) id: Option<String>,
    pub(crate) mark: Option<String>,
}

/// A pessoa tirou o acesso do app, ou ele venceu: precisa entrar de novo.
#[derive(Debug)]
pub(crate) struct SignedOut;

impl std::fmt::Display for SignedOut {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("conta: o acesso ao Google foi encerrado")
    }
}

impl std::error::Error for SignedOut {}

impl Google {
    pub(crate) fn new(id: &str, secret: &str) -> anyhow::Result<Self> {
        Self::at(
            id,
            secret,
            "https://oauth2.googleapis.com",
            "https://www.googleapis.com",
        )
    }

    pub(crate) fn at(id: &str, secret: &str, oauth: &str, api: &str) -> anyhow::Result<Self> {
        let http = trackerboost_net::client_builder()
            .redirect(reqwest::redirect::Policy::none())
            .connect_timeout(Duration::from_secs(15))
            .timeout(Duration::from_secs(45))
            .build()?;
        Ok(Self {
            http,
            id: id.into(),
            secret: secret.into(),
            oauth: oauth.into(),
            api: api.into(),
        })
    }

    async fn form(
        &self,
        path: &str,
        fields: &[(&str, &str)],
    ) -> anyhow::Result<Result<Value, String>> {
        let body = url::form_urlencoded::Serializer::new(String::new())
            .extend_pairs(fields)
            .finish();
        let r = self
            .http
            .post(format!("{}{path}", self.oauth))
            .header("content-type", "application/x-www-form-urlencoded")
            .body(body)
            .send()
            .await
            .map_err(net)?;
        let status = r.status();
        let json: Value = serde_json::from_slice(&r.bytes().await.map_err(net)?)
            .with_context(|| format!("conta: o Google respondeu HTTP {}", status.as_u16()))?;
        if status.is_success() {
            return Ok(Ok(json));
        }
        // Só o código do erro: a descrição pode repetir o que foi enviado.
        let error = json["error"]
            .as_str()
            .or(json["error_code"].as_str())
            .unwrap_or("sem detalhe");
        Ok(Err(error.to_owned()))
    }

    pub(crate) async fn start_login(&self) -> anyhow::Result<Code> {
        match self
            .form("/device/code", &[("client_id", &self.id), ("scope", SCOPE)])
            .await?
        {
            Ok(v) => serde_json::from_value(v).context("conta: resposta inesperada do Google"),
            Err(e) => bail!("conta: o Google recusou o pedido de login ({e})"),
        }
    }

    /// Espera a pessoa confirmar. Devolve o que mantém o aparelho conectado.
    pub(crate) async fn finish_login(&self, code: &Code) -> anyhow::Result<(String, Access)> {
        let end = Instant::now() + Duration::from_secs(code.expires_in);
        let mut wait = Duration::from_secs(code.interval);
        while Instant::now() < end {
            tokio::time::sleep(wait).await;
            let asked = self
                .form(
                    "/token",
                    &[
                        ("client_id", &self.id),
                        ("client_secret", &self.secret),
                        ("device_code", &code.device_code),
                        ("grant_type", "urn:ietf:params:oauth:grant-type:device_code"),
                    ],
                )
                .await;
            let answer = match asked {
                Ok(a) => a,
                // Rede oscilando enquanto a pessoa digita: segue tentando.
                Err(_) => continue,
            };
            match answer {
                Ok(v) => {
                    let t: Tokens = serde_json::from_value(v)
                        .context("conta: resposta inesperada do Google")?;
                    if !t.scope.split(' ').any(|s| s == SCOPE) {
                        bail!("conta: faltou liberar o Google Drive");
                    }
                    let access = Access::new(&t);
                    let refresh = t
                        .refresh_token
                        .context("conta: resposta inesperada do Google")?;
                    return Ok((refresh, access));
                }
                Err(e) if e == "authorization_pending" => {}
                Err(e) if e == "slow_down" => wait += Duration::from_secs(5),
                Err(e) if e == "access_denied" => bail!("conta: o acesso foi recusado"),
                Err(e) if e == "expired_token" => break,
                Err(e) => bail!("conta: o Google recusou o login ({e})"),
            }
        }
        bail!("conta: o código venceu")
    }

    pub(crate) async fn refresh(&self, refresh_token: &str) -> anyhow::Result<Access> {
        let answer = self
            .form(
                "/token",
                &[
                    ("client_id", &self.id),
                    ("client_secret", &self.secret),
                    ("refresh_token", refresh_token),
                    ("grant_type", "refresh_token"),
                ],
            )
            .await?;
        match answer {
            Ok(v) => Ok(Access::new(
                &serde_json::from_value(v).context("conta: resposta inesperada do Google")?,
            )),
            Err(e) if e == "invalid_grant" => Err(SignedOut.into()),
            Err(e) => bail!("conta: o Google recusou o acesso ({e})"),
        }
    }

    async fn drive(
        &self,
        access: &Access,
        method: reqwest::Method,
        path: &str,
        body: Option<Vec<u8>>,
    ) -> anyhow::Result<Vec<u8>> {
        let mut req = self
            .http
            .request(method, format!("{}{path}", self.api))
            .bearer_auth(&access.token);
        if let Some(body) = body {
            req = req.header("content-type", "application/json").body(body);
        }
        let mut r = req.send().await.map_err(net)?;
        let status = r.status();
        let mut out = Vec::new();
        while let Some(chunk) = r.chunk().await.map_err(net)? {
            if out.len() + chunk.len() > MAX_FILE {
                bail!("conta: o arquivo na nuvem passou do tamanho esperado");
            }
            out.extend_from_slice(&chunk);
        }
        if !status.is_success() {
            let v: Value = serde_json::from_slice(&out).unwrap_or_default();
            let reason = v["error"]["errors"][0]["reason"]
                .as_str()
                .unwrap_or("sem detalhe");
            bail!(
                "conta: o Google Drive respondeu HTTP {} ({reason})",
                status.as_u16()
            );
        }
        Ok(out)
    }

    pub(crate) async fn find(&self, access: &Access) -> anyhow::Result<CloudFile> {
        // O mais antigo, se dois aparelhos criaram ao mesmo tempo.
        let path = format!(
            "/drive/v3/files?spaces=drive&orderBy=createdTime&pageSize=1\
             &fields=files(id,md5Checksum)&q=name%3D%27{FILE_NAME}%27%20and%20trashed%3Dfalse"
        );
        let bytes = self
            .drive(access, reqwest::Method::GET, &path, None)
            .await?;
        let v: Value =
            serde_json::from_slice(&bytes).context("conta: resposta inesperada do Google")?;
        let file = &v["files"][0];
        let text = |v: &Value| v.as_str().map(str::to_owned);
        Ok(CloudFile {
            id: text(&file["id"]),
            mark: text(&file["md5Checksum"]),
        })
    }

    /// `None` quando ainda não há nada guardado.
    pub(crate) async fn read(
        &self,
        access: &Access,
        file: &CloudFile,
    ) -> anyhow::Result<Option<Value>> {
        let Some(id) = &file.id else { return Ok(None) };
        let path = format!("/drive/v3/files/{id}?alt=media");
        let bytes = self
            .drive(access, reqwest::Method::GET, &path, None)
            .await?;
        if bytes.is_empty() {
            return Ok(None); // criado, mas a gravação não chegou
        }
        serde_json::from_slice(&bytes)
            .map(Some)
            .context("conta: o arquivo na nuvem está ilegível")
    }

    pub(crate) async fn write(
        &self,
        access: &Access,
        file: &CloudFile,
        doc: &Value,
    ) -> anyhow::Result<()> {
        let id = match &file.id {
            Some(id) => id.clone(),
            None => {
                let meta = json!({
                    "name": FILE_NAME,
                    "mimeType": "application/json",
                    "description": "Guarda os dados do VoltzCine entre os seus aparelhos. \
                        Não compartilhe: os endereços dos addons podem ter chaves suas.",
                });
                let body = Some(serde_json::to_vec(&meta)?);
                let made = self
                    .drive(
                        access,
                        reqwest::Method::POST,
                        "/drive/v3/files?fields=id",
                        body,
                    )
                    .await?;
                let v: Value = serde_json::from_slice(&made)?;
                v["id"]
                    .as_str()
                    .context("conta: resposta inesperada do Google")?
                    .to_owned()
            }
        };
        let path = format!("/upload/drive/v3/files/{id}?uploadType=media&fields=id");
        self.drive(
            access,
            reqwest::Method::PATCH,
            &path,
            Some(serde_json::to_vec(doc)?),
        )
        .await?;
        Ok(())
    }
}

/// Falha de rede com a causa e sem o endereço.
fn net(e: reqwest::Error) -> anyhow::Error {
    let e = e.without_url();
    let mut msg = format!("falha de rede: {e}");
    let mut src = std::error::Error::source(&e);
    while let Some(s) = src {
        msg.push_str(&format!(": {s}"));
        src = s.source();
    }
    anyhow::anyhow!(msg)
}
