import AppKit

/// One of the latest sessions, as offered in the menu bar menu.
struct RecentDictation: Identifiable {
  enum Action: Equatable {
    case copy(String)
    /// The entry has a problem to look at or retry.
    case showInHistory
  }

  let id: UUID
  let title: String
  let action: Action

  /// Canceled sessions and those without speech are only in the History window.
  static func latest(_ count: Int, of entries: [HistoryEntry]) -> [RecentDictation] {
    Array(entries.lazy.compactMap(RecentDictation.init).prefix(count))
  }

  private init?(_ entry: HistoryEntry) {
    id = entry.id
    switch entry.status {
    case .succeeded:
      guard let text = entry.leadText else { return nil }
      title = Self.menuTitle(text)
      action = .copy(text)
    case .failed:
      // The only text left can be the untranslated transcript, so it is not offered for copying.
      let session = entry.mode == .translate ? "Translation" : "Dictation"
      title =
        "\(session) failed at \(entry.completedAt.formatted(date: .omitted, time: .shortened))"
      action = .showInHistory
    case .dismissed, .retrying:
      return nil
    }
  }

  /// Menus grow to fit their longest item, so the title is cut to a width. Counting characters
  /// would not do, because Chinese ones are about twice as wide.
  private static func menuTitle(_ text: String) -> String {
    let font = NSFont.menuFont(ofSize: 0)
    func fits(_ title: String) -> Bool {
      (title as NSString).size(withAttributes: [.font: font]).width <= 300
    }
    // More characters than this never fit.
    let start = text.prefix(200)
    let line = start.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    if start.endIndex == text.endIndex, fits(line) { return line }
    var cut = Substring(line)
    while !cut.isEmpty, !fits(cut + "…") { cut.removeLast() }
    return cut.trimmingCharacters(in: .whitespaces) + "…"
  }
}
