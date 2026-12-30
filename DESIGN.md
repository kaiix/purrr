---
name: Purrr
description: A quiet native macOS transcription utility built around immediate proof of life.
colors:
  accent: "AccentColor"
  brand-mark: "#b5521b"
  surface: "Canvas"
  text-primary: "CanvasText"
  text-secondary: "GrayText"
  separator: "color-mix(in srgb, CanvasText 10%, transparent)"
  status-success: "light-dark(#34c759, #30d158)"
  status-warning: "light-dark(#ff8d28, #ff9230)"
  status-error: "light-dark(#ff383c, #ff4245)"
  on-status: "#ffffff"
typography:
  headline:
    fontFamily: "-apple-system, BlinkMacSystemFont, system-ui, sans-serif"
    fontSize: "28px"
    fontWeight: 700
  body:
    fontFamily: "-apple-system, BlinkMacSystemFont, system-ui, sans-serif"
    fontSize: "13px"
    fontWeight: 400
  status-primary:
    fontFamily: "-apple-system, BlinkMacSystemFont, system-ui, sans-serif"
    fontSize: "14px"
    fontWeight: 600
  status-secondary:
    fontFamily: "ui-rounded, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: "11px"
    fontWeight: 500
  shortcut:
    fontFamily: "ui-rounded, -apple-system, BlinkMacSystemFont, sans-serif"
    fontSize: "13px"
    fontWeight: 500
rounded:
  strip: "999px"
  circular: "999px"
spacing:
  micro: "3px"
  compact: "8px"
  inline: "14px"
  control: "18px"
  section: "20px"
  window: "24px"
components:
  transcription-strip:
    backgroundColor: "rgba(9, 9, 10, 0.98)"
    textColor: "#ffffff"
    typography: "{typography.status-secondary}"
    rounded: "{rounded.strip}"
    padding: "6px 8px"
    height: "40px"
    width: "136px"
  status-glyph:
    backgroundColor: "{colors.accent}"
    textColor: "{colors.on-status}"
    rounded: "{rounded.circular}"
    height: "28px"
    width: "28px"
  key-binding-chip:
    typography: "{typography.shortcut}"
    rounded: "6px"
    height: "24px"
  grouped-field:
    textColor: "{colors.text-primary}"
    typography: "{typography.body}"
  permission-row:
    textColor: "{colors.text-primary}"
    typography: "{typography.body}"
  history-row:
    textColor: "{colors.text-primary}"
    typography: "{typography.body}"
    padding: "10px 0"
---

# Design System: Purrr

## Overview

**Creative North Star: "The Native Proof Strip"**

Purrr is a quiet macOS utility whose visual job is to prove that voice input is alive, progressing, and safe. The system is restrained, compact, and operational: native charcoal or system surfaces, familiar controls, SF Symbols, and concise state language keep the interface subordinate to the user's current work.

Expression comes from one precise signature component and from the quality of state communication, not from a decorative brand layer. Utility windows remain conventional and appearance-adaptive; an opaque charcoal capsule is reserved for the floating transcription strip. Motion is functional and scarce.

**Key Characteristics:**

- Native macOS controls and semantic colors
- Dense grouped utilities with clear hierarchy
- One elevated charcoal control capsule for live transcription
- SF Symbols paired with textual state evidence
- Motion limited to waveform, native progress feedback, and brief strip transitions

## Colors

The palette follows macOS appearance and accent settings; color communicates state rather than brand decoration.

### Primary

- **System Accent** (`{colors.accent}`): Marks the active recording mode, waveform activity, retry activity, focus, and selected native controls. It follows the user's macOS accent rather than imposing a Purrr-specific hue.

### Neutral

- **System Surface** (`{colors.surface}`): Provides the appearance-adaptive foundation for Settings, History, menus, and native fields.
- **Primary Ink** (`{colors.text-primary}`): Carries headings, labels, transcript content, and primary status copy.
- **Secondary Ink** (`{colors.text-secondary}`): Carries supporting explanations, timestamps, elapsed time, and low-priority metadata.
- **Quiet Separator** (`{colors.separator}`): Divides native groups and major regions without creating boxed layouts.

### Semantic Status

- **Success Green** (`{colors.status-success}`): Confirms completed delivery, granted permissions, and successful connections.
- **Attention Orange** (`{colors.status-warning}`): Marks permission action, shortcut warnings, and raw fallback results.
- **Recovery Red** (`{colors.status-error}`): Marks failures and destructive actions.
- **Status White** (`{colors.on-status}`): Keeps symbols legible inside filled status glyphs.

