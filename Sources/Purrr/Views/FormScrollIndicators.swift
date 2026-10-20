import AppKit
import SwiftUI

/// Scope persistent scrollers to this Form, without changing system preferences or text editors.
struct FormScrollIndicators: NSViewRepresentable {
  func makeNSView(context: Context) -> MarkerView { MarkerView() }

  func updateNSView(_ nsView: MarkerView, context: Context) {
    nsView.scheduleConfiguration()
  }

  final class MarkerView: NSView {
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      scheduleConfiguration()
    }

    func scheduleConfiguration() {
      DispatchQueue.main.async { [weak self] in self?.configure() }
    }

    func configure() {
      guard window != nil else { return }
      var ancestor = superview
      while let container = ancestor {
        if let scrollView = firstScrollView(in: container) {
          if !scrollView.hasVerticalScroller { scrollView.hasVerticalScroller = true }
          if scrollView.autohidesScrollers { scrollView.autohidesScrollers = false }
          if scrollView.scrollerStyle != .legacy { scrollView.scrollerStyle = .legacy }
          return
        }
        ancestor = container.superview
      }
    }

    private func firstScrollView(in view: NSView) -> NSScrollView? {
      if let scrollView = view as? NSScrollView { return scrollView }
      for child in view.subviews {
        if let scrollView = firstScrollView(in: child) { return scrollView }
      }
      return nil
    }
  }
}
