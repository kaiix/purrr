import AVFoundation
import Foundation
import OSLog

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

struct PreparedMicrophone: Sendable {
  let microphone: Microphone
  /// The microphone that should have been used, when it is connected but could not be opened.
  let unopened: Microphone?
  let tailDrain: TimeInterval

  init(_ microphone: Microphone, unopened: Microphone? = nil, tailDrain: TimeInterval = 0) {
    self.microphone = microphone
    self.unopened = unopened
    self.tailDrain = tailDrain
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
    completion: @escaping @MainActor @Sendable (Result<PreparedMicrophone, Error>) -> Void)
  func startStreaming(sessionID: UInt64)
  func cancelPreparation(keeping completion: (@MainActor @Sendable (AudioRecording) -> Void)?)
  func stop() -> AudioRecording
}

/// Records 16 kHz, mono, signed 16-bit PCM.
final class AudioRecorder: NSObject, RecordingInput {
  private static let logger = Logger(
    subsystem: "io.github.kaiix.purrr", category: "AudioRecorder")

  // Serializes session changes, so a held recording can start without blocking keyboard events.
  private let sessionQueue = DispatchQueue(
    label: "io.github.kaiix.purrr.audio-session", qos: .userInteractive)
  private var session: AVCaptureSession?
  private var device: AVCaptureDevice?
  private var unopened: Microphone?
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
    completion: @escaping @MainActor @Sendable (Result<PreparedMicrophone, Error>) -> Void
  ) {
    let buffer = fromHold ? self.buffer : makeBuffer()
    // Keep cancel and restart ordered even while startRunning is blocked in AVFoundation.
    sessionQueue.async {
      let result = Result<PreparedMicrophone, Error> {
        guard let buffer else { throw AudioRecorderError.unavailable }
        if !fromHold { try self.startSession(using: microphone, buffer: buffer) }
        guard self.session?.isRunning == true, let device = self.device, device.isConnected else {
          throw AudioRecorderError.unavailable
        }
        self.sessionID = sessionID
        return PreparedMicrophone(
          Microphone(device), unopened: self.unopened,
          tailDrain: Microphone.tailDrainDuration(for: device))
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
    // After a Bluetooth microphone reconnects, Core Audio can leave this process unable to open
    // it until Purrr restarts, although it is listed as connected. Record from another one then.
    let candidates = Microphone.candidates(for: microphone)
    for device in candidates {
      guard let session = openSession(on: device, buffer: buffer) else {
        Self.logger.error("Could not open microphone: \(device.localizedName, privacy: .private)")
        continue
      }
      self.session = session
      self.device = device
      if let first = candidates.first, first.uniqueID != device.uniqueID {
        unopened = Microphone(first)
      }
      return
    }
    throw AudioRecorderError.unavailable
  }

  private func openSession(on device: AVCaptureDevice, buffer: RecordingBuffer)
    -> AVCaptureSession?
  {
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
    guard let input = try? AVCaptureDeviceInput(device: device),
      session.canAddInput(input), session.canAddOutput(output)
    else { return nil }
    session.addInput(input)
    session.addOutput(output)
    session.startRunning()
    return session.isRunning ? session : nil
  }

  private func stopSession() {
    session?.stopRunning()
    session = nil
    device = nil
    unopened = nil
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
}

/// Display only. Each recording starts sensitive to quiet speech, without a calibration delay.
struct WaveformMeter {
  private var gateDB = -60.0
  private var peakDB = -60.0

  mutating func level(of pcm: Data) -> Double {
    let power = pcm.withUnsafeBytes { bytes -> Double in
      let samples = bytes.bindMemory(to: Int16.self)
      guard !samples.isEmpty else { return 0 }
      let squareSum = samples.reduce(0.0) { sum, sample in
        let value = Double(sample) / 32_768
        return sum + value * value
      }
      return squareSum / Double(samples.count)
    }
    let db = power > 0 ? 10 * log10(power) : -96

    // At 50 ms per reading, let steady room noise raise the gate slowly. A quiet
    // pause restores sensitivity immediately; speech cannot push the gate past -52 dBFS.
    gateDB = max(-60, min(-52, db + 4, gateDB + 0.3))
    // Follow peaks instantly, then relax over roughly 300 ms, including during pauses.
    peakDB = max(db, peakDB + 0.15 * (db - peakDB))
    guard db > gateDB else { return 0 }

    // Lift quiet syllables without flattening the waveform: an 8 dB dip from the
    // recent peak halves the displayed amplitude even for close, loud speech.
    let strength = 1 - pow(db / gateDB, 4)
    return strength * exp2((db - peakDB) / 8)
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
  private var meter = WaveformMeter()
  private var streamingSessionID: UInt64?
  // Bluetooth microphones deliver exact zeros for a second or more while they wake. Speech
  // during that time is lost, so the waveform must not look live yet.
  private var hasSignal = false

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
    if !hasSignal { hasSignal = samples.contains { $0 != 0 } }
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

  // Show the first real input immediately, then meter at 50 ms without changing ASR batching.
  private func updateMeter() {
    let meterSize = Self.bytesPerSecond / 20
    guard let streamingSessionID, hasSignal,
      meteredCount == 0 || pcmData.count - meteredCount >= meterSize
    else { return }
    meteredCount = pcmData.count
    onLevel?(streamingSessionID, meter.level(of: pcmData.suffix(meterSize)))
  }

  private func deliverPendingAudio() {
    guard deliveredCount < pcmData.count else { return }
    let chunk = Data(pcmData[deliveredCount...])
    deliveredCount = pcmData.count
    onPCMChunk?(chunk)
  }
}