### Named Rules

**The System Owns Appearance Rule.** Use semantic colors so light mode, dark mode, increased contrast, and the user's accent remain authoritative.

**The Tinted Symbol Rule.** In windows, put a semantic status color on the symbol and keep the words beside it in primary ink (`StatusLabel`). Orange and green text is too faint on light surfaces.

**The Status, Not Decoration Rule.** Accent, green, orange, and red exist to communicate interaction or state; do not spread them across passive surfaces.

## Typography

**Display Font:** macOS system sans (`{typography.headline}`)
**Body Font:** macOS system sans (`{typography.body}`)
**Label Font:** macOS rounded system face for time and shortcut evidence (`{typography.status-secondary}` and `{typography.shortcut}`)

**Character:** Typography is platform-native, compact, and factual. Weight changes establish hierarchy; custom typefaces, display treatments, and ornamental tracking are outside the system.

### Hierarchy

- **Headline** (`{typography.headline}`): Reserved for a substantial utility view that has no title bar naming it. No current surface uses it.
- **Body** (`{typography.body}`): Forms, transcript text, labels, and explanatory copy.
- **Primary Status** (`{typography.status-primary}`): The current action or outcome in compact live-status surfaces.
- **Secondary Status** (`{typography.status-secondary}`): Elapsed time, instruction, countdown, or completion evidence below a primary status.
- **Shortcut Label** (`{typography.shortcut}`): Recorded key combinations and shortcut-capture prompts.

### Named Rules

**The Say What Helps Rule.** Copy is plain and as short as it can be while still saying what happened and what to do next. Technical detail goes to the log. Say shortcut, not key; use curly apostrophes, American spelling, and Couldn’t rather than could not.

**The Earn Its Place Rule.** Text beside a control appears only when it tells the user something the control does not, at the moment they need it: a problem, a consequence they would not expect, where their data goes, or data that will disappear. Do not restate a label, describe the normal state, reassure, or explain how the app works inside. Prefer a clear label, a placeholder, or a tooltip to a permanent line.

**The Native Voice Rule.** Use system typography and sentence case; hierarchy comes from weight, semantic style, and spacing rather than display typography.

## Layout

Use native macOS layout behavior and the compact spacing scale in frontmatter. Group related settings in system Forms and Sections; separate major utility regions with dividers; align row actions on the trailing edge. Reserve generous window padding for page-level hierarchy and compact gaps for status, metadata, and inline actions.

The floating strip is a fixed 136-by-40-point status component across Dictate, Translate, processing, success, and failure. A stable frame prevents modes and state transitions from appearing to be unrelated controls. It is centered 12 points above the active screen's usable lower edge, keeping it close to the screen boundary without allowing a persistent Dock to cover it. Settings and History use resizable native windows and should not adopt dashboard grids or web-style breakpoint behavior.

**The Group Before Chrome Rule.** Establish hierarchy with native grouping, alignment, and whitespace before introducing any new container or border.

## Elevation & Depth

The system is flat and tonal by default. Standard windows rely on native title bars, grouped surfaces, separators, and system materials. The transcription strip uses an opaque charcoal surface and a fine inset border so it remains legible over light and dark applications. It is lifted by a soft drop shadow drawn in a separate click-through window beneath it, so the shadow is never clipped by the panel's bounds and its halo never intercepts clicks.

### Named Rules

**The One Floating Surface Rule.** Custom charcoal treatment belongs only to voice-session feedback: the live transcription strip and the brief vocabulary-added notice that follows editing. Settings and History retain native system surfaces.

## Shapes

Shapes stay inside macOS conventions. The transcription strip uses a true capsule (`{rounded.strip}`); compact state symbols and recording actions use circles (`{rounded.circular}`). Buttons, text fields, toggles, lists, forms, alerts, tabs, and windows keep their native shapes and control metrics instead of receiving a custom radius system.

## Brand Mark

The Purrr mark unifies three ideas in one compact symbol: a wide, low tabby head seen from behind (pointed ears, domed crown, full cheeks), a subtle lower-left speech tail, and Purrr's asymmetric voiceprint worn as the tabby's head stripes. The voiceprint has five bars in the app icon, where the waveform should be explicit, and three bars at 32 px and below and in the menu bar, where space is tight. The bars are straight, equal in width and spacing, and share one horizontal center line so they read as a sound wave; tapered cheek stripes stay visually distinct from them. Together they express spoken input becoming delivered text with Purrr's quiet feline identity, without decorative eyes, nose, whiskers, microphones, or extra badges.

