# English casing evaluation

Date: 2026-12-25, Asia/Singapore.

## Problem

Doubao IME title-cases ordinary English words, mostly inside Chinese sentences (`去 Normalize 一下`, `Commit Push`). No engine setting fixes this: see [Doubao IME parameter experiments](doubao-ime-parameter-experiments-2026-10-12.md). Polishing kept those capitals because the base prompt and the English punctuation preset both told the model to leave terms and names as they appear in the source.

## Setup

- Synthetic fixtures only. No history, audio, or saved vocabulary was sent.
- `gpt-oss-120b` with the shipping prompt builder and the English punctuation preset enabled. Early drafts ran on Groq until its limit of 100 requests per day was reached. The results below are from Cloudflare Workers AI.
- The probe set `max_tokens` to 4,000. With the app's own request, which omits it, one Workers AI reply had no readable text. Its low default output limit is the likely cause, but this was not confirmed.
- Checks are literal and strict: one wrong word fails a fixture. Outputs were also read.

## Results

| Variant | Hard casing fixtures (9) | Full set |
| --- | --- | --- |
| Previous prompts | 0 of 9 | 3 of 21 |
| Casing rule in the base prompt | 5 of 18 | 28 of 42 |
| Same, preset no longer protects case | 10 of 18 | Not run |
| Word-by-word check in the prompt | 10 of 18 | Not run |
| Lowercase in code, model restores names | 17 of 18 | See below |

The hard-fixture column also fails an output that retains Chinese punctuation; the full-set column for the first two rows does not.

The model hesitates to lowercase a word that might be a name, but usually restores the capitals of a name it knows. The last variant was implemented. Its full set, extended to 23 fixtures, passed 18 and then 16 after a small wording change. The second run overrode lowercase vocabulary spellings, so a vocabulary priority was added, sent only when there are saved words. Focused repeats of the final wording passed 3 of 3 for vocabulary and 2 of 3 for names alongside a vocabulary. The full set was not repeated after that last change.

## Final placement

The evaluated version was a built-in rule for both modes. It then became a Dictate-only preset, and the default base prompt went back to its original wording.

Translate keeps its original prompt. It failed all three synthetic Translate casing fixtures, but among real Translate entries made with that prompt only one kept a wrong capital (`Commit Push`).

## Gemini follow-up

The preset was then run on Gemini through the OpenAI-compatible endpoint, using the app's own request with reasoning effort `none`. Casing is counted separately from punctuation here. "Off" means the punctuation preset alone, without lowercasing.

| `gemini-3.5-flash-lite`, 20 Dictate fixtures | Casing and content correct |
| --- | --- |
| Capitalization preset off | 3 of 20 |
| Original long preset (about 1,080 characters) | 16 of 20 |
| Final short preset (about 280 characters) | 15 of 16, plus 9 of 16 in repeats of the four hardest |

- The long preset translated one Chinese sentence into English in 3 of 9 runs. That never happened with the preset off (9 runs) or with the final text (4 runs of that sentence). A longer draft also turned `Commit Push` into `git push`, probably copied from an example in the prompt.
- An even shorter draft without "product, company, and personal names" lost the capitals of `Xcode` and `Codex`. The final text kept the names in all 8 runs of the two name fixtures.
- Gemini often left Chinese punctuation despite the long punctuation preset, with or without the capitalization preset. Reasoning effort `low` did not fix it. See the next section.
- `gemma-4-31b-it` passed 18 of 19 fixtures with the long preset, but took 16 to 56 seconds per request. `gemma-4-26b-a4b-it` was often unavailable (HTTP 503).
- The final text was not run on Gemma. For `gpt-oss-120b`, see [Final version on gpt-oss-120b](#final-version-on-gpt-oss-120b).

## Punctuation preset

In real use on `gemini-3.5-flash-lite`, the long punctuation preset (about 1,800 characters) gave mixed marks, spaces before a mark (`吗 ?`), and no space after commas. Removing the extra spaces in code was tried and dropped: punctuation is a style choice that users can edit, so it stays in the prompt. A short text with one example replaced the preset. It passed 14 of 16 runs of eight new punctuation fixtures, against 4 of 8 for the long text, with no spacing errors. The 20 capitalization fixtures then passed 17, punctuation included, against 6 before.

- A single short question that starts with English words sometimes keeps its `？`.
- "Use only English punctuation" made `gemini-3.1-flash-lite` translate two sentences, so the text now asks for ASCII and for keeping the language. That model still translated one sentence and often left Chinese marks.

## Other languages

Lowercasing first covered only sentences with Chinese characters. It now covers Latin words, accented ones included, in any sentence that also contains Chinese, Japanese, or Korean. Synthetic sentences were run with the final preset on `gemini-3.5-flash-lite`, and once on `gemini-3.1-flash-lite`:

- French, Spanish, and German (two sentences each) kept their wording and capitals, including German nouns, in all 18 runs. `github` became `GitHub`.
- With the Chinese-only code, one of two Japanese and one of two Korean sentences kept wrong capitals on 3.5, and one Japanese sentence did on 3.1. With the wider code, all 12 runs were correct.
- In a Chinese sentence, `Café` and `Projet` were lowercased as intended, but the name `Élodie` stayed lowercase in both runs on 3.5.

These are text-only checks. How the speech engine transcribes these languages was not tested.

## Simplification (2026-12-27)

Two simpler designs were tested on `gemini-3.5-flash-lite`:

- **Prompt only, no lowercasing in code.** Three wordings were tried. The best got the casing and content right in 7 of 16 repeats of the eight least stable fixtures, against 14 of 16 with lowercasing. It lost the capitals of names (`Codex`, `Kevin`) and left a spoken self-correction unresolved in all 3 runs. Rejected.
- **Lowercasing the whole transcript when it contains Chinese, Japanese, or Korean**, instead of only the sentences that do. On nine transcripts that mix whole English, French, or German sentences with Chinese or Japanese, casing was right in 16 of 18 runs, against 10 of 13 for the sentence-by-sentence code. The two misses were a lowercase first word of an English sentence. Adopted.

## Final version on gpt-oss-120b

Both short presets and the simplified lowercasing were run once per fixture on Cloudflare Workers AI (2026-12-27, `max_tokens` 4,000, default reasoning effort).

| Fixtures | Fully correct | Casing and content correct | No Chinese punctuation left |
| --- | --- | --- | --- |
| Capitalization (20) | 14 | 17 | 16 |
| Punctuation (8) | 4 | 6 | 6 |
| Whole sentences in two languages (9) | 8 | 8 | 9 |

Nothing was translated, and there were no spacing errors. The usual punctuation miss is a single `，` among converted marks. The long punctuation preset left none on this model in two runs of 19 capitalization fixtures (38 outputs), so the short text is a step back here, while it is a clear gain on Gemini. Casing misses were `TMP`, `Docker Compose up`, `Git add .`, `cursor`, `stack overflow`, and one lowercase first word.

## Known limits

- Output varies between runs. `Git remote`, `Cargo test`, `Docker Compose up`, and `TMP 目录` still appear sometimes.
- A name the model does not recognize, or that is also a common word, can lose its capital. `Cursor` did once and `Claude Code` became `Claude code` several times. Adding a name to Vocabulary fixes its spelling.
- All-caps words such as `REX` are left to the model, since they look like acronyms.
- On Gemini, a lowercase vocabulary spelling of a well-known name (`qwen`) is often capitalized anyway, and title-cased words in fully English sentences often stay.
- Long dictations were not evaluated.

The runners and raw outputs are in the ignored `build/casing-probe/` directory.
