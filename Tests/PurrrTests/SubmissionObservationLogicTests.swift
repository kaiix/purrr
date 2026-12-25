import CoreGraphics
import XCTest

@testable import Purrr

final class SubmissionObservationLogicTests: XCTestCase {
  func testPlainReturnAndCommandReturnAreEditEndCandidates() {
    let plainReturn = SubmissionKeyEvent(keyCode: 36, flags: [], isRepeat: false)
    let commandReturn = SubmissionKeyEvent(
      keyCode: 36,
      flags: .maskCommand,
      isRepeat: false
    )

    XCTAssertEqual(SubmissionObservationLogic.evidence(for: plainReturn), .returnKey)
    XCTAssertEqual(SubmissionObservationLogic.evidence(for: commandReturn), .commandReturn)
  }

  func testShiftReturnAndRepeatedReturnAreNotEditEndCandidates() {
    let shiftReturn = SubmissionKeyEvent(
      keyCode: 36,
      flags: .maskShift,
      isRepeat: false
    )
    let repeatedReturn = SubmissionKeyEvent(keyCode: 36, flags: [], isRepeat: true)

    XCTAssertNil(SubmissionObservationLogic.evidence(for: shiftReturn))
    XCTAssertNil(SubmissionObservationLogic.evidence(for: repeatedReturn))
  }

  func testSemanticTargetSurvivesDynamicIdentifierAndHeightChanges() {
    let original = descriptor(
      elementIdentity: 10,
      identifier: "composer-v1",
      ancestors: [ancestor(role: "AXGroup", identifier: "composer-shell")],
      frame: CGRect(x: 100, y: 100, width: 500, height: 54)
    )
    let rerendered = descriptor(
      elementIdentity: 11,
      identifier: "composer-v2",
      ancestors: [ancestor(role: "AXGroup", identifier: "composer-shell")],
      frame: CGRect(x: 100, y: 72, width: 500, height: 110)
    )

    let match = original.match(rerendered)

    XCTAssertEqual(match.relationship, .sameControl)
    XCTAssertGreaterThanOrEqual(match.controlConfidence, 0.65)
  }

  func testDifferentWindowsAreDifferentTargetsEvenWhenControlMetadataMatches() {
    let original = descriptor(windowNumber: 7, identifier: "composer")
    let anotherWindow = descriptor(windowNumber: 8, identifier: "composer")

    XCTAssertEqual(original.match(anotherWindow).relationship, .differentControl)
  }

  func testFarSiblingWithoutStableIdentifiersIsNotAcceptedAsTheSameControl() {
    let original = descriptor(
      identifier: nil,
      ancestors: [ancestor(role: "AXGroup", identifier: "form")],
      frame: CGRect(x: 100, y: 100, width: 300, height: 50)
    )
    let sibling = descriptor(
      identifier: nil,
      ancestors: [ancestor(role: "AXGroup", identifier: "form")],
      frame: CGRect(x: 100, y: 500, width: 300, height: 50)
    )

    XCTAssertNotEqual(original.match(sibling).relationship, .sameControl)
  }

  func testLastNonEmptyRevisionIsCapturedAfterFieldRemainsCleared() {
    let target = descriptor(identifier: "composer")
    var state = SubmissionTrackingState(
      initialValue: "",
      processedText: "Do you know TypeList?",
      target: target
    )

    _ = state.observe(text: "Do you know typeless?", target: target)

    XCTAssertEqual(state.observe(text: "", target: target), .continueTracking)
    XCTAssertEqual(
      state.observe(text: "", target: target),
      .confirmed(text: "Do you know typeless?", evidence: .fieldCleared)
    )
  }

  func testFocusChangeEndsEditingWithoutAKeyboardSubmissionGesture() {
    let composer = descriptor(identifier: "composer")
    let toolbar = descriptor(
      role: kAXButtonRole as String,
      identifier: "toolbar",
      frame: CGRect(x: 20, y: 20, width: 30, height: 30)
    )
    var state = SubmissionTrackingState(
      initialValue: "",
      processedText: "Final wording",
      target: composer
    )
    _ = state.observe(text: "Final wording with edit", target: composer)

    XCTAssertEqual(state.observe(text: nil, target: toolbar), .continueTracking)
    XCTAssertEqual(
      state.observe(text: nil, target: toolbar),
      .confirmed(text: "Final wording with edit", evidence: .focusChanged)
    )
  }

