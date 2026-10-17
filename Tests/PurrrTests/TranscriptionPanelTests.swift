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

  @MainActor
  func testRecordingRecoversMissingWindowWithoutHidingItFirst() {
    _ = NSApplication.shared
    let panel = VisibilityPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    let controller = TranscriptionPanelController(
      contentView: NSView(), panel: panel, windowServerVisibility: { _ in false })
    defer { controller.hide() }
    controller.show()

    panel.simulatesInactiveSpace = true
    XCTAssertTrue(panel.isVisible)
    XCTAssertEqual(panel.alphaValue, 1)
    controller.ensureVisibleWhileRecording(now: 100)
    XCTAssertTrue(panel.isOnActiveSpace)

    panel.simulatesOcclusion = true
    controller.ensureVisibleWhileRecording(now: 102)
    XCTAssertTrue(panel.occlusionState.contains(.visible))
    XCTAssertEqual(panel.orderOutCount, 0)
  }

  @MainActor
  func testOnscreenWindowDoesNotFlashWhenOcclusionFlagsDisagree() {
    _ = NSApplication.shared
    let panel = VisibilityPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    let controller = TranscriptionPanelController(
      contentView: NSView(), panel: panel, windowServerVisibility: { _ in true })
    defer { controller.hide() }
    controller.show()
    panel.keepsOccluded = true
    panel.simulatesOcclusion = true
    let initialCount = panel.presentationCount

    controller.ensureVisibleWhileRecording(now: 100)
    controller.ensureVisibleWhileRecording(now: 100.1)
    controller.ensureVisibleWhileRecording(now: 100.9)
    XCTAssertEqual(panel.presentationCount, initialCount)

    panel.simulatesInactiveSpace = true
    controller.ensureVisibleWhileRecording(now: 101)
    XCTAssertEqual(panel.presentationCount, initialCount)
    XCTAssertEqual(panel.orderOutCount, 0)
  }

  @MainActor
  func testPersistentMissingWindowRecoveryIsStillThrottled() {
    _ = NSApplication.shared
    let panel = VisibilityPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    let controller = TranscriptionPanelController(
      contentView: NSView(), panel: panel, windowServerVisibility: { _ in false })
    defer { controller.hide() }
    controller.show()
    let initialCount = panel.presentationCount

    controller.ensureVisibleWhileRecording(now: 100)
    controller.ensureVisibleWhileRecording(now: 100.1)
    controller.ensureVisibleWhileRecording(now: 100.9)
    XCTAssertEqual(panel.presentationCount, initialCount + 1)
    controller.ensureVisibleWhileRecording(now: 101)
    XCTAssertEqual(panel.presentationCount, initialCount + 2)
    XCTAssertEqual(panel.orderOutCount, 0)
  }

  @MainActor
  func testUnavailableServerMetadataDoesNotTurnOrdinaryOcclusionIntoRecovery() {
    _ = NSApplication.shared
    let panel = VisibilityPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    let controller = TranscriptionPanelController(
      contentView: NSView(), panel: panel, windowServerVisibility: { _ in nil })
    defer { controller.hide() }
    controller.show()
    panel.simulatesOcclusion = true
    let initialCount = panel.presentationCount

    controller.ensureVisibleWhileRecording(now: 100)
    XCTAssertEqual(panel.presentationCount, initialCount)

    panel.simulatesInactiveSpace = true
    controller.ensureVisibleWhileRecording(now: 101)
    XCTAssertEqual(panel.presentationCount, initialCount + 1)
    XCTAssertEqual(panel.orderOutCount, 0)
  }

  @MainActor
  func testWindowServerVisibilityOverridesHealthyNativeFlags() {
    _ = NSApplication.shared
    let panel = VisibilityPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    let controller = TranscriptionPanelController(contentView: NSView(), panel: panel)
    defer { controller.hide() }
    controller.show()
    panel.orderOut(nil)
    panel.simulatesOrderedIn = true
    XCTAssertTrue(panel.isVisible)
    XCTAssertTrue(panel.isOnActiveSpace)
    XCTAssertTrue(panel.occlusionState.contains(.visible))
    XCTAssertFalse(panel.actuallyOrderedIn)

    controller.ensureVisibleWhileRecording(now: 100)

    XCTAssertTrue(panel.actuallyOrderedIn)
  }

  @MainActor
  func testRecordingMovesAnOffscreenWindowBackToAVisibleDisplay() throws {
    _ = NSApplication.shared
    let content = NSView()
    let controller = TranscriptionPanelController(contentView: content)
    let panel = try XCTUnwrap(content.window)
    defer { controller.hide() }
    controller.show()
    panel.setFrameOrigin(NSPoint(x: -100_000, y: -100_000))

    controller.ensureVisibleWhileRecording()

    XCTAssertTrue(NSScreen.screens.contains { $0.visibleFrame.contains(panel.frame) })
  }
}

@MainActor
private final class VisibilityPanel: NSPanel {
  var simulatesInactiveSpace = false
  var simulatesOcclusion = false
  var keepsOccluded = false
  var presentationCount = 0
  var simulatesOrderedIn = false
  var orderOutCount = 0

  var actuallyOrderedIn: Bool { super.isVisible }
  override var isVisible: Bool { simulatesOrderedIn || super.isVisible }

  override var isOnActiveSpace: Bool { !simulatesInactiveSpace }
  override var occlusionState: NSWindow.OcclusionState {
    simulatesOcclusion ? [] : [.visible]
  }

  override func orderFrontRegardless() {
    super.orderFrontRegardless()
    presentationCount += 1
    simulatesInactiveSpace = false
    if !keepsOccluded { simulatesOcclusion = false }
  }

  override func orderOut(_ sender: Any?) {
    orderOutCount += 1
    super.orderOut(sender)
  }
}
