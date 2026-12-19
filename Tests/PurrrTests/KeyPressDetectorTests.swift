import CoreGraphics
import XCTest

@testable import Purrr

final class KeyPressDetectorTests: XCTestCase {
  private typealias Kind = KeyPressDetector.Event.Kind
  private let rightOption = KeyTrigger.modifier(.rightOption)
  private let optionSpace = KeyTrigger.combination(.dictateDefault)
  private let rightDown = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x40)
  private let leftDown = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x20)

  private func makeDetector() -> KeyPressDetector {
    KeyPressDetector(triggers: [rightOption, optionSpace])
  }

  private func event(_ kind: Kind, _ trigger: KeyTrigger) -> KeyPressDetector.Event {
    .init(kind: kind, trigger: trigger)
  }

  private func pressRightOption(_ detector: inout KeyPressDetector) -> [KeyPressDetector.Event] {
    detector.modifiersChanged(keyCode: ModifierKey.rightOption.keyCode, flags: rightDown)
  }

  private func releaseRightOption(_ detector: inout KeyPressDetector) -> [KeyPressDetector.Event] {
    detector.modifiersChanged(keyCode: ModifierKey.rightOption.keyCode, flags: [])
  }

  func testEveryModifierReportsTapsAndHolds() {
    for key in ModifierKey.allCases {
      let trigger = KeyTrigger.modifier(key)
      var detector = KeyPressDetector(triggers: [trigger])
      XCTAssertEqual(
        detector.modifiersChanged(keyCode: key.keyCode, flags: key.flag),
        [event(.pressed, trigger)])
      XCTAssertEqual(
        detector.modifiersChanged(keyCode: key.keyCode, flags: []), [event(.tapped, trigger)])
      XCTAssertEqual(detector.confirmHold(), [])

      _ = detector.modifiersChanged(keyCode: key.keyCode, flags: key.flag)
      XCTAssertEqual(detector.confirmHold(), [event(.held, trigger)])
      XCTAssertEqual(
        detector.modifiersChanged(keyCode: key.keyCode, flags: []), [event(.released, trigger)])
    }
  }

  func testModifierInACombinationIsInterruptedAndStaysQuiet() {
    var typed = makeDetector()
    _ = pressRightOption(&typed)
    let key = typed.keyDown(keyCode: 14, modifiers: [.option], isRepeat: false)
    XCTAssertFalse(key.isMatch)
    XCTAssertEqual(key.events, [event(.interrupted, rightOption)])
    XCTAssertEqual(typed.confirmHold(), [])
    XCTAssertEqual(releaseRightOption(&typed), [])

    var shifted = makeDetector()
    _ = pressRightOption(&shifted)
    XCTAssertEqual(
      shifted.modifiersChanged(
        keyCode: ModifierKey.leftShift.keyCode, flags: rightDown.union(.maskShift)),
      [event(.interrupted, rightOption)])

    var clicked = makeDetector()
    _ = pressRightOption(&clicked)
    XCTAssertEqual(clicked.otherInput(), [event(.interrupted, rightOption)])
  }

  func testModifierPressedWithAnotherHeldIsIgnored() {
    for held in [CGEventFlags.maskCommand, .maskControl, .maskShift, leftDown] {
      var detector = makeDetector()
      XCTAssertEqual(
        detector.modifiersChanged(
          keyCode: ModifierKey.rightOption.keyCode, flags: rightDown.union(held)), [])
      XCTAssertEqual(detector.confirmHold(), [])
    }
  }

  func testUnboundSideIsIgnored() {
    var detector = makeDetector()
    XCTAssertEqual(
      detector.modifiersChanged(keyCode: ModifierKey.leftOption.keyCode, flags: leftDown), [])
  }

  func testConfirmedHoldIgnoresOtherInputUntilItsOwnRelease() {
    var detector = makeDetector()
    _ = pressRightOption(&detector)
    _ = detector.confirmHold()
    XCTAssertEqual(detector.keyDown(keyCode: 14, modifiers: [.option], isRepeat: false).events, [])
    XCTAssertEqual(
      detector.modifiersChanged(
        keyCode: ModifierKey.leftOption.keyCode, flags: rightDown.union(leftDown)), [])
    XCTAssertEqual(
      detector.modifiersChanged(keyCode: ModifierKey.rightOption.keyCode, flags: leftDown),
      [event(.released, rightOption)])
  }

  func testCombinationReportsItsReleaseAndIgnoresRepeats() {
    var detector = makeDetector()
    XCTAssertEqual(
      detector.keyDown(keyCode: 49, modifiers: [.option], isRepeat: false).events,
      [event(.pressed, optionSpace)])
    XCTAssertEqual(detector.confirmHold(), [event(.held, optionSpace)])
    let repeated = detector.keyDown(keyCode: 49, modifiers: [.option], isRepeat: true)
    XCTAssertTrue(repeated.isMatch)
    XCTAssertEqual(repeated.events, [])
    XCTAssertEqual(detector.keyUp(keyCode: 49), [event(.released, optionSpace)])
  }

  func testAbortNeverTurnsAnUndecidedPressIntoATap() {
    var undecided = makeDetector()
    _ = pressRightOption(&undecided)
    XCTAssertEqual(undecided.abort(), [event(.interrupted, rightOption)])
    XCTAssertEqual(releaseRightOption(&undecided), [])

    var holding = makeDetector()
    _ = pressRightOption(&holding)
    _ = holding.confirmHold()
    XCTAssertEqual(holding.abort(), [event(.released, rightOption)])
  }

  func testCombinationStartedWithABoundModifierReplacesIt() {
    var undecided = makeDetector()
    _ = pressRightOption(&undecided)
    XCTAssertEqual(
      undecided.keyDown(keyCode: 49, modifiers: [.option], isRepeat: false).events,
      [event(.interrupted, rightOption), event(.pressed, optionSpace)])

    // Otherwise the hold would wait for a release that is no longer tracked.
    var holding = makeDetector()
    _ = pressRightOption(&holding)
    _ = holding.confirmHold()
    XCTAssertEqual(
      holding.keyDown(keyCode: 49, modifiers: [.option], isRepeat: false).events,
      [event(.released, rightOption), event(.pressed, optionSpace)])
  }
}

