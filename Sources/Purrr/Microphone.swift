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
}
