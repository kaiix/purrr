import AppKit
import SwiftUI

/// Records one new key at a time, for whichever mode asked last.
@MainActor
final class KeyBindingRecorder: ObservableObject {
  @Published private(set) var mode: SessionMode?
  /// Reports whether recording is in progress, so existing keys can be ignored meanwhile.
  var onActiveChange: ((Bool) -> Void)?

  private var monitor: Any?
  private var resignObserver: NSObjectProtocol?

  deinit {
    if let monitor { NSEvent.removeMonitor(monitor) }
    if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
  }

  func begin(_ mode: SessionMode, onCapture: @escaping (KeyTrigger) -> Void) {
    stop()
    self.mode = mode
    onActiveChange?(true)
    var detector = KeyPressDetector(triggers: ModifierKey.allCases.map { .modifier($0) })
    monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) {
      [weak self] event in
      guard let self else { return event }
      let keyCode = UInt32(event.keyCode)
      if event.type == .flagsChanged {
        let changes = detector.modifiersChanged(
          keyCode: keyCode, flags: CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue)))
        // Released without touching any other key, so the modifier itself is the choice.
        if let tap = changes.first(where: { $0.kind == .tapped }) {
          self.stop()
          onCapture(tap.trigger)
        }
        return event
      }
      _ = detector.otherInput()
      if event.keyCode == 53 {
        self.stop()
        return nil
      }
      let modifiers = ShortcutModifiers(
        eventFlags: event.modifierFlags.intersection(.deviceIndependentFlagsMask)
      )
      // Other keys are needed for typing, so they can't be taken over on their own.
      guard !modifiers.isEmpty || AppShortcut.functionKeyLabels[keyCode] != nil else {
        NSSound.beep()
        return nil
      }
      let shortcut = AppShortcut(
        keyCode: keyCode, modifiers: modifiers, keyLabel: Self.label(for: event))
      self.stop()
      onCapture(.combination(shortcut))
      return nil
    }
    resignObserver = NotificationCenter.default.addObserver(
      forName: NSWindow.didResignKeyNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.stop() }
    }
  }

  func stop() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
    monitor = nil
    resignObserver = nil
    guard mode != nil else { return }
    mode = nil
    onActiveChange?(false)
  }

  private static func label(for event: NSEvent) -> String {
    if let label = AppShortcut.functionKeyLabels[UInt32(event.keyCode)] { return label }
    return switch event.keyCode {
    case 49: "Space"
    case 36: "Return"
    case 48: "Tab"
    default: event.charactersIgnoringModifiers?.uppercased() ?? "Key \(event.keyCode)"
    }
  }
}

struct KeyBindingsRow: View {
  let mode: SessionMode
  var detail: String?
  @Binding var bindings: [KeyBinding]
  @ObservedObject var recorder: KeyBindingRecorder
  let onCapture: (KeyTrigger) -> Void

  private var isFull: Bool { bindings.count >= KeyBinding.maximumPerMode }

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 6) {
        title
        Spacer(minLength: 8)
        keys
      }
      VStack(alignment: .leading, spacing: 8) {
        title
        HStack(spacing: 6) {
          Spacer(minLength: 0)
          keys
        }
      }
    }
  }

  private var title: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(mode.title)
      if let detail {
        Text(detail).font(.subheadline).foregroundStyle(.secondary)
      }
    }
  }

  @ViewBuilder
  private var keys: some View {
    ForEach($bindings, id: \.trigger) { $binding in
      chip($binding)
    }
    if recorder.mode == mode {
      Button("Type a shortcut…") { recorder.stop() }
        .font(.system(size: 13, weight: .medium, design: .rounded))
        .buttonStyle(.bordered)
        .tint(.accentColor)
        .help("Type a combination, a function key, or one modifier. Esc cancels.")
    } else {
      Button {
        recorder.begin(mode, onCapture: onCapture)
      } label: {
        Image(systemName: "plus").frame(width: 10, height: 14)
      }
      .buttonStyle(.bordered)
      .disabled(isFull)
      .help(isFull ? "Up to \(KeyBinding.maximumPerMode) shortcuts" : "Add a shortcut")
      .accessibilityLabel("Add a shortcut for \(mode.title)")
    }
  }

  private func chip(_ binding: Binding<KeyBinding>) -> some View {
    let trigger = binding.wrappedValue.trigger
    return HStack(spacing: 6) {
      Menu {
        Picker("Behavior", selection: binding.behavior) {
          ForEach(KeyBehavior.allCases) { behavior in
            Text(behavior.detail).tag(behavior)
          }
        }
        .pickerStyle(.inline)
        .labelsHidden()
      } label: {
        Text(binding.wrappedValue.behavior.title)
          .font(.system(size: 11))
      }
      .menuStyle(.button)
      .buttonStyle(.plain)
      .foregroundStyle(.secondary)
      .fixedSize()
      .help("Choose how \(trigger.displayName) works")
      .accessibilityLabel("Behavior of \(trigger.displayName) for \(mode.title)")
      .accessibilityValue(binding.wrappedValue.behavior.title)
      Text(trigger.displayName)
        .font(.system(size: 13, weight: .medium, design: .rounded))
        .fixedSize()
      Button {
        bindings.removeAll { $0.trigger == trigger }
      } label: {
        Image(systemName: "xmark")
          .font(.system(size: 8, weight: .bold))
          .foregroundStyle(.secondary)
          .frame(width: 16, height: 24)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .help("Remove")
      .accessibilityLabel("Remove \(trigger.displayName) from \(mode.title)")
    }
    .padding(.leading, 9)
    .padding(.trailing, 4)
    .frame(height: 24)
    .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
  }
}
