<p align="center">
  <img src="Assets/PurrrAppIcon.png" alt="Purrr app icon" width="96" height="96">
</p>

# Purrr

Purrr is an experimental macOS menu bar app for dictating and translating speech into the app you are using. Start and stop recording with a keyboard shortcut, then have the result pasted into the original text field.

Dictate returns the recognized text, with optional LLM cleanup. Translate converts it to English or Simplified Chinese using your own OpenAI-compatible API key. Audio and transcript history are kept on your Mac for 24 hours, with copy, retry, and delete actions.

Purrr is available as source code only. Build it locally using the instructions below.

## Requirements

- macOS 14 or later
- Apple Silicon Mac
- Swift 6.2 or later
- Rust 1.85 or later

## Build and Run

Clone the repository and install the Apple Silicon Rust target if necessary:

```bash
git clone https://github.com/kaiix/purrr.git
cd purrr
rustup target add aarch64-apple-darwin
```

Use an Xcode toolchain that provides Swift 6.2 or later. Rust is installed separately through [rustup](https://rustup.rs/).

Build and launch the app:

```bash
Scripts/compile_and_run.sh
```

The script creates and launches `build/Purrr.app`. It uses an Apple Development signing identity when available, otherwise ad-hoc signing. Rebuilding with a different signing identity may require granting macOS permissions again. See [CONTRIBUTING.md](CONTRIBUTING.md) for signing overrides and development checks.

To build without launching:

```bash
Scripts/package_app.sh
```

## First Run

1. Purrr opens Settings automatically on first launch. You can reopen it from the menu bar.
2. In Settings, choose **Allow** for Microphone and approve the macOS prompt.
3. Grant Accessibility permission for automatic text insertion and global shortcuts.
4. To use text cleanup or translation, turn on **Polish and translate with an LLM** in the **LLM** tab, enter an OpenAI-compatible Base URL and API key, and choose or type a model. For Translate, choose English or Simplified Chinese under **Translate into** in the **General** tab. You can edit the Dictate and Translate prompts in the **Prompts** tab.
5. To recognize speech on your Mac instead of through Doubao IME, choose **On this Mac** under **Speech Recognition** in Settings and download its model. It supports Chinese, English, and a mix of the two.
6. Press `Option-Space` to start Dictate and press it again to finish, or hold `Fn` while you speak.
7. Press `Option-Shift-Space` to start Translate and press it again to finish.
8. To copy a recent result again, choose it under **History** in the menu bar menu. A failed one opens in the History window, where you can retry it.

Both shortcuts are customizable in Settings, and each mode can have up to three. A key can be a combination, a function key, or a single modifier such as Right Option, and each one is set either to press to start and finish, or to hold while you speak. Press `Escape` to cancel recording. Recordings are limited to nine minutes.

Purrr records from the system default microphone. To use a different one without changing macOS, choose it under **Audio** in Settings.

LLM processing is off by default. With it off, Dictate returns the original transcript and Translate is unavailable.

## Limitations and Privacy

By default, speech recognition requires an internet connection: microphone audio is sent to Doubao IME through an unofficial integration ported from [Koe](https://github.com/missuo/koe). This is not the public Volcengine ASR API, and service changes may break recognition. Optional on-device recognition uses [tinyasr](https://github.com/dkaraush/tinyasr) and works offline after a 39 MB download.

When LLM processing is used, transcripts are sent to your configured API provider. Use vocabulary enables semantic spelling guidance from saved words in the same processing request, plus learning from bounded edit snippets. It does not update Doubao IME's lexicon. Two more settings are on by default: Use on-screen context sends terms from the active window that resemble what you said, and Fit text into what’s already there sends up to 300 characters around the cursor. Both can be turned off. The API key is stored in macOS Keychain. Local history expires after 24 hours; saved words remain until deleted. See [PRIVACY.md](PRIVACY.md) for storage locations, remote processing, and deletion details.

Purrr is not affiliated with Doubao or ByteDance. Its source license does not grant permission to use their services or guarantee provider-side data retention. Review provider terms and policies before use, and do not record sensitive material.

## License

Purrr is licensed under the [MIT License](LICENSE). Third-party dependencies retain their own licenses; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Project Documentation

- [Product requirements](docs/requirements.md)
- [Privacy and data flow](PRIVACY.md)
- [Contributing](CONTRIBUTING.md)
- [Third-party notices](THIRD_PARTY_NOTICES.md)
- [Binary release checklist](docs/releasing.md)
