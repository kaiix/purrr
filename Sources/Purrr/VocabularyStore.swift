import Foundation

struct VocabularyWord: Identifiable, Codable, Equatable {
  enum Source: String, Codable {
    case manual
    case confirmedEdit
    case autoAdded
  }

  let id: UUID
  var term: String
  var mishearings: [String] = []
  var source: Source
  let createdAt: Date
  var reviewedByLLM: Bool? = nil

  private enum CodingKeys: String, CodingKey {
    case id, term, mishearings, source, createdAt, reviewedByLLM
  }

  init(
    id: UUID,
    term: String,
    mishearings: [String] = [],
    source: Source,
    createdAt: Date,
    reviewedByLLM: Bool? = nil
  ) {
    self.id = id
    self.term = term
    self.mishearings = mishearings
    self.source = source
    self.createdAt = createdAt
    self.reviewedByLLM = reviewedByLLM
  }

  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    id = try values.decode(UUID.self, forKey: .id)
    term = try values.decode(String.self, forKey: .term)
    mishearings = try values.decodeIfPresent([String].self, forKey: .mishearings) ?? []
    source = try values.decode(Source.self, forKey: .source)
    createdAt = try values.decode(Date.self, forKey: .createdAt)
    reviewedByLLM = try values.decodeIfPresent(Bool.self, forKey: .reviewedByLLM)
  }

  func encode(to encoder: Encoder) throws {
    var values = encoder.container(keyedBy: CodingKeys.self)
    try values.encode(id, forKey: .id)
    try values.encode(term, forKey: .term)
    if !mishearings.isEmpty {
      try values.encode(mishearings, forKey: .mishearings)
    }
    try values.encode(source, forKey: .source)
    try values.encode(createdAt, forKey: .createdAt)
    try values.encodeIfPresent(reviewedByLLM, forKey: .reviewedByLLM)
  }
}

enum VocabularyError: LocalizedError {
  case invalidTerm
  case invalidMishearing
  case tooManyMishearings
  case mishearingIsSavedWord(String)
  case duplicateTerm
  case unreadableStorage
  case wordChanged

  var errorDescription: String? {
    switch self {
    case .invalidTerm: "Use up to 60 characters on one line."
    case .invalidMishearing: "Each “Heard as” entry needs 2–60 characters and a letter."
    case .tooManyMishearings:
      "Use up to \(VocabularyStore.maximumMishearingsPerWord) “Heard as” entries."
    case .mishearingIsSavedWord(let word): "“\(word)” is already a saved word."
    case .duplicateTerm: "Already in your vocabulary."
    case .unreadableStorage: "Couldn’t read the vocabulary file. Nothing was changed."
    case .wordChanged:
      "This word has changed. Edit it in Vocabulary."
    }
  }
}

@MainActor
final class VocabularyStore: ObservableObject {
  @Published private(set) var words: [VocabularyWord] = []
  @Published private(set) var candidates: [VocabularyCandidate] = []
  @Published private(set) var storageError: String?
  @Published private(set) var collectsEdits = true
  @Published private(set) var isReviewing = false
  @Published private(set) var reviewError: String?

  private struct Snapshot: Codable, Equatable {
    var words: [VocabularyWord] = []
    var dismissedCandidateIDs: Set<String> = []
    var collectsEdits = true
    var reviewResults: [String: VocabularyReviewDecision] = [:]

    init() {}

    private enum CodingKeys: String, CodingKey {
      case words, dismissedCandidateIDs, collectsEdits, reviewResults
    }

    init(from decoder: Decoder) throws {
      let values = try decoder.container(keyedBy: CodingKeys.self)
      words = try values.decode([VocabularyWord].self, forKey: .words)
      dismissedCandidateIDs = try values.decode(Set<String>.self, forKey: .dismissedCandidateIDs)
      collectsEdits = try values.decode(Bool.self, forKey: .collectsEdits)
      reviewResults =
        try values.decodeIfPresent([String: VocabularyReviewDecision].self, forKey: .reviewResults)
        ?? [:]
    }
  }

