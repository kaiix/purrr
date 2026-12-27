import AVFoundation
import CoreAudio

/// An audio input device. The name is kept so that a disconnected choice can still be shown.
struct Microphone: Codable, Hashable, Identifiable {
  let id: String
  let name: String

  init(id: String, name: String) {
    self.id = id
    self.name = name
  }

  init(_ device: AVCaptureDevice) {
    self.init(id: device.uniqueID, name: device.localizedName)
  }

  static var connected: [Microphone] {
    AVCaptureDevice.DiscoverySession(
      deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified
    ).devices.map(Microphone.init)
  }

  static var systemDefault: Microphone? {
    systemDefaultDevice.map(Microphone.init)
  }

  /// The chosen microphone, or the system default when there is no choice or it is disconnected.
  static func device(for choice: Microphone?) -> AVCaptureDevice? {
    if let choice, let device = AVCaptureDevice(uniqueID: choice.id), device.isConnected {
      return device
    }
    return systemDefaultDevice
  }

  /// Devices to try in order: the one to record from, then stand-ins if it cannot be opened.
  static func candidates(for choice: Microphone?) -> [AVCaptureDevice] {
    let builtIn = AVCaptureDevice.DiscoverySession(
      deviceTypes: [.microphone], mediaType: .audio, position: .unspecified
    ).devices.first { UInt32(bitPattern: $0.transportType) == kAudioDeviceTransportTypeBuiltIn }
    var seen = Set<String>()
    return [device(for: choice), systemDefaultDevice, builtIn].compactMap { $0 }
      .filter { seen.insert($0.uniqueID).inserted }
  }

  private static let bluetoothDrainFloor: TimeInterval = 0.15
  private static let minimumReportedDrain: TimeInterval = 0.06
  private static let maximumTailDrain: TimeInterval = 0.25

  /// Brief post-stop capture drain for wireless or high-latency input pipelines so the final
  /// syllable still in flight is not clipped when recording ends. Built-in microphones stay
  /// immediate by design (even when built-in DSP reports ~50 ms stream latency) to preserve
  /// responsiveness on the common path.
  static func tailDrainDuration(
    transportType: UInt32, reportedInputLatency: TimeInterval?
  ) -> TimeInterval {
    guard transportType != kAudioDeviceTransportTypeBuiltIn else { return 0 }
    let reported = max(0, reportedInputLatency ?? 0)
    if transportType == kAudioDeviceTransportTypeBluetooth
      || transportType == kAudioDeviceTransportTypeBluetoothLE
    {
      return min(max(reported, bluetoothDrainFloor), maximumTailDrain)
    }
    guard reported >= minimumReportedDrain else { return 0 }
    return min(reported, maximumTailDrain)
  }

  static func tailDrainDuration(for device: AVCaptureDevice) -> TimeInterval {
    let transportType = UInt32(bitPattern: device.transportType)
    guard transportType != kAudioDeviceTransportTypeBuiltIn else { return 0 }
    return tailDrainDuration(
      transportType: transportType,
      reportedInputLatency: reportedInputLatency(forUniqueID: device.uniqueID))
  }

  // AVFoundation does not document whether its own default follows changes to the system setting.
  private static var systemDefaultDevice: AVCaptureDevice? {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDefaultInputDevice,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var deviceID = AudioObjectID(kAudioObjectUnknown)
    var size = UInt32(MemoryLayout<AudioObjectID>.size)
    AudioObjectGetPropertyData(
      AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID)

    address.mSelector = kAudioDevicePropertyDeviceUID
    var uid: Unmanaged<CFString>?
    size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &uid)
    return uid.flatMap { AVCaptureDevice(uniqueID: $0.takeRetainedValue() as String) }
      ?? AVCaptureDevice.default(for: .audio)
  }

  private static func reportedInputLatency(forUniqueID uniqueID: String) -> TimeInterval? {
    var uid = uniqueID as CFString
    var deviceID = AudioDeviceID(kAudioObjectUnknown)
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    let translated = withUnsafePointer(to: &uid) { pointer in
      AudioObjectGetPropertyData(
        AudioObjectID(kAudioObjectSystemObject), &address,
        UInt32(MemoryLayout<CFString>.size), pointer, &size, &deviceID)
    }
    guard translated == noErr, deviceID != kAudioObjectUnknown else { return nil }

    guard let sampleRate = audioSampleRate(for: deviceID), sampleRate > 0 else { return nil }

    let deviceLatency = audioUInt32Property(
      deviceID, selector: kAudioDevicePropertyLatency, scope: kAudioDevicePropertyScopeInput)
    let safetyOffset = audioUInt32Property(
      deviceID, selector: kAudioDevicePropertySafetyOffset, scope: kAudioDevicePropertyScopeInput)
    let bufferFrames =
      audioUInt32Property(
        deviceID, selector: kAudioDevicePropertyBufferFrameSize,
        scope: kAudioDevicePropertyScopeInput)
      ?? audioUInt32Property(
        deviceID, selector: kAudioDevicePropertyBufferFrameSize,
        scope: kAudioObjectPropertyScopeGlobal)
      ?? 0
    let streamLatency = firstInputStreamLatency(for: deviceID)
    let totalFrames =
      UInt64(deviceLatency ?? 0) + UInt64(streamLatency) + UInt64(safetyOffset ?? 0)
      + UInt64(bufferFrames)
    return Double(totalFrames) / sampleRate
  }

  private static func audioSampleRate(for deviceID: AudioDeviceID) -> Double? {
    for scope in [kAudioDevicePropertyScopeInput, kAudioObjectPropertyScopeGlobal] {
      var address = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyNominalSampleRate,
        mScope: scope,
        mElement: kAudioObjectPropertyElementMain)
      var sampleRate: Double = 0
      var size = UInt32(MemoryLayout<Double>.size)
      if AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &sampleRate) == noErr,
        sampleRate > 0
      {
        return sampleRate
      }
    }
    return nil
  }

  private static func firstInputStreamLatency(for deviceID: AudioDeviceID) -> UInt32 {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyStreams,
      mScope: kAudioDevicePropertyScopeInput,
      mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr,
      size >= MemoryLayout<AudioStreamID>.size
    else { return 0 }
    var streams = [AudioStreamID](
      repeating: 0, count: Int(size) / MemoryLayout<AudioStreamID>.size)
    guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &streams) == noErr,
      let first = streams.first
    else { return 0 }
    return audioUInt32Property(
      first, selector: kAudioStreamPropertyLatency, scope: kAudioObjectPropertyScopeGlobal) ?? 0
  }

  private static func audioUInt32Property(
    _ objectID: AudioObjectID, selector: AudioObjectPropertySelector,
    scope: AudioObjectPropertyScope
  ) -> UInt32? {
    var address = AudioObjectPropertyAddress(
      mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    var value: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    return AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &value) == noErr
      ? value : nil
  }
}
