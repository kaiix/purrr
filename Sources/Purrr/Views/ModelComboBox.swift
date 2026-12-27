import AppKit
import SwiftUI

/// The model name field. Typing filters the loaded models in a list below it, the arrow lists them
/// all, and a name that is not in the list is kept as typed.
struct ModelComboBox: NSViewRepresentable {
  @Binding var model: String
  let models: [String]
  let placeholder: String
  /// Set when this replaces the plain field while the user is typing in it.
  var takesFocus = false

  func makeCoordinator() -> Coordinator { Coordinator() }

  func makeNSView(context: Context) -> NSComboBox {
    let box = NSComboBox()
    box.usesDataSource = true
    box.dataSource = context.coordinator
    box.delegate = context.coordinator
    box.target = context.coordinator
    box.action = #selector(Coordinator.commit(_:))
    box.completes = false
    box.numberOfVisibleItems = 10
    box.placeholderString = placeholder
    box.isAutomaticTextCompletionEnabled = false
    box.lineBreakMode = .byTruncatingTail
    box.setAccessibilityLabel("Model")
    if takesFocus {
      DispatchQueue.main.async { [weak box] in
        guard let box, box.window?.makeFirstResponder(box) == true else { return }
        box.currentEditor()?.selectedRange = NSRange(
          location: box.stringValue.utf16.count, length: 0)
      }
    }
    box.setContentHuggingPriority(.defaultLow, for: .horizontal)
    box.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return box
  }

  func updateNSView(_ box: NSComboBox, context: Context) {
    let coordinator = context.coordinator
    coordinator.onChange = { if model != $0 { model = $0 } }
    if box.stringValue != model { box.stringValue = model }
    coordinator.setModels(models, in: box)
  }

  /// Every word of the query must appear somewhere in the name, in any order.
  static func matches(_ query: String, in models: [String]) -> [String] {
    let words = query.split(whereSeparator: \.isWhitespace)
    return models.filter { name in words.allSatisfy { name.localizedCaseInsensitiveContains($0) } }
  }

  @MainActor
  final class Coordinator: NSObject, NSComboBoxDataSource, NSComboBoxDelegate {
    var onChange: ((String) -> Void)?
    private var models: [String] = []
    private var listed: [String] = []
    private var isOpen = false
    // The open list shows matches for the typed text rather than every model.
    private var isFiltering = false

    func setModels(_ models: [String], in box: NSComboBox) {
      guard models != self.models else { return }
      self.models = models
      list(isFiltering ? ModelComboBox.matches(box.stringValue, in: models) : models, in: box)
    }

    private func list(_ names: [String], in box: NSComboBox) {
      listed = names
      box.noteNumberOfItemsChanged()
      box.reloadData()
    }

    func numberOfItems(in comboBox: NSComboBox) -> Int { listed.count }

    func comboBox(_ comboBox: NSComboBox, objectValueForItemAt index: Int) -> Any? {
      listed.indices.contains(index) ? listed[index] : nil
    }

    func controlTextDidChange(_ notification: Notification) {
      guard let box = notification.object as? NSComboBox else { return }
      let text = box.stringValue
      onChange?(text)
      let names = ModelComboBox.matches(text, in: models)
      if box.indexOfSelectedItem >= 0 {
        // Clearing the highlight also clears the field, so put the text and insertion point back.
        let insertion = box.currentEditor()?.selectedRange
        box.deselectItem(at: box.indexOfSelectedItem)
        box.stringValue = text
        if let insertion { box.currentEditor()?.selectedRange = insertion }
      }
      list(names, in: box)
      // Opening through accessibility is the only public way to show the list from code.
      let hasChoices = !names.isEmpty && names != [text] && !text.isEmpty
      isFiltering = hasChoices
      if hasChoices != isOpen { box.cell?.setAccessibilityExpanded(hasChoices) }
    }

    func comboBoxWillPopUp(_ notification: Notification) {
      isOpen = true
      guard !isFiltering, let box = notification.object as? NSComboBox else { return }
      list(models, in: box)
      // The combo box clears its highlight while opening. If the pointer moves before the click on
      // the arrow ends, it also highlights a row out of view, so repeat this once tracking is over.
      RunLoop.main.perform(inModes: [.common]) { [weak self] in
        MainActor.assumeIsolated { self?.highlightCurrentModel(in: box) }
      }
      RunLoop.main.perform(inModes: [.default]) { [weak self] in
        MainActor.assumeIsolated { self?.highlightCurrentModel(in: box) }
      }
    }

    private func highlightCurrentModel(in box: NSComboBox) {
      guard isOpen, !isFiltering, let index = models.firstIndex(of: box.stringValue) else { return }
      box.selectItem(at: index)
      box.scrollItemAtIndexToVisible(index)
    }

    func comboBoxWillDismiss(_ notification: Notification) {
      isOpen = false
      isFiltering = false
      guard let box = notification.object as? NSComboBox else { return }
      // The field takes the chosen name only after the list has closed.
      DispatchQueue.main.async { [weak self] in self?.commit(box) }
    }

    @objc func commit(_ box: NSComboBox) { onChange?(box.stringValue) }
  }
}
