import AVFoundation
import Foundation

enum AudioRecorderError: LocalizedError {
  case microphoneDenied
  case unavailable

  var errorDescription: String? {
    switch self {
    case .microphoneDenied:
      "Microphone access is required to record speech."
    case .unavailable:
      "The current microphone is unavailable."
    }
  }
}

/// Capture stays local until the owner confirms that the session is still wanted.
protocol RecordingInput: AnyObject {
  var hasPermission: Bool { get }
  func requestPermission() async -> Bool
  var onPCMChunk: ((Data) -> Void)? { get set }
  var onLevel: ((UInt64, Double) -> Void)? { get set }
  var onInterruption: ((UInt64) -> Void)? { get set }
  func startHoldingAudio(using microphone: Microphone?)
  func prepare(
    using microphone: Microphone?, fromHold: Bool, sessionID: UInt64,
    completion: @escaping @MainActor @Sendable (Result<Microphone, Error>) -> Void)
  func startStreaming(sessionID: UInt64)
  func cancelPreparation(keeping completion: (@MainActor @Sendable (AudioRecording) -> Void)?)
  func stop() -> AudioRecording
}

/// Records 16 kHz, mono, signed 16-bit PCM.
final class AudioRecorder: NSObject, RecordingInput {
  // Serializes session changes, so a held recording can start without blocking keyboard events.
  private let sessionQueue = DispatchQueue(
    label: "io.github.kaiix.purrr.audio-session", qos: .userInteractive)
  private var session: AVCaptureSession?
  private var device: AVCaptureDevice?
  private var sessionID: UInt64?

  private let recordingQueue = DispatchQueue(
    label: "io.github.kaiix.purrr.audio-recording", qos: .userInteractive)
  // Only the owner changes this reference. Each output has its own delegate so late
  // samples from an interrupted or cancelled press cannot enter the next recording.
  private var buffer: RecordingBuffer?

  var onPCMChunk: ((Data) -> Void)?
  var onLevel: ((UInt64, Double) -> Void)?
  /// The microphone went away. The audio captured so far is still available from `stop()`.
  var onInterruption: ((UInt64) -> Void)?

  var hasPermission: Bool { Self.isPermitted }

  func requestPermission() async -> Bool { await Self.requestPermission() }

  static var isPermitted: Bool {
    AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
  }

  static func requestPermission() async -> Bool {
    switch AVCaptureDevice.authorizationStatus(for: .audio) {
    case .authorized:
      true
    case .notDetermined:
      await AVCaptureDevice.requestAccess(for: .audio)
    default:
      false
    }
  }

  override init() {
    super.init()
    let center = NotificationCenter.default
    center.addObserver(
      self, selector: #selector(deviceWasDisconnected),
      name: AVCaptureDevice.wasDisconnectedNotification, object: nil)
    center.addObserver(
      self, selector: #selector(sessionFailed),
      name: AVCaptureSession.runtimeErrorNotification, object: nil)
  }

  /// Speculative capture for a key that might still be part of a combination.
  func startHoldingAudio(using microphone: Microphone?) {
    let buffer = makeBuffer()
    sessionQueue.async {
      // A failure surfaces in prepare, once the recording is wanted.
      try? self.startSession(using: microphone, buffer: buffer)
    }
  }

  private func makeBuffer() -> RecordingBuffer {
    let buffer = RecordingBuffer(onPCMChunk: onPCMChunk, onLevel: onLevel)
    self.buffer = buffer
    return buffer
  }

  func prepare(
    using microphone: Microphone?, fromHold: Bool, sessionID: UInt64,
    completion: @escaping @MainActor @Sendable (Result<Microphone, Error>) -> Void
  ) {
    let buffer = fromHold ? self.buffer : makeBuffer()
    // Keep cancel and restart ordered even while startRunning is blocked in AVFoundation.
    sessionQueue.async {
      let result = Result<Microphone, Error> {
        guard let buffer else { throw AudioRecorderError.unavailable }
        if !fromHold { try self.startSession(using: microphone, buffer: buffer) }
        guard self.session?.isRunning == true, let device = self.device, device.isConnected else {
          throw AudioRecorderError.unavailable
        }
        self.sessionID = sessionID
        return Microphone(device)
      }
      DispatchQueue.main.async { completion(result) }
    }
  }

  func startStreaming(sessionID: UInt64) {
    recordingQueue.async { [buffer] in buffer?.startStreaming(sessionID: sessionID) }
  }

  func cancelPreparation(keeping completion: (@MainActor @Sendable (AudioRecording) -> Void)?) {
    defer { buffer = nil }
    sessionQueue.async { [buffer] in
      withExtendedLifetime(buffer) { self.stopSession() }
    }
    // Snapshot at cancellation, not when a slow startRunning eventually returns.
    guard let completion, let buffer else { return }
    recordingQueue.async {
      let recording = buffer.finish()
      guard !recording.pcmData.isEmpty else { return }
      DispatchQueue.main.async { completion(recording) }
    }
  }

