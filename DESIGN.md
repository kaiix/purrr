# Design System: Purrr

The principles behind Purrr's interface and the reasons for its less obvious choices. Sizes, colors, timings, and labels are in `Sources/Purrr/Views`, and are not repeated here.

## Direction

**The Native Proof Strip.** Purrr is a quiet macOS utility whose visual job is to prove that voice input is alive, progressing, and safe. It uses system surfaces, familiar controls, SF Symbols, and short state language, and stays subordinate to the user's current work.

Its expression comes from one component, the floating transcription strip, and from how well it communicates state. There is no decorative brand layer.

## Rules

**The System Owns Appearance.** Use native controls, system type, and semantic colors, so light and dark mode, increased contrast, and the user's accent stay authoritative. Do not restyle native controls or their focus rings.

**Status, Not Decoration.** Accent, green, orange, and red communicate interaction or state. Pair each with a symbol and words, never color alone.

**The Tinted Symbol.** In windows, color the symbol and keep the words in primary ink (`StatusLabel`). Orange and green text is too faint on light surfaces.

**One Floating Surface.** The charcoal capsule belongs only to voice-session feedback: the strip, the microphone notice above it, and the vocabulary notice. Windows keep system surfaces and stay flat.

**Say What Helps.** Copy is plain and as short as it can be while still saying what happened and what to do next. Technical detail goes to the log. Say shortcut, not key; use sentence case, curly apostrophes, American spelling, and Couldn’t rather than could not.

**Earn Its Place.** Text beside a control appears only when it tells the user something the control does not, at the moment they need it: a problem, a consequence they would not expect, where their data goes, or data that will disappear. Do not restate a label, describe the normal state, reassure, or explain how the app works inside. Prefer a clear label, a placeholder, or a tooltip to a permanent line.

**Group Before Chrome.** Establish hierarchy with native grouping, alignment, and whitespace before adding a container or border. No dashboards or custom navigation.

**Motion Is Scarce.** Only the waveform, progress feedback, and brief strip transitions move. Respect Reduce Motion.

## Transcription strip

- **It never takes focus.** The user's typing destination must stay active.
- **One fixed size for every mode and state.** Otherwise each state looks like a different control. Marks keep the place of the button they replace, so only the words change.
- **It appears at once and brightens when the microphone does.** The dim baseline is honest: a waking Bluetooth microphone can take over a second, and speech before that is lost. Silence keeps a visible baseline, so a live microphone never looks switched off.
- **The waveform follows real input**, not a decorative pattern. Live transcript text is never shown.
- **Results that are not a plain insertion say so**, and stay up as long as a failure. A failure names its cause; if Settings can fix it, clicking opens the right tab. Full messages are in History.
- **Animations run in the render server.** The Window Server is too busy to accept a commit per frame while the microphone turns on or off.
- **The shadow is a separate click-through window**, so it is not clipped and never intercepts clicks.

## Notices

- **Microphone:** shown when a recording uses a different microphone from the last one. It appears as the waveform goes live, so it also means that the microphone is ready.
- **Vocabulary:** shown only after the word is saved, and never while recording. Several words from one edit share one notice, and Undo removes only those. An uncertain word is offered, not announced as added. Letting it time out changes nothing.

## Settings

- **Four tabs, each with one job**, so what is set up once does not push down what is tuned often. A missing permission must be visible without scrolling.
- **Show connection fields directly.** A disclosure group is not a fix for a long form.
- **Long forms keep a visible scrollbar**, even when macOS hides them, so hidden content is discoverable. This is limited to that form and never changes system preferences.
- **The prompt editor scrolls inside itself**, so a long prompt does not push later sections down.
- **Prompts follow the order of the request**, one mode at a time, and the full prompt can be viewed without sending it.
- **Say where data goes before a switch is turned on**, not after.
- **An API without a model list is normal**, not a warning. Any model name can be typed. A loaded list is its own evidence and is not announced.

## History

History is for getting text back out, so a row leads with the text that ended up in the user's app, and clicking anywhere on it copies that text. Expanding shows every stage, and a stage that adds nothing says why instead of repeating text or disappearing.

The menu bar menu is the everyday way in; the window is for recovery. Remove can be undone, while Delete All asks first.

## Brand mark

The mark combines a low tabby head seen from behind, a small speech tail, and an asymmetric voiceprint worn as the tabby's stripes: spoken input becoming text, with a quiet feline identity. Leave out eyes, nose, whiskers, microphones, and badges.

The voiceprint bars are straight, equal, and share one center line so they read as a sound wave; the cheek stripes taper so they do not. There are five bars where there is room, and three at 32 px and below and in the menu bar. Small sizes have their own pixel-aligned artwork in `Assets/`. The menu bar image must stay a monochrome template image so that it follows the system.
