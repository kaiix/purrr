import Foundation
import os

/// Locally scrubs sensitive content from an in-memory window snapshot and selects only
/// the small shortlist of terms that phonetically or orthographically match the transcript.
enum ScreenContextMatcher {
  static let maximumTerms = 12
  static let maximumTermLength = 48
  static let defaultTimeBudgetSeconds: TimeInterval = 0.08
  private static let maximumPreparedCharacters = 16_000
  private static let maximumScreenHanCharacters = 4_000
  private static let maximumTranscriptHanCharacters = 300

  private static let chineseStopwords: Set<String> = [
    "好的", "一下", "这个", "那个", "没有", "可以", "已经", "应该", "然后", "因为", "所以", "但是",
    "如果", "就是", "不是", "我们", "你们", "他们", "自己", "什么", "怎么", "为什么", "现在",
    "刚才", "待会", "看看", "收到", "没问题", "谢谢", "你好", "请问", "知道", "觉得", "可能",
    "需要", "使用", "进行", "通过", "关于", "或者", "以及", "还是", "而且", "比较", "非常",
    "今天", "明天", "昨天", "时候", "地方", "东西", "问题", "工作", "时间", "这里", "那里",
  ]

  private static let chineseParticles: Set<Character> = [
    "的", "了", "在", "是", "和", "我", "你", "他", "她", "它", "这", "那", "有", "不", "也", "都",
    "就", "把", "被", "给", "到", "里", "上", "下", "刚", "用", "看", "聊", "说", "问", "来", "去",
    "吗", "呢", "吧", "啊", "一", "已", "几", "很", "最", "更", "再", "又", "还", "从", "对", "跟",
    "比", "让", "使",
  ]

  private static let englishStopwords: Set<String> = [
    "the", "and", "for", "that", "this", "with", "from", "have", "will", "your", "about", "there",
    "their", "would", "could", "should", "what", "when", "where", "which", "while", "into",
    "after", "before", "being", "other", "than", "then", "them", "these", "those", "some", "more",
    "only", "just", "also", "very", "here", "make", "like", "time", "func", "return", "import",
    "struct", "class", "enum", "private", "public", "static", "guard", "else", "true", "false",
    "const", "async", "await", "throws", "string", "bool", "void", "null", "none", "file", "line",
  ]

  private static let secretPrefixes = [
    "sk-", "sk_", "pk-", "pk_", "rk-", "rk_", "whsec_", "shpat_", "ghp_", "gho_", "ghu_", "ghs_",
    "ghr_", "github_pat_", "akia", "asia", "xoxb-", "xoxp-", "xoxa-", "xoxs-", "eyj", "glpat-",
    "npm_", "pypi-", "aiza", "ya29.", "hf_",
  ]

  private static let knownFileExtensions: Set<String> = [
    "swift", "rs", "ts", "tsx", "js", "jsx", "mjs", "cjs", "py", "go", "rb", "java", "kt", "kts",
    "c", "h", "cc", "cpp", "hpp", "m", "mm", "cs", "php", "sh", "bash", "zsh", "fish", "sql",
    "md", "markdown", "txt", "json", "jsonl", "yaml", "yml", "toml", "xml", "plist", "ini", "cfg",
    "conf", "html", "htm", "css", "scss", "less", "svg", "pdf", "proto", "graphql", "gql", "vue",
    "svelte", "astro", "dockerfile", "makefile", "gradle", "podspec", "xcconfig", "entitlements",
  ]

  private static let nonFileTLDs: Set<String> = [
    "com", "org", "net", "io", "dev", "ai", "cn", "edu", "gov", "co", "uk", "de", "jp", "fr",
    "app", "me", "xyz", "info", "biz", "gg", "tv", "so", "cloud", "internal", "local", "lan",
    "corp", "github", "apple", "google", "amazon", "microsoft",
  ]

  private static let pinyinPhoneticRules: [(String, String)] = [
    ("zh", "j"), ("ch", "c"), ("sh", "s"), ("q", "c"), ("x", "s"), ("er", "l"), ("si", "s"),
    ("se", "s"), ("zi", "s"), ("ci", "s"), ("te", "t"), ("de", "d"), ("di", "t"), ("ti", "t"),
    ("ke", "k"), ("ge", "g"), ("bo", "b"), ("bu", "b"), ("pu", "p"), ("fu", "f"), ("mu", "m"),
    ("lu", "l"), ("ru", "l"), ("r", "l"), ("ei", "e"), ("ai", "e"), ("ou", "o"), ("ao", "o"),
    ("z", "s"),
  ]

