import Foundation
import XCTest

@testable import Purrr

final class ReasoningEffortTests: XCTestCase {
  func testPreferredReasoningEffortMapsKnownReasoningModelsAndStripsModelsPrefix() {
    XCTAssertEqual(
      OpenAICompatibleTextProcessor.preferredReasoningEffort(for: "gemini-3-flash-preview"),
      "minimal"
    )
    XCTAssertEqual(
      OpenAICompatibleTextProcessor.preferredReasoningEffort(for: "models/gemini-3-flash-preview"),
      "minimal"
    )
    XCTAssertEqual(
      OpenAICompatibleTextProcessor.preferredReasoningEffort(for: "models/gemini-2.5-flash"),
      "none"
    )
    XCTAssertEqual(
      OpenAICompatibleTextProcessor.preferredReasoningEffort(for: "gemini-3.0-pro"),
      "low"
    )
    XCTAssertEqual(
      OpenAICompatibleTextProcessor.preferredReasoningEffort(for: "openai/gpt-oss-120b"),
      "low"
    )
    XCTAssertNil(OpenAICompatibleTextProcessor.preferredReasoningEffort(for: "gpt-4.1-mini"))
    XCTAssertNil(OpenAICompatibleTextProcessor.preferredReasoningEffort(for: "llama-3.3-70b"))
  }

  func testReasoningEffortIsSentAndFallsBackWhenProviderRejectsParameter() async throws {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [ReasoningEffortURLProtocol.self]
    let session = URLSession(configuration: config)
    let processor = OpenAICompatibleTextProcessor(session: session)

    ReasoningEffortURLProtocol.reset()
    ReasoningEffortURLProtocol.handler = { body in
      if body["reasoning_effort"] != nil {
        return (400, #"{"error":{"message":"Unsupported parameter: reasoning_effort"}}"#)
      }
      return (200, #"{"choices":[{"message":{"content":"Cleaned text"}}]}"#)
    }

    let llmConfig = LLMConfiguration(
      baseURL: "https://llm.invalid/v1",
      apiKey: "synthetic-key",
      model: "models/gemini-3-flash-preview",
      dictatePrompt: "Polish text.",
      translatePrompt: ""
    )

    let output = try await processor.dictate("hello", configuration: llmConfig)
    XCTAssertEqual(output, "Cleaned text")
    XCTAssertEqual(ReasoningEffortURLProtocol.capturedBodies.count, 2)
    XCTAssertEqual(
      ReasoningEffortURLProtocol.capturedBodies[0]["reasoning_effort"] as? String,
      "minimal"
    )
    XCTAssertNil(ReasoningEffortURLProtocol.capturedBodies[1]["reasoning_effort"])
    XCTAssertEqual(ReasoningEffortURLProtocol.capturedBodies[1]["temperature"] as? Double, 0)
  }

  func testNonReasoningModelOmitsReasoningEffortParameter() async throws {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [ReasoningEffortURLProtocol.self]
    let session = URLSession(configuration: config)
    let processor = OpenAICompatibleTextProcessor(session: session)

    ReasoningEffortURLProtocol.reset()
    ReasoningEffortURLProtocol.handler = { _ in
      (200, #"{"choices":[{"message":{"content":"Cleaned text"}}]}"#)
    }

    let llmConfig = LLMConfiguration(
      baseURL: "https://llm.invalid/v1",
      apiKey: "synthetic-key",
      model: "gpt-4.1-mini",
      dictatePrompt: "Polish text.",
      translatePrompt: ""
    )

    let output = try await processor.dictate("hello", configuration: llmConfig)
    XCTAssertEqual(output, "Cleaned text")
    XCTAssertEqual(ReasoningEffortURLProtocol.capturedBodies.count, 1)
    XCTAssertNil(ReasoningEffortURLProtocol.capturedBodies[0]["reasoning_effort"])
  }
}

private final class ReasoningEffortURLProtocol: URLProtocol {
  private static let lock = NSLock()
  nonisolated(unsafe) static var capturedBodies: [[String: Any]] = []
  nonisolated(unsafe) static var handler: (([String: Any]) -> (Int, String))?

  static func reset() {
    lock.withLock {
      capturedBodies = []
      handler = nil
    }
  }

  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    let bodyData = readBody(from: request)
    let json = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]
    let responseTuple: (Int, String) = Self.lock.withLock {
      Self.capturedBodies.append(json)
      return Self.handler?(json) ?? (500, "{}")
    }
    let response = HTTPURLResponse(
      url: request.url!,
      statusCode: responseTuple.0,
      httpVersion: "HTTP/1.1",
      headerFields: ["Content-Type": "application/json"]
    )!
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
