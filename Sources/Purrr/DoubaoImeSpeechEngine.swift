import Foundation
import OSLog

// `onEvent` is set before the first session, and `lock` guards the rest.
final class DoubaoImeSpeechEngine: SpeechEngine, @unchecked Sendable {
  private static let logger = Logger(subsystem: "io.github.kaiix.purrr", category: "Speech")

  var onEvent: ((UInt64, SpeechEngineEvent) -> Void)?

  private let session: DoubaoImeSession
  // Audio arrives on the recording queue, everything else on the main thread.
  private let lock = NSLock()
  private var active: (audio: AsyncStream<Data>.Continuation, task: Task<Void, Never>)?

  convenience init() {
    let service = DoubaoImeService(
      credentialURL: FileManager.default.urls(
        for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Purrr/doubaoime_credentials.json"))
    self.init(session: DoubaoImeSession(connect: { try await service.connect() }))
  }

  init(session: DoubaoImeSession) {
    self.session = session
  }

  deinit {
    active?.task.cancel()
  }

  func start(sessionID: UInt64) {
    // Holds what the user says until the connection is ready.
    let (audio, input) = AsyncStream.makeStream(of: Data.self)
    let emit: @Sendable (SpeechEngineEvent) -> Void = { [weak self] event in
      DispatchQueue.main.async { self?.onEvent?(sessionID, event) }
    }
    let task = Task.detached(priority: .userInitiated) { [session] in
      do {
        let text = try await session.transcribe(audio, onProgress: emit)
        emit(Task.isCancelled ? .cancelled : .final(text))
      } catch {
        guard !Task.isCancelled else { return emit(.cancelled) }
        let failure = error as? DoubaoImeSession.Failure ?? .recognition(error)
        Self.logger.error("Speech recognition error: \(failure.detail)")
        emit(.failed(failure.message))
      }
    }
    replaceActive(with: (input, task))
  }

  func send(_ pcm: Data) {
    _ = lock.withLock { active?.audio.yield(pcm) }
  }

  func finish() {
    lock.withLock { active?.audio.finish() }
  }

  func cancel() {
    replaceActive(with: nil)
  }

  private func replaceActive(
    with next: (audio: AsyncStream<Data>.Continuation, task: Task<Void, Never>)?
  ) {
    let previous = lock.withLock {
      defer { active = next }
      return active
    }
    previous?.task.cancel()
  }
}
