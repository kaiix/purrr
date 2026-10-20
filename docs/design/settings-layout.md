# Settings layout

## Behavior

- Keep API configuration directly visible. Do not introduce a disclosure group to solve a long form.
- Use a 620-point content width and limit each tab's preferred height to the current display's visible area, leaving room for window chrome.
- Bound the base prompt editor to 132 points. Long prompts scroll within the editor instead of continually pushing subsequent sections down.
- Keep a persistent native vertical scrollbar on the outer LLM form, including when macOS normally hides overlay scroll indicators. Scope this behavior to that form; do not change system preferences or nested text-editor scrolling.
- Allow overflow when API fields, prompts, and additional instructions do not all fit. The scrollbar must make the remaining content discoverable without requiring the user to enlarge the window.

## Implementation and verification

The existing grouped Form and settings navigation remain unchanged. A narrow AppKit marker configures the form's outer scroll view after attachment, without polling or global appearance overrides. It avoids repeating property writes when scroller settings already match.

Native dark-appearance verification confirmed that overflowing API and prompt content can scroll down to the additional-instruction controls with a visible scrollbar. The final treatment deliberately keeps API configuration expanded. All 72 Swift tests and strict recursive formatting lint passed; the AppKit regression test verifies that persistent form scrollers do not change nested editor scrolling. The development bundle was packaged and restarted, and its signature and running process were verified.
