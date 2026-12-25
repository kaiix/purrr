import Foundation
import XCTest

@testable import Purrr

final class VocabularyTests: XCTestCase {
  func testLocalizedCorrectionsIncludeUnseenSpellingsAndSplitWords() {
    for original in ["AllDay", "all day", "aw day"] {
      let candidates = VocabularyCandidateExtractor.candidates(
        from: entry(before: "Please open the \(original) app.", after: "Please open the auday app.")
      )
      XCTAssertEqual(candidates.map(\.originalTerm), [original])
      XCTAssertEqual(candidates.map(\.correctedTerm), ["auday"])
    }
    let candidates = VocabularyCandidateExtractor.candidates(
      from: entry(before: "你知道 TypeList 吗？", after: "你知道 typeless 吗？")
    )
    XCTAssertEqual(candidates.map(\.correctedTerm), ["typeless"])
  }

  func testTwoIndependentCorrectionsStaySeparate() {
    let candidates = VocabularyCandidateExtractor.candidates(
      from: entry(
        before: "Open TypeList and then launch AllDay please.",
        after: "Open typeless and then launch auday please."
      )
    )
    XCTAssertEqual(candidates.map(\.correctedTerm), ["typeless", "auday"])
  }

  func testCorrectionSurvivesTextTypedAroundTheDictation() {
    let candidates = VocabularyCandidateExtractor.candidates(
      from: entry(
        before: "Please open the TypeList settings.",
        after: "Please open the typeless settings. Then compare every shortcut listed there with "
          + "our own defaults, and write down which of them conflict on a fresh install."))
    XCTAssertEqual(candidates.map(\.correctedTerm), ["typeless"])
  }

  func testNamesWithDigitsAndDotsReachSemanticReview() {
    for (before, after) in [("Kates", "K8s"), ("note jazz", "Node.js")] {
      let candidates = VocabularyCandidateExtractor.candidates(
        from: entry(before: "Deploy the \(before) service.", after: "Deploy the \(after) service."))
      XCTAssertEqual(candidates.map(\.correctedTerm), [after])
    }
  }

  func testPunctuatedRecognitionFragmentsReachSemanticReview() throws {
    for mode in SessionMode.allCases {
      for original in ["IPM、iOS Device", "IPM, iOS Device", "IPM. iOS Device"] {
        var revision = entry(
          before: "\(original) 和 iDevice 的对比。",
          after: "appium-ios-device 和 IDevice 的对比。")
        revision.mode = mode

        let proposals = VocabularyCandidateExtractor.candidates(from: revision)
        XCTAssertEqual(proposals.count, 1, "Missing candidate for \(original)")
        let proposal = try XCTUnwrap(proposals.first)
        XCTAssertEqual(proposal.originalTerm, original)
        XCTAssertEqual(proposal.correctedTerm, "appium-ios-device")
        XCTAssertTrue(proposal.originalContext.contains(original))
        XCTAssertTrue(proposal.correctedContext.contains("appium-ios-device"))
        XCTAssertFalse(proposal.isSemanticallyReviewed)
      }
    }
  }

  func testFormattingAdditionsDeletionsAndNumbersAreNotVocabulary() {
    let changes = [
      ("Pronoun Gender is useful.", "pronoun gender is useful!"),
      ("Open the app.", "Open  the app."),
      ("Open the app.", "Please open the app."),
      ("Please open the app.", "Open the app."),
      ("Set it to 123 today.", "Set it to 456 today."),
      ("Open /tmp/TypeList now.", "Open /tmp/typeless now."),
      ("Open /tmp/Type List now.", "Open typeless now."),
      ("Open https://TypeList.example now.", "Open typeless now."),
      ("Open TypeList/example now.", "Open typeless now."),
      ("Open Type_List now.", "Open typeless now."),
      ("Open TypeList now.", "Open type,list now."),
      ("Open Type\nList now.", "Open typeless now."),
      ("Open TypeList now.", "Open very\nnice now."),
    ]
    for (before, after) in changes {
      XCTAssertTrue(
        VocabularyCandidateExtractor.candidates(from: entry(before: before, after: after)).isEmpty,
        "Unexpected candidate for \(before) -> \(after)"
      )
    }
  }

