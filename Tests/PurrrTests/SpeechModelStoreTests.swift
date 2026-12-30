import CryptoKit
import XCTest

@testable import Purrr

@MainActor
final class SpeechModelStoreTests: XCTestCase {
  private let root = FileManager.default.temporaryDirectory.appendingPathComponent(
    "SpeechModelStoreTests.\(UUID())")

  // `printf 'recognizer data' | gzip -n` and the same for `voice data`, the latter with a file name
  // in its header. Both forms occur in the published models.
  private let recognizer = Data(base64Encoded: "H4sIAAAAAAAAAytKTc5Pz8usSi1SSEksSQQAWw0LMQ8AAAA=")!
  private let voiceActivity = Data(
    base64Encoded: "H4sICIUJNWsAA3ZvaWNlACvLz0xOVUhJLEkEAKajsvsKAAAA")!

  override func tearDown() {
    try? FileManager.default.removeItem(at: root)
  }

  private func makeStore(
    revision: String = "new", fetch: SpeechModelStore.Fetch? = nil
  ) -> SpeechModelStore {
    func file(_ name: String, _ data: Data) -> SpeechModelStore.RemoteFile {
      .init(
        name: name, sha256: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(),
        byteCount: data.count)
    }
    let archives = ["recognizer.gz": recognizer, "voice.gz": voiceActivity]
    return SpeechModelStore(
      storageURL: root,
      release: .init(
        revision: revision, baseURL: URL(string: "https://models.example/")!,
        recognizer: file("recognizer", recognizer), voiceActivity: file("voice", voiceActivity)),
      fetch: fetch ?? { url, _ in try Self.temporaryFile(archives[url.lastPathComponent]!) })
  }

  private nonisolated static func temporaryFile(_ data: Data) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try data.write(to: url)
    return url
  }

  func testUpdateReplacesAnEarlierRevisionButNeverStartsTheFirstDownload() async throws {
    XCTAssertNil(makeStore().downloadUpdate(), "The first download needs the user's consent")
    await makeStore(revision: "old").download()?.value

    let store = makeStore()
    XCTAssertEqual(store.status, .notDownloaded, "A different revision must not be used")
    await store.downloadUpdate()?.value

    let files = try store.installedModel()
    XCTAssertEqual(try String(contentsOf: files.recognizer, encoding: .utf8), "recognizer data")
    XCTAssertEqual(try String(contentsOf: files.voiceActivity, encoding: .utf8), "voice data")
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), ["new"])
    XCTAssertEqual(makeStore().status, .ready, "The model must still be there after a relaunch")

    store.remove()
    XCTAssertEqual(makeStore().status, .notDownloaded)
    XCTAssertNil(makeStore().downloadUpdate(), "A removed model must stay removed")
  }

  func testDamagedDownloadIsNeverInstalled() async throws {
    let recognizer = recognizer
    // Valid gzip, but not the file that was asked for.
    let store = makeStore { _, _ in try Self.temporaryFile(recognizer) }
    await store.download()?.value

    guard case .failed = store.status else { return XCTFail("Status: \(store.status)") }
    XCTAssertThrowsError(try store.installedModel())
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), [])
  }

  func testCanceledDownloadCanBeStartedAgain() async throws {
    let started = expectation(description: "Download started")
    let store = makeStore { _, _ in
      started.fulfill()
      try await Task.sleep(for: .seconds(60))
      throw CancellationError()
    }
    let download = store.download()
    await fulfillment(of: [started], timeout: 2)
    XCTAssertThrowsError(try store.installedModel()) {
      XCTAssertEqual($0 as? SpeechEngineError, .modelDownloading)
    }
    store.cancelDownload()
    await download?.value

    XCTAssertEqual(store.status, .notDownloaded)
    XCTAssertNotNil(store.download())
    store.cancelDownload()
  }
}
