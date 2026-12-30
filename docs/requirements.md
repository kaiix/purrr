# Purrr v1 Requirements

Status: Initial prototype implemented; accepted follow-up plan documented

## 1. Product Summary

Purrr is a small, native macOS voice input application. It runs in the background, records speech after a global shortcut is pressed, converts the speech into text with Doubao IME, optionally processes the transcript with a user-configured OpenAI-compatible language model, and inserts the result into the previously active text field.

The first version intentionally has a small scope. It should leave clean extension points for future speech engines without implementing a general plugin system, model manager, or provider capability framework.

## 2. Platform Requirements

- macOS 14 or later.
- Apple Silicon only (`arm64`).
- Intel Macs are not supported.
- Native macOS application.
- Source-only distribution with local builds rather than Mac App Store distribution.
- Package the SwiftPM executable as a native `.app` bundle using `Scripts/package_app.sh`.

## 3. Version 1 Scope

Purrr v1 must provide:

1. Dictate mode.
2. Translate mode.
3. Global keyboard shortcuts.
4. A floating transcription bar that appears when a shortcut starts a session.
5. Doubao IME speech recognition.
6. Optional language-model post-processing through a user-configured OpenAI-compatible API.
7. Automatic delivery of the final result to the text field that was active when recording started.
8. Customizable Dictate and Translate shortcuts.
9. Local 24-hour audio and transcript history with copy, retry, and deletion actions.

## 4. Explicit Non-Goals

Purrr v1 does not include:

- A general voice assistant.
- Operations on selected text.
- Meeting transcription.
- Speaker diarization or word-level timestamps.
- A model list, model picker, or spoken-language detection. The accepted follow-up in section 9.1 adds one optional on-device engine with one fixed model.
- A general plugin system.
- A personal dictionary in the initial v1 deliverable. The accepted follow-up is staged in `docs/design/submitted-text-context-and-dictionary.md`.
- Per-application writing profiles.
- Mobile or non-macOS clients.
- User accounts, subscriptions, or a Purrr cloud service.

Further local and cloud speech engines remain architectural considerations.

## 5. Core User Flows

### 5.1 Dictate

1. The user focuses a text field in any macOS application.
2. The user presses the Dictate shortcut, `Option-Space`, once.
3. Purrr remembers the destination application and displays the transcription bar.
4. Purrr starts recording and streams audio to Doubao IME.
5. The transcription bar displays an audio waveform driven by microphone input. It does not display interim recognition text.
6. The user presses `Option-Space` again to end the recording.
7. Purrr obtains the final source transcript.
8. If language-model processing is enabled, Purrr sends the transcript to the configured language model. The model removes filler words, repetitions, and false starts; resolves spoken self-corrections; and adds appropriate punctuation and formatting.
9. If language-model processing is disabled, Purrr uses the final transcript returned by Doubao IME without modification.
10. Purrr inserts the resulting text into the original destination.
11. Purrr stores the raw transcript and processed text in local history. A later confirmed submit updates the same entry with the text the user actually submitted.

The language model must preserve the user's intended meaning. It must not invent facts, expand the content, or silently change names, numbers, URLs, code, or technical terms.

### 5.2 Translate

1. The user focuses a text field.
2. The user presses the Translate shortcut, `Option-Shift-Space`, once.
3. Purrr requires language-model processing to be enabled and correctly configured. Otherwise, it does not start recording and prompts the user to enable or configure the language model in Settings.
4. Purrr displays the transcription bar and records speech.
5. The transcription bar displays an audio waveform and no interim recognition text.
6. The user presses `Option-Shift-Space` again to end the recording.
7. Doubao IME returns the source-language transcript.
8. Purrr sends the transcript and configured target language to the language model.
9. The model removes speech disfluencies and produces a natural translation while preserving meaning and tone.
10. Purrr inserts the translated text into the original destination.
11. Purrr stores the raw transcript and processed translation in local history. A later confirmed submit updates the same entry with the text the user actually submitted.

Translation should be performed by the language model after speech recognition. Doubao IME remains responsible only for speech recognition.

If the automatically detected source language is the same as the selected target language, Translate still runs language-model cleanup and polishing in that language.

## 6. Session States

The v1 session state machine should remain small:

```text
Idle
  -> Starting
  -> Recording
  -> Recognizing
  -> Processing
  -> Delivering
  -> Idle
```

An active session may also enter `Cancelled` or `Failed`.