The app icon renders the feline speech silhouette in ginger (`#FFC582` to `#F2A65E`) with flat russet (`{colors.brand-mark}`) voiceprint bars and cheek stripes on a restrained graphite macOS squircle tile. The 32 px app icon uses a three-bar variant with pixel-aligned bars (`Assets/PurrrAppIcon-32.svg`). The 16 px app icon uses separate pixel-aligned artwork (`Assets/PurrrAppIcon-16.svg`) with a larger head, no speech tail, and one-pixel cheek marks so the three bars stay distinct. The menu bar uses the same silhouette, without cheek stripes, as a compact monochrome template image (`18 × 17` pt) with negative-space bar cutouts, each 2 pt wide with 2 pt gaps and aligned to whole points, so all three bars, both ears, and the speech tail remain crisp at 16–18 points across light and dark menu bars. It must remain a template image and follow the system menu bar appearance rather than retaining fixed brand color.

## Components

### Buttons

- **Shape:** Use native bordered, borderless, or destructive button styles as the action context requires.
- **Primary:** Purrr has no custom filled brand button. Let macOS provide emphasis and accent behavior.
- **Hover / Focus:** Preserve native pointer, keyboard, focus-ring, disabled, and pressed states.
- **Destructive:** Use the native destructive role and require confirmation for bulk deletion.

### Cards / Containers

- **Corner Style:** Prefer native grouped Forms, inset Lists, Sections, and separators over standalone cards.
- **Background:** Inherit the system surface and current appearance.
- **Shadow Strategy:** Stay flat; only the transcription strip uses elevated depth.
- **Internal Padding:** Use the compact spacing scale and platform defaults rather than oversized card padding.

### Inputs / Fields

- **Style:** Use native rounded-border text fields, secure fields, pickers, toggles, and tab controls.
- **Focus:** Keep the system accent focus ring intact.
- **Error / Disabled:** Pair semantic color with plain-language text or a symbol; never rely on color alone.

### Status Glyphs

State glyphs combine an SF Symbol, a semantic fill, and a textual status. Active recording uses the current mode symbol on System Accent; success and failure use their semantic status colors. The compact circular silhouette remains constant while symbol and color change.

### Key Bindings

Each mode's keys share its row, right aligned, as compact chips on a quaternary fill. A chip starts with its behavior in secondary text, **Press** or **Hold**, which opens a menu to change it, then shows the key in the rounded shortcut style and a remove button. Chips that do not fit beside the mode name move to a line below it. A bordered plus button adds a shortcut. While recording, the plus becomes a bordered button with explicit prompt text and the system accent, and Escape exits capture.

### Settings Tabs

Settings has four tabs: **General**, **LLM**, **Prompts**, and **Vocabulary**. Each holds one job, so the tabs that are set up once never push the tabs that are tuned often below the fold. General leads with Shortcuts, then Permissions and Privacy; a missing permission keeps its orange row and Allow button and still shows without scrolling. Settings uses a 620-point content width and clamps each tab's preferred height to the current display's usable area. General, LLM, and Prompts are tall enough to show their last section with its full bottom margin in their ordinary state. Section footers are left-aligned on every line, use subheadline text in secondary ink, and start at the same edge as the rows above them.

### LLM Settings

The **LLM** tab is the connection only: the switch, the OpenAI-compatible API fields, the model, optional reasoning effort, and Test Connection. The switch has no subtitle; on but unconfigured, a Finish setup below line with an orange symbol appears under it. API configuration is always directly displayed, without a disclosure group. API credentials use vertically labeled, full-width fields so values and insertion points remain left aligned. The API key is hidden, with an eye button beside it to show or hide it. The model is a native combo box whose list opens directly below the field at its width. Typing filters the loaded models by every word typed, the arrow lists them all with the current one highlighted, and any typed name is kept. Before a list is loaded it is a plain field, without an arrow that would open nothing. An API without a model list is normal, so it gets one quiet line saying so, no warning color, and no Load Models button. Otherwise Load Models sits beside it, or once loaded, an icon-only Refresh with a tooltip and accessibility label, plus compact progress while loading and the reason when it fails. A loaded list is its own evidence, so nothing counts or announces it.

### Prompts

The **Prompts** tab shows one mode at a time. A left-aligned segmented Dictate/Translate control heads the page, the same pattern as Words and Suggestions in Vocabulary, and every section below belongs to that mode. Sections follow the order of the request: Prompt, Additional instructions, Also sent, then Full prompt. When the LLM is off or not set up, one line with an orange symbol at the top says prompts aren’t used, with Open LLM.

