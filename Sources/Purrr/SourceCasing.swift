import Foundation

/// The speech engine capitalizes ordinary words inside Chinese text, and has no setting for it.
/// Models reliably restore the capitals of known names but hesitate to lowercase a word that might
/// be one, so title-cased words are lowercased before the request. Only the Normalize English
/// capitalization preset uses this, because its prompt is what restores the names.
enum SourceCasing {
  // Whole title-cased words only, with or without accents. Acronyms, camel case, and parts of paths,
  // URLs, file names, and identifiers keep their case.
  private static let titleCasedWord = try! NSRegularExpression(
    pattern:
      #"(?<![\p{Latin}\p{M}0-9_./:@#-])[\p{Latin}&&\p{Lu}][[\p{Latin}&&\p{Ll}]\p{M}]+(?![\p{Latin}0-9_/:@-]|\.[\p{Latin}0-9])"#
  )

  /// Lowercases title-cased Latin words in text that also contains Chinese, Japanese, or Korean.
  static func normalize(_ text: String) -> String {
    let cjk = #"[\p{Han}\p{Hiragana}\p{Katakana}\p{Hangul}]"#
    guard text.range(of: cjk, options: .regularExpression) != nil else { return text }
    let result = NSMutableString(string: text)
    let everything = NSRange(location: 0, length: result.length)
    // Backwards, because lowercasing can change the length of a word.
    for word in titleCasedWord.matches(in: text, range: everything).reversed() {
      result.replaceCharacters(
        in: word.range, with: result.substring(with: word.range).lowercased())
    }
    return result as String
  }
}