  private static let latinPhoneticRules: [(String, String)] = [
    ("ph", "f"), ("ck", "k"), ("qu", "k"), ("tion", "shn"), ("sion", "shn"), ("ce", "se"),
    ("ci", "si"), ("cy", "si"), ("ch", "c"), ("sh", "s"), ("th", "s"), ("x", "ks"), ("q", "k"),
    ("v", "w"), ("y", "i"), ("c", "k"), ("z", "s"), ("r", "l"),
  ]

  private static let secretAssignmentRegex = try! NSRegularExpression(
    pattern:
      #"(?i)(?:(?<![A-Za-z0-9_.-])["']?[A-Za-z0-9_.-]{0,64}(?:password|passwd|pwd|secret|token|api[_-]?key|access[_-]?key|private[_-]?key|secret[_-]?key|authorization|auth(?!or)|cookie|bearer|credential|passphrase)[A-Za-z0-9_.-]{0,24}["']?\s*(?:=>|:=|==|[:=：]|\s+is(?:\s*(?:=>|:=|==|[:=：])|(?=\s)))\s*(?:bearer\s+)?(?:["'][^"'\n]{1,128}["']|[^\s,;)\]}，。；]{1,128}))|(?:(?:密码|口令|密钥)\s*(?:(?:是\s*)?(?:=>|:=|==|[:=：])|是)\s*(?:["'][^"'\n]{1,128}["']|[^\s,;)\]}，。；]{1,128}))|(?:(?<![A-Za-z0-9_-])--?(?:password|passwd|pwd|secret|token|api-key|apikey|access-key|private-key|auth|bearer)\s+(?:["'][^"'\n]{1,128}["']|[^\s,;)\]}]{1,128}))|\bBearer\s+[A-Za-z0-9._~+/=-]{6,256}"#
  )

  private static let dataDetectorLock = OSAllocatedUnfairLock<NSDataDetector?>(
    initialState: try? NSDataDetector(
      types: NSTextCheckingResult.CheckingType([.phoneNumber, .link, .address]).rawValue
    )
  )

  private static let latinTokenRegex = try! NSRegularExpression(
    pattern: #"(?<![A-Za-z0-9_-])--?[A-Za-z0-9][A-Za-z0-9_.-]*|[A-Za-z0-9][A-Za-z0-9_.\-+&/]+"#
  )

  private static let transcriptLatinWordRegex = try! NSRegularExpression(
    pattern: #"[A-Za-z0-9]+(?:[._\-+&][A-Za-z0-9]+)*"#
  )

  private static let ipv4OrDateRegex = try! NSRegularExpression(
    pattern: #"^(?:\d{1,3}(?:\.\d{1,3}){3}|\d{4}[-/]\d{1,2}[-/]\d{1,2})$"#
  )

  /// Sanitizes, deduplicates (case-insensitively), excludes saved vocabulary, and caps terms.
  static func sanitizeTerms(
    _ terms: [String],
    excluding vocabulary: [String] = [],
    limit: Int = maximumTerms
  ) -> [String] {
    guard limit > 0 else { return [] }
    let excluded = Set(
      vocabulary.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        .filter { !$0.isEmpty }
    )
    var seen = Set<String>()
    var result: [String] = []
    for raw in terms {
      guard let cleaned = normalizedTerm(raw), !excluded.contains(cleaned.lowercased()),
        seen.insert(cleaned.lowercased()).inserted
      else { continue }
      result.append(cleaned)
      if result.count >= limit { break }
    }
    return result
  }

