import CryptoKit
import Foundation

/// Downloads the one speech model this version of Purrr uses, and keeps it in Application Support.
@MainActor
final class SpeechModelStore: ObservableObject {
  /// A gzip file at a fixed revision. The checksum covers the download, before unpacking.
  struct RemoteFile: Sendable {
    let name: String
    let sha256: String
    let byteCount: Int
  }

  struct Release: Sendable {
    let revision: String
    let baseURL: URL
    let recognizer: RemoteFile
    let voiceActivity: RemoteFile

    var files: [RemoteFile] { [recognizer, voiceActivity] }
    var byteCount: Int { files.reduce(0) { $0 + $1.byteCount } }

    /// Must be readable by the tinyasr version in Rust/PurrrSpeechBridge/Cargo.toml. After changing
    /// either, run LocalSpeechEvaluationTests.
    static let current: Release = {
      let revision = "0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239"
      return Release(
        revision: revision,
        baseURL: URL(
          string:
            "https://huggingface.co/TelegramMessenger/TinyASR/resolve/\(revision)/models/")!,
        recognizer: RemoteFile(
          name: "zh.tzf",
          sha256: "533cd1ccf30fc6f4e0308dfa81f80f0323bacc51a927c1850a24e7a8e176bb59",
          byteCount: 37_248_428),
        voiceActivity: RemoteFile(
          name: "silero_vad.onnx",
          sha256: "4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13",
          byteCount: 1_936_861))
    }()
  }

  enum Status: Equatable {
    case notDownloaded
    case downloading(Double)
    case ready
    case failed(String)
  }

  /// Returns a temporary file that the caller deletes.
  typealias Fetch =
    @Sendable (URL, _ progress: @escaping @Sendable (Double) -> Void) async throws -> URL

  @Published private(set) var status: Status

  let release: Release
  private let storageURL: URL
  private let fetch: Fetch
  private var downloadTask: Task<Void, Never>?

  init(
    storageURL: URL? = nil, release: Release = .current,
    fetch: @escaping Fetch = SpeechModelStore.fetchFile
  ) {
    let storageURL =
      storageURL
      ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("Purrr/Models", isDirectory: true)
    self.storageURL = storageURL
    self.release = release
    self.fetch = fetch
    let directory = storageURL.appendingPathComponent(release.revision)
    let isInstalled = release.files.allSatisfy {
      FileManager.default.fileExists(atPath: directory.appendingPathComponent($0.name).path)
    }
    status = isInstalled ? .ready : .notDownloaded
  }

  func installedModel() throws -> SpeechModelFiles {
    switch status {
    case .ready: break
    case .downloading: throw SpeechEngineError.modelDownloading
    case .notDownloaded, .failed: throw SpeechEngineError.modelMissing
    }
    let directory = storageURL.appendingPathComponent(release.revision)
    return SpeechModelFiles(
      recognizer: directory.appendingPathComponent(release.recognizer.name),
      voiceActivity: directory.appendingPathComponent(release.voiceActivity.name))
  }

  @discardableResult
  func download() -> Task<Void, Never>? {
    guard downloadTask == nil, status != .ready else { return downloadTask }
    status = .downloading(0)
    let task = Task {
      do {
        try await Self.install(release, in: storageURL, fetch: fetch) { progress in
          Task { @MainActor in self.showProgress(progress) }
        }
        status = .ready
      } catch {
        status = Task.isCancelled ? .notDownloaded : .failed(Self.message(for: error))
      }
      downloadTask = nil
    }
    downloadTask = task
    return task
  }

  /// Fetches the model this version needs if an earlier one is installed. Without one, the user has
  /// not asked for a download yet, or removed the model.
  @discardableResult
  func downloadUpdate() -> Task<Void, Never>? {
    let items = (try? FileManager.default.contentsOfDirectory(atPath: storageURL.path)) ?? []
    guard items.contains(where: { !$0.hasPrefix(Self.stagingPrefix) }) else { return nil }
    return download()
  }

  func cancelDownload() {
    downloadTask?.cancel()
  }

  func remove() {
    guard status == .ready else { return }
    do {
      try FileManager.default.removeItem(at: storageURL)
      status = .notDownloaded
    } catch {
      status = .failed(error.localizedDescription)
    }
  }

  private func showProgress(_ progress: Double) {
    // Whole percents, so a fast download does not redraw Settings for every packet.
    let rounded = (progress * 100).rounded(.down) / 100
    guard case .downloading(let shown) = status, rounded > shown else { return }
    status = .downloading(rounded)
  }

