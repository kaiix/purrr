# Additional instructions evaluation, 2026-10-20

Moved from the design notes. The Translate preset tested in the second section was then removed; see the last section.

## Initial Dictate-only evaluation, 2026-10-20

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

## Initial Translate extension, 2026-10-20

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

## Translate preset removal, 2026-10-20

English punctuation and spacing is a Dictate-only preset. Translate starts with an empty additional-instruction list and retains custom instructions. Its base translation prompt and target-language behavior are unchanged.

On loading saved Translate settings, remove the legacy preset only when its name and prompt still match the shipped version, regardless of enabled state. Preserve an edited preset as an ordinary custom item with a new persisted ID, retaining its name, prompt, enabled state, and order. This avoids losing user edits or accidentally treating the retained custom item as retired again. Unrelated custom entries, even those named English punctuation and spacing, remain untouched. Regression coverage verifies persistent removal and preservation across reloads.

All 71 Swift tests and strict recursive formatting lint passed. Packaged and restarted with `Scripts/compile_and_run.sh`; strict bundle-signature verification and the running app check passed.
