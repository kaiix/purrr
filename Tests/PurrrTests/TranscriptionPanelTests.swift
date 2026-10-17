import AppKit
import XCTest

@testable import Purrr

final class TranscriptionPanelTests: XCTestCase {
  @MainActor
  func testRepeatedPresentationIsImmediatelyVisibleWithoutStealingFocus() throws {
    _ = NSApplication.shared
    let content = NSView()
    let controller = TranscriptionPanelController(contentView: content)
    let panel = try XCTUnwrap(content.window)
    defer { controller.hide() }

    for _ in 0..<3 {
      controller.show()
      XCTAssertTrue(panel.isVisible)
      XCTAssertEqual(panel.alphaValue, 1)
      XCTAssertFalse(panel.canBecomeKey)
      XCTAssertFalse(panel.canBecomeMain)
      let shadow = try XCTUnwrap(panel.childWindows?.first)
      XCTAssertTrue(shadow.isVisible)
      XCTAssertEqual(shadow.alphaValue, 1)

      controller.hide()
      XCTAssertFalse(panel.isVisible)
      XCTAssertFalse(shadow.isVisible)
    }
  }

  @MainActor
  func testRecordingRecoversAnOrderedOutOrTransparentPanel() throws {
    _ = NSApplication.shared
    let content = NSView()
    let controller = TranscriptionPanelController(contentView: content)
    let panel = try XCTUnwrap(content.window)
    defer { controller.hide() }

    controller.show()
    panel.orderOut(nil)
    controller.ensureVisibleWhileRecording()
    XCTAssertTrue(panel.isVisible)
    XCTAssertEqual(panel.alphaValue, 1)

    panel.alphaValue = 0
    controller.ensureVisibleWhileRecording()
    XCTAssertTrue(panel.isVisible)
    XCTAssertEqual(panel.alphaValue, 1)
    XCTAssertEqual(panel.childWindows?.first?.alphaValue, 1)
  }
}
