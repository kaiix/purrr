import XCTest

@testable import Purrr

@MainActor
final class ModelListTests: XCTestCase {
  private func makeModel(
    typedModel: String, listModels: @escaping () async throws -> [String]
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

  func testAnAPIWithoutAModelListIsNotReportedAsAProblem() async throws {
    let cloudflare = """
      {"success":false,"errors":[{"code":7001,"message":"GET not supported for requested URI."}]}
      """
    for (status, body) in [(405, cloudflare), (404, ""), (200, "<html></html>")] {
      let model = try makeModel(typedModel: "@cf/meta/llama") {
        try await self.listModels(status: status, body: body)
      }
      await model.refreshLLMModels()?.value
      XCTAssertEqual(model.modelListStatus, .unavailable, "HTTP \(status)")
      XCTAssertEqual(model.settings.model, "@cf/meta/llama")
    }
  }

  func testRejectedKeyShowsTheReasonInEitherErrorFormat() async throws {
    for body in [
      #"{"error":{"message":"Bad key"}}"#, #"{"error":[{"code":2009,"message":"Bad key"}]}"#,
      #"{"errors":[{"code":1000,"message":"Bad key"}]}"#,
    ] {
      do {
        _ = try await listModels(status: 401, body: body)
        XCTFail("Expected a failure for \(body)")
      } catch {
        XCTAssertEqual(error.localizedDescription, "Bad key", body)
      }
    }
  }

  private func listModels(status: Int, body: String) async throws -> [String] {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [ModelListURLProtocol.self]
    configuration.httpAdditionalHeaders = ["X-Stub-Status": "\(status)", "X-Stub-Body": body]
    return try await OpenAICompatibleTextProcessor(
      session: URLSession(configuration: configuration)
    )
    .listModels(baseURL: "https://models.invalid/v1", apiKey: "synthetic-key")
  }
}

/// Answers with the status and body carried in the session's own headers.
private final class ModelListURLProtocol: URLProtocol {
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func startLoading() {
    let status = request.value(forHTTPHeaderField: "X-Stub-Status").flatMap(Int.init) ?? 500
    let body = request.value(forHTTPHeaderField: "X-Stub-Body") ?? ""
    let response = HTTPURLResponse(
      url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: Data(body.utf8))
    client?.urlProtocolDidFinishLoading(self)
  }
  override func stopLoading() {}
}

private struct ListingTextProcessor: TextProcessor {
  let models: () async throws -> [String]

  func listModels(baseURL: String, apiKey: String) async throws -> [String] {
    try await models()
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
