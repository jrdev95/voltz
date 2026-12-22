//! Catálogos, busca, página do título e streams, vistos pelo Dart.

use std::collections::HashMap;
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

use futures_util::future::join_all;
use serde_json::Value;
use tokio::sync::Semaphore;
use trackerboost_addons::{Addon, AddonError, Meta, MetaPreview, Stream};

use crate::state::{addon_client, installed_addons, on_runtime};

/// Máximo de fileiras na tela inicial.
const MAX_HOME_ROWS: usize = 8;
/// Pedidos de catálogo simultâneos. Addons como o TMDB montam cada catálogo
/// consultando item por item; muitos pedidos juntos deixam o servidor lento
/// e todos estouram o tempo.
const MAX_CONCURRENT_CATALOGS: usize = 3;
/// Catálogos com resultado ficam guardados por este tempo.
const CACHE_TTL: Duration = Duration::from_secs(10 * 60);
/// Páginas de título ficam guardadas por este tempo.
const META_TTL: Duration = Duration::from_secs(30 * 60);

#[derive(Clone)]
pub struct MetaItem {
    pub id: String,
    pub kind: String,
    pub name: String,
    pub poster: Option<String>,
    /// "poster" (vertical), "landscape" ou "square".
    pub poster_shape: Option<String>,
    /// Imagem de fundo e sinopse, quando o catálogo já traz (banner da tela inicial).
    pub background: Option<String>,
    pub description: Option<String>,
    pub release_info: Option<String>,
    pub imdb_rating: Option<String>,
}

#[derive(Clone)]
pub struct CatalogRow {
    pub addon_id: String,
    pub addon_name: String,
    pub kind: String,
    pub catalog_id: String,
    pub title: String,
    pub items: Vec<MetaItem>,
    /// Se o addon falhou, a fileira vem vazia com o motivo.
    pub error: Option<String>,
}

#[derive(Clone)]
pub struct Episode {
    pub id: String,
    pub title: Option<String>,
    /// Sinopse do episódio.
    pub overview: Option<String>,
    pub season: Option<u32>,
    pub episode: Option<u32>,
    pub released: Option<String>,
    pub thumbnail: Option<String>,
}

#[derive(Clone)]
pub struct MetaDetail {
    pub id: String,
    pub kind: String,
    pub name: String,
    pub poster: Option<String>,
    pub background: Option<String>,
    pub logo: Option<String>,
    pub description: Option<String>,
    pub release_info: Option<String>,
    pub imdb_rating: Option<String>,
    pub runtime: Option<String>,
    pub genres: Vec<String>,
    /// Elenco principal (nomes), na ordem do addon.
    pub cast: Vec<String>,
    pub director: Vec<String>,
    /// Id do trailer no YouTube, se o addon informar.
    pub trailer_yt_id: Option<String>,
    /// Episódios (séries), ordenados por temporada e número.
    pub videos: Vec<Episode>,
}

pub struct StreamItem {
    pub name: Option<String>,
    /// Descrição do stream (qualidade, tamanho, seeders...), várias linhas.
    pub description: Option<String>,
    pub info_hash: Option<String>,
    pub file_idx: Option<u32>,
    /// `tracker:...`/`dht:...` do addon, para o player montar o magnet.
    pub sources: Vec<String>,
    pub url: Option<String>,
    pub is_torrent: bool,
    /// `behaviorHints.bingeGroup`: o addon dá o mesmo valor a streams do mesmo
    /// lançamento (qualidade, idioma, grupo) em episódios diferentes. Serve para
    /// o próximo episódio continuar com a mesma fonte.
    pub binge_group: Option<String>,
}

pub struct StreamGroup {
    pub addon_id: String,
    pub addon_name: String,
    pub streams: Vec<StreamItem>,
    pub error: Option<String>,
}

fn kind_label(kind: &str) -> String {
    match kind {
        "movie" => "Filmes".into(),
        "series" => "Séries".into(),
        "tv" => "TV".into(),
        "channel" => "Canais".into(),
        other => other.into(),
    }
}