  private static func message(for error: Error) -> String {
    switch error {
    case is DamagedDownload: "The download was damaged. Try again."
    case URLError.badServerResponse: "The model isn’t available right now. Try again later."
    case is URLError: "Download failed. \(error.localizedDescription)"
    default: "Couldn’t save the model. \(error.localizedDescription)"
    }
  }

  // MARK: - Installing

  private struct DamagedDownload: Error {}
  private nonisolated static let stagingPrefix = "download-"

  /// The model appears under its revision only once every file is verified and unpacked.
  private nonisolated static func install(
    _ release: Release, in storageURL: URL, fetch: Fetch,
    progress: @escaping @Sendable (Double) -> Void
  ) async throws {
    let files = FileManager.default
    let staging = storageURL.appendingPathComponent(stagingPrefix + UUID().uuidString)
    try files.createDirectory(at: staging, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: staging) }

    let total = Double(release.byteCount)
    var completed = 0.0
    for file in release.files {
      let before = completed
      let url = release.baseURL.appendingPathComponent(file.name + ".gz")
      let archive = try await fetch(url) { fraction in
        progress((before + fraction * Double(file.byteCount)) / total)
      }
      defer { try? files.removeItem(at: archive) }
      try Task.checkCancellation()
      let data = try Data(contentsOf: archive, options: .mappedIfSafe)
      let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
      guard digest == file.sha256 else { throw DamagedDownload() }
      try unpackGzip(data).write(to: staging.appendingPathComponent(file.name))
      completed += Double(file.byteCount)
    }
    try Task.checkCancellation()

    // Drops models from earlier versions and anything an interrupted download left behind.
    for item in try files.contentsOfDirectory(at: storageURL, includingPropertiesForKeys: nil)
    where item.lastPathComponent != staging.lastPathComponent {
      try files.removeItem(at: item)
    }
    try files.moveItem(at: staging, to: storageURL.appendingPathComponent(release.revision))
  }

  /// Foundation only unpacks the raw deflate stream, so the gzip header and trailer are skipped.
  private nonisolated static func unpackGzip(_ data: Data) throws -> Data {
    let headerSize = 10
    let trailerSize = 8
    let hasFileName: UInt8 = 0x08
    guard data.count > headerSize + trailerSize, data.starts(with: [0x1f, 0x8b, 0x08]),
      data[3] & ~hasFileName == 0
    else { throw DamagedDownload() }
    var start = headerSize
    if data[3] & hasFileName != 0 {
      guard let end = data[headerSize...].firstIndex(of: 0) else { throw DamagedDownload() }
      start = end + 1
    }
    let end = data.count - trailerSize
    guard start < end else { throw DamagedDownload() }
    return try (data.subdata(in: start..<end) as NSData).decompressed(using: .zlib) as Data
  }

  // MARK: - Network

  nonisolated static let fetchFile: Fetch = { url, progress in
    let download = FileDownload(url: url, progress: progress)
    return try await withTaskCancellationHandler {
      try await download.run()
    } onCancel: {
      download.cancel()
    }
  }
}

/// The async `URLSession` download does not report progress, so this wraps the callback version.
private final class FileDownload: @unchecked Sendable {
  private let lock = NSLock()
  private var continuation: CheckedContinuation<URL, Error>?
  private var observation: NSKeyValueObservation?
  private var task: URLSessionDownloadTask!

  init(url: URL, progress: @escaping @Sendable (Double) -> Void) {
    task = URLSession.shared.downloadTask(with: url) { [self] file, response, error in
      finish(Result { try Self.keep(file, response: response, error: error) })
    }
    observation = task.progress.observe(\.fractionCompleted) { value, _ in
      progress(value.fractionCompleted)
    }
  }

  func run() async throws -> URL {
    try await withCheckedThrowingContinuation { continuation in
      lock.withLock { self.continuation = continuation }
      task.resume()
    }
  }

  func cancel() { task.cancel() }

  private func finish(_ result: Result<URL, Error>) {
    observation?.invalidate()
    let continuation = lock.withLock {
      defer { self.continuation = nil }
      return self.continuation
    }
    continuation?.resume(with: result)
  }

  /// The system deletes its file when the callback returns.
  private static func keep(_ file: URL?, response: URLResponse?, error: Error?) throws -> URL {
    if let error { throw error }
    guard let file, (response as? HTTPURLResponse)?.statusCode == 200 else {
      throw URLError(.badServerResponse)
    }
    let kept = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.moveItem(at: file, to: kept)
    return kept
  }
}
