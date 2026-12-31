import AppKit
import Combine
import SwiftUI
import XCTest

@testable import Purrr

@MainActor
final class RecordingStartupTests: XCTestCase {
  private let input = PendingInput()
  private let speech = TestSpeechEngine()
  private let pasteboard = NSPasteboard.withUniqueName()
  private var notices: [String] = []
  private var uptime: TimeInterval = 100

  override func tearDown() {
    pasteboard.releaseGlobally()
    super.tearDown()
  }

  private func makeModel(
    lastUsedMicrophoneID: String? = nil,
    textProcessor: any TextProcessor = OpenAICompatibleTextProcessor(),
    tailDrainSleep: @escaping @Sendable (TimeInterval) async throws -> Void = {
      try await Task.sleep(for: .seconds($0))
    }
  ) throws -> AppModel {
    let name = "RecordingStartupTests.\(UUID())"
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(name)
    let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
    addTeardownBlock {
      defaults.removePersistentDomain(forName: name)
      try? FileManager.default.removeItem(at: root)
    }
    let settings = AppSettings(defaults: defaults, apiKey: "")
    settings.lastUsedMicrophoneID = lastUsedMicrophoneID
    return AppModel(
      settings: settings,
      history: HistoryStore(storageURL: root),
      vocabularyStore: VocabularyStore(storageURL: root),
      delivery: TextDeliveryService(frontmostApplication: { nil }, pasteboard: pasteboard),
      audioRecorder: input,
      speechEngine: speech, textProcessor: textProcessor, tailDrainSleep: tailDrainSleep,
      uptime: { [weak self] in self?.uptime ?? 0 },
      showMicrophoneNotice: { [weak self] in self?.notices.append($0) })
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

  func testEmptyTranscriptSaysNoSpeechAndKeepsTheAudio() async throws {
    let model = try makeModel()
    model.toggle(.dictate)
    let request = try XCTUnwrap(input.requests.first)
    request.succeed()
    model.toggle(.dictate)

    speech.onEvent?(request.id, .final(" "))
    await drainInputEvents()
    XCTAssertEqual(model.phase, .failed("No speech detected."))
    XCTAssertEqual(model.failureTitle, "No speech")
    let entry = try XCTUnwrap(model.history.entries.first)
    XCTAssertEqual(entry.status, .dismissed)
    XCTAssertEqual(model.history.pcmAudio(for: entry), input.pcm)

    // The message must not block the next attempt.
    model.toggle(.dictate)
    XCTAssertEqual(model.phase, .starting)
  }

  func testStripFadesBetweenStatesOfASessionButCutsWhenOneStartsOrFailsToStart() async throws {
    try XCTSkipIf(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    let model = try makeModel()
    var fades = 0
    let host = NSHostingView(rootView: TranscriptionBarView(model: model, crossfade: { fades += 1 }))
    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: TranscriptionBarLayout.panelSize),
      styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    defer { window.close() }
    func draw() async {
      await drainInputEvents()
      host.layoutSubtreeIfNeeded()
    }
    await draw()

    model.toggle(.dictate)
    await draw()
    let request = try XCTUnwrap(input.requests.first)
    request.succeed()
    await draw()
    XCTAssertEqual(fades, 0)

    model.toggle(.dictate)
    await draw()
    XCTAssertEqual(fades, 1)

    speech.onEvent?(request.id, .final(" "))
    await draw()
    await draw()
    XCTAssertEqual(model.failureTitle, "No speech")
    XCTAssertEqual(fades, 2)

    model.openFailureFix()
    model.toggle(.dictate)
    await draw()
    model.cancel()
    await draw()
    XCTAssertEqual(fades, 2)

    // Translate needs the LLM, so this fails without ever recording.
    model.toggle(.translate)
    await draw()
    XCTAssertEqual(model.failureTitle, "LLM is off")
    XCTAssertEqual(fades, 2)
  }

  func testTextThatCannotBeInsertedIsCopiedWithoutBlockingTheNextRecording() async throws {
    let model = try makeModel()
    model.toggle(.dictate)
    let request = try XCTUnwrap(input.requests.first)
    request.succeed()
    model.toggle(.dictate)
    speech.onEvent?(request.id, .final("Ship it"))
    try await waitForSuccess(model)

    XCTAssertEqual(pasteboard.string(forType: .string), "Ship it")
    XCTAssertEqual(model.successTitle, "Copied")
    XCTAssertTrue(model.statusMessage.contains("Press ⌘V to paste."))
    model.toggle(.dictate)
    XCTAssertEqual(model.phase, .starting)
  }

  func testHistoryKeepsTheEngineAndTheWaitAfterTheAudioEnded() async throws {
    let gate = DrainGate()
    let model = try makeModel(tailDrainSleep: { try await gate.sleep($0) })
    model.settings.speechEngine = .onDevice
    model.toggle(.dictate)
    let request = try XCTUnwrap(input.requests.first)
    request.succeed(tailDrain: 0.15)
    // Choosing another engine now is for the next session.
    model.settings.speechEngine = .doubaoIme
    let finished = expectation(description: "speech finished")
    speech.onFinish = { finished.fulfill() }
    model.toggle(.dictate)
    let startedDrain = await gate.waitUntilSleeping()
    XCTAssertTrue(startedDrain)
    uptime += 5  // Waiting for the microphone is not recognition time.
    await gate.resume()
    await fulfillment(of: [finished], timeout: 2)
    uptime += 0.25
    speech.onEvent?(request.id, .final("Ship it"))
    try await waitForSuccess(model)

    let entry = try XCTUnwrap(model.history.entries.first)
    XCTAssertEqual(entry.metrics, SessionMetrics(engine: .onDevice, recognitionTime: 0.25))
  }

  func testRetryRecordsItsEngineWithoutARecognitionTime() async throws {
    let model = try makeModel()
    model.settings.speechEngine = .doubaoIme
    let id = model.history.add(
      mode: .dictate, recording: AudioRecording(pcmData: input.pcm, duration: 0.1),
      rawTranscript: nil, processedText: nil, targetLanguage: nil, status: .failed,
      failureStage: .speechRecognition,
      metrics: SessionMetrics(engine: .onDevice, recognitionTime: 0.5))

    model.retry(try XCTUnwrap(model.history.entry(id: id)))
    // The first session of this model.
    speech.onEvent?(1, .final("Ship it"))
    try await waitForSuccess(model)

    XCTAssertEqual(model.history.entry(id: id)?.rawTranscript, "Ship it")
    XCTAssertEqual(model.history.entry(id: id)?.metrics, SessionMetrics(engine: .doubaoIme))
  }

  func testFailedPolishingIsReportedWithItsReason() async throws {
    let model = try makeModel(
      textProcessor: FailingTextProcessor { [weak self] in self?.uptime += 1.5 })
    model.settings.baseURL = "https://models.invalid/v1"
    model.settings.apiKey = "synthetic-key"
    model.settings.model = "sample"
    model.settings.llmEnabled = true
    // A retry keeps its result in History, so the outcome does not depend on the focused app.
    let id = model.history.add(
      mode: .dictate, recording: nil, rawTranscript: "ship it", processedText: "ship it",
      targetLanguage: nil, status: .succeeded, failureStage: .languageModel, usedRawFallback: true,
      metrics: SessionMetrics(engine: .onDevice, recognitionTime: 0.25, processingTime: 9))
    model.retry(try XCTUnwrap(model.history.entry(id: id)))
    try await waitForSuccess(model)

    XCTAssertEqual(model.successTitle, "Not polished")
    XCTAssertTrue(model.successHasProblem)
    XCTAssertTrue(model.statusMessage.contains("Rate limit reached."))
    XCTAssertEqual(model.history.entry(id: id)?.failureMessage, "Rate limit reached.")
    // Only the LLM ran again, so what is known about the recognition stays.
    XCTAssertEqual(
      model.history.entry(id: id)?.metrics,
      SessionMetrics(engine: .onDevice, recognitionTime: 0.25, processingTime: 1.5))
  }

  func testIsolatedSettingsNeverReadKeychainAndPersistAPIKeyOnlyThroughInjectedWriter() throws {
    let suite = "AppSettingsIsolationTests.\(UUID())"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }

    // Isolated UserDefaults must not read the host Keychain even when apiKey is omitted.
    let isolated = AppSettings(defaults: defaults)
    XCTAssertEqual(isolated.apiKey, "")

    var saved: [String] = []
    let observed = AppSettings(
      defaults: defaults, apiKey: "initial", saveAPIKey: { saved.append($0) })
    XCTAssertEqual(saved, [])
    observed.apiKey = "updated"
    XCTAssertEqual(saved, ["updated"])
  }

