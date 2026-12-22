# Voltz Cine

App de filmes e séries para Windows, Android, Android TV e Linux. Usa addons
compatíveis com o ecossistema Stremio, reproduz torrents enquanto baixa e
acrescenta trackers públicos sempre atualizados para achar mais pares.

O app não traz conteúdo nem links: tudo vem dos addons que cada pessoa instala.
Use apenas com conteúdo que você tem direito de acessar.

## Como é organizado

| Pasta | O que tem |
|---|---|
| `app/` | Interface em Flutter |
| `bridge/` | Ponte entre o Flutter e o Rust |
| `core/` | Magnets e listas de trackers |
| `updater/` | Atualização da lista de trackers |
| `addons/` | Cliente dos addons |
| `probe/` | Medição das fontes |
| `engine/` | Motor de torrent e servidor local do vídeo |
| `net/` | Base das conexões HTTPS |
| `vendor/librqbit/` | librqbit com ajustes para streaming (Apache 2.0) |
| `installer/` | Scripts dos instaladores e lista de erros |

## Rodar

Precisa de [Flutter](https://docs.flutter.dev/get-started/install) e
[Rust](https://rustup.rs).

```
cd app
flutter run -d windows
```

Testes: `cargo test --workspace` na raiz e `flutter test` em `app/`.

Mudou algo em `bridge/src/api`? Gere a ponte de novo, dentro de `app/`:
`flutter_rust_bridge_codegen generate`.

## Gerar os instaladores

Passo a passo em [installer/LEIA-ME.md](installer/LEIA-ME.md). Os números de erro
do app estão em [installer/ERROS.md](installer/ERROS.md).