  static func match(
    snapshot: ScreenContextSnapshot,
    transcript: String,
    excluding vocabulary: [String] = [],
    limit: Int = maximumTerms,
    timeBudget: TimeInterval = defaultTimeBudgetSeconds,
    now: () -> CFAbsoluteTime = CFAbsoluteTimeGetCurrent
  ) -> [String] {
    guard limit > 0 else { return [] }
    let deadline = now() + timeBudget
    func hasBudget() -> Bool { now() < deadline }
    guard hasBudget() else { return [] }

    let trimmedTranscript = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedTranscript.isEmpty, !snapshot.isEmpty else { return [] }

    let preparedText = String(prepareScreenText(snapshot).prefix(maximumPreparedCharacters))
    guard !preparedText.isEmpty, hasBudget() else { return [] }
    let scrubbedText = scrubSensitiveContent(preparedText)

    let excludedLowercased = Set(
      vocabulary.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        .filter { !$0.isEmpty }
    )

    var scoredByKey: [String: (term: String, score: Double)] = [:]
    func record(_ term: String, _ score: Double) {
      guard let cleaned = normalizedTerm(term) else { return }
      let key = cleaned.lowercased()
      guard !excludedLowercased.contains(key) else { return }
      if let existing = scoredByKey[key] {
        if existing.score > score { return }
        if existing.score == score && !prefersTermVariant(cleaned, over: existing.term) { return }
      }
      scoredByKey[key] = (cleaned, score)
    }

    // Run cheap Latin matching first and keep any matches already found if the budget expires.
    let latinEntries = buildLatinIndex(from: scrubbedText).filter {
      !trimmedTranscript.contains($0.original)
    }
    matchLatinTerms(
      entries: latinEntries, transcript: trimmedTranscript, hasBudget: hasBudget, record: record)
    if hasBudget() {
      matchChineseTerms(
        screenText: scrubbedText, transcript: trimmedTranscript, hasBudget: hasBudget,
        record: record)
    }
    if hasBudget() {
      matchCrossScriptTerms(
        entries: latinEntries, transcript: trimmedTranscript, hasBudget: hasBudget, record: record)
    }

    return scoredByKey.values
      .sorted { lhs, rhs in
        if lhs.score != rhs.score { return lhs.score > rhs.score }
        let cmp = lhs.term.localizedCaseInsensitiveCompare(rhs.term)
        return cmp != .orderedSame ? cmp == .orderedAscending : lhs.term < rhs.term
      }
      .prefix(limit)
      .map(\.term)
  }

  private static func normalizedTerm(_ raw: String) -> String? {
    let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !cleaned.isEmpty, cleaned.count <= maximumTermLength,
      !cleaned.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
    else { return nil }
    return cleaned
  }

  private static func prefersTermVariant(_ candidate: String, over existing: String) -> Bool {
    let candidateRank = identifierShapeRank(candidate)
    let existingRank = identifierShapeRank(existing)
    return candidateRank != existingRank ? candidateRank > existingRank : candidate < existing
  }

  private static func identifierShapeRank(_ term: String) -> Int {
    var rank = 0
    if term.contains(where: { $0 == "." || $0 == "_" || $0 == "-" }) { rank += 2 }
    if term.dropFirst().contains(where: \.isUppercase) { rank += 2 }
    if term.contains(where: \.isUppercase) { rank += 1 }
    return rank
  }

  static func prepareScreenText(_ snapshot: ScreenContextSnapshot) -> String {
    var parts: [String] = []
    if let title = snapshot.windowTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
      !title.isEmpty
    {
      parts.append(title)
    }
    let body =
      snapshot.isTerminal ? unwrapSoftWrappedLines(snapshot.visibleText) : snapshot.visibleText
    if !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { parts.append(body) }
    return parts.joined(separator: "\n")
  }

  /// Rejoins terminal lines where a long identifier wrapped at the right margin without indentation.
  static func unwrapSoftWrappedLines(_ text: String) -> String {
    let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
    guard lines.count > 1, let maxWidth = lines.map(\.count).max(), maxWidth >= 50 else {
      return text
    }
    var result = String(lines[0])
    for index in 1..<lines.count {
      let previous = lines[index - 1]
      let current = lines[index]
      if shouldJoinSoftWrap(previous: previous, current: current, edgeWidth: maxWidth) {
        result.append(contentsOf: current)
      } else {
        result.append("\n")
        result.append(contentsOf: current)
      }
    }
    return result
  }

  private static func shouldJoinSoftWrap(
    previous: Substring, current: Substring, edgeWidth: Int
  ) -> Bool {
    guard previous.count >= edgeWidth - 2, let last = previous.last, let first = current.first,
      isIdentifierWrapChar(last), isIdentifierWrapChar(first)
    else { return false }
    if let trailing = previous.split(whereSeparator: \.isWhitespace).last.map(String.init),
      stemWithoutKnownExtension(trailing) != trailing
    {
      return false
    }
    if last == "/" || last == "_" || last == "-" { return true }
    if last == "." { return first.isLowercase }
    if first.isLowercase || first.isNumber || first == "_" || first == "-" || first == "." {
      return true
    }
    let leadingToken = current.prefix { isIdentifierWrapChar($0) }
    return leadingToken.dropFirst().contains {
      $0.isUppercase || $0 == "_" || $0 == "." || $0 == "/"
    }
  }

