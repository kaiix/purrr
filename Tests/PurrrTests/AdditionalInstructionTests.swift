import Foundation
import XCTest

@testable import Purrr

final class AdditionalInstructionTests: XCTestCase {
  @MainActor
  func testPunctuationPresetUpgradePreservesCustomEditsAndEnabledState() throws {
    let suite = "PunctuationPresetUpgradeTests-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    // Persisted text from earlier releases, independent of the current preset constant.
    let previousPrompt = """
      Use English punctuation and English-style spacing in prose, even when the text is Chinese. Use ASCII commas, periods, question marks, exclamation marks, colons, semicolons, parentheses, straight quotation marks, and apostrophes instead of their full-width or curly equivalents. Use one space after prose punctuation when more text follows, including between Chinese sentences, and no space before it. Keep opening parentheses and opening quotes attached to their contents. Do not insert spaces between Chinese characters or split words. Preserve paragraphs and list structure.

      For example, 你好，世界。你今天好吗？ becomes 你好, 世界. 你今天好吗?

      Preserve literal code, URLs, file paths, numbers, identifiers, exact labels, and canonical names, including their internal punctuation and spacing. This instruction controls punctuation and spacing only; the base task still governs wording and polishing. Do not translate the text or introduce different sentence boundaries just to change punctuation style.
      """
    let punctuationCheckPrompt = """
      Carry out the base editing task normally. Then, as a final formatting step, normalize punctuation and spacing across EVERY prose sentence, even when the output is Chinese. This preference overrides only the base task's default punctuation and spacing conventions. Do not translate the text or change its meaning or sentence boundaries to apply this style.

      In prose, convert Chinese punctuation throughout the result: ， and 、 become commas (,); 。 becomes a period (.); ？ becomes ?; ！ becomes !; ： becomes :; ； becomes ;. Use ASCII parentheses and straight quotation marks or apostrophes instead of full-width parentheses and curly quotes.

      Use one space after prose commas, periods, question marks, exclamation marks, colons, and semicolons when more text follows, including between Chinese sentences. Do not add spaces before punctuation or immediately inside paired quotes or parentheses. When closing quotes or parentheses follow punctuation, place any following sentence space after the closing mark. Do not split Chinese words or insert spaces between Chinese characters. Preserve paragraph breaks and list structure.

      Preserve literal code, URLs, paths, numbers, identifiers, exact labels, and canonical names exactly as they appear in the decoded source_text, including their internal punctuation and spacing. Do not copy JSON escape backslashes that are not part of those original literals. Apply punctuation conversions only outside these protected spans.

      Before returning, check the entire result, not just the first sentence, for remaining Chinese prose punctuation and missing spaces. Keep the base task's filler removal, repetition cleanup, and spoken self-corrections when requested; if the base task does not request polishing, change only punctuation and spacing.
      """
    let custom = AdditionalInstruction(
      id: "custom-item", name: "My copy", prompt: previousPrompt, isEnabled: true)
    let translate = AdditionalInstruction(
      id: "translation", name: "My translation rule", prompt: "Keep my tone.", isEnabled: true)
    defaults.set(try JSONEncoder().encode([translate]), forKey: "llmTranslateInstructions")
    defaults.set("My base prompt", forKey: "llmDictatePrompt")
    for (stock, enabled) in [
      (previousPrompt, false), (previousPrompt, true), (punctuationCheckPrompt, true),
    ] {
      let old = AdditionalInstruction(
        id: "english-punctuation-and-spacing", name: "My preset name", prompt: stock,
        isEnabled: enabled)
      defaults.set(try JSONEncoder().encode([custom, old]), forKey: "llmDictateInstructions")
      let settings = AppSettings(defaults: defaults, apiKey: "")
      // The capitalization preset is added first.
      XCTAssertEqual(settings.dictateInstructions[1], custom)
      let upgraded = settings.dictateInstructions[2]
      XCTAssertNotEqual(upgraded.prompt, stock)
      XCTAssertEqual(upgraded.prompt, AdditionalInstruction.englishPunctuation.prompt)
      XCTAssertEqual(upgraded.id, old.id)
      XCTAssertEqual(upgraded.name, old.name)
      XCTAssertEqual(upgraded.isEnabled, enabled)
      XCTAssertFalse(upgraded.isModified)
      let reloaded = AppSettings(defaults: defaults, apiKey: "")
      XCTAssertEqual(reloaded.dictateInstructions, settings.dictateInstructions)
      XCTAssertEqual(reloaded.dictatePrompt, "My base prompt")
      XCTAssertEqual(reloaded.translateInstructions, [translate])
    }
    let edited = AdditionalInstruction(
      id: "english-punctuation-and-spacing", name: "My edited preset",
      prompt: previousPrompt + "\nKeep my custom requirement.", isEnabled: true)
    defaults.set(try JSONEncoder().encode([edited]), forKey: "llmDictateInstructions")
    XCTAssertEqual(
      Array(AppSettings(defaults: defaults, apiKey: "").dictateInstructions.dropFirst()), [edited])
  }

