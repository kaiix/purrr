import XCTest

@testable import Purrr

@MainActor
final class KeyBindingTests: XCTestCase {
  private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
    let name = "KeyBindingTests.\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    try body(defaults)
  }

  private func hold(_ key: ModifierKey) -> KeyBinding {
    KeyBinding(trigger: .modifier(key), behavior: .hold)
  }

  func testCustomShortcutFromAnEarlierVersionIsKept() throws {
    try withDefaults { defaults in
      let custom = AppShortcut(keyCode: 2, modifiers: [.command, .control], keyLabel: "D")
      defaults.set(try JSONEncoder().encode(custom), forKey: "dictateShortcut")
      let settings = AppSettings(defaults: defaults, apiKey: "")
      XCTAssertEqual(
        settings.dictateBindings, [KeyBinding(trigger: .combination(custom), behavior: .press)])
      XCTAssertEqual(settings.translateBindings, AppSettings.defaultTranslateBindings)
    }
  }

  func testFreshInstallDefaults() throws {
    try withDefaults { defaults in
      let settings = AppSettings(defaults: defaults, apiKey: "")
      XCTAssertEqual(
        settings.dictateBindings,
        [
          KeyBinding(trigger: .combination(.dictateDefault), behavior: .press),
          hold(.function),
        ])
      XCTAssertTrue(settings.hasDefaultBindings)
    }
  }

  func testBindingsPersistIncludingAnEmptyList() throws {
    try withDefaults { defaults in
      let settings = AppSettings(defaults: defaults, apiKey: "")
      settings.addBinding(hold(.rightOption), to: .dictate)
      settings.translateBindings = []

      let reloaded = AppSettings(defaults: defaults, apiKey: "")
      XCTAssertEqual(
        reloaded.dictateBindings, AppSettings.defaultDictateBindings + [hold(.rightOption)])
      XCTAssertEqual(reloaded.translateBindings, [])
      reloaded.restoreDefaultBindings()
      XCTAssertTrue(reloaded.hasDefaultBindings)
    }
  }

  func testTheSameKeysCannotBeUsedTwice() throws {
    try withDefaults { defaults in
      let settings = AppSettings(defaults: defaults, apiKey: "")
      XCTAssertNil(settings.addBinding(hold(.rightOption), to: .dictate))
      XCTAssertEqual(
        settings.addBinding(
          KeyBinding(trigger: .modifier(.rightOption), behavior: .press), to: .translate), .dictate)
      let relabeled = AppShortcut(keyCode: 49, modifiers: [.option], keyLabel: " ")
      XCTAssertEqual(
        settings.addBinding(
          KeyBinding(trigger: .combination(relabeled), behavior: .hold), to: .translate),
        .dictate)
      XCTAssertNil(settings.addBinding(hold(.leftOption), to: .translate))
      XCTAssertEqual(
        settings.translateBindings, AppSettings.defaultTranslateBindings + [hold(.leftOption)])
    }
  }
}
