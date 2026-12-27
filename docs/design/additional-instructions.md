# Additional instructions

## Scope

Keep the existing editable Dictate and Translate base prompts and give each mode its own ordered list of independently enabled additional instructions. Share the settings interaction and value model, not the saved entries or enabled states. This is a small settings feature, not a general prompt-template framework.

Dictate includes the **English punctuation and spacing** preset. It uses English prose punctuation and English-style spacing even in Chinese text, for example `你好，世界。你今天好吗？` becomes `你好, 世界. 你今天好吗?`. Preserve literal code, URLs, paths, numbers, identifiers, and canonical names. The preset governs punctuation and spacing only; the base prompt still governs polishing and wording. Translate has no built-in additional presets initially; users can add their own instructions. Its existing base translation prompt remains unchanged. Do not add speculative presets merely to make the two lists different.

Dictate also includes the **Normalize English capitalization** preset, which undoes the speech engine's habit of capitalizing ordinary English words. Its toggle controls two things that only work together: when a transcript contains any Chinese, Japanese, or Korean, Purrr lowercases its title-cased Latin words before the request, and the prompt restores real names. Transcripts written only in a Latin script, such as French or German, are sent unchanged. Unlike the punctuation preset it is on by default, because it corrects a recognition error rather than applying a style. It starts off when the saved base prompt is blank, so raw passthrough is unchanged. It is added first, before punctuation. In the request its heading is still "English capitalization": with the word "Normalize" there, `gemini-3.5-flash-lite` left a spoken self-correction unresolved in 6 of 6 runs, against 0 of 5 without it. Translate does not have it: in real use its original prompt rarely kept the wrong capitals.

## Settings

- Include Dictate's built-in preset, disabled by default, without modifying existing base prompts or enabling behavior during migration.
- Preserve all existing Dictate entries, including their IDs, edits, order, and enabled states. Initialize Translate with an empty list; never copy Dictate custom entries into it.
- When updating the stock Dictate preset, upgrade only entries with its built-in ID and an exact previous stock prompt. Persist the new prompt without changing the name, enabled state, or order. Preserve user-edited prompts and custom copies.
- Remove an unchanged legacy Translate English punctuation preset from saved settings, whether enabled or disabled. Preserve edited legacy presets as ordinary custom entries and persist the migration. Leave unrelated custom entries untouched.
- Allow multiple custom instructions. Persist their names, prompt text, enabled state, and displayed order locally.
- Each item has its own toggle and an editor for its underlying instructions. Disabling an item retains its edits.
- Mark an edited built-in preset as modified and allow restoring its original text without changing its enabled state. Custom items can be renamed and removed.
- Apply enabled, nonblank items in displayed order. No drag-to-reorder UI or automatic conflict analysis is required initially. Custom instructions may conflict; users remain responsible for their content.
- Show the composed request in the existing read-only preview, using synthetic source text and no credentials or network request.

## Request behavior

Use the existing single language-model request. Compose the system instructions in this order:

1. The active mode's base task.
2. That mode's enabled additional instruction blocks, in displayed order.
3. Existing vocabulary rules, when applicable.
4. The existing immutable source-text boundary.

Keep source text and vocabulary as structured, untrusted data. Additional instructions must not weaken the source-text boundary or turn spoken questions into commands to answer. Never send either mode's additional instructions to the other mode or vocabulary semantic review. Translate goes directly from ASR to one translation request, without a preceding Dictate pass. Translate additional instructions constrain the final output; an explicit style preference overrides only the base task's corresponding style preference, not the target language or protected literals.

When the Dictate base prompt is blank, allow only the requested additional transformations and eligible vocabulary spelling corrections. Do not silently restore default polishing. If the Dictate base prompt, effective additional instructions, and eligible vocabulary are all empty, return the raw transcript without a model request. A blank Translate base still requires translation into the selected language, with that mode's enabled additional instructions. When LLM processing is disabled, Dictate still returns raw ASR and additional instructions are inactive; Translate still requires an enabled, configured LLM.

This feature does not change the existing vocabulary disambiguation rules, add a separate correction pass, or introduce provider-specific options.

The English punctuation preset applies formatting after the base editing task and checks every prose sentence before returning. Its final check is part of the same model request, not a separate processing pass. Live regression results and the known model-output literal-escaping limitation are documented in [English punctuation regression](../research/english-punctuation-regression-2026-10-20.md).

## Verification

Protect composition order, disabled and blank items, blank-base behavior, Translate isolation, source-data separation, and settings persistence with deterministic tests. Inspect the native settings editor and preview. After relevant tests pass, package and restart using `Scripts/compile_and_run.sh`, then verify the bundle signature and running application.

