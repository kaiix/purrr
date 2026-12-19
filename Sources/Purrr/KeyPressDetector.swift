import CoreGraphics
import Foundation

/// Follows one bound key from press to release. Tells a short press from a hold, and a lone
/// modifier from its ordinary use in a combination.
struct KeyPressDetector {
  struct Event: Equatable {
    enum Kind: Equatable {
      /// The key went down. A modifier may still turn out to be part of a combination.
      case pressed
      /// The key came up again before it counted as a hold.
      case tapped
      /// The key has been down long enough to be a hold.
      case held
      /// A hold ended.
      case released
      /// Another key or a click showed that the press was not meant for Purrr.
      case interrupted
    }

    let kind: Kind
    let trigger: KeyTrigger
  }

  private enum State: Equatable {
    case idle
    case pending(KeyTrigger)
    case holding(KeyTrigger)
  }

  static let holdDelay: TimeInterval = 0.35

  let triggers: [KeyTrigger]
  private var state = State.idle

  init(triggers: [KeyTrigger]) {
    self.triggers = triggers
  }

  var activeTrigger: KeyTrigger? {
    switch state {
    case .idle: nil
    case .pending(let trigger), .holding(let trigger): trigger
    }
  }

  mutating func modifiersChanged(keyCode: UInt32, flags: CGEventFlags) -> [Event] {
    let changed = ModifierKey(keyCode: keyCode)
    if let active = activeTrigger?.modifier, changed == active {
      return flags.contains(active.flag) ? [] : end()
    }
    guard state == .idle else { return otherInput() }
    guard let changed, triggers.contains(.modifier(changed)), changed.isDownAlone(in: flags)
    else { return [] }
    return begin(.modifier(changed))
  }

  mutating func keyDown(
    keyCode: UInt32, modifiers: ShortcutModifiers, isRepeat: Bool
  ) -> (isMatch: Bool, events: [Event]) {
    let match = triggers.first {
      $0.shortcut?.keyCode == keyCode && $0.shortcut?.modifiers == modifiers
    }
    guard let match else { return (false, otherInput()) }
    guard !isRepeat else { return (true, []) }
    // Close whatever came first, so that a hold never waits for a release that went unnoticed.
    var events = otherInput()
    events += end()
    return (true, events + begin(match))
  }

  mutating func keyUp(keyCode: UInt32) -> [Event] {
    activeTrigger?.shortcut?.keyCode == keyCode ? end() : []
  }

  /// Another key or a click. It only matters while a lone modifier is still undecided.
  mutating func otherInput() -> [Event] {
    guard case .pending(let trigger) = state, trigger.modifier != nil else { return [] }
    state = .idle
    return [Event(kind: .interrupted, trigger: trigger)]
  }

  mutating func confirmHold() -> [Event] {
    guard case .pending(let trigger) = state else { return [] }
    state = .holding(trigger)
    return [Event(kind: .held, trigger: trigger)]
  }

  mutating func end() -> [Event] {
    defer { state = .idle }
    switch state {
    case .idle: return []
    case .pending(let trigger): return [Event(kind: .tapped, trigger: trigger)]
    case .holding(let trigger): return [Event(kind: .released, trigger: trigger)]
    }
  }

  /// Stops following the key when its release can't be observed. A press that was still undecided
  /// is dropped, because nothing shows that it was a tap.
  mutating func abort() -> [Event] {
    guard case .pending(let trigger) = state else { return end() }
    state = .idle
    return [Event(kind: .interrupted, trigger: trigger)]
  }

  private mutating func begin(_ trigger: KeyTrigger) -> [Event] {
    state = .pending(trigger)
    return [Event(kind: .pressed, trigger: trigger)]
  }
}

/// What a key event means for the recording, given how the key was set up.
enum KeyAction: Equatable {
  case none
  /// Record into memory until the press is understood.
  case prepare
  case discard
  case start
  case startHold
  case finish
  case finishHold

  /// - Parameter isRecording: Whether the key's own mode is recording, other than by a hold.
  init(for event: KeyPressDetector.Event.Kind, binding: KeyBinding, isRecording: Bool) {
    switch (binding.behavior, event) {
    case (_, .interrupted), (.hold, .tapped):
      self = .discard
    case (.hold, .pressed):
      self = isRecording ? .none : .prepare
    case (.hold, .held):
      self = isRecording ? .none : .startHold
    case (.hold, .released):
      self = .finishHold
    case (.press, _):
      // A combination is unmistakable as soon as it goes down. A lone modifier has to come up
      // first, except that a slow press must still be able to finish a recording.
      let toggles =
        if binding.trigger.modifier == nil {
          event == .pressed
        } else {
          event == .tapped || (event == .held && isRecording)
        }
      self = toggles ? (isRecording ? .finish : .start) : .none
    }
  }
}