  func testUnconfirmedAndLongRewritesAreExcludedInBothModes() {
    var value = entry(before: "Open TypeList please.", after: "Open typeless please.")
    value.submissionState = .unknown
    for mode in SessionMode.allCases {
      value.mode = mode
      XCTAssertTrue(VocabularyCandidateExtractor.candidates(from: value).isEmpty)
    }

    let before = Array(repeating: "before", count: 513).joined(separator: " ")
    let after = Array(repeating: "after", count: 513).joined(separator: " ")
    XCTAssertTrue(
      VocabularyCandidateExtractor.candidates(from: entry(before: before, after: after)).isEmpty)
  }

  func testNameJoiningAndSplittingReachSemanticReviewInBothModes() throws {
    for mode in SessionMode.allCases {
      for (before, after) in [("Open Router", "OpenRouter"), ("OpenRouter", "Open Router")] {
        var value = entry(
          before: "Could you test which \(before) providers are usable?",
          after: "Could you test which \(after) providers are usable?")
        value.mode = mode
        value.rawTranscript = "A different source-language transcript"
        let proposals = VocabularyCandidateExtractor.candidates(from: value)
        XCTAssertEqual(proposals.map(\.originalTerm), [before])
        XCTAssertEqual(proposals.map(\.correctedTerm), [after])
        XCTAssertFalse(try XCTUnwrap(proposals.first).isSemanticallyReviewed)
        value.submittedText = value.processedText
        XCTAssertTrue(VocabularyCandidateExtractor.candidates(from: value).isEmpty)
      }
    }
  }

  @MainActor
  func testWordsPreserveSpellingPersistAndRejectDuplicateVariants() throws {
    let root = temporaryStorage()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = VocabularyStore(storageURL: root)
    try store.add("  auday  ")
    try store.add("Pronoun Gender")
    XCTAssertThrowsError(try store.add("AUDAY"))
    XCTAssertThrowsError(try store.add("pronoun   gender"))
    XCTAssertThrowsError(try store.add("two\nlines"))
    XCTAssertEqual(store.words.count, 2)

    let word = try XCTUnwrap(store.words.first { $0.term == "auday" })
    try store.update(word, term: "Auday")
    let reloaded = VocabularyStore(storageURL: root)
    XCTAssertEqual(Set(reloaded.words.map(\.term)), ["Auday", "Pronoun Gender"])
    try reloaded.delete(try XCTUnwrap(reloaded.words.first { $0.term == "Auday" }))
    XCTAssertEqual(VocabularyStore(storageURL: root).words.map(\.term), ["Pronoun Gender"])
  }

  @MainActor
  func testWordsAreNewestFirstWithoutReorderingProcessingVocabulary() throws {
    let root = temporaryStorage()
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let json = """
      {
        "words": [
          {"id":"00000000-0000-0000-0000-000000000001","term":"Orbit","source":"manual","createdAt":"2026-10-17T08:00:00Z"},
          {"id":"00000000-0000-0000-0000-000000000002","term":"Zed","source":"manual","createdAt":"2026-10-17T10:00:00Z"},
          {"id":"00000000-0000-0000-0000-000000000003","term":"Beta","source":"autoAdded","createdAt":"2026-10-17T09:00:00Z","reviewedByLLM":true},
          {"id":"00000000-0000-0000-0000-000000000004","term":"Alpha","source":"manual","createdAt":"2026-10-17T09:00:00Z"}
        ],
        "dismissedCandidateIDs": [],
        "collectsEdits": true
      }
      """
    try Data(json.utf8).write(to: root.appendingPathComponent("vocabulary.json"))

    let store = VocabularyStore(storageURL: root)
    XCTAssertEqual(store.words.map(\.term), ["Zed", "Alpha", "Beta", "Orbit"])
    XCTAssertEqual(store.processingTerms, ["Alpha", "Beta", "Orbit", "Zed"])

    try store.update(try XCTUnwrap(store.words.first { $0.term == "Orbit" }), term: "Aardvark")
    XCTAssertEqual(store.words.map(\.term), ["Zed", "Alpha", "Beta", "Aardvark"])

    let reloaded = VocabularyStore(storageURL: root)
    XCTAssertEqual(reloaded.words.map(\.term), ["Zed", "Alpha", "Beta", "Aardvark"])
    _ = try reviewAndCollect(
      reloaded, entry: entry(before: "Open the Novah app.", after: "Open the Nova app."),
      now: Date(timeIntervalSince1970: 2_000_000_001))
    XCTAssertEqual(reloaded.words.map(\.term), ["Nova", "Zed", "Alpha", "Beta", "Aardvark"])
    XCTAssertEqual(reloaded.processingTerms, ["Aardvark", "Alpha", "Beta", "Nova", "Zed"])
    XCTAssertEqual(
      VocabularyStore(storageURL: root).words.map(\.term),
      ["Nova", "Zed", "Alpha", "Beta", "Aardvark"])
  }

