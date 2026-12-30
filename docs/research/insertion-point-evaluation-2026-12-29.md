# Fitting dictations into existing text

Date: 2026-12-29, Asia/Singapore.

## Problem

Dictating "for example" before `apples, oranges, pears` produced `For example.apples, oranges, pears`. The request did not say what was already in the field, and the reply was trimmed, so it could not bring a space either.

## Setup

Synthetic sentences in English and Chinese, with `gemini-3.5-flash-lite` and `gemini-3.1-flash-lite`, reasoning effort `none`, one run per variant. Differences of one or two are noise.

## Reply formats

Each cell is the number of sentences whose inserted text was right, including the spaces at both ends.

| Variant | 3.5 | 3.1 |
| --- | --- | --- |
| Text with its own spaces | 20/23 | 19/23 |
| Text plus true or false for a space at each end | 18/23 | 17/23 |
| Existing text as one string with a cursor mark | 10/23 | 10/23 |
| Text plus the joined passage | 23/26 | 23/26 |
| Same, with neutral wording about capitals and periods | 36/42 | 37/42 |

- Asked for a separate piece, models often forgot the space at its end. In the joined passage they placed spaces correctly.
- Every passage in these runs repeated the existing text exactly, so the new text could be cut out by comparison.
- Saying that the first capital letter is "often wrong" made 3.5 lowercase complete sentences.

## Live run through the app

`InsertionPointEvaluationTests`, 26 sentences, once per model, leaving out failed requests: 24/26 on 3.5 and 22/24 on 3.1. Two of the sentences also carry on-screen guesses, and both models handled them.

`AccessibilityReader.textAroundSelection` returned the right text for an `NSTextView`, a web text area, and a web rich-text editor in WebKit.

## Missing space in Slack

With the English punctuation and spacing preset on, `大家可以先读一下.` was inserted directly before another Chinese sentence in Slack, without a space. Slack reported the cursor and both sides correctly. The model had joined the sentences without a space, as is normal in Chinese, or had written `。`.

- On 12 similar sentences, saying that the punctuation and spacing instructions also apply where the texts meet stopped 3.5 from writing `。`, but it still forgot one space. More wording about spacing made it turn periods into commas, and placing the preset last did not help. 3.1 mostly ignored the preset in every variant.
- Adding the space in code after an ASCII mark fixed every case, but was rejected: an imperfect join is preferred to a hardcoded rule. Only the prompt change was kept.
- Without the rule, the app's own request for a sentence like the one in Slack got no space in 8 of 8 tries on 3.5, and `。` in 2 of them.
- Live run through the app with 5 preset sentences added, leaving out failed requests: 26/31 on 3.5 and 21/26 on 3.1. This run still had the space rule. The misses were the wrong mark (such as `,` or `。` for `.`), a lowercase first word, a missing colon after `例如`, and changed wording on 3.1.

## Simpler instruction (implemented)

The rules about capital letters, periods, new sentences, and phrases were replaced with one instruction: write the complete passage and make its formatting correct as a whole. A partial run on 12 requests per model, changing only the prompt of the app's own requests:

| Reply | 3.5 | 3.1 |
| --- | --- | --- |
| Finished text and passage (implemented) | 11/12 | 7/12 |
| Passage only | 11/12 | 9/12 |

- The sentence like the one in Slack got its space in 6 of 6 tries on 3.5, against 0 of 8 before. The old format asked for "normal spacing", which Chinese does not have there.
- 3.1 still wrote `。` despite the preset, and translated a Chinese sentence into English twice when asked for both fields.
- Both fields are kept because the finished text is the fallback when the passage does not match, without a second request.
- Full live run through the app on 2026-12-30, 31 sentences, no failed requests: 27/31 on 3.5 and 21/31 on 3.1. On 3.5, all four preset sentences that join complete sentences got the right mark and space.
- All four misses on 3.5 kept the final period of the dictation inside a sentence, as in `我们需要买苹果。和香蕉。`. Repeated three times each, they failed 9 of 12 times. The earlier wording, which said that speech recognition writes every dictation as a complete sentence, had three of the four right in its one run.
- Implemented on 2026-12-30: one added sentence says that `source_text` was transcribed on its own, so its capitalization and punctuation may not fit. In a small run on 3.5, 9 of 10 answered requests were right, including the Slack-like sentence and complete sentences, which kept their periods. A stricter wording that named the capital letter and final period also got 9 of 10, on slightly different sentences. Neither reliably removed the period on 3.1.
- Full live run with this sentence, leaving out one failed request per model: 27/30 on 3.5 and 18/30 on 3.1. All five preset sentences were right on 3.5. The four earlier misses, over all tries with the sentence, were right 10 of 12 times on 3.5, against 4 of 15 repeats without it.
- The three misses on 3.5 were new: no mark after `例如`, and a period kept in `Please review the draft carefully. before the call.` and `把文件发给产品团队。，谢谢。`. Repeated up to three times each, they were right 4 of 8 times with the sentence and 5 of 9 without it, so the sentence is not the likely cause. `carefully` was the most stubborn: 0 of 3 with it and 1 of 3 without.

## Known limits

- `例如` before a Chinese list gets no colon on 3.5, and sometimes no mark at all.
- A short word or phrase put inside a sentence sometimes keeps the period from its transcript, more often on 3.1.
- The model may choose a comma where a colon would also fit, as in `For example, apples`.
- The existing text is never changed, so a capital letter after the cursor stays.
- If the cursor moves while the LLM is working, the text is fitted to the earlier place.
- With the English punctuation and spacing preset on, Chinese text next to Chinese punctuation sometimes keeps Chinese marks: 2 of 8 sentences on 3.5 and 3 of 8 on 3.1 ignored the preset. The existing text was still repeated exactly.
- Slack reports the cursor correctly. Other Chromium and Electron editors were not tested.
