# Binary Release Checklist

Purrr currently distributes source only. This checklist applies before publishing a supported, downloadable macOS app; see [README.md](../README.md) for the current build instructions and prototype limitations.

## Before Publishing an App

- [ ] Collect and package applicable license texts, copyright notices, and required notices for the exact linked dependencies, including tinyasr (Apache License 2.0) and the code ported from Koe (MIT). Include Purrr's MIT license and verify the completed third-party notice bundle.
- [ ] Review current dependency advisories and the Doubao IME integration. Address or document unresolved risks, and assess remote-service terms and authorization separately from source-code licensing.
- [ ] Check the license that each linked package declares itself, not the one its repository shows today. None may be under the GPL, AGPL, or LGPL without a decision, because Purrr is MIT.
- [ ] Check [crates.io](https://crates.io/crates/tinyasr/versions) for a tinyasr version newer than 0.1.0. If there is one under Apache-2.0, it can replace the copy in `Rust/Vendor/tinyasr`; see its `VENDORED.md`.
- [ ] Sign with a Developer ID Application identity, enable the required hardened runtime, notarize, and staple the release. Development and ad-hoc signatures are not release signatures.
- [ ] Scan the final executable, resources, and distribution archive for credentials and local build paths. A clean Git history does not establish that build artifacts are clean.
- [ ] Test on a fresh Apple Silicon Mac or account without developer state, including the minimum supported macOS version: first-run permissions, shortcut conflicts, Dictate with LLM off/on, Translate, cancellation, focus changes, provider failure, retry, clipboard fallback, and history expiry after relaunch.
- [ ] Publish installation, update, uninstall, and known-limitation instructions. Never ask users to disable Gatekeeper globally.

## Known Dependency and Build Risks

- Rust binaries may embed source-location strings from Cargo caches and build directories. Apply path remapping and scan the final distribution artifact before binary publication.

See [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md) for the retained Koe license notice. It is not yet a complete binary dependency notice bundle.