  private func waitForSuccess(_ model: AppModel) async throws {
    let succeeded = expectation(description: "Session succeeded")
    let observation = model.$phase.first { $0 == .succeeded }.sink { _ in succeeded.fulfill() }
    defer { observation.cancel() }
    await fulfillment(of: [succeeded], timeout: 2)
  }

  func testSwitchedMicrophoneIsNamedOnceItDeliversSound() async throws {
    let model = try makeModel(lastUsedMicrophoneID: "airpods")
    // Finished before the microphone woke up, so nothing was announced yet.
    model.toggle(.dictate)
    try XCTUnwrap(input.requests.last).succeed()
    model.cancel()
    XCTAssertEqual(notices, [])
    XCTAssertEqual(model.settings.lastUsedMicrophoneID, "airpods")

    model.toggle(.dictate)
    let request = try XCTUnwrap(input.requests.last)
    request.succeed()
    await drainInputEvents()
    XCTAssertEqual(notices, [])
    input.onLevel?(request.id, 0.5)
    input.onLevel?(request.id, 0.5)
    await drainInputEvents()
    XCTAssertEqual(notices, ["Using Built-in"])
    XCTAssertEqual(model.settings.lastUsedMicrophoneID, "built-in")
  }

  func testStandInForAMicrophoneThatCannotOpenIsNamedEvenIfItWasUsedLast() async throws {
    let model = try makeModel(lastUsedMicrophoneID: "built-in")
    let airPods = Microphone(id: "airpods", name: "AirPods")
    for _ in 0..<2 {
      model.toggle(.dictate)
      let request = try XCTUnwrap(input.requests.last)
      request.succeed(unopened: airPods)
      input.onLevel?(request.id, 0.5)
      await drainInputEvents()
      XCTAssertEqual(model.phase, .recording)
      model.cancel()
    }
    XCTAssertEqual(notices, ["Using Built-in"])
  }

