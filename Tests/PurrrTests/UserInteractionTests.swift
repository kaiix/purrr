import CoreGraphics
import XCTest

@testable import Purrr

final class UserInteractionTests: XCTestCase {
  private let monitor = GlobalShortcutMonitor()
  private var interactions = 0

  override func setUp() {
    monitor.onUserInteraction = { [unowned self] in interactions += 1 }
  }

  @discardableResult
  private func key(
    _ code: CGKeyCode, flags: CGEventFlags = [], isRepeat: Bool = false,
    type: CGEventType = .keyDown
  ) throws -> Bool {
    let event = try XCTUnwrap(
      CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: type != .keyUp))
    event.flags = flags
    event.setIntegerValueField(.keyboardEventAutorepeat, value: isRepeat ? 1 : 0)
    return monitor.consume(type: type, event: event)
  }

  private func click(_ type: CGEventType) throws -> Bool {
    let event = try XCTUnwrap(
      CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: .zero, mouseButton: .left))
    return monitor.consume(type: type, event: event)
  }

  func testEveryKeyAndMouseButtonCounts() throws {
    // F5 and a key held since before the session do not refresh submitted text, but can move focus.
    try key(96)
    try key(125, isRepeat: true)
    XCTAssertEqual(interactions, 2)

    for type in [CGEventType.leftMouseDown, .rightMouseDown, .otherMouseDown] {
      XCTAssertFalse(try click(type))
    }
    XCTAssertEqual(interactions, 5)
  }

  func testAShortcutHeldPastItsModifierNeitherCountsNorReachesTheApp() throws {
    monitor.setBindings(
      dictate: [KeyBinding(trigger: .combination(.dictateDefault), behavior: .press)], translate: [])

    XCTAssertTrue(try key(49, flags: .maskAlternate))
    XCTAssertTrue(try key(49, flags: .maskAlternate, isRepeat: true))
    XCTAssertTrue(try key(49, isRepeat: true), "The modifier came up first")
    XCTAssertTrue(try key(49, type: .keyUp))
    XCTAssertEqual(interactions, 0)
  }

  func testAKeyWorksNormallyAfterItsShortcutReleaseWasMissed() throws {
    monitor.setBindings(
      dictate: [KeyBinding(trigger: .combination(.dictateDefault), behavior: .press)], translate: [])
    try key(49, flags: .maskAlternate)

    XCTAssertFalse(try key(49))
    XCTAssertFalse(try key(49, isRepeat: true))
    XCTAssertFalse(try key(49, type: .keyUp))
    XCTAssertEqual(interactions, 2)
  }

  func testSuspendingCountsBecauseLaterInputGoesUnnoticed() {
    monitor.isSuspended = true
    XCTAssertEqual(interactions, 1)
  }

  func testClickingAnyMouseButtonInterruptsALoneModifier() throws {
    monitor.setBindings(
      dictate: [KeyBinding(trigger: .modifier(.leftOption), behavior: .press)], translate: [])
    let optionDown = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x20)

    for type in [CGEventType.leftMouseDown, .rightMouseDown, .otherMouseDown] {
      var kinds: [KeyPressDetector.Event.Kind] = []
      let interrupted = expectation(description: "Interrupted")
      monitor.onKey = {
        kinds.append($0.kind)
        if kinds.count == 2 { interrupted.fulfill() }
      }
      try key(58, flags: optionDown, type: .flagsChanged)
      XCTAssertFalse(try click(type))
      try key(58, type: .flagsChanged)
      wait(for: [interrupted], timeout: 2)
      XCTAssertEqual(kinds, [.pressed, .interrupted])
    }
  }
}
