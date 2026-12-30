# Vendored tinyasr

Unmodified `Cargo.toml`, `LICENSE`, and `src/` of <https://github.com/dkaraush/tinyasr> at revision
`c2e03f26442ab2e4b9e14c3919a85eede2f86d84` (2026-12-29), licensed under the Apache License 2.0.

It is copied here because the only version on crates.io, 0.1.0, is licensed under GPL-3.0-or-later.
The project changed to Apache 2.0 later, in `ded454fb88`. The repository also holds about 2 GB of
models, which a Cargo git dependency would probably download.

Replace this copy with the crate once a version newer than 0.1.0 is published. First check that the
`license` in the package's own `Cargo.toml` is Apache-2.0.

Each version reads particular model files. When changing it, check the model revision in
`Sources/Purrr/SpeechModelStore.swift` and run `LocalSpeechEvaluationTests`.
