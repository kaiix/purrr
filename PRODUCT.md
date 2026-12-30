# Product

## Platform

macOS

## Stack

SwiftPM-based native macOS application using Swift, SwiftUI, and AppKit. Audio capture uses native macOS APIs. Doubao IME and optional on-device recognition sit behind a narrow engine boundary. The Doubao IME protocol is implemented in Swift, ported from Koe; a small Rust static-library bridge links tinyasr.

## Users

Apple Silicon Mac users who want to dictate or translate text directly into the application they are already using.

## Product Purpose

Purrr turns a short voice session into useful text at the current typing destination. Dictate produces either raw recognition or lightly cleaned text. Translate produces a natural English or Simplified Chinese translation. Success means the interaction is faster than switching to a separate transcription tool and safe enough not to paste into the wrong application.

## Positioning

Purrr combines shortcut-first voice input, Doubao IME recognition, optional bring-your-own-key language-model processing, and local retryable history. It is a focused writing utility rather than a general assistant.

## Operating Context

- Purrr runs as a menu bar application. It appears in the Dock and App Switcher only while Settings or History is open.
- The user starts Dictate or Translate with independent global toggle shortcuts while another application's text field is focused.
- A non-activating floating bar communicates recording and processing without showing live transcript text.
- The result is delivered back to the original destination when focus remains safe; otherwise it is copied to the clipboard.
- Audio and text history remain local for 24 hours. History distinguishes raw transcript, processed output, and confirmed submitted text, and supports copy, retry, individual deletion, and Delete All.

## Capabilities and Constraints

- macOS 14 or later on Apple Silicon only.
- Source-only distribution with local builds; no Mac App Store distribution.
- Dictate and Translate only; no general voice assistant.
- Default shortcuts are `Option-Space` or holding `Fn` for Dictate, and `Option-Shift-Space` for Translate; both are customizable, and each mode accepts up to three bindings.
- Each binding is set either to toggle recording when pressed or to record while held. A binding is a combination, a function key, or a lone modifier. `Escape` cancels an active session.
- A recording may last up to nine minutes, with a visible countdown during the final minute.
- The first speech engine is the unofficial Doubao IME protocol, not the public Volcengine ASR API.
- The language model uses a user-provided key with a non-streaming OpenAI-compatible Chat Completions endpoint.
- Language-model processing is optional and defaults to off. Dictate returns raw ASR text while it is off. Translate requires it to be enabled and configured.
- Initial translation targets are English and Simplified Chinese.
- Dictate and Translate each have independently saved additional instructions and custom items. English punctuation and spacing is a Dictate-only preset; Translate starts with no built-in additional presets. They augment that mode's base prompt in one request and appear in its preview. Blank-base Dictate applies only enabled instructions and vocabulary corrections; blank-base Translate still translates into the selected language with its enabled output preferences. Existing Dictate settings remain intact when Translate instructions are introduced.
- One Use vocabulary switch controls learning and spelling guidance. New Dictate and Translate edits are reviewed by the configured LLM before clear name or fixed-term corrections are automatically added with a reversible notice. Learning compares the delivered output with a readable, confirmed Final; word joins and splits may qualify, while ordinary formatting and rephrasing do not. During Dictate or Translate processing, the full eligible saved-word list is sent as reference data in the existing LLM request, with fixed semantic correction rules. Suggestions and unchecked legacy automatic words are excluded; manually saving a legacy spelling confirms it. LLM-off Dictate remains raw. Vocabulary never alters the stored raw transcript or synchronizes with Doubao IME. Saved words persist until deleted; review evidence follows the 24-hour history lifetime. Prompt templates remain editable, with read-only vocabulary instructions and a request preview that sends nothing.
- One microphone setting applies to both modes. It follows the system default unless the user chooses a device, and choosing one never changes the system setting.
- Uncertain vocabulary edits remain possible-word suggestions requiring explicit confirmation. Newly reviewed candidates show Add and Review actions; retained suggestions recover after restart without replaying notices or affecting output until accepted. Ordinary edits remain excluded.
- Speech is recognized by Doubao IME by default, or on this Mac after downloading one fixed model for Chinese and English. There is no model selection or language detection, and Purrr never switches engines by itself.

## Brand Commitments

- Product name: Purrr.
- The interaction reference is Typeless: quiet, fast, shortcut-first, and visually subordinate to the user's current work.
- All product code and documentation are written in English.

## Project References

- Product requirements: `docs/requirements.md`.
- Design system: `DESIGN.md`.
- Native application packaging: `Scripts/package_app.sh`.
- Speech-engine references: `https://github.com/cjpais/Handy` and `https://github.com/missuo/koe`.
- Submitted-text, context, and dictionary plan: `docs/design/submitted-text-context-and-dictionary.md`.
- Original app and menu bar marks: `Assets/`.

## Product Principles

- Make the common voice-to-text path immediate and unobtrusive.
- Preserve user intent; processing may clean language but must not invent content.
- Never paste into an application that did not initiate the session.
- Keep retained voice data local, visible, and automatically short-lived.
- Prefer a small working implementation with narrow replacement points over a generalized provider framework.

## Accessibility & Inclusion

- Core actions must remain keyboard accessible.
- Status cannot rely on color alone.
- Motion should respect the macOS Reduce Motion setting.
- Permission failures must identify the missing permission and provide a recovery path.
