import AppKit
import OSLog
import SwiftUI

@MainActor
final class TranscriptionPanelController {
  private var panel: NSPanel
  private var shadow = CapsuleShadowPanel(capsuleSize: TranscriptionBarLayout.stripSize)
  private let readWindowServerVisibility: (NSWindow) -> Bool?
  private var lastVisibilityCheckAt: TimeInterval?
  private var didRetryMissingWindow = false
  private static let logger = Logger(
    subsystem: "io.github.kaiix.purrr", category: "TranscriptionPanel")

  convenience init(model: AppModel) {
    let hostingView = NSHostingView(rootView: TranscriptionBarView(model: model))
    hostingView.sizingOptions = []
    hostingView.safeAreaRegions = []
    self.init(contentView: hostingView)
  }

  init(
    contentView: NSView, panel: NSPanel? = nil,
    windowServerVisibility: ((NSWindow) -> Bool?)? = nil
  ) {
    readWindowServerVisibility = windowServerVisibility ?? Self.windowServerVisibility
    self.panel = Self.makePanel(contentView: contentView, existing: panel)
  }

  private static func makePanel(contentView: NSView, existing: NSPanel? = nil) -> NSPanel {
    let panelSize = TranscriptionBarLayout.panelSize
    let panel =
      existing
      ?? NSPanel(
        contentRect: NSRect(origin: .zero, size: panelSize),
        styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered,
        defer: true
      )
    panel.level = .floating
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.isReleasedWhenClosed = false
    panel.hidesOnDeactivate = false
    panel.acceptsMouseMovedEvents = true
    panel.collectionBehavior = [
      .canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary, .stationary,
    ]

    contentView.frame = NSRect(origin: .zero, size: panelSize)
    contentView.autoresizingMask = [.width, .height]
    panel.contentView = contentView
    panel.contentMinSize = panelSize
    panel.contentMaxSize = panelSize
    return panel
  }

  func show() {
    let panelSize = TranscriptionBarLayout.panelSize
    panel.setContentSize(panelSize)
    panel.contentView?.frame = NSRect(origin: .zero, size: panelSize)
    position()
    // Window alpha animations outlive their completion-handler guards. Keep presentation
    // synchronous so an earlier fade-out cannot make a new recording invisible.
    panel.alphaValue = 1
    shadow.alphaValue = 1
    panel.orderFrontRegardless()
    shadow.attach(below: panel)
    Self.logger.info("Presented transcription panel")
  }

  func hide() {
    lastVisibilityCheckAt = nil
    didRetryMissingWindow = false
    panel.orderOut(nil)
    shadow.orderOut(nil)
    Self.logger.info("Hid transcription panel")
  }

  func ensureVisibleWhileRecording(now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
    if !panel.isVisible || panel.alphaValue < 1 {
      didRetryMissingWindow = false
      Self.logger.notice("Restoring an ordered-out or transparent transcription panel")
      show()
      return
    }
    // Native visibility flags can remain true for a window missing from the active
    // desktop. Check its Window Server record, but not on every recording tick.
    if let lastVisibilityCheckAt, now - lastVisibilityCheckAt < 1 { return }
    lastVisibilityCheckAt = now
    let onScreen = NSScreen.screens.contains { $0.visibleFrame.contains(panel.frame) }
    let onActiveSpace = panel.isOnActiveSpace
    let occluded = !panel.occlusionState.contains(.visible)
    let serverVisible = readWindowServerVisibility(panel)
    let needsRecreation = serverVisible == false && didRetryMissingWindow
    didRetryMissingWindow = serverVisible == false
    // Occlusion is not a missing window: it may be covered or its native flags may
    // still be settling after presentation. Prefer the Window Server's onscreen state.
    let inactiveSpaceWithoutServerEvidence = serverVisible == nil && !onActiveSpace
    guard !onScreen || serverVisible == false || inactiveSpaceWithoutServerEvidence else {
      return
    }
    Self.logger.notice(
      "Restoring transcription panel: ordered=\(self.panel.isVisible) activeSpace=\(onActiveSpace) occluded=\(occluded) onScreen=\(onScreen) serverVisible=\(String(describing: serverVisible), privacy: .public)"
    )
    // A stale Space association can survive both reordering and an order-out/in cycle.
    // Replace the native windows after two server-confirmed misses, a second apart.
    // Native occlusion or unknown server state must never trigger this fallback.
    if needsRecreation, let contentView = panel.contentView {
      let oldWindowNumber = panel.windowNumber
      panel.removeChildWindow(shadow)
      shadow.close()
      panel.contentView = nil
      panel.close()
      panel = Self.makePanel(contentView: contentView)
      shadow = CapsuleShadowPanel(capsuleSize: TranscriptionBarLayout.stripSize)
      didRetryMissingWindow = false
      Self.logger.notice("Recreated missing transcription panel: previousWindow=\(oldWindowNumber)")
    }
    show()
  }

  private static func windowServerVisibility(_ panel: NSWindow) -> Bool? {
    // Query exactly this window. Metadata remains available without screen capture.
    guard let windowID = CGWindowID(exactly: panel.windowNumber), windowID != kCGNullWindowID else {
      return false
    }
    guard
      let records = CGWindowListCopyWindowInfo(.optionIncludingWindow, windowID)
        as? [[String: Any]]
    else { return nil }
    guard
      let record = records.first(where: { ($0[kCGWindowNumber as String] as? UInt32) == windowID })
    else { return false }
    return record[kCGWindowIsOnscreen as String] as? Bool ?? false
  }

  private func position() {
    let screen = NSScreen.main ?? NSScreen.screens.first
    guard let visibleFrame = screen?.visibleFrame else { return }
    let origin = NSPoint(
      x: visibleFrame.midX - panel.frame.width / 2,
      y: visibleFrame.minY + TranscriptionBarLayout.bottomOffset
    )
    panel.setFrameOrigin(origin)
  }
}

// The soft shadow under a charcoal capsule. It is a separate click-through window so the
// shadow's halo never swallows clicks meant for whatever sits behind it.
@MainActor
final class CapsuleShadowPanel: NSPanel {
  private static let margin: CGFloat = 32

  init(capsuleSize: NSSize) {
    let size = NSSize(
      width: capsuleSize.width + Self.margin * 2, height: capsuleSize.height + Self.margin * 2)
    super.init(
      contentRect: NSRect(origin: .zero, size: size),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    isOpaque = false
    backgroundColor = .clear
    hasShadow = false
    isReleasedWhenClosed = false
    ignoresMouseEvents = true
    hidesOnDeactivate = false
    level = .floating
    collectionBehavior = [
      .canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary, .stationary,
    ]
    let hosting = NSHostingView(
      rootView: Capsule(style: .circular)
        .fill(Color.black)
        .frame(width: capsuleSize.width - 2, height: capsuleSize.height - 2)
        .shadow(color: .black.opacity(0.3), radius: 11, y: 8)
        .shadow(color: .black.opacity(0.3), radius: 1.5, y: 1)
        .frame(maxWidth: .infinity, maxHeight: .infinity))
    hosting.sizingOptions = []
    hosting.safeAreaRegions = []
    hosting.frame = NSRect(origin: .zero, size: size)
    contentView = hosting
  }

  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }

  func attach(below parent: NSPanel) {
    setFrameOrigin(
      NSPoint(x: parent.frame.midX - frame.width / 2, y: parent.frame.midY - frame.height / 2))
    if self.parent !== parent { parent.addChildWindow(self, ordered: .below) }
  }
}
