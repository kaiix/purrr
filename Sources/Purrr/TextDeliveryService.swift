import AppKit
import ApplicationServices
import Foundation

enum DeliveryResult {
  case pasted
  case copiedBecauseFocusChanged
  case copiedBecauseAccessibilityUnavailable
  case copiedBecausePasteFailed

  var message: String {
    switch self {
    case .pasted:
      "Inserted"
    case .copiedBecauseFocusChanged:
      "Focus changed — copied"
    case .copiedBecauseAccessibilityUnavailable:
      "Accessibility unavailable — copied"
    case .copiedBecausePasteFailed:
      "Paste failed — copied"
    }
  }
}

final class TextDeliveryService {
  private static let recoveryDuration: TimeInterval = 10
  private static let recoveryPollingInterval: Duration = .milliseconds(100)

  private var recovery: DestinationRecovery?
  private let frontmostApplication: () -> NSRunningApplication?

  init(
    frontmostApplication: @escaping () -> NSRunningApplication? = {
      NSWorkspace.shared.frontmostApplication
    }
  ) {
    self.frontmostApplication = frontmostApplication
  }

  func captureDestination() -> CapturedDestination? {
    recovery = nil
    guard let application = frontmostApplication() else { return nil }
    let processIdentifier = application.processIdentifier
    let focusedElement = AccessibilityReader.focusedElement()
    if focusedElement == nil,
      let window = AccessibilityReader.focusedWindow(processIdentifier: processIdentifier),
      AccessibilityReader.enableManualAccessibility(processIdentifier: processIdentifier)
    {
      recovery = DestinationRecovery(processIdentifier: processIdentifier, window: window)
    }
    return CapturedDestination(
      processIdentifier: processIdentifier,
      bundleIdentifier: application.bundleIdentifier,
      focusedElement: focusedElement
    )
  }

  /// Call for every click or key press, which may move focus before recovery finishes.
  func handleUserInteraction() {
    recovery?.abandon()
  }

  /// Waits for the focused element that was unavailable to the latest `captureDestination()`.
  @MainActor
  func recoverFocusedElement() async -> AXUIElement? {
    let deadline = ProcessInfo.processInfo.systemUptime + Self.recoveryDuration
    while let processIdentifier = recovery?.processIdentifier, recovery?.isAbandoned == false,
      ProcessInfo.processInfo.systemUptime < deadline
    {
      try? await Task.sleep(for: Self.recoveryPollingInterval)
      guard !Task.isCancelled else { return nil }
      let snapshot = DestinationRecovery.Snapshot(
        processIdentifier: frontmostApplication()?.processIdentifier,
        window: AccessibilityReader.focusedWindow(processIdentifier: processIdentifier),
        editableElement: AccessibilityReader.focusedEditableElement(
          processIdentifier: processIdentifier)
      )
      if let element = recovery?.observe(snapshot) {
        return element
      }
    }
    return nil
  }

  func deliver(_ text: String, to destination: CapturedDestination?) -> DeliveryResult {
    let pasteboard = NSPasteboard.general
    let previousString = pasteboard.string(forType: .string)
    pasteboard.clearContents()
    guard pasteboard.setString(text, forType: .string) else {
      return .copiedBecausePasteFailed
    }
    let insertedChangeCount = pasteboard.changeCount

    guard AXIsProcessTrusted() else {
      return .copiedBecauseAccessibilityUnavailable
    }
    guard let destination,
      frontmostApplication()?.processIdentifier == destination.processIdentifier,
      let originalElement = destination.focusedElement,
      let currentElement = AccessibilityReader.focusedElement(),
      CFEqual(originalElement, currentElement)
    else {
      return .copiedBecauseFocusChanged
    }

    guard let source = CGEventSource(stateID: .combinedSessionState),
      let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: true),
      let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: false)
    else {
      return .copiedBecausePasteFailed
    }
    keyDown.flags = .maskCommand
    keyUp.flags = .maskCommand
    keyDown.post(tap: .cghidEventTap)
    keyUp.post(tap: .cghidEventTap)

    if let previousString {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
        guard pasteboard.changeCount == insertedChangeCount,
          pasteboard.string(forType: .string) == text
        else {
          return
        }
        pasteboard.clearContents()
        pasteboard.setString(previousString, forType: .string)
      }
    }
    return .pasted
  }

  static func requestAccessibilityPermission() {
    let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
    _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
  }

}
