import XCTest

@testable import Purrr

final class DoubaoImeSpeechEngineTests: XCTestCase {
  func testAudioSpokenWhileConnectingReachesTheServiceInOrder() async throws {
    let service = FakeService()
    service.isHoldingReplies = true
    let run = Run(service)
    // 45 ms, in chunks that do not line up with the 20 ms frames.
    run.engine.send(Data(repeating: 1, count: 1_000))
    run.engine.send(Data(repeating: 2, count: 440))
    run.engine.finish()
    await fulfillment(of: [service.received("StartTask")], timeout: 5)
    XCTAssertEqual(service.methods, ["StartTask"], "Nothing may be sent before the service accepts")

    service.onFinish = [.result("好的", isInterim: false, isVadFinished: true)]
    service.isHoldingReplies = false
    let outcome = await run.outcome()
    XCTAssertEqual(outcome, "final 好的")
    XCTAssertEqual(
      service.methods,
      ["StartTask", "StartSession", "TaskRequest", "TaskRequest", "TaskRequest", "FinishSession"])
    XCTAssertEqual(service.frameStates, [1, 3, 9])
    XCTAssertTrue(service.isClosed)
  }

  func testSavedRecordingIsNotSentTooFarAheadOfRealTime() async throws {
    let service = FakeService()
    service.onFinish = [.result("好的", isInterim: false, isVadFinished: true)]
    let started = ContinuousClock.now
    let run = Run(service, maximumLead: .milliseconds(100))
    // 400 ms, all at once.
    run.engine.send(Data(count: 12_800))
    run.engine.finish()
    let outcome = await run.outcome()
    XCTAssertEqual(outcome, "final 好的")
    XCTAssertGreaterThanOrEqual(ContinuousClock.now - started, .milliseconds(300))
    XCTAssertEqual(service.frameStates.count, 21)
    XCTAssertEqual(service.methods.last, "FinishSession")
  }

  func testSessionEndingWithoutFinalResultReturnsTheLastText() async throws {
    let service = FakeService()
    service.onAudio = [.result("今天的会议")]
    service.onFinish = [.message("SessionFinished")]
    let run = Run(service)
    run.speak()
    let outcome = await run.outcome()
    XCTAssertEqual(outcome, "final 今天的会议")
  }

  func testMissingFinalResultFallsBackToTheLastTextOrTimesOut() async throws {
    for (heard, expected) in [
      ([FakeService.Reply.result("今天的会议")], "final 今天的会议"),
      ([], "failed Speech recognition timed out."),
    ] {
      let service = FakeService()
      service.onAudio = heard
      let run = Run(service, resultTimeout: .milliseconds(100))
      run.speak()
      let outcome = await run.outcome()
      XCTAssertEqual(outcome, expected)
      XCTAssertTrue(service.isClosed)
    }
  }

  func testFailuresTellWhetherTheServiceWasReached() async throws {
    let silent = FakeService()
    silent.isHoldingReplies = true
    let outcome = await Run(silent, connectTimeout: .milliseconds(100)).outcome()
    XCTAssertEqual(outcome, "failed Couldn’t reach speech recognition.")
    XCTAssertTrue(silent.isClosed)

    for (reply, expected) in [
      (FakeService.Reply.message("SessionFailed"), "failed Speech recognition failed."),
      (.closed, "failed Couldn’t reach speech recognition."),
    ] {
      let service = FakeService()
      service.onAudio = [.result("今天"), reply]
      let run = Run(service)
      // Still recording: the partial text must not be delivered as if it were everything.
      run.engine.send(Data(count: 640))
      let outcome = await run.outcome()
      XCTAssertEqual(outcome, expected)
    }
  }

  func testCancelEndsASessionThatIsStillConnecting() async throws {
    let service = FakeService()
    service.isHoldingReplies = true
    let run = Run(service)
    await fulfillment(of: [service.received("StartTask")], timeout: 5)
    run.engine.cancel()
    let outcome = await run.outcome()
    XCTAssertEqual(outcome, "cancelled")
    XCTAssertTrue(service.isClosed)
    XCTAssertEqual(service.methods, ["StartTask"])
  }

