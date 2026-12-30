# Third-Party Notices

## tinyasr

Purrr links an unmodified copy of the tinyasr source from
<https://github.com/dkaraush/tinyasr>, kept in `Rust/Vendor/tinyasr`.

Revision: `c2e03f26442ab2e4b9e14c3919a85eede2f86d84`.

tinyasr and its speech models are licensed under the Apache License 2.0. The
license text is in `Rust/Vendor/tinyasr/LICENSE`. The models
are downloaded by the user and are not part of Purrr. According to tinyasr,
they were trained primarily on YODAS v3 (ESPnet, CC BY 3.0), and voice activity
detection uses Silero VAD (MIT, <https://github.com/snakers4/silero-vad>).

## Koe

Purrr links a pinned revision of the `koe-asr` crate from
<https://github.com/missuo/koe>.

Pinned revision: `aedc9747564dc5ec5a0203827edb4d6d67909bc0`.

The license below covers Koe source code, not authorization to use any remote
speech service.

This notice is not a complete license bundle for a distributed executable.
The Rust bridge also links transitive Cargo dependencies and native code such
as Opus. Before distributing binaries, collect their applicable license texts,
copyright notices, and any required notices from the exact locked dependency
graph. See the [binary release checklist](docs/releasing.md).

MIT License

Copyright (c) 2026 Vincent Yang

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
