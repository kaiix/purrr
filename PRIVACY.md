# Privacy and Data Flow

Purrr recognizes speech through a remote service by default, or on your Mac if you choose that, and stores history on your Mac.

## Remote Processing

- With Doubao IME selected (the default), microphone audio during Dictate and Translate is streamed to Doubao IME through the unofficial Koe integration. This happens even when LLM processing is disabled.
- With On this Mac selected in Settings → General, audio is recognized locally and is not sent anywhere. Transcripts still go to your LLM provider when LLM processing is enabled. If the model is missing, Purrr stops instead of using Doubao IME.
- Downloading the on-device model fetches two fixed files from `huggingface.co`, which can see your IP address and the request, but no audio or text. This happens when you choose Download, and at launch if On this Mac is selected, an earlier model is installed, and an update needs a different one.
- If a key is set to Hold, pressing it can start the microphone before Purrr knows what you intend. Until then the audio stays in memory. If the press turns out to be part of another key combination, or is shorter than 350 ms, the audio is discarded and never sent or saved.
- The pinned provider uses `frontier-audio-ime-ws.doubao.com` for speech recognition and `log-klink.zijieapi.com` for device registration. Registration sends client/device metadata and returns a cached device identifier. These endpoints are implementation details, not a supported Purrr service contract.
- When LLM processing is enabled, Dictate sends the transcript and editing prompt to the user-configured OpenAI-compatible endpoint. With an empty Dictate prompt, it only requests supported spelling corrections; when the template, additional instructions, eligible vocabulary, and matching on-screen context terms are all empty, it returns raw text without a request. Translate sends the transcript and translation prompt directly to that endpoint; it does not run Dictate polishing first.
- Use vocabulary is one switch for learning and correction. When it and LLM processing are enabled, the full eligible saved-word list accompanies the existing Dictate or Translate request as spelling references. Unaccepted suggestions and unchecked legacy automatic words are excluded. Learning sends bounded before/after snippets from confirmed Dictate or Translate edits in a separate semantic-review request. Translate compares the delivered translation with its user-edited version, not the source-language transcript. Older unchecked edits are reviewed only after the user selects Check. Turning vocabulary off pauses learning and excludes words from processing without deleting them.
- Use on-screen context is on by default when LLM processing is enabled and can be turned off in Settings → Vocabulary. When both it and LLM processing are enabled, Purrr reads visible text from the active destination window in memory while you speak, masks phones, emails, addresses, URLs, and secret assignments locally, and matches terms locally against the recognized transcript. Only matching spelling hints (at most 12 terms, excluding words already in Vocabulary) accompany that single Dictate or Translate request as `context_terms`; when nothing matches, nothing from the screen is sent. Raw window text and matched context terms are never logged or saved to History or Vocabulary. History retries never read the current screen.
- **View Rules** and **View Prompt** in Settings are read-only local views. View Prompt uses an illustrative transcript and current eligible words, displays no credentials, and sends no request.
- Model loading sends an authenticated request to the configured endpoint. Test Connection sends a short synthetic text request. The LLM integration sends text, not recorded audio.
- Purrr does not operate a backend or proxy these requests. The app does not add its own analytics or crash-upload service, but its speech dependency performs the remote device registration described above when Doubao IME is used.

Third-party services may retain audio, transcripts, prompts, vocabulary, edit snippets, identifiers, or request metadata under their own policies. Purrr cannot promise zero retention, control provider-side deletion, or establish that an unofficial endpoint is authorized for a particular use. Do not record confidential, regulated, or otherwise sensitive material with this prototype.

## Local Storage