  @MainActor
  func testExistingDictateDataSurvivesAndTranslateEditsPersistSeparately() throws {
    let suite = "AdditionalInstructionTests-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let oldData = Data(
      """
      [{"id":"english-punctuation-and-spacing","name":"English punctuation and spacing","prompt":"My existing Dictate edit.","isEnabled":true},
       {"id":"custom-one","name":"My custom item","prompt":"DICTATE_ONLY","isEnabled":true}]
      """.utf8)
    defaults.set(oldData, forKey: "llmDictateInstructions")
    defaults.set("My Translate template", forKey: "llmTranslatePrompt")
    let settings = AppSettings(defaults: defaults, apiKey: "")
    let originalDictate = settings.dictateInstructions
    XCTAssertEqual(
      originalDictate.dropFirst().map(\.prompt), ["My existing Dictate edit.", "DICTATE_ONLY"])
    XCTAssertTrue(originalDictate.allSatisfy(\.isEnabled))
    XCTAssertTrue(settings.translateInstructions.isEmpty)
    settings.translateInstructions.append(
      .init(
        id: "custom-one", name: "Same ID, different mode", prompt: "TRANSLATE_ONLY", isEnabled: true
      ))
    let reloaded = AppSettings(defaults: defaults, apiKey: "")
    XCTAssertEqual(reloaded.dictateInstructions, originalDictate)
    XCTAssertEqual(reloaded.translateInstructions, settings.translateInstructions)
    XCTAssertEqual(reloaded.translatePrompt, "My Translate template")
    XCTAssertNil(reloaded.translateInstructions[0].defaultPrompt)
    XCTAssertTrue(reloaded.translateInstructions[0].isEnabled)
    reloaded.translateInstructions.removeAll { $0.id == "custom-one" }
    let final = AppSettings(defaults: defaults, apiKey: "")
    XCTAssertEqual(final.dictateInstructions, originalDictate)
    XCTAssertTrue(final.translateInstructions.isEmpty)
  }

  @MainActor
  func testRetiredTranslatePresetIsRemovedButEditsAndCustomInstructionsSurvive() throws {
    let suite = "RetiredTranslatePresetTests-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let custom = AdditionalInstruction(
      id: "my-formatting", name: "English punctuation and spacing", prompt: "My own rule.",
      isEnabled: true)
    var legacy = AdditionalInstruction.legacyTranslatePunctuation
    for enabled in [false, true] {
      legacy.isEnabled = enabled
      defaults.set(try JSONEncoder().encode([legacy, custom]), forKey: "llmTranslateInstructions")
      let settings = AppSettings(defaults: defaults, apiKey: "")
      XCTAssertEqual(settings.translateInstructions, [custom])
      let persisted = try JSONDecoder().decode(
        [AdditionalInstruction].self,
        from: XCTUnwrap(defaults.data(forKey: "llmTranslateInstructions")))
      XCTAssertEqual(persisted, [custom])
    }
    legacy.prompt = "Keep my edited rule."
    defaults.set(try JSONEncoder().encode([legacy, custom]), forKey: "llmTranslateInstructions")
    let settings = AppSettings(defaults: defaults, apiKey: "")
    let retained = try XCTUnwrap(settings.translateInstructions.first)
    XCTAssertNotEqual(retained.id, legacy.id)
    XCTAssertEqual(retained.prompt, "Keep my edited rule.")
    XCTAssertEqual(retained.name, legacy.name)
    XCTAssertTrue(retained.isEnabled)
    XCTAssertNil(retained.defaultPrompt)
    XCTAssertEqual(settings.translateInstructions.last, custom)
    XCTAssertEqual(
      AppSettings(defaults: defaults, apiKey: "").translateInstructions,
      settings.translateInstructions)
    // Once converted to a custom item, even its old text must not trigger migration again.
    settings.translateInstructions[0].prompt =
      AdditionalInstruction.legacyTranslatePunctuation.prompt
    XCTAssertEqual(
      AppSettings(defaults: defaults, apiKey: "").translateInstructions,
      settings.translateInstructions)
  }

  @MainActor
  func testSettingsPreserveExistingBasePromptAndPersistIndependentInstructionEdits() throws {
    let suite = "DictateInstructionTests-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set("My existing template", forKey: "llmDictatePrompt")
    let settings = AppSettings(defaults: defaults, apiKey: "")
    XCTAssertEqual(settings.dictatePrompt, "My existing template")
    XCTAssertEqual(
      settings.dictateInstructions.filter(\.isEnabled).map(\.id), ["english-capitalization"])
    settings.dictateInstructions[0].prompt = "Use ASCII punctuation."
    settings.dictateInstructions[0].isEnabled = true
    XCTAssertTrue(settings.dictateInstructions[0].isModified)
    settings.dictateInstructions.append(
      .init(id: "custom-one", name: "Keep lists", prompt: "Keep list formatting.", isEnabled: true))
    settings.dictateInstructions.append(
      .init(id: "custom-two", name: "Disabled note", prompt: "Retain my edit."))
    let saved = settings.dictateInstructions

    let reloaded = AppSettings(defaults: defaults, apiKey: "")
    XCTAssertEqual(reloaded.dictateInstructions, saved)
    XCTAssertEqual(reloaded.dictatePrompt, "My existing template")
    reloaded.dictateInstructions[0].isEnabled = false
    XCTAssertEqual(reloaded.dictateInstructions[0].prompt, "Use ASCII punctuation.")
    reloaded.dictateInstructions[0].prompt = try XCTUnwrap(
      reloaded.dictateInstructions[0].defaultPrompt)
    XCTAssertFalse(reloaded.dictateInstructions[0].isModified)
    XCTAssertFalse(reloaded.dictateInstructions[0].isEnabled)
    XCTAssertEqual(reloaded.dictateInstructions[1], saved[1])
    reloaded.dictateInstructions.removeAll { $0.id == "custom-one" }
    let final = AppSettings(defaults: defaults, apiKey: "")
    XCTAssertEqual(final.dictateInstructions.map(\.id), [saved[0].id, saved[1].id, "custom-two"])
    XCTAssertEqual(final.dictateInstructions.last?.prompt, "Retain my edit.")
  }
}
