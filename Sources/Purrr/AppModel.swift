import AVFoundation
import AppKit
import Combine
import Foundation
import OSLog

enum ConnectionTestStatus: Equatable {
  case idle
  case testing
  case succeeded
  case failed(String)
}

enum ModelListStatus: Equatable {
  case idle
  case loading
  case loaded
  /// Normal for many OpenAI-compatible APIs: the model name has to be typed.
  case unavailable
  case failed(String)
}

enum SettingsTab: Hashable {
  case general, llm, prompts, vocabulary
}

@MainActor
final class AppModel: ObservableObject {
  private static let startupLogger = Logger(
    subsystem: "io.github.kaiix.purrr", category: "RecordingStartup")

  @Published private(set) var phase: SessionPhase = .idle
  @Published private(set) var activeMode: SessionMode?
  // Meter ticks belong to the waveform, not every view observing this model.
  let audioLevel = CurrentValueSubject<Double?, Never>(nil)
  @Published private(set) var elapsed: TimeInterval = 0
  @Published private(set) var statusMessage: String = ""
  @Published private(set) var failureTitle = "Failed"
  @Published private(set) var successTitle = ""
  // The text is safe, but something the user should know about went wrong.
  @Published private(set) var successHasProblem = false
  // The Settings tab that fixes the current failure, when there is one.
  @Published private(set) var failureAction: SettingsTab?
  @Published private(set) var connectionTestStatus: ConnectionTestStatus = .idle
  @Published private(set) var availableLLMModels: [String] = []
  @Published private(set) var modelListStatus: ModelListStatus = .idle
  @Published private(set) var shortcutWarning: String?
  @Published var settingsTab: SettingsTab = .general
  @Published var vocabularyEditRequest: UUID?
  @Published var historySelectionRequest: UUID?
  @Published var vocabularySuggestionRequest: String?

  let settings: AppSettings
  let history: HistoryStore
  let vocabulary: VocabularyStore

  private let shortcuts = GlobalShortcutMonitor()
  private let audioRecorder: any RecordingInput
  private let speechEngine: any SpeechEngine
  let speechModel: SpeechModelStore
  private let textProcessor: any TextProcessor
  private let delivery: TextDeliveryService
  private let screenContextCapture: any ScreenContextCapturing
  private let screenContextGraceTimeout: TimeInterval
  private let submittedTextObserver = SubmittedTextObserver()
  private let windows = AppWindowCoordinator()
  private let showMicrophoneNotice: @MainActor (String) -> Void
  private var microphoneAnnouncer: MicrophoneAnnouncer
  // Set until the first sound arrives, so the notice never names a microphone that is still waking.
  private var unannouncedMicrophone: (chosen: Microphone?, used: Microphone)?
  private var destination: CapturedDestination?
  private var destinationRecoveryTask: Task<Void, Never>?
  private var screenContextTask: Task<Void, Never>?
  private var capturedScreenContext: ScreenContextSnapshot?
  private var activeTargetLanguage: TranslationLanguage?
  private var isRequestingPermission = false
  private var finishWhenReady = false
  private var isHoldSession = false
  private var isHoldingAudio = false
  private var currentSessionID: UInt64 = 0
  private var pendingRecording: AudioRecording?
  private var pendingTranscript: String?
  private var metrics = SessionMetrics()
  private var speechFinishedAt: TimeInterval?
  private let uptime: () -> TimeInterval
  private var isStripHovered = false
  private var pendingRetryID: UUID?
  private var sessionStartedAt: Date?
  private var clockTask: Task<Void, Never>?
  private var tailDrainTask: Task<Void, Never>?
  private var activeTailDrain: TimeInterval = 0
  private let tailDrainSleep: @Sendable (TimeInterval) async throws -> Void
  private var connectionTestTask: Task<Void, Never>?
  private var escapeMonitor: Any?
  private var cancellables: Set<AnyCancellable> = []
  private var cleanupTimer: Timer?
  private var vocabularyReviewTasks: [UUID: Task<Void, Never>] = [:]
  private var reviewingCandidateIDs = Set<String>()

  private var panelController: TranscriptionPanelController?
  private lazy var vocabularyNotices = VocabularyNoticeController(vocabulary: vocabulary)

