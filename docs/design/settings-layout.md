# Settings layout

## Behavior

- Keep API configuration directly visible. Do not introduce a disclosure group to solve a long form.
- Use a 620-point content width and limit each tab's preferred height to the current display's visible area, leaving room for window chrome.
- Bound the base prompt editor to 132 points. Long prompts scroll within the editor instead of continually pushing subsequent sections down.
- Split connection and prompt tuning into separate LLM and Prompts tabs. LLM holds the switch, whether text is fitted into what is already there, API fields, model, and connection test, and fits without scrolling. Prompts holds one mode at a time: prompt, additional instructions, then what is also sent.
- Keep a persistent native vertical scrollbar on the outer Prompts form, including when macOS normally hides overlay scroll indicators. Scope this behavior to that form; do not change system preferences or nested text-editor scrolling.
- General holds Speech Recognition: an engine menu that says where audio goes, then only what configures the chosen engine. On this Mac shows one model row with its download, progress, and removal. Doubao IME has no options.
- Allow overflow when open instruction editors or several custom instructions do not fit. The scrollbar must make the remaining content discoverable without requiring the user to enlarge the window.

## Implementation and verification

Settings keeps native grouped Forms and its segmented tab control. A narrow AppKit marker configures the form's outer scroll view after attachment, without polling or global appearance overrides. It avoids repeating property writes when scroller settings already match.

With every instruction closed, the Dictate page fits at its default height; opening an editor makes it scroll with a visible scrollbar. The final treatment deliberately keeps API configuration expanded. All 72 Swift tests and strict recursive formatting lint passed; the AppKit regression test verifies that persistent form scrollers do not change nested editor scrolling. The development bundle was packaged and restarted, and its signature and running process were verified.