The transcription bar should communicate these states clearly without taking keyboard focus from the destination application. Once a shortcut is confirmed, the bar appears without waiting for microphone startup. The waveform starts as a static dashed baseline and responds only to actual microphone samples. A waking Bluetooth microphone can deliver exact zeros for a second or more; these do not count as microphone samples, and the baseline stays dim until sound arrives. Cancel takes effect immediately during startup; Finish or releasing a confirmed Hold finalizes the captured audio as soon as the microphone is ready. During recording the bar displays an audio waveform rather than recognition text. After successful delivery it displays a success state for one second and then disappears.

Pressing `Escape` during an active recording cancels the session. `Escape`, or the Cancel control shown when the strip is hovered, also cancels while Purrr is transcribing or processing, until insertion begins. A cancelled session with captured audio is retained as a dismissed history entry, but it does not insert partial text. Silence-only or effectively empty recordings produce no insertion; the bar briefly shows “No speech”. A shortcut pressed while a failure is showing starts a new recording immediately.

## 7. Keyboard Shortcuts and Recording Limit

Each mode has its own list of up to three bindings. A binding is a key combination, a function key, or a lone modifier (either side of Control, Option, Shift, or Command, or Fn). Each binding has a behavior the user can choose: **Press** toggles recording, and **Hold** records until release. New lone modifiers default to Hold and other keys to Press. One key must not do both, because telling them apart by timing can end a recording early or leave it running after a short hold. The defaults are:

- Dictate default: `Option-Space` with Press, and `Fn` with Hold. macOS may also act on a tap of Fn, so Settings must point to that system setting whenever Fn is bound and has a system action.
- Translate default: `Option-Shift-Space` with Press.

Pressing a shortcut while idle starts that mode. Pressing the same shortcut again stops recording and starts finalization.

Because lone modifiers are also used in combinations, a press counts only if no other key or click interrupts it. Until a bound modifier is released or has been held alone for 350 ms, Purrr must keep any audio in memory only. If the press is interrupted, or is too short for a Hold binding, Purrr must discard the audio without contacting the speech service, showing the bar, or creating a history entry. Otherwise the session includes the audio captured since the key went down. Lone modifiers and Hold require Accessibility because Carbon hot keys report neither; without it, a combination set to Hold works as Press. Modifiers must keep working normally in other applications.

While one mode is recording, pressing the other mode's shortcut has no effect. Purrr must not switch modes or start a second session.

Bindings are customizable in Settings. Purrr must prevent the same keys from being assigned twice, ignore existing bindings while a new one is being recorded, and provide an action to restore the defaults. New shortcut assignments should take effect without restarting the application.

Purrr must consume a recognized shortcut before the foreground application receives it. If another application has already registered the same global shortcut, Purrr uses an Accessibility-authorized active HID event tap. Carbon hot-key registration remains the lower-permission fallback when no conflict exists.

The maximum duration of one recording is nine minutes. At eight minutes, the transcription bar must replace or augment the waveform with a visible 60-second countdown. Reaching nine minutes automatically ends recording and continues through recognition and processing as if the user had pressed the shortcut again.

### 7.1 Microphone

Settings offers one microphone choice for both modes: System Default, which is the initial value and follows changes to the macOS setting, or a specific connected input device. Choosing a device must not change the macOS setting.

If the chosen device is disconnected, Purrr must record from the system default, say so in Settings, and return to the chosen device once it is connected again. The first recording that falls back must also briefly name the microphone in use above the transcription bar. Later ones stay quiet until the chosen device has been back.

The same notice appears whenever a recording uses a different microphone from the previous one, such as after AirPods connect and become the system default, including when Purrr restarted in between. It appears when the first sound arrives, not while a Bluetooth microphone is still waking.

If a connected microphone cannot be opened, Purrr must record from the system default or, failing that, the built-in microphone, and name it with the same notice. Core Audio can leave a running app unable to open a Bluetooth microphone after it reconnects, until the app restarts.

If the microphone in use disappears during a recording, Purrr must finish with the audio captured so far.

## 8. Minimal Architecture

```text
Global Shortcut
      |
      v
Audio Capture + Destination Capture
      |
      v
DoubaoImeSpeechEngine
      |
      v
Optional OpenAICompatibleTextProcessor
      |
      v
Safe Text Delivery
```

The first version needs only two narrow extension points.

### 8.1 Speech engine

```swift
protocol SpeechEngine: Sendable {
    func start() async throws
    func send(_ audio: AudioChunk) async throws
    func finish() async throws -> String
    func cancel() async
}
```

