# Recording strip visibility, 2026-10-15 to 2026-10-17

Moved from the vocabulary design notes. Later work: [recreating a strip that stays missing](input-bar-space-recovery-2026-10-24.md). Dismissal no longer orders the windows out; it makes them transparent and click-through.

## Recording strip visibility (2026-10-15)

The strip controller previously animated window alpha asynchronously. A generation check protected the hide completion handler, but not the animation's alpha mutations. Presentation now sets the strip and its shadow to full opacity synchronously, and dismissal orders both windows out synchronously; there is no delayed hide callback or window-alpha animation to affect a subsequent presentation. Existing SwiftUI content transitions remain unchanged.

The existing recording clock also restores a window that is ordered out or has become transparent. It checks cancellation and recording state before doing so, preventing a cancelled clock from presenting a strip for a later session. Window lifecycle logs contain no transcription text or credentials.

Two AppKit regression tests exercise repeated show/hide cycles, immediate strip and shadow visibility, non-key/non-main behavior, and recovery from an ordered-out or transparent window. All 54 tests pass. These tests cover the presentation failure paths; the user's intermittent live incident was not directly reproduced or proven to have a single cause.

## Recording strip visibility follow-up (2026-10-17)

During a user-reported live failure, Purrr logged presentation of the recording strip without a subsequent hide, and the strip's Window Server record had full opacity and an in-bounds frame but no onscreen flag. The previous recovery did not trigger. The previous tests covered ordering out and transparency, not a window that remained logically presented while absent from the active desktop. A process sample showed the main thread servicing its event loop rather than a persistent blocking call. These observations identify a gap in the recovery checks; they do not establish which OS transition originally removed the window from view.

The strip, its shadow, and the vocabulary notice now explicitly use `canJoinAllApplications` alongside their existing Spaces/full-screen behaviors. Apple documents this behavior for floating windows and system overlays that can join other applications' Stage Manager sets and full-screen spaces. See [Apple's collection behavior documentation](https://developer.apple.com/documentation/appkit/nswindow/collectionbehavior-swift.struct/canjoinallapplications). The window level remains floating; the fix does not elevate the strip above security dialogs or activate Purrr.

Recording recovery now checks display bounds, active-Space membership, native occlusion state, and the Window Server record for exactly the strip's own window ID. A valid query with no matching record or no onscreen flag triggers recovery even if native visibility flags look healthy. An unavailable query remains unknown and falls back to the native checks. Recovery reorders the panel and shadow and repositions the strip within a visible display. Display/occlusion/Window Server checks run at most once per second, using monotonic time; ordering-out and transparency checks remain immediate. No screenshot, other application's content, or transcript is collected by these checks.

The AppKit tests cover inactive-Space and occlusion recovery, an offscreen frame, disagreement between native flags and the Window Server, and throttling of persistent occlusion without real sleeps. Existing focus and strip/shadow show-hide tests remain. Simulated native flags are an OS-boundary test double, not proof that every Spaces, full-screen, or Stage Manager transition works end to end.

Validation: all 58 tests and source formatting passed. The six window tests also passed after adding a guard for invalid window IDs. `Scripts/compile_and_run.sh` packaged and restarted the app; strict bundle signature verification and the running bundle path were checked.

After restarting, the user repeated recording in the previously failing context and confirmed that the strip was visible. The new process logged presentation followed by normal dismissal. The subsequent metadata read occurred after dismissal and therefore does not independently prove onscreen visibility during that recording. Long-running use and every desktop-management transition have not been exhaustively verified.

## Recording strip false recovery and flashing (2026-10-17)

The next live report exposed an overcorrection in the visibility recovery. Logs showed the strip being presented, followed roughly 0.2 seconds later by recovery with `ordered=true`, `activeSpace=true`, `occluded=true`, `onScreen=true`, and `serverVisible=true`, then another presentation. The recovery branch ordered the strip and shadow out before showing them again. That hide/show sequence explains the reported brief disappearance even though the Window Server already considered the window onscreen.

The Window Server's positive onscreen result now takes priority over native Space and occlusion flags, provided the frame fits a visible display. Occlusion alone never triggers recovery, including when server metadata is unavailable. Native inactive-Space state remains a fallback when server evidence is unknown; missing Window Server records and offscreen frames still trigger recovery. Recovery reorders in place without calling `orderOut`; explicit dismissal still hides both windows. The existing once-per-second checking limit is unchanged.

The controller accepts a narrow Window Server reader dependency so tests can supply known onscreen, missing, and unavailable states independently of the test runner's live desktop. Regression tests verify that onscreen windows are neither hidden nor re-presented when native flags disagree, genuinely missing windows recover without an intermediate hide, recovery remains throttled, and unavailable metadata does not turn ordinary occlusion into a failure. The real Window Server disagreement test and the existing visibility/focus tests remain.

Validation: the new expectations failed with the previous recovery logic and passed after the change. All 60 tests, including eight window tests, and source formatting passed. The app was packaged and restarted through `Scripts/compile_and_run.sh`, and strict bundle signature verification and the running bundle path were checked. These automated checks verify the recovery decision and absence of explicit hide calls, not the absence of every possible visual artifact.

After restarting, the user tried multiple recording starts and stops and confirmed that the strip no longer flashed. The new process's observed logs showed normal presentation and dismissal without the earlier recovery-driven repeat presentation. This validates the reported scenario; other long-running or desktop-management transitions have not been exhaustively verified.
