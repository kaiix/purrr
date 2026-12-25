import Foundation

/// Terminals expose their screen, not an input field, as one accessibility value.
enum TerminalApplication {
  private static let bundleIdentifiers: Set<String> = [
    "com.apple.Terminal", "com.googlecode.iterm2", "com.superlogical.rex",
    "com.mitchellh.ghostty", "app.supabit.supacode", "net.kovidgoyal.kitty", "org.alacritty",
    "com.github.wez.wezterm", "dev.warp.Warp-Stable", "co.zeit.hyper", "org.tabby",
  ]

  static func matches(_ bundleIdentifier: String?) -> Bool {
    bundleIdentifier.map(bundleIdentifiers.contains) ?? false
  }
}

/// A value without whitespace, so that text still matches after a terminal wraps and indents it.
/// Terminal borders are dropped as well.
private struct CompactText {
  let source: String
  private(set) var scalars: [UInt32] = []
  private(set) var positions: [String.Index] = []
  /// Newlines between each scalar and the previous one.
  private(set) var newlinesBefore: [Int] = []
  private(set) var trailingNewlines = 0

  init(_ value: String, ignoringBorders: Bool) {
    source = value.precomposedStringWithCanonicalMapping
    var newlines = 0
    for index in source.unicodeScalars.indices {
      let scalar = source.unicodeScalars[index]
      if scalar.properties.isWhitespace {
        if scalar == "\n" { newlines += 1 }
        continue
      }
      switch scalar.value {
      case 0x200B...0x200F, 0x2060, 0xFE0F, 0xFEFF: continue
      case 0x2500...0x259F where ignoringBorders: continue
      default: break
      }
      scalars.append(scalar.value)
      positions.append(index)
      newlinesBefore.append(newlines)
      newlines = 0
    }
    trailingNewlines = newlines
  }

  var count: Int { scalars.count }

  func newlines(before index: Int) -> Int {
    index < count ? newlinesBefore[index] : trailingNewlines
  }

  /// The source text between two adjacent scalars.
  func gap(before index: Int) -> Substring {
    source[source.unicodeScalars.index(after: positions[index - 1])..<positions[index]]
  }

  func text(in range: Range<Int>) -> String {
    guard !range.isEmpty else { return "" }
    let span =
      positions[
        range.lowerBound]..<source.unicodeScalars.index(
        after: positions[range.upperBound - 1])
    return String(source[source.rangeOfComposedCharacterSequences(for: span)])
  }

  func occurrences(of pattern: ArraySlice<UInt32>) -> [Range<Int>] {
    guard let first = pattern.first, pattern.count <= count else { return [] }
    return (0...(count - pattern.count)).compactMap { start in
      guard scalars[start] == first,
        scalars[start..<(start + pattern.count)].elementsEqual(pattern)
      else { return nil }
      return start..<(start + pattern.count)
    }
  }

  func commonPrefix(with other: CompactText) -> Int {
    zip(scalars, other.scalars).prefix { $0 == $1 }.count
  }

  func commonSuffix(with other: CompactText) -> Int {
    zip(scalars.reversed(), other.scalars.reversed()).prefix { $0 == $1 }.count
  }

  /// Grows a range to whole words, because an edited first or last word aligns ambiguously.
  func expandedToWords(_ range: Range<Int>) -> Range<Int> {
    var lower = range.lowerBound
    var upper = range.upperBound
    while lower > 0, joinsWord(at: lower) { lower -= 1 }
    while upper < count, joinsWord(at: upper) { upper += 1 }
    return lower..<upper
  }

  private func joinsWord(at index: Int) -> Bool {
    guard gap(before: index).isEmpty else { return false }
    return [scalars[index - 1], scalars[index]].allSatisfy {
      guard let scalar = Unicode.Scalar($0) else { return false }
      return scalar.properties.isAlphabetic && !scalar.properties.isIdeographic
        || scalar.properties.numericType != nil
    }
  }
}

/// Follows the text Purrr inserted while the user edits it inside a larger value, such as a draft
/// that already had text or a whole terminal screen. Everything around it is left out.
struct InsertedTextTracker {
  enum ReturnEffect {
    /// Nothing relevant has changed yet.
    case pending
    /// The key changed the text in place, for example by adding a line.
    case edited
    case submitted
  }