  func testHighLatencyMicrophoneDrainsInFlightAudioBeforeFinishingSpeech() async throws {
    let gate = DrainGate()
    let model = try makeModel(tailDrainSleep: { duration in
      try await gate.sleep(duration)
    })

    model.toggle(.dictate)
    try XCTUnwrap(input.requests.first).succeed(tailDrain: 0.15)
    XCTAssertEqual(model.phase, .recording)

    let finished = expectation(description: "speechEngine.finish called after drain")
    speech.onFinish = { finished.fulfill() }

    model.toggle(.dictate)
    let startedDrain = await gate.waitUntilSleeping()
    XCTAssertTrue(startedDrain)
    let slept = await gate.requestedDuration
    XCTAssertEqual(slept ?? 0, 0.15, accuracy: 0.0001)
    XCTAssertEqual(model.phase, .recognizing)
    XCTAssertEqual(input.stopCount, 0)
    XCTAssertEqual(speech.finishes, 0)

    // A second shortcut press while draining has no effect.
    model.toggle(.dictate)
    XCTAssertEqual(input.stopCount, 0)
    XCTAssertEqual(speech.finishes, 0)

    // Audio still arriving from the wireless pipeline reaches both speech and retained history.
    let trailingSyllable = Data([9, 8, 7, 6])
    input.emit(trailingSyllable)
    XCTAssertEqual(speech.received, input.pcm + trailingSyllable)

    await gate.resume()
    await fulfillment(of: [finished], timeout: 2)
    XCTAssertEqual(input.stopCount, 1)
    XCTAssertEqual(speech.finishes, 1)
    XCTAssertEqual(input.stoppedAudio, input.pcm + trailingSyllable)
  }

