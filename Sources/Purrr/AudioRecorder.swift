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

/// Records 16 kHz, mono, signed 16-bit PCM.
final class AudioRecorder: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
  private static let bytesPerSecond = 32_000
  private static let chunkSize = bytesPerSecond / 10

  // Serializes session changes, so a held recording can start without blocking keyboard events.
  private let sessionQueue = DispatchQueue(
    label: "io.github.kaiix.purrr.audio-session", qos: .userInteractive)
  private var session: AVCaptureSession?
  private var device: AVCaptureDevice?

  private let recordingQueue = DispatchQueue(
    label: "io.github.kaiix.purrr.audio-recording", qos: .userInteractive)
  private var pcmData = Data()
  private var deliveredCount = 0
  private var isHoldingAudio = false

  var onPCMChunk: ((Data) -> Void)?
  var onLevel: ((Double) -> Void)?
  /// The microphone went away. The audio captured so far is still available from `stop()`.
  var onInterruption: (() -> Void)?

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

  /// The microphone being recorded, which is the system default if the chosen one is missing.
  var activeMicrophone: Microphone? {
    sessionQueue.sync { device.map(Microphone.init) }
  }

  func start(using microphone: Microphone?) throws {
    try sessionQueue.sync { try startSession(using: microphone, holdingAudio: false) }
  }

  /// Starts recording into memory only. Nothing reaches `onPCMChunk` or `onLevel` until
  /// `releaseHeldAudio()`.
  func startHoldingAudio(using microphone: Microphone?) {
    sessionQueue.async {
      // A failure surfaces in `releaseHeldAudio()`, once the recording is wanted.
      try? self.startSession(using: microphone, holdingAudio: true)
    }
  }

  /// Delivers the held audio, then continues as a normal recording.
  func releaseHeldAudio() throws {
    try sessionQueue.sync {
      guard session?.isRunning == true, device?.isConnected == true else {
        throw AudioRecorderError.unavailable
      }
      recordingQueue.sync {
        isHoldingAudio = false
        deliverPendingAudio()
      }
    }
  }

  func discardHeldAudio() {
    sessionQueue.async {
      self.stopSession()
      self.recordingQueue.sync { self.pcmData = Data() }
    }
  }

  func stop() -> AudioRecording {
    sessionQueue.sync {
      stopSession()
      return recordingQueue.sync {
        if !isHoldingAudio { deliverPendingAudio() }
        return AudioRecording(
          pcmData: pcmData, duration: Double(pcmData.count) / Double(Self.bytesPerSecond))
      }
    }
  }

  private func startSession(using microphone: Microphone?, holdingAudio: Bool) throws {
    guard Self.isPermitted else {
      throw AudioRecorderError.microphoneDenied
    }
    stopSession()
    recordingQueue.sync {
      pcmData = Data()
      deliveredCount = 0
      isHoldingAudio = holdingAudio
    }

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
    output.setSampleBufferDelegate(self, queue: recordingQueue)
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
  }

  func captureOutput(
    _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
    from connection: AVCaptureConnection
  ) {
    guard let samples = try? sampleBuffer.dataBuffer?.dataBytes() else { return }
    pcmData.append(samples)
    if !isHoldingAudio, pcmData.count - deliveredCount >= Self.chunkSize {
      deliverPendingAudio()
    }
  }

  private func deliverPendingAudio() {
    guard deliveredCount < pcmData.count else { return }
    let chunk = Data(pcmData[deliveredCount...])
    deliveredCount = pcmData.count
    onPCMChunk?(chunk)
    onLevel?(Self.level(of: chunk.suffix(Self.chunkSize)))
  }

  @objc private func deviceWasDisconnected(_ notification: Notification) {
    guard let lost = notification.object as? AVCaptureDevice else { return }
    sessionQueue.async {
      if lost.uniqueID == self.device?.uniqueID { self.onInterruption?() }
    }
  }

  @objc private func sessionFailed(_ notification: Notification) {
    guard let failed = notification.object as? AVCaptureSession else { return }
    sessionQueue.async {
      if failed === self.session { self.onInterruption?() }
    }
  }

  static func level(of pcm: Data) -> Double {
    let samples = pcm.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
    guard !samples.isEmpty else { return 0 }
    let squareSum = samples.reduce(0.0) { sum, sample in
      let value = Double(sample) / 32_768
      return sum + value * value
    }
    return min(1, (squareSum / Double(samples.count)).squareRoot() * 5)
  }
}
