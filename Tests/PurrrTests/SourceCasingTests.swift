import XCTest

@testable import Purrr

final class SourceCasingTests: XCTestCase {
  func testLowercasesOnlyTitleCasedWordsInTextWithCJK() {
    let cases = [
      ("在 Review 阶段 Normalize 一下 Format。", "在 review 阶段 normalize 一下 format。"),
      ("先看 Git Remote。Rebuild the App.\n再 Merge。", "先看 git remote。rebuild the app.\n再 merge。"),
      ("GitHub 的 API 和 TMP，还有 WorkReference", "GitHub 的 API 和 TMP，还有 WorkReference"),
      (
        "改 Package.swift、Sources/Purrr、Max_Size，看 https://example.com/Docs/Api。",
        "改 Package.swift、Sources/Purrr、Max_Size，看 https://example.com/Docs/Api。"
      ),
      ("これは Review してから Merge しましょう。", "これは review してから merge しましょう。"),
      (
        "GitHub에서 Review를 했어요. Rebuild the App. 다시 Merge 해요.",
        "GitHub에서 review를 했어요. rebuild the app. 다시 merge 해요."
      ),
      ("去 Café 见 Élodie，聊 Über 的 Projet。", "去 café 见 élodie，聊 über 的 projet。"),
      (
        "Marie va à Paris. Die Prüfung der Daten ist fertig.",
        "Marie va à Paris. Die Prüfung der Daten ist fertig."
      ),
    ]
    for (source, expected) in cases {
      XCTAssertEqual(SourceCasing.normalize(source), expected)
    }
  }

  func testOnlyDictateWithTheEnabledPresetLowercasesTheRequest() throws {
    var disabled = AdditionalInstruction.englishCapitalization
    disabled.isEnabled = false
    let cases: [(SessionMode, AdditionalInstruction, String)] = [
      (.dictate, .englishCapitalization, "先 merge 吧"),
      (.dictate, disabled, "先 Merge 吧"),
      (.translate, .englishCapitalization, "先 Merge 吧"),
    ]
    for (mode, preset, expected) in cases {
      let prompt = try TextProcessingPrompt.make(
        mode: mode, transcript: "先 Merge 吧",
        configuration: LLMConfiguration(
          baseURL: "", apiKey: "", model: "", dictatePrompt: "Edit.", translatePrompt: "Translate.",
          dictateInstructions: [preset]))
      let payload = try XCTUnwrap(
        JSONSerialization.jsonObject(with: Data(prompt.userPayload.utf8)) as? [String: Any])
      XCTAssertEqual(payload["source_text"] as? String, expected)
    }
  }

  func testRequestHeadingIsTheStockHeadingUnlessTheUserRenamesThePreset() {
    var preset = AdditionalInstruction.englishCapitalization
    XCTAssertEqual(preset.name, "Normalize English capitalization")
    XCTAssertEqual(preset.heading, "English capitalization")
    preset.name = "My casing"
    XCTAssertEqual(preset.heading, "My casing")
  }

  @MainActor
  func testCapitalizationPresetIsAddedOnceAndStaysOffForABlankBasePrompt() throws {
    let suite = "CapitalizationPresetTests-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let custom = AdditionalInstruction(id: "mine", name: "Mine", prompt: "Keep it short.")
    for (base, enabled) in [("My base prompt", true), (" ", false)] {
      defaults.set(base, forKey: "llmDictatePrompt")
      defaults.set(try JSONEncoder().encode([custom]), forKey: "llmDictateInstructions")
      let settings = AppSettings(defaults: defaults, apiKey: "")
      XCTAssertEqual(settings.dictateInstructions.map(\.id), ["english-capitalization", "mine"])
      XCTAssertEqual(settings.dictateInstructions[0].isEnabled, enabled)
      XCTAssertTrue(settings.translateInstructions.isEmpty)
      settings.dictateInstructions[0].isEnabled.toggle()
      let reloaded = AppSettings(defaults: defaults, apiKey: "")
      XCTAssertEqual(reloaded.dictateInstructions, settings.dictateInstructions)
    }
  }
}
