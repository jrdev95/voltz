# librqbit 9.1.0, com mudanças do Voltz

Cópia da biblioteca [librqbit](https://github.com/ikatson/rqbit), de Igor Katson,
sob a licença Apache 2.0 (arquivo `LICENSE`). O Voltz mudou:

- `src/torrent_state/streaming.rs`: buffer antecipado proporcional ao arquivo;
- `src/piece_tracker.rs`: peça mais rara primeiro e peça urgente do player;
- `src/torrent_state/live/mod.rs`: nota por par e troca dos parados;
- `src/session.rs` e `Cargo.toml`: certificados HTTPS no Android.

As mudanças estão marcadas com "TrackerBoost" (o nome antigo do Voltz) no código.
A interface web e os exemplos foram retirados: o Voltz não usa.
