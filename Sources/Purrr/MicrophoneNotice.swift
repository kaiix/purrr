import AppKit
import SwiftUI

/// Decides when to name the microphone in use: when it differs from the previous recording's, and
/// on the first recording after the chosen one goes missing.
struct MicrophoneAnnouncer {
  private(set) var lastUsedID: String?
  private var missingID: String?

  init(lastUsedID: String? = nil) {
    self.lastUsedID = lastUsedID
  }

  mutating func message(chosen: Microphone?, used: Microphone) -> String? {
    let switched = lastUsedID != nil && lastUsedID != used.id
    let newMissingID = chosen?.id == used.id ? nil : chosen?.id
    let newlyMissing = newMissingID != nil && newMissingID != missingID
    lastUsedID = used.id
    missingID = newMissingID
    return switched || newlyMissing ? "Using \(used.name)" : nil
  }

  mutating func microphoneConnected(id: String) {
    if id == missingID { missingID = nil }
  }
}

/// A brief, click-through capsule above the transcription strip, which is too narrow for a name.
@MainActor
final class MicrophoneNoticeController {
  private static let gap: CGFloat = 8
  private var panel: NSPanel?
  private var dismissalTask: Task<Void, Never>?

  func show(_ message: String) {
    hide()
    let hosting = NSHostingView(rootView: MicrophoneNoticeView(message: message))
    hosting.safeAreaRegions = []
    let size = hosting.fittingSize
    hosting.sizingOptions = []
    guard let screen = TranscriptionPanelController.activeScreen()?.visibleFrame else { return }
    let panel = NSPanel(
      contentRect: NSRect(
        x: screen.midX - size.width / 2,
        y: screen.minY + TranscriptionBarLayout.bottomOffset
          + TranscriptionBarLayout.panelInset + TranscriptionBarLayout.stripSize.height + Self.gap,
        width: size.width, height: size.height),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    panel.level = .floating
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.isReleasedWhenClosed = false
    panel.ignoresMouseEvents = true
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [
      .canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary, .stationary,
    ]
    panel.contentView = hosting
    panel.orderFrontRegardless()
    CapsuleShadowPanel(capsuleSize: size).attach(below: panel)
    self.panel = panel
    AccessibilityNotification.Announcement(message).post()

    dismissalTask = Task { [weak self] in
      try? await Task.sleep(for: .seconds(4))
      if !Task.isCancelled { self?.hide() }
    }
  }

  private func hide() {
    dismissalTask?.cancel()
    for shadow in panel?.childWindows ?? [] { shadow.close() }
    panel?.close()
    panel = nil
  }
}

private struct MicrophoneNoticeView: View {
  let message: String

  var body: some View {
    HStack(spacing: 6) {
      Image(systemName: "mic.fill")
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(.orange)
      Text(message)
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(.white.opacity(0.94))
        .lineLimit(1)
        .truncationMode(.middle)
        .frame(maxWidth: 300)
        .fixedSize()
    }
    .padding(.horizontal, 14)
    .frame(height: 32)
    // Fill the panel, whose measured width can exceed a truncated name.
    .frame(maxWidth: .infinity)
    .background(CharcoalCapsule())
    .environment(\.colorScheme, .dark)
  }
}
