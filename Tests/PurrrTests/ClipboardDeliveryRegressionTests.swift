import AppKit
import Combine
import Foundation
import XCTest

@testable import Purrr

final class ClipboardDeliveryRegressionTests: XCTestCase {
  @MainActor
  func testApplySubmissionOutcomePublishesEntriesOnceInsteadOfFourTimes() throws {
    let root = FileManager.default.temporaryDirectory
      .appendingPathComponent("HistoryPublish.\(UUID())", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let store = HistoryStore(storageURL: root)
    let id = store.add(
      mode: .dictate,
      recording: nil,
      rawTranscript: "raw",
      processedText: "raw",
      targetLanguage: nil,
      status: .succeeded
    )

    var publishCount = 0
    let cancellable = store.$entries.dropFirst().sink { _ in
      publishCount += 1
    }
    defer { cancellable.cancel() }

    store.applySubmissionOutcome(id: id, outcome: .unknown)
    XCTAssertEqual(
      publishCount,
      1,
      "applySubmissionOutcome mutated @Published entries \(publishCount) times, triggering redundant main-thread vocabulary refreshes"
    )
  }

  func testPasteboardSnapshotPreservesRichTypesAndOverlappingDeliveriesKeepOriginalClipboard() throws {
    let pb = NSPasteboard.withUniqueName()
    defer { pb.releaseGlobally() }

    let customType = NSPasteboard.PasteboardType("com.example.purrr.test.rich")
    let richPayload = Data("RICH_BINARY_PAYLOAD".utf8)
    let originalItem = NSPasteboardItem()
    originalItem.setString("ORIGINAL_CLIPBOARD", forType: .string)
    originalItem.setData(richPayload, forType: customType)
    pb.clearContents()
    XCTAssertTrue(pb.writeObjects([originalItem]))

    let manager = TransientPasteboardSession(pasteboard: pb)

    let token1 = try XCTUnwrap(manager.stageTransientText("DICTATION_1"))
    XCTAssertEqual(pb.string(forType: .string), "DICTATION_1")
    XCTAssertNotNil(pb.data(forType: TransientPasteboardSession.transientType))

    // A second delivery before the first restore must keep ORIGINAL_CLIPBOARD, not DICTATION_1.
    let token2 = try XCTUnwrap(manager.stageTransientText("DICTATION_2"))
    XCTAssertEqual(pb.string(forType: .string), "DICTATION_2")

    manager.restoreIfUnchanged(token: token1)
    XCTAssertEqual(pb.string(forType: .string), "DICTATION_2")

    manager.restoreIfUnchanged(token: token2)
    XCTAssertEqual(pb.string(forType: .string), "ORIGINAL_CLIPBOARD")
    XCTAssertEqual(pb.data(forType: customType), richPayload)
  }

  func testSubmittedTextObserverSkipsTerminalBundleIdentifiersAndOversizedText() {
    XCTAssertFalse(
      SubmittedTextObserver.shouldObserve(
        bundleIdentifier: "com.superlogical.rex",
        textLength: 50
      )
    )
    XCTAssertFalse(
      SubmittedTextObserver.shouldObserve(
        bundleIdentifier: "com.tinyspeck.slackmacgap",
        textLength: 20_000
      )
    )
    XCTAssertTrue(
      SubmittedTextObserver.shouldObserve(
        bundleIdentifier: "com.tinyspeck.slackmacgap",
        textLength: 120
      )
    )
  }
}
