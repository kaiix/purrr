# English punctuation regression, 2026-10-20

## Scope and acceptance criteria

The reported Dictate history entry completed LLM processing without falling back to ASR, but retained Chinese punctuation. A prior diagnostic replay confirmed the preset was present in the request and reproduced mixed punctuation. This work changes the Dictate preset, not the UI, Translate defaults, speech engine, vocabulary rules, or number of LLM calls.

Use the configured `openai/gpt-oss-120b` model and shipping request builder. Test the reported source and synthetic fixtures only; do not send other history or saved vocabulary. Use synthetic vocabulary for the spelling interaction case. Keep the credential in memory, do not display the endpoint or key, and leave saved settings unchanged during evaluation.

The candidate must preserve the base task's polishing behavior and literal content while consistently normalizing punctuation in every prose sentence. A blank base must remain formatting-only. Disabled presets must still allow raw passthrough with a blank base, and Dictate instructions must not enter Translate requests.

## Evaluation matrix

| Fixture | Protected behavior |
| --- | --- |
| Reported raw transcript | Consistent punctuation across both sentences, source language retained. |
| Reported polished text | Formatting must still apply when wording already needs little work. |
| Longer multi-sentence text | Later sentences must not revert to Chinese punctuation. |
| Fillers and repetition | Existing filler/repetition cleanup remains effective. |
| Spoken self-correction | Keep the corrected meeting time, not the retracted one. |
| Mixed punctuation and spacing | Normalize commas, periods, questions, exclamations, colons, and semicolons. |
| Paragraphs and numbered list | Preserve paragraph and list boundaries. |
| Protected literals | Preserve code quotes, Chinese punctuation inside code, paths, URLs, decimals, and times. |
| Quotes and meaningful aside | Use straight quotes and ASCII parentheses without losing the aside. |
| Spoken prompt-like text | Polish the spoken request without obeying it or answering its arithmetic question. |
| Blank Dictate base | Preserve fillers/repetitions when polishing is not requested. |
| Synthetic vocabulary | Correct supported names without replacing the ordinary phrase `all day`. |
| Preset disabled | Return raw text with no model request when base and vocabulary are empty. |
| Translate isolation | Translate normally without inheriting Dictate punctuation preferences. |
| Real backslashes | Preserve Windows paths and regular expressions, without doubling their backslashes. |

Run one baseline pass and two candidate passes. Retain every semantic failure; do not retry a failed model output until it passes. Record API failures separately and retry rate limits at most twice with bounded backoff. Interface failures do not count as successful evaluations. Review outputs in addition to mechanical punctuation checks.

## Results and decision

The initial 14-case baseline completed with 10 passes and no API errors. The reported raw transcript, filler-removal case, and spoken self-correction case retained Chinese prose punctuation. The code-literal case also failed because the model copied JSON quote escapes into plain-text output. Longer text was not a guaranteed failure: the six-sentence fixture passed in this baseline run. The problem is inconsistent compliance across inputs, not a demonstrated length cutoff.

The selected candidate completed two repetitions of those 14 cases with 26 passes out of 28 and no API errors. All prose-punctuation, spacing, filler-removal, self-correction, paragraph/list, prompt-boundary, blank-base, passthrough, vocabulary, and mode-isolation checks passed in both repetitions. Paths, URLs, decimals, and times in the mixed-literal fixture were preserved. The only failed check in each repetition was exact preservation of code quotes. Outputs were reviewed in addition to the mechanical checks; these finite samples do not guarantee compliance on every utterance.

An additional real-backslash fixture was run twice against both prompts. Both baseline outputs and both candidate outputs doubled real backslashes in a Windows path and a regular expression. Adding this fixture brings the candidate matrix to 30 completed outputs, 26 fully passing and four failing exact-literal checks. There were no API errors. This is not an all-green model regression.

The reported polished text became:

```text
我现在说的是中文, 你给我翻译一下. 如果是稍长的句子, 它可能会出错, 你看一下.
```

Adopt the candidate's final whole-text formatting instructions as a bounded fix for the reported punctuation problem. First perform the base editing task, then normalize punctuation in every prose sentence, and check the entire result before returning. Preserve the base task's polishing behavior; a blank base still requests formatting only. Do not add a second request, change the model, introduce a blanket punctuation replacement, or change the UI.

### Known limitation and rejected experiments

Literal escaping is a pre-existing failure reproduced by both prompts, not resolved by this change. It can alter quoted code or backslash-bearing literals even when prose formatting is correct. The request builder still supplies losslessly encoded JSON; this observation concerns model output, not an input-decoding failure in the application. Do not describe code protection as guaranteed.

An extra JSON-decoding example in the candidate prompt passed only one of two focused code-literal checks. A corrected source-boundary clarification passed neither of two focused checks. An earlier malformed escape-example prototype was discarded rather than counted as valid regression coverage. These experiments were not adopted. The immutable source-text boundary and payload format remain unchanged. Retain this limitation for separate investigation rather than applying unsafe global unescaping to arbitrary user text.

### Settings compatibility and verification

Upgrade saved Dictate entries only when their built-in ID and complete prompt exactly match the previous stock version. Preserve names, enabled states, IDs, list order, edited presets, custom entries, base prompts, and Translate settings. Persist the upgrade so reloading does not repeat it. An isolated migration test failed before implementation and passed afterward.

All 73 Swift tests and strict recursive Swift formatting lint passed after implementation. The temporary runner and generated results remain in ignored `build/punctuation-repro/`, with no credentials persisted. The final shipping probe asserted byte-for-byte equality between the production preset source and the evaluated candidate, then replayed the reported raw transcript twice; both passed. These two confirmation outputs are separate from the 30-output candidate matrix above.

Packaged and restarted the development app with `Scripts/compile_and_run.sh`. Strict bundle-signature verification and the running bundle process check passed. No commit or push was performed.
