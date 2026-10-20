import AppKit
import XCTest

@testable import Purrr

final class FormScrollIndicatorsTests: XCTestCase {
  @MainActor
  func testFormScrollerStaysVisibleWithoutChangingNestedTextEditors() {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 620, height: 600), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let container = NSView(frame: window.contentView!.bounds)
    window.contentView = container
    let form = NSScrollView(frame: container.bounds)
    form.scrollerStyle = .overlay
    form.autohidesScrollers = true
    let document = NSView(frame: NSRect(x: 0, y: 0, width: 620, height: 1200))
    let editor = NSScrollView(frame: NSRect(x: 0, y: 0, width: 400, height: 132))
    editor.scrollerStyle = .overlay
    editor.autohidesScrollers = true
    document.addSubview(editor)
    form.documentView = document
    container.addSubview(form)
    let marker = FormScrollIndicators.MarkerView()
    container.addSubview(marker)

    marker.configure()

    XCTAssertTrue(form.hasVerticalScroller)
    XCTAssertFalse(form.autohidesScrollers)
    XCTAssertEqual(form.scrollerStyle, .legacy)
    XCTAssertTrue(editor.autohidesScrollers)
    XCTAssertEqual(editor.scrollerStyle, .overlay)
  }
}
