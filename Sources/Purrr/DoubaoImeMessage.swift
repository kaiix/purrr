import Foundation

// The Doubao IME wire format: protobuf messages with a few string fields, written by hand to avoid
// a protobuf dependency. Ported from Koe (MIT, see THIRD_PARTY_NOTICES.md).

struct DoubaoImeRequest {
  enum FrameState: UInt64 {
    case first = 1
    case middle = 3
    case last = 9
  }

  /// The fixed key of the official app. The service does not use a key per installation.
  private static let appKey = "OrnqKvSSrs"

  /// Identifies the session. Every message of a session carries the same one.
  let id: String

  func startTask() -> Data {
    encode("StartTask", key: Self.appKey)
  }

  func startSession(deviceID: String) throws -> Data {
    let configuration: [String: Any] = [
      "audio_info": [
        "channel": 1,
        "format": "speech_opus",
        "sample_rate": 16_000,
      ],
      "enable_punctuation": true,
      "enable_speech_rejection": false,
      "extra": [
        "app_name": "com.android.chrome",
        "cell_compress_rate": 8,
        "did": deviceID,
        "enable_asr_threepass": true,
        "enable_asr_twopass": true,
        "input_mode": "tool",
      ],
    ]
    let payload = try JSONSerialization.data(withJSONObject: configuration, options: .sortedKeys)
    return encode("StartSession", key: Self.appKey, payload: payload)
  }

  func audio(_ packet: Data, state: FrameState, timestamp: UInt64) -> Data {
    var message = encode(
      "TaskRequest", payload: Data(#"{"extra":{},"timestamp_ms":\#(timestamp)}"#.utf8),
      audio: packet)
    message.appendVarint(9 << 3)
    message.appendVarint(state.rawValue)
    return message
  }

  func finishSession() -> Data {
    encode("FinishSession", key: Self.appKey)
  }

  private func encode(
    _ method: String, key: String = "", payload: Data = Data(), audio: Data = Data()
  ) -> Data {
    var message = Data()
    message.appendField(2, Data(key.utf8))
    message.appendField(3, Data("ASR".utf8))
    message.appendField(5, Data(method.utf8))
    message.appendField(6, payload)
    message.appendField(7, audio)
    message.appendField(8, Data(id.utf8))
    return message
  }
}

struct DoubaoImeResponse {
  enum Content: Equatable {
    case interim(String)
    /// Settled for the audio so far. The service can still change its punctuation later.
    case definite(String)
    /// The result for the whole session, sent once after the audio ends.
    case final(String)
    case finished
    case failed(String)
    /// Heartbeats, acknowledgements, and notices without text.
    case other
  }

  private struct Payload: Decodable {
    struct Result: Decodable {
      struct Extra: Decodable { var nonstreamResult: Bool? }
      var text: String?
      var isInterim: Bool?
      var isVadFinished: Bool?
      var extra: Extra?
    }
    struct Extra: Decodable { var vadStart: Bool? }
    var results: [Result]?
    var extra: Extra?
  }

  let content: Content

  init(_ message: Data) throws {
    var type = ""
    var status: Int32 = 0
    var statusMessage = ""
    var payload = Data()
    var reader = ProtobufReader(message)
    while let field = try reader.next() {
      switch field {
      case (4, .bytes(let value)): type = String(decoding: value, as: UTF8.self)
      case (5, .varint(let value)): status = Int32(truncatingIfNeeded: value)
      case (6, .bytes(let value)): statusMessage = String(decoding: value, as: UTF8.self)
      case (7, .bytes(let value)): payload = value
      default: break
      }
    }
    switch type {
    case "TaskFailed", "SessionFailed":
      content = .failed("\(type) (code=\(status)): \(statusMessage)")
    case "SessionFinished":
      content = .finished
    default:
      content = Self.recognition(in: payload)
    }
  }

  private static func recognition(in payload: Data) -> Content {
    // The first result is the transcript of the whole session. The others repeat parts of it.
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    guard let payload = try? decoder.decode(Payload.self, from: payload),
      payload.extra?.vadStart != true,
      let result = payload.results?.first, let text = result.text, !text.isEmpty
    else { return .other }
    let isInterim = result.isInterim ?? true
    if !isInterim, result.isVadFinished == true { return .final(text) }
    if !isInterim || result.extra?.nonstreamResult == true { return .definite(text) }
    return .interim(text)
  }
}

struct ProtobufReader {
  enum Value: Equatable {
    case varint(UInt64)
    case bytes(Data)
    case fixed
  }

  struct Malformed: Error {}

  private var remaining: Data

  init(_ message: Data) {
    remaining = message
  }

  mutating func next() throws -> (field: UInt64, value: Value)? {
    guard !remaining.isEmpty else { return nil }
    let tag = try varint()
    let value: Value
    switch tag & 7 {
    case 0:
      value = .varint(try varint())
    case 1:
      _ = try bytes(8)
      value = .fixed
    case 2:
      value = .bytes(try bytes(try varint()))
    case 5:
      _ = try bytes(4)
      value = .fixed
    default:
      throw Malformed()
    }
    return (tag >> 3, value)
  }

  private mutating func varint() throws -> UInt64 {
    var value: UInt64 = 0
    for shift in stride(from: UInt64(0), to: 64, by: 7) {
      guard let byte = remaining.popFirst() else { throw Malformed() }
      value |= UInt64(byte & 0x7F) << shift
      if byte & 0x80 == 0 { return value }
    }
    throw Malformed()
  }

  /// The length comes from the network, so it can be larger than the message.
  private mutating func bytes(_ count: UInt64) throws -> Data {
    guard count <= UInt64(remaining.count) else { throw Malformed() }
    defer { remaining.removeFirst(Int(count)) }
    return remaining.prefix(Int(count))
  }
}

extension Data {
  fileprivate mutating func appendField(_ field: UInt64, _ value: Data) {
    guard !value.isEmpty else { return }
    appendVarint(field << 3 | 2)
    appendVarint(UInt64(value.count))
    append(value)
  }

  fileprivate mutating func appendVarint(_ value: UInt64) {
    var value = value
    while value > 0x7F {
      append(UInt8(value & 0x7F) | 0x80)
      value >>= 7
    }
    append(UInt8(value))
  }
}
