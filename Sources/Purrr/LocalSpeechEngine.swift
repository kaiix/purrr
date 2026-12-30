import CPurrrSpeechBridge
import Foundation

struct SpeechModelFiles {
  let recognizer: URL
  let voiceActivity: URL
}

/// Recognizes speech on this Mac. It collects the recording and transcribes it once at the end.
final class LocalSpeechEngine: SpeechEngine {
  var onEvent: ((UInt64, SpeechEngineEvent) -> Void)?

  private struct Session {
    let id: UInt64
    /// Loaded while the user speaks and released afterwards, so an idle app does not hold it.
    let model: OpaquePointer
    var pcm = Data()
  }

  private let modelFiles: () throws -> SpeechModelFiles
  private let queue = DispatchQueue(
    label: "io.github.kaiix.purrr.local-speech", qos: .userInitiated)
  // Only used on `queue`.
  private var session: Session?

  init(modelFiles: @escaping () throws -> SpeechModelFiles) {
    self.modelFiles = modelFiles
  }

  deinit {
    if let session { purrr_local_free(session.model) }
  }

  func start(sessionID: UInt64) throws {
    let files = try modelFiles()
    queue.async { [self] in
      endSession()
      guard let model = purrr_local_load(files.recognizer.path, files.voiceActivity.path) else {
        emit(.failed("Couldn’t load the speech model."), sessionID: sessionID)
        return
      }
      session = Session(id: sessionID, model: model)
      emit(.ready, sessionID: sessionID)
    }
  }

  func send(_ pcm: Data) {
    queue.async { [self] in session?.pcm.append(pcm) }
  }

  func finish() {
    queue.async { [self] in
      guard let session else { return }
      defer { endSession() }
      let text = session.pcm.withUnsafeBytes { bytes in
        purrr_local_transcribe(
          session.model, bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count)
      }
      guard let text else {
        emit(.failed("Speech recognition failed."), sessionID: session.id)
        return
      }
      defer { purrr_local_free_text(text) }
      emit(.final(String(cString: text)), sessionID: session.id)
    }
  }

  /// A transcription that is already running finishes, but its session no longer exists by then.
  func cancel() {
    queue.async { [self] in endSession() }
  }

  private func endSession() {
    if let session { purrr_local_free(session.model) }
    session = nil
  }

  private func emit(_ event: SpeechEngineEvent, sessionID: UInt64) {
    DispatchQueue.main.async { [weak self] in
      self?.onEvent?(sessionID, event)
    }
  }
}
