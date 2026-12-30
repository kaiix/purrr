import XCTest

@testable import Purrr

final class SpeechEngineSelectionTests: XCTestCase {
  func testSessionStaysOnTheEngineItStartedWith() throws {
    let doubaoIme = RecordingEngine()
    let onDevice = RecordingEngine()
    var selection = SpeechEngineKind.onDevice
    let engine = SelectedSpeechEngine(
      doubaoIme: doubaoIme, onDevice: onDevice, selection: { selection })

    try engine.start(sessionID: 1)
    selection = .doubaoIme
    engine.send(Data([1, 2]))
    engine.finish()
    XCTAssertEqual(onDevice.calls, ["start 1", "send 2", "finish"])
    XCTAssertEqual(doubaoIme.calls, [], "Audio recorded for this Mac must not reach the service")

    try engine.start(sessionID: 2)
    engine.cancel()
    XCTAssertEqual(doubaoIme.calls, ["start 2", "cancel"])
  }

  @MainActor
  func testMissingModelStopsTheSessionAndOffersSettings() throws {
    let name = "SpeechEngineSelectionTests.\(UUID())"
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(name)
    let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
    defer {
      defaults.removePersistentDomain(forName: name)
      try? FileManager.default.removeItem(at: root)
    }
    let speechModel = SpeechModelStore(storageURL: root.appendingPathComponent("Models"))
    let doubaoIme = RecordingEngine()
    let model = AppModel(
      settings: AppSettings(defaults: defaults), history: HistoryStore(storageURL: root),
      vocabularyStore: VocabularyStore(storageURL: root), audioRecorder: SilentInput(),
      speechModel: speechModel,
      speechEngine: SelectedSpeechEngine(
        doubaoIme: doubaoIme,
        onDevice: LocalSpeechEngine {
          try MainActor.assumeIsolated { try speechModel.installedModel() }
        },
        selection: { .onDevice }))

    model.toggle(.dictate)

    XCTAssertEqual(model.phase, .failed("Download the speech model in Settings."))
    XCTAssertEqual(model.failureAction, .general)
    XCTAssertEqual(doubaoIme.calls, [], "The online service must not step in")
  }
}

private final class RecordingEngine: SpeechEngine {
  var onEvent: ((UInt64, SpeechEngineEvent) -> Void)?
  var calls: [String] = []

  func start(sessionID: UInt64) throws { calls.append("start \(sessionID)") }
  func send(_ pcm: Data) { calls.append("send \(pcm.count)") }
  func finish() { calls.append("finish") }
  func cancel() { calls.append("cancel") }
}

private final class SilentInput: RecordingInput {
  let hasPermission = true
  var onPCMChunk: ((Data) -> Void)?
  var onLevel: ((UInt64, Double) -> Void)?
  var onInterruption: ((UInt64) -> Void)?

  func requestPermission() async -> Bool { true }
  func startHoldingAudio(using microphone: Microphone?) {}
  func prepare(
    using microphone: Microphone?, fromHold: Bool, sessionID: UInt64,
    completion: @escaping @MainActor @Sendable (Result<PreparedMicrophone, Error>) -> Void
  ) {}
  func startStreaming(sessionID: UInt64) {}
  func cancelPreparation(keeping completion: (@MainActor @Sendable (AudioRecording) -> Void)?) {}
  func stop() -> AudioRecording { AudioRecording(pcmData: Data(), duration: 0) }
}