  private let fileURL: URL
  private var snapshot = Snapshot()
  private var observedCandidates: [VocabularyCandidate] = []
  /// Extraction is slow, and most entries are the same from one refresh to the next. Comparing an
  /// unchanged entry is much cheaper than hashing its text.
  private var candidateCache: [UUID: (entry: HistoryEntry, candidates: [VocabularyCandidate])] = [:]
  private var canWrite = true
  private var activeReviews = 0

  nonisolated static let maximumMishearingsPerWord = 8
  static let mishearingSeparators = CharacterSet(charactersIn: ",，、;；")

  private var eligibleWords: [VocabularyWord] {
    guard collectsEdits else { return [] }
    // Keep model input order independent of the newest-first display order.
    return snapshot.words.filter { $0.source != .autoAdded || $0.reviewedByLLM == true }
      .sorted { $0.term.localizedStandardCompare($1.term) == .orderedAscending }
  }

  /// The existing collection switch also controls vocabulary use during processing.
  var processingTerms: [String] {
    eligibleWords.map(\.term)
  }

  var processingMishearings: [String: [String]] {
    let eligible = eligibleWords
    let canonicalKeys = Set(eligible.map { Self.key($0.term) })
    var result: [String: [String]] = [:]
    for word in eligible where !word.mishearings.isEmpty {
      let valid = sanitizedMishearingsForProcessing(
        word.mishearings, term: word.term, canonicalKeys: canonicalKeys)
      if !valid.isEmpty {
        result[word.term] = valid
      }
    }
    return result
  }

  var unreviewedCandidates: [VocabularyCandidate] {
    guard collectsEdits else { return [] }
    return observedCandidates.filter {
      snapshot.reviewResults[$0.id] == nil && !snapshot.dismissedCandidateIDs.contains($0.id)
    }
  }

  init(storageURL: URL? = nil) {
    let root =
      storageURL
      ?? FileManager.default.urls(
        for: .applicationSupportDirectory, in: .userDomainMask
      )[0].appendingPathComponent("Purrr", isDirectory: true)
      .appendingPathComponent("Vocabulary", isDirectory: true)
    fileURL = root.appendingPathComponent("vocabulary.json")
    guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
    do {
      let decoder = JSONDecoder()
      decoder.dateDecodingStrategy = .iso8601
      snapshot = try decoder.decode(Snapshot.self, from: Data(contentsOf: fileURL))
      publish()
    } catch {
      canWrite = false
      storageError = VocabularyError.unreadableStorage.localizedDescription
    }
  }

  func refresh(from history: [HistoryEntry], collectingEdits: Bool? = nil, now: Date = Date()) {
    let activeHistory = history.filter { $0.expiresAt > now }
    var nextCache: [UUID: (entry: HistoryEntry, candidates: [VocabularyCandidate])] = [:]
    let eligibleCandidates = activeHistory.flatMap { entry -> [VocabularyCandidate] in
      let candidates =
        if let cached = candidateCache[entry.id], cached.entry == entry {
          cached.candidates
        } else {
          VocabularyCandidateExtractor.candidates(from: entry)
        }
      nextCache[entry.id] = (entry, candidates)
      return candidates
    }
    candidateCache = nextCache
    observedCandidates =
      (collectingEdits ?? collectsEdits) ? eligibleCandidates : []
    // Review evidence has the same lifetime as History, not the confirmed word list.
    let activeHistoryIDs = Set(activeHistory.map { $0.id.uuidString })
    var next = snapshot
    next.dismissedCandidateIDs = next.dismissedCandidateIDs.filter {
      activeHistoryIDs.contains(String($0.prefix(36)))
    }
    // Turning collection off hides suggestions without forgetting completed reviews.
    next.reviewResults = next.reviewResults.filter { id, decision in
      guard let proposal = eligibleCandidates.first(where: { $0.id == id }) else { return false }
      return (try? VocabularySemanticReview.validate([decision], candidates: [proposal])) != nil
    }
    if next != snapshot {
      do {
        try save(next)
        return
      } catch {
        // Keep readable history available even when metadata cleanup cannot be saved.
      }
    }
    publishCandidates()
  }

