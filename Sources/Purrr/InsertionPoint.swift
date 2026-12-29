import Foundation

/// The text of the current paragraph on both sides of the cursor, so that a dictation can be fitted
/// into it. Never persisted to disk or written to logs.
struct InsertionPoint: Equatable, Sendable {
  private static let maximumBefore = 200
  private static let maximumAfter = 100
  private static let hiddenText = "[hidden]"
  /// Shorter tokens, such as dates and amounts, are ordinary text.
  private static let minimumKeyLength = 16
  private static let tokenRegex = try! NSRegularExpression(pattern: "[A-Za-z0-9_.~+/=-]+")

  let before: String
  let after: String

  /// Returns `nil` when the paragraph is empty, so there is nothing to fit into.
  init?(before: String, after: String) {
    let paragraphStart = before.lastIndex(where: \.isNewline).map(before.index(after:))
    let paragraphEnd = after.firstIndex(where: \.isNewline)
    // Hide secrets before shortening, which could cut off the part that identifies them.
    let before = Self.hidingSensitiveText(
      in: String(before[(paragraphStart ?? before.startIndex)...]))
    let after = Self.hidingSensitiveText(in: String(after[..<(paragraphEnd ?? after.endIndex)]))
    guard !(before + after).allSatisfy(\.isWhitespace) else { return nil }
    self.before = String(before.suffix(Self.maximumBefore))
    self.after = String(after.prefix(Self.maximumAfter))
  }

  /// Takes the new text out of the passage the model joined, which shows where spaces belong.
  /// Falls back to `text` when the model changed the existing text around it.
  func insertedText(text: String, passage: String?) -> String {
    let start = before.trimmingCharacters(in: .whitespaces)
    let end = after.trimmingCharacters(in: .whitespaces)
    var inserted = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if let passage = passage?.trimmingCharacters(in: .whitespacesAndNewlines),
      passage.count > start.count + end.count, passage.hasPrefix(start), passage.hasSuffix(end)
    {
      let middle = passage.dropFirst(start.count).dropLast(end.count)
      if !middle.allSatisfy(\.isWhitespace) { inserted = String(middle) }
    }
    // Never double a space that is already there, or add one at the edge of the paragraph.
    if before.last?.isWhitespace ?? true { inserted = String(inserted.drop(while: \.isWhitespace)) }
    if after.first?.isWhitespace ?? true {
      while inserted.last?.isWhitespace == true { inserted.removeLast() }
    }
    return inserted
  }

  /// Hides what screen matching would drop, plus whole tokens that are partly secret or look like a
  /// key, because this text is sent as it is. The gap is named so it does not read as missing words.
  private static func hidingSensitiveText(in text: String) -> String {
    let original = Array(text.utf16)
    let scrubbed = Array(ScreenContextMatcher.scrubSensitiveContent(text).utf16)
    guard original.count == scrubbed.count else { return hiddenText }
    var isHidden = zip(original, scrubbed).map { $0 != $1 }
    let string = text as NSString
    for match in tokenRegex.matches(in: text, range: NSRange(location: 0, length: string.length)) {
      let range = match.range.location..<NSMaxRange(match.range)
      let looksLikeKey =
        range.count >= minimumKeyLength
        && ScreenContextMatcher.isSensitiveOrNoisyToken(string.substring(with: match.range))
      if looksLikeKey || isHidden[range].contains(true) {
        for index in range { isHidden[index] = true }
      }
    }
    var result: [UInt16] = []
    for (index, unit) in original.enumerated() {
      if !isHidden[index] {
        result.append(unit)
      } else if index == 0 || !isHidden[index - 1] {
        result.append(contentsOf: hiddenText.utf16)
      }
    }
    return String(decoding: result, as: UTF16.self)
  }
}
