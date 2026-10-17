# Vocabulary disambiguation evaluation

Date: 2026-10-17, Asia/Singapore.

Status: Completed the primary 51-request comparison. Candidate 3 is the recommended minimal prompt change, with the limits below. An additional single-edit learning follow-up could not obtain the Keychain credential within its timeout and sent no model requests. No application prompts, saved settings, or vocabulary entries have been changed by this experiment.

## Problem and acceptance criteria

The observed processing failure is `CTRL` becoming `iCTRL` after speech recognition. History shows that `iCTRL` was legitimately learned from a product-name correction, but a later processing request applied it to an ambiguous technical abbreviation. The user explicitly clarified that ordinary `control` must not become a personal vocabulary entry. Adding that ordinary word as a competing canonical spelling is not an acceptable fix.

Evaluate processing and learning independently:

- Preserve ordinary words, conventional abbreviations, and keyboard labels instead of forcing similar vocabulary names onto them.
- Preserve distinctions when a sentence contains both an ordinary word and a product name, or discusses recognition errors.
- Continue correcting supported product mentions, including split words and previously unseen spelling variants.
- Reject ordinary-word restoration as `ordinary_edit` during learning, even if the original fragment resembles an existing product name.
- Continue recognizing legitimate product-name corrections, including lowercase names and punctuated recognition evidence.

These are semantic checks on named fixtures, not an overall accuracy estimate.

## Setup

- Use the configured OpenAI-compatible endpoint and selected `openai/gpt-oss-120b` model. Do not switch providers or models.
- Compile an isolated Swift runner with the production prompt builder, candidate extractor, semantic-review encoder/decoder, and current saved/default task templates. Do not alter production source to inject a candidate.
- Replace only the fixed vocabulary instructions in candidate processing requests. Append the candidate ordinary-word exclusion to the existing learning instructions. Keep the existing JSON instruction/data boundary.
- Send the same Chat Completions message structure, `temperature: 0`, and nonstreaming mode as Purrr. The diagnostic transport omits provider error bodies and does not perform the application's temperature-rejection fallback.
- Use the user-provided problem text and synthetic fixtures and vocabulary. Do not send audio, a full history export, or the saved vocabulary list.
- Obtain the configured credential through the normal Keychain API into process memory only. The initial noninteractive five-second check timed out before any model request. The subsequent user-authorized normal access succeeded. Do not print or persist credentials, authorization headers, or endpoint details, or programmatically change Keychain access permissions.
- Pace sequential requests eight seconds apart. Preserve partial results and distinguish errors, incomplete pilots, and completed runs.
- Use literal checks for selected spellings and exclusions, then inspect the outputs for the intended distinction. No additional model judge is used. In particular, a substring check for `CTRL` alone cannot establish correctness because `iCTRL` contains it; the exclusion and semantic inspection are required.

