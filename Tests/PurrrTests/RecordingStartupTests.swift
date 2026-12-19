import XCTest

@testable import Purrr

@MainActor
final class RecordingStartupTests: XCTestCase {
  private let input = PendingInput()
  private let speech = TestSpeechEngine()

  private func makeModel() throws -> AppModel {
    let name = "RecordingStartupTests.\(UUID())"
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(name)
    let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
    addTeardownBlock {
      defaults.removePersistentDomain(forName: name)
      try? FileManager.default.removeItem(at: root)
    }
    return AppModel(
      settings: AppSettings(defaults: defaults, apiKey: ""),
      history: HistoryStore(storageURL: root),
      vocabularyStore: VocabularyStore(storageURL: root),
      delivery: TextDeliveryService(frontmostApplication: { nil }), audioRecorder: input,
      speechEngine: speech)
  }

  func testCancelAndImmediatelyRestartKeepsLateStartupOutOfTheNewSession() async throws {
    let model = try makeModel()
    model.toggle(.dictate)
    XCTAssertEqual(model.phase, .starting)
    XCTAssertTrue(input.streaming.isEmpty)
    model.cancel()
    XCTAssertEqual(model.phase, .idle)
    XCTAssertEqual(speech.cancellations, 1)
    XCTAssertEqual(input.discards, 1)

    model.toggle(.dictate)
    input.keepRecording?(AudioRecording(pcmData: input.pcm, duration: 0.1))
    let entry = try XCTUnwrap(model.history.entries.first)
    XCTAssertEqual(entry.status, .dismissed)
    XCTAssertEqual(model.history.pcmAudio(for: entry), input.pcm)
    let first = try XCTUnwrap(input.requests.first)
    let second = try XCTUnwrap(input.requests.last)
    XCTAssertNotEqual(first.id, second.id)
    first.succeed()
    XCTAssertEqual(model.phase, .starting)
    XCTAssertTrue(input.streaming.isEmpty)
    second.succeed()
    input.onLevel?(first.id, 0.9)
    input.onInterruption?(first.id)
    await drainInputEvents()
    XCTAssertNil(model.audioLevel.value)
    XCTAssertEqual(model.phase, .recording)
    XCTAssertEqual(input.streaming, [second.id])

    input.onInterruption?(second.id)
    await drainInputEvents()
    XCTAssertEqual(model.phase, .recognizing)
    XCTAssertEqual(speech.finishes, 1)
  }

  private func drainInputEvents() async {
    await withCheckedContinuation { continuation in
      DispatchQueue.main.async { continuation.resume() }
    }
  }

  func testFinishWhileOpeningDrainsInputOnceAndIgnoresOtherModes() throws {
    let model = try makeModel()
    model.toggle(.dictate)
    model.toggle(.translate)
    XCTAssertEqual(model.activeMode, .dictate)
    model.toggle(.dictate)
    XCTAssertEqual(speech.finishes, 0)
    XCTAssertEqual(input.requests.count, 1)
    try XCTUnwrap(input.requests.first).succeed()
    XCTAssertEqual(model.phase, .recognizing)
    XCTAssertEqual(speech.received, input.pcm)
    XCTAssertEqual(speech.finishes, 1)
  }

  func testTentativeHoldStaysPrivateAndReleaseDuringStartupFinishesConfirmedHold() throws {
    let model = try makeModel()
    func send(_ kind: KeyPressDetector.Event.Kind) {
      model.handleKey(
        .init(
          kind: kind, binding: KeyBinding(trigger: .modifier(.function), behavior: .hold),
          mode: .dictate, time: ProcessInfo.processInfo.systemUptime))
    }
    send(.pressed)
    send(.interrupted)
    XCTAssertEqual(model.phase, .idle)
    XCTAssertTrue(input.requests.isEmpty)
    XCTAssertEqual(input.discards, 1)
    XCTAssertNil(input.keepRecording)
    XCTAssertEqual(speech.starts, 0)
    XCTAssertTrue(model.history.entries.isEmpty)

    send(.pressed)
    send(.held)
    send(.released)
    let request = try XCTUnwrap(input.requests.first)
    XCTAssertTrue(request.fromHold)
    XCTAssertEqual(input.discards, 1)
    request.succeed()
    XCTAssertEqual(speech.received, input.pcm)
    XCTAssertEqual(speech.finishes, 1)
    XCTAssertEqual(model.phase, .recognizing)
  }