  init(
    settings: AppSettings,
    history: HistoryStore,
    vocabularyStore: VocabularyStore? = nil,
    delivery: TextDeliveryService = TextDeliveryService(),
    audioRecorder: any RecordingInput = AudioRecorder(),
    speechModel: SpeechModelStore? = nil,
    speechEngine: (any SpeechEngine)? = nil,
    textProcessor: any TextProcessor = OpenAICompatibleTextProcessor(),
    screenContextCapture: any ScreenContextCapturing = ScreenContextCapture(),
    screenContextGraceTimeout: TimeInterval = 0.05,
    tailDrainSleep: @escaping @Sendable (TimeInterval) async throws -> Void = {
      try await Task.sleep(for: .seconds($0))
    },
    uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
    showMicrophoneNotice: (@MainActor (String) -> Void)? = nil
  ) {
    self.uptime = uptime
    self.settings = settings
    self.history = history
    self.vocabulary = vocabularyStore ?? VocabularyStore()
    self.delivery = delivery
    self.screenContextCapture = screenContextCapture
    self.screenContextGraceTimeout = screenContextGraceTimeout
    self.audioRecorder = audioRecorder
    let speechModel = speechModel ?? SpeechModelStore()
    self.speechModel = speechModel
    let speechEngine =
      speechEngine
      ?? SelectedSpeechEngine(
        doubaoIme: DoubaoImeSpeechEngine(),
        onDevice: LocalSpeechEngine {
          try MainActor.assumeIsolated { try speechModel.installedModel() }
        },
        selection: { MainActor.assumeIsolated { settings.speechEngine } })
    self.speechEngine = speechEngine
    self.textProcessor = textProcessor
    self.tailDrainSleep = tailDrainSleep
    let microphoneNotice = MicrophoneNoticeController()
    self.showMicrophoneNotice = showMicrophoneNotice ?? { microphoneNotice.show($0) }
    self.microphoneAnnouncer = MicrophoneAnnouncer(lastUsedID: settings.lastUsedMicrophoneID)

    vocabularyNotices.onEdit = { [weak self] id in
      self?.editVocabularyWord(id: id)
    }
    vocabularyNotices.onReview = { [weak self] id in
      guard let self else { return }
      self.settingsTab = .vocabulary
      self.vocabularySuggestionRequest = id
      self.showSettings()
    }
    $phase.sink { [weak vocabularyNotices] phase in
      vocabularyNotices?.setSuspended(phase != .idle)
    }.store(in: &cancellables)

    history.$entries
      .combineLatest(vocabulary.$collectsEdits)
      .sink { [weak vocabulary] entries, enabled in
        vocabulary?.refresh(from: entries, collectingEdits: enabled)
      }
      .store(in: &cancellables)

    shortcuts.onKey = { [weak self] event in
      MainActor.assumeIsolated {
        self?.handleKey(event)
      }
    }
    shortcuts.onRegistrationChange = { [weak self] message in
      Task { @MainActor in
        self?.shortcutWarning = message
      }
    }
    let submittedTextObserver = self.submittedTextObserver
    shortcuts.onUserInteraction = { [weak delivery] in
      delivery?.handleUserInteraction()
    }
    shortcuts.onKeyDown = { [weak submittedTextObserver] event in
      submittedTextObserver?.handleKeyDown(event)
    }
    shortcuts.onPointerDown = { [weak submittedTextObserver] location in
      submittedTextObserver?.handlePointerDown(at: location)
    }
    shortcuts.onPasteReleased = { [weak delivery] in
      delivery?.handlePasteReleased()
    }
    submittedTextObserver.onUpdate = { [weak self] id, outcome in
      Task { @MainActor in
        guard let self else { return }
        self.history.applySubmissionOutcome(id: id, outcome: outcome)
        guard case .confirmed = outcome else { return }
        self.startVocabularyReview(
          self.vocabulary.unreviewedCandidates.filter { $0.historyID == id }, automaticallyAdd: true
        )
      }
    }
    speechEngine.onEvent = { [weak self] sessionID, event in
      Task { @MainActor in
        self?.handleSpeechEvent(sessionID: sessionID, event: event)
      }
    }
    audioRecorder.onPCMChunk = { [weak speechEngine] chunk in
      speechEngine?.send(chunk)
    }
    audioRecorder.onLevel = { [weak self] id, level in
      DispatchQueue.main.async {
        guard let self, self.currentSessionID == id, self.phase == .recording else { return }
        self.audioLevel.send(level)
        self.announceMicrophoneIfNeeded()
      }
    }
    NotificationCenter.default.publisher(for: AVCaptureDevice.wasConnectedNotification)
      .compactMap { ($0.object as? AVCaptureDevice)?.uniqueID }
      .receive(on: DispatchQueue.main)
      .sink { [weak self] id in
        self?.microphoneAnnouncer.microphoneConnected(id: id)
      }
      .store(in: &cancellables)
    audioRecorder.onInterruption = { [weak self] id in
      DispatchQueue.main.async {
        guard let self, self.currentSessionID == id else { return }
        self.handleRecordingInterruption()
      }
    }

    NotificationCenter.default.publisher(for: .purrrShowSettings)
      .sink { [weak self] _ in
        Task { @MainActor in
          self?.showSettings()
        }
      }
      .store(in: &cancellables)

    cleanupTimer = Timer.scheduledTimer(withTimeInterval: 60 * 30, repeats: true) {
      [weak self] _ in
      Task { @MainActor in
        self?.history.cleanupExpired()
      }
    }
  }

  func prepareForShortcuts() {
    guard panelController == nil else { return }
    panelController = TranscriptionPanelController(model: self)
    panelController?.prepare()
    installEscapeMonitor()
    settings.$dictateBindings
      .combineLatest(settings.$translateBindings)
      .sink { [weak self] dictate, translate in
        guard let self else { return }
        self.shortcutWarning = nil
        self.shortcuts.register(dictate: dictate, translate: translate)
      }
      .store(in: &cancellables)
  }

  deinit {
    for task in vocabularyReviewTasks.values { task.cancel() }
    destinationRecoveryTask?.cancel()
    screenContextTask?.cancel()
    clockTask?.cancel()
    tailDrainTask?.cancel()
    connectionTestTask?.cancel()
    cleanupTimer?.invalidate()
    if let escapeMonitor {
      NSEvent.removeMonitor(escapeMonitor)
    }
  }