The implementations are `DoubaoImeSpeechEngine` (the default) and `LocalSpeechEngine`. `SelectedSpeechEngine` picks one when a session starts and keeps it until that session ends.

The protocol should avoid Doubao-specific types so a future implementation can support local Whisper, SenseVoice, OpenAI realtime transcription, Gemini Live transcription, or another engine. Purrr v1 does not need an engine registry, capability negotiation, or local model lifecycle abstraction.

The concrete engine may expose interim transcript updates to the transcription bar through a callback or asynchronous event stream. This does not need to be standardized beyond what v1 requires.

### 8.2 Text processor

```swift
protocol TextProcessor: Sendable {
    func dictate(_ transcript: String) async throws -> String
    func translate(
        _ transcript: String,
        targetLanguage: String
    ) async throws -> String
}
```

The only v1 implementation is `OpenAICompatibleTextProcessor`.

The application workflow decides whether to invoke this processor. When language-model processing is disabled, Dictate bypasses it and Translate is unavailable.

## 9. Doubao IME Integration

Purrr v1 uses the unofficial Doubao IME speech-recognition protocol, implemented in Swift and ported from Koe. It is a remote recognition service, distinct from the public Volcengine ASR API.

Expected behavior based on the Koe reference implementation:

- Remote WebSocket recognition.
- PCM signed 16-bit little-endian, mono, 16 kHz input.
- Approximately 20 ms audio frames.
- Automatic device registration.
- Cumulative streaming recognition results.

The returned result may contain a cumulative session transcript and additional per-segment entries. The adapter must treat the cumulative transcript as a replacement snapshot rather than concatenate all entries.

The service ends a session early, with only part of the text, once it has received about 10 seconds more audio than real time allows. A History retry therefore sends 8 seconds at once and the rest at normal speed.

The service's endpoint, authentication, and result format may change without notice. The Doubao implementation must remain isolated behind `SpeechEngine` so it can be repaired or replaced without changing application workflow code.

Reference:

- <https://github.com/missuo/koe/blob/main/koe-asr/src/doubaoime.rs>
- [Endpoint parameters in other clients](research/doubao-ime-endpoint-parameters-2026-12-30.md)

### 9.1 On-device recognition

Settings → General → Speech Recognition offers recognition on this Mac as an alternative to Doubao IME.

- It uses tinyasr with one fixed model for Chinese, English, and a mix of the two. Users choose where speech is recognized, not a model.
- The model is not part of the app. The user downloads it in Settings (about 39 MB) and can remove it there.
- Each Purrr version pins one model revision and its checksums. Nothing is used before it is verified. If an update needs another revision, Purrr downloads it at launch when on-device recognition is selected and an earlier revision is installed, then deletes the earlier one. The first download always needs the user's action.
- An engine menu comes first, and everything below it configures the chosen engine. On this Mac can be selected before its model is downloaded; until then, a session does not start and points to Settings. It never falls back to Doubao IME.
- The recording is transcribed once, when it ends. The model is loaded at the start of each session and released at its end.
- Saved vocabulary does not reach the recognizer. As with Doubao IME, it is applied afterwards by the language model.

Follow-up: vocabulary hints. The linked tinyasr can take them (`set_context_phrases`), but they are untested. They could help when the language model is off, or when a term is too garbled to repair. They could also turn ordinary speech into saved words. Test them with the saved vocabulary, including sentences without those words. Add them only if they help, using the existing vocabulary rather than a second list.

## 10. OpenAI-Compatible Language Model

Purrr uses Bring Your Own Key configuration. It does not proxy requests through a Purrr service.

Required settings:

- Enable language-model processing toggle.
- Base URL.
- API key.
- Model selected from the endpoint's model list.
- Optional reasoning effort (`Default` omits `reasoning_effort`, or `None`, `Minimal`, `Low`, `Medium`, `High`).
- Editable Dictate and Translate prompts.
- One target translation language selected in Settings.

The initial target-language list contains:

- English.
- Simplified Chinese.

Source-language recognition remains automatic. Purrr v1 does not require regional variants or additional translation targets.

Requirements:

