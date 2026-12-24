import AppKit
import XCTest

@testable import Purrr

final class TranscriptionPanelTests: XCTestCase {
  @MainActor
  func testRepeatedPresentationIsImmediatelyVisibleWithoutStealingFocus() async throws {
    _ = NSApplication.shared
    let content = NSView()
    let panel = VisibilityPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    let controller = TranscriptionPanelController(contentView: content, panel: panel)
    controller.prepare()
    let shadow = try XCTUnwrap(panel.childWindows?.first)
    defer { panel.close() }
    assertParked(panel, shadow)
    let parkedFrame = panel.frame
    let presentationCount = panel.presentationCount

    for _ in 0..<3 {
      let interactive = expectation(description: "The strip accepts clicks after presentation")
      panel.onAcceptClicks = { interactive.fulfill() }
      controller.show(opening: true)
      XCTAssertTrue(panel.isVisible)
      XCTAssertEqual(content.alphaValue, 1)
      XCTAssertEqual(panel.frame, parkedFrame)
      XCTAssertEqual(panel.presentationCount, presentationCount)
      XCTAssertEqual(panel.frame.size, TranscriptionBarLayout.panelSize)
      XCTAssertEqual(panel.alphaValue, 1)
      XCTAssertFalse(panel.canBecomeKey)
      XCTAssertFalse(panel.canBecomeMain)
      XCTAssertTrue(panel.childWindows?.first === shadow)
      XCTAssertTrue(shadow.isVisible)
      XCTAssertTrue(shadow.ignoresMouseEvents)
      XCTAssertEqual(shadow.contentView?.alphaValue, 1)
      XCTAssertGreaterThan(shadow.frame.width, panel.frame.width)
      XCTAssertEqual(shadow.frame.midX, panel.frame.midX, accuracy: 0.5)
      XCTAssertEqual(shadow.frame.midY, panel.frame.midY, accuracy: 0.5)
      XCTAssertEqual(shadow.alphaValue, 1)
      let result = await XCTWaiter.fulfillment(of: [interactive], timeout: 2)
      XCTAssertEqual(result, .completed)
      XCTAssertFalse(panel.ignoresMouseEvents)

      controller.hide()
      controller.ensureVisibleWhileRecording()
      assertParked(panel, shadow)
    }
  }

