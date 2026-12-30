# Additional instructions

Why Dictate and Translate have a list of switchable instructions besides the base prompt. The presets and the request are built in `AdditionalInstruction.swift` and `TextProcessingPrompt.swift`; View Prompt in Settings shows the result.

- **Small on purpose.** This is a list of switches with text, not a prompt-template framework. There is no reordering and no conflict detection; users are responsible for what they write.
- **One request.** Instructions join the mode's single LLM request, and never reach the other mode or vocabulary review. Translate does not run Dictate first.
- **Separate lists.** Dictate shapes the user's own words, while Translate shapes the output. An instruction can override a style preference of the base prompt, never the target language or the boundary that keeps spoken text from being obeyed.
- **A blank base prompt is a choice.** Dictate then does only what is switched on, without quietly restoring polishing, and returns the raw transcript when nothing is. Translate still translates.
- **Never lose user edits.** An update replaces a preset's text only when it still matches an earlier stock version exactly.

## Presets

**Normalize English capitalization** is on by default because it corrects a recognition error: the speech engine capitalizes ordinary English words and has no setting for it. The switch controls two steps that only work together, lowercasing the source and asking the LLM to restore real names. It starts off when the base prompt is blank, so raw output stays raw. See the [casing evaluation](../research/english-casing-evaluation-2026-12-25.md).

**English punctuation and spacing** is off by default because it is a style. It must leave wording and literals alone. See the [punctuation regression](../research/english-punctuation-regression-2026-10-20.md).

Both are only for Dictate. In real use, Translate's prompt rarely kept the wrong capitals, and its punctuation preset was removed. Do not add presets just to make the lists match.

The first live checks are in [the 2026-10-20 evaluation](../research/additional-instructions-evaluation-2026-10-20.md).
