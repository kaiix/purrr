import AppKit
import ApplicationServices
import Carbon
import Foundation
import os

/// Ephemeral visible text read from the active destination window during recording.
/// Never persisted to disk or written to logs.
struct ScreenContextSnapshot: Sendable, Equatable {
  let windowTitle: String?
  let visibleText: String
  let isTerminal: Bool

  var isEmpty: Bool {
    let hasTitle = windowTitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    let hasBody = !visibleText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    return !hasTitle && !hasBody
  }
}

enum ScreenContextCaptureOutcome: Sendable, Equatable {
  case captured(ScreenContextSnapshot)
  case refused
  case unavailable
}

protocol ScreenContextCapturing: Sendable {
  func capture(for destination: CapturedDestination) async -> ScreenContextCaptureOutcome
  /// Reads the text around the cursor, or returns `nil` when it is unavailable or off limits.
  func insertionPoint(for destination: CapturedDestination) async -> InsertionPoint?
}

private struct SendableAXElement: @unchecked Sendable {
  let value: AXUIElement
}

/// Captures visible text from the active window of the destination app in memory only,
/// anchored around the focused control and bounded by strict time, node, and privacy limits.
final class ScreenContextCapture: ScreenContextCapturing {
  private static let queue = DispatchQueue(
    label: "io.github.kaiix.purrr.screen-context",
    qos: .userInitiated,
    attributes: .concurrent
  )
  private static let messagingTimeoutSeconds: Float = 0.08
  private static let wallClockBudgetSeconds: Double = 0.15
  private static let maximumVisitedNodes = 500
  private static let maximumDepth = 28
  private static let maximumParentHops = 24
  private static let maximumCapturedCharacters = 16_000
  private static let maximumTextAreaCharacters = 12_000
  private static let maximumTailCharacters = 8_000
  private static let maximumChildrenPerNode = 150
  private static let maximumInsertionPointCharacters = 2_000

  static let sensitiveBundleIdentifiers: Set<String> = [
    "com.1password.1password", "com.agilebits.onepassword7", "com.bitwarden.desktop",
    "org.keepassxc.keepassxc", "com.apple.Passwords", "com.apple.keychainaccess",
    "com.lastpass.LastPass", "com.dashlane.Dashlane", "com.enpass.Enpass",
  ]

  private static let privateWindowMarkers = [
    "private browsing", "incognito", "inprivate", "无痕", "隐私浏览", "私密浏览",
  ]

  private static let alwaysSkipRoles: Set<String> = [
    "AXSecureTextField", "AXMenuBar", "AXMenu", "AXScrollBar",
    "AXSplitter", "AXRuler", "AXOutline", "AXGrowArea",
  ]

  private static let skipSubroles: Set<String> = [
    "AXSecureTextField", "AXLandmarkNavigation", "AXLandmarkBanner",
    "AXLandmarkSearch", "AXLandmarkContentInfo",
  ]

  private static let skipRoleDescriptions = ["sidebar", "navigation", "边栏", "侧边栏", "导航"]

  static func isSensitiveApplication(bundleIdentifier: String?) -> Bool {
    bundleIdentifier.map(sensitiveBundleIdentifiers.contains) ?? false
  }

  static func isPrivateBrowsingTitle(_ title: String?) -> Bool {
    guard let title, !title.isEmpty else { return false }
    let normalized = title.lowercased()
    return privateWindowMarkers.contains { normalized.contains($0) }
  }

  /// Native window toolbars sit near the top (`depth <= 2`); web/Electron apps sometimes wrap
  /// workspace regions in ARIA `AXToolbar`, so inner toolbars are traversed.
  static func shouldSkipContainer(
    role: String,
    subrole: String,
    roleDescription: String,
    depth: Int,
    insideWebArea: Bool
  ) -> Bool {
    if alwaysSkipRoles.contains(role) || skipSubroles.contains(subrole) { return true }
    if role == "AXToolbar" && !insideWebArea && depth <= 2 { return true }
    let lowered = roleDescription.lowercased()
    return skipRoleDescriptions.contains { lowered.contains($0) }
  }

  func capture(for destination: CapturedDestination) async -> ScreenContextCaptureOutcome {
    guard AXIsProcessTrusted() else { return .unavailable }
    guard destination.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
      return .unavailable
    }
    guard !Self.isSensitiveApplication(bundleIdentifier: destination.bundleIdentifier) else {
      return .refused
    }
    guard !IsSecureEventInputEnabled() else { return .refused }