final class KeyActionTests: XCTestCase {
  private func actions(
    _ trigger: KeyTrigger, _ behavior: KeyBehavior, isRecording: Bool,
    _ events: [KeyPressDetector.Event.Kind]
  ) -> [KeyAction] {
    let binding = KeyBinding(trigger: trigger, behavior: behavior)
    return events.map { KeyAction(for: $0, binding: binding, isRecording: isRecording) }
  }

  private let modifier = KeyTrigger.modifier(.rightOption)
  private let combination = KeyTrigger.combination(.dictateDefault)

  func testPressedCombinationTogglesAtOnceAndIgnoresItsRelease() {
    XCTAssertEqual(
      actions(combination, .press, isRecording: false, [.pressed, .tapped]), [.start, .none])
    XCTAssertEqual(
      actions(combination, .press, isRecording: true, [.held, .released]), [.none, .none])
    XCTAssertEqual(actions(combination, .press, isRecording: true, [.pressed]), [.finish])
  }

  func testPressedModifierTogglesWhenItComesUp() {
    XCTAssertEqual(
      actions(modifier, .press, isRecording: false, [.pressed, .tapped]), [.none, .start])
    XCTAssertEqual(
      actions(modifier, .press, isRecording: false, [.pressed, .held, .released]),
      [.none, .none, .none])
    XCTAssertEqual(
      actions(modifier, .press, isRecording: true, [.pressed, .tapped]), [.none, .finish])
    // A slow second press must still finish the recording.
    XCTAssertEqual(actions(modifier, .press, isRecording: true, [.held]), [.finish])
  }

  func testHoldDiscardsAShortPress() {
    for trigger in [modifier, combination] {
      XCTAssertEqual(
        actions(trigger, .hold, isRecording: false, [.pressed, .tapped]), [.prepare, .discard])
      XCTAssertEqual(
        actions(trigger, .hold, isRecording: false, [.pressed, .held, .released]),
        [.prepare, .startHold, .finishHold])
    }
  }

  func testInterruptedPressAlwaysDiscards() {
    for behavior in KeyBehavior.allCases {
      XCTAssertEqual(actions(modifier, behavior, isRecording: false, [.interrupted]), [.discard])
    }
  }
}
