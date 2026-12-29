//! Legendas que não estão dentro do vídeo: as soltas no torrent e as dos addons.

use std::time::Duration;

use super::player::ready_video;
use crate::state::{addon_client, engine, installed_addons, on_runtime};

/// Uma legenda encontrada. `load_subtitle` traz o texto dela.
pub struct SubtitleItem {
    /// Código de idioma (`pob`, `por`, `eng`...). Vazio = não dá para saber.
    pub lang: String,
    /// De onde veio: nome do addon, ou o do arquivo no torrent.
    pub source: String,
    /// Só nas dos addons. Pode ter chave pessoal: não mostrar na tela.
    pub url: Option<String>,
    /// Só nas do torrent.
    pub file_idx: Option<u32>,
}

/// Procura legendas para o vídeo que está tocando. `hash` é o da reprodução
/// (`None` num link direto). As do torrent vêm primeiro: foram feitas para ele.
pub async fn find_subtitles(
    kind: String,
    id: String,
    hash: Option<String>,
) -> anyhow::Result<Vec<SubtitleItem>> {
    on_runtime(async move {
        let mut found = Vec::new();
        let video = hash.as_deref().and_then(ready_video);
        if let Some((info, video)) = &video {
            for (i, name) in engine().await?.subtitle_files(info, video.file_idx) {
                let file = name.rsplit(['/', '\\']).next().unwrap_or(&name).to_owned();
                found.push(SubtitleItem {
                    lang: lang_of(&file).unwrap_or_default().to_owned(),
                    source: file,
                    url: None,
                    file_idx: u32::try_from(i).ok(),
                });
            }
        }
        // O código, o tamanho e o nome ajudam o addon a achar a feita para este
        // arquivo. Os três na ordem do Stremio, que é a que os addons conhecem.
        let code = match &video {
            Some((info, v)) => {
                let wait = Duration::from_secs(5);
                engine().await?.video_hash(info, v.file_idx, wait).await
            }
            None => None,
        };
        let size = video.as_ref().map(|(_, v)| v.file_len.to_string());
        let mut extra = Vec::new();
        if let Some(code) = &code {
            extra.push(("videoHash", code.as_str()));
        }
        if let (Some((_, v)), Some(size)) = (&video, &size) {
            let name = v.file_name.rsplit(['/', '\\']).next();
            extra.push(("videoSize", size.as_str()));
            extra.push(("filename", name.unwrap_or(&v.file_name)));
        }
        let addons = installed_addons().await?;
        let client = addon_client()?;
        for (addon, list) in client.subtitles_from_all(&addons, &kind, &id, &extra).await {
            found.extend(list.into_iter().map(|s| SubtitleItem {
                lang: s.lang,
                source: addon.manifest.name.clone(),
                url: Some(s.url),
                file_idx: None,
            }));
        }
        Ok(found)
    })
    .await
}

/// O texto de uma legenda, já em UTF-8.
pub async fn load_subtitle(
    url: Option<String>,
    hash: Option<String>,
    file_idx: Option<u32>,
) -> anyhow::Result<String> {
    on_runtime(async move {
        let bytes = match (url, file_idx) {
            (Some(url), _) => addon_client()?.subtitle_file(&url).await?,
            (None, Some(file)) => {
                let (info, video) = hash
                    .as_deref()
                    .and_then(ready_video)
                    .ok_or_else(|| anyhow::anyhow!("o torrent já foi fechado"))?;
                engine()
                    .await?
                    .read_subtitle(
                        &info,
                        video.file_idx,
                        file as usize,
                        Duration::from_secs(40),
                    )
                    .await?
            }
            _ => anyhow::bail!("legenda sem endereço"),
        };
        let text = decode(&bytes);
        if !looks_like_subtitle(&text) {
            anyhow::bail!("o arquivo recebido não é uma legenda");
        }
        Ok(text)
    })
    .await
}

/// Legendas antigas em português costumam vir em Windows-1252, e abertas como
/// UTF-8 trocariam os acentos por símbolos.
fn decode(bytes: &[u8]) -> String {
    // Marca no começo do arquivo: UTF-8 ou UTF-16.
    if let Some((encoding, skip)) = encoding_rs::Encoding::for_bom(bytes) {
        return encoding.decode(&bytes[skip..]).0.into_owned();
    }
    match std::str::from_utf8(bytes) {
        Ok(text) => text.to_owned(),
        Err(_) => encoding_rs::WINDOWS_1252.decode(bytes).0.into_owned(),
    }
}

/// Uma página de erro ou um arquivo compactado não podem virar legenda.
fn looks_like_subtitle(text: &str) -> bool {
    text.contains("-->") || text.contains("Dialogue:")
}

/// Idioma pelo nome do arquivo: "Filme.pt-BR.srt", "2_English.srt".
fn lang_of(file: &str) -> Option<&'static str> {
    let name = file.to_lowercase();
    let stem = name.rsplit_once('.').map_or(name.as_str(), |(s, _)| s);
    for (mark, lang) in [
        ("pt-br", "pob"),
        ("pt_br", "pob"),
        ("ptbr", "pob"),
        ("brazil", "pob"),
        ("brasil", "pob"),
        ("portugu", "por"),
        ("english", "eng"),
        ("spanish", "spa"),
        ("español", "spa"),
    ] {
        if stem.contains(mark) {
            return Some(lang);
        }
    }
    // Siglas curtas só no fim do nome: no meio, "por" e "es" são palavras.
    match stem
        .rsplit(|c: char| !c.is_alphanumeric())
        .find(|w| !matches!(*w, "" | "forced" | "sdh" | "cc" | "full" | "default"))?
    {
        "pob" | "br" => Some("pob"),
        "por" | "pt" => Some("por"),
        "eng" | "en" => Some("eng"),
        "spa" | "es" => Some("spa"),
        "fre" | "fra" | "fr" => Some("fre"),
        "ita" | "it" => Some("ita"),
        "ger" | "deu" | "de" => Some("ger"),
        "jpn" | "ja" => Some("jpn"),
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn idioma_pelo_nome() {
        assert_eq!(lang_of("Filme.2024.pt-BR.srt"), Some("pob"));
        assert_eq!(lang_of("5_Portuguese.srt"), Some("por"));
        assert_eq!(lang_of("Filme.por.forced.srt"), Some("por"));
        assert_eq!(lang_of("Feito.por.Alguem.srt"), None);
        assert_eq!(lang_of("2_English.srt"), Some("eng"));
        assert_eq!(lang_of("Filme.srt"), None);
    }

    #[test]
    fn acentos_em_qualquer_codificacao() {
        assert_eq!(decode("não é".as_bytes()), "não é");
        assert_eq!(decode(b"n\xe3o \xe9"), "não é");
        assert_eq!(decode(b"\xef\xbb\xbfsim"), "sim");
        assert_eq!(decode(b"\xff\xfen\x00\xe3\x00o\x00"), "não");
    }

    #[test]
    fn so_aceita_legenda() {
        assert!(looks_like_subtitle(
            "1\n00:00:01,000 --> 00:00:02,000\nOi\n"
        ));
        assert!(!looks_like_subtitle("<html>404</html>"));
    }
}