The prompt editor has a bounded 132-point height and scrolls internally, so long Translate templates do not push later sections down. A disabled-until-needed Restore Default sits below it. Only an empty template adds a line of help, saying what will happen instead. `{{target_language}}` is the only supported placeholder, in Translate. The Prompts form has a persistent native vertical scrollbar, scoped through a small AppKit marker; nested text editors retain their own scrolling behavior and system preferences are never changed.

Additional instructions are native rows with the name, Edit, and a switch. Dictate includes the English punctuation and spacing preset; Translate starts with none. Edit and Add Instruction are standard bordered buttons that open inline, so neither has an ellipsis, and only one editor is expanded at a time. Switching modes resets the expanded editor but retains all saved content and enabled states independently. Built-in edits show Modified and offer Restore Default without changing the switch. Custom entries have an editable name and Remove. Add Instruction creates a disabled, empty entry in the active mode and opens its editor. Edits save as you type, disabling retains them, and empty prompts are ignored. Instructions are added after the prompt, top to bottom, each under a heading with its name; Translate instructions act on the final translation, without a separate Dictate pass.

Also sent has two rows: Vocabulary states how many saved words are attached and opens the built-in rules with View Rules; On-screen context states whether temporary matching hints are enabled and opens its rules with View Rules. Full prompt sits in its own section because it shows the whole request, not one attached part, and does not depend on vocabulary. View Prompt opens the mode-specific request for an illustrative transcript, the same composition as live processing; it never shows credentials or sends a request. All three sheets are read-only, with selectable text, scrolling for long content, and a keyboard-accessible Done action. Built-in rules and expanded words are never written back into the editable template.

### Vocabulary Settings

Vocabulary has a Use vocabulary switch for both learning and correction and a Use on-screen context switch (on by default) for temporary spelling hints from the active window; each switch's subtitle carries its plain-language API disclosure, also while off so it is read before turning on, and a shared line with an orange symbol appears below them while either switch is on and the LLM is unavailable. Word rows show the spelling with optional quiet secondary “Heard as” mishearing hints when present, plus quiet pencil and trash icon buttons with 24-by-22-point targets, tooltips, and accessibility labels; double-clicking a word also edits its spelling and mishearings. The inline editor labels its Heard as field, uses bordered Save and Cancel buttons, and closes on Escape. Source tags are omitted except the actionable one: an unchecked auto-added word reads Not used yet beside an orange symbol until it is saved. The Suggestions segment carries its count as a numbered symbol. An empty Suggestions page says only No suggestions; rows add a footer that they expire after 24 hours.

### History Rows

History is a recovery ledger whose main job is copying text back out. The window's title bar names it; a slim bar below carries the 24-hour retention note and Delete All, aligned with the list's edges. Rows sit under Today and Yesterday list section headers, since History keeps 24 hours and a time alone can mean either day. Each row is collapsed by default: a caption line (Dictate or Translate, time, any status note, Retry where possible, and a quiet `xmark` Remove) above the text that ended up in the user's app, which is the captured final edit or otherwise what Purrr inserted. Clicking anywhere on the row copies that text and the caption confirms with Copied; a hovered row is tinted and shows Click to copy. A leading chevron is the only part of the row that expands instead of copying. Expanded, a row always lists Final, Polished (Translated for Translate sessions), and Transcript in that order; each line with text copies itself when clicked, and a stage that adds nothing states why in italic secondary ink (Not captured, Watching for edits, Same as polished, Same as transcript, or Failed with the LLM's reason) rather than repeating text or disappearing. Status is stated in words in the caption line (Canceled, No speech, Not polished, or the failure message) rather than by a glyph leading the row; Not polished and failures add a small tinted symbol beside their words. Rows without text have no chevron. The list takes keyboard focus when the window opens: Up and Down move a tinted selection, Return copies, Right and Left expand and collapse, and Delete removes. Remove hides the row at once and swaps the retention note for Removed with an Undo button (Command-Z) for six seconds before the entry is deleted.

The menu bar menu is the everyday way in. Its History submenu lists the five latest texts, each cut to one line, then Show All. Choosing a text copies it. A failed session reads Dictation failed or Translation failed with its time and an `exclamationmark.circle`; choosing it opens the window scrolled to that row, selected, with Retry at hand. With nothing to list, History is a plain item that opens the window.

### Vocabulary Notice

Uncertain edits use the same capsule with “Possible word”, Add, and Review. They remain suggestions, never automatic words: Add confirms the spelling, while Review opens and focuses its editable Suggestions row. Timeout preserves the suggestion without adding it; restarts restore suggestions without replaying notices. The Suggestions page itself says these are unconfirmed, so rows carry no label.

