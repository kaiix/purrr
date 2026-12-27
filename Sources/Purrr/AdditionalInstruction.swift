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

  /// While enabled, `SourceCasing` also lowercases the source text of the request.
  static let englishCapitalization = Self(
    id: "english-capitalization",
    name: "Normalize English capitalization",
    prompt: """
      Restore the official capitalization of product, company, and personal names (github → GitHub, claude code → Claude Code). Keep acronyms (API) and words like Monday capitalized. Write other English words in lowercase, except at the start of an English sentence. Never translate.
      """,
    isEnabled: true
  )

  // Match a previous stock text exactly so upgrades never overwrite user edits.
  static let previousEnglishPunctuationPrompts = [
    punctuationRules
      + " This instruction controls punctuation and spacing only; the base task still governs wording and polishing. Do not translate the text or introduce different sentence boundaries just to change punctuation style.",
    """
    Carry out the base editing task normally. Then, as a final formatting step, normalize punctuation and spacing across EVERY prose sentence, even when the output is Chinese. This preference overrides only the base task's default punctuation and spacing conventions. Do not translate the text or change its meaning or sentence boundaries to apply this style.

    In prose, convert Chinese punctuation throughout the result: ， and 、 become commas (,); 。 becomes a period (.); ？ becomes ?; ！ becomes !; ： becomes :; ； becomes ;. Use ASCII parentheses and straight quotation marks or apostrophes instead of full-width parentheses and curly quotes.

    Use one space after prose commas, periods, question marks, exclamation marks, colons, and semicolons when more text follows, including between Chinese sentences. Do not add spaces before punctuation or immediately inside paired quotes or parentheses. When closing quotes or parentheses follow punctuation, place any following sentence space after the closing mark. Do not split Chinese words or insert spaces between Chinese characters. Preserve paragraph breaks and list structure.

    Preserve literal code, URLs, paths, numbers, identifiers, exact labels, and canonical names exactly as they appear in the decoded source_text, including their internal punctuation and spacing. Do not copy JSON escape backslashes that are not part of those original literals. Apply punctuation conversions only outside these protected spans.

    Before returning, check the entire result, not just the first sentence, for remaining Chinese prose punctuation and missing spaces. Keep the base task's filler removal, repetition cleanup, and spoken self-corrections when requested; if the base task does not request polishing, change only punctuation and spacing.
    """,
  ]

  static let englishPunctuation = Self(
    id: "english-punctuation-and-spacing",
    name: "English punctuation and spacing",
    prompt: """
      Keep the language of the text, but write all its punctuation in ASCII. ， and 、 become , and 。？！：； become . ? ! : ; with straight quotes and ASCII parentheses. No Chinese mark may remain, including the last one. Put no space before a mark, and one space after it when more text follows.

      Example: 天气不错。带上水、面包，出门吗？ becomes 天气不错. 带上水, 面包, 出门吗?

      Leave code, URLs, paths, and numbers unchanged.
      """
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
    case Self.englishCapitalization.id: Self.englishCapitalization.prompt
    case Self.englishPunctuation.id: Self.englishPunctuation.prompt
    default: nil
    }
  }

  var isModified: Bool {
    defaultPrompt.map { prompt != $0 } ?? false
  }

  // The name as shown in Settings.
  /// The heading above this instruction in the request. The capitalization preset does not send its
  /// stock name: with "Normalize" in the heading, a small model stopped resolving spoken corrections.
  var heading: String {
    let preset = Self.englishCapitalization
    return id == preset.id && name == preset.name ? "English capitalization" : title
  }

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
