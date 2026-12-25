import ApplicationServices
import XCTest

@testable import Purrr

final class TerminalObservationTests: XCTestCase {
  private let dictated =
    "Could you check whether TypeList supports the new shortcut and then write a short summary?"

  func testEditInAWrappedAgentPromptIsCapturedWhileOutputKeepsChanging() throws {
    var state = tracking(dictated, from: agentScreen(input: [""], progress: "Working (3s)"))
    _ = state.observe(
      text: agentScreen(
        input: [
          "Could you check whether TypeList supports", "the new shortcut and then write a short",
          "summary?",
        ], progress: "Working (4s)"), target: pane)
    let edited = agentScreen(
      input: [
        "Could you check whether typeless supports", "the new shortcut and then write a short",
        "summary?",
      ], progress: "Working (5s)")
    _ = state.observe(text: edited, target: pane)
    _ = state.beginInteraction(evidence: .returnKey, snapshotText: edited, snapshotTarget: pane)

    // Progress alone does not end editing. The sent message moving into the transcript does.
    XCTAssertEqual(
      state.observe(
        text: edited.replacingOccurrences(of: "(5s)", with: "(6s)"), target: pane),
      .continueTracking)
    let sent = """
      ⏺ Ready.

      ❯ Could you check whether typeless supports
        the new shortcut and then write a short
        summary?

      ✻ Thinking (0s)
      """
    let final = dictated.replacingOccurrences(of: "TypeList", with: "typeless")
    XCTAssertEqual(
      state.observe(text: agentScreen(input: [""], progress: sent), target: pane),
      .confirmed(text: final, evidence: .returnKey))

    let entry = HistoryEntry(
      id: UUID(), completedAt: Date(), mode: .dictate, audioFileName: nil,
      rawTranscript: dictated, processedText: dictated, submittedText: final,
      submissionState: .confirmed, targetLanguage: nil, status: .succeeded, failureStage: nil,
      failureMessage: nil, usedRawFallback: false)
    XCTAssertEqual(
      VocabularyCandidateExtractor.candidates(from: entry).map(\.correctedTerm), ["typeless"])
  }

  func testShellCommandIsCapturedWithoutItsPromptOrOutput() {
    // The shell breaks words at the 24th column without adding a space.
    let banner = String(repeating: "=", count: 24)
    var state = tracking("echo hello from Open Router", from: "\(banner)\n~ % ")
    _ = state.observe(text: "\(banner)\n~ % echo hello from Ope\nn Router", target: pane)
    let edited = "\(banner)\n~ % echo hello from Ope\nnRouter"
    _ = state.observe(text: edited, target: pane)
    _ = state.beginInteraction(evidence: .returnKey, snapshotText: edited, snapshotTarget: pane)

    XCTAssertEqual(
      state.observe(text: edited + "\nhello from OpenRouter\n~ % ", target: pane),
      .confirmed(text: "echo hello from OpenRouter", evidence: .returnKey))
  }

  func testReturnThatAddsALineOrCommitsAnInputMethodContinuesEditing() {
    let first = agentScreen(input: ["Open TypeList please"])
    for changed in [["Open TypeList please", ""], ["Open TypeList please now"]] {
      var state = tracking("Open TypeList please", from: agentScreen(input: [""]))
      _ = state.observe(text: first, target: pane)
      _ = state.beginInteraction(evidence: .returnKey, snapshotText: first, snapshotTarget: pane)

      XCTAssertEqual(
        state.observe(text: agentScreen(input: changed), target: pane), .continueTracking)
      XCTAssertFalse(state.hasPendingCandidate)
      _ = state.observe(text: agentScreen(input: ["Open typeless please"]), target: pane)
      XCTAssertEqual(
        state.concludeEditing(evidence: .inactivity),
        .confirmed(text: "Open typeless please", evidence: .inactivity))
    }
  }