  func setCollectsEdits(_ enabled: Bool) throws {
    var next = snapshot
    next.collectsEdits = enabled
    try save(next)
  }

  func add(_ term: String) throws {
    try add(term, source: .manual, candidateID: nil)
  }

  func confirm(_ candidate: VocabularyCandidate, term: String) throws {
    let cleaned = try validatedTerm(term)
    let existingTerms = Set(words.map { Self.key($0.term) })
    // Compare against the raw observed candidate rather than the published suggestion, whose
    // `correctedTerm` may already have been expanded by semantic review (e.g. "auday" -> "auday Pro").
    let rawCandidate = observedCandidates.first { $0.id == candidate.id } ?? candidate
    let mishearings =
      learnedMishearing(from: rawCandidate, forTerm: cleaned, existingTerms: existingTerms).map {
        [$0]
      } ?? []
    try add(
      cleaned, mishearings: mishearings, source: .confirmedEdit, candidateID: candidate.id,
      reviewed: candidate.isSemanticallyReviewed)
  }

  func beginReview() {
    activeReviews += 1
    isReviewing = true
    reviewError = nil
  }

  func finishReview(error: String? = nil) {
    activeReviews = max(0, activeReviews - 1)
    isReviewing = activeReviews > 0
    if let error { reviewError = error }
  }

  /// Raw diffs cannot enter automatic collection without explicit semantic decisions.
  func applyReview(
    _ decisions: [VocabularyReviewDecision], proposals: [VocabularyCandidate],
    automaticallyAdd: Bool, now: Date = Date()
  ) throws -> [VocabularyWord] {
    guard collectsEdits else { return [] }
    try VocabularySemanticReview.validate(decisions, candidates: proposals)
    var next = snapshot
    var approved: [(proposal: VocabularyCandidate, term: String)] = []
    for decision in decisions {
      guard let proposal = proposals.first(where: { $0.id == decision.candidateID }),
        observedCandidates.contains(proposal),
        !snapshot.dismissedCandidateIDs.contains(proposal.id)
      else { continue }
      next.reviewResults[proposal.id] = decision
      if decision.action == .termCorrection, let term = decision.term {
        approved.append((proposal, term))
      }
    }
    var existing = Set(words.map { Self.key($0.term) })
    var added: [VocabularyWord] = []
    for (proposal, approvedTerm) in automaticallyAdd ? approved : [] {
      let key = Self.key(approvedTerm)
      if existing.contains(key) {
        if let index = next.words.firstIndex(where: { Self.key($0.term) == key }),
          next.words[index].source != .autoAdded || next.words[index].reviewedByLLM == true,
          let mishearing = learnedMishearing(
            from: proposal, forTerm: next.words[index].term, existingTerms: existing),
          next.words[index].mishearings.count < Self.maximumMishearingsPerWord,
          !next.words[index].mishearings.contains(where: { Self.key($0) == Self.key(mishearing) })
        {
          next.words[index].mishearings.append(mishearing)
          next.dismissedCandidateIDs.insert(proposal.id)
          if let addedIndex = added.firstIndex(where: { $0.id == next.words[index].id }) {
            added[addedIndex] = next.words[index]
          }
        } else if added.contains(where: { Self.key($0.term) == key }) {
          // Suppress duplicate evidence in the same batch as a newly added word.
          next.dismissedCandidateIDs.insert(proposal.id)
        }
        continue
      }
      let term = try validatedTerm(approvedTerm)
      let mishearings =
        learnedMishearing(from: proposal, forTerm: term, existingTerms: existing).map { [$0] }
        ?? []
      pruneMishearing(matchingKey: key, in: &next.words)
      let word = VocabularyWord(
        id: UUID(), term: term, mishearings: mishearings, source: .autoAdded, createdAt: now,
        reviewedByLLM: true)
      added.append(word)
      next.words.append(word)
      existing.insert(key)
      next.dismissedCandidateIDs.insert(proposal.id)
    }
    guard next != snapshot else { return [] }
    // Persist every successful decision, even when no word is accepted or newly added.
    // Publishing only after the atomic save leaves failed attempts retryable.
    try save(next)
    return added
  }