  /// Masks structured PII (phones, URLs, emails, addresses) and secret assignments with spaces.
  static func scrubSensitiveContent(_ text: String) -> String {
    guard !text.isEmpty else { return text }
    var utf16 = Array(text.utf16)
    let fullRange = NSRange(location: 0, length: utf16.count)

    func mask(_ range: NSRange) {
      guard range.location != NSNotFound, range.length > 0 else { return }
      for idx in range.location..<min(range.location + range.length, utf16.count)
      where utf16[idx] != 0x0A {
        utf16[idx] = 0x20
      }
    }

    for match in secretAssignmentRegex.matches(in: text, range: fullRange) { mask(match.range) }
    let detectorRanges: [NSRange] = dataDetectorLock.withLock {
      $0?.matches(in: text, range: fullRange).map(\.range) ?? []
    }
    for range in detectorRanges { mask(range) }
    return String(utf16CodeUnits: utf16, count: utf16.count)
  }

  static func isSensitiveOrNoisyToken(_ token: String) -> Bool {
    guard token.count >= 2, token.count <= maximumTermLength, !token.hasPrefix("-"),
      !token.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
    else { return true }

    let lower = token.lowercased()
    if secretPrefixes.contains(where: { lower.hasPrefix($0) }) || token.contains("@")
      || lower.hasPrefix("http://") || lower.hasPrefix("https://")
    {
      return true
    }
    if ipv4OrDateRegex.firstMatch(
      in: token, range: NSRange(location: 0, length: (token as NSString).length)) != nil
    {
      return true
    }

    let digits = token.unicodeScalars.filter { CharacterSet.decimalDigits.contains($0) }.count
    if digits == token.count || (token.count >= 7 && Double(digits) / Double(token.count) >= 0.7) {
      return true
    }
    let hexChars = CharacterSet(charactersIn: "0123456789abcdefABCDEF-")
    if token.count >= 7 && token.unicodeScalars.allSatisfy({ hexChars.contains($0) }) {
      return true
    }

    if token.contains(".") {
      let segments = lower.split(separator: ".").map(String.init)
      if let last = segments.last, !knownFileExtensions.contains(last),
        nonFileTLDs.contains(last) || segments.first.map(nonFileTLDs.contains) == true
      {
        return true
      }
    }

    if token.count >= 18 {
      let hasKnownExtension = stemWithoutKnownExtension(token) != token
      let letters = token.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
      if !hasKnownExtension && digits >= 3 && letters >= 6,
        Double(Set(token).count) / Double(token.count) > 0.55
      {
        return true
      }
    }

    return !token.unicodeScalars.contains(where: CharacterSet.letters.contains)
  }

  // MARK: - Channel A: Chinese Pinyin Sliding Window

  private struct HanEntry {
    let id: Int
    let text: String
    let runIndex: Int
    let start: Int
    let pinyins: [String]
    let fuzzyJoined: String
  }

  private struct HanMatch {
    let text: String
    let runIndex: Int
    let diffPositions: Set<Int>
    let score: Double
  }