  var remainingTime: TimeInterval {
    max(0, 9 * 60 - elapsed)
  }

  var isInFinalMinute: Bool {
    elapsed >= 8 * 60
  }

  func showSettings() {
    windows.showSettings(settings: settings, model: self)
  }

  func editVocabularyWord(id: UUID) {
    guard vocabulary.words.contains(where: { $0.id == id }) else { return }
    settingsTab = .vocabulary
    vocabularyEditRequest = id
    showSettings()
  }

  func reviewVocabularyEdits() {
    startVocabularyReview(vocabulary.unreviewedCandidates, automaticallyAdd: false)
  }

  private func startVocabularyReview(_ candidates: [VocabularyCandidate], automaticallyAdd: Bool) {
    guard settings.llmEnabled, settings.isLLMConfigured, vocabulary.collectsEdits else { return }
    let proposals = Array(
      candidates.filter { !reviewingCandidateIDs.contains($0.id) }
        .prefix(VocabularySemanticReview.maximumBatchSize))
    guard !proposals.isEmpty else { return }
    let configuration = llmConfiguration()
    let id = UUID()
    reviewingCandidateIDs.formUnion(proposals.map(\.id))
    vocabulary.beginReview()
    vocabularyReviewTasks[id] = Task { @MainActor [weak self] in
      guard let self else { return }
      var failure: String?
      defer {
        self.reviewingCandidateIDs.subtract(proposals.map(\.id))
        self.vocabularyReviewTasks[id] = nil
        self.vocabulary.finishReview(error: failure)
      }
      do {
        let decisions = try await self.textProcessor.reviewVocabulary(
          proposals, configuration: configuration)
        guard !Task.isCancelled, self.settings.llmEnabled, self.settings.isLLMConfigured,
          self.settings.baseURL == configuration.baseURL,
          self.settings.apiKey == configuration.apiKey, self.settings.model == configuration.model
        else { return }
        // Recheck deletion, expiry, retries, and the collection toggle after the network wait.
        self.vocabulary.refresh(from: self.history.entries)
        let added = try self.vocabulary.applyReview(
          decisions, proposals: proposals, automaticallyAdd: automaticallyAdd
        )
        self.vocabularyNotices.enqueue(added)
        let proposalIDs = Set(proposals.map(\.id))
        self.vocabularyNotices.enqueue(
          suggestions: self.vocabulary.candidates.filter {
            proposalIDs.contains($0.id) && !$0.isSemanticallyReviewed
          })
      } catch {
        if !Task.isCancelled {
          failure =
            "Check failed. Nothing was added."
        }
      }
    }
  }

  func showHistory(selecting id: UUID? = nil) {
    historySelectionRequest = id
    windows.showHistory(history: history, model: self)
  }

  func toggle(
    _ mode: SessionMode, triggeredAt: TimeInterval = ProcessInfo.processInfo.systemUptime
  ) {
    if phase.canFinishRecording {
      guard activeMode == mode else { return }
      stopRecording()
      return
    }
    startSession(mode, isHold: false, triggeredAt: triggeredAt)
  }

  private var canStartSession: Bool {
    guard !isRequestingPermission else { return false }
    if case .failed = phase { return true }
    return phase == .idle || phase == .succeeded
  }

  private func startSession(_ mode: SessionMode, isHold: Bool, triggeredAt: TimeInterval) {
    // If setup fails, a speculative hold must never reach History or the speech service.
    defer { discardHeldAudio() }
    guard canStartSession else { return }
    if phase != .idle {
      // A new attempt replaces the last result, along with its scheduled dismissal.
      currentSessionID &+= 1
      resetSession()
      panelController?.hide()
    }
    let beganAt = ProcessInfo.processInfo.systemUptime
    if settings.llmEnabled && !settings.isLLMConfigured {
      showTransientFailure("Finish LLM setup first.", title: "Set up LLM", action: .llm)
      return
    }
    if mode == .translate && !settings.llmEnabled {
      showTransientFailure(
        "Turn on the LLM to use Translate.", title: "LLM is off", action: .llm)
      return
    }
    let requestedDestination = delivery.captureDestination()
    if !shortcuts.observesUserInteraction { delivery.handleUserInteraction() }
    let capturedAt = ProcessInfo.processInfo.systemUptime
    func start() {
      destination = requestedDestination
      isHoldSession = isHold
      begin(mode, triggeredAt: triggeredAt, beganAt: beganAt, capturedAt: capturedAt)
    }
    if audioRecorder.hasPermission {
      start()
    } else {
      isRequestingPermission = true
      Task {
        defer { isRequestingPermission = false }
        guard await audioRecorder.requestPermission() else {
          showMicrophoneBlocked()
          return
        }
        // A hold is usually over by the time the user dismisses the permission prompt.
        if !isHold { start() }
      }
    }
  }