  func testFinishDuringStartupStillDrainsHighLatencyMicrophone() async throws {
    let gate = DrainGate()
    let model = try makeModel(tailDrainSleep: { duration in
      try await gate.sleep(duration)
    })
    let finished = expectation(description: "speechEngine.finish called after startup drain")
    speech.onFinish = { finished.fulfill() }

    model.toggle(.dictate)
    model.toggle(.dictate)
    try XCTUnwrap(input.requests.first).succeed(tailDrain: 0.15)
    let startedDrain = await gate.waitUntilSleeping()
    XCTAssertTrue(startedDrain)
    XCTAssertEqual(model.phase, .recognizing)
    XCTAssertEqual(speech.finishes, 0)

    await gate.resume()
    await fulfillment(of: [finished], timeout: 2)
    XCTAssertEqual(input.stopCount, 1)
    XCTAssertEqual(speech.finishes, 1)
  }

  func testCancelDuringTailDrainStopsRecorderSavesAudioAndSkipsFinish() async throws {
    let gate = DrainGate()
    let model = try makeModel(tailDrainSleep: { duration in
      try await gate.sleep(duration)
    })

    model.toggle(.dictate)
    try XCTUnwrap(input.requests.first).succeed(tailDrain: 0.15)
    model.toggle(.dictate)
    let startedDrain = await gate.waitUntilSleeping()
    XCTAssertTrue(startedDrain)

    let trailing = Data([5, 6])
    input.emit(trailing)

    model.cancel()
    XCTAssertEqual(model.phase, .idle)
    XCTAssertEqual(input.stopCount, 1)
    XCTAssertEqual(speech.cancellations, 1)
    XCTAssertEqual(speech.finishes, 0)
    let entry = try XCTUnwrap(model.history.entries.first)
    XCTAssertEqual(entry.status, .dismissed)
    XCTAssertEqual(model.history.pcmAudio(for: entry), input.pcm + trailing)

    await gate.resume()
    await gate.waitUntilExited()
    await drainInputEvents()
    XCTAssertEqual(input.stopCount, 1)
    XCTAssertEqual(speech.finishes, 0)
  }

  func testSpeechFailureDuringTailDrainStopsCaptureWithoutFinishing() async throws {
    let gate = DrainGate()
    let model = try makeModel(tailDrainSleep: { duration in
      try await gate.sleep(duration)
    })

    model.toggle(.dictate)
    let request = try XCTUnwrap(input.requests.first)
    request.succeed(tailDrain: 0.15)
    model.toggle(.dictate)
    let startedDrain = await gate.waitUntilSleeping()
    XCTAssertTrue(startedDrain)

    speech.onEvent?(request.id, .failed("Connection lost"))
    await drainInputEvents()
    XCTAssertEqual(model.phase, .failed("Connection lost"))
    XCTAssertEqual(input.stopCount, 1)
    XCTAssertEqual(speech.finishes, 0)
    let entry = try XCTUnwrap(model.history.entries.first)
    XCTAssertEqual(entry.status, .failed)
    XCTAssertEqual(model.history.pcmAudio(for: entry), input.pcm)

    await gate.resume()
    await gate.waitUntilExited()
    await drainInputEvents()
    XCTAssertEqual(speech.finishes, 0)
  }

  func testInterruptionDuringTailDrainFinishesImmediately() async throws {
    let gate = DrainGate()
    let model = try makeModel(tailDrainSleep: { duration in
      try await gate.sleep(duration)
    })
    let finished = expectation(description: "interruption finishes immediately")
    speech.onFinish = { finished.fulfill() }

    model.toggle(.dictate)
    let request = try XCTUnwrap(input.requests.first)
    request.succeed(tailDrain: 0.15)
    model.toggle(.dictate)
    let startedDrain = await gate.waitUntilSleeping()
    XCTAssertTrue(startedDrain)

    input.onInterruption?(request.id)
    await fulfillment(of: [finished], timeout: 2)
    XCTAssertEqual(input.stopCount, 1)
    XCTAssertEqual(speech.finishes, 1)

    await gate.resume()
    await gate.waitUntilExited()
    await drainInputEvents()
    XCTAssertEqual(input.stopCount, 1)
    XCTAssertEqual(speech.finishes, 1)
  }
}

