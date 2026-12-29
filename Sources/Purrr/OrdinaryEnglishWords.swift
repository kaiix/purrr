import Foundation

/// Recognizes ordinary English words and their common inflections using the word list that ships
/// with macOS. `NSSpellChecker` is unsuitable here: it depends on the user's learned words and
/// accepts product names such as `typeless`.
enum OrdinaryEnglishWords {
  // Memory-mapped and binary searched, so the first lookup does not spend the matcher's time
  // budget on loading the list. Without the list, no word counts as ordinary.
  private static let wordList =
    (try? Data(contentsOf: URL(fileURLWithPath: "/usr/share/dict/words"), options: .mappedIfSafe))
    ?? Data()

  /// True for plain words such as `uncommitted` or `Settings`. Internal capitals, digits, and
  /// punctuation mark identifiers and names, which are never ordinary.
  static func contains(_ term: String) -> Bool {
    guard term.count >= 2, term.utf8.allSatisfy(isASCIILetter),
      !term.dropFirst().contains(where: \.isUppercase)
    else { return false }
    return isBaseOrInflected(term.lowercased())
  }

  private static func isBaseOrInflected(_ word: String) -> Bool {
    if isListed(word) { return true }
    for suffix in ["ies", "ied"] where word.hasSuffix(suffix) && word.count >= 5 {
      if isListed(word.dropLast(3) + "y") { return true }
    }
    for suffix in ["s", "es", "ed", "ing", "er", "ers"] where word.hasSuffix(suffix) {
      let base = word.dropLast(suffix.count)
      guard base.count >= 3 else { continue }
      if isListed(String(base)) { return true }
      if suffix == "s" || suffix == "es" { continue }
      if isListed(base + "e") { return true }
      // Doubled consonant: `committed`, `running`.
      if base.count >= 4, base.last == base.dropLast().last, isListed(String(base.dropLast())) {
        return true
      }
    }
    return false
  }

  private static func isListed(_ word: String) -> Bool {
    let target = Array(word.utf8)
    return wordList.withUnsafeBytes { bytes in
      // Find the first line not ordered before the target, ignoring case like the list does.
      var low = 0
      var high = bytes.count
      while low < high {
        var start = low + (high - low) / 2
        while start > low && bytes[start - 1] != newline { start -= 1 }
        let end = lineEnd(from: start, in: bytes)
        if isOrderedBefore(bytes[start..<end], target) {
          low = min(end + 1, high)
        } else {
          high = start
        }
      }
      // Case variants are adjacent. Require the lowercase one: `Marcus` alone is only a name.
      while low < bytes.count {
        let end = lineEnd(from: low, in: bytes)
        let line = bytes[low..<end]
        if line.elementsEqual(target) { return true }
        guard line.count == target.count, line.map(lowercased) == target else { return false }
        low = end + 1
      }
      return false
    }
  }

  private static let newline = UInt8(ascii: "\n")

  private static func lineEnd(from start: Int, in bytes: UnsafeRawBufferPointer) -> Int {
    var end = start
    while end < bytes.count && bytes[end] != newline { end += 1 }
    return end
  }

  private static func isOrderedBefore(
    _ line: Slice<UnsafeRawBufferPointer>, _ target: [UInt8]
  ) -> Bool {
    line.lazy.map(lowercased).lexicographicallyPrecedes(target)
  }

  private static func isASCIILetter(_ byte: UInt8) -> Bool {
    (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(lowercased(byte))
  }

  private static func lowercased(_ byte: UInt8) -> UInt8 {
    (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte) ? byte + 32 : byte
  }
}