  func testPointerInteractionCapturesThePreClickTextWhenFocusMoves() {
    let composer = descriptor(identifier: "composer")
    let sendButton = descriptor(
      role: kAXButtonRole as String,
      identifier: "action",
      frame: CGRect(x: 620, y: 100, width: 30, height: 30)
    )
    var state = SubmissionTrackingState(
      initialValue: "",
      processedText: "Draft",
      target: composer
    )
    _ = state.observe(text: "Edited draft", target: composer)
    _ = state.beginInteraction(
      evidence: .pointerInteraction,
      snapshotText: "Edited draft",
      snapshotTarget: composer
    )

    XCTAssertEqual(
      state.observe(text: nil, target: sendButton),
      .confirmed(text: "Edited draft", evidence: .pointerInteraction)
    )
  }

  func testReturnThatInsertsANewlineContinuesTheEditingSession() {
    let target = descriptor(identifier: "editor")
    var state = SubmissionTrackingState(
      initialValue: "",
      processedText: "First line",
      target: target
    )
    _ = state.observe(text: "First line", target: target)
    _ = state.beginInteraction(
      evidence: .returnKey,
      snapshotText: "First line",
      snapshotTarget: target
    )

    XCTAssertEqual(
      state.observe(text: "First line\n", target: target),
      .continueTracking
    )
    XCTAssertFalse(state.hasPendingCandidate)
    XCTAssertEqual(state.lastNonEmptyText, "First line\n")
  }

  func testSingleLineReturnEndsEditingImmediately() {
    let target = descriptor(role: kAXTextFieldRole as String, identifier: "address")
    var state = SubmissionTrackingState(
      initialValue: "",
      processedText: "openai.com",
      target: target
    )

    XCTAssertEqual(
      state.beginInteraction(
        evidence: .returnKey,
        snapshotText: "openai.com",
        snapshotTarget: target
      ),
      .confirmed(text: "openai.com", evidence: .returnKey)
    )
  }

  func testInactivityEndsAReadableEditedSession() {
    let target = descriptor(identifier: "composer")
    var state = SubmissionTrackingState(
      initialValue: "",
      processedText: "Generated text",
      target: target
    )
    _ = state.observe(text: "Generated text", target: target)
    _ = state.observe(text: "User's final edit", target: target)

    XCTAssertEqual(
      state.concludeEditing(evidence: .inactivity),
      .confirmed(text: "User's final edit", evidence: .inactivity)
    )
  }

  func testInactivityDoesNotGuessWhenNoInsertedValueWasEverReadable() {
    let target = descriptor(identifier: "composer")
    var state = SubmissionTrackingState(
      initialValue: "",
      processedText: "Generated text",
      target: target
    )

    XCTAssertEqual(
      state.concludeEditing(evidence: .inactivity),
      .continueTracking
    )
  }

  func testReturnNeverConfirmsAnUnreadableDestinationUsingProcessedText() {
    for role in [kAXTextFieldRole as String, kAXTextAreaRole as String] {
      for evidence in [SubmissionEvidence.returnKey, .commandReturn] {
        let target = descriptor(role: role, identifier: "unreadable-input")
        var state = SubmissionTrackingState(
          initialValue: "", processedText: "Open Router", target: target)
        XCTAssertEqual(
          state.beginInteraction(evidence: evidence, snapshotText: nil, snapshotTarget: target),
          .continueTracking)
        XCTAssertEqual(state.observe(text: nil, target: target), .continueTracking)
        XCTAssertEqual(state.concludeEditing(evidence: .inactivity), .continueTracking)
        XCTAssertFalse(state.hasPendingCandidate)
        XCTAssertNil(state.lastNonEmptyText)
      }
    }
  }

  func testUnreadableSnapshotIsNotAFieldClearAndCannotConfirmStaleText() {
    let target = descriptor(identifier: "input")
    var state = SubmissionTrackingState(
      initialValue: "", processedText: "Open Router", target: target)
    _ = state.observe(text: "Open Router", target: target)
    _ = state.beginInteraction(
      evidence: .returnKey, snapshotText: "Open Router", snapshotTarget: target)

    XCTAssertEqual(state.observe(text: nil, target: target), .continueTracking)
    XCTAssertFalse(state.hasPendingCandidate)
    XCTAssertEqual(state.concludeEditing(evidence: .inactivity), .continueTracking)
    XCTAssertEqual(state.observe(text: "", target: target), .continueTracking)
    XCTAssertEqual(state.observe(text: "", target: target), .continueTracking)

    _ = state.observe(text: "OpenRouter", target: target)
    _ = state.beginInteraction(
      evidence: .returnKey, snapshotText: "OpenRouter", snapshotTarget: target)
    XCTAssertEqual(
      state.observe(text: "", target: target),
      .confirmed(text: "OpenRouter", evidence: .returnKey))
  }

