import CoreGraphics
import XCTest

@testable import Purrr

final class UserInteractionTests: XCTestCase {
  private let monitor = GlobalShortcutMonitor()
  private var interactions = 0

  override func setUp() {
    monitor.onUserInteraction = { [unowned self] in interactions += 1 }
  }

  private func key(_ code: CGKeyCode, flags: CGEventFlags = [], isRepeat: Bool = false) throws {
    let event = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true))
    event.flags = flags
    event.setIntegerValueField(.keyboardEventAutorepeat, value: isRepeat ? 1 : 0)
    _ = monitor.consume(type: .keyDown, event: event)
  }

  func testEveryKeyAndMouseButtonCounts() throws {
    // F5 and a key held since before the session do not refresh submitted text, but can move focus.
    try key(96)
    try key(125, isRepeat: true)
    XCTAssertEqual(interactions, 2)

    for type in [CGEventType.leftMouseDown, .rightMouseDown, .otherMouseDown] {
      let event = try XCTUnwrap(
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: .zero, mouseButton: .left))
      XCTAssertFalse(monitor.consume(type: type, event: event))
    }
    XCTAssertEqual(interactions, 5)
  }
}
