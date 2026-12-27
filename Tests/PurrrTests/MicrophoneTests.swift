import CoreAudio
import XCTest

@testable import Purrr

@MainActor
final class MicrophoneTests: XCTestCase {
  func testTailDrainUsesCoreAudioLatencyForExternalDevicesAndBluetoothFloor() {
    // Built-in microphones stay immediate even when DSP stream latency exceeds 50 ms.
    XCTAssertEqual(
      Microphone.tailDrainDuration(
        transportType: kAudioDeviceTransportTypeBuiltIn, reportedInputLatency: 0.052),
      0
    )

    // Low-latency wired USB microphones stay immediate.
    XCTAssertEqual(
      Microphone.tailDrainDuration(
        transportType: kAudioDeviceTransportTypeUSB, reportedInputLatency: 0.015),
      0
    )

    // Bluetooth HFP/LE gets a 150 ms floor when CoreAudio under-reports radio buffering,
    // and respects higher reported latency up to the 250 ms cap.
    XCTAssertEqual(
      Microphone.tailDrainDuration(
        transportType: kAudioDeviceTransportTypeBluetooth, reportedInputLatency: 0.03),
      0.15, accuracy: 0.0001
    )
    XCTAssertEqual(
      Microphone.tailDrainDuration(
        transportType: kAudioDeviceTransportTypeBluetoothLE, reportedInputLatency: nil),
      0.15, accuracy: 0.0001
    )
    XCTAssertEqual(
      Microphone.tailDrainDuration(
        transportType: kAudioDeviceTransportTypeBluetooth, reportedInputLatency: 0.19),
      0.19, accuracy: 0.0001
    )
    XCTAssertEqual(
      Microphone.tailDrainDuration(
        transportType: kAudioDeviceTransportTypeBluetooth, reportedInputLatency: 1.0),
      0.25, accuracy: 0.0001
    )

    // High-latency Continuity or buffered virtual inputs use their reported latency up to 250 ms.
    XCTAssertEqual(
      Microphone.tailDrainDuration(
        transportType: kAudioDeviceTransportTypeContinuityCaptureWired,
        reportedInputLatency: 0.138),
      0.138, accuracy: 0.0001
    )
    XCTAssertEqual(
      Microphone.tailDrainDuration(
        transportType: kAudioDeviceTransportTypeVirtual, reportedInputLatency: 0.01),
      0
    )
    XCTAssertEqual(
      Microphone.tailDrainDuration(
        transportType: kAudioDeviceTransportTypeVirtual, reportedInputLatency: 0.5),
      0.25, accuracy: 0.0001
    )
  }

  func testChoiceIsRememberedUntilSystemDefaultIsChosenAgain() throws {
    let name = "MicrophoneTests.\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }

    let settings = AppSettings(defaults: defaults, apiKey: "")
    XCTAssertNil(settings.microphone)
    let usb = Microphone(id: "usb-1", name: "USB Mic")
    settings.microphone = usb
    XCTAssertEqual(AppSettings(defaults: defaults, apiKey: "").microphone, usb)
    settings.microphone = nil
    XCTAssertNil(AppSettings(defaults: defaults, apiKey: "").microphone)
  }

  func testDisconnectedChoiceUsesTheSystemDefault() {
    let missing = Microphone(id: "not-a-device", name: "Unplugged")
    XCTAssertEqual(Microphone.device(for: missing)?.uniqueID, Microphone.systemDefault?.id)
  }

  func testCandidatesStartWithTheIntendedMicrophoneAndNeverRepeat() {
    let ids = Microphone.candidates(for: nil).map(\.uniqueID)
    XCTAssertEqual(ids.first, Microphone.systemDefault?.id)
    XCTAssertEqual(Set(ids).count, ids.count)
  }

  func testMissingChoiceIsAnnouncedOnceUntilItReturns() {
    let usb = Microphone(id: "usb-1", name: "USB Mic")
    let builtIn = Microphone(id: "built-in", name: "MacBook Mic")
    var announcer = MicrophoneAnnouncer()
    XCTAssertEqual(announcer.message(chosen: usb, used: builtIn), "Using MacBook Mic")
    XCTAssertNil(announcer.message(chosen: usb, used: builtIn))

    // Back and gone again, without a recording in between.
    announcer.microphoneConnected(id: "another")
    XCTAssertNil(announcer.message(chosen: usb, used: builtIn))
    announcer.microphoneConnected(id: usb.id)
    XCTAssertEqual(announcer.message(chosen: usb, used: builtIn), "Using MacBook Mic")

    // Back for a recording, then gone again.
    XCTAssertEqual(announcer.message(chosen: usb, used: usb), "Using USB Mic")
    XCTAssertNil(announcer.message(chosen: usb, used: usb))
    XCTAssertEqual(announcer.message(chosen: usb, used: builtIn), "Using MacBook Mic")
  }

  func testSystemDefaultSwitchIsAnnouncedOnceIncludingAcrossRestarts() {
    let airPods = Microphone(id: "airpods", name: "AirPods")
    let builtIn = Microphone(id: "built-in", name: "MacBook Mic")
    var announcer = MicrophoneAnnouncer()
    XCTAssertNil(announcer.message(chosen: nil, used: builtIn), "Nothing to compare with yet.")
    XCTAssertEqual(announcer.message(chosen: nil, used: airPods), "Using AirPods")
    XCTAssertNil(announcer.message(chosen: nil, used: airPods))

    announcer = MicrophoneAnnouncer(lastUsedID: announcer.lastUsedID)
    XCTAssertNil(announcer.message(chosen: nil, used: airPods))
    XCTAssertEqual(announcer.message(chosen: nil, used: builtIn), "Using MacBook Mic")
  }

