import ApplicationServices
import XCTest

@testable import Purrr

final class DestinationRecoveryTests: XCTestCase {
  // Application elements compare by process identifier, so they stand in for distinct elements
  // without needing Accessibility permission.
  private let window = AXUIElementCreateApplication(1)
  private let otherWindow = AXUIElementCreateApplication(2)
  private let composer = AXUIElementCreateApplication(3)
  private let otherComposer = AXUIElementCreateApplication(4)

  private func makeRecovery() -> DestinationRecovery {
    DestinationRecovery(processIdentifier: 100, window: window, expectsElement: true)
  }

  private func snapshot(
    processIdentifier: pid_t? = 100,
    window: AXUIElement?,
    element: AXUIElement?
  ) -> DestinationRecovery.Snapshot {
    .init(processIdentifier: processIdentifier, window: window, editableElement: element)
  }

  func testResolvesOnceTheTreeAppearsAndFocusIsStable() throws {
    var recovery = makeRecovery()
    XCTAssertNil(recovery.observe(snapshot(window: window, element: nil)))
    XCTAssertNil(recovery.observe(snapshot(window: window, element: composer)))
    let resolved = try XCTUnwrap(recovery.observe(snapshot(window: window, element: composer)))
    XCTAssertTrue(CFEqual(resolved, composer))
  }

  func testDoesNotResolveWhileFocusIsStillChanging() {
    var recovery = makeRecovery()
    XCTAssertNil(recovery.observe(snapshot(window: window, element: composer)))
    XCTAssertNil(recovery.observe(snapshot(window: window, element: otherComposer)))
    XCTAssertNil(recovery.observe(snapshot(window: window, element: nil)))
    XCTAssertNil(recovery.observe(snapshot(window: window, element: otherComposer)))
  }

  func testInteractionInTheSameWindowPreventsRecovery() {
    var recovery = makeRecovery()
    XCTAssertNil(recovery.observe(snapshot(window: window, element: composer)))
    recovery.abandon()
    XCTAssertNil(recovery.observe(snapshot(window: window, element: composer)))
    XCTAssertNil(recovery.observe(snapshot(window: window, element: composer)))
  }

  func testLeavingTheAppOrWindowPreventsRecoveryAfterReturning() {
    let departures = [
      snapshot(processIdentifier: 200, window: window, element: composer),
      snapshot(window: otherWindow, element: composer),
    ]
    for departure in departures {
      var recovery = makeRecovery()
      XCTAssertNil(recovery.observe(departure))
      XCTAssertTrue(recovery.isAbandoned)
      XCTAssertNil(recovery.observe(snapshot(window: window, element: composer)))
      XCTAssertNil(recovery.observe(snapshot(window: window, element: composer)))
    }
  }

  func testPastesWithoutAnElementOnlyWhileNothingChanged() {
    var recovery = makeRecovery()
    func allows(pid: pid_t = 100, in window: AXUIElement?, element: AXUIElement? = nil) -> Bool {
      recovery.allowsPaste(processIdentifier: pid, window: window, focusedElement: element)
    }
    XCTAssertNil(recovery.observe(snapshot(window: window, element: nil)))
    XCTAssertTrue(allows(in: window))
    XCTAssertFalse(allows(pid: 200, in: window))
    XCTAssertFalse(allows(in: otherWindow))
    XCTAssertFalse(allows(in: nil))
    XCTAssertFalse(allows(in: window, element: composer), "An app that exposes its fields needs a matching one")

    recovery.abandon()
    XCTAssertFalse(allows(in: window))
  }
}
