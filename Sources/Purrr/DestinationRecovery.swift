import ApplicationServices

/// Identifies the typing destination of an app that exposed no focused element when the session
/// began. Electron apps build their accessibility tree only on request, which can take seconds.
///
/// A late answer is accepted only while nothing suggests that focus has moved since the start.
/// Window identity alone is not enough: one window can hold several conversations.
struct DestinationRecovery {
  struct Snapshot {
    let processIdentifier: pid_t?
    let window: AXUIElement?
    /// The focused element, when it accepts text.
    let editableElement: AXUIElement?
  }

  let processIdentifier: pid_t
  let window: AXUIElement
  private(set) var isAbandoned = false
  private var candidate: AXUIElement?

  init(processIdentifier: pid_t, window: AXUIElement) {
    self.processIdentifier = processIdentifier
    self.window = window
  }

  /// A click or key press may have moved focus before the original element was known.
  mutating func abandon() {
    isAbandoned = true
    candidate = nil
  }

  /// Returns the destination once two consecutive snapshots agree on it.
  mutating func observe(_ snapshot: Snapshot) -> AXUIElement? {
    guard !isAbandoned else { return nil }
    guard snapshot.processIdentifier == processIdentifier else {
      abandon()
      return nil
    }
    if let currentWindow = snapshot.window, !CFEqual(currentWindow, window) {
      abandon()
      return nil
    }
    guard snapshot.window != nil, let element = snapshot.editableElement else {
      candidate = nil
      return nil
    }
    if let candidate, CFEqual(candidate, element) {
      return element
    }
    candidate = element
    return nil
  }
}