  func testReturnWithoutVisibleOutputStillEndsEditing() {
    var state = tracking("sleep 10", from: "~ % ")
    _ = state.observe(text: "~ % sleep 10", target: pane)
    _ = state.beginInteraction(
      evidence: .returnKey, snapshotText: "~ % sleep 10", snapshotTarget: pane)
    XCTAssertEqual(state.observe(text: "~ % sleep 10", target: pane), .continueTracking)
    XCTAssertEqual(
      state.expireInteractionCandidate(), .confirmed(text: "sleep 10", evidence: .returnKey))
  }

  func testScreenTextThatIsNotTheInsertionIsNeverCaptured() {
    // The same words are in the transcript, and the paste never appears in the input.
    let transcript = "❯ Rebuild.\n\n⏺ Done."
    var unseen = tracking("Rebuild.", from: agentScreen(input: [""], progress: transcript))
    _ = unseen.observe(
      text: agentScreen(input: [""], progress: transcript + " Took 3s."), target: pane)
    XCTAssertEqual(unseen.concludeEditing(evidence: .inactivity), .continueTracking)

    // Clearing the input reveals a placeholder in the same place.
    var cleared = tracking("Open TypeList please", from: agentScreen(input: [""]))
    _ = cleared.observe(text: agentScreen(input: ["Open TypeList please"]), target: pane)
    cleared.invalidateSnapshot()
    _ = cleared.observe(text: agentScreen(input: ["Try \"fix lint errors\""]), target: pane)
    XCTAssertEqual(cleared.concludeEditing(evidence: .inactivity), .continueTracking)
  }

  func testSwitchingPanesEndsEditing() {
    var state = tracking("Open TypeList please", from: agentScreen(input: [""]))
    _ = state.observe(text: agentScreen(input: ["Open TypeList please"]), target: pane)
    _ = state.observe(text: agentScreen(input: ["Open typeless please"]), target: pane)
    let otherPane = descriptor(elementIdentity: 2)

    XCTAssertEqual(state.observe(text: "~ % ls", target: otherPane), .continueTracking)
    XCTAssertEqual(
      state.observe(text: "~ % ls", target: otherPane),
      .confirmed(text: "Open typeless please", evidence: .focusChanged))
  }

  func testWrappedChineseIsJoinedWithoutSpaces() {
    var state = tracking("请帮我看看生词表里有没有这个词", from: agentScreen(input: [""]))
    _ = state.observe(text: agentScreen(input: ["请帮我看看生词表里", "有没有这个词"]), target: pane)
    _ = state.observe(text: agentScreen(input: ["请帮我看看词汇表", "里有没有这个词"]), target: pane)
    XCTAssertEqual(
      state.concludeEditing(evidence: .inactivity),
      .confirmed(text: "请帮我看看词汇表里有没有这个词", evidence: .inactivity))
  }

  private var pane: SubmissionTargetDescriptor { descriptor(elementIdentity: 1) }

  private func tracking(_ text: String, from screen: String) -> SubmissionTrackingState {
    SubmissionTrackingState(
      initialValue: screen, processedText: text, target: pane, isTerminal: true)
  }

  private func agentScreen(input: [String], progress: String = "⏺ Ready.") -> String {
    let border = String(repeating: "─", count: 48)
    let lines = input.enumerated().map { ($0.offset == 0 ? "❯\u{A0}" : "  ") + $0.element }
    return ([progress, "", border] + lines + [border, "  ⏵⏵ bypass permissions on"])
      .joined(separator: "\n")
  }

  private func descriptor(elementIdentity: UInt) -> SubmissionTargetDescriptor {
    SubmissionTargetDescriptor(
      processIdentifier: 42, bundleIdentifier: "com.apple.Terminal",
      elementIdentity: elementIdentity, windowNumber: 7, role: kAXTextAreaRole as String,
      capabilities: ["selected-text-range"], frame: CGRect(x: 0, y: 0, width: 600, height: 400))
  }
}