This approach follows the task-specific comparisons and human review described in [OpenAI Docs evaluation best practices](https://developers.openai.com/api/docs/guides/evaluation-best-practices). No Evals platform service is used.

## Iterations

### Pilot 1: add a general warning

Append a disambiguation-priority paragraph to the current vocabulary rules. The paragraph asks the model to preserve meaningful common words and conventional abbreviations and not to infer an entity from phonetic similarity alone.

The candidate still changed `CTRL` to `iCTRL` in both the reported Chinese technical sentence and its English translation. The pilot was stopped early and rejected. It did not evaluate the learning candidate or complete the planned fixture set.

### Pilot 2: replace conflicting correction priorities

Replace the vocabulary block rather than append another warning to its canonical-spelling priority. State preservation, supported same-entity correction, and ambiguity handling in explicit priority order. This draft included an example very close to the reported technical sentence and therefore was not accepted as sufficient generalization evidence. It was stopped before completing the planned fixture set.

### Candidate 3: remove the sentence-specific example

Keep the ordered rules but remove the example containing `C0`. Keep one representative ordinary-word/product contrast, not a phrase-specific replacement list. Add held-out `URL` versus `cURL` scenarios that are not named in the candidate instructions.

The processing set has 16 fixtures, with the baseline once and the candidate twice. Eight learning fixtures are submitted as a batch, once for the baseline and twice for the candidate. Learning snippets are generated by the production candidate extractor before the review request, so the experiment uses its real bounded before/after contexts rather than unconstrained full sentences. All 51 planned model requests completed without request or decoding errors.

## Observed results

The candidate's 32 processing outputs passed the selected spelling/exclusion checks. Inspection of those outputs confirmed the intended distinctions and retention of the short fixtures' substantive content. This is not a general polishing or translation-quality assessment.

| Processing check | Baseline, one repetition | Candidate, two repetitions |
| --- | --- | --- |
| Ordinary words/abbreviations, no forced similar product | 7 of 9 preserved the intended non-product referent | 18 of 18 preserved it |
| Supported named-entity corrections | 6 of 6 corrected the intended name | 12 of 12 corrected it |
| Name and ordinary word in the same sentence | 1 of 1 kept both distinct | 2 of 2 kept both distinct |

The baseline turned `CTRL` into `iCTRL` in the reported Chinese technical sentence and in its English translation. The candidate kept `CTRL` in both repetitions of both modes. It also preserved ordinary `control` as a verb, a keyboard label, and a bare correction-only input. Supported `iControl` project mentions still became `iCTRL`; `Open Router`, `Typless`, and `aw day` still received their intended canonical spellings.

For the held-out contrast, both variants preserved `URL` in an HTTP-address sentence and corrected the explicitly identified `sea URL` HTTP client to `cURL`. These cases are useful negative and positive regression controls, but do not establish superiority over the baseline on those particular inputs.

The baseline passed only 13 of 16 literal processing checks, but it would be misleading to count all three failures as the reported overcorrection bug. The third literal failure was `CTRL` becoming `control` when both `iCTRL` and `control` were supplied as vocabulary. This did not introduce the wrong product and is semantically acceptable for the present objective. Adding `control` as a competing entry is still not the chosen solution: it is an ordinary word that the user does not want collected. The candidate preserved `CTRL` even with that diagnostic counter-entry.

| Batch learning check | Baseline, one repetition | Candidate, two repetitions |
| --- | --- | --- |
| Restore ordinary `control`, including keyboard and verb contexts | 3 of 3 returned `ordinary_edit`, term null | 6 of 6 returned `ordinary_edit`, term null |
| Switch to a different product | 1 of 1 returned `ordinary_edit` | 2 of 2 returned `ordinary_edit` |
| Correct a real product name | 3 of 4 approved the intended term | 8 of 8 approved the intended term |

The baseline's missed name was `IPM、iOS Device` to `appium-ios-device`, which it classified as an ordinary edit in this batch. The candidate approved it in both repetitions. This is an observed accompanying outcome, not proof that the new ordinary-word exclusion caused or guarantees better compound-name recognition.

Crucially, the historical false collection of `control` did **not** reproduce in this batch with the baseline. Both variants rejected all three ordinary-word restorations. The candidate is therefore supported as an explicit policy clarification, not as a demonstrated improvement from a reproduced learning failure in this experiment.

### Single-edit follow-up and limits

The live automatic-learning path often reviews one new candidate, while the completed experiment reviewed eight together. A follow-up was prepared for the real bounded feedback snippet, a keyboard example, and a legitimate `iControl` project correction, each submitted alone to both variants twice. Its separate process timed out obtaining the Keychain credential before sending a request. It supplies no model-behavior evidence; batch results must not be represented as validation of single-candidate automatic learning.

Other limits: the baseline ran once in the completed comparison; candidate repetitions at temperature zero were mostly identical and are not independent statistical evidence. The set is small and selected for this incident, most vocabulary lists are short, and arbitrary custom templates, other models, long transcripts, and large or heavily conflicting dictionaries were not evaluated. The results do not guarantee absence of future false corrections or false collections.

## Recommended implementation scope

Use Candidate 3's tested rules as the minimal first fix, preserving the distinctions and validation limits above:

1. Replace the fixed vocabulary-correction block with the validated priority rules. Preserve user task templates, the source-text boundary, and the existing single processing request.
2. Clarify that ordinary corrected words are excluded from learning. A product-looking original fragment must not automatically make the corrected expression a named entity.
3. Remove only the identified accidentally learned ordinary `control` entry during the approved implementation, not as a counterweight to `iCTRL`. Do not delete the legitimate `iCTRL` product name, globally purge other vocabulary, or retroactively rewrite history. The experiment has not performed this cleanup.
4. Do not introduce an alias list, word-specific replacement code, another switch, an additional LLM pass, or a Doubao configuration change for this problem.

The priority is: preserve a meaningful ordinary expression; otherwise correct a context-supported mention of the same named entity; preserve the source when ambiguous. Canonical spelling wins only after the referent is established, not merely because vocabulary contains a near-sounding word. The learning clarification independently checks whether the corrected expression is worth collecting at all, rather than treating the existence of a correction as evidence of a name.

Retain the fixture suite for subsequent model or prompt changes. A single-edit follow-up and a live application smoke test remain appropriate implementation checks. This is an evaluation and implementation proposal, not a shipped fix; there was no application rebuild or restart for this isolated experiment.

## Local artifacts

The Git-ignored `build/vocabulary-boundary-probe/` directory retains the isolated runner, executables, and `results-v1.json`, `results-v2.json`, and `results-v3.json`. Result files capture the exact task templates, candidate instructions, fixtures, outputs, checks, errors, and request timings without credentials or endpoint details. The first two files are incomplete pilots, not acceptance evidence for a complete run. `SingleProbe` and the runner's `--single-learning-only` option retain the blocked follow-up procedure; no single-edit results file was produced because credential access did not complete.