/// Texto de um campo extra (string ou número) do JSON do addon.
fn text(extra: &serde_json::Map<String, Value>, key: &str) -> Option<String> {
    match extra.get(key)? {
        Value::String(s) if !s.trim().is_empty() => Some(s.clone()),
        Value::Number(n) => Some(n.to_string()),
        _ => None,
    }
}

fn item(m: MetaPreview) -> MetaItem {
    MetaItem {
        background: text(&m.extra, "background"),
        description: text(&m.extra, "description"),
        release_info: text(&m.extra, "releaseInfo"),
        imdb_rating: text(&m.extra, "imdbRating"),
        id: m.id,
        kind: m.kind,
        name: m.name,
        poster: m.poster,
        poster_shape: m.poster_shape,
    }
}

fn error_text(e: &AddonError) -> String {
    e.to_string()
}

fn catalog_slots() -> &'static Semaphore {
    static SLOTS: OnceLock<Semaphore> = OnceLock::new();
    SLOTS.get_or_init(|| Semaphore::new(MAX_CONCURRENT_CATALOGS))
}

type Cache = Mutex<HashMap<String, (Instant, CatalogRow)>>;

fn cache() -> &'static Cache {
    static CACHE: OnceLock<Cache> = OnceLock::new();
    CACHE.get_or_init(|| Mutex::new(HashMap::new()))
}

/// Consulta um catálogo, com cache (só resultados não vazios) e no máximo
/// [`MAX_CONCURRENT_CATALOGS`] pedidos ao mesmo tempo.
async fn row(
    addon: Addon,
    kind: String,
    catalog_id: String,
    name: String,
    extra: Vec<(String, String)>,
) -> CatalogRow {
    row_cached(addon, kind, catalog_id, name, extra, false).await
}

async fn row_cached(
    addon: Addon,
    kind: String,
    catalog_id: String,
    name: String,
    extra: Vec<(String, String)>,
    refresh: bool,
) -> CatalogRow {
    let key = format!("{}|{kind}|{catalog_id}|{extra:?}", addon.manifest.id);
    if !refresh {
        if let Some((at, cached)) = cache().lock().unwrap().get(&key) {
            if at.elapsed() < CACHE_TTL {
                return cached.clone();
            }
        }
    }
    let _slot = catalog_slots().acquire().await;
    let result = fetch_row(addon, kind, catalog_id, name, extra).await;
    if result.error.is_none() && !result.items.is_empty() {
        cache()
            .lock()
            .unwrap()
            .insert(key, (Instant::now(), result.clone()));
    }
    result
}

/// Consulta um catálogo e transforma em fileira (erro vira fileira vazia com motivo).
async fn fetch_row(
    addon: Addon,
    kind: String,
    catalog_id: String,
    name: String,
    extra: Vec<(String, String)>,
) -> CatalogRow {
    let client = match addon_client() {
        Ok(c) => c,
        Err(e) => {
            return CatalogRow {
                addon_id: addon.manifest.id.clone(),
                addon_name: addon.manifest.name.clone(),
                title: format!("{name} · {}", kind_label(&kind)),
                kind,
                catalog_id,
                items: vec![],
                error: Some(e.to_string()),
            }
        }
    };
    let extra_ref: Vec<(&str, &str)> = extra
        .iter()
        .map(|(k, v)| (k.as_str(), v.as_str()))
        .collect();
    let result = client.catalog(&addon, &kind, &catalog_id, &extra_ref).await;
    let (items, error) = match result {
        Ok(list) => (list.into_iter().map(item).collect(), None),
        Err(e) => (vec![], Some(error_text(&e))),
    };
    CatalogRow {
        addon_id: addon.manifest.id.clone(),
        addon_name: addon.manifest.name.clone(),
        title: format!("{name} · {}", kind_label(&kind)),
        kind,
        catalog_id,
        items,
        error,
    }
}