  func testUnchangedPreInsertionTextDoesNotCountAsAnObservedPaste() {
    let target = descriptor(role: kAXTextFieldRole as String, identifier: "existing-input")
    var state = SubmissionTrackingState(
      initialValue: "Open Router", processedText: "Open Router", target: target)
    XCTAssertEqual(
      state.beginInteraction(
        evidence: .returnKey, snapshotText: "Open Router", snapshotTarget: target),
      .continueTracking)
    XCTAssertEqual(state.concludeEditing(evidence: .inactivity), .continueTracking)
  }

  func testPendingKeyRefreshCannotConfirmThePreviouslyReadValue() {
    let target = descriptor(identifier: "input")
    var state = SubmissionTrackingState(
      initialValue: "", processedText: "Open Router", target: target)
    _ = state.observe(text: "Open Router", target: target)
    state.invalidateSnapshot()
    XCTAssertEqual(state.concludeEditing(evidence: .focusChanged), .continueTracking)
    _ = state.observe(text: "OpenRouter", target: target)
    XCTAssertEqual(
      state.concludeEditing(evidence: .inactivity),
      .confirmed(text: "OpenRouter", evidence: .inactivity))
  }

  func testPlaceholderValueIsNotCapturedAsTheFinalEdit() {
    let target = descriptor(identifier: "input", placeholder: "Type a message")
    var state = SubmissionTrackingState(
      initialValue: "", processedText: "Open Router", target: target)
    _ = state.observe(text: "Open Router", target: target)
    _ = state.observe(text: "Type a message", target: target)
    XCTAssertEqual(state.concludeEditing(evidence: .inactivity), .continueTracking)
    XCTAssertEqual(state.lastNonEmptyText, "Open Router")
  }

  func testFocusAndNavigationKeysKeepTheLastReadableValue() {
    func canChangeText(_ keyCode: UInt32, _ flags: CGEventFlags = []) -> Bool {
      SubmissionObservationLogic.canChangeText(
        SubmissionKeyEvent(keyCode: keyCode, flags: flags, isRepeat: false))
    }
    XCTAssertFalse(canChangeText(48, .maskCommand), "Command-Tab")
    XCTAssertFalse(canChangeText(123), "Left Arrow")
    XCTAssertFalse(canChangeText(17, .maskCommand), "Command-T")
    XCTAssertTrue(canChangeText(17), "T")
    XCTAssertTrue(canChangeText(9, .maskCommand), "Command-V")
    XCTAssertTrue(canChangeText(32, .maskControl), "Control-U")
  }

  func testOnlyTheInsertedPartOfAnExistingDraftIsCaptured() {
    let target = descriptor(identifier: "composer")
    let before = "Notes from the meeting with the platform team this morning. "
    let after = " Regards, the desktop team."
    var state = SubmissionTrackingState(
      initialValue: before + after, processedText: "TypeList is what they use.", target: target)
    _ = state.observe(text: before + "TypeList is what they use." + after, target: target)
    _ = state.observe(text: before + "typeless is what they use." + after, target: target)

    XCTAssertEqual(
      state.concludeEditing(evidence: .inactivity),
      .confirmed(text: "typeless is what they use.", evidence: .inactivity))
  }

  func testInsertionSharingItsFirstWordWithTheDraftIsNotShifted() {
    let target = descriptor(identifier: "composer")
    var state = SubmissionTrackingState(
      initialValue: "the cat", processedText: "the dog ", target: target)
    _ = state.observe(text: "the dog the cat", target: target)

    XCTAssertEqual(
      state.concludeEditing(evidence: .inactivity),
      .confirmed(text: "the dog", evidence: .inactivity))
  }

  private func descriptor(
    windowNumber: Int = 7,
    elementIdentity: UInt = 0,
    role: String = kAXTextAreaRole as String,
    identifier: String?,
    placeholder: String? = nil,
    ancestors: [SubmissionTargetDescriptor.Ancestor] = [],
    frame: CGRect = CGRect(x: 100, y: 100, width: 500, height: 80)
  ) -> SubmissionTargetDescriptor {
    SubmissionTargetDescriptor(
      processIdentifier: 42,
      bundleIdentifier: "com.example.editor",
      elementIdentity: elementIdentity,
      windowNumber: windowNumber,
      windowIdentifier: "main-window-\(windowNumber)",
      windowTitle: "Document",
      documentIdentifier: "document://current",
      role: role,
      identifier: identifier,
      placeholder: placeholder,
      capabilities: ["settable-value", "selected-text-range"],
      ancestors: ancestors,
      frame: frame
    )
  }

  private func ancestor(
    role: String,
    identifier: String
  ) -> SubmissionTargetDescriptor.Ancestor {
    SubmissionTargetDescriptor.Ancestor(
      role: role,
      subrole: nil,
      identifier: identifier,
      domIdentifier: nil
    )
  }
}
