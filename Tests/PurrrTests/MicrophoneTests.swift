import XCTest

@testable import Purrr

@MainActor
final class MicrophoneTests: XCTestCase {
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

  func testFallbackIsAnnouncedOnceUntilTheChosenMicrophoneReturns() {
    let usb = Microphone(id: "usb-1", name: "USB Mic")
    let builtIn = Microphone(id: "built-in", name: "MacBook Mic")
    var fallback = MicrophoneFallback()
    XCTAssertNil(fallback.message(chosen: nil, used: builtIn))
    XCTAssertNil(fallback.message(chosen: usb, used: usb))

    XCTAssertEqual(fallback.message(chosen: usb, used: builtIn), "Using MacBook Mic")
    XCTAssertNil(fallback.message(chosen: usb, used: builtIn))

    // Back and gone again, without a recording in between.
    fallback.microphoneConnected(id: "another")
    XCTAssertNil(fallback.message(chosen: usb, used: builtIn))
    fallback.microphoneConnected(id: usb.id)
    XCTAssertEqual(fallback.message(chosen: usb, used: builtIn), "Using MacBook Mic")

    // Back for a recording, then gone again.
    XCTAssertNil(fallback.message(chosen: usb, used: usb))
    XCTAssertEqual(fallback.message(chosen: usb, used: builtIn), "Using MacBook Mic")
  }

  func testLevelFollowsLoudness() {
    func pcm(_ sample: Int16) -> Data {
      [Int16](repeating: sample, count: 1_600).withUnsafeBytes { Data($0) }
    }
    XCTAssertEqual(AudioRecorder.level(of: Data()), 0)
    XCTAssertEqual(AudioRecorder.level(of: pcm(0)), 0)
    XCTAssertEqual(AudioRecorder.level(of: pcm(3_277)), 0.5, accuracy: 0.01)
    XCTAssertEqual(AudioRecorder.level(of: pcm(.min)), 1)
  }
}
