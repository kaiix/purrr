# Purrr requirements

What Purrr must do, what it must not do, and why. The code is the reference for how; names, limits, defaults, and formats are given here only when they are product decisions.

## Product

Purrr is a small, native macOS menu bar app. It records speech after a global shortcut, turns it into text, optionally cleans it up or translates it with the user's own language model, and inserts the result where the user was typing.

It requires macOS 14 and Apple Silicon, and is distributed as source.

**Not in scope:** a general voice assistant, operations on selected text, meeting transcription, diarization or word timestamps, a choice of models or spoken languages, a plugin system, per-app writing profiles, other platforms, and accounts or a Purrr cloud service. There is also no history search, playback, or export, and no launch at login.

## Dictate and Translate

- **Dictate** inserts the recognized text. With the language model on, it removes fillers, repetitions, and false starts, resolves spoken self-corrections, and adds punctuation. With it off, the transcript is not modified.
- **Translate** always needs the language model. Without it, recording does not start and Purrr points to Settings. Speech already in the target language is cleaned up in that language. Targets are English and Simplified Chinese.
- The model must preserve meaning. It must not add content, or silently change names, numbers, URLs, code, or technical terms.
- Interim recognition text is never shown.
- Silence inserts nothing.
- A recording lasts at most nine minutes, with a visible countdown in the last one. At the limit it is processed as if the user had finished it, not discarded.
- Canceling stops capture and never inserts partial text. It works until insertion begins.

## Shortcuts

- Each mode can have several shortcuts: a combination, a function key, or a lone modifier. Each one either toggles recording (**Press**) or records while held (**Hold**).
- One key must not do both. Telling them apart by timing can end a recording early, or leave it running after a short hold.
- Lone modifiers are also part of ordinary combinations, so a press counts only if nothing interrupts it. Until that is known, audio stays in memory. If the press was not meant for Purrr, the audio is discarded without contacting the speech service, showing the strip, or creating a history entry. If it was, the recording starts from when the key went down.
- The app in front must not receive a Purrr shortcut, and modifiers must keep working normally in other apps.
- While one mode records, the other mode's shortcut does nothing.
- macOS can also act on Fn, so Settings must say so when that applies.

## Microphone

- One choice covers both modes: the system default or a specific device. It must never change the macOS setting.
- If the chosen device is missing or cannot be opened, record from another one rather than fail, and return to it when it works. Core Audio can leave a running app unable to open a Bluetooth microphone after it reconnects.
- Name the microphone whenever it differs from the previous recording's, also across restarts.
- If the microphone disappears during a recording, finish with what was captured.

## Speech recognition

There are two engines, and the user chooses. Purrr never switches between them by itself, not even after a failure, because the choice decides where audio goes.

**Doubao IME** is the default. It is an unofficial protocol, not the public Volcengine ASR API, and may change or stop working without notice. Keep it behind `SpeechEngine` so it can be repaired or replaced alone. What is known about the service is in [the endpoint notes](research/doubao-ime-endpoint-parameters-2026-12-30.md).

**On this Mac** uses tinyasr.

- It has one fixed model for Chinese, English, and a mix. Users choose where speech is recognized, not a model.
- The first download always needs the user's action. Each Purrr version pins one model revision and verifies it before use.
- It can be chosen before the model is downloaded, but a session then points to Settings instead of using Doubao IME.

Open question: tinyasr accepts vocabulary hints (`set_context_phrases`). They could help when the language model is off or a term is too garbled to repair, but could also turn ordinary speech into saved words. Test with the saved vocabulary, including sentences without those words, and add them only if they help.

## Language model