/// Uma fileira da tela inicial, ainda sem os itens.
pub struct CatalogRef {
    pub addon_id: String,
    pub addon_name: String,
    pub kind: String,
    pub catalog_id: String,
    pub title: String,
}

/// Fileiras da tela inicial: catálogos que não exigem argumento, de todos os
/// addons, na ordem de instalação. Não acessa a rede: cada fileira é
/// carregada depois com [`catalog_row`], e aparece assim que chega.
pub async fn home_catalogs() -> anyhow::Result<Vec<CatalogRef>> {
    on_runtime(async {
        let mut refs = Vec::new();
        'addons: for addon in installed_addons().await? {
            for c in &addon.manifest.catalogs {
                if c.extra.iter().any(|e| e.is_required) {
                    continue;
                }
                let name = c.name.clone().unwrap_or_else(|| c.id.clone());
                refs.push(CatalogRef {
                    addon_id: addon.manifest.id.clone(),
                    addon_name: addon.manifest.name.clone(),
                    title: format!("{name} · {}", kind_label(&c.kind)),
                    kind: c.kind.clone(),
                    catalog_id: c.id.clone(),
                });
                if refs.len() == MAX_HOME_ROWS {
                    break 'addons;
                }
            }
        }
        Ok(refs)
    })
    .await
}

/// Itens de uma fileira. `refresh` ignora o cache (botão recarregar).
pub async fn catalog_row(
    addon_id: String,
    kind: String,
    catalog_id: String,
    refresh: bool,
) -> anyhow::Result<CatalogRow> {
    on_runtime(async move {
        let addon = installed_addons()
            .await?
            .into_iter()
            .find(|a| a.manifest.id == addon_id)
            .ok_or_else(|| anyhow::anyhow!("addon não está mais instalado"))?;
        let name = addon
            .manifest
            .catalogs
            .iter()
            .find(|c| c.kind == kind && c.id == catalog_id)
            .and_then(|c| c.name.clone())
            .unwrap_or_else(|| catalog_id.clone());
        Ok(row_cached(addon, kind, catalog_id, name, vec![], refresh).await)
    })
    .await
}

/// Busca: uma fileira por tipo (Filmes, Séries...). Para cada tipo, os
/// addons são consultados na ordem de instalação e vale o primeiro que achar
/// algo; assim o mesmo título não aparece repetido vindo de dois addons.
/// Os tipos são buscados em paralelo.
pub async fn search(query: String) -> anyhow::Result<Vec<CatalogRow>> {
    on_runtime(async move {
        let query = query.trim().to_owned();
        if query.is_empty() {
            return Ok(vec![]);
        }
        // tipo -> catálogos de busca, na ordem de instalação dos addons
        let mut by_kind: Vec<(String, Vec<(Addon, String)>)> = Vec::new();
        for addon in installed_addons().await? {
            for c in &addon.manifest.catalogs {
                // Um catálogo de busca não pode exigir outro argumento além de `search`.
                if !c.supports_search()
                    || c.extra.iter().any(|e| e.is_required && e.name != "search")
                {
                    continue;
                }
                match by_kind.iter_mut().find(|(k, _)| *k == c.kind) {
                    Some((_, list)) => list.push((addon.clone(), c.id.clone())),
                    None => by_kind.push((c.kind.clone(), vec![(addon.clone(), c.id.clone())])),
                }
            }
        }
        let jobs = by_kind.into_iter().map(|(kind, candidates)| {
            let query = query.clone();
            async move {
                let mut last: Option<CatalogRow> = None;
                for (addon, catalog_id) in candidates {
                    let r = row(
                        addon,
                        kind.clone(),
                        catalog_id,
                        "Resultados".into(),
                        vec![("search".into(), query.clone())],
                    )
                    .await;
                    if !r.items.is_empty() {
                        return Some(r);
                    }
                    // Guarda um erro para mostrar só se nenhum addon responder.
                    if r.error.is_some() || last.is_none() {
                        last = Some(r);
                    }
                }
                last.filter(|r| r.error.is_some())
            }
        });
        Ok(join_all(jobs).await.into_iter().flatten().collect())
    })
    .await
}