  /// Audio recorded before a key press is understood stays in memory, so a key combination that
  /// merely contains a bound modifier never sends or saves any.
  func handleKey(_ event: GlobalShortcutMonitor.KeyEvent) {
    let isRecordingMode = phase.canFinishRecording && activeMode == event.mode && !isHoldSession
    switch KeyAction(for: event.kind, binding: event.binding, isRecording: isRecordingMode) {
    case .none:
      break
    case .prepare:
      guard canStartSession, audioRecorder.hasPermission else { return }
      isHoldingAudio = true
      audioRecorder.startHoldingAudio(using: settings.microphone)
    case .discard:
      discardHeldAudio()
    case .start:
      startSession(event.mode, isHold: false, triggeredAt: event.time)
    case .startHold:
      startSession(event.mode, isHold: true, triggeredAt: event.time)
    case .finish:
      stopRecording()
    case .finishHold:
      if isHoldSession { stopRecording() }
    }
  }

  private func discardHeldAudio() {
    guard isHoldingAudio else { return }
    isHoldingAudio = false
    audioRecorder.cancelPreparation(keeping: nil)
  }

  func cancelRecording() {
    guard phase.canFinishRecording, let mode = activeMode else { return }
    if phase == .starting {
      abortStartup()
      return
    }
    currentSessionID &+= 1
    let recording = audioRecorder.stop()
    speechEngine.cancel()
    stopClock()
    history.add(
      mode: mode,
      recording: recording,
      rawTranscript: nil,
      processedText: nil,
      targetLanguage: activeTargetLanguage,
      status: .dismissed,
      failureMessage: "Canceled",
      metrics: metrics
    )
    resetSession()
    panelController?.hide()
  }

  func cancelProcessing() {
    guard phase == .recognizing || phase == .processing else { return }
    if tailDrainTask != nil { stopCapture() }
    speechEngine.cancel()
    // Results that arrive after this belong to a session that no longer exists.
    currentSessionID &+= 1
    if let retryID = pendingRetryID {
      history.update(
        id: retryID,
        rawTranscript: pendingTranscript,
        processedText: nil,
        status: .dismissed,
        failureMessage: "Canceled",
        metrics: metrics
      )
    } else if let mode = activeMode {
      history.add(
        mode: mode,
        recording: pendingRecording,
        rawTranscript: pendingTranscript,
        processedText: nil,
        targetLanguage: activeTargetLanguage,
        status: .dismissed,
        failureMessage: "Canceled",
        metrics: metrics
      )
    }
    resetSession()
    panelController?.hide()
  }

  func cancel() {
    if phase.canFinishRecording {
      cancelRecording()
    } else {
      cancelProcessing()
    }
  }

  func openFailureFix() {
    guard let tab = failureAction else { return }
    currentSessionID &+= 1
    resetSession()
    panelController?.hide()
    settingsTab = tab
    showSettings()
  }

  func setStripHovering(_ hovering: Bool) {
    isStripHovered = hovering
  }

  func retry(_ entry: HistoryEntry) {
    guard phase == .idle, !isRequestingPermission else { return }
    guard entry.expiresAt > Date() else {
      showTransientFailure("This recording has expired.", title: "Expired")
      return
    }
    let retryNeedsLanguageModel =
      entry.mode == .translate || entry.failureStage == .languageModel
    if retryNeedsLanguageModel && !settings.llmEnabled {
      showTransientFailure("Turn on the LLM to retry.", title: "LLM is off", action: .llm)
      return
    }
    if settings.llmEnabled && !settings.isLLMConfigured {
      showTransientFailure("Finish LLM setup first.", title: "Set up LLM", action: .llm)
      return
    }

    pendingRetryID = entry.id
    activeMode = entry.mode
    activeTargetLanguage = entry.targetLanguage
    history.markRetrying(id: entry.id)
    panelController?.show()

    if entry.failureStage == .languageModel,
      let source = entry.rawTranscript,
      !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    {
      phase = .processing
      metrics = entry.metrics ?? SessionMetrics()
      metrics.processingTime = nil
      Task {
        await processTranscript(source)
      }
      return
    }

    guard let pcm = history.pcmAudio(for: entry) else {
      finishRetryFailure("The audio is no longer available.", stage: .speechRecognition)
      return
    }

    currentSessionID &+= 1
    phase = .recognizing
    metrics = SessionMetrics(engine: settings.speechEngine)
    do {
      try speechEngine.start(sessionID: currentSessionID)
      let chunkSize = 6_400
      var offset = 0
      while offset < pcm.count {
        let end = min(offset + chunkSize, pcm.count)
        speechEngine.send(pcm.subdata(in: offset..<end))
        offset = end
      }
      speechEngine.finish()
    } catch {
      finishRetryFailure(error.localizedDescription, stage: .speechRecognition)
    }
  }

  @discardableResult
  func testLLMConnection() -> Task<Void, Never>? {
    connectionTestTask?.cancel()
    connectionTestTask = nil
    guard settings.isLLMConfigured else {
      connectionTestStatus = .failed("Add a base URL, API key, and model first.")
      return nil
    }
    connectionTestStatus = .testing
    let configuration = llmConfiguration()
    let task = Task { [weak self] in
      guard let self else { return }
      do {
        try await self.textProcessor.validate(configuration: configuration)
        guard !Task.isCancelled else { return }
        self.connectionTestTask = nil
        self.connectionTestStatus = .succeeded
      } catch {
        guard !Task.isCancelled else { return }
        self.connectionTestTask = nil
        self.connectionTestStatus = .failed(error.localizedDescription)
      }
    }
    connectionTestTask = task
    return task
  }

