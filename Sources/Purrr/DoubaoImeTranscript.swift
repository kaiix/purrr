import Foundation

/// Combines the results of one session into its transcript. Ported from Koe (MIT, see
/// THIRD_PARTY_NOTICES.md).
struct DoubaoImeTranscript {
  private var interim = ""
  private var definite = ""
  private var final = ""

  // Every result should hold the whole session. These handle a service that starts over with each
  // new segment, as it once did.
  private var earlierSegments = ""
  private var latest = ""

  /// The best text so far: the final text with any definite text beyond it, or else the interim.
  var text: String {
    let settled = Self.merge(definite, into: final)
    return settled.isEmpty ? interim : settled
  }

  mutating func updateInterim(_ text: String) {
    interim = wholeSession(text)
  }

  mutating func updateDefinite(_ text: String) {
    // Kept apart from the final text: the two can differ in the middle, and merging them for good
    // would make the next final look like a new segment and repeat the text.
    definite = wholeSession(text)
  }

  mutating func updateFinal(_ text: String) {
    final = Self.merge(wholeSession(text), into: final)
    definite = ""
    interim = ""
  }

  /// A much shorter result that is not the start of the previous one begins a new segment.
  private mutating func wholeSession(_ text: String) -> String {
    if text.utf8.count < latest.utf8.count / 2, !latest.hasPrefix(text) {
      earlierSegments += latest
    }
    latest = text
    return earlierSegments + text
  }

  private static func merge(_ text: String, into settled: String) -> String {
    if text.hasPrefix(settled) { return text }
    if settled.hasPrefix(text) { return settled }
    var overlap = min(settled.count, text.count)
    while !settled.hasSuffix(text.prefix(overlap)) { overlap -= 1 }
    return settled + text.dropFirst(overlap)
  }
}