fn extra_str(meta: &Meta, key: &str) -> Option<String> {
    text(&meta.extra, key)
}

fn extra_list(meta: &Meta, key: &str) -> Vec<String> {
    match meta.extra.get(key) {
        Some(Value::Array(items)) => items
            .iter()
            .filter_map(|v| v.as_str().map(str::to_owned))
            .collect(),
        _ => vec![],
    }
}

/// Primeiro trailer do YouTube: `trailerStreams: [{ytId}]` (atual) ou
/// `trailers: [{source}]` (formato antigo do Cinemeta).
fn trailer_id(meta: &Meta) -> Option<String> {
    let from = |key: &str, field: &str| -> Option<String> {
        meta.extra.get(key)?.as_array()?.iter().find_map(|t| {
            t.get(field)
                .and_then(Value::as_str)
                .filter(|s| !s.is_empty())
                .map(str::to_owned)
        })
    };
    from("trailerStreams", "ytId").or_else(|| from("trailers", "source"))
}

fn detail(meta: Meta) -> MetaDetail {
    let mut videos: Vec<Episode> = meta
        .videos
        .iter()
        .map(|v| Episode {
            id: v.id.clone(),
            // Cinemeta usa `title`; o addon TMDB usa `name`.
            title: v.title.clone().or_else(|| text(&v.extra, "name")),
            overview: text(&v.extra, "overview").or_else(|| text(&v.extra, "description")),
            season: v.season,
            episode: v.episode,
            released: v.released.clone(),
            thumbnail: v.thumbnail.clone(),
        })
        .collect();
    videos.sort_by_key(|e| (e.season.unwrap_or(0), e.episode.unwrap_or(0)));
    MetaDetail {
        imdb_rating: extra_str(&meta, "imdbRating"),
        runtime: extra_str(&meta, "runtime"),
        genres: extra_list(&meta, "genres"),
        cast: extra_list(&meta, "cast"),
        director: extra_list(&meta, "director"),
        trailer_yt_id: trailer_id(&meta),
        id: meta.id,
        kind: meta.kind,
        name: meta.name,
        poster: meta.poster,
        background: meta.background,
        logo: meta.logo,
        description: meta.description,
        release_info: meta.release_info,
        videos,
    }
}

/// Uma busca de página de título, compartilhada: se a pré-busca (mouse em
/// cima da capa) e o clique pedirem o mesmo título, a rede é consultada uma vez.
type MetaCell = std::sync::Arc<tokio::sync::OnceCell<Result<(Instant, MetaDetail), String>>>;

fn meta_cells() -> &'static Mutex<HashMap<String, MetaCell>> {
    static CELLS: OnceLock<Mutex<HashMap<String, MetaCell>>> = OnceLock::new();
    CELLS.get_or_init(|| Mutex::new(HashMap::new()))
}

/// Busca de verdade: o primeiro addon (na ordem de instalação) que declara
/// `meta` para esse tipo e id; se ele falhar, tenta o próximo.
async fn fetch_meta(kind: &str, id: &str) -> Result<MetaDetail, String> {
    let client = addon_client().map_err(|e| e.to_string())?;
    let addons = installed_addons().await.map_err(|e| e.to_string())?;
    let mut last_error = None;
    for addon in addons {
        if !addon.manifest.supports("meta", kind, id) {
            continue;
        }
        match client.meta(&addon, kind, id).await {
            Ok(m) => return Ok(detail(m)),
            Err(e) => last_error = Some(format!("{}: {e}", addon.manifest.name)),
        }
    }
    Err(last_error
        .unwrap_or_else(|| "nenhum addon instalado fornece informações para este título".into()))
}