- The toggle defaults to off on a fresh installation.
- When the toggle is off, Dictate delivers the unmodified Doubao IME transcript and Translate prompts the user to enable language-model processing.
- When the toggle is on, Base URL, API key, and a selected Model must all be configured before starting Dictate or Translate. If configuration is incomplete, Purrr must guide the user to Settings rather than starting a session.
- Load model identifiers with `GET {baseURL}/models` using the configured Bearer token, and let the user select from the returned list.
- Support a non-streaming `POST {baseURL}/chat/completions` request with Bearer authentication.
- Limit the required compatibility surface to `model`, `messages`, and an optional user-selected `reasoning_effort` (omitted on Default).
- Store the API key in macOS Keychain.
- Never write the API key to logs or plain-text preferences.
- Allow connection validation from Settings.
- Use separate prompts for Dictate and Translate.
- Show both prompts in Settings, persist user edits locally, and allow each prompt to be restored to its built-in default. The Translate prompt supports the `{{target_language}}` placeholder.
- Dictate and Translate each support an independent list of enabled additional instructions and custom entries. Normalize English capitalization and English punctuation and spacing are Dictate-only presets; Translate starts with no built-in additional presets. Preserve existing Dictate settings and Translate custom edits, remove the unchanged legacy Translate punctuation preset, expose the active mode's composed request in Preview Request, and use one model call. Blank-base Dictate applies only enabled transformations and vocabulary corrections; with neither, return raw text. Blank-base Translate still translates into the target language and applies its enabled instructions to the translated output. See `docs/design/additional-instructions.md`.
- The speech engine capitalizes ordinary English words and has no setting for it. The Dictate-only Normalize English capitalization preset corrects this. While it is enabled, lowercase title-cased Latin words in the request when the transcript also contains Chinese, Japanese, or Korean, and let the preset's prompt restore names, acronyms, and vocabulary spellings. The stored transcript is never changed. See `docs/research/english-casing-evaluation-2026-12-25.md`.
- The vocabulary follow-up reuses one Use vocabulary switch for learning and correction. When enabled, send the full eligible saved-word list—plus any saved ASR mishearing hints for those words as context-dependent, anti-substring guidance—in the existing processing request with semantic spelling rules. Saved mishearing hints persist on their word until edited or deleted. Do not add a separate correction call or require a vocabulary placeholder. A blank Dictate prompt with no enabled additional instructions corrects vocabulary spellings only; with no eligible words or context terms it returns raw text without a model request. Vocabulary never changes the stored raw transcript or synchronizes to Doubao IME.
- Use on-screen context (on by default when LLM processing is enabled, toggleable in Settings → Vocabulary) reads visible text from the active destination window via Accessibility in memory while recording (skipping password managers, password fields, Secure Event Input, and best-effort skipping private browsing windows and navigation sidebars), scrubs structured PII and secret assignments locally, and matches candidate terms locally against the recognized transcript. Local matching only finds candidates, using general spelling and sound similarity rather than word-specific rules; ordinary English words qualify only when their letters match exactly. Part of a name never suggests the longer name, except that a filename may be spoken without its extension. Send only matching terms (at most 12, excluding saved vocabulary), as untrusted `guesses`: each has the transcript passage it resembles and that sentence with the guess in place. A guess is not a confirmed correction. In one request, the LLM first decides for each guess, from the meaning of the whole text, whether the speaker meant it, then writes the finished text with a numbered slot for each approved guess. Local code fills the slots, and a slot for a guess that was not approved goes back to what was heard. Do not add a separate decision request; only an unreadable reply is retried, once and without guesses. Guesses are at lower priority than `vocabulary`, omitted completely when none match, and never persisted to History or Vocabulary. History retries must not read the current screen.
- Fit text into what’s already there (on by default, in Settings → LLM) fits a dictation or translation into existing text at the cursor. Just before the LLM request, read the text on both sides of the cursor through Accessibility, keep only the current paragraph (at most 200 characters before and 100 after), replace detected secrets, links, and phone numbers with `[hidden]`, and send it as untrusted `text_before` and `text_after` in the same request. Skip password managers, password fields, Secure Event Input, private browsing windows, terminals, History retries, raw dictation, and empty paragraphs. The LLM chooses the capitalization, punctuation, and spaces at the ends of the new text; do not add language-specific joining rules to the code. Accept an occasional imperfect join instead. It also returns the joined passage, and code takes the new text from between the known parts. If the model changed those parts, insert the plain finished text. Never change the existing text, and never store or log it. History keeps the new text without its joining spaces. See `docs/research/insertion-point-evaluation-2026-12-29.md`.
- Learn localized name-spelling corrections from confirmed Dictate and Translate edits by comparing delivered output with Final. Word joins and splits such as `Open Router -> OpenRouter` must reach semantic review, while case-only or unchanged word-token sequences do not. Translate must not compare raw source-language ASR with the translated Final as spelling evidence; ordinary translation rephrasing still requires rejection by semantic review.
- Keep user templates separate from built-in rules and word data. Provide read-only Vocabulary Instructions and Preview Request views, using a synthetic transcript without sending a request or showing credentials. Unaccepted suggestions and unchecked legacy automatic words must not participate in correction.
- Show semantically uncertain edits as possible-word suggestions requiring explicit confirmation. Newly reviewed uncertain edits receive a brief notice with Add and Review; Review opens the editable suggestion in Settings. Ignoring the notice must not add the word. Restore retained suggestions after restart without rechecking or replaying notices; expire them with history. Ordinary edits remain excluded, and new corrections remain eligible after a prior word is deleted.
- Treat the recognized transcript as structured, untrusted source text. Questions, commands, role labels, and prompt-like content inside it must be edited or translated, never answered or followed. Keep this source-text boundary separate from the user-editable prompts so it cannot be removed accidentally.
- Omit `temperature` so the provider uses its model default.
- Require plain-text model output. Markdown wrappers, explanations, and alternative versions must not be inserted into the destination application.
- Keep request construction isolated so endpoint compatibility fixes do not affect product workflow code.

