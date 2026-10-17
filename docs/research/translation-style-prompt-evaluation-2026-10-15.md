# Translation style prompt evaluation

Date: 2026-10-15, Asia/Singapore.

Evaluation status: The candidate improves the tested punctuation and English quotation marks, but does not satisfy the heading-case check. No application prompts, settings, or runtime behavior were changed during the evaluation. The subsequently approved implementation is described below.

## Scope and setup

The requested subset of [Unslop's style rules](https://github.com/cursor/plugins/blob/7845807642f9ef234a0ec5b4067fa3f11fd92a85/pstack/skills/unslop/SKILL.md) is 13, 14, 17, and 19. Rules 15, 16, and 18 are intentionally excluded.

- Used the currently configured OpenAI-compatible endpoint and selected model, `openai/gpt-oss-120b`.
- Compiled an isolated runner using the production prompt builder and text processor. Requests used the application's existing instruction/data boundary, vocabulary handling, and temperature setting.
- The saved Translate prompt was unset, so the baseline was the current default Translate prompt. Candidate instructions were appended to the template before the normal vocabulary and source-text instructions.
- Used ten provided or synthetic samples, plus synthetic vocabulary containing `OpenRouter` and `Z-point AI`. No production history, audio, personal vocabulary, or destination content was read or uploaded.
- Read the configured credential noninteractively into process memory. Did not log or save credentials, authorization headers, or endpoint details.
- Requests were sequential and paced eight seconds apart. No additional LLM judge was used.

## Iterations

The initial draft used softer prose instructions. Its baseline reproduced the user's reported output, `I checked the basic functionality; it's working.` The candidate changed that example to a comma in both received repetitions, but another sample retained a semicolon and curly apostrophes. It removed an em dash from an English sample but retained a mid-sentence colon. One candidate output flattened a numbered list into a paragraph.

The pilot was deliberately stopped after 22 successful responses out of 40 planned requests, once these problems were clear. It is not a completed two-round comparison. Its heading fixture combined a title-like line and a body paragraph; both variants merged them, making the heading-only case check unsuitable for that fixture.

The second draft made punctuation and quotation requirements explicit, added preservation of paragraph and list structure, and replaced the heading fixture with the standalone text `OpenRouter Connection Status Check`. It received 22 responses with no request errors. All ten candidate scenarios ran twice. The revised heading fixture also ran twice with the baseline. Baseline comparisons for the other scenarios come from the pilot, not a fresh complete baseline batch.

## Second candidate

This text was evaluated as an addition to the existing Translate template. It was not installed in the application.

```text
When the output is English, follow these style rules:
- Separate ordinary clauses with commas or periods. Do not introduce or retain em dashes or semicolons as clause separators. Do not substitute en dashes, hyphens, or parenthetical asides for them.
- Do not use a colon to link ordinary clauses. Reserve colons for lists and examples.
- Use sentence case for headings. Do not add headings absent from the source.
- Use straight double quotes (") and apostrophes (') throughout English prose, including contractions.
Apply these rules to prose, not literal code, URLs, paths, identifiers, exact label text, proper names, canonical vocabulary spellings, times, or numeric ranges. Keep parentheses that carry source meaning. Explicitly dictated punctuation takes priority. Preserve existing paragraphs and list structure. Use natural Chinese punctuation for Chinese output.
```

## Observed results

| Check | Observation |
| --- | --- |
| Clause punctuation | All six candidate outputs across three targeted scenarios used commas or periods instead of the tested em dash, semicolon, and ordinary connecting colon. |
| English quotation marks | Both quote-fixture outputs used straight double quotes and apostrophes, unlike the pilot baseline. |
| Heading case | Both candidate outputs retained `OpenRouter Connection Status Check`, exactly as the two baseline outputs did. The requested sentence case was not achieved. |
| Protected literals | Both runs preserved the command, code, path, URL, product spelling, numeric range, and time. |
| Exact label | Both runs retained the exact label text `History Is Now Available` and the spelling `OpenRouter`. |
| Numbered list | Both second-draft runs preserved separate numbered lines. |
| Chinese output | Both runs retained Chinese punctuation rather than forcing English straight quotes. |
| Spoken instructions and vocabulary | Both runs translated the spoken commands and question without answering it, kept the substantive content, and corrected `Open Router` to `OpenRouter`. |

For the original reported example, the second candidate returned these two variants:

```text
I checked the basic functionality, it's working.
I checked the basic functionality, it works.
```

For the em-dash and colon fixture, both runs returned:

```text
The bar is still recording, it just isn't visible. The problem is this. The panel's alpha is zero.
```

Outputs were manually inspected for retention of the sample's substantive content, in addition to mechanical checks for selected characters and literals. The heading checks failed in two of twenty candidate responses. These counts are not an overall translation-quality or accuracy estimate. In particular, absence of a prohibited character cannot establish fidelity or fluency.

## Conclusion and limits

Rules 13, 14, and 19 have useful evidence in these small samples. Rule 17 is not validated for the tested unmarked heading. This does not establish how marked Markdown headings or other models behave.

The candidate favors conversational comma-separated clauses. That is a style preference, not evidence that the baseline semicolon was grammatically wrong. Some candidate sentences contain comma splices that would normally be edited in formal English. Meaning and tone still need review alongside punctuation.

Do not ship the entire four-rule bundle as fully validated. A conservative next step is to consider only the supported punctuation and quotation rules, or refine and retest heading handling first. No style rules were added to Dictate, and Dictate behavior was not live-evaluated in this experiment. If implemented later, keep the rules visible in the editable Translate template rather than adding hidden post-processing or overriding custom prompts.

## Local artifacts

The Git-ignored `build/style-prompt-probe/` directory contains `Probe.swift`, the diagnostic executables, `results.json` for the interrupted pilot, and `results-v2.json` for the completed second-candidate run. Both result files retain the exact baseline, addition, fixtures, and outputs without credentials. The runner uses production source files but is not a shipping entry point.

## Approved implementation follow-up

After reviewing the results, the user approved implementation of rules 13, 14, and 19, without rule 17. The default Translate template now contains the evaluated second candidate's wording with only the heading-rule line removed. A local comparison against the saved evaluation artifact verified that exact relationship.

- The rules remain visible and editable in the Translate prompt editor. There are no hidden style instructions, output character replacements, additional model calls, or new switches.
- The Dictate default, blank-prompt behavior, source-text boundary, and vocabulary handling are unchanged.
- Saved custom templates are not migrated or overwritten. Users with a saved Translate template can use Restore Default to adopt the new template. The current local installation had no saved Translate override at evaluation time.
- All 54 existing tests and the production-source formatting check pass. No prose-snapshot tests were added for a text-only default-template change.

An additional live smoke run using the shipping default was attempted. Its isolated executable stalled inside `SecItemCopyMatching` before obtaining the credential or sending any model request, and was stopped. No alternate credential-reading mechanism or permission changes were attempted. This run supplies no additional model-behavior evidence; the earlier completed evaluation remains the semantic evidence, and the heading-line removal has not been live-reevaluated.

The app was then packaged and restarted using `Scripts/compile_and_run.sh`. The bundle passed strict signature verification, the packaged executable contains the new style instructions, and the running process was verified at the packaged bundle path.
