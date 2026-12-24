import Foundation
import XCTest

@testable import Purrr

final class ReasoningEffortTests: XCTestCase {
  @MainActor
  func testSettingsDefaultPersistSelectionAndIgnoreUnknownValues() throws {
    let suite = "ReasoningEffortTests.\(UUID())"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }

    let settings = AppSettings(defaults: defaults, apiKey: "")
    XCTAssertEqual(settings.reasoningEffort, .default)

    settings.reasoningEffort = .minimal
    XCTAssertEqual(AppSettings(defaults: defaults, apiKey: "").reasoningEffort, .minimal)

    settings.reasoningEffort = .default
    XCTAssertEqual(AppSettings(defaults: defaults, apiKey: "").reasoningEffort, .default)
    XCTAssertNil(defaults.object(forKey: "llmReasoningEffort"))

    defaults.set("unsupported-level", forKey: "llmReasoningEffort")
    XCTAssertEqual(AppSettings(defaults: defaults, apiKey: "").reasoningEffort, .default)
  }

  func testDefaultEffortOmitsReasoningEffortParameter() async throws {
    let (processor, host, capture) = makeClient { _ in
      (200, #"{"choices":[{"message":{"content":"Cleaned text"}}]}"#)
    }
    let config = LLMConfiguration(
      baseURL: "https://\(host)/v1", apiKey: "synthetic-key", model: "gpt-4.1-mini",
      dictatePrompt: "Polish text.", translatePrompt: "")

    let output = try await processor.dictate("hello", configuration: config)

    XCTAssertEqual(output, "Cleaned text")
    XCTAssertEqual(capture.bodies.count, 1)
    XCTAssertFalse(capture.bodies[0].keys.contains("reasoning_effort"))
  }

  func testSelectedEffortIsSentAcrossRequestsAndPreservedOnTemperatureRetry() async throws {
    let (processor, host, capture) = makeClient { body in
      if body["temperature"] != nil {
        return (400, #"{"error":{"message":"Unsupported parameter: temperature"}}"#)
      }
      return (200, #"{"choices":[{"message":{"content":"Done"}}]}"#)
    }
    let config = LLMConfiguration(
      baseURL: "https://\(host)/v1", apiKey: "synthetic-key", model: "reasoning-model",
      dictatePrompt: "Polish text.", translatePrompt: "Translate into {{target_language}}.",
      reasoningEffort: .low)

    let dictated = try await processor.dictate("hello", configuration: config)
    XCTAssertEqual(dictated, "Done")
    XCTAssertEqual(capture.bodies.count, 2)
    XCTAssertEqual(capture.bodies[0]["reasoning_effort"] as? String, "low")
    XCTAssertEqual(capture.bodies[0]["temperature"] as? Double, 0)
    XCTAssertEqual(capture.bodies[1]["reasoning_effort"] as? String, "low")
    XCTAssertNil(capture.bodies[1]["temperature"])

    let translated = try await processor.translate(
      "hello", targetLanguage: .simplifiedChinese, configuration: config)
    XCTAssertEqual(translated, "Done")
    XCTAssertEqual(capture.bodies.last?["reasoning_effort"] as? String, "low")

    try await processor.validate(configuration: config)
    XCTAssertEqual(capture.bodies.last?["reasoning_effort"] as? String, "low")
  }

  func testUnsupportedReasoningEffortSurfacesProviderErrorIncludingArrayPayload() async {
    let (processor, host, capture) = makeClient { _ in
      (
        400,
        #"[{"error":{"code":400,"message":"Thinking cannot be disabled for this model.","status":"INVALID_ARGUMENT"}}]"#
      )
    }
    let config = LLMConfiguration(
      baseURL: "https://\(host)/v1", apiKey: "synthetic-key", model: "gemini-2.5-pro",
      dictatePrompt: "Polish text.", translatePrompt: "", reasoningEffort: .none)

    do {
      try await processor.validate(configuration: config)
      XCTFail("Expected validate to surface the provider error.")
    } catch let TextProcessorError.requestFailed(message) {
      XCTAssertEqual(message, "Thinking cannot be disabled for this model.")
      XCTAssertEqual(capture.bodies.count, 1)
      XCTAssertEqual(capture.bodies[0]["reasoning_effort"] as? String, "none")
    } catch {
      XCTFail("Unexpected error: \(error)")
    }
  }

  @MainActor
  func testConnectionTestForwardsSelectedReasoningEffortAndInvalidatesCleanly() async throws {
    let suite = "ReasoningEffortTests.\(UUID())"
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    addTeardownBlock {
      defaults.removePersistentDomain(forName: suite)
      try? FileManager.default.removeItem(at: root)
    }

    let settings = AppSettings(defaults: defaults, apiKey: "synthetic-key")
    settings.baseURL = "https://llm.invalid/v1"
    settings.model = "reasoning-model"
    settings.reasoningEffort = .minimal

    let recorder = ValidationRecorder()
    let processor = CapturingTextProcessor { configuration in
      recorder.record(configuration.reasoningEffort)
    }
    let model = AppModel(
      settings: settings,
      history: HistoryStore(storageURL: root),
      vocabularyStore: VocabularyStore(storageURL: root),
      delivery: TextDeliveryService(frontmostApplication: { nil }),
      textProcessor: processor)

    await model.testLLMConnection()?.value

    XCTAssertEqual(recorder.efforts, [.minimal])
    XCTAssertEqual(model.connectionTestStatus, .succeeded)

    model.invalidateLLMConnectionTest()
    XCTAssertEqual(model.connectionTestStatus, .idle)
  }

  @MainActor
  func testInvalidatingInFlightConnectionTestSuppressesStaleSuccessAndError() async throws {
    let suite = "ReasoningEffortTests.\(UUID())"
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    addTeardownBlock {
      defaults.removePersistentDomain(forName: suite)
      try? FileManager.default.removeItem(at: root)
    }

    let settings = AppSettings(defaults: defaults, apiKey: "synthetic-key")
    settings.baseURL = "https://llm.invalid/v1"
    settings.model = "reasoning-model"
    settings.reasoningEffort = .low

    for result in [Result<Void, Error>.success(()), .failure(CancellationError())] {
      let gate = ValidationGate()
      let processor = CapturingTextProcessor { _ in
        try await gate.wait()
        try result.get()
      }
      let model = AppModel(
        settings: settings,
        history: HistoryStore(storageURL: root),
        vocabularyStore: VocabularyStore(storageURL: root),
        delivery: TextDeliveryService(frontmostApplication: { nil }),
        textProcessor: processor)

      let task = model.testLLMConnection()
      await gate.waitUntilStarted()
      XCTAssertEqual(model.connectionTestStatus, .testing)

      model.invalidateLLMConnectionTest()
      XCTAssertEqual(model.connectionTestStatus, .idle)

      await gate.release()
      await task?.value
      XCTAssertEqual(model.connectionTestStatus, .idle)
    }
  }

  private func makeClient(
    handler: @escaping @Sendable ([String: Any]) -> (Int, String)
  ) -> (OpenAICompatibleTextProcessor, String, BodyCapture) {
    let host = UUID().uuidString.lowercased() + ".invalid"
    let capture = BodyCapture()
    EffortURLProtocol.registry.register(host: host, capture: capture, handler: handler)
    addTeardownBlock { EffortURLProtocol.registry.unregister(host: host) }
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [EffortURLProtocol.self]
    return (
      OpenAICompatibleTextProcessor(session: URLSession(configuration: config)), host, capture
    )
  }
}

private final class BodyCapture: @unchecked Sendable {
  private let lock = NSLock()
  private var stored: [[String: Any]] = []
  var bodies: [[String: Any]] { lock.withLock { stored } }

  func append(_ body: [String: Any]) {
    lock.withLock { stored.append(body) }
  }
}

private final class EffortStubRegistry: @unchecked Sendable {
  private let lock = NSLock()
  private var stubs: [String: (BodyCapture, @Sendable ([String: Any]) -> (Int, String))] = [:]

  func register(
    host: String, capture: BodyCapture,
    handler: @escaping @Sendable ([String: Any]) -> (Int, String)
  ) {
    lock.withLock { stubs[host] = (capture, handler) }
  }

  func unregister(host: String) {
    _ = lock.withLock { stubs.removeValue(forKey: host) }
  }

  func stub(for host: String) -> (BodyCapture, @Sendable ([String: Any]) -> (Int, String))? {
    lock.withLock { stubs[host] }
  }
}

private final class EffortURLProtocol: URLProtocol {
  static let registry = EffortStubRegistry()

  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    let bodyData = readBody(from: request)
    let json = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]
    let responseTuple: (Int, String)
    if let host = request.url?.host, let (capture, handler) = Self.registry.stub(for: host) {
      capture.append(json)
      responseTuple = handler(json)
    } else {
      responseTuple = (500, "{}")
    }
    let response = HTTPURLResponse(
      url: request.url!, statusCode: responseTuple.0, httpVersion: "HTTP/1.1",
      headerFields: ["Content-Type": "application/json"])!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: Data(responseTuple.1.utf8))
    client?.urlProtocolDidFinishLoading(self)
  }

  override func stopLoading() {}

  private func readBody(from request: URLRequest) -> Data {
    if let body = request.httpBody { return body }
    guard let stream = request.httpBodyStream else { return Data() }
    stream.open()
    defer { stream.close() }
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 4096)
    while stream.hasBytesAvailable {
      let read = stream.read(&buffer, maxLength: buffer.count)
      if read <= 0 { break }
      data.append(buffer, count: read)
    }
    return data
  }
}