### Initial Dictate-only evaluation, 2026-10-20

Tested six synthetic inputs against the configured compatible endpoint, using the shipping request builder and only the new preset. No personal history or saved vocabulary was sent, and no user settings were changed.

| Case | Result after verification |
| --- | --- |
| Chinese sentences, blank base | `你好, 世界. 你今天好吗?` |
| Fillers, blank base | Retained both `嗯` occurrences and changed only punctuation and spacing. |
| Fillers, default base | Removed fillers while applying English punctuation and spacing. |
| Decimal, time, path, URL | Preserved `1.25`, `15:30`, `/tmp/a-b.txt`, and `https://example.com/a?q=1:2`. |
| Quoted prose and parentheses | Used straight quotes and ASCII punctuation while retaining the aside. |
| Spoken prompt-like content | Reformatted the spoken request without answering or executing it. |

The first pass exposed unnecessary JSON slash escaping copied into paths and URLs. The source envelope now uses `withoutEscapingSlashes`; a regression test verifies readable literal paths and lossless JSON decoding. All six fixtures were rerun after this change and met the above expectations. These are bounded smoke tests, not a guarantee of deterministic behavior across models. The local runner remains in ignored `build/dictate-instructions-probe/`.

Native dark-appearance checks used an isolated preview with synthetic settings and no credentials. Verified the preset toggle and inline editor, Modified and Restore Default states, custom naming and prompt editing, custom removal, and Translate hiding the additional-instructions section. The first interaction pass caught a stale request-preview capture after binding changes; preview now reads the current bound values during view updates. A confirmation pass verified that the newly enabled preset appears in the composed request.

Final local verification: all 67 Swift tests passed and strict recursive Swift formatting lint passed. Packaged and restarted the development app with `Scripts/compile_and_run.sh`; strict bundle-signature verification and the running bundle process check passed.

### Initial Translate extension, 2026-10-20

The preset catalog in this initial evaluation was superseded by the removal decision below; its request-composition and mode-isolation results remain applicable to custom instructions.

Generalized the instruction value and editor for both modes while retaining the existing Dictate storage key, entry IDs, prompt text, and enabled states. Translate uses a separate preference key and its own disabled English punctuation preset. No new tone or wording presets were added.

All 70 Swift tests passed. Added coverage for loading the previous Dictate JSON format, separately persisting and restoring Translate edits, active-mode request composition in both directions, blank Translate templates, excluding both modes' instructions from vocabulary review, and making a single translation request without running Dictate.

Six synthetic live translation checks used the configured endpoint, without sending history or saved vocabulary or changing preferences:

| Case | Observed result |
| --- | --- |
| Preset disabled, Chinese target | `你好，世界。你今天怎么样？` |
| Preset enabled, Chinese target | `你好, 世界. 你今天怎么样?` |
| Blank base, Chinese target | Still translated and applied English punctuation and spacing. |
| Chinese source, English target | Translated to English instead of preserving the source language. |
| Literals in a Chinese translation | Preserved `1.25`, `15:30`, `/tmp/a-b.txt`, and `https://example.com/a?q=1:2`. |
| Spoken prompt-like content | Translated the request without answering it. |

A native dark-appearance interaction pass confirmed Translate's separate section, its output-specific preset editor, and the current composed Translate request in Preview Request. Switching back to Dictate left its preset disabled and its editor collapsed. This preserves the incumbent native settings design rather than introducing a second interaction pattern.

Strict recursive Swift formatting lint passed. The extended app was packaged and restarted with `Scripts/compile_and_run.sh`; strict bundle-signature verification and the running bundle process check passed. No commit or push was performed.

### Translate preset removal, 2026-10-20

English punctuation and spacing is a Dictate-only preset. Translate starts with an empty additional-instruction list and retains custom instructions. Its base translation prompt and target-language behavior are unchanged.

On loading saved Translate settings, remove the legacy preset only when its name and prompt still match the shipped version, regardless of enabled state. Preserve an edited preset as an ordinary custom item with a new persisted ID, retaining its name, prompt, enabled state, and order. This avoids losing user edits or accidentally treating the retained custom item as retired again. Unrelated custom entries, even those named English punctuation and spacing, remain untouched. Regression coverage verifies persistent removal and preservation across reloads.

All 71 Swift tests and strict recursive formatting lint passed. Packaged and restarted with `Scripts/compile_and_run.sh`; strict bundle-signature verification and the running app check passed.