  /// Longest run of typing accepted next to text that had to be searched for.
  private static let maximumAdjacentGrowth = 80
  /// Keeps a comparison short enough for the main thread, which also handles key events.
  private static let maximumComparisonCost = 2_000_000
  /// How far the text may move relative to the end of the value, in either direction.
  private static let maximumShift = 300

  private let isTerminal: Bool
  private let inserted: CompactText
  private var value: CompactText
  private var region: Range<Int>?

  init(initialValue: String, insertedText: String, isTerminal: Bool) {
    self.isTerminal = isTerminal
    inserted = CompactText(insertedText, ignoringBorders: isTerminal)
    value = CompactText(initialValue, ignoringBorders: isTerminal)
  }

  /// The tracked text as last seen, or `nil` when it has not been found or is empty.
  var text: String? {
    guard let region, !region.isEmpty else { return nil }
    if isTerminal { return unwrappedText(in: region) }
    return region == 0..<value.count ? value.source : value.text(in: region)
  }

  /// Returns whether the tracked text was found. When it was not, the previous text is kept.
  mutating func update(_ newValue: String) -> Bool {
    let next = CompactText(newValue, ignoringBorders: isTerminal)
    guard let found = locate(in: next), !(found.isEmpty && isTerminal) else { return false }
    value = next
    region = found
    return true
  }

  /// What pressing Return did to the terminal text last passed to `update`.
  func returnEffect(in newValue: String) -> ReturnEffect {
    guard let region else { return .pending }
    let next = CompactText(newValue, ignoringBorders: isTerminal)
    guard let found = locate(in: next), !found.isEmpty else { return .submitted }
    let before = value.scalars[region]
    let after = next.scalars[found]
    // Anything new below the text means that the program has moved on.
    guard next.scalars[found.upperBound...] == value.scalars[region.upperBound...] else {
      return .submitted
    }
    if before.elementsEqual(after) {
      let addedLine =
        next.newlines(before: found.upperBound) != value.newlines(before: region.upperBound)
      guard addedLine else { return .pending }
      return region.upperBound == value.count ? .submitted : .edited
    }
    if after.starts(with: before),
      next.newlines(before: found.lowerBound + before.count) > 0
    {
      return .submitted
    }
    return .edited
  }

  // MARK: - Locating

  private func locate(in next: CompactText) -> Range<Int>? {
    guard !inserted.scalars.isEmpty else { return nil }
    guard let region else { return locateInsertion(in: next) }

    let trailerCount = value.count - region.upperBound
    let keepsTrailer = value.commonSuffix(with: next) >= trailerCount
    if keepsTrailer, next.count >= region.lowerBound + trailerCount,
      value.commonPrefix(with: next) >= region.lowerBound
    {
      let found = region.lowerBound..<(next.count - trailerCount)
      guard isTerminal else { return found }
      if trailerCount == 0, isOutput(after: region.count, of: found, in: next) {
        return found.lowerBound..<(found.lowerBound + region.count)
      }
      return isRelated(next.scalars[found], to: value.scalars[region]) ? found : nil
    }

    // Something around the text changed as well, such as a progress line above it.
    let pattern = value.scalars[region]
    guard
      var found = next.occurrences(of: pattern).last
        ?? approximateMatch(
          for: pattern, in: next, trailerCount: trailerCount, maximumErrorRate: 0.35)
    else { return nil }
    let lead = leadingScalars(of: region)
    if !lead.isEmpty {
      var lineStart = found.lowerBound
      while lineStart > 0, next.newlinesBefore[lineStart] == 0 { lineStart -= 1 }
      let start = lineStart + lead.count
      if start <= found.lowerBound, found.lowerBound - start <= Self.maximumAdjacentGrowth,
        next.scalars[lineStart..<start].elementsEqual(lead)
      {
        found = start..<found.upperBound
      }
    }
    return keepsTrailer
      ? extended(found, to: next.count - trailerCount, in: next) : found
  }

