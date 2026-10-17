import AppKit
import OSLog
import SwiftUI

@MainActor
final class TranscriptionPanelController {
  private let panel: NSPanel
  private let shadow = CapsuleShadowPanel(capsuleSize: TranscriptionBarLayout.stripSize)
  private static let logger = Logger(
    subsystem: "io.github.kaiix.purrr", category: "TranscriptionPanel")

  convenience init(model: AppModel) {
    let hostingView = NSHostingView(rootView: TranscriptionBarView(model: model))
    hostingView.sizingOptions = []
    hostingView.safeAreaRegions = []
    self.init(contentView: hostingView)
  }

  init(contentView: NSView) {
    let panelSize = TranscriptionBarLayout.panelSize
    panel = NSPanel(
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
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

    contentView.frame = NSRect(origin: .zero, size: panelSize)
    contentView.autoresizingMask = [.width, .height]
    panel.contentView = contentView
    panel.contentMinSize = panelSize
    panel.contentMaxSize = panelSize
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
    panel.orderOut(nil)
    shadow.orderOut(nil)
    Self.logger.info("Hid transcription panel")
  }

  func ensureVisibleWhileRecording() {
    guard !panel.isVisible || panel.alphaValue < 1 else { return }
    Self.logger.notice("Restoring a hidden transcription panel during recording")
    show()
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
    ignoresMouseEvents = true
    hidesOnDeactivate = false
    level = .floating
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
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
