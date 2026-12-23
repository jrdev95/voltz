# Cópia do media_kit_video 2.0.1

Igual ao pacote do pub.dev, sem `example` e `test`. Só a pasta `linux` muda:

- Vem de https://github.com/media-kit/media-kit/pull/1466 (commit 5c533691):
  desenha o vídeo pela placa de vídeo no Flutter 3.38 em diante. A 2.0.1 cai
  no processador ("S/W rendering" no log).
- Em `video_output.cc`, ao fechar o vídeo no modo por processador, os quadros
  ainda na fila são cancelados. Antes rodavam depois de a memória ser liberada.
- Em `video_output.cc`, `has_render_node`: sem placa em `/dev/dri` (como no
  WSL), a tela do Wayland não vai para o mpv. A libva 2.20 fechava o app ao
  tentar usá-la.

Quando sair uma versão oficial com o PR, confira se os outros dois itens ainda fazem falta,
apague esta pasta e o
`dependency_overrides` em `app/pubspec.yaml`.