- Off by default. The user brings a key for any OpenAI-compatible endpoint, and Purrr never proxies requests.
- Keep to the smallest common API: non-streaming chat completions, without tools, provider options, or `temperature`, so that more endpoints work. Reasoning effort is sent only when the user sets it. An endpoint without a model list must still work.
- One request per dictation. Vocabulary, on-screen terms, surrounding text, and additional instructions all join it. Do not add a correction pass or a separate decision request.
- The transcript is untrusted data. Questions and commands in it are edited or translated, never answered or followed. This boundary is separate from the prompts users can edit, so it cannot be removed by accident.
- Prompts can be edited and restored, and the full request can be viewed without sending it.
- The API key lives in the Keychain and never reaches logs or preferences.
- Prefer the model's judgment to word lists and language-specific rules in code.

Design notes: [additional instructions](design/additional-instructions.md), and [vocabulary and final edits](design/submitted-text-context-and-dictionary.md).

### On-screen context

Names visible in the destination window help to repair misheard ones.

- The screen is read in memory only, never as a screenshot, and only terms that resemble the transcript are sent.
- Similarity search finds coincidences, so a match is a guess. The model judges each one from the meaning of the whole text before it can be used, and code fills in approved ones. See [the evaluation](research/context-terms-evaluation-2026-12-28.md).
- Guesses rank below vocabulary and are never saved.

### Fit text into what's already there

A dictation is transcribed without knowing where it will go, so its capitals, punctuation, and spaces can be wrong at the join.

- Send only the current paragraph around the cursor, shortened and with secrets hidden, and never store or log it.
- The model decides how the ends should look. Accept an occasional imperfect join rather than adding joining rules to the code.
- Never change the existing text. If the model did, insert the plain result. See [the evaluation](research/insertion-point-evaluation-2026-12-29.md).

Neither feature may read password managers, password fields, secure input, or recognized private windows, and a History retry must not use what is on screen at that moment.

## History

- Audio and text stay on this Mac for 24 hours and are then deleted. This is not configurable, and a retry does not extend it.
- Every session with captured audio is kept, including failed and canceled ones, so that speech is not lost.
- The transcript, processed text, and final edit are kept apart, so that recognition, processing, and the user's corrections can be compared. A final edit that could not be read is shown as not captured, never guessed.
- Show which engine made a transcript, and how long recognition and the language model each took, so that a slow or wrong result can be traced to its cause. Recognition is timed from the end of the audio, because that is the wait the user feels. A retry has no recognition time: it sends the recording at once, so its time would not compare with live speech.
- Copying gives the text that ended up in the user's app. A failed translation's transcript is never offered as its result.
- Retry repeats only what failed, in the original mode and target language. It never pastes into the app in front.

## Delivery

Text must never land in the wrong place.

- Paste only when the app and the focused element are still the ones from the start of the session. Otherwise copy the result and say so.
- A matching window alone is not enough, because one window can hold several conversations.
- Electron apps hide their fields until asked. Purrr may ask, and accept the answer only if the user has not clicked, typed, or switched windows.
- Some apps never expose a field. Paste there only if nothing suggests that focus moved, and copy if input could have gone unnoticed.
- Restore the user's clipboard after a paste when practical.

## Permissions

- Purrr needs Microphone to record, and Accessibility to paste, use shortcuts reliably, and see edits.
- Show the current state and a direct way to fix it. Notice a change without a restart.
- Request microphone access through the system API before opening System Settings, because an app that has never asked is not listed there.

## Failures

- If Dictate's language model fails, insert the raw transcript and mark it as not polished.
- If Translate's fails, insert nothing. A source transcript must never pass for a translation.
- Everything needed for a retry stays in History.

## Privacy

[PRIVACY.md](../PRIVACY.md) is the user-facing description and must stay complete: update it with any change to what is sent, read, or stored. Purrr must not claim that recognition is local while Doubao IME is selected, and logs must not contain audio, API keys, transcripts, or translations.

## Architecture

There are two narrow extension points, `SpeechEngine` and `TextProcessor`. Do not add an engine registry, capability negotiation, or a provider framework until something needs one. The Rust bridge exists only for on-device recognition.
