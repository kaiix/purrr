# Input bar missing from the active Space

## Observed failure

The long-running development app continued recording while its transcription bar was absent. Runtime logs repeatedly showed `ordered=true`, `activeSpace=false`, `occluded=true`, valid on-display geometry, and `serverVisible=false`. The process remained responsive and the application's hidden flag was false. Reordering the same window once per second did not recover it. A later stop/start cycle also failed to restore visibility.

The previous recovery handled a single reorder as sufficient. Its test panel always cleared its simulated inactive-Space flag when reordered, so it did not represent this persistent failure. Ordinary occlusion must still not trigger hiding or recreation, because that caused the earlier flashing regression.

## Bounded recovery

Keep the normal synchronous presentation and first in-place retry unchanged. If the Window Server reports the window absent at two consecutive checks, separated by the existing one-second throttle, replace the transcription panel and its shadow. Reuse the existing content view rather than reconstructing SwiftUI state or restarting audio. Detach and close the old windows before attaching the content to the new nonactivating panel.

Only explicit server absence qualifies. Positive or unavailable metadata clears the confirmation state, and hiding the strip clears it for the next session. Native occlusion or inactive-Space flags alone do not trigger replacement. The replacement retains the same size, placement, collection behavior, opacity, and nonactivating behavior. No startup state, extra recording delay, or new permissions are introduced.

## Verification

- The persistent-loss regression failed before implementation, including with an order-out/in-only fallback. Its simulated panel remains lost despite both operations.
- All 75 Swift tests passed, including persistent-loss recovery, content preservation, old-window disposal, shadow replacement, focus behavior, throttling, visibility uncertainty, session reset, and the existing no-flash cases.
- Strict recursive Swift formatting lint and `git diff --check` passed.
- An isolated accessory-app probe compiled the production panel controller with synthetic content. It simulated a stuck old window, then checked the real replacement against the Window Server. All three presentation rounds showed the replacement and its shadow onscreen, with no key-window acquisition or change to the foreground process. The first retry retained the original window. No microphone, speech service, or text delivery was involved.

The probe and results are in ignored `build/window-recovery-2026-10-24/` and `build/WindowRecoveryProbe.app`. This validates the recovery path in the current desktop environment, not a guarantee that every future macOS Space transition will behave identically. The original multi-day stale-window condition still requires confirmation through normal use after deployment.

Packaged and restarted the development app with `Scripts/compile_and_run.sh`. Strict bundle-signature verification and the running bundle process check passed. No commit or push was performed. Earlier uncommitted punctuation-preset work was preserved.