Word collection uses a nonactivating 380-by-44-point charcoal capsule at the transcription strip's lower-edge position, with one line naming the added spelling and a compact Undo action drawn as a quiet translucent capsule like the strip's Cancel button, never a system bordered button, and with the same hover and pressed fills. Clicking the line activates Settings at the corresponding spelling field. It appears only after LLM approval and a successful local save and yields to active transcription. It dismisses itself after seven seconds, pausing while hovered, so it needs no Close control. Multiple words from one edit share a notice; Undo removes only that batch if it has not subsequently changed. This wider post-edit feedback surface does not resize the fixed recording strip; it shares the strip's border and drop shadow. Saved words remain in the native Vocabulary list, with their complete spelling editable.

### Transcription Strip

The signature component is a nonactivating control capsule (`{components.transcription-strip}`). Its ends use circular geometry rather than continuous-corner smoothing, keeping their centers aligned with the circular actions. During recording it presents 28-point circular Cancel and Finish actions around a 44-point input-driven waveform, without explanatory text. The waveform is the same white ten bars in Dictate and Translate. Eight points of horizontal inset keep both actions clear of the capsule edge. The waveform is a short history of recent microphone levels instead of a fixed decorative pattern, so speech visibly travels across it and silence settles into a dim three-point baseline with the newest bar brightest, so a live microphone never looks switched off. The last minute replaces the waveform with a `m:ss` countdown. Recognition and processing use a restrained three-bar activity mark and a short label; hovering the strip turns that mark into Cancel, and Escape cancels too, until insertion begins. Success and failure pair a semantic-color symbol on a 28-point tinted disc with a short label. A result that is not a plain insertion says so instead of Inserted: Copied when the text is on the clipboard, or, with an orange symbol, Not polished and Paste failed. These stay up as long as a failure, hold while hovered, explain themselves in a tooltip, and never block the next recording. A failure label names its cause in about eleven characters (LLM is off, Mic blocked, No speech); the full message stays in History. A failure that Settings can fix (Set up LLM, LLM is off, Mic blocked) adds a trailing chevron, opens the matching Settings tab when clicked, and stays up while hovered. The activity mark and the state disc occupy the 28-point leading slot the Cancel button uses during recording, and the label is centered in the space beside it, so only the words change between states. Every mode and phase keeps the same outer dimensions, and the hosting view must not derive window geometry from a phase's intrinsic content size. After a confirmed shortcut, the strip and shadow expand together from the center at full contrast over 200 milliseconds, with most of the change in the first 100 milliseconds. The same ten bars form a dashed baseline from the first frame, at 25% opacity until the microphone delivers sound. Exact zeros from a waking Bluetooth microphone do not count. The baseline and its newest bar brighten once the microphone is live. Later states crossfade over 120 milliseconds. The crossfade and the activity mark run in the render server, because the Window Server is too busy to accept a commit per frame while the microphone turns on or off. Right after either, the crossfade starts 130 milliseconds late so that it plays in full. Reduce Motion skips the expansion and crossfades. While idle, both windows keep their final size with fully transparent content and no mouse interaction. Success remains visible briefly, failures remain visible long enough to read, and the strip never shows live transcript text.

### Microphone Notice

When a recording uses a different microphone from the previous one, or another stands in for the one it should have used, a 32-point charcoal capsule appears 8 points above the strip with an orange microphone symbol and “Using” followed by the device name. It is as wide as its text needs, truncates long names in the middle, ignores clicks, and leaves after four seconds. It appears as the waveform goes live, so it also means the named microphone is ready. The strip itself keeps its size and content.

## Do's and Don'ts

### Do:

- **Do** use native macOS controls, semantic colors, system typography, and SF Symbols as the default vocabulary.
- **Do** pair every colored status with a symbol and clear text.
- **Do** keep controls grouped by task and preserve compact utility density.
- **Do** respect Reduce Motion by freezing the waveform while retaining state and level information.
- **Do** keep the transcription strip nonactivating so the user's typing destination remains safe.

### Don't:

- **Don't** introduce a persistent assistant dashboard, decorative brand chrome, or custom navigation shell.
- **Don't** use the custom charcoal capsule treatment outside the floating transcription strip.
- **Don't** replace native controls with web-styled facsimiles or custom focus treatments.
- **Don't** use accent or semantic colors as decoration or as the only carrier of meaning.
- **Don't** add ambient or ornamental motion beyond live waveform, native progress feedback, and brief strip transitions.