/// Com cache de [`META_TTL`] e pedidos iguais simultâneos unificados.
/// Erros não ficam guardados: a próxima chamada tenta de novo.
async fn cached_meta(kind: String, id: String) -> Result<MetaDetail, String> {
    let key = format!("{kind}|{id}");
    let cell = {
        let mut cells = meta_cells().lock().unwrap();
        let expired = cells
            .get(&key)
            .and_then(|c| c.get())
            .is_some_and(|r| r.as_ref().map_or(true, |(at, _)| at.elapsed() >= META_TTL));
        if expired {
            cells.remove(&key);
        }
        cells.entry(key.clone()).or_default().clone()
    };
    let result = cell
        .get_or_init(|| async { fetch_meta(&kind, &id).await.map(|m| (Instant::now(), m)) })
        .await
        .clone();
    if result.is_err() {
        meta_cells().lock().unwrap().remove(&key);
    }
    result.map(|(_, m)| m)
}

/// Página do título (do cache, se já foi buscada ou pré-buscada).
pub async fn meta(kind: String, id: String) -> anyhow::Result<MetaDetail> {
    on_runtime(async move { cached_meta(kind, id).await.map_err(|e| anyhow::anyhow!(e)) }).await
}

/// Começa a buscar a página do título em segundo plano e volta na hora.
/// A tela chama quando o mouse para em cima de uma capa: ao clicar, a página
/// muitas vezes já chegou.
#[flutter_rust_bridge::frb(sync)]
pub fn prefetch_meta(kind: String, id: String) {
    crate::state::runtime().spawn(async move {
        let _ = cached_meta(kind, id).await;
    });
}

fn stream_item(s: Stream) -> StreamItem {
    let description = s.description.or(s.title);
    let binge_group = s
        .extra
        .get("behaviorHints")
        .and_then(|h| h.get("bingeGroup"))
        .and_then(|g| g.as_str())
        .map(str::to_owned);
    StreamItem {
        binge_group,
        is_torrent: s.info_hash.is_some(),
        name: s.name,
        description,
        info_hash: s.info_hash,
        file_idx: s.file_idx,
        sources: s.sources,
        url: s.url,
    }
}

/// Streams de todos os addons que atendem esse tipo/id, em paralelo.
/// `id` é o do filme (`tt...`) ou do episódio (`tt...:temporada:episódio`).
/// Cada addon tem seu resultado: um lento ou quebrado não afeta os outros.
pub async fn streams(kind: String, id: String) -> anyhow::Result<Vec<StreamGroup>> {
    on_runtime(async move {
        let addons = installed_addons().await?;
        let results = addon_client()?.streams_from_all(&addons, &kind, &id).await;
        Ok(results
            .into_iter()
            .map(|(addon, result)| {
                let (streams, error) = match result {
                    Ok(list) => (list.into_iter().map(stream_item).collect(), None),
                    Err(e) => (vec![], Some(error_text(&e))),
                };
                StreamGroup {
                    addon_id: addon.manifest.id.clone(),
                    addon_name: addon.manifest.name.clone(),
                    streams,
                    error,
                }
            })
            .collect())
    })
    .await
}

#[cfg(test)]
pub(crate) fn detail_for_test(meta: Meta) -> MetaDetail {
    detail(meta)
}

#[cfg(test)]
mod binge_tests {
    use super::*;

    #[test]
    fn le_binge_group_do_addon() {
        let s: Stream = serde_json::from_value(serde_json::json!({
            "name": "Torrentio 1080p",
            "infoHash": "dd8255ecdc7ca55fb0bbf81323d87062db1f6d1c",
            "behaviorHints": { "bingeGroup": "torrentio|1080p|BluDV" }
        }))
        .unwrap();
        let item = stream_item(s);
        assert_eq!(item.binge_group.as_deref(), Some("torrentio|1080p|BluDV"));
        assert!(item.is_torrent);

        let sem: Stream =
            serde_json::from_value(serde_json::json!({ "url": "https://x.example/a.mp4" }))
                .unwrap();
        assert_eq!(stream_item(sem).binge_group, None);
    }
}