  func undoAutoAdded(_ added: [VocabularyWord]) throws {
    guard !added.isEmpty else { return }
    // Never delete another word or a spelling the user has edited in the meantime. Ignore
    // automatic mishearing additions so a follow-up batch cannot break Undo.
    guard
      added.allSatisfy({ original in
        original.source == .autoAdded
          && words.contains {
            $0.id == original.id && $0.source == .autoAdded && $0.term == original.term
          }
      })
    else {
      throw VocabularyError.wordChanged
    }
    let ids = Set(added.map(\.id))
    var next = snapshot
    next.words.removeAll { ids.contains($0.id) }
    // Keep dismissed edit IDs so the same evidence cannot immediately add them again.
    try save(next)
  }

  func update(_ word: VocabularyWord, term: String, mishearings: [String]? = nil) throws {
    let cleaned = try validatedTerm(term, excluding: word.id)
    let otherTerms = Set(words.filter { $0.id != word.id }.map { Self.key($0.term) })
    let updatedMishearings: [String]
    if let mishearings {
      updatedMishearings = try validatedMishearings(
        mishearings, forTerm: cleaned, otherTerms: otherTerms)
    } else {
      updatedMishearings = word.mishearings.filter { Self.key($0) != Self.key(cleaned) }
    }
    var next = snapshot
    guard let index = next.words.firstIndex(where: { $0.id == word.id }) else { return }
    pruneMishearing(matchingKey: Self.key(cleaned), in: &next.words, excludingID: word.id)
    next.words[index].term = cleaned
    next.words[index].mishearings = updatedMishearings
    if word.source == .autoAdded && word.reviewedByLLM != true {
      // Explicitly saving a legacy spelling is a manual confirmation, not LLM approval.
      next.words[index].source = .manual
    }
    try save(next)
  }

  func delete(_ word: VocabularyWord) throws {
    var next = snapshot
    next.words.removeAll { $0.id == word.id }
    try save(next)
  }

  func dismiss(_ candidate: VocabularyCandidate) throws {
    var next = snapshot
    next.dismissedCandidateIDs.insert(candidate.id)
    try save(next)
  }

  private func add(
    _ term: String, mishearings: [String] = [], source: VocabularyWord.Source,
    candidateID: String?, reviewed: Bool? = nil
  ) throws {
    let cleaned = try validatedTerm(term)
    let otherTerms = Set(words.map { Self.key($0.term) })
    let cleanedMishearings = try validatedMishearings(
      mishearings, forTerm: cleaned, otherTerms: otherTerms)
    var next = snapshot
    pruneMishearing(matchingKey: Self.key(cleaned), in: &next.words)
    next.words.append(
      VocabularyWord(
        id: UUID(), term: cleaned, mishearings: cleanedMishearings, source: source,
        createdAt: Date(), reviewedByLLM: reviewed))
    if let candidateID { next.dismissedCandidateIDs.insert(candidateID) }
    try save(next)
  }

  /// Splits user input separated by ASCII/CJK commas, Chinese list commas, or semicolons.
  static func parseMishearings(_ text: String) -> [String] {
    text.components(separatedBy: mishearingSeparators)
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
  }

  private func validatedMishearings(
    _ values: [String], forTerm term: String, otherTerms: Set<String>
  ) throws -> [String] {
    let termKey = Self.key(term)
    var result: [String] = []
    var seen = Set<String>()
    for value in values {
      let cleaned = try validatedMishearing(value)
      let key = Self.key(cleaned)
      // Silently drop an entry matching the word's own spelling (e.g. when renaming a word to
      // one of its previous mishearings).
      guard key != termKey else { continue }
      guard !otherTerms.contains(key) else {
        throw VocabularyError.mishearingIsSavedWord(cleaned)
      }
      guard seen.insert(key).inserted else { continue }
      guard result.count < Self.maximumMishearingsPerWord else {
        throw VocabularyError.tooManyMishearings
      }
      result.append(cleaned)
    }
    return result
  }