  @MainActor
  func testOlderHistoryRequiresConfirmationAndDismissalSurvivesReload() throws {
    let root = temporaryStorage()
    defer { try? FileManager.default.removeItem(at: root) }
    let revision = entry(before: "Open TypeList please.", after: "Open typeless please.")
    let store = VocabularyStore(storageURL: root)
    store.refresh(from: [revision], now: Date(timeIntervalSince1970: 2_000_000_001))
    XCTAssertTrue(store.words.isEmpty)
    let candidate = try XCTUnwrap(store.unreviewedCandidates.first)
    XCTAssertFalse(candidate.id.contains("TypeList"))
    XCTAssertFalse(candidate.id.contains("typeless"))
    try store.dismiss(candidate)

    let reloaded = VocabularyStore(storageURL: root)
    reloaded.refresh(from: [revision], now: Date(timeIntervalSince1970: 2_000_000_001))
    XCTAssertTrue(reloaded.candidates.isEmpty)

    let other = entry(before: "Please open aw day now.", after: "Please open auday now.")
    reloaded.refresh(from: [revision, other], now: Date(timeIntervalSince1970: 2_000_000_001))
    try reloaded.confirm(try XCTUnwrap(reloaded.unreviewedCandidates.first), term: "auday")
    XCTAssertEqual(reloaded.words.map(\.term), ["auday"])
    XCTAssertEqual(reloaded.words.first?.source, .confirmedEdit)
    XCTAssertTrue(reloaded.candidates.isEmpty)
  }

  @MainActor
  func testExpiredEvidenceDoesNotDeleteWordsAndReviewTogglePersists() throws {
    let root = temporaryStorage()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = VocabularyStore(storageURL: root)
    try store.add("auday")
    let revision = entry(before: "Open TypeList please.", after: "Open typeless please.")
    store.refresh(from: [revision], now: Date(timeIntervalSince1970: 2_000_000_001))
    try store.setCollectsEdits(false)
    XCTAssertTrue(store.candidates.isEmpty)
    XCTAssertFalse(VocabularyStore(storageURL: root).collectsEdits)
    try store.setCollectsEdits(true)
    store.refresh(from: [revision], now: Date(timeIntervalSince1970: 2_000_000_001))
    XCTAssertEqual(store.unreviewedCandidates.count, 1)
    store.refresh(from: [revision], now: Date(timeIntervalSince1970: 2_000_000_000 + 24 * 60 * 60))
    XCTAssertTrue(store.candidates.isEmpty)
    XCTAssertEqual(store.words.map(\.term), ["auday"])
  }

  @MainActor
  func testCorruptStorageIsNotSilentlyOverwritten() throws {
    let root = temporaryStorage()
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let file = root.appendingPathComponent("vocabulary.json")
    let corrupt = Data("not valid JSON".utf8)
    try corrupt.write(to: file)
    let store = VocabularyStore(storageURL: root)
    XCTAssertThrowsError(try store.add("auday"))
    XCTAssertEqual(try Data(contentsOf: file), corrupt)
    XCTAssertTrue(store.words.isEmpty)
  }

  @MainActor
  func testLiveEditsAutoAddOnceAndUndoSuppressesTheSameEvidence() throws {
    let root = temporaryStorage()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = VocabularyStore(storageURL: root)
    try store.add("PostgreSQL")
    let revision = entry(
      before: "Open TypeList and then launch AllDay please.",
      after: "Open typeless and then launch auday please."
    )
    let now = Date(timeIntervalSince1970: 2_000_000_001)
    store.refresh(from: [revision], now: now)
    XCTAssertEqual(
      store.words.map(\.term), ["PostgreSQL"], "History refresh must not auto-add old edits")

    let added = try reviewAndCollect(store, entry: revision, now: now)
    XCTAssertEqual(added.map(\.term), ["typeless", "auday"])
    XCTAssertTrue(added.allSatisfy { $0.source == .autoAdded })
    XCTAssertEqual(Set(store.processingTerms), ["PostgreSQL", "typeless", "auday"])
    XCTAssertEqual(VocabularyStore(storageURL: root).words.count, 3)
    XCTAssertTrue(try reviewAndCollect(store, entry: revision, now: now).isEmpty)

    try store.undoAutoAdded(added)
    let reloaded = VocabularyStore(storageURL: root)
    reloaded.refresh(from: [revision], now: now)
    XCTAssertEqual(reloaded.words.map(\.term), ["PostgreSQL"])
    XCTAssertTrue(reloaded.candidates.isEmpty)
    XCTAssertTrue(try reviewAndCollect(reloaded, entry: revision, now: now).isEmpty)
  }