  @MainActor
  private func assertParked(_ windows: NSWindow...) {
    for window in windows {
      XCTAssertTrue(window.isVisible, "The window should stay ordered in between sessions.")
      XCTAssertEqual(window.contentView?.alphaValue, 0)
      XCTAssertTrue(window.ignoresMouseEvents)
      XCTAssertFalse(window.isKeyWindow)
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
  func testFirstMissingWindowRetryDoesNotHideItFirst() {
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

    XCTAssertEqual(panel.orderOutCount, 0)
  }

  @MainActor
  func testPersistentSpaceLossRecreatesWindowsButPreservesContentAndFocus() throws {
    _ = NSApplication.shared
    let panel = VisibilityPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    let content = NSView()
    let controller = TranscriptionPanelController(
      contentView: content, panel: panel,
      windowServerVisibility: { $0 !== panel })
    defer { controller.hide() }
    controller.show()
    let shadow = try XCTUnwrap(panel.childWindows?.first)
    panel.simulatesInactiveSpace = true
    panel.keepsInactive = true

    controller.ensureVisibleWhileRecording(now: 100)
    XCTAssertFalse(panel.isOnActiveSpace)
    XCTAssertEqual(panel.orderOutCount, 0)
    controller.ensureVisibleWhileRecording(now: 100.9)
    XCTAssertEqual(panel.orderOutCount, 0)

    controller.ensureVisibleWhileRecording(now: 101)
    let replacement = try XCTUnwrap(content.window)
    XCTAssertFalse(replacement === panel)
    XCTAssertFalse(panel.isVisible)
    XCTAssertNil(panel.contentView)
    XCTAssertTrue(panel.childWindows?.isEmpty ?? true)
    XCTAssertFalse(shadow.isVisible)
    XCTAssertTrue(replacement.isVisible)
    XCTAssertTrue(replacement.contentView === content)
    XCTAssertEqual(replacement.alphaValue, 1)
    XCTAssertFalse(replacement.isKeyWindow)
    XCTAssertFalse(replacement.canBecomeKey)
    let replacementShadow = try XCTUnwrap(replacement.childWindows?.first)
    XCTAssertFalse(replacementShadow === shadow)
    XCTAssertTrue(replacementShadow.isVisible)

    controller.ensureVisibleWhileRecording(now: 102)
    XCTAssertTrue(content.window === replacement)
    controller.hide()
    assertParked(replacement, replacementShadow)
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
    let content = NSView()
    var serverQueries = 0
    let controller = TranscriptionPanelController(
      contentView: content, panel: panel,
      windowServerVisibility: { _ in
        serverQueries += 1
        return false
      })
    defer { controller.hide() }
    controller.show()
    let initialCount = panel.presentationCount

    controller.ensureVisibleWhileRecording(now: 100)
    controller.ensureVisibleWhileRecording(now: 100.1)
    controller.ensureVisibleWhileRecording(now: 100.9)
    XCTAssertEqual(panel.presentationCount, initialCount + 1)
    XCTAssertEqual(serverQueries, 1)
    controller.ensureVisibleWhileRecording(now: 101)
    let replacement = content.window
    XCTAssertFalse(replacement === panel)
    XCTAssertEqual(serverQueries, 2)
    controller.ensureVisibleWhileRecording(now: 101.1)
    XCTAssertTrue(content.window === replacement)
    XCTAssertEqual(serverQueries, 2)
  }

  @MainActor
  func testMissingWindowConfirmationDoesNotSurviveVisibilityUncertaintyOrANewSession() {
    _ = NSApplication.shared
    let panel = VisibilityPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    var serverVisible: Bool? = false
    let controller = TranscriptionPanelController(
      contentView: NSView(), panel: panel, windowServerVisibility: { _ in serverVisible })
    defer { controller.hide() }
    controller.show()

    let observations: [Bool?] = [false, true, false, nil, false]
    for (index, observation) in observations.enumerated() {
      serverVisible = observation
      controller.ensureVisibleWhileRecording(now: 100 + Double(index))
      XCTAssertEqual(panel.orderOutCount, 0)
    }
    controller.hide()
    controller.show()
    let count = panel.presentationCount
    controller.ensureVisibleWhileRecording(now: 105)
    XCTAssertEqual(panel.presentationCount, count + 1, "A new session must retry in place.")
    XCTAssertEqual(panel.orderOutCount, 0)
    XCTAssertNotNil(panel.contentView)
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

  @MainActor
  func testActiveScreenIndexFollowsFocusedWindowAcrossMultiMonitorLayouts() {
    let primary = CGRect(x: 0, y: 0, width: 1728, height: 1117)
    let externalAbove = CGRect(x: 0, y: 1117, width: 2560, height: 1440)
    let externalRight = CGRect(x: 1728, y: 0, width: 2560, height: 1440)
    let screens = [primary, externalAbove, externalRight]

    // AX origin is top-left of primary display (y increases downward):
    // a window centered at AX y = -600 flips to Cocoa y = 1117 - (-600) = 1717 -> externalAbove.
    XCTAssertEqual(
      TranscriptionPanelController.activeScreenIndex(
        screenFrames: screens,
        focusedWindowAXFrame: CGRect(x: 400, y: -900, width: 1000, height: 600),
        mouseLocation: NSPoint(x: 100, y: 100)
      ),
      1
    )

    // Focused window on the right monitor overrides pointer on primary monitor.
    XCTAssertEqual(
      TranscriptionPanelController.activeScreenIndex(
        screenFrames: screens,
        focusedWindowAXFrame: CGRect(x: 2000, y: 200, width: 800, height: 600),
        mouseLocation: NSPoint(x: 100, y: 100)
      ),
      2
    )

    // When AX window frame is unavailable without separate spaces, fall back to the pointer screen
    // rather than NSScreen.main (which stays fixed on the primary display).
    XCTAssertEqual(
      TranscriptionPanelController.activeScreenIndex(
        screenFrames: screens,
        focusedWindowAXFrame: nil,
        mouseLocation: NSPoint(x: 2200, y: 500),
        mainScreenIndex: 0,
        screensHaveSeparateSpaces: false
      ),
      2
    )

    // With separate spaces enabled and no AX window frame, prefer NSScreen.main over a pointer
    // left behind on another display.
    XCTAssertEqual(
      TranscriptionPanelController.activeScreenIndex(
        screenFrames: screens,
        focusedWindowAXFrame: nil,
        mouseLocation: NSPoint(x: 100, y: 100),
        mainScreenIndex: 2,
        screensHaveSeparateSpaces: true
      ),
      2
    )

    // A window dragged partly off-screen whose center lies outside all displays still picks the
    // screen holding the largest visible portion instead of jumping to the pointer screen.
    XCTAssertEqual(
      TranscriptionPanelController.activeScreenIndex(
        screenFrames: screens,
        focusedWindowAXFrame: CGRect(x: 3900, y: 200, width: 1000, height: 600),
        mouseLocation: NSPoint(x: 100, y: 100)
      ),
      2
    )

    // A zero-sized AX frame at (0, 0) must not flip onto a display arranged directly above primary.
    XCTAssertEqual(
      TranscriptionPanelController.activeScreenIndex(
        screenFrames: screens,
        focusedWindowAXFrame: .zero,
        mouseLocation: NSPoint(x: 2200, y: 500)
      ),
      2
    )

    XCTAssertNil(
      TranscriptionPanelController.activeScreenIndex(
        screenFrames: [],
        focusedWindowAXFrame: CGRect(x: 100, y: 100, width: 400, height: 300),
        mouseLocation: NSPoint(x: 100, y: 100)
      )
    )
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
  var keepsInactive = false

  var onAcceptClicks: (() -> Void)?
  override var ignoresMouseEvents: Bool {
    didSet {
      if !ignoresMouseEvents { onAcceptClicks?() }
    }
  }

  var actuallyOrderedIn: Bool { super.isVisible }
  override var isVisible: Bool { simulatesOrderedIn || super.isVisible }

  override var isOnActiveSpace: Bool { !simulatesInactiveSpace }
  override var occlusionState: NSWindow.OcclusionState {
    simulatesOcclusion ? [] : [.visible]
  }

  override func orderFrontRegardless() {
    super.orderFrontRegardless()
    presentationCount += 1
    if !keepsInactive { simulatesInactiveSpace = false }
    if !keepsOccluded { simulatesOcclusion = false }
  }

  override func orderOut(_ sender: Any?) {
    orderOutCount += 1
    super.orderOut(sender)
  }
}
