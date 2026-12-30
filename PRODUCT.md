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

Purrr combines shortcut-first voice input, Doubao IME or on-device recognition, optional bring-your-own-key language-model processing, and local retryable history. It is a focused writing utility rather than a general assistant.

## Operating Context

- Purrr runs as a menu bar application. It appears in the Dock and App Switcher only while Settings or History is open.
- The user starts Dictate or Translate with independent global shortcuts, pressed to start and finish or held while speaking, while another application's text field is focused.
- A non-activating floating bar communicates recording and processing without showing live transcript text.
- The result is delivered back to the original destination when focus remains safe; otherwise it is copied to the clipboard.
- Audio and text history remain local for 24 hours. History distinguishes raw transcript, processed output, and confirmed submitted text, and supports copy, retry, individual deletion, and Delete All.

## Capabilities and Constraints

What Purrr does, what it leaves out, and why is in `docs/requirements.md`. The constraints that shape everything else:

- macOS 14 or later on Apple Silicon, distributed as source.
- Dictate and Translate only; no general voice assistant.
- Speech goes to an unofficial Doubao IME service by default, or stays on this Mac. Purrr never switches between them by itself.
- The language model is optional, off by default, and uses the user's own key.

## Brand Commitments

- Product name: Purrr.
- The interaction reference is Typeless: quiet, fast, shortcut-first, and visually subordinate to the user's current work.
- All product code and documentation are written in English.

## Project References

- Product requirements: `docs/requirements.md`.
- Design system: `DESIGN.md`.
- Speech-engine references: `https://github.com/cjpais/Handy` and `https://github.com/missuo/koe`.
- Design notes: `docs/design/`. Dated evaluations and investigations: `docs/research/`.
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