  // Loaded models only suggest names: a model typed by hand is kept even when the provider
  // cannot list models or lists others, because many OpenAI-compatible APIs have no /models.
  @discardableResult
  func refreshLLMModels() -> Task<Void, Never>? {
    guard settings.hasLLMCredentials else {
      modelListStatus = .failed("Add a base URL and API key first.")
      return nil
    }

    modelListStatus = .loading
    let baseURL = settings.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
    let apiKey = settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    return Task {
      do {
        let models = try await textProcessor.listModels(baseURL: baseURL, apiKey: apiKey)
        guard !models.isEmpty else {
          availableLLMModels = []
          modelListStatus = .unavailable
          return
        }
        availableLLMModels = models
        if settings.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          settings.model = models[0]
        }
        modelListStatus = .loaded
      } catch TextProcessorError.modelListUnavailable {
        availableLLMModels = []
        modelListStatus = .unavailable
      } catch {
        availableLLMModels = []
        modelListStatus = .failed("Couldn’t load models. \(error.localizedDescription)")
      }
    }
  }

  func invalidateLLMModels() {
    availableLLMModels = []
    modelListStatus = .idle
    invalidateLLMConnectionTest()
  }

  func invalidateLLMConnectionTest() {
    connectionTestTask?.cancel()
    connectionTestTask = nil
    connectionTestStatus = .idle
  }

  func requestAccessibilityPermission() {
    TextDeliveryService.requestAccessibilityPermission()
  }

  func refreshGlobalShortcuts() {
    installEscapeMonitor()
    shortcuts.register(
      dictate: settings.dictateBindings,
      translate: settings.translateBindings
    )
  }

  func setShortcutsSuspended(_ suspended: Bool) {
    shortcuts.isSuspended = suspended
  }

  private func begin(
    _ mode: SessionMode, triggeredAt: TimeInterval, beganAt: TimeInterval, capturedAt: TimeInterval
  ) {
    let permittedAt = ProcessInfo.processInfo.systemUptime

    currentSessionID &+= 1
    activeMode = mode
    activeTargetLanguage = mode == .translate ? settings.targetLanguage : nil
    pendingRetryID = nil
    pendingRecording = nil
    metrics = SessionMetrics(engine: settings.speechEngine)
    speechFinishedAt = nil
    elapsed = 0
    audioLevel.send(nil)

    let sessionID = currentSessionID
    do {
      try speechEngine.start(sessionID: sessionID)
    } catch {
      speechEngine.cancel()
      resetSession()
      switch error {
      case SpeechEngineError.modelMissing, SpeechEngineError.modelDownloading:
        showTransientFailure(
          error.localizedDescription, title: "No speech model", action: .general)
      default:
        showTransientFailure(error.localizedDescription)
      }
      return
    }

    let speechStartedAt = ProcessInfo.processInfo.systemUptime
    let chosen = settings.microphone
    phase = .starting
    audioRecorder.prepare(using: chosen, fromHold: isHoldingAudio, sessionID: sessionID) {
      [weak self] result in
      guard let self, self.currentSessionID == sessionID, self.phase == .starting else { return }
      switch result {
      case .success(let prepared):
        let readyAt = ProcessInfo.processInfo.systemUptime
        Self.startupLogger.info(
          "Recording ready (ms): audio=\((readyAt - speechStartedAt) * 1_000, format: .fixed(precision: 1)) total=\((readyAt - triggeredAt) * 1_000, format: .fixed(precision: 1))"
        )
        self.activeTailDrain = prepared.tailDrain
        self.unannouncedMicrophone = (prepared.unopened ?? chosen, prepared.microphone)
        self.audioRecorder.startStreaming(sessionID: sessionID)
        self.phase = .recording
        self.sessionStartedAt = Date()
        if self.finishWhenReady {
          self.stopRecording()
          return
        }
        self.startClock()
      case .failure(let error):
        self.abortStartup(failure: error.localizedDescription)
      }
    }
    // A confirmed hold now belongs to this session, not the tentative key press.
    isHoldingAudio = false
    let panelPreparedAt = ProcessInfo.processInfo.systemUptime
    panelController?.show(opening: true)
    let presentedAt = ProcessInfo.processInfo.systemUptime
    startDestinationRecovery()
    startScreenContextCapture(for: mode)
    // Audio readiness overlaps presentation. Neither number measures compositor latency.
    Self.startupLogger.info(
      "Recording startup (ms): dispatch=\((beganAt - triggeredAt) * 1_000, format: .fixed(precision: 1)) capture=\((capturedAt - beganAt) * 1_000, format: .fixed(precision: 1)) permission=\((permittedAt - capturedAt) * 1_000, format: .fixed(precision: 1)) speechSetup=\((speechStartedAt - permittedAt) * 1_000, format: .fixed(precision: 1)) ui=\((panelPreparedAt - speechStartedAt) * 1_000, format: .fixed(precision: 1)) present=\((presentedAt - panelPreparedAt) * 1_000, format: .fixed(precision: 1)) total=\((presentedAt - triggeredAt) * 1_000, format: .fixed(precision: 1))"
    )
  }

  private func announceMicrophoneIfNeeded() {
    guard let (chosen, used) = unannouncedMicrophone else { return }
    unannouncedMicrophone = nil
    let message = microphoneAnnouncer.message(chosen: chosen, used: used)
    settings.lastUsedMicrophoneID = used.id
    if let message { showMicrophoneNotice(message) }
  }

  private func abortStartup(failure: String? = nil) {
    guard let mode = activeMode else { return }
    currentSessionID &+= 1
    speechEngine.cancel()
    // Keep only audio from a confirmed session, even if another starts before cleanup.
    audioRecorder.cancelPreparation { [history, activeTargetLanguage, metrics] recording in
      history.add(
        mode: mode, recording: recording, rawTranscript: nil, processedText: nil,
        targetLanguage: activeTargetLanguage, status: failure == nil ? .dismissed : .failed,
        failureStage: failure == nil ? nil : .speechRecognition,
        failureMessage: failure ?? "Canceled", metrics: metrics)
    }
    resetSession()
    if let failure {
      showTransientFailure(failure)
    } else {
      panelController?.hide()
    }
  }

  private func startDestinationRecovery() {
    destinationRecoveryTask?.cancel()
    destinationRecoveryTask = nil
    guard destination != nil, destination?.focusedElement == nil else { return }
    let sessionID = currentSessionID
    destinationRecoveryTask = Task { [weak self, delivery] in
      guard let element = await delivery.recoverFocusedElement(),
        !Task.isCancelled, let self, self.currentSessionID == sessionID
      else { return }
      self.destination?.focusedElement = element
      if let mode = self.activeMode, self.phase.canFinishRecording {
        self.startScreenContextCapture(for: mode)
      }
    }
  }

  private func shouldCaptureScreenContext(for mode: SessionMode) -> Bool {
    settings.onScreenContextEnabled
      && (mode == .translate || settings.llmEnabled)
      && settings.isLLMConfigured
      && pendingRetryID == nil
  }

  private func startScreenContextCapture(for mode: SessionMode) {
    screenContextTask?.cancel()
    screenContextTask = nil
    guard shouldCaptureScreenContext(for: mode), let destination else {
      capturedScreenContext = nil
      return
    }
    let sessionID = currentSessionID
    let capture = screenContextCapture
    screenContextTask = Task { [weak self] in
      let outcome = await capture.capture(for: destination)
      guard !Task.isCancelled else { return }
      await MainActor.run {
        guard let self, self.currentSessionID == sessionID else { return }
        switch outcome {
        case .captured(let snapshot) where !snapshot.isEmpty:
          self.capturedScreenContext = snapshot
        case .refused:
          self.capturedScreenContext = nil
        case .captured, .unavailable:
          break
        }
      }
    }
  }

  private func resolveContextTerms(
    for transcript: String,
    mode: SessionMode,
    sessionID: UInt64,
    excluding vocabularyTerms: [String]
  ) async -> [ContextTerm] {
    let task = screenContextTask
    screenContextTask = nil
    guard shouldCaptureScreenContext(for: mode) else {
      task?.cancel()
      capturedScreenContext = nil
      return []
    }
    if let task, capturedScreenContext == nil, screenContextGraceTimeout > 0 {
      let grace = screenContextGraceTimeout
      let timeout = Task {
        try? await Task.sleep(for: .seconds(grace))
        task.cancel()
      }
      await task.value
      timeout.cancel()
    }
    task?.cancel()
    guard sessionID == currentSessionID else { return [] }
    let resolved = capturedScreenContext
    capturedScreenContext = nil
    guard let resolved, !resolved.isEmpty else { return [] }
    return await Task.detached(priority: .userInitiated) {
      ScreenContextMatcher.match(
        snapshot: resolved,
        transcript: transcript,
        excluding: vocabularyTerms
      )
    }.value
  }

  private func handleRecordingInterruption() {
    if phase == .starting {
      finishWhenReady = true
      return
    }
    if tailDrainTask != nil {
      finishStopRecording()
      return
    }
    guard phase == .recording else { return }
    stopClock()
    audioLevel.send(nil)
    phase = .recognizing
    finishStopRecording()
  }

  private func stopRecording() {
    if phase == .starting {
      finishWhenReady = true
      return
    }
    guard phase == .recording else { return }
    stopClock()
    audioLevel.send(nil)
    phase = .recognizing
    let drain = activeTailDrain
    guard drain > 0 else {
      finishStopRecording()
      return
    }
    let sleep = tailDrainSleep
    tailDrainTask = Task { [weak self] in
      do {
        try await sleep(drain)
      } catch {
        return
      }
      guard !Task.isCancelled, let self else { return }
      self.finishStopRecording()
    }
  }

  private func stopCapture() {
    tailDrainTask?.cancel()
    tailDrainTask = nil
    pendingRecording = audioRecorder.stop()
  }

  private func finishStopRecording() {
    stopCapture()
    speechFinishedAt = uptime()
    speechEngine.finish()
  }

  private func handleSpeechEvent(sessionID: UInt64, event: SpeechEngineEvent) {
    guard sessionID == currentSessionID else { return }
    switch event {
    case .connecting, .ready, .interim:
      break
    case .final(let text):
      metrics.recognitionTime = speechFinishedAt.map { uptime() - $0 }
      let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !value.isEmpty else {
        finishEmptySession()
        return
      }
      Task {
        guard sessionID == currentSessionID else { return }
        await processTranscript(value)
      }
    case .failed(let message):
      if phase == .starting {
        abortStartup(failure: message)
        return
      }
      if phase == .recording || tailDrainTask != nil {
        stopCapture()
        stopClock()
      }
      finishFailure(message, stage: .speechRecognition)
    case .cancelled:
      break
    }
  }

  private func processTranscript(_ transcript: String) async {
    guard let mode = activeMode else { return }
    let sessionID = currentSessionID
    pendingTranscript = transcript
    let baseConfiguration = llmConfiguration(includeVocabulary: true)
    let contextTerms = await resolveContextTerms(
      for: transcript,
      mode: mode,
      sessionID: sessionID,
      excluding: baseConfiguration.vocabulary
    )
    guard sessionID == currentSessionID else { return }
    var configuration = baseConfiguration
    configuration.contextTerms = contextTerms
    if settings.fitsExistingText, settings.isLLMConfigured,
      mode == .translate || settings.llmEnabled,
      pendingRetryID == nil, let destination
    {
      // Read as late as possible, because the cursor can move while the user speaks.
      configuration.insertionPoint = await screenContextCapture.insertionPoint(for: destination)
      guard sessionID == currentSessionID else { return }
    }
    var output = transcript
    var usedFallback = false
    var fallbackMessage: String?

    if mode == .translate || settings.llmEnabled {
      phase = .processing
      do {
        let startedAt = uptime()
        defer {
          if sessionID == currentSessionID { metrics.processingTime = uptime() - startedAt }
        }
        switch mode {
        case .dictate:
          output = try await textProcessor.dictate(
            transcript,
            configuration: configuration
          )
        case .translate:
          output = try await textProcessor.translate(
            transcript,
            targetLanguage: activeTargetLanguage ?? settings.targetLanguage,
            configuration: configuration
          )
        }
      } catch {
        guard sessionID == currentSessionID else { return }
        if mode == .translate {
          finishFailure(
            error.localizedDescription,
            stage: .languageModel,
            sourceText: transcript
          )
          return
        }
        output = transcript
        usedFallback = true
        fallbackMessage = error.localizedDescription
      }
    }
    // Cancelled while the LLM was working.
    guard sessionID == currentSessionID else { return }

    if let retryID = pendingRetryID {
      history.update(
        id: retryID,
        rawTranscript: transcript,
        processedText: output,
        status: .succeeded,
        failureStage: usedFallback ? .languageModel : nil,
        failureMessage: fallbackMessage,
        usedRawFallback: usedFallback,
        metrics: metrics
      )
      if let fallbackMessage {
        showUnpolished(fallbackMessage)
      } else {
        showSuccess("Done")
      }
      return
    }

    destinationRecoveryTask?.cancel()
    phase = .delivering
    // Spaces that join the text to its surroundings are not part of what the user said.
    let insertedText = output
    output = output.trimmingCharacters(in: .whitespacesAndNewlines)
    let preparedObservation = submittedTextObserver.prepare(
      destination: destination,
      processedText: output
    )
    let deliveryResult = delivery.deliver(insertedText, to: destination)
    let historyID = UUID()
    let isObservingSubmission: Bool
    if case .pasted = deliveryResult, let preparedObservation {
      isObservingSubmission = submittedTextObserver.start(
        entryID: historyID,
        prepared: preparedObservation
      )
    } else {
      isObservingSubmission = false
    }
    history.add(
      id: historyID,
      mode: mode,
      recording: pendingRecording,
      rawTranscript: transcript,
      processedText: output,
      submissionState: isObservingSubmission ? .pending : .notObserved,
      targetLanguage: activeTargetLanguage,
      status: .succeeded,
      failureStage: usedFallback ? .languageModel : nil,
      failureMessage: fallbackMessage,
      usedRawFallback: usedFallback,
      metrics: metrics
    )
    if case .pasted = deliveryResult {
      if let fallbackMessage {
        showUnpolished(fallbackMessage)
      } else {
        showSuccess(deliveryResult.message)
      }
    } else {
      // Getting the text into place matters more than how it was processed.
      var hasProblem = false
      if case .copiedBecausePasteFailed = deliveryResult { hasProblem = true }
      showSuccess(
        deliveryResult.message, title: deliveryResult.title, hasProblem: hasProblem, lingers: true)
    }
  }

  private func finishEmptySession() {
    if pendingRetryID != nil {
      finishRetryFailure("No speech detected.", stage: .speechRecognition, title: "No speech")
    } else if let mode = activeMode {
      history.add(
        mode: mode,
        recording: pendingRecording,
        rawTranscript: nil,
        processedText: nil,
        targetLanguage: activeTargetLanguage,
        status: .dismissed,
        failureStage: .speechRecognition,
        failureMessage: "No speech detected.",
        metrics: metrics
      )
      resetSession()
      showTransientFailure("No speech detected.", title: "No speech")
    }
  }

  private func finishFailure(
    _ message: String,
    stage: FailureStage,
    sourceText: String? = nil
  ) {
    if pendingRetryID != nil {
      finishRetryFailure(message, stage: stage, sourceText: sourceText)
      return
    }
    failureTitle = Self.failureTitle(for: stage)
    if let mode = activeMode {
      history.add(
        mode: mode,
        recording: pendingRecording,
        rawTranscript: sourceText,
        processedText: nil,
        targetLanguage: activeTargetLanguage,
        status: .failed,
        failureStage: stage,
        failureMessage: message,
        metrics: metrics
      )
    }
    phase = .failed(message)
    statusMessage = message
    scheduleReset(after: 2.5)
  }

  private func finishRetryFailure(
    _ message: String,
    stage: FailureStage,
    sourceText: String? = nil,
    title: String? = nil
  ) {
    failureTitle = title ?? Self.failureTitle(for: stage)
    if let retryID = pendingRetryID {
      history.update(
        id: retryID,
        rawTranscript: sourceText,
        processedText: nil,
        status: .failed,
        failureStage: stage,
        failureMessage: message,
        metrics: metrics
      )
    }
    phase = .failed(message)
    statusMessage = message
    scheduleReset(after: 2.5)
  }

  private func showUnpolished(_ reason: String) {
    showSuccess(
      "The LLM failed, so the transcript was used. \(reason)", title: "Not polished",
      hasProblem: true, lingers: true)
  }

  /// `lingers` gives a result with something to read or do as long as a failure.
  private func showSuccess(
    _ message: String, title: String? = nil, hasProblem: Bool = false, lingers: Bool = false
  ) {
    successTitle = title ?? message
    successHasProblem = hasProblem
    phase = .succeeded
    statusMessage = message
    scheduleReset(after: lingers ? 2.5 : 1, holdsWhileHovered: lingers)
  }

  private static func failureTitle(for stage: FailureStage) -> String {
    stage == .languageModel ? "LLM failed" : "Failed"
  }

  private func showMicrophoneBlocked() {
    showTransientFailure(
      "Allow microphone access in System Settings.", title: "Mic blocked", action: .general)
  }

  private func showTransientFailure(
    _ message: String, title: String = "Failed", action: SettingsTab? = nil
  ) {
    failureTitle = title
    failureAction = action
    phase = .failed(message)
    statusMessage = message
    panelController?.show()
    scheduleReset(after: 2.5)
  }

  private func scheduleReset(after delay: TimeInterval, holdsWhileHovered: Bool = true) {
    let scheduledSessionID = currentSessionID
    Task {
      try? await Task.sleep(for: .seconds(delay))
      // Anything with more to read stays up while the pointer is over it.
      while holdsWhileHovered, isStripHovered, !phase.canFinishRecording,
        currentSessionID == scheduledSessionID
      {
        try? await Task.sleep(for: .milliseconds(250))
      }
      guard currentSessionID == scheduledSessionID, !phase.canFinishRecording else { return }
      resetSession()
      panelController?.hide()
    }
  }

  private func resetSession() {
    stopClock()
    tailDrainTask?.cancel()
    tailDrainTask = nil
    activeTailDrain = 0
    unannouncedMicrophone = nil
    phase = .idle
    activeMode = nil
    activeTargetLanguage = nil
    pendingRecording = nil
    pendingTranscript = nil
    metrics = SessionMetrics()
    speechFinishedAt = nil
    pendingRetryID = nil
    failureAction = nil
    isStripHovered = false
    isHoldSession = false
    finishWhenReady = false
    destinationRecoveryTask?.cancel()
    destinationRecoveryTask = nil
    screenContextTask?.cancel()
    screenContextTask = nil
    capturedScreenContext = nil
    destination = nil
    audioLevel.send(nil)
    elapsed = 0
    statusMessage = ""
  }

  private func startClock() {
    clockTask?.cancel()
    clockTask = Task { [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(for: .milliseconds(100))
        guard !Task.isCancelled, let self, self.phase == .recording,
          let startedAt = self.sessionStartedAt
        else { return }
        self.elapsed = Date().timeIntervalSince(startedAt)
        // Keep synchronous Window Server queries out of the opening animation.
        if self.elapsed >= 0.5 { self.panelController?.ensureVisibleWhileRecording() }
        if self.elapsed >= 9 * 60 {
          self.stopRecording()
          return
        }
      }
    }
  }

  private func stopClock() {
    clockTask?.cancel()
    clockTask = nil
    sessionStartedAt = nil
  }

  private func installEscapeMonitor() {
    if let escapeMonitor {
      NSEvent.removeMonitor(escapeMonitor)
    }
    escapeMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
      guard event.keyCode == 53 else { return }
      Task { @MainActor in
        self?.cancel()
      }
    }
  }

  private func llmConfiguration(includeVocabulary: Bool = false) -> LLMConfiguration {
    LLMConfiguration(
      baseURL: settings.baseURL.trimmingCharacters(in: .whitespacesAndNewlines),
      apiKey: settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines),
      model: settings.model.trimmingCharacters(in: .whitespacesAndNewlines),
      dictatePrompt: settings.dictatePrompt.trimmingCharacters(in: .whitespacesAndNewlines),
      translatePrompt: settings.translatePrompt.trimmingCharacters(in: .whitespacesAndNewlines),
      reasoningEffort: settings.reasoningEffort,
      vocabulary: includeVocabulary && settings.llmEnabled ? vocabulary.processingTerms : [],
      vocabularyMishearings: includeVocabulary && settings.llmEnabled
        ? vocabulary.processingMishearings : [:],
      dictateInstructions: settings.dictateInstructions,
      translateInstructions: settings.translateInstructions
    )
  }
}