private actor DrainGate {
  private(set) var requestedDuration: TimeInterval?
  private var sleeping = false
  private var resumed = false
  private var exited = false
  private var sleepWaiter: CheckedContinuation<Bool, Never>?
  private var resumeWaiter: CheckedContinuation<Void, Never>?
  private var exitWaiter: CheckedContinuation<Void, Never>?

  func sleep(_ duration: TimeInterval) async throws {
    requestedDuration = duration
    sleeping = true
    sleepWaiter?.resume(returning: true)
    sleepWaiter = nil
    if !resumed {
      await withCheckedContinuation { resumeWaiter = $0 }
    }
    exited = true
    exitWaiter?.resume()
    exitWaiter = nil
  }

  func waitUntilSleeping(timeoutSeconds: Double = 2) async -> Bool {
    if sleeping { return true }
    let timeoutTask = Task {
      try? await Task.sleep(for: .seconds(timeoutSeconds))
      self.timeoutSleepWaiter()
    }
    let result = await withCheckedContinuation { sleepWaiter = $0 }
    timeoutTask.cancel()
    return result
  }

  private func timeoutSleepWaiter() {
    sleepWaiter?.resume(returning: false)
    sleepWaiter = nil
  }

  func resume() {
    resumed = true
    resumeWaiter?.resume()
    resumeWaiter = nil
  }

  func waitUntilExited() async {
    if !exited {
      await withCheckedContinuation { exitWaiter = $0 }
    }
  }
}

private final class PendingInput: RecordingInput {
  struct Request {
    let id: UInt64
    let fromHold: Bool
    let completion: @MainActor (Result<PreparedMicrophone, Error>) -> Void

    @MainActor func succeed(unopened: Microphone? = nil, tailDrain: TimeInterval = 0) {
      completion(
        .success(
          PreparedMicrophone(
            Microphone(id: "built-in", name: "Built-in"), unopened: unopened, tailDrain: tailDrain))
      )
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
  var stopCount = 0
  let pcm = Data([1, 2, 3, 4])
  private var captured = Data()
  private(set) var stoppedAudio = Data()

  func startHoldingAudio(using microphone: Microphone?) {}

  func prepare(
    using microphone: Microphone?, fromHold: Bool, sessionID: UInt64,
    completion: @escaping @MainActor (Result<PreparedMicrophone, Error>) -> Void
  ) {
    requests.append(Request(id: sessionID, fromHold: fromHold, completion: completion))
  }

  func startStreaming(sessionID: UInt64) {
    streaming.append(sessionID)
    captured = Data()
    emit(pcm)
  }

  func emit(_ chunk: Data) {
    captured.append(chunk)
    onPCMChunk?(chunk)
  }

  func cancelPreparation(keeping completion: (@MainActor (AudioRecording) -> Void)?) {
    keepRecording = completion
    discards += 1
  }

  func stop() -> AudioRecording {
    stopCount += 1
    stoppedAudio = captured
    return AudioRecording(pcmData: captured, duration: 0.1)
  }
}

private struct FailingTextProcessor: TextProcessor {
  let onDictate: @MainActor @Sendable () -> Void
  private var failure: TextProcessorError { .requestFailed("Rate limit reached.") }

  func dictate(_ transcript: String, configuration: LLMConfiguration) async throws -> String {
    await onDictate()
    throw failure
  }

  func translate(
    _ transcript: String, targetLanguage: TranslationLanguage, configuration: LLMConfiguration
  ) async throws -> String { throw failure }

  func validate(configuration: LLMConfiguration) async throws { throw failure }

  func listModels(baseURL: String, apiKey: String) async throws -> [String] { throw failure }

  func reviewVocabulary(
    _ candidates: [VocabularyCandidate], configuration: LLMConfiguration
  ) async throws -> [VocabularyReviewDecision] { throw failure }
}

private final class TestSpeechEngine: SpeechEngine {
  var onEvent: ((UInt64, SpeechEngineEvent) -> Void)?
  var onFinish: (() -> Void)?
  var starts = 0
  var cancellations = 0
  var finishes = 0
  var received = Data()

  func start(sessionID: UInt64) throws { starts += 1 }
  func send(_ pcm: Data) { received.append(pcm) }
  func cancel() { cancellations += 1 }
  func finish() {
    finishes += 1
    onFinish?()
  }
}
