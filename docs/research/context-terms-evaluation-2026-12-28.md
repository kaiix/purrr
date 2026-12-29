# Context terms evaluation

Date: 2026-12-28, Asia/Singapore. Live runs through the app on 2026-12-29.

## Problem

"Clean up commits and push" became "Clean up uncommitted commits and push". The local matcher compared `up commits` with an on-screen `uncommitted`, and the model applied the hint. The screen text is never saved, so the hint itself is inferred from running the matcher on the transcript.

## Setup

- Synthetic sentences with real matcher output. No history, audio, or saved vocabulary was sent. The most useful ones are in `ContextTermsEvaluationTests`.
- `gemini-3.5-flash-lite` and `gemini-3.1-flash-lite`, reasoning effort `none`, through the OpenAI-compatible endpoint. One run per variant unless noted, so differences of one or two are noise.
- The free tier allows 15 requests per minute and 500 per day for each model. The daily limit ended the last run early.

## Results on the first 21 sentences

Each cell is real corrections applied, then wrong guesses rejected.

| Variant | 3.5 | 3.1 |
| --- | --- | --- |
| Pairs with rules, text only | 17/17, 5/19 | 17/17, 3/19 |
| Same, worded as unconfirmed guesses | 17/17, 5/19 | 17/17, 1/19 |
| Decision per pair, then text | 17/17, 18/19 | 17/17, 11/19 |
| Separate judge request, two runs | 14/17, 19/19 | 14/17, 18 and 19/19 |
| One request, judge question as step 1 | 14/17, 18/18 | 14/17, 14/18 |
| Same, with slots filled by code | 14/17, 18/18 | 14/17, 16/18 |

- Rewording alone did not help. Asking for a decision about whole corrected sentences did.
- Sending matched terms or all screen text as plain background needed no pairs, but missed 4 to 5 corrections on 3.5 and could add on-screen words nobody said.
- The separate judge was the most reliable but adds a request and seconds of waiting. It was declined in favor of one request.
- With a JSON reply, Translate often stayed in the source language. The format section never named the target language.
- Names such as Marcus and Marqus were often rejected for lack of evidence.

## Implemented variant

The slot variant, plus the target language in the step heading and output format, and a rule that the screen is the best evidence for the spelling of a name. The matcher also compares transliterations with the whole word now, so `库伯内蒂斯` is no longer paired without its last syllable.

On 14 new sentences, 3.1 applied 7 of 8 corrections, rejected 15 of 15 wrong guesses, and translated all 6 Translate sentences. The previous version finished 11 of them: it applied 7 of 7, rejected 7 of 11, and left 3 untranslated. 3.5 reached its daily limit after 6 new sentences, all correct.

## Live runs through the app

The numbers above come from a script. `testLiveModelAppliesOnlyRealCorrections` sends the 24 fixtures that have guesses through the app's own code, once per model:

| Payload | 3.5 | 3.1 |
| --- | --- | --- |
| Keys sorted alphabetically | 14/14, 4/9 | 12/12, 4/9 |
| Source text first, `heard` before the correction | 12/14, 10/10 | 12/14, 9/10 |

- The first run approved plain coincidences, such as "The PaymentGateway.kt was late again". The script had used a natural key order, but the app sorted its keys, so the model read each correction before the words it would replace. Replaying the app's requests with only the order changed fixed it. A test now protects the order.
- Totals below 14 and 10 are requests that failed with a rate limit, timeout, or overload.
- Both remaining misses are names, Marcus/Marqus and 张千/章骞. The text stays as heard. Results for names vary between runs.

`openai/gpt-oss-120b` on Groq, same final code and fixtures, one run per effort:

| Reasoning effort | Applied | Rejected |
| --- | --- | --- |
| `low` | 10/14 | 9/10 |
| Default | 9/14 | 10/10 |

- It is more cautious. Both runs kept Marcus, 张千, Steven, and "order service" as heard; the default run also kept "retry policy".
- The checks only look at terms. Reading the outputs found one more error: at `low`, "Open order queue dot swift." lost "Open".

## Without local word lists

The matcher used to skip fixed lists of common Chinese words, Chinese particles, and English words. They were removed because they were incomplete, needed upkeep, and had little effect. Coincidental guesses for 16 ordinary sentences on each of three busy screens (English documentation, code, Chinese text):

| Matcher | Guesses |
| --- | --- |
| With the lists | 18 |
| Without the lists | 25 |
| With the lists, without the macOS dictionary check | 49 |
| Without either | 112 |

Five fixtures were added whose guesses the lists used to block. Live runs without the lists, 29 fixtures, once per model, leaving out requests that failed:

| | Applied | Rejected |
| --- | --- | --- |
| 3.5 | 11/14 | 13/14 |
| 3.1 | 9/12 | 12/13 |

- Both models left all five new sentences unchanged.
- 3.5 once wrote "The InsertedTextTracker.swift app on my phone is broken". This request is the same with the lists. In 10 repeats it happened twice; 3.1 made no such mistake in 6.

## Whole names only

Two matcher rules let part of a name stand for the whole: a word inside it (`tracker` for `InsertedTextTracker.swift`) and its beginning (`payment` for `PaymentGateway.kt`). They were removed: a short word is not evidence for a longer name. A filename without its extension still matches. Two fixtures no longer produce a guess, which leaves 27. One run per model, leaving out failed requests:

| | Applied | Rejected |
| --- | --- | --- |
| 3.5 | 11/13 | 11/13 |
| 3.1 | 10/13 | 10/10 |

## Known limits

- Names are the least stable, and results vary between runs. In the last run, 3.5 turned "Catherine the Great" into "Katharine" and left `思源` untranslated. Both were right in the two runs before it.

- `他没有权力做这个决定` can still become `权利` when that word is on screen. Both are common words with the same sound, and either can fit.
- Translate was only measured into English.