  func testMeterStartsOnFirstSamplesAndRunsIndependentlyOfSpeechChunks() {
    var levels: [Double] = []
    var chunks: [Data] = []
    let buffer = RecordingBuffer(
      onPCMChunk: { chunks.append($0) }, onLevel: { _, level in levels.append(level) })
    let tenMilliseconds = Data(repeating: 1, count: 320)
    buffer.startStreaming(sessionID: 1)
    XCTAssertTrue(levels.isEmpty)
    buffer.append(tenMilliseconds)
    XCTAssertEqual(levels.count, 1)
    for _ in 0..<5 { buffer.append(tenMilliseconds) }
    XCTAssertEqual(levels.count, 2)
    XCTAssertTrue(chunks.isEmpty)
    for _ in 0..<5 { buffer.append(tenMilliseconds) }
    XCTAssertEqual(levels.count, 3)
    XCTAssertEqual(chunks.map(\.count), [3_200])
    let audio = buffer.finish()
    XCTAssertEqual(chunks.map(\.count), [3_200, 320])
    XCTAssertEqual(chunks.reduce(Data(), +), audio.pcmData)
    XCTAssertEqual(audio.duration, 0.11, accuracy: 0.001)
  }

  func testMeterWaitsForAWakingMicrophoneButKeepsItsAudio() {
    var levels: [Double] = []
    var streamed = Data()
    let buffer = RecordingBuffer(
      onPCMChunk: { streamed.append($0) }, onLevel: { _, level in levels.append(level) })
    let waking = Data(repeating: 0, count: 6_400)
    buffer.append(waking)
    buffer.startStreaming(sessionID: 1)
    buffer.append(waking)
    XCTAssertTrue(levels.isEmpty, "Digital silence must not look like a live microphone.")

    buffer.append(pcm(328))
    XCTAssertEqual(levels.count, 1)
    XCTAssertGreaterThan(levels.first ?? 0, 0)
    // A pause after the microphone is live still reports silence.
    buffer.append(waking)
    XCTAssertEqual(levels.count, 2)
    XCTAssertEqual(levels.last, 0)
    XCTAssertEqual(buffer.finish().pcmData, waking + waking + pcm(328) + waking)
    XCTAssertEqual(streamed, waking + waking + pcm(328) + waking)
  }

  func testSpeculativeAudioIsLocalUntilConfirmedAndNeverStreamsAfterFinish() {
    var streamed = Data()
    var meters: [UInt64] = []
    let buffer = RecordingBuffer(
      onPCMChunk: { streamed.append($0) }, onLevel: { id, _ in meters.append(id) })
    let held = Data(repeating: 1, count: 6_400)
    buffer.append(held)
    XCTAssertTrue(streamed.isEmpty)
    XCTAssertTrue(meters.isEmpty)
    buffer.startStreaming(sessionID: 7)
    XCTAssertEqual(streamed, held)
    XCTAssertEqual(buffer.finish().pcmData, held)
    buffer.append(held)
    XCTAssertEqual(streamed, held)
    XCTAssertEqual(meters, [7])
  }

  func testLevelFollowsLoudnessEvenForDistantSpeech() {
    var meter = WaveformMeter()
    XCTAssertEqual(meter.level(of: Data()), 0)
    XCTAssertEqual(meter.level(of: pcm(0)), 0)
    XCTAssertEqual(meter.level(of: pcm(16)), 0)  // -66 dBFS
    let distant = meter.level(of: pcm(104))  // -50 dBFS
    let soft = meter.level(of: pcm(328))  // -40 dBFS
    let close = meter.level(of: pcm(3_277))  // -20 dBFS
    XCTAssertGreaterThan(distant, 0.4, "Quiet speech should lift the bars well above silence.")
    XCTAssertGreaterThan(soft, distant)
    XCTAssertGreaterThan(close, soft)
    XCTAssertLessThan(close, 1, "Leave room for louder peaks.")
    let dip = meter.level(of: pcm(1_036))  // -30 dBFS
    XCTAssertLessThan(dip, close * 0.65, "Loud speech should not look like a row of equal bars.")
    XCTAssertEqual(meter.level(of: pcm(.min)), 1)
  }

  func testSteadyBackgroundSettlesAndQuietSpeechRecoversAfterALoudPeak() {
    var meter = WaveformMeter()
    let background = pcm(58)  // -55 dBFS
    for _ in 0..<20 { _ = meter.level(of: background) }
    XCTAssertEqual(meter.level(of: background), 0)
    XCTAssertGreaterThan(meter.level(of: pcm(207)), 0.5)  // -44 dBFS

    _ = meter.level(of: pcm(.max))
    let silence = pcm(0)
    for _ in 0..<30 { XCTAssertEqual(meter.level(of: silence), 0) }
    XCTAssertGreaterThan(meter.level(of: pcm(104)), 0.4)
  }

  private func pcm(_ sample: Int16) -> Data {
    [Int16](repeating: sample, count: 800).withUnsafeBytes { Data($0) }
  }
}