  /// Finds the text for the first time by comparing with the value from before the paste.
  private func locateInsertion(in next: CompactText) -> Range<Int>? {
    let pattern = inserted.scalars[...]
    let matches = next.occurrences(of: pattern)
    let suffix = value.commonSuffix(with: next)

    if isTerminal {
      if let match = matches.last {
        // The same words may already be on screen while the paste is still on its way. Unless there
        // are more of them now, only accept ones that appeared where nothing below has changed.
        let earlier = value.occurrences(of: pattern)
        if let last = earlier.last, matches.count <= earlier.count {
          let trailerCount = next.count - match.upperBound
          guard trailerCount <= suffix, trailerCount < value.count - last.upperBound else {
            return nil
          }
        }
        return extended(match, to: next.count - suffix, in: next)
      }
      guard
        let match = approximateMatch(
          for: pattern, in: next, trailerCount: suffix, maximumErrorRate: 0.2),
        next.count - match.upperBound <= suffix
      else { return nil }
      return match
    }

    guard value.count > 0 else { return 0..<next.count }
    let prefix = value.commonPrefix(with: next)
    let changed =
      prefix..<(next.count - min(suffix, min(value.count, next.count) - prefix))
    // Shared characters at the edges can shift the changed range, so prefer the exact text.
    let nearest = matches.min {
      abs($0.lowerBound - changed.lowerBound) < abs($1.lowerBound - changed.lowerBound)
    }
    if let nearest {
      guard changed.count > pattern.count, changed.overlaps(nearest) else { return nearest }
      return min(
        changed.lowerBound, nearest.lowerBound)..<max(
          changed.upperBound, nearest.upperBound)
    }
    return isRelated(next.scalars[changed], to: pattern) ? changed : nil
  }

  private func extended(_ range: Range<Int>, to end: Int, in next: CompactText) -> Range<Int> {
    let growth = end - range.upperBound
    guard growth > 0, growth <= Self.maximumAdjacentGrowth,
      !isTerminal || next.newlinesBefore[range.upperBound] == 0
    else { return range }
    return range.lowerBound..<end
  }

  /// Output that a shell prints starts on its own line after the command.
  private func isOutput(after count: Int, of range: Range<Int>, in next: CompactText) -> Bool {
    guard let region, range.count > count else { return false }
    return next.newlinesBefore[range.lowerBound + count] > 0
      && next.scalars[range].starts(with: value.scalars[region])
  }

  /// What precedes the text on its line, such as a prompt.
  private func leadingScalars(of region: Range<Int>) -> ArraySlice<UInt32> {
    guard !region.isEmpty else { return [] }
    var start = region.lowerBound
    while start > 0, value.newlinesBefore[start] == 0 { start -= 1 }
    return value.scalars[start..<region.lowerBound]
  }

  /// Tells an edit from other text that took its place, such as an input placeholder.
  private func isRelated(_ candidate: ArraySlice<UInt32>, to original: ArraySlice<UInt32>) -> Bool {
    if candidate.isEmpty || candidate.starts(with: original) || original.starts(with: candidate) {
      return true
    }
    let longest = max(candidate.count, original.count)
    guard candidate.count * original.count <= Self.maximumComparisonCost else { return false }
    return Self.editDistance(original, candidate) * 10 <= longest * 6
  }

  private static func editDistance(_ lhs: ArraySlice<UInt32>, _ rhs: ArraySlice<UInt32>) -> Int {
    let rhs = Array(rhs)
    var row = Array(0...rhs.count)
    for (index, scalar) in lhs.enumerated() {
      var diagonal = row[0]
      row[0] = index + 1
      for column in rhs.indices {
        let substitution = diagonal + (scalar == rhs[column] ? 0 : 1)
        diagonal = row[column + 1]
        row[column + 1] = min(substitution, row[column] + 1, diagonal + 1)
      }
    }
    return row[rhs.count]
  }

  /// The substring closest to the pattern, preferring the one nearest the end. Only searches around
  /// where the text is expected, given how much followed it before.
  private func approximateMatch(
    for pattern: ArraySlice<UInt32>, in next: CompactText, trailerCount: Int,
    maximumErrorRate: Double
  ) -> Range<Int>? {
    let expectedEnd = next.count - trailerCount
    let offset = max(0, expectedEnd - pattern.count * 3 / 2 - Self.maximumShift)
    let text = Array(
      next.scalars[offset..<max(offset, min(next.count, expectedEnd + Self.maximumShift))])
    guard pattern.count >= 8, pattern.count * text.count <= Self.maximumComparisonCost else {
      return nil
    }
    var distances = [Int](repeating: 0, count: text.count + 1)
    var starts = Array(0...text.count)
    for (index, scalar) in pattern.enumerated() {
      var diagonal = (distances[0], starts[0])
      distances[0] = index + 1
      for column in text.indices {
        let above = (distances[column + 1], starts[column + 1])
        var best = (diagonal.0 + (scalar == text[column] ? 0 : 1), diagonal.1)
        if above.0 + 1 < best.0 { best = (above.0 + 1, above.1) }
        if distances[column] + 1 < best.0 { best = (distances[column] + 1, starts[column]) }
        diagonal = above
        distances[column + 1] = best.0
        starts[column + 1] = best.1
      }
    }
    guard let distance = distances.min(), let end = distances.lastIndex(of: distance),
      Double(distance) <= Double(pattern.count) * maximumErrorRate, starts[end] < end
    else { return nil }
    return next.expandedToWords((offset + starts[end])..<(offset + end))
  }

