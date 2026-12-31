import Foundation

enum SpeechEngineEvent {
  case connecting
  case ready
  case interim(String)
  case final(String)
  case failed(String)
  case cancelled
}

protocol SpeechEngine: AnyObject {
  var onEvent: ((UInt64, SpeechEngineEvent) -> Void)? { get set }

  func start(sessionID: UInt64) throws
  func send(_ pcm: Data)
  func finish()
  func cancel()
}

enum SpeechEngineError: LocalizedError {
  case unavailable
  case modelMissing
  case modelDownloading

  var errorDescription: String? {
    switch self {
    case .unavailable: "Couldn’t start speech recognition."
    case .modelMissing: "Download the speech model in Settings."
    case .modelDownloading: "The speech model is still downloading."
    }
  }
}

enum SpeechEngineKind: String, Codable, CaseIterable, Identifiable {
  case doubaoIme
  case onDevice

  var id: String { rawValue }

  var title: String {
    switch self {
    case .doubaoIme: "Doubao IME"
    case .onDevice: "On this Mac"
    }
  }

  /// What did the recognition, for comparing results. Settings uses `title`, because the choice
  /// there is where the audio goes.
  var engineName: String {
    switch self {
    case .doubaoIme: "Doubao IME"
    case .onDevice: "TinyASR"
    }
  }
}

/// Runs each session on the engine chosen when it starts, even if the choice changes meanwhile.
final class SelectedSpeechEngine: SpeechEngine {
  var onEvent: ((UInt64, SpeechEngineEvent) -> Void)? {
    didSet {
      doubaoIme.onEvent = onEvent
      onDevice.onEvent = onEvent
    }
  }

  private let doubaoIme: any SpeechEngine
  private let onDevice: any SpeechEngine
  private let selection: () -> SpeechEngineKind
  // Audio arrives on the recording queue, everything else on the main thread.
  private let lock = NSLock()
  private var active: any SpeechEngine

  init(
    doubaoIme: any SpeechEngine, onDevice: any SpeechEngine,
    selection: @escaping () -> SpeechEngineKind
  ) {
    self.doubaoIme = doubaoIme
    self.onDevice = onDevice
    self.selection = selection
    active = doubaoIme
  }

  func start(sessionID: UInt64) throws {
    let engine =
      switch selection() {
      case .doubaoIme: doubaoIme
      case .onDevice: onDevice
      }
    lock.withLock { active = engine }
    try engine.start(sessionID: sessionID)
  }

  func send(_ pcm: Data) { current.send(pcm) }
  func finish() { current.finish() }
  func cancel() { current.cancel() }

  private var current: any SpeechEngine { lock.withLock { active } }
}