  @MainActor
  func testAutoCollectionRespectsTheToggleEligibilityAndExistingSpelling() throws {
    let root = temporaryStorage()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = VocabularyStore(storageURL: root)
    let now = Date(timeIntervalSince1970: 2_000_000_001)
    var revision = entry(before: "Open TypeList please.", after: "Open typeless please.")
    try store.setCollectsEdits(false)
    XCTAssertTrue(try reviewAndCollect(store, entry: revision, now: now).isEmpty)
    try store.setCollectsEdits(true)
    revision.submissionState = .unknown
    XCTAssertTrue(try reviewAndCollect(store, entry: revision, now: now).isEmpty)
    revision.submissionState = .confirmed
    XCTAssertTrue(
      try reviewAndCollect(store, entry: revision, now: now.addingTimeInterval(86_400)).isEmpty)
    try store.add("Typeless")
    XCTAssertTrue(try reviewAndCollect(store, entry: revision, now: now).isEmpty)
    XCTAssertEqual(store.words.first?.term, "Typeless")
    XCTAssertEqual(store.words.first?.source, .manual)
  }

  @MainActor
  func testUndoPreservesWordsEditedAfterAutomaticCollection() throws {
    let root = temporaryStorage()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = VocabularyStore(storageURL: root)
    let added = try reviewAndCollect(
      store,
      entry: entry(
        before: "Open TypeList and then launch AllDay please.",
        after: "Open typeless and then launch auday please."
      ), now: Date(timeIntervalSince1970: 2_000_000_001)
    )
    try store.update(try XCTUnwrap(added.first), term: "Typeless App")
    XCTAssertThrowsError(try store.undoAutoAdded(added))
    XCTAssertEqual(Set(store.words.map(\.term)), ["Typeless App", "auday"])
  }

  @MainActor
  func testAutomaticCollectionDoesNotPublishWordsWhenSavingFails() throws {
    let root = temporaryStorage()
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let blocked = root.appendingPathComponent("not-a-directory")
    try Data("occupied".utf8).write(to: blocked)
    let store = VocabularyStore(storageURL: blocked)
    XCTAssertThrowsError(
      try reviewAndCollect(
        store,
        entry: entry(before: "Open TypeList please.", after: "Open typeless please."),
        now: Date(timeIntervalSince1970: 2_000_000_001)
      )
    )
    XCTAssertTrue(store.words.isEmpty)
    XCTAssertNotNil(store.storageError)
    XCTAssertFalse(store.unreviewedCandidates.isEmpty, "Failed saves must remain retryable")
    XCTAssertTrue(store.candidates.isEmpty)
  }