| Data | Location | Retention |
| --- | --- | --- |
| LLM API key | macOS Keychain, service `io.github.kaiix.purrr`, account `llm-api-key` | Until replaced or removed in Settings |
| Settings and custom prompts | UserDefaults domain `io.github.kaiix.purrr` | Until changed or removed by the user |
| Audio and history index | `~/Library/Application Support/Purrr/History/` | Entries expire 24 hours after session completion |
| Saved words and review metadata | `~/Library/Application Support/Purrr/Vocabulary/vocabulary.json` | Words persist until deleted; review metadata is pruned with its history evidence |
| On-device speech model, if downloaded | `~/Library/Application Support/Purrr/Models/` | Until removed in Settings or replaced by an update |
| Doubao device registration cache | `~/Library/Application Support/Purrr/doubaoime_credentials.json` | Reused across sessions; not removed by history cleanup |

History includes successful, failed, and dismissed sessions when data was captured. It can contain source text, final text, audio, and error messages. History and vocabulary are ordinary local files, without app-level encryption. Review metadata contains edit fingerprints, classifications, and approved spellings, not duplicate full snippets. The Keychain protects the LLM API key; it does not encrypt these directories.

Expired history is cleaned up on launch and every 30 minutes while the app is running. Purrr cannot delete files while it is closed. Retry does not reset the original session's retention deadline. Deletion is ordinary filesystem deletion, not secure erasure, and does not remove copies from backups, exported files, the clipboard, or providers.

## Clipboard and Accessibility

Purrr uses Accessibility to intercept its shortcuts, capture the focused typing destination, and simulate paste. It checks that the originating app and focused element still match before inserting text; otherwise it leaves the result on the clipboard for manual paste.

After inserting text, Purrr reads the field through Accessibility to see how you edit it. This ends when you submit or leave the field, insert another dictation, or stop editing for 60 seconds, and it pauses while another app is active. In a terminal, the field is the visible screen or up to the last 16,000 characters of scrollback, which stay in memory only. History keeps just the part that Purrr inserted, with your edits, and never the text around it.

When Use on-screen context is turned on, Purrr reads visible text from the active destination window through Accessibility in memory while you speak (without using Screen Recording or screenshots). It skips password managers, password fields (`AXSecureTextField`), and macOS Secure Event Input sessions, makes a best-effort attempt to skip private-browsing windows and navigation sidebars, and discards the in-memory snapshot as soon as the session ends or is canceled.

Electron apps such as Slack hide their text fields from Accessibility by default. When you start a session in one, Purrr asks that app to expose them and identifies the field shortly afterwards, unless you click, type, or switch windows first. The setting stays on in that app until it quits, is visible to other apps with Accessibility permission, and can slightly increase the app's resource use.

Some apps, such as WeChat, never expose their text fields. Purrr pastes into one only if the app and window are unchanged and you have not clicked or pressed a key other than a Purrr shortcut since the session started. For this check it notes only that a click or key press happened, not which one. It cannot tell whether a text field has focus there; the result also stays in History.

While recording, strip visibility recovery reads Window Server metadata for Purrr's own strip window only. It does not capture screenshots or read other applications' contents, and it sends no window metadata to a remote service.

Insertion temporarily writes the result to the system clipboard. After a paste attempt, Purrr restores the previous clipboard contents, including images and other formats it could read, unless the clipboard has changed. It holds that copy in memory only until then. It does not verify that the destination accepted the text. The temporary text is marked as transient so that clipboard managers can skip it, but other applications may still observe it. When Purrr cannot paste, it leaves the text on the clipboard as an ordinary copy. Copying from History intentionally leaves text on the clipboard.

## Deleting Data

Use History's Remove or Delete All actions for retained entries and their audio. Delete saved words separately in Vocabulary; history deletion does not remove them. Clear the API key in Settings to remove its current Keychain item. Uninstalling the app does not automatically remove Application Support files, preferences, Keychain items, or previously granted permissions.

## Safe Configuration and Reporting

Use HTTPS for remote LLM providers. HTTP is supported for local development endpoints but can expose API keys and transcripts if used across an untrusted network. Only configure endpoints you trust, and review the provider's policies before sending data.

Do not attach recordings, history indexes, registration caches, API keys, private prompts, or unredacted provider errors to public issues.
