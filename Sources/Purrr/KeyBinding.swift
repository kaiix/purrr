import CoreGraphics
import Foundation

/// A modifier key used on its own.
enum ModifierKey: String, Codable, CaseIterable {
  case leftControl, rightControl
  case leftOption, rightOption
  case leftShift, rightShift
  case leftCommand, rightCommand
  case function

  init?(keyCode: UInt32) {
    guard let key = Self.allCases.first(where: { $0.keyCode == keyCode }) else { return nil }
    self = key
  }

  var keyCode: UInt32 {
    switch self {
    case .leftControl: 59
    case .rightControl: 62
    case .leftOption: 58
    case .rightOption: 61
    case .leftShift: 56
    case .rightShift: 60
    case .leftCommand: 55
    case .rightCommand: 54
    case .function: 63
    }
  }

  /// The flag set while this key is down. Except for Fn these are the device-dependent bits from
  /// IOLLEvent.h, because CGEventFlags does not separate left from right.
  var flag: CGEventFlags {
    switch self {
    case .leftControl: CGEventFlags(rawValue: 0x1)
    case .leftShift: CGEventFlags(rawValue: 0x2)
    case .rightShift: CGEventFlags(rawValue: 0x4)
    case .leftCommand: CGEventFlags(rawValue: 0x8)
    case .rightCommand: CGEventFlags(rawValue: 0x10)
    case .leftOption: CGEventFlags(rawValue: 0x20)
    case .rightOption: CGEventFlags(rawValue: 0x40)
    case .rightControl: CGEventFlags(rawValue: 0x2000)
    case .function: .maskSecondaryFn
    }
  }

  /// The flag shared by both sides of this modifier.
  private var sharedFlag: CGEventFlags {
    switch self {
    case .leftControl, .rightControl: .maskControl
    case .leftOption, .rightOption: .maskAlternate
    case .leftShift, .rightShift: .maskShift
    case .leftCommand, .rightCommand: .maskCommand
    case .function: .maskSecondaryFn
    }
  }

  /// Whether this is the only modifier down. Events from other software may carry only the
  /// shared flags, so both kinds count.
  func isDownAlone(in flags: CGEventFlags) -> Bool {
    let all = Self.allCases.reduce(into: CGEventFlags()) { result, key in
      result.formUnion([key.flag, key.sharedFlag])
    }
    return flags.contains(flag)
      && flags.intersection(all).subtracting([flag, sharedFlag]).isEmpty
  }

  var displayName: String {
    switch self {
    case .leftControl: "Left ⌃"
    case .rightControl: "Right ⌃"
    case .leftOption: "Left ⌥"
    case .rightOption: "Right ⌥"
    case .leftShift: "Left ⇧"
    case .rightShift: "Right ⇧"
    case .leftCommand: "Left ⌘"
    case .rightCommand: "Right ⌘"
    case .function: "Fn"
    }
  }
}

enum KeyTrigger: Codable, Hashable {
  case combination(AppShortcut)
  case modifier(ModifierKey)

  var displayName: String {
    switch self {
    case .combination(let shortcut): shortcut.displayName
    case .modifier(let key): key.displayName
    }
  }

  var shortcut: AppShortcut? {
    if case .combination(let shortcut) = self { shortcut } else { nil }
  }

  var modifier: ModifierKey? {
    if case .modifier(let key) = self { key } else { nil }
  }

  /// Modifiers are also tapped and combined for other reasons, so a press alone should not record.
  var defaultBehavior: KeyBehavior {
    modifier == nil ? .press : .hold
  }

  /// Whether both respond to the same keys, whatever label was recorded for them.
  func conflicts(with other: KeyTrigger) -> Bool {
    switch (self, other) {
    case (.combination(let lhs), .combination(let rhs)):
      lhs.keyCode == rhs.keyCode && lhs.modifiers == rhs.modifiers
    case (.modifier(let lhs), .modifier(let rhs)): lhs == rhs
    default: false
    }
  }
}

enum KeyBehavior: String, Codable, CaseIterable, Identifiable {
  case press
  case hold

  var id: String { rawValue }

  var title: String {
    switch self {
    case .press: "Press"
    case .hold: "Hold"
    }
  }

  var detail: String {
    switch self {
    case .press: "Press to start, again to finish"
    case .hold: "Hold to speak, release to finish"
    }
  }
}

struct KeyBinding: Codable, Hashable {
  static let maximumPerMode = 3

  let trigger: KeyTrigger
  var behavior: KeyBehavior
}