  @MainActor
  func testMishearingsPersistValidateEditAndRespectEligibility() throws {
    let root = temporaryStorage()
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let legacyJSON = """
      {
        "words": [
          {"id":"00000000-0000-0000-0000-000000000001","term":"Legacy","source":"autoAdded","createdAt":"2026-10-17T08:00:00Z","mishearings":["Leggy"]},
          {"id":"00000000-0000-0000-0000-000000000002","term":"Orbit","source":"manual","createdAt":"2026-10-17T09:00:00Z"}
        ],
        "dismissedCandidateIDs": [],
        "collectsEdits": true
      }
      """
    try Data(legacyJSON.utf8).write(to: root.appendingPathComponent("vocabulary.json"))

    let store = VocabularyStore(storageURL: root)
    XCTAssertEqual(store.words.first { $0.term == "Orbit" }?.mishearings, [])
    XCTAssertTrue(
      store.processingMishearings.isEmpty,
      "Unchecked legacy auto-added words must not leak mishearings into requests")

    try store.add("Rex")
    let rex = try XCTUnwrap(store.words.first { $0.term == "Rex" })
    let parsed = VocabularyStore.parseMishearings(" 拉斯、瑞克斯；雷克斯, 拉斯； ")
    XCTAssertEqual(parsed, ["拉斯", "瑞克斯", "雷克斯", "拉斯"])

    try store.update(rex, term: "Rex", mishearings: parsed)
    XCTAssertEqual(
      store.words.first { $0.id == rex.id }?.mishearings, ["拉斯", "瑞克斯", "雷克斯"])
    XCTAssertEqual(store.processingMishearings, ["Rex": ["拉斯", "瑞克斯", "雷克斯"]])

    let reloaded = VocabularyStore(storageURL: root)
    XCTAssertEqual(reloaded.processingMishearings, ["Rex": ["拉斯", "瑞克斯", "雷克斯"]])
    try reloaded.setCollectsEdits(false)
    XCTAssertTrue(reloaded.processingMishearings.isEmpty)
    try reloaded.setCollectsEdits(true)

    let savedRex = try XCTUnwrap(reloaded.words.first { $0.id == rex.id })
    XCTAssertThrowsError(try reloaded.update(savedRex, term: "Rex", mishearings: ["a"]))
    XCTAssertThrowsError(try reloaded.update(savedRex, term: "Rex", mishearings: ["123"]))
    XCTAssertThrowsError(try reloaded.update(savedRex, term: "Rex", mishearings: ["bad\nline"]))
    XCTAssertThrowsError(try reloaded.update(savedRex, term: "Rex", mishearings: ["Ray, Ks"]))
    XCTAssertThrowsError(try reloaded.update(savedRex, term: "Rex", mishearings: ["Orbit"]))
    XCTAssertThrowsError(
      try reloaded.update(
        savedRex, term: "Rex",
        mishearings: ["h1", "h2", "h3", "h4", "h5", "h6", "h7", "h8", "h9"]))

    // Adding a word matching another word's mishearing prunes the conflicting mishearing.
    try reloaded.add("雷克斯")
    XCTAssertEqual(reloaded.words.first { $0.id == rex.id }?.mishearings, ["拉斯", "瑞克斯"])

    // Renaming a word through the UI path (with an explicit mishearings list that still contains
    // the new spelling) drops the now-redundant entry cleanly instead of failing.
    let updatedRex = try XCTUnwrap(reloaded.words.first { $0.id == rex.id })
    try reloaded.update(updatedRex, term: "拉斯", mishearings: ["拉斯", "瑞克斯"])
    XCTAssertEqual(reloaded.words.first { $0.id == rex.id }?.mishearings, ["瑞克斯"])

    // Clearing mishearings omits the field from persisted JSON.
    let renamed = try XCTUnwrap(reloaded.words.first { $0.id == rex.id })
    try reloaded.update(renamed, term: "Rex", mishearings: [])
    let diskJSON = try String(
      contentsOf: root.appendingPathComponent("vocabulary.json"), encoding: .utf8)
    XCTAssertEqual(diskJSON.components(separatedBy: "\"mishearings\"").count - 1, 1)

    // Hand-edited files with over-cap or conflicting mishearings are sanitized before processing.
    let overCapJSON = """
      {
        "words": [
          {"id":"00000000-0000-0000-0000-000000000010","term":"Orbit","source":"manual","createdAt":"2026-10-17T08:00:00Z"},
          {"id":"00000000-0000-0000-0000-000000000011","term":"Rex","source":"manual","createdAt":"2026-10-17T09:00:00Z","mishearings":["Orbit","a","m1","m2","m3","m4","m5","m6","m7","m8","m9"]}
        ],
        "dismissedCandidateIDs": [],
        "collectsEdits": true
      }
      """
    try Data(overCapJSON.utf8).write(to: root.appendingPathComponent("vocabulary.json"))
    let sanitized = VocabularyStore(storageURL: root)
    XCTAssertEqual(
      sanitized.processingMishearings,
      ["Rex": ["m1", "m2", "m3", "m4", "m5", "m6", "m7", "m8"]])
  }