  private static func matchChineseTerms(
    screenText: String,
    transcript: String,
    hasBudget: () -> Bool,
    record: (String, Double) -> Void
  ) {
    let screenRuns = extractHanRuns(screenText, characterCap: maximumScreenHanCharacters)
    let transcriptRuns = extractHanRuns(transcript, characterCap: maximumTranscriptHanCharacters)
    guard !screenRuns.isEmpty, !transcriptRuns.isEmpty else { return }

    var index: [String: [HanEntry]] = [:]
    var nextID = 0
    for (runIndex, run) in screenRuns.enumerated() {
      guard hasBudget() else { return }
      let pairs = chinesePinyinPerChar(run)
      guard pairs.count >= 2 else { continue }
      for length in 2...min(4, pairs.count) {
        for start in 0...(pairs.count - length) {
          let sub = String(pairs[start..<(start + length)].map(\.char))
          guard !chineseStopwords.contains(sub), !transcript.contains(sub) else { continue }
          let pinyins = pairs[start..<(start + length)].map(\.pinyin)
          guard pinyins.allSatisfy({ !$0.isEmpty }) else { continue }
          let fuzzy = pinyins.map(fuzzyPinyin)
          let entry = HanEntry(
            id: nextID, text: sub, runIndex: runIndex, start: start,
            pinyins: pinyins, fuzzyJoined: fuzzy.joined())
          nextID += 1
          index["\(length):\(fuzzy[0].prefix(1))", default: []].append(entry)
          index["\(length):*\(fuzzy.last!.prefix(1))", default: []].append(entry)
        }
      }
    }

    var matches: [HanMatch] = []
    transcriptLoop: for run in transcriptRuns {
      guard hasBudget() else { break transcriptLoop }
      let pairs = chinesePinyinPerChar(run)
      guard pairs.count >= 2 else { continue }
      for length in 2...min(4, pairs.count) {
        for start in 0...(pairs.count - length) {
          guard hasBudget() else { break transcriptLoop }
          let sub = String(pairs[start..<(start + length)].map(\.char))
          guard !chineseStopwords.contains(sub) else { continue }
          let pinyins = pairs[start..<(start + length)].map(\.pinyin)
          guard pinyins.allSatisfy({ !$0.isEmpty }) else { continue }
          let fuzzy = pinyins.map(fuzzyPinyin)
          let joined = fuzzy.joined()
          let subChars = Array(sub)

          var seen = Set<Int>()
          let candidates =
            (index["\(length):\(fuzzy[0].prefix(1))"] ?? [])
            + (index["\(length):*\(fuzzy.last!.prefix(1))"] ?? [])
          for candidate in candidates where seen.insert(candidate.id).inserted {
            guard candidate.text != sub else { continue }
            let candChars = Array(candidate.text)
            guard isTightDifferenceWindow(subChars, candChars) else { continue }
            if length == 2
              && (sub.contains(where: chineseParticles.contains)
                || candidate.text.contains(where: chineseParticles.contains))
            {
              continue
            }

            let diffPositions = Set(
              (0..<length).compactMap { subChars[$0] != candChars[$0] ? candidate.start + $0 : nil }
            )
            guard !diffPositions.isEmpty else { continue }
            let diffBonus = Double(diffPositions.count) * 0.12

            if candidate.fuzzyJoined == joined {
              matches.append(
                HanMatch(
                  text: candidate.text, runIndex: candidate.runIndex, diffPositions: diffPositions,
                  score: 0.90 + Double(length) * 0.06 + diffBonus))
            } else if isNearHomophone(fuzzy, candidate.pinyins, length: length) {
              matches.append(
                HanMatch(
                  text: candidate.text, runIndex: candidate.runIndex, diffPositions: diffPositions,
                  score: 0.80 + Double(length) * 0.05 + diffBonus))
            }
          }
        }
      }
    }

    // Suppress overlapping boundary-straddle matches whose differing chars are already covered.
    var coveredByRun: [Int: Set<Int>] = [:]
    for match in matches.sorted(by: {
      if $0.score != $1.score { return $0.score > $1.score }
      if $0.diffPositions.count != $1.diffPositions.count {
        return $0.diffPositions.count > $1.diffPositions.count
      }
      return $0.text < $1.text
    }) {
      if match.diffPositions.isSubset(of: coveredByRun[match.runIndex] ?? []) { continue }
      coveredByRun[match.runIndex, default: []].formUnion(match.diffPositions)
      record(match.text, match.score)
    }
  }

  private static func isTightDifferenceWindow(_ lhs: [Character], _ rhs: [Character]) -> Bool {
    var start = 0
    var end = lhs.count
    while start < end && lhs[start] == rhs[start] { start += 1 }
    while end > start && lhs[end - 1] == rhs[end - 1] { end -= 1 }
    if end - start == 1 {
      if start > 0 { start -= 1 } else if end < lhs.count { end += 1 }
    }
    return start == 0 && end == lhs.count
  }

  private static func isNearHomophone(_ fuzzy: [String], _ candPinyins: [String], length: Int)
    -> Bool
  {
    var exact = 0
    var totalDiff = 0
    for idx in 0..<length {
      let candFuzzy = fuzzyPinyin(candPinyins[idx])
      if fuzzy[idx] == candFuzzy {
        exact += 1
      } else {
        if length == 2 && fuzzy[idx].first != candFuzzy.first { return false }
        totalDiff += levenshtein(fuzzy[idx], candFuzzy, maxDist: 2)
      }
    }
    return exact >= length - 1 && totalDiff <= 1
  }

  // MARK: - Channel B: Latin, Filenames, and Code Identifiers

  private struct LatinEntry {
    let original: String
    let compact: String
    let compactStem: String
    let skeleton: String
    let subtokens: [String]
  }

