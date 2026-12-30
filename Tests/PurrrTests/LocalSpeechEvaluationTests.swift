import XCTest

@testable import Purrr

/// Runs the real model on synthesized speech. Use it before changing the pinned model or tinyasr:
///
///     PURRR_EVAL_SPEECH_MODEL=<folder with zh.tzf and silero_vad.onnx> \
///       swift test --filter LocalSpeechEvaluationTests
///
/// Synthetic voices are clean, so this catches broken recognition, not small accuracy changes.
final class LocalSpeechEvaluationTests: XCTestCase {
  private static let fixtures: [(voice: String, spoken: String, expected: String)] = [
    (
      "Samantha", "Please open the settings page and check the vocabulary list.",
      "Please open the settings page and check the vocabulary list."
    ),
    ("Tingting", "好的，没问题。", "好的，没问题。"),
    ("Tingting", "今天的 meeting 改到三点，记得带上 laptop。", "今天的 meeting 改到三点，记得带上 laptop。"),
  ]

  func testTranscribesChineseEnglishAndMixedSpeech() async throws {
    guard let path = ProcessInfo.processInfo.environment["PURRR_EVAL_SPEECH_MODEL"] else {
      throw XCTSkip("Set PURRR_EVAL_SPEECH_MODEL to run this.")
    }
    let folder = URL(fileURLWithPath: path)
    let engine = LocalSpeechEngine {
      SpeechModelFiles(
        recognizer: folder.appendingPathComponent("zh.tzf"),
        voiceActivity: folder.appendingPathComponent("silero_vad.onnx"))
    }

    for (index, fixture) in Self.fixtures.enumerated() {
      let pcm = try synthesize(fixture.spoken, voice: fixture.voice)
      let finished = expectation(description: fixture.spoken)
      var transcript: String?
      engine.onEvent = { id, event in
        guard id == UInt64(index) else { return }
        switch event {
        case .final(let text): transcript = text
        case .failed(let message): XCTFail(message)
        default: return
        }
        finished.fulfill()
      }
      try engine.start(sessionID: UInt64(index))
      for start in stride(from: 0, to: pcm.count, by: 3_200) {
        engine.send(pcm.subdata(in: start..<min(start + 3_200, pcm.count)))
      }
      engine.finish()
      await fulfillment(of: [finished], timeout: 10)
      XCTAssertEqual(transcript, fixture.expected)
    }
  }

  /// 16 kHz mono, signed 16-bit PCM, like the recorder produces.
  private func synthesize(_ text: String, voice: String) throws -> Data {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).wav")
    defer { try? FileManager.default.removeItem(at: url) }
    let say = Process()
    say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
    say.arguments = [
      "-v", voice, "-o", url.path, "--file-format=WAVE", "--data-format=LEI16@16000", text,
    ]
    try say.run()
    say.waitUntilExit()
    let wav = try Data(contentsOf: url)
    let header = try XCTUnwrap(wav.range(of: Data("data".utf8)))
    return wav.subdata(in: header.upperBound + 4..<wav.count)
  }
}