  // MARK: - Unwrapping

  /// Rebuilds the text a terminal wrapped, taking the original spacing wherever it still applies.
  private func unwrappedText(in region: Range<Int>) -> String {
    let scalars = Array(value.scalars[region])
    var originalIndex = [Int?](repeating: nil, count: scalars.count)
    let difference = scalars.difference(from: inserted.scalars)
    var removed = Set<Int>()
    var added = Set<Int>()
    for change in difference {
      switch change {
      case .remove(let offset, _, _): removed.insert(offset)
      case .insert(let offset, _, _): added.insert(offset)
      }
    }
    var original = 0
    for index in scalars.indices where !added.contains(index) {
      while removed.contains(original) { original += 1 }
      originalIndex[index] = original
      original += 1
    }

    let fullWidth = widthOfScreen(excluding: region)
    var result = String.UnicodeScalarView()
    for index in scalars.indices {
      let position = region.lowerBound + index
      if index > 0 {
        let newlines = value.newlinesBefore[position]
        if newlines == 0 {
          let gap = value.gap(before: position)
          // Joiners and variation selectors belong to the text, borders do not.
          if gap.contains(where: \.isWhitespace) {
            result.append(" ")
          } else {
            result.append(
              contentsOf: gap.unicodeScalars.filter { !(0x2500...0x259F).contains($0.value) })
          }
        } else if let previous = originalIndex[index - 1], let current = originalIndex[index],
          current == previous + 1
        {
          result.append(contentsOf: inserted.gap(before: current).unicodeScalars)
        } else if newlines > 1 {
          result.append(contentsOf: "\n\n".unicodeScalars)
        } else if !isWrappedWithoutSpace(at: position, fullWidth: fullWidth) {
          result.append(" ")
        }
      }
      if let scalar = Unicode.Scalar(scalars[index]) { result.append(scalar) }
    }
    return String(result)
  }

  private func isWrappedWithoutSpace(at position: Int, fullWidth: Int) -> Bool {
    if Self.width(value.scalars[position - 1]) == 2 || Self.width(value.scalars[position]) == 2 {
      return true
    }
    // A shell breaks words at the edge of the screen. Other programs wrap earlier, at spaces.
    let line = value.source.lineRange(
      for: value.positions[position - 1]..<value.positions[position - 1])
    return Self.width(of: value.source[line]) == fullWidth
  }

  private func widthOfScreen(excluding region: Range<Int>) -> Int {
    let source = value.source
    let start = source.lineRange(
      for: value.positions[region.lowerBound]..<value.positions[region.lowerBound]
    ).lowerBound
    let last = value.positions[region.upperBound - 1]
    let end = source.lineRange(for: last..<last).upperBound
    return [source[..<start], source[end...]]
      .flatMap { $0.split(separator: "\n") }
      .map { Self.width(of: $0) }.max() ?? 0
  }

  private static func width(of line: Substring) -> Int {
    line.unicodeScalars.reduce(0) { $0 + ($1 == "\n" ? 0 : width($1.value)) }
  }

  private static func width(_ scalar: UInt32) -> Int {
    switch scalar {
    case 0x200B...0x200F, 0x2060, 0xFE00...0xFE0F, 0xFEFF: 0
    case 0x1100...0x115F, 0x2E80...0xA4CF, 0xAC00...0xD7A3, 0xF900...0xFAFF, 0xFE30...0xFE6F,
      0xFF00...0xFF60, 0xFFE0...0xFFE6, 0x1F300...0x1F64F, 0x1F900...0x1F9FF, 0x20000...0x3FFFD:
      2
    default: 1
    }
  }
}
