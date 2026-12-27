import AppKit
import SwiftUI
import XCTest

@testable import Purrr

@MainActor
final class ModelComboBoxTests: XCTestCase {
  func testEveryTypedWordMustAppearInTheNameInAnyOrder() {
    let models = ["models/gemini-pro", "models/gemini-flash", "models/gemini-flash-lite", "gpt-4o"]
    XCTAssertEqual(
      ModelComboBox.matches("LITE gemini", in: models), ["models/gemini-flash-lite"])
    XCTAssertEqual(ModelComboBox.matches(" ", in: models), models)
    XCTAssertEqual(ModelComboBox.matches("claude", in: models), [])
  }

  // Clearing the highlighted model also clears the field, which once dropped the first letter typed.
  func testTypingOverAChosenModelKeepsEveryLetter() throws {
    var model = "gpt-4o"
    let view = ModelComboBox(
      model: Binding(get: { model }, set: { model = $0 }), models: ["gpt-4o", "o3"],
      placeholder: "")
    let host = NSHostingView(rootView: view)
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 300, height: 40), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    defer { window.close() }

    let box = try XCTUnwrap(comboBox(in: host))
    window.makeFirstResponder(box)
    box.selectItem(at: 0)
    let editor = try XCTUnwrap(box.currentEditor() as? NSTextView)
    editor.selectAll(nil)
    // No match, so the list stays closed.
    for letter in ["x", "y", "z"] {
      let editor = try XCTUnwrap(box.currentEditor() as? NSTextView)
      editor.insertText(letter, replacementRange: editor.selectedRange())
    }
    XCTAssertEqual(box.stringValue, "xyz")
    XCTAssertEqual(model, "xyz")
  }

  private func comboBox(in view: NSView) -> NSComboBox? {
    (view as? NSComboBox) ?? view.subviews.lazy.compactMap { self.comboBox(in: $0) }.first
  }
}
