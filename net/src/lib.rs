//! Ponto de partida de todo cliente HTTPS do Voltz.
//!
//! No Windows e no Linux vale o verificador de certificados do sistema. No
//! Android ele só funciona depois de um preparo via JNI (sem isso, a primeira
//! conexão HTTPS derruba a tarefa), então lá confiamos nas raízes da Mozilla,
//! embutidas no app.

/// Use no lugar de `reqwest::Client::builder()`.
pub fn client_builder() -> reqwest::ClientBuilder {
    let builder = reqwest::Client::builder();
    #[cfg(target_os = "android")]
    let builder = builder.tls_certs_only(mozilla_roots());
    builder
}

#[cfg(any(target_os = "android", test))]
fn mozilla_roots() -> impl Iterator<Item = reqwest::Certificate> {
    webpki_root_certs::TLS_SERVER_ROOT_CERTS
        .iter()
        .filter_map(|der| reqwest::Certificate::from_der(der).ok())
}

#[cfg(test)]
mod tests {
    use super::*;

    /// O caminho do Android, exercitado em qualquer sistema: as raízes são
    /// lidas e o cliente é montado só com elas.
    #[test]
    fn cliente_so_com_raizes_da_mozilla() {
        assert!(mozilla_roots().count() > 50);
        reqwest::Client::builder()
            .tls_certs_only(mozilla_roots())
            .build()
            .unwrap();
        client_builder().build().unwrap();
    }
}
