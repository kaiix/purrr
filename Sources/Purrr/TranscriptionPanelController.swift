import AppKit
import OSLog
import SwiftUI

@MainActor
final class TranscriptionPanelController {
  private var panel: NSPanel
  private var shadow = CapsuleShadowPanel(capsuleSize: TranscriptionBarLayout.stripSize)
  private var isPresented = false
  private var enableClicks: DispatchWorkItem?
  private static let openingKey = "Purrr.stripOpening"
  private static let crossfadeKey = "Purrr.stripCrossfade"
  private var windowServerBusyUntil: TimeInterval = 0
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
    hostingView.rootView.crossfade = { [weak self] in self?.crossfade() }
    // Pay for SwiftUI's first layout and drawing before either window is ordered in.
    panel.display()
    shadow.display()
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
    panel.animationBehavior = .none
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
    panel.setContentSize(panelSize)
    return panel
  }

  // Resizing even an ordered-in NSPanel can wait on a Window Server fence. Keep the
  // final geometry and switch only the content layers between transparent and opaque.
  func prepare() {
    guard !isPresented else { return }
    shadow.animationBehavior = .none
    park()
    position()
    if !panel.isVisible { panel.orderFrontRegardless() }
    shadow.attach(below: panel)
  }

  private func park() {
    enableClicks?.cancel()
    enableClicks = nil
    // Do not flush the hidden state on its own: a recording that starts right away would then
    // show the shadow's bare capsule while the strip still waits on the Window Server.
    panel.ignoresMouseEvents = true
    for window in [panel, shadow] {
      window.contentView?.layer?.removeAnimation(forKey: Self.openingKey)
      window.contentView?.layer?.removeAnimation(forKey: Self.crossfadeKey)
      window.contentView?.alphaValue = 0
    }
  }

  // Turning the microphone on or off keeps the Window Server busy for a while, and each commit
  // can then block for over 100 ms. A SwiftUI animation commits every frame, so it would
  // stutter. This one needs a single commit and runs in the render server.
  private func crossfade() {
    guard let layer = panel.contentView?.layer else { return }
    let now = CACurrentMediaTime()
    let transition = CATransition()
    transition.type = .fade
    transition.duration = 0.12
    transition.timingFunction = CAMediaTimingFunction(name: .easeOut)
    if now < windowServerBusyUntil {
      // The start time is fixed before the commit is sent. Without a head start, a commit that
      // blocks would arrive after the fade is over, and the strip would jump.
      transition.beginTime = layer.convertTime(now, from: nil) + 0.13
      transition.fillMode = .backwards
    }
    layer.add(transition, forKey: Self.crossfadeKey)
    // The first fade of a session accompanies the microphone turning off.
    windowServerBusyUntil = max(windowServerBusyUntil, now + 0.9)
  }

  static func activeScreenIndex(
    screenFrames: [CGRect],
    focusedWindowAXFrame: CGRect?,
    mouseLocation: NSPoint,
    mainScreenIndex: Int? = nil,
    screensHaveSeparateSpaces: Bool = false
  ) -> Int? {
    guard
      let primaryHeight =
        (screenFrames.first(where: { $0.origin == .zero }) ?? screenFrames.first)?.height
    else { return nil }
    if let axFrame = focusedWindowAXFrame?.standardized, axFrame.width > 0, axFrame.height > 0 {
      let cocoaFrame = CGRect(
        x: axFrame.minX,
        y: primaryHeight - axFrame.maxY,
        width: axFrame.width,
        height: axFrame.height
      )
      var bestIndex: Int?
      var bestArea: CGFloat = 0
      for (index, frame) in screenFrames.enumerated() {
        let overlap = cocoaFrame.intersection(frame)
        guard !overlap.isNull else { continue }
        let area = overlap.width * overlap.height
        if area > bestArea {
          bestArea = area
          bestIndex = index
        }
      }
      if let bestIndex { return bestIndex }
    }
    if screensHaveSeparateSpaces, let mainScreenIndex,
      screenFrames.indices.contains(mainScreenIndex)
    {
      return mainScreenIndex
    }
    if let index = screenFrames.firstIndex(where: { $0.contains(mouseLocation) }) {
      return index
    }
    if let mainScreenIndex, screenFrames.indices.contains(mainScreenIndex) {
      return mainScreenIndex
    }
    return 0
  }

  /// Prefer the screen containing the frontmost app's focused window so floating panels
  /// appear where the user is typing on multi-monitor setups.
  static func activeScreen() -> NSScreen? {
    let screens = NSScreen.screens
    guard screens.count > 1 else { return screens.first }
    let frontmost = NSWorkspace.shared.frontmostApplication
    if frontmost?.processIdentifier == ProcessInfo.processInfo.processIdentifier,
      let ownScreen = NSApp.keyWindow?.screen ?? NSApp.mainWindow?.screen
    {
      return ownScreen
    }
    let axFrame = frontmost.flatMap {
      AccessibilityReader.focusedWindowFrame(for: $0.processIdentifier)
    }
    let mainIndex = NSScreen.main.flatMap { screens.firstIndex(of: $0) }
    if let index = activeScreenIndex(
      screenFrames: screens.map(\.frame),
      focusedWindowAXFrame: axFrame,
      mouseLocation: NSEvent.mouseLocation,
      mainScreenIndex: mainIndex,
      screensHaveSeparateSpaces: NSScreen.screensHaveSeparateSpaces
    ) {
      return screens[index]
    }
    return NSScreen.main ?? screens.first
  }

  private func position() {
    let screen = Self.activeScreen()
    guard let visible = screen?.visibleFrame else { return }
    let origin = NSPoint(
      x: (visible.midX - panel.frame.width / 2).rounded(),
      y: visible.minY + TranscriptionBarLayout.bottomOffset)
    if panel.frame.origin != origin { panel.setFrameOrigin(origin) }
  }

  func show(opening: Bool = false) {
    let restoring = isPresented
    isPresented = true
    position()
    if panel.alphaValue != 1 { panel.alphaValue = 1 }
    if shadow.alphaValue != 1 { shadow.alphaValue = 1 }
    if restoring || !panel.isVisible { panel.orderFrontRegardless() }
    if restoring || !shadow.isVisible || shadow.parent !== panel { shadow.attach(below: panel) }
    panel.contentView?.alphaValue = 1
    shadow.contentView?.alphaValue = 1
    if opening { windowServerBusyUntil = CACurrentMediaTime() + 2.5 }
    if opening && !restoring && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      animateOpening()
    }
    if panel.ignoresMouseEvents && enableClicks == nil {
      // Changing the window's event region in the opening transaction can present
      // the shadow a frame before the controls. Let both layers commit together first.
      let work = DispatchWorkItem { [weak self] in
        guard let self, self.isPresented else { return }
        self.enableClicks = nil
        self.panel.ignoresMouseEvents = false
      }
      enableClicks = work
      DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(32), execute: work)
    }
    Self.logger.info("Presented transcription panel")
  }

  private func animateOpening() {
    for window in [panel, shadow] {
      guard let layer = window.contentView?.layer else { continue }
      // AppKit normally anchors its backing layers at a corner. Scale about the strip
      // center without moving the hit targets or changing the model layer's geometry.
      let dx = (0.5 - layer.anchorPoint.x) * window.frame.width
      let dy = (0.5 - layer.anchorPoint.y) * window.frame.height
      let animation = CABasicAnimation(keyPath: "transform")
      animation.fromValue = CATransform3DMakeAffineTransform(
        CGAffineTransform(translationX: dx, y: dy).scaledBy(x: 0.72, y: 0.8)
          .translatedBy(x: -dx, y: -dy))
      animation.toValue = CATransform3DIdentity
      animation.timingFunction = CAMediaTimingFunction(controlPoints: 0.05, 0.6, 0.4, 0.95)
      animation.duration = 0.2
      layer.add(animation, forKey: Self.openingKey)
    }
  }

  func hide() {
    isPresented = false
    lastVisibilityCheckAt = nil
    didRetryMissingWindow = false
    park()
    Self.logger.info("Hid transcription panel")
  }

  func ensureVisibleWhileRecording(now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
    guard isPresented else { return }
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
    if self.parent !== parent {
      parent.addChildWindow(self, ordered: .below)
    } else if !isVisible {
      order(.below, relativeTo: parent.windowNumber)
    }
  }
}