  func testResponseUsesOnlyTheTranscriptOfTheWholeSession() throws {
    let json = #"{"results":[{"text":"你好，再见。","is_interim":false},{"text":"再见。"}]}"#
    let response = try DoubaoImeResponse(FakeService.message("", json: json))
    XCTAssertEqual(response.content, .definite("你好，再见。"))
  }

  func testTruncatedMessagesAreRejected() throws {
    // Field 7 announces more bytes than follow, then a length that does not fit in an Int.
    for bytes: [UInt8] in [
      [0x3A, 0x05, 0x01], [0x3A] + Array(repeating: 0xFF, count: 9) + [0x01], [0x3A, 0x80],
    ] {
      XCTAssertThrowsError(try DoubaoImeResponse(Data(bytes)))
    }
  }

  func testRegistrationReadsLargeDeviceIDsExactlyAndRejectsZero() {
    let id = { (json: String) in DoubaoImeService.registeredDeviceID(in: Data(json.utf8)) }
    XCTAssertEqual(id(#"{"device_id":7493989780026295819}"#), "7493989780026295819")
    XCTAssertEqual(id(#"{"device_id":0,"device_id_str":"42"}"#), "42")
    XCTAssertNil(id(#"{"device_id":0,"device_id_str":"0"}"#))
  }
}

final class DoubaoImeTranscriptTests: XCTestCase {
  func testFinalResultsReplaceExtendOrFollowEarlierOnes() {
    for (finals, expected) in [
      (["hello", "hello world"], "hello world"),
      (["hello world", "hello"], "hello world"),
      (["第一句话。", "第二句话。"], "第一句话。第二句话。"),
      (["今天天气不错", "不错我们去公园"], "今天天气不错我们去公园"),
    ] {
      var transcript = DoubaoImeTranscript()
      finals.forEach { transcript.updateFinal($0) }
      XCTAssertEqual(transcript.text, expected)
    }
  }

  func testFinalReplacesDefiniteTextThatItRevises() {
    var transcript = DoubaoImeTranscript()
    transcript.updateFinal("今天天气不错。")
    transcript.updateDefinite("今天天气不错。我们去公园八")
    XCTAssertEqual(transcript.text, "今天天气不错。我们去公园八")
    transcript.updateFinal("今天天气不错。我们去公园吧。")
    XCTAssertEqual(transcript.text, "今天天气不错。我们去公园吧。")
  }

  func testTextSurvivesAServiceThatStartsOverAfterAPause() {
    var transcript = DoubaoImeTranscript()
    transcript.updateInterim("我们先看第一个问题。")
    transcript.updateInterim("然后")
    XCTAssertEqual(transcript.text, "我们先看第一个问题。然后")
  }
}

/// One session on a fake service.
private final class Run {
  let engine: DoubaoImeSpeechEngine
  private let outcomes: AsyncStream<String>

  init(
    _ service: FakeService, connectTimeout: Duration = .seconds(5),
    resultTimeout: Duration = .seconds(5), maximumLead: Duration = .seconds(8)
  ) {
    engine = DoubaoImeSpeechEngine(
      session: DoubaoImeSession(
        connect: { DoubaoImeConnection(socket: service, deviceID: "42") },
        connectTimeout: connectTimeout, resultTimeout: resultTimeout, maximumLead: maximumLead))
    let (outcomes, feed) = AsyncStream.makeStream(of: String.self)
    self.outcomes = outcomes
    engine.onEvent = { _, event in
      switch event {
      case .final(let text): feed.yield("final \(text)")
      case .failed(let message): feed.yield("failed \(message)")
      case .cancelled: feed.yield("cancelled")
      case .connecting, .ready, .interim: break
      }
    }
    engine.start(sessionID: 7)
  }

  func speak() {
    engine.send(Data(count: 1_280))
    engine.finish()
  }

  func outcome() async -> String? {
    await outcomes.first { _ in true }
  }
}

/// Answers like the service: accepts the task and session, then sends scripted replies.
private final class FakeService: DoubaoImeSocket, @unchecked Sendable {
  enum Reply {
    case message(String)
    case result(String, isInterim: Bool = true, isVadFinished: Bool = false)
    case closed
  }

  var onAudio: [Reply] = []
  var onFinish: [Reply] = []

  private let lock = NSLock()
  private let replies: AsyncStream<Data?>
  private let feed: AsyncStream<Data?>.Continuation
  private var requests: [[UInt64: ProtobufReader.Value]] = []
  private var expectations: [String: XCTestExpectation] = [:]
  private var held: [Data?] = []
  private var isHolding = false
  private var closed = false

  init() {
    (replies, feed) = AsyncStream.makeStream(of: Data?.self)
  }

  var isClosed: Bool { lock.withLock { closed } }
  var methods: [String] { lock.withLock { requests.map(Self.method) } }
  var frameStates: [UInt64] {
    lock.withLock {
      requests.compactMap { if case .varint(let state) = $0[9] { state } else { nil } }
    }
  }

  var isHoldingReplies: Bool {
    get { lock.withLock { isHolding } }
    set {
      lock.withLock {
        isHolding = newValue
        guard !newValue else { return }
        held.forEach { feed.yield($0) }
        held = []
      }
    }
  }

  func received(_ method: String) -> XCTestExpectation {
    lock.withLock {
      let expectation = XCTestExpectation(description: method)
      if requests.map(Self.method).contains(method) { expectation.fulfill() }
      expectations[method] = expectation
      return expectation
    }
  }

  func send(_ message: Data) async throws {
    var reader = ProtobufReader(message)
    var request: [UInt64: ProtobufReader.Value] = [:]
    while let (field, value) = try reader.next() { request[field] = value }
    lock.withLock {
      requests.append(request)
      let method = Self.method(request)
      expectations[method]?.fulfill()
      switch method {
      case "StartTask": reply(.message("TaskStarted"))
      case "StartSession": reply(.message("SessionStarted"))
      case "TaskRequest" where request[9] == .varint(1): onAudio.forEach(reply)
      case "FinishSession": onFinish.forEach(reply)
      default: break
      }
    }
  }

  func receive() async throws -> Data? {
    // Like URLSession, ignores cancellation until the socket is closed.
    let next = Task { [replies] in await replies.first { _ in true } }
    guard let message = await next.value else { throw URLError(.cancelled) }
    return message
  }

  func close() {
    lock.withLock { closed = true }
    feed.finish()
  }

  private func reply(_ reply: Reply) {
    let data: Data?
    switch reply {
    case .message(let type): data = Self.message(type)
    case .result(let text, let isInterim, let isVadFinished):
      data = Self.message(
        "",
        json:
          #"{"results":[{"text":"\#(text)","is_interim":\#(isInterim),"is_vad_finished":\#(isVadFinished)}]}"#
      )
    case .closed: data = nil
    }
    if isHolding { held.append(data) } else { feed.yield(data) }
  }

  private static func method(_ request: [UInt64: ProtobufReader.Value]) -> String {
    guard case .bytes(let name) = request[5] else { return "" }
    return String(decoding: name, as: UTF8.self)
  }

  /// Field 4 is the type and field 7 the result.
  static func message(_ type: String, json: String = "") -> Data {
    var message = Data()
    for (field, text) in [(UInt8(4), type), (7, json)] where !text.isEmpty {
      precondition(text.utf8.count < 1 << 14)
      message.append(field << 3 | 2)
      message.append(UInt8(text.utf8.count & 0x7F) | 0x80)
      message.append(UInt8(text.utf8.count >> 7))
      message.append(contentsOf: text.utf8)
    }
    return message
  }
}