  func stop() -> AudioRecording {
    defer { buffer = nil }
    sessionQueue.sync { stopSession() }
    return recordingQueue.sync { [buffer] in
      buffer?.finish() ?? AudioRecording(pcmData: Data(), duration: 0)
    }
  }

  private func startSession(using microphone: Microphone?, buffer: RecordingBuffer) throws {
    guard Self.isPermitted else {
      throw AudioRecorderError.microphoneDenied
    }
    stopSession()
    let session = AVCaptureSession()
    let output = AVCaptureAudioDataOutput()
    output.audioSettings = [
      AVFormatIDKey: kAudioFormatLinearPCM,
      AVSampleRateKey: 16_000,
      AVNumberOfChannelsKey: 1,
      AVLinearPCMBitDepthKey: 16,
      AVLinearPCMIsFloatKey: false,
      AVLinearPCMIsBigEndianKey: false,
      AVLinearPCMIsNonInterleaved: false,
    ]
    output.setSampleBufferDelegate(buffer, queue: recordingQueue)
    guard let device = Microphone.device(for: microphone),
      let input = try? AVCaptureDeviceInput(device: device),
      session.canAddInput(input), session.canAddOutput(output)
    else {
      throw AudioRecorderError.unavailable
    }
    session.addInput(input)
    session.addOutput(output)
    session.startRunning()
    guard session.isRunning else { throw AudioRecorderError.unavailable }
    self.session = session
    self.device = device
  }

  private func stopSession() {
    session?.stopRunning()
    session = nil
    device = nil
    sessionID = nil
  }

  @objc private func deviceWasDisconnected(_ notification: Notification) {
    guard let lost = notification.object as? AVCaptureDevice else { return }
    sessionQueue.async {
      if let id = self.sessionID, lost.uniqueID == self.device?.uniqueID {
        self.onInterruption?(id)
      }
    }
  }

  @objc private func sessionFailed(_ notification: Notification) {
    guard let failed = notification.object as? AVCaptureSession else { return }
    sessionQueue.async {
      if let id = self.sessionID, failed === self.session { self.onInterruption?(id) }
    }
  }

  static func level(of pcm: Data) -> Double {
    pcm.withUnsafeBytes { bytes in
      let samples = bytes.bindMemory(to: Int16.self)
      guard !samples.isEmpty else { return 0 }
      let squareSum = samples.reduce(0.0) { sum, sample in
        let value = Double(sample) / 32_768
        return sum + value * value
      }
      return min(1, (squareSum / Double(samples.count)).squareRoot() * 5)
    }
  }
}

/// One capture, confined to the audio output queue. No callbacks before confirmation.
final class RecordingBuffer: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
  private static let bytesPerSecond = 32_000
  private static let chunkSize = bytesPerSecond / 10
  private let onPCMChunk: ((Data) -> Void)?
  private let onLevel: ((UInt64, Double) -> Void)?
  private var pcmData = Data()
  private var deliveredCount = 0
  private var meteredCount = 0
  private var streamingSessionID: UInt64?

  init(onPCMChunk: ((Data) -> Void)?, onLevel: ((UInt64, Double) -> Void)?) {
    self.onPCMChunk = onPCMChunk
    self.onLevel = onLevel
  }

  func captureOutput(
    _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
    from connection: AVCaptureConnection
  ) {
    guard let samples = try? sampleBuffer.dataBuffer?.dataBytes() else { return }
    append(samples)
  }

  func append(_ samples: Data) {
    pcmData.append(samples)
    guard streamingSessionID != nil else { return }
    updateMeter()
    if pcmData.count - deliveredCount >= Self.chunkSize { deliverPendingAudio() }
  }

  func startStreaming(sessionID: UInt64) {
    streamingSessionID = sessionID
    updateMeter()
    if pcmData.count >= Self.chunkSize { deliverPendingAudio() }
  }

  func finish() -> AudioRecording {
    if streamingSessionID != nil { deliverPendingAudio() }
    streamingSessionID = nil
    return AudioRecording(
      pcmData: pcmData, duration: Double(pcmData.count) / Double(Self.bytesPerSecond))
  }

  // Show the first input immediately, then meter at 50 ms without changing ASR batching.
  private func updateMeter() {
    let meterSize = Self.bytesPerSecond / 20
    guard let streamingSessionID, !pcmData.isEmpty,
      meteredCount == 0 || pcmData.count - meteredCount >= meterSize
    else { return }
    meteredCount = pcmData.count
    onLevel?(streamingSessionID, AudioRecorder.level(of: pcmData.suffix(meterSize)))
  }

  private func deliverPendingAudio() {
    guard deliveredCount < pcmData.count else { return }
    let chunk = Data(pcmData[deliveredCount...])
    deliveredCount = pcmData.count
    onPCMChunk?(chunk)
  }
}