  private static func buildLatinIndex(from screenText: String) -> [LatinEntry] {
    let ns = screenText as NSString
    let matches = latinTokenRegex.matches(
      in: screenText, range: NSRange(location: 0, length: ns.length))
    var seen = Set<String>()
    var tokens: [String] = []

    func appendCandidate(_ raw: String) {
      let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?()[]{}<>\"'`/"))
      guard !isSensitiveOrNoisyToken(trimmed), !englishStopwords.contains(trimmed.lowercased()),
        seen.insert(trimmed).inserted
      else { return }
      tokens.append(trimmed)
    }

    for match in matches {
      let raw = ns.substring(with: match.range)
      if raw.hasPrefix("-") { continue }
      if raw.contains("/") {
        let lower = raw.lowercased()
        // Skip credential prefixes and base64-like `+`/`/` tokens rather than splitting them.
        if raw.contains("+") || secretPrefixes.contains(where: { lower.hasPrefix($0) }) {
          continue
        }
        for segment in raw.split(separator: "/") {
          appendCandidate(String(segment))
        }
        continue
      }
      appendCandidate(raw)
    }

    return tokens.map { token in
      let stem = stemWithoutKnownExtension(token)
      let compact = token.lowercased().filter { $0.isLetter || $0.isNumber }
      let compactStem = stem.lowercased().filter { $0.isLetter || $0.isNumber }
      let parts = splitIdentifierParts(stem)
      let stemmedInput = parts.isEmpty ? compactStem : parts.map(inflectionStem).joined()
      return LatinEntry(
        original: token, compact: compact, compactStem: compactStem,
        skeleton: phoneticSkeleton(stemmedInput, isPinyin: false),
        subtokens: parts.filter { $0.count >= 3 })
    }
  }

  private static func matchLatinTerms(
    entries: [LatinEntry],
    transcript: String,
    hasBudget: () -> Bool,
    record: (String, Double) -> Void
  ) {
    guard !entries.isEmpty else { return }

    var byExactKey: [String: [LatinEntry]] = [:]
    var subtokenFrequency: [String: Int] = [:]
    for entry in entries {
      byExactKey[entry.compact, default: []].append(entry)
      if entry.compactStem != entry.compact {
        byExactKey[entry.compactStem, default: []].append(entry)
      }
      for subtoken in Set(entry.subtokens) { subtokenFrequency[subtoken, default: 0] += 1 }
    }

    let ns = transcript as NSString
    let words = Array(
      transcriptLatinWordRegex.matches(
        in: transcript, range: NSRange(location: 0, length: ns.length)
      ).prefix(200).map { ns.substring(with: $0.range) }
    )
    guard !words.isEmpty else { return }

    struct TranscriptSpan {
      let raw: String
      let compact: String
      let dotNormalizedCompact: String
      let skeleton: String
      let wordCount: Int
    }

    var spans: [TranscriptSpan] = []
    for start in 0..<words.count {
      for length in 1...min(5, words.count - start) {
        let slice = words[start..<(start + length)]
        let raw = slice.joined(separator: " ")
        let compact = raw.lowercased().filter { $0.isLetter || $0.isNumber }
        guard compact.count >= 2, !englishStopwords.contains(compact) else { continue }
        let dotJoined = slice.filter { $0.lowercased() != "dot" }.joined()
          .lowercased().filter { $0.isLetter || $0.isNumber }
        let stemmedWords = slice.flatMap(splitIdentifierParts).map(inflectionStem).joined()
        spans.append(
          TranscriptSpan(
            raw: raw, compact: compact, dotNormalizedCompact: dotJoined,
            skeleton: phoneticSkeleton(
              stemmedWords.isEmpty ? compact : stemmedWords, isPinyin: false),
            wordCount: length))
      }
    }

    // Pass 1: check exact compact, stem, and spoken-dot full-compact matches before the fuzzy
    // loop so they are never starved by fuzzy comparisons or slow scrubbing on dense screens.
    for span in spans {
      var exactMatches = byExactKey[span.compact] ?? []
      if span.dotNormalizedCompact != span.compact,
        let dotMatches = byExactKey[span.dotNormalizedCompact]
      {
        exactMatches.append(
          contentsOf: dotMatches.filter { $0.compact == span.dotNormalizedCompact })
      }
      for entry in exactMatches {
        if span.wordCount == 1 && span.raw.lowercased() == entry.original.lowercased() {
          let hasDistinctiveShape =
            entry.original.dropFirst().contains(where: \.isUppercase)
            || entry.original.contains { $0.isNumber || $0 == "_" || $0 == "-" || $0 == "." }
          guard
            hasDistinctiveShape
              && identifierShapeRank(entry.original) > identifierShapeRank(span.raw)
          else { continue }
        }
        record(entry.original, 1.35)
      }
    }

    // Pass 2 (budgeted): prefix, distinctive sub-token, and fuzzy phonetic matching.
    for span in spans {
      guard hasBudget() else { return }
      for entry in entries {
        if span.compact == entry.compact || span.compact == entry.compactStem
          || (span.dotNormalizedCompact != span.compact
            && span.dotNormalizedCompact == entry.compact)
        {
          continue
        }

        if span.compact.count >= 6 && entry.compactStem.hasPrefix(span.compact) {
          record(entry.original, 0.95)
          continue
        }

        if span.wordCount == 1, span.compact.count >= 5, !englishStopwords.contains(span.compact),
          entry.subtokens.contains(span.compact), (subtokenFrequency[span.compact] ?? 0) <= 2
        {
          record(entry.original, 0.78)
          continue
        }

        let hasIdentifierShape = entry.original.contains {
          $0.isUppercase || $0.isNumber || $0 == "_" || $0 == "-" || $0 == "."
        }
        guard span.compact.count >= 4 && (entry.compactStem.count >= 5 || hasIdentifierShape)
        else { continue }

        let maxDist = entry.skeleton.count >= 6 ? 2 : 1
        let dist = levenshtein(span.skeleton, entry.skeleton, maxDist: maxDist)
        if dist <= maxDist {
          let ratio = 1.0 - Double(dist) / Double(max(span.skeleton.count, entry.skeleton.count))
          if ratio >= 0.72 {
            record(entry.original, 0.85 + ratio * 0.15)
          }
        }
      }
    }
  }

  // MARK: - Channel C: Cross-Script Multi-Syllable Transliteration

  private static func matchCrossScriptTerms(
    entries: [LatinEntry],
    transcript: String,
    hasBudget: () -> Bool,
    record: (String, Double) -> Void
  ) {
    let runs = extractHanRuns(transcript, characterCap: maximumTranscriptHanCharacters)
    guard !entries.isEmpty, !runs.isEmpty else { return }

    for run in runs {
      guard hasBudget() else { return }
      let pairs = chinesePinyinPerChar(run)
      guard pairs.count >= 2 else { continue }
      for length in 2...min(6, pairs.count) {
        for start in 0...(pairs.count - length) {
          guard hasBudget() else { return }
          let sub = String(pairs[start..<(start + length)].map(\.char))
          guard !chineseStopwords.contains(sub) else { continue }
          if length <= 3 && sub.contains(where: chineseParticles.contains) { continue }

          let pySkeleton = phoneticSkeleton(
            pairs[start..<(start + length)].map(\.pinyin).joined(), isPinyin: true)
          guard pySkeleton.count >= 5 else { continue }

          for entry in entries where entry.skeleton.count >= 5 {
            let maxLen = max(pySkeleton.count, entry.skeleton.count)
            guard Double(min(pySkeleton.count, entry.skeleton.count)) / Double(maxLen) >= 0.65
            else { continue }
            let maxDist = entry.skeleton.count >= 8 ? 3 : 2
            let dist = levenshtein(pySkeleton, entry.skeleton, maxDist: maxDist)
            let similarity = 1.0 - Double(dist) / Double(maxLen)
            if dist <= maxDist && similarity >= 0.66 {
              record(entry.original, 0.80 + similarity * 0.2)
            }
          }
        }
      }
    }
  }

  // MARK: - Phonetic & Token Utilities

  private static func isIdentifierWrapChar(_ character: Character) -> Bool {
    character.isASCII
      && (character.isLetter || character.isNumber || character == "_" || character == "-"
        || character == "." || character == "/")
  }

  private static func extractHanRuns(_ text: String, characterCap: Int) -> [String] {
    var runs: [String] = []
    var current = ""
    var total = 0
    for character in text {
      if character.unicodeScalars.count == 1, let scalar = character.unicodeScalars.first,
        (0x4E00...0x9FFF).contains(scalar.value) || (0x3400...0x4DBF).contains(scalar.value)
      {
        if total >= characterCap { break }
        current.append(character)
        total += 1
      } else {
        if current.count >= 2 { runs.append(current) }
        current = ""
      }
    }
    if current.count >= 2 { runs.append(current) }
    return runs
  }

  private static func chinesePinyinPerChar(_ text: String) -> [(char: Character, pinyin: String)] {
    let characters = Array(text)
    guard !characters.isEmpty else { return [] }
    if let latin = text.applyingTransform(.toLatin, reverse: false)?
      .applyingTransform(.stripDiacritics, reverse: false)
    {
      let syllables = latin.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
      if syllables.count == characters.count { return Array(zip(characters, syllables)) }
    }
    return characters.map { ch in
      let py =
        String(ch).applyingTransform(.toLatin, reverse: false)?
        .applyingTransform(.stripDiacritics, reverse: false)?
        .lowercased().filter(\.isLetter) ?? ""
      return (ch, py)
    }
  }

  private static func fuzzyPinyin(_ pinyin: String) -> String {
    var value = pinyin
    for (prefix, replacement) in [("zh", "z"), ("ch", "c"), ("sh", "s")]
    where value.hasPrefix(prefix) {
      value = replacement + value.dropFirst(prefix.count)
      break
    }
    if value.hasPrefix("l") { value = "n" + value.dropFirst() }
    if value.hasSuffix("ing") || value.hasSuffix("eng") || value.hasSuffix("ang") {
      value.removeLast()
    }
    return value
  }

  private static func stemWithoutKnownExtension(_ token: String) -> String {
    guard let dot = token.lastIndex(of: ".") else { return token }
    let ext = token[token.index(after: dot)...].lowercased()
    guard knownFileExtensions.contains(ext) else { return token }
    let stem = String(token[..<dot])
    return stem.isEmpty ? token : stem
  }

  private static func splitIdentifierParts(_ token: String) -> [String] {
    var parts: [String] = []
    var current = ""
    let characters = Array(token)
    for (index, character) in characters.enumerated() {
      if character == "_" || character == "-" || character == "." {
        if !current.isEmpty { parts.append(current.lowercased()) }
        current = ""
        continue
      }
      if character.isUppercase && !current.isEmpty,
        characters[index - 1].isLowercase
          || (index + 1 < characters.count && characters[index + 1].isLowercase)
      {
        parts.append(current.lowercased())
        current = String(character)
        continue
      }
      if character.isLetter || character.isNumber { current.append(character) }
    }
    if !current.isEmpty { parts.append(current.lowercased()) }
    return parts
  }

  /// Strips common English inflections (`-ing`, `-ed`, `-es`, `-s`) per sub-token so spoken
  /// variants like `Focus Elements` match `focusedElement` without loosening edit distance.
  private static func inflectionStem(_ word: String) -> String {
    if word.count >= 6, word.hasSuffix("ing") { return String(word.dropLast(3)) }
    if word.count >= 5, word.hasSuffix("ed") { return String(word.dropLast(2)) }
    if word.count >= 5, word.hasSuffix("es") { return String(word.dropLast(2)) }
    if word.count >= 4, word.hasSuffix("s"), !word.hasSuffix("ss") {
      return String(word.dropLast())
    }
    return word
  }

  private static func phoneticSkeleton(_ input: String, isPinyin: Bool) -> String {
    var value = input.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
    guard !value.isEmpty else { return "" }
    for (from, to) in (isPinyin ? pinyinPhoneticRules : latinPhoneticRules) {
      value = value.replacingOccurrences(of: from, with: to)
    }
    if !isPinyin && value.count > 3 && value.hasSuffix("e") { value.removeLast() }
    var collapsed = ""
    var previous: Character?
    for character in value where character != previous {
      collapsed.append(character)
      previous = character
    }
    return collapsed
  }

  private static func levenshtein(_ lhs: String, _ rhs: String, maxDist: Int) -> Int {
    let a = Array(lhs)
    let b = Array(rhs)
    let n = a.count
    let m = b.count
    if abs(n - m) > maxDist { return maxDist + 1 }
    if n == 0 { return m }
    if m == 0 { return n }

    var previous = Array(0...m)
    var current = Array(repeating: 0, count: m + 1)
    for i in 1...n {
      current[0] = i
      var rowMin = i
      for j in 1...m {
        let cost = a[i - 1] == b[j - 1] ? 0 : 1
        current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
        if current[j] < rowMin { rowMin = current[j] }
      }
      if rowMin > maxDist { return maxDist + 1 }
      swap(&previous, &current)
    }
    return previous[m]
  }
}