  func testDeniedPermissionNeverStartsCaptureOrSpeech() async throws {
    input.hasPermission = false
    let model = try makeModel()
    let blocked = expectation(description: "Microphone permission failure")
    let observation = model.$phase.sink { phase in
      if case .failed = phase { blocked.fulfill() }
    }
    defer { observation.cancel() }
    model.toggle(.dictate)
    model.toggle(.dictate)
    let result = await XCTWaiter.fulfillment(of: [blocked], timeout: 2)
    XCTAssertEqual(result, .completed)
    XCTAssertEqual(model.failureTitle, "Mic blocked")
    XCTAssertEqual(input.permissionRequests, 1)
    XCTAssertTrue(input.requests.isEmpty)
    XCTAssertEqual(speech.starts, 0)
  }

  func testMicrophoneFailureDoesNotLeaveARecordingOrFinishTheSpeechSession() throws {
    let model = try makeModel()
    model.toggle(.dictate)
    model.toggle(.dictate)
    let error = AudioRecorderError.unavailable
    try XCTUnwrap(input.requests.first).completion(.failure(error))
    XCTAssertEqual(model.phase, .failed(error.localizedDescription))
    XCTAssertEqual(speech.cancellations, 1)
    XCTAssertEqual(speech.finishes, 0)
    XCTAssertTrue(input.streaming.isEmpty)
    XCTAssertTrue(model.history.entries.isEmpty)
  }
}

private final class PendingInput: RecordingInput {
  struct Request {
    let id: UInt64
    let fromHold: Bool
    let completion: @MainActor (Result<Microphone, Error>) -> Void

    @MainActor func succeed() {
      completion(.success(Microphone(id: "built-in", name: "Built-in")))
    }
  }

  var hasPermission = true
  var permissionRequests = 0
  var keepRecording: (@MainActor (AudioRecording) -> Void)?

  func requestPermission() async -> Bool {
    permissionRequests += 1
    return hasPermission
  }

  var onPCMChunk: ((Data) -> Void)?
  var onLevel: ((UInt64, Double) -> Void)?
  var onInterruption: ((UInt64) -> Void)?
  var requests: [Request] = []
  var streaming: [UInt64] = []
  var discards = 0
  let pcm = Data([1, 2, 3, 4])

  func startHoldingAudio(using microphone: Microphone?) {}

  func prepare(
    using microphone: Microphone?, fromHold: Bool, sessionID: UInt64,
    completion: @escaping @MainActor (Result<Microphone, Error>) -> Void
  ) {
    requests.append(Request(id: sessionID, fromHold: fromHold, completion: completion))
  }

  func startStreaming(sessionID: UInt64) {
    streaming.append(sessionID)
    onPCMChunk?(pcm)
  }

  func cancelPreparation(keeping completion: (@MainActor (AudioRecording) -> Void)?) {
    keepRecording = completion
    discards += 1
  }

  func stop() -> AudioRecording { AudioRecording(pcmData: pcm, duration: 0.1) }
}

private final class TestSpeechEngine: SpeechEngine {
  var onEvent: ((UInt64, SpeechEngineEvent) -> Void)?
  var starts = 0
  var cancellations = 0
  var finishes = 0
  var received = Data()

  func start(sessionID: UInt64) throws { starts += 1 }
  func send(_ pcm: Data) { received.append(pcm) }
  func cancel() { cancellations += 1 }
  func finish() { finishes += 1 }
}