  private func validatedMishearing(_ value: String) throws -> String {
    let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
      .precomposedStringWithCanonicalMapping
    guard (2...60).contains(cleaned.count),
      cleaned.contains(where: \.isLetter),
      !cleaned.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
      !cleaned.unicodeScalars.contains(where: { Self.mishearingSeparators.contains($0) })
    else { throw VocabularyError.invalidMishearing }
    return cleaned
  }

  private func sanitizedMishearingsForProcessing(
    _ values: [String], term: String, canonicalKeys: Set<String>
  ) -> [String] {
    let termKey = Self.key(term)
    var result: [String] = []
    var seen = Set<String>()
    for value in values {
      guard let cleaned = try? validatedMishearing(value) else { continue }
      let key = Self.key(cleaned)
      guard key != termKey, !canonicalKeys.contains(key), seen.insert(key).inserted else {
        continue
      }
      result.append(cleaned)
      if result.count == Self.maximumMishearingsPerWord { break }
    }
    return result
  }

  private func pruneMishearing(
    matchingKey key: String, in words: inout [VocabularyWord], excludingID: UUID? = nil
  ) {
    for index in words.indices where words[index].id != excludingID {
      words[index].mishearings.removeAll { Self.key($0) == key }
    }
  }

  private func learnedMishearing(
    from candidate: VocabularyCandidate, forTerm term: String, existingTerms: Set<String>
  ) -> String? {
    // Only record the observed fragment when it maps to the full canonical term, not a partial
    // piece of a multi-word expansion (such as "Audey" -> "auday Pro").
    guard Self.key(candidate.correctedTerm) == Self.key(term),
      let cleaned = try? validatedMishearing(candidate.originalTerm),
      Self.key(cleaned) != Self.key(term),
      !existingTerms.contains(Self.key(cleaned))
    else { return nil }
    return cleaned
  }

  private func validatedTerm(_ term: String, excluding id: UUID? = nil) throws -> String {
    let cleaned = term.trimmingCharacters(in: .whitespacesAndNewlines)
      .precomposedStringWithCanonicalMapping
    guard !cleaned.isEmpty, cleaned.count <= 60,
      !cleaned.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
    else { throw VocabularyError.invalidTerm }
    guard !words.contains(where: { $0.id != id && Self.key($0.term) == Self.key(cleaned) }) else {
      throw VocabularyError.duplicateTerm
    }
    return cleaned
  }

  static func key(_ term: String) -> String {
    term.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
  }

  private func save(_ next: Snapshot) throws {
    guard canWrite else { throw VocabularyError.unreadableStorage }
    do {
      let encoder = JSONEncoder()
      encoder.dateEncodingStrategy = .iso8601
      encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
      let data = try encoder.encode(next)
      try FileManager.default.createDirectory(
        at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
      )
      try data.write(to: fileURL, options: .atomic)
      snapshot = next
      storageError = nil
      publish()
    } catch {
      storageError = "Couldn’t save vocabulary. \(error.localizedDescription)"
      throw error
    }
  }

  private func publish() {
    // Saved dates have second precision. Newer insertions win when timestamps tie.
    words = snapshot.words.reversed().sorted { $0.createdAt > $1.createdAt }
    collectsEdits = snapshot.collectsEdits
    publishCandidates()
  }

  private func publishCandidates() {
    let existing = Set(words.map { Self.key($0.term) })
    candidates =
      collectsEdits
      ? observedCandidates.compactMap { proposal in
        guard !snapshot.dismissedCandidateIDs.contains(proposal.id),
          let decision = snapshot.reviewResults[proposal.id], decision.action != .ordinaryEdit
        else { return nil }
        let term = decision.term ?? proposal.correctedTerm
        guard !existing.contains(Self.key(term)) else { return nil }
        var reviewed = proposal
        reviewed.correctedTerm = term
        reviewed.isSemanticallyReviewed = decision.action == .termCorrection
        return reviewed
      } : []
  }
}
