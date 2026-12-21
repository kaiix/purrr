import XCTest

@testable import Purrr

@MainActor
final class ModelListTests: XCTestCase {
  private func makeModel(
    typedModel: String, listModels: @escaping () throws -> [String]
  ) throws -> AppModel {
    let name = "ModelListTests.\(UUID())"
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(name)
    let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
    addTeardownBlock {
      defaults.removePersistentDomain(forName: name)
      try? FileManager.default.removeItem(at: root)
    }
    let settings = AppSettings(defaults: defaults, apiKey: "synthetic-key")
    settings.baseURL = "https://models.invalid/v1"
    settings.model = typedModel
    return AppModel(
      settings: settings,
      history: HistoryStore(storageURL: root),
      vocabularyStore: VocabularyStore(storageURL: root),
      delivery: TextDeliveryService(frontmostApplication: { nil }),
      textProcessor: ListingTextProcessor(models: listModels))
  }

  func testTypedModelSurvivesAListThatDoesNotContainIt() async throws {
    let model = try makeModel(typedModel: "@cf/meta/llama-3.1-8b-instruct") {
      ["gpt-4.1-mini", "gpt-4o"]
    }

    await model.refreshLLMModels()?.value

    XCTAssertEqual(model.settings.model, "@cf/meta/llama-3.1-8b-instruct")
    XCTAssertEqual(model.availableLLMModels, ["gpt-4.1-mini", "gpt-4o"])
  }

  func testEmptyModelTakesTheFirstListedModel() async throws {
    let model = try makeModel(typedModel: "") { ["gpt-4.1-mini", "gpt-4o"] }

    await model.refreshLLMModels()?.value

    XCTAssertEqual(model.settings.model, "gpt-4.1-mini")
  }

  func testTypedModelStaysUsableWhenTheProviderCannotListModels() async throws {
    let model = try makeModel(typedModel: "@cf/meta/llama-3.1-8b-instruct") {
      throw TextProcessorError.requestFailed("GET not supported for requested URI.")
    }

    await model.refreshLLMModels()?.value
    model.invalidateLLMModels()  // What Settings does when the base URL or API key is edited.

    XCTAssertEqual(model.settings.model, "@cf/meta/llama-3.1-8b-instruct")
    XCTAssertTrue(model.settings.isLLMConfigured)
  }
}

private struct ListingTextProcessor: TextProcessor {
  let models: () throws -> [String]

  func listModels(baseURL: String, apiKey: String) async throws -> [String] {
    try models()
  }

  func dictate(_ transcript: String, configuration: LLMConfiguration) async throws -> String {
    transcript
  }

  func translate(
    _ transcript: String, targetLanguage: TranslationLanguage, configuration: LLMConfiguration
  ) async throws -> String {
    transcript
  }

  func validate(configuration: LLMConfiguration) async throws {}

  func reviewVocabulary(
    _ candidates: [VocabularyCandidate], configuration: LLMConfiguration
  ) async throws -> [VocabularyReviewDecision] {
    []
  }
}