    let processIdentifier = destination.processIdentifier
    let bundleIdentifier = destination.bundleIdentifier
    let focusedElement = destination.focusedElement.map(SendableAXElement.init)
    let state = OSAllocatedUnfairLock<
      (cancelled: Bool, continuation: CheckedContinuation<ScreenContextCaptureOutcome, Never>?)
    >(initialState: (false, nil))

    return await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        let shouldStart = state.withLock { current -> Bool in
          if current.cancelled { return false }
          current.continuation = continuation
          return true
        }
        guard shouldStart else {
          continuation.resume(returning: .unavailable)
          return
        }
        Self.queue.async {
          let outcome = Self.captureSynchronously(
            processIdentifier: processIdentifier,
            bundleIdentifier: bundleIdentifier,
            focusedElement: focusedElement?.value,
            isCancelled: { state.withLock { $0.cancelled } }
          )
          let pending = state.withLock {
            current -> CheckedContinuation<ScreenContextCaptureOutcome, Never>? in
            let next = current.continuation
            current.continuation = nil
            return next
          }
          pending?.resume(returning: outcome)
        }
      }
    } onCancel: {
      let pending = state.withLock {
        current -> CheckedContinuation<ScreenContextCaptureOutcome, Never>? in
        current.cancelled = true
        let next = current.continuation
        current.continuation = nil
        return next
      }
      pending?.resume(returning: .unavailable)
    }
  }

  func insertionPoint(for destination: CapturedDestination) async -> InsertionPoint? {
    // The cursor of a terminal does not say where a command line starts or ends.
    guard AXIsProcessTrusted(),
      destination.processIdentifier != ProcessInfo.processInfo.processIdentifier,
      !Self.isSensitiveApplication(bundleIdentifier: destination.bundleIdentifier),
      !TerminalApplication.matches(destination.bundleIdentifier),
      let focusedElement = destination.focusedElement.map(SendableAXElement.init)
    else { return nil }
    return await withCheckedContinuation { continuation in
      Self.queue.async {
        continuation.resume(returning: Self.insertionPoint(in: focusedElement.value))
      }
    }
  }

  private static func insertionPoint(in element: AXUIElement) -> InsertionPoint? {
    applyTimeout(to: element)
    defer { AXUIElementSetMessagingTimeout(element, 0) }
    guard !IsSecureEventInputEnabled(), !isSecureTextField(element) else { return nil }
    if let window = AccessibilityReader.elementAttribute(element, kAXWindowAttribute as String) {
      applyTimeout(to: window)
      let title = AccessibilityReader.stringAttribute(window, kAXTitleAttribute as String)
      if isPrivateBrowsingTitle(title) { return nil }
    }
    guard
      let text = AccessibilityReader.textAroundSelection(
        of: element, limit: maximumInsertionPointCharacters)
    else { return nil }
    // Some apps report the placeholder of an empty field as its text.
    let placeholder = AccessibilityReader.stringAttribute(
      element, kAXPlaceholderValueAttribute as String)
    if let placeholder, !placeholder.isEmpty, text.before + text.after == placeholder { return nil }
    return InsertionPoint(before: text.before, after: text.after)
  }

  private static func captureSynchronously(
    processIdentifier: pid_t,
    bundleIdentifier: String?,
    focusedElement: AXUIElement?,
    isCancelled: () -> Bool
  ) -> ScreenContextCaptureOutcome {
    let deadline = CFAbsoluteTimeGetCurrent() + wallClockBudgetSeconds
    func hasBudget() -> Bool { !isCancelled() && CFAbsoluteTimeGetCurrent() < deadline }
    guard hasBudget() else { return .unavailable }
    guard !IsSecureEventInputEnabled() else { return .refused }

    let application = AXUIElementCreateApplication(processIdentifier)
    applyTimeout(to: application)

    let activeFocus = resolvedFocusedElement(
      initial: focusedElement, application: application, processIdentifier: processIdentifier)
    // Restore the default timeout on a shared focused element so edit tracking is unaffected.
    defer {
      if let focusedElement { AXUIElementSetMessagingTimeout(focusedElement, 0) }
    }
    if let activeFocus {
      applyTimeout(to: activeFocus)
      if isSecureTextField(activeFocus) { return .refused }
    }

    guard hasBudget() else { return .unavailable }
    let ancestors = activeFocus.map { inspectAncestors(startingAt: $0, hasBudget: hasBudget) }
    guard hasBudget() else { return .unavailable }
    let window = resolvedWindow(
      activeFocus: activeFocus,
      ancestorWindow: ancestors?.window,
      application: application,
      hasBudget: hasBudget
    )
    if let window { applyTimeout(to: window) }

    guard hasBudget() else { return .unavailable }
    let windowTitle = window.flatMap {
      AccessibilityReader.stringAttribute($0, kAXTitleAttribute as String)
    }
    if isPrivateBrowsingTitle(windowTitle) { return .refused }
    guard hasBudget() else { return .unavailable }

    let isTerminal = TerminalApplication.matches(bundleIdentifier)
    let windowFrame = window.flatMap(AccessibilityReader.frame(of:))

    let visibleText: String
    if !hasBudget() {
      visibleText = ""
    } else if let ancestors {
      if let webArea = ancestors.webArea {
        visibleText = collectVisibleText(
          from: webArea, windowFrame: windowFrame, insideWebArea: true, hasBudget: hasBudget)
      } else if let textArea = ancestors.nearTextArea,
        shouldUseDirectTextAreaShortcut(
          textArea: textArea, isTerminal: isTerminal, windowFrame: windowFrame),
        let text = AccessibilityReader.visibleOrTailTextValue(
          of: textArea, maxLength: maximumTextAreaCharacters, tailLength: maximumTailCharacters)
      {
        visibleText = text
      } else if let anchor = ancestors.contentPane ?? window {
        visibleText = collectVisibleText(
          from: anchor, windowFrame: windowFrame, insideWebArea: false, hasBudget: hasBudget)
      } else {
        visibleText = ""
      }
    } else if let window {
      visibleText = collectVisibleText(
        from: window, windowFrame: windowFrame, insideWebArea: false, hasBudget: hasBudget)
    } else {
      visibleText = ""
    }

    guard !isCancelled() else { return .unavailable }
    let snapshot = ScreenContextSnapshot(
      windowTitle: windowTitle, visibleText: visibleText, isTerminal: isTerminal)
    return snapshot.isEmpty ? .unavailable : .captured(snapshot)
  }

  private static func applyTimeout(to element: AXUIElement) {
    AXUIElementSetMessagingTimeout(element, messagingTimeoutSeconds)
  }

  private static func isSecureTextField(_ element: AXUIElement) -> Bool {
    let attrs = AccessibilityReader.multipleAttributes(
      element, names: [kAXRoleAttribute as String, kAXSubroleAttribute as String])
    let role = (attrs[kAXRoleAttribute as String] as? String) ?? ""
    let subrole = (attrs[kAXSubroleAttribute as String] as? String) ?? ""
    return role == "AXSecureTextField" || subrole == (kAXSecureTextFieldSubrole as String)
  }

  /// Use the direct `AXTextArea` fast path for terminals and full-pane document editors (such as
  /// Notes or Xcode), rather than small compose boxes in native chat or mail windows.
  private static func shouldUseDirectTextAreaShortcut(
    textArea: AXUIElement, isTerminal: Bool, windowFrame: CGRect?
  ) -> Bool {
    if isTerminal { return true }
    guard let windowFrame, windowFrame.height > 0,
      let areaFrame = AccessibilityReader.frame(of: textArea)
    else { return false }
    return areaFrame.height >= windowFrame.height * 0.45
  }

  private struct FocusAncestors {
    var webArea: AXUIElement?
    var nearTextArea: AXUIElement?
    var contentPane: AXUIElement?
    var window: AXUIElement?
  }

  private static func resolvedFocusedElement(
    initial: AXUIElement?, application: AXUIElement, processIdentifier: pid_t
  ) -> AXUIElement? {
    if let initial, AccessibilityReader.pid(of: initial) == processIdentifier {
      return initial
    }
    if let focused = AccessibilityReader.elementAttribute(
      application, kAXFocusedUIElementAttribute as String),
      AccessibilityReader.pid(of: focused) == processIdentifier
    {
      return focused
    }
    return nil
  }

  private static func resolvedWindow(
    activeFocus: AXUIElement?,
    ancestorWindow: AXUIElement?,
    application: AXUIElement,
    hasBudget: () -> Bool
  ) -> AXUIElement? {
    if let ancestorWindow { return ancestorWindow }
    if let activeFocus, hasBudget(),
      let window = AccessibilityReader.elementAttribute(activeFocus, kAXWindowAttribute as String)
    {
      return window
    }
    if hasBudget(),
      let window = AccessibilityReader.elementAttribute(
        application, kAXFocusedWindowAttribute as String)
    {
      return window
    }
    if hasBudget(),
      let window = AccessibilityReader.elementAttribute(
        application, kAXMainWindowAttribute as String)
    {
      return window
    }
    guard hasBudget() else { return nil }
    return AccessibilityReader.elementArrayAttribute(application, kAXWindowsAttribute as String)
      .first
  }

  /// Single upward walk from the focused element to find its web area, text area, content pane,
  /// and enclosing window in one batched AX round-trip per hop.
  private static func inspectAncestors(
    startingAt element: AXUIElement, hasBudget: () -> Bool
  ) -> FocusAncestors {
    let names = [kAXRoleAttribute as String, kAXParentAttribute as String]
    var result = FocusAncestors()
    var previous = element
    var current: AXUIElement? = element
    for hop in 0..<maximumParentHops {
      guard hasBudget(), let candidate = current else { break }
      applyTimeout(to: candidate)
      let attrs = AccessibilityReader.multipleAttributes(candidate, names: names)
      let role = (attrs[kAXRoleAttribute as String] as? String) ?? ""
      if hop < 3, result.nearTextArea == nil, role == kAXTextAreaRole as String {
        result.nearTextArea = candidate
      }
      if result.webArea == nil, role == "AXWebArea" {
        result.webArea = candidate
        break
      }
      if hop > 0, result.contentPane == nil,
        role == "AXSplitGroup" || role == kAXWindowRole as String
      {
        result.contentPane = previous
      }
      if role == kAXWindowRole as String {
        result.window = candidate
        break
      }
      previous = candidate
      if let parentRef = attrs[kAXParentAttribute as String],
        CFGetTypeID(parentRef) == AXUIElementGetTypeID()
      {
        current = (parentRef as! AXUIElement)
      } else {
        current = nil
      }
    }
    return result
  }

  private static func collectVisibleText(
    from root: AXUIElement,
    windowFrame: CGRect?,
    insideWebArea: Bool,
    hasBudget: () -> Bool
  ) -> String {
    let attributeNames = [
      kAXRoleAttribute as String, kAXSubroleAttribute as String,
      kAXRoleDescriptionAttribute as String, kAXVisibleChildrenAttribute as String,
      kAXChildrenAttribute as String, kAXPositionAttribute as String, kAXSizeAttribute as String,
    ]
    var queue: [(element: AXUIElement, depth: Int, inWebArea: Bool)] = [(root, 0, insideWebArea)]
    var index = 0
    var visited = 0
    var totalChars = 0
    var chunks: [String] = []

    while index < queue.count, visited < maximumVisitedNodes,
      totalChars < maximumCapturedCharacters, hasBudget()
    {
      let (element, depth, inWebArea) = queue[index]
      index += 1
      visited += 1
      applyTimeout(to: element)

      let attrs = AccessibilityReader.multipleAttributes(element, names: attributeNames)
      let role = (attrs[kAXRoleAttribute as String] as? String) ?? ""
      let subrole = (attrs[kAXSubroleAttribute as String] as? String) ?? ""
      let roleDescription = (attrs[kAXRoleDescriptionAttribute as String] as? String) ?? ""
      let nextInWebArea = inWebArea || role == "AXWebArea"

      if shouldSkipContainer(
        role: role, subrole: subrole, roleDescription: roleDescription,
        depth: depth, insideWebArea: nextInWebArea)
      {
        continue
      }
      if let windowFrame, let elementFrame = AccessibilityReader.frame(from: attrs),
        elementFrame.width >= 8, elementFrame.height >= 8,
        role != "AXWebArea", role != kAXWindowRole as String,
        !windowFrame.intersects(elementFrame)
      {
        continue
      }

      if role == kAXTextAreaRole as String || role == kAXStaticTextRole as String
        || role == kAXTextFieldRole as String || role == "AXHeading" || role == "AXLink"
      {
        let extracted =
          role == kAXTextAreaRole as String
          ? AccessibilityReader.visibleOrTailTextValue(
            of: element, maxLength: maximumTextAreaCharacters, tailLength: maximumTailCharacters)
          : (AccessibilityReader.stringAttribute(element, kAXValueAttribute as String)
            ?? AccessibilityReader.stringAttribute(element, kAXTitleAttribute as String))
        if let text = extracted, !text.isEmpty {
          let remaining = maximumCapturedCharacters - totalChars
          let slice = text.count > remaining ? String(text.prefix(remaining)) : text
          chunks.append(slice)
          totalChars += slice.count
        }
        if role == kAXStaticTextRole as String || role == kAXTextAreaRole as String
          || role == kAXTextFieldRole as String
        {
          continue
        }
      }

      if depth < maximumDepth {
        let visible = attrs[kAXVisibleChildrenAttribute as String] as? [AXUIElement] ?? []
        let children =
          visible.isEmpty
          ? (attrs[kAXChildrenAttribute as String] as? [AXUIElement] ?? []) : visible
        let bounded =
          children.count > maximumChildrenPerNode
          ? children.suffix(maximumChildrenPerNode) : children[...]
        for child in bounded {
          queue.append((child, depth + 1, nextInWebArea))
        }
      }
    }
    return chunks.joined(separator: "\n")
  }
}
