# Doubao IME endpoint parameters in other clients

Date: 2026-12-30, Asia/Singapore.

What other unofficial clients of the Doubao IME speech service send, what they report about it, and what we tested ourselves. The service is undocumented, so nothing here is guaranteed. The clients also differ in age and copy from each other: several using the same value is not independent evidence.

Evidence is marked as follows:

- **Tested**: we ran it against the service.
- **Reported**: a client's documentation or comments describe an observation. We did not check it.
- **Seen**: a client sends it, without evidence of what it does.

[Parameter replay experiments](doubao-ime-parameter-experiments-2026-10-12.md) has our earlier tests of recognition settings. They sent audio at normal speed only.

## What matters for Purrr

1. No parameter we found lets a saved recording be sent at full speed. The service ends the session once it has received about 10 seconds more audio than real time allows. See [Sending faster than real time](#sending-faster-than-real-time).
2. The app key may allow only five sessions at once. Run comparisons one or two at a time.
3. A new device may be refused for a few seconds after registration. Purrr does not retry this. See [Open questions](#open-questions).
4. Raw PCM is reported to work, so Opus saves bandwidth but is not required.

## Connection

All clients below use `wss://frontier-audio-ime-ws.doubao.com/ocean/api/v1/ws`.

| Item | Android identity | macOS identity |
| --- | --- | --- |
| Used by | Purrr, Koe, TinyKoe, voxgate, witness, doubaoime-asr, persona, hub-run, doubao-ime-hermes | free-asr |
| `aid` in the URL | `401734` | `685343` |
| `device_id` in the URL | from device registration | any 16-digit number (reported) |
| Headers | Android `User-Agent`, `proto-version: v2`, `x-custom-keepalive: true` | `proto-version: v2`, `sdk-version: 2`, `x-tt-e-k: <device_id>+W`, `x-custom-keepalive: true` |
| Audio per message | 20 ms | 100 ms |

- **App key:** the fixed key in the app works (tested). voxgate and doubaoime-asr instead request one from a settings endpoint, which Koe's comments say no longer works for this.
- **Opening a session:** Purrr waits for `TaskStarted` before it sends `StartSession`. free-asr and rex-zero send both at once, which could save a round trip (seen).
- **Second address:** glimmer found `wss://frontier-audio-ime-quic.doubao.com/api/v1/ws` in the macOS app and opened a task on it, but did not send audio.

### Request field 9

The clients disagree about protobuf field 9 of an audio message. Android clients send a frame state: 1 first, 3 middle, 9 last. free-asr describes a sequence number that starts at 1, and doubao-ime-hermes sends one even with the Android `aid`. Purrr uses the frame state (tested).

## Session settings

`StartSession` carries JSON. Purrr sends the settings with a value in the second column and leaves out the rest.

### Top level

| Setting | Purrr | Notes |
| --- | --- | --- |
| `audio_info.format` | `speech_opus` | See [Audio formats](#audio-formats). |
| `enable_punctuation` | `true` | `false` did not remove punctuation by itself (tested in October). doubao-ime-hermes and OronBox put it inside `extra` (seen). |
| `enable_speech_rejection` | `false` | Every client that sends it uses `false`. Effect unknown. |
| `language` | – | witness sends it. Koe's comments say the service accepts any value, even nonsense, without effect. |

### `extra`: recognition

| Setting | Purrr | Notes |
| --- | --- | --- |
| `enable_asr_twopass`, `enable_asr_threepass` | `true` | Later passes revise the text. Turning them off weakened punctuation and recognition (tested in October). |
| `use_twopass_retry` | – | voxgate: retries the second pass when confidence is low. No difference in normal sessions (tested in October). |
| `strong_ddc` | – | voxgate calls it the main setting for cleaner text. It removed some conversational words but left repeated fillers (tested in October). |
| `context` | – | Base64 JSON with up to 20 earlier inputs. It helped with the spelling of terms in a few samples (tested in October). |
| `disable_user_words` | – | `false` applies words uploaded for the device. The upload is a separate, encrypted API. voxgate reports that words accumulate and that there is no way to clear them. |
| `end_smooth_window_ms` | – | Silence that ends an utterance. doubao-ime-hermes and OronBox send `800`. voxgate leaves it out because a fixed value dropped the end of files sent at high speed. |

### `extra`: text format

| Setting | Purrr | Notes |
| --- | --- | --- |
| `remove_space_between_han_eng` | – | Removes spaces between Chinese and English. voxgate and witness send `true`, free-asr `false`. |
| `remove_space_between_han_num` | – | The same for numbers. All three send `true`. |
| `enable_print_chinese` | – | voxgate: `false` keeps Arabic numerals. No difference in our mixed-language sample (tested in October). |
| `enable_asr_format`, `enable_text_filter`, `format_space_at_newline` | – | Sent by the macOS app, according to free-asr. Effects unknown. |

### `extra`: client details

| Setting | Purrr | Notes |
| --- | --- | --- |
| `did` | device ID | free-asr sends `device_id` instead. |
| `app_name` | `com.android.chrome` | The app being typed into. Others send `oime` or `oime_macos`. |
| `input_mode` | `tool` | free-asr sends `wave`. Effect unknown. |
| `cell_compress_rate` | `8` | voxgate: a hint about compression on mobile networks. |
| `finish_wait_offline_time`, `max_wait_switch_offline_time`, `offline_wait_online_time`, `offline_wait_online_interval_time` | – | Sent by the macOS app, according to free-asr. By their names, they control switching to its offline model. |

### Last audio message

`finish_audio` and `force_asr_twopass` go in the `extra` of the last audio message. voxgate, witness, and motif send both as `true`. They made no difference at normal speed (tested in October) and did not prevent lost text at full speed (tested, below).

## Audio formats

voxgate reports these combinations. We have only used `speech_opus` with Opus.

| Declared format | Audio sent | Result |
| --- | --- | --- |
| `speech_opus` | Opus | works |
| `raw`, `pcm`, `wav`, `aac`, `opus` | PCM | works |
| `speech_opus` | PCM | fails |
| anything but `speech_opus` | Opus | no transcript |

persona, free-asr, and witness also send PCM. At 16 kHz that is 32 KB per second, compared with about 3 KB for our Opus stream.

## Results

Purrr reads `results[0]` as the transcript of the whole session. In our tests this held, including for 78 seconds of speech and for 70 seconds of silence between two sentences.

| Field | Meaning |
| --- | --- |
| `is_interim` | `false` when the text is settled for now. Later passes can still change it. |
| `is_vad_finished` | Speech has ended. See the first disagreement below. |
| `is_force_finished` | VideoCaptioner: a second pass over text that continues afterwards. Not an end. |
| `stream_asr_finish` | voxgate: one sentence is finished. On the entries after `results[0]`. |
| `extra.nonstream_result` | The text comes from a later recognition pass. |
| `start_time`, `end_time`, `alternatives[].words[]` | Times in seconds. VideoCaptioner reports that word end times run late. |
| `extra.audio_duration` (outside `results`) | VideoCaptioner: milliseconds of audio processed so far. |
| `extra.lastpkt_latency` (outside `results`) | free-asr: delay of the final result in milliseconds. |

The clients disagree on two points:

- **Pauses.** voxgate says `is_vad_finished` appears only at the end of the session and `index` is not a reliable boundary. VideoCaptioner says each pause ends a sentence and increases `index`.
- **Long speech without pauses.** VideoCaptioner recorded 118 seconds in which the text grew to about 118 characters, then started over, seven times. Purrr handles a restart in `DoubaoImeTranscript`, but we have never seen one from the service.

## Status codes

| Code | Meaning | Source |
| --- | --- | --- |
| `20000000` | OK | several clients |
| `40000000` | The app key is missing. | glimmer |
| `40200001` | persona: the new device is not ready yet, for about 2–4 seconds after registration. glimmer: the user or app ID is empty. | persona, glimmer |
| `40200011` | Too many sessions at once. voxgate's test data shows a limit of 5 for the app key. | voxgate |
| `50700000` | `the stream is done`. Seen once with six sessions at once. | tested |

## Sending faster than real time

### Cause

We used synthesized Mandarin (32 and 78 seconds) and Purrr's own encoder and messages. Coverage is the share of the script's characters found in the result, in order. A complete result scores 0.98–0.99, because numbers are written differently. These runs used the 32-second recording, two at a time.

| Sent | Coverage | Audio sent before the session ended |
| --- | --- | --- |
| 8 s at once, then normal speed | 0.98 | all |
| 2× | 0.62 | 21.1 s after 10.8 s |
| 4× | 0.43 | 14.5 s after 3.8 s |
| 8× | 0.37 | 14.9 s after 2.0 s |
| Full speed, `timestamp_ms` set to the time of sending | 0.35 | all |
| Full speed, constant `timestamp_ms` | 0.35 | all |

- At 2×, 4×, and 8×, the service ended the session when the audio was 10–13 seconds ahead of real time. The limit does not depend on the timestamps.
- The shortened text arrives as a normal final result followed by `SessionFinished`. Nothing marks it as incomplete.
- The result is not always the same: one of three full-speed runs without extra settings came back complete.
- Koe's client lost text in the same way, so this is not specific to Purrr's Swift engine.
- doubao-ime-hermes reports the same problem: at full speed, a 56-second sample came back as only its first sentence, and at normal speed it was complete. It does not mention a limit on how far ahead the audio may be.

### What other clients do

| Approach | Used by | Result |
| --- | --- | --- |
| `finish_audio` and `force_asr_twopass` | voxgate, witness, motif | Text still lost. |
| The same, with `use_twopass_retry` and `strong_ddc` | voxgate, witness | Text still lost. |
| 2× speed | witness | Text still lost. |
| Pieces of 30 seconds | voxgate | Not tested, but 30 seconds is above the limit. |
| Normal speed | doubao-ime-hermes; doubaoime-asr and voxgate as an option | Complete. |

The first two were run six at a time, which can end sessions by itself. A single run with both flags on its own also lost text. voxgate reports that a 60-second file works at full speed. We could not reproduce that, and it contradicts doubao-ime-hermes; the service may have changed.

### Fixes that work

| | 8 s at once, then normal speed | Pieces of at most 8.5 s, split at pauses |
| --- | --- | --- |
| 32 s recording | 24 s, coverage 0.98 | 6 s, coverage 0.98 |
| 78 s recording | 71 s, coverage 0.99 | 14 s, coverage 0.99 |
| Drawback | slow for long recordings | wrong full stops at some joins |

Each is one run per recording. Purrr uses the first (`DoubaoImeSession.maximumLead`), because long retries are rare and it keeps the punctuation of a single session.

## Open questions

- **First use:** does a new device get `40200001`? Our single test of a new registration worked at once. persona waits 2 seconds after registering and then retries. If it happens in Purrr, the first dictation fails with "Couldn’t reach speech recognition" and trying again works.
- **Long speech without pauses:** does the text still start over after about 118 characters, and does Purrr join it correctly?
- **Registration:** free-asr reports that the macOS identity needs none. Using it would send less device information, but glimmer needed a signed-in session with the macOS app's protocol.
- **Session length:** voxgate got no text from recordings of 9 minutes or more in one session. Purrr stops recording at nine minutes, and we have not tested one that long.

## Sources

Read at these revisions. We read the parts about the protocol, not whole projects.

| Client | Revision | License |
| --- | --- | --- |
| [Koe](https://github.com/missuo/koe/blob/aedc9747564dc5ec5a0203827edb4d6d67909bc0/koe-asr/src/doubaoime.rs) | `aedc974` | MIT |
| [TinyKoe](https://github.com/missuo/tinykoe/blob/a2a81f6/Sources/TinyKoeKit/DoubaoIME/DoubaoIMEProvider.swift) | `a2a81f6` | none stated |
| [voxgate](https://github.com/WEIFENG2333/voxgate/blob/da98bb5ff9ce913b4317081a00e9e0c51f080edf/docs/protocol.md) | `da98bb5` | MIT |
| [VideoCaptioner](https://github.com/WEIFENG2333/VideoCaptioner/blob/6024f820c075825a05da903371236c87fa82ada4/docs/dev/voxgate-protocol.md), which uses voxgate | `6024f82` | GPL-3.0 |
| [free-asr](https://github.com/nomoat/free-asr/blob/8a683de180cedc7a11722b7aeb06ccf6640cf88d/PROTOCOL.md) | `8a683de` | none stated |
| [glimmer](https://github.com/OpenFabrica/glimmer/blob/7bc2633f816d3101311f358b159cf655f6163c18/docs/notes/doubao-ime.md) | `7bc2633` | GPL-3.0 |
| [witness](https://github.com/wookat/witness/blob/656321e32830154ecb1aa83cfbf938e00d01195e/src/doubao.ts) | `656321e` | MIT |
| [persona](https://github.com/nwverse/persona/blob/caad873a7497115596240cb910aea4595799a8a8/extensions/doubao-asr/client.go) | `caad873` | MIT |
| [doubaoime-asr](https://github.com/yangmoling/doubaoime-asr/blob/267972f815f519fd7c6149f85a8b7cc99daf61a5/doubaoime_asr/asr.py) | `267972f` | none stated |
| [doubao-ime-hermes](https://github.com/sigmayl/doubao-ime-hermes/blob/fdeda09e387bc16a09676ce631589ed030693829/README.md) | `fdeda09` | GPL-3.0 |
| [OronBox](https://github.com/OronCanopy/OronBox/blob/98679be86df4fd9a0fbf89edb2040f56d8cb322a/lib/src/core/asr/doubao_asr.dart) | `98679be` | AGPL-3.0 |
| [motif](https://github.com/xiachufang/motif/blob/4c4352f9b239d4aeeb9c4e06eb7fd366d0fefb9e/apps/flutter/lib/motif/platform/doubao_asr/asr_protocol.dart) | `4c4352f` | none stated |
| [rex-zero](https://github.com/catoncat/rex-zero/blob/561227760d6e9bbe43754a238ff9f2d0f3937d80/plugins/doubao-asr-plugin.py) | `5612277` | MIT |
| [hub-run](https://github.com/tanranv5/hub-run/blob/eb28545619f50ddfaddb022ef949eb131c0154a3/api/asr/providers/doubao/provider.ts) | `eb28545` | MIT |

Use the GPL and AGPL projects, and those without a license, as references only. Do not copy their code into Purrr.
