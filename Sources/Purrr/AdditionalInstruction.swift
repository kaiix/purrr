import Foundation

struct AdditionalInstruction: Codable, Equatable, Identifiable {
  var id = UUID().uuidString
  var name: String
  var prompt: String
  var isEnabled = false

  private static let punctuationRules = """
    Use English punctuation and English-style spacing in prose, even when the text is Chinese. Use ASCII commas, periods, question marks, exclamation marks, colons, semicolons, parentheses, straight quotation marks, and apostrophes instead of their full-width or curly equivalents. Use one space after prose punctuation when more text follows, including between Chinese sentences, and no space before it. Keep opening parentheses and opening quotes attached to their contents. Do not insert spaces between Chinese characters or split words. Preserve paragraphs and list structure.

    For example, 你好，世界。你今天好吗？ becomes 你好, 世界. 你今天好吗?

    Preserve literal code, URLs, file paths, numbers, identifiers, exact labels, and canonical names, including their internal punctuation and spacing.
    """

  static let englishPunctuation = Self(
    id: "english-punctuation-and-spacing",
    name: "English punctuation and spacing",
    prompt: punctuationRules
      + " This instruction controls punctuation and spacing only; the base task still governs wording and polishing. Do not translate the text or introduce different sentence boundaries just to change punctuation style."
  )

  // Retained only to recognize and migrate the removed Translate preset without losing edits.
  static let legacyTranslatePunctuation = Self(
    id: "translated-english-punctuation-and-spacing",
    name: "English punctuation and spacing",
    prompt: punctuationRules
      + " Apply this punctuation and spacing style to the final translated output, not to an intermediate rewrite of the source. This explicit style preference overrides the base task's punctuation and spacing preference only, including its default preference for natural Chinese punctuation. The base translation task still determines the target language, meaning, tone, and wording. Do not leave the source untranslated or introduce different sentence boundaries just to change punctuation style."
  )

  var defaultPrompt: String? {
    switch id {
    case Self.englishPunctuation.id: Self.englishPunctuation.prompt
    default: nil
    }
  }

  var isModified: Bool {
    defaultPrompt.map { prompt != $0 } ?? false
  }

  // The name as shown in Settings and as the instruction's heading in the request.
  var title: String {
    let name = name.split(whereSeparator: \.isNewline).joined(separator: " ")
      .trimmingCharacters(in: .whitespaces)
    return name.isEmpty ? "Custom instruction" : name
  }

  var effectivePrompt: String? {
    let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
    return isEnabled && !text.isEmpty ? text : nil
  }
}
