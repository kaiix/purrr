import Foundation
import XCTest

@testable import Purrr

final class HistoryStoreTests: XCTestCase {
  func testLegacyHistoryDecodesIntoRawAndProcessedStages() throws {
    let data = Data(
      """
      {
        "id": "1707A0EE-8936-46AA-8C40-FB758C589028",
        "completedAt": "2026-09-30T10:15:30Z",
        "mode": "dictate",
        "sourceText": "TypeList is useful",
        "deliveredText": "TypeList is useful.",
        "status": "succeeded",
        "usedRawFallback": false
      }
      """.utf8
    )
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601

    let entry = try decoder.decode(HistoryEntry.self, from: data)

    XCTAssertEqual(entry.rawTranscript, "TypeList is useful")
    XCTAssertEqual(entry.processedText, "TypeList is useful.")
    XCTAssertNil(entry.submittedText)
    XCTAssertEqual(entry.submissionState, .notObserved)
  }

  @MainActor
  func testFailedRetryKeepsTheTranscriptAndHowItWasMadeAcrossRestarts() throws {
    let storageURL = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: storageURL) }
    let metrics = SessionMetrics(engine: .onDevice, recognitionTime: 0.25, processingTime: 1.5)
    let store = HistoryStore(storageURL: storageURL)
    let id = store.add(
      mode: .dictate, recording: nil, rawTranscript: "Ship it", processedText: nil,
      targetLanguage: nil, status: .dismissed, metrics: metrics)

    store.update(
      id: id, rawTranscript: nil, processedText: nil, status: .failed,
      failureStage: .speechRecognition, metrics: SessionMetrics(engine: .doubaoIme))

    let entry = try XCTUnwrap(HistoryStore(storageURL: storageURL).entry(id: id))
    XCTAssertEqual(entry.rawTranscript, "Ship it")
    XCTAssertEqual(entry.metrics, metrics)
  }

  @MainActor
  func testConfirmedSubmissionPersistsAndBecomesPreferredCopyText() throws {
    let storageURL = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: storageURL) }

    let store = HistoryStore(storageURL: storageURL)
    let id = store.add(
      mode: .dictate,
      recording: nil,
      rawTranscript: "Do you know TypeList?",
      processedText: "Do you know TypeList?",
      targetLanguage: nil,
      status: .succeeded
    )

    store.applySubmissionOutcome(
      id: id,
      outcome: .confirmed(
        text: "Do you know typeless?",
        evidence: .returnKey,
        submittedAt: Date(timeIntervalSince1970: 1_795_000_000)
      )
    )

    let reloaded = HistoryStore(storageURL: storageURL)
    let entry = try XCTUnwrap(reloaded.entry(id: id))
    XCTAssertEqual(entry.submittedText, "Do you know typeless?")
    XCTAssertEqual(entry.submissionState, .confirmed)
    XCTAssertEqual(entry.submissionEvidence, .returnKey)
    XCTAssertEqual(entry.preferredCopyText, "Do you know typeless?")
  }

  @MainActor
  func testRecentDictationsCopyWholeTextsAndSendFailuresToHistory() {
    let storageURL = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: storageURL) }
    let store = HistoryStore(storageURL: storageURL)
    func add(
      _ mode: SessionMode, _ transcript: String, _ processed: String?, _ status: HistoryStatus
    )
      -> UUID
    {
      store.add(
        mode: mode, recording: nil, rawTranscript: transcript, processedText: processed,
        targetLanguage: nil, status: status)
    }
    let long = String(repeating: "把会议改到周四下午。\n", count: 40) + "End"
    _ = add(.dictate, "Too old for the menu", nil, .succeeded)
    let spoken = add(.dictate, "um hello", "Hello.", .succeeded)
    // Offering this transcript would pass off untranslated text as the translation.
    let failed = add(.translate, "还没有翻译", nil, .failed)
    _ = add(.dictate, "Never mind", nil, .dismissed)
    let newest = add(.dictate, long, nil, .succeeded)

    let recent = RecentDictation.latest(3, of: store.entries)

    XCTAssertEqual(recent.map(\.id), [newest, failed, spoken])
    XCTAssertEqual(recent.map(\.action), [.copy(long), .showInHistory, .copy("Hello.")])
    XCTAssertTrue(recent[0].title.hasSuffix("…"))
    XCTAssertFalse(recent[0].title.contains("\n"))
    XCTAssertEqual(recent[2].title, "Hello.")
  }
}