private final class ValidationRecorder: @unchecked Sendable {
  private let lock = NSLock()
  private var stored: [ReasoningEffort] = []
  var efforts: [ReasoningEffort] { lock.withLock { stored } }

  func record(_ effort: ReasoningEffort) {
    lock.withLock { stored.append(effort) }
  }
}

private actor ValidationGate {
  private var started = false
  private var released = false
  private var startWaiter: CheckedContinuation<Void, Never>?
  private var releaseWaiter: CheckedContinuation<Void, Never>?

  func wait() async throws {
    started = true
    startWaiter?.resume()
    startWaiter = nil
    if !released {
      await withCheckedContinuation { releaseWaiter = $0 }
    }
  }

  func waitUntilStarted() async {
    if !started {
      await withCheckedContinuation { startWaiter = $0 }
    }
  }

  func release() {
    released = true
    releaseWaiter?.resume()
    releaseWaiter = nil
  }
}

private final class CapturingTextProcessor: TextProcessor {
  let onValidate: @Sendable (LLMConfiguration) async throws -> Void

  init(onValidate: @escaping @Sendable (LLMConfiguration) async throws -> Void) {
    self.onValidate = onValidate
  }

  func dictate(_ transcript: String, configuration: LLMConfiguration) async throws -> String {
    transcript
  }

  func translate(
    _ transcript: String, targetLanguage: TranslationLanguage, configuration: LLMConfiguration
  ) async throws -> String {
    transcript
  }

  func validate(configuration: LLMConfiguration) async throws {
    try await onValidate(configuration)
  }

  func listModels(baseURL: String, apiKey: String) async throws -> [String] { [] }

  func reviewVocabulary(
    _ candidates: [VocabularyCandidate], configuration: LLMConfiguration
  ) async throws -> [VocabularyReviewDecision] {
    []
  }
}