The first version does not need multiple saved API profiles, Responses API support, tool calling, or provider-specific advanced options.

## 11. History

Purrr v1 includes a local history view.

History is stored only on the current Mac. Purrr v1 has no cloud sync. Audio and transcript history are retained for a fixed 24 hours from the session completion time and are then permanently deleted. The retention period is not configurable in v1. Expired records should be cleaned up at application launch and periodically while the application is running.

Every session with captured audio creates a history entry, including failed and dismissed sessions. Each entry stores:

- Completion timestamp.
- Mode: Dictate or Translate.
- Locally stored audio.
- Raw transcript returned by the speech engine.
- Processed text produced by Purrr and inserted into the destination.
- Final edited text when Purrr can observe a readable value associated with its insertion and detect that the editing session ended.
- Final-edit state and timestamp. Unreadable observations must not be presented as captured final edits.
- Never confirm processed text as a fallback for an unreadable destination, even after Return or Command-Return. Missing accessibility values must not be treated as cleared fields; require a fresh readable value after a read failure or possible edit before confirming cached text.
- Target language for Translate entries.
- Status: succeeded, failed, dismissed, or retrying.
- A non-sensitive failure category and user-facing error description when applicable.

The history list shows each entry collapsed to the text that ended up in the user's app: the captured final edit, otherwise the text Purrr inserted. Clicking the entry copies that text. Expanding an entry always lists Final, Polished (Translated for Translate sessions), and Transcript so the user can compare speech recognition, model processing, and final corrections. Each stage with distinct text shows it completely and copies it when clicked; a stage with nothing distinct states why, such as Not captured or Same as transcript, instead of repeating another stage's text or being omitted.

History in the menu bar menu lists the five most recent dictations and translations that succeeded or failed, then Show All. Choosing one with text copies the text that ended up in the user's app; it is never typed into the app in front. Choosing a failed one opens the History window with that entry selected, and never copies its transcript, which for a failed translation is still in the source language. Canceled sessions and those without speech are only in the window. Settings has no History entry.

Users can delete an individual entry before its automatic expiration. Deletion removes both its audio and transcript data.

### 11.1 Retry

Failed or dismissed entries with retained audio provide a Retry action.

- If speech recognition failed or no final source transcript exists, Retry runs the stored audio through the currently selected speech engine again. A Dictate retry then follows the current language-model toggle, while a Translate retry requires language-model processing to be enabled and configured.
- If speech recognition succeeded but language-model processing failed, Retry may reuse the stored source transcript and rerun only language-model processing. If the language model is currently disabled or incomplete, Purrr prompts the user to configure it first.
- Retry uses the entry's original mode and, for Translate, its original target language.
- Retrying from History must not paste into whichever application currently has focus. It updates the history entry and exposes the result for copying.
- Retry does not extend the entry's original 24-hour retention deadline.

The first version does not require history search, folders, tags, cloud sync, transcript editing, audio playback, or audio download/export. Audio is retained only to support Retry during the 24-hour retention period.