  @MainActor
  func testApprovedEditsLearnMishearingsForNewAndExistingWordsSafely() throws {
    let root = temporaryStorage()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = VocabularyStore(storageURL: root)
    let now = Date(timeIntervalSince1970: 2_000_000_001)

    // Cross-script edit auto-adds canonical term along with its observed mishearing.
    let first = entry(before: "帮我打开 拉斯 终端", after: "帮我打开 Rex 终端")
    let added = try reviewAndCollect(store, entry: first, now: now)
    XCTAssertEqual(added.map(\.term), ["Rex"])
    XCTAssertEqual(added.first?.mishearings, ["拉斯"])
    XCTAssertEqual(store.processingMishearings, ["Rex": ["拉斯"]])

    // A later approved edit for an existing word appends the new mishearing without duplicating
    // and without breaking Undo for the original auto-added notice.
    let second = entry(before: "帮我打开 瑞克斯 终端", after: "帮我打开 Rex 终端")
    let secondAdded = try reviewAndCollect(store, entry: second, now: now)
    XCTAssertTrue(secondAdded.isEmpty)
    XCTAssertEqual(store.words.count, 1)
    XCTAssertEqual(store.words.first?.mishearings, ["拉斯", "瑞克斯"])

    // Manual Check (automaticallyAdd == false) must not mutate existing words.
    let third = entry(before: "帮我打开 雷克斯 终端", after: "帮我打开 Rex 终端")
    store.refresh(from: [first, second, third], now: now)
    let thirdProposals = store.unreviewedCandidates
    _ = try store.applyReview(
      thirdProposals.map {
        VocabularyReviewDecision(candidateID: $0.id, action: .termCorrection, term: "Rex")
      },
      proposals: thirdProposals, automaticallyAdd: false, now: now)
    XCTAssertEqual(store.words.first?.mishearings, ["拉斯", "瑞克斯"])

    // Undo still works on the original `added` snapshot even after a later batch appended "瑞克斯".
    try store.undoAutoAdded(added)
    XCTAssertNil(store.words.first { $0.term == "Rex" })

    // Multi-word expansion ("Audey" -> "auday Pro") must not store partial "Audey" via auto-add
    // OR via confirming a published suggestion from manual Check.
    let expanded = entry(before: "Open Audey Pro please", after: "Open auday Pro please")
    store.refresh(from: [expanded], now: now)
    let expandedProposals = store.unreviewedCandidates
    _ = try store.applyReview(
      expandedProposals.map {
        VocabularyReviewDecision(candidateID: $0.id, action: .termCorrection, term: "auday Pro")
      },
      proposals: expandedProposals, automaticallyAdd: false, now: now)
    let publishedSuggestion = try XCTUnwrap(store.candidates.first)
    XCTAssertEqual(publishedSuggestion.correctedTerm, "auday Pro")
    try store.confirm(publishedSuggestion, term: publishedSuggestion.correctedTerm)
    XCTAssertEqual(store.words.first { $0.term == "auday Pro" }?.mishearings, [])

    // Punctuated recognition fragments containing a separator are not saved as mishearings.
    let punctuated = entry(before: "Open Ray, Ks now", after: "Open Rayx now")
    let punctuatedAdded = try reviewAndCollect(store, entry: punctuated, now: now)
    XCTAssertEqual(punctuatedAdded.map(\.term), ["Rayx"])
    XCTAssertEqual(punctuatedAdded.first?.mishearings, [])

    // Confirming a single-term suggestion preserves its observed mishearing.
    let suggested = entry(before: "你知道 PSTalk 吗？", after: "你知道 pastok 吗？")
    store.refresh(from: [suggested], now: now)
    try store.confirm(try XCTUnwrap(store.unreviewedCandidates.first), term: "pastok")
    XCTAssertEqual(store.words.first { $0.term == "pastok" }?.mishearings, ["PSTalk"])
  }

  private func temporaryStorage() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent(
      UUID().uuidString, isDirectory: true)
  }

  @MainActor
  private func reviewAndCollect(_ store: VocabularyStore, entry: HistoryEntry, now: Date) throws
    -> [VocabularyWord]
  {
    store.refresh(from: [entry], now: now)
    let proposals = store.unreviewedCandidates
    let decisions = proposals.map {
      VocabularyReviewDecision(candidateID: $0.id, action: .termCorrection, term: $0.correctedTerm)
    }
    return try store.applyReview(decisions, proposals: proposals, automaticallyAdd: true, now: now)
  }

  private func entry(
    before: String, after: String,
    completedAt: Date = Date(timeIntervalSince1970: 2_000_000_000)
  ) -> HistoryEntry {
    HistoryEntry(
      id: UUID(), completedAt: completedAt, mode: .dictate, audioFileName: nil,
      rawTranscript: before, processedText: before, submittedText: after,
      submissionState: .confirmed, submittedAt: completedAt, submissionEvidence: .returnKey,
      targetLanguage: nil, status: .succeeded, failureStage: nil, failureMessage: nil,
      usedRawFallback: false
    )
  }
}