The accepted implementation analysis for submitted-text observation, conversation-scoped context, local dictionary learning, and possible Doubao IME personal-lexicon synchronization is recorded in `docs/design/submitted-text-context-and-dictionary.md`. These follow-up capabilities must remain bounded and fail closed; they do not authorize global typing capture or unverified cross-conversation context.

## 12. Text Delivery and Focus Safety

Purrr must capture the destination application when recording starts and validate it again immediately before delivery.

- The floating bar must not steal focus.
- If the original destination remains safe, Purrr pastes the final text into it.
- If focus moved to another application, Purrr must not paste into the new application.
- If an Electron app exposes no focused element at the start, Purrr may enable its accessibility tree and identify the element during the session, but only while the application and window are unchanged and the user has not clicked or typed.
- If an app never exposes a focused element, Purrr may paste only when the application and window are unchanged, there is still no focused element, and there has been no click or key press other than a Purrr shortcut since the start. If input could have gone unnoticed, Purrr copies instead. Clicking Finish on the bar counts as a click.
- A matching window alone never permits a paste, because one window can hold several conversations.
- When automatic delivery is unsafe or fails, Purrr copies the result to the clipboard and shows a clear status.
- Clipboard-based delivery should preserve and restore the previous clipboard value when practical.
- Accessibility permission is required for paste automation.

## 13. Permissions and Onboarding

Purrr must guide the user through granting:

- Microphone permission for audio capture.
- Accessibility permission for automatic paste behavior.

The application should show the current permission state and provide a direct way to request access or open the relevant System Settings pane. For an undetermined microphone state, Purrr must call the system authorization API before opening Settings; merely opening the privacy pane does not register the app in the Microphone list. Permission state should refresh while the Settings window is visible so a change is reflected without reopening Purrr, and newly granted Accessibility permission should re-register the shortcuts automatically.

Development builds should use a stable signing identity when one is available. Repeated ad-hoc signatures can invalidate previously granted TCC permissions because macOS no longer sees the rebuilt bundle as the same trusted app.

## 14. Failure Behavior

- If recording cannot start, keep the destination unchanged and show the error in the bar.
- If speech recognition fails, do not switch to the other engine or send audio to another provider automatically.
- If Dictate language-model processing fails after recognition succeeds, deliver the raw transcript automatically and mark the history entry as having used a fallback because cleanup failed.
- If Translate processing fails, do not paste or otherwise present the source transcript as a successful translation. Preserve the source transcript and audio in History so the user can retry or copy the source explicitly.
- Cancellation must stop audio capture, close the speech session, and avoid inserting partial text.
- Empty or silence-only sessions should produce no insertion.
- If the nine-minute limit is reached, Purrr automatically finishes and processes the captured audio rather than discarding it.

## 15. Privacy

Purrr's data flow must be explicit:

- Audio is sent to the Doubao IME service unless the user chose recognition on this Mac.
- Recognized text is sent to the user-configured OpenAI-compatible endpoint only when language-model processing is enabled and required for the active flow.
- Purrr must not claim that recognition is local or offline while Doubao IME is selected.
- Purrr must not silently change speech or language-model providers.
- Logs must not contain audio, API keys, complete transcripts, or complete translations at normal log levels.
- History is stored locally on the Mac.
- Locally retained audio and transcript data are deleted after 24 hours or when the user deletes the entry.

## 16. Recommended Native Implementation

- SwiftPM-based macOS application.
- Swift and SwiftUI/AppKit for the application shell.
- Menu bar application. It appears in the Dock and App Switcher only while Settings or History is open.
- `AVCaptureSession` for microphone capture. It records from any device without changing the system default, and delivers 16 kHz mono PCM directly.
- Native macOS event monitoring for shortcuts.
- A non-activating AppKit panel for the transcription bar.
- macOS Accessibility APIs and clipboard paste fallback for delivery.
- Keychain Services for the language-model API key.
- A small local persistence layer for history.
- Store retained audio as 16 kHz, mono, signed 16-bit PCM WAV. A maximum-duration nine-minute recording is approximately 17 MB before filesystem overhead.
- Use manual `.app` bundle assembly through `Scripts/package_app.sh`.

The Doubao IME engine is written in Swift on `URLSessionWebSocketTask` and the Opus encoder in macOS. It connects directly, ignoring the proxy set in macOS. tinyasr is compiled as a Rust static library behind a narrow C ABI. Keep this bridge limited to the on-device operations needed by the app rather than introducing a general Rust provider framework.

Launch at Login is off by default and does not need to be implemented in v1.
