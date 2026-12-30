import Foundation

/// What a session needs from a WebSocket.
protocol DoubaoImeSocket: Sendable {
  func send(_ message: Data) async throws
  /// Returns nil once the service has closed the connection.
  func receive() async throws -> Data?
  /// Ends a pending `receive`.
  func close()
}

struct DoubaoImeConnection {
  let socket: any DoubaoImeSocket
  let deviceID: String
}

/// Opens connections to the speech service of the Doubao IME Android app, and registers this Mac as
/// a device the first time. Ported from Koe (MIT, see THIRD_PARTY_NOTICES.md).
final class DoubaoImeService: NSObject, URLSessionTaskDelegate, Sendable {
  private static let appID = 401_734
  private static let versionCode = 100_307_013
  private static let versionName = "1.3.7"
  private static let userAgent =
    "com.bytedance.android.doubaoime/100307013 (Linux; U; Android 16; en_US; Pixel 7 Pro; "
    + "Build/BP2A.250605.031.A2; Cronet/TTNetVersion:94cf429a 2025-11-17 "
    + "QuicVersion:1f89f732 2025-05-08)"

  struct RegistrationFailed: Error {}

  private let credentialURL: URL
  private let configuration: URLSessionConfiguration

  init(credentialURL: URL) {
    self.credentialURL = credentialURL
    configuration = .ephemeral
    // Connect directly. By default, audio would go through the proxy set in macOS.
    configuration.connectionProxyDictionary = [:]
  }

  func connect() async throws -> DoubaoImeConnection {
    let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    // Lets the connection finish, then releases the session and this delegate.
    defer { session.finishTasksAndInvalidate() }

    let deviceID = try await deviceID(using: session)
    var url = URLComponents(string: "wss://frontier-audio-ime-ws.doubao.com/ocean/api/v1/ws")!
    url.queryItems = [
      URLQueryItem(name: "aid", value: "\(Self.appID)"),
      URLQueryItem(name: "device_id", value: deviceID),
    ]
    var request = URLRequest(url: url.url!)
    // Longer than any recording, because the service can stay quiet while the user does.
    request.timeoutInterval = 900
    request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
    request.setValue("v2", forHTTPHeaderField: "proto-version")
    request.setValue("true", forHTTPHeaderField: "x-custom-keepalive")
    let task = session.webSocketTask(with: request)
    task.resume()
    return DoubaoImeConnection(socket: WebSocket(task: task), deviceID: deviceID)
  }

  /// Requests carry the device ID, so they must not follow a redirect to another server.
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest
  ) async -> URLRequest? {
    nil
  }

  private struct Credentials: Codable {
    var deviceID: String

    enum CodingKeys: String, CodingKey {
      case deviceID = "device_id"
    }
  }

  private func deviceID(using session: URLSession) async throws -> String {
    if let data = try? Data(contentsOf: credentialURL),
      let saved = try? JSONDecoder().decode(Credentials.self, from: data), !saved.deviceID.isEmpty
    {
      return saved.deviceID
    }
    let (data, response) = try await session.data(for: Self.registrationRequest())
    guard let response = response as? HTTPURLResponse, response.statusCode == 200,
      let deviceID = Self.registeredDeviceID(in: data)
    else { throw RegistrationFailed() }

    let files = FileManager.default
    try files.createDirectory(
      at: credentialURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard
      files.createFile(
        atPath: credentialURL.path,
        contents: try JSONEncoder().encode(Credentials(deviceID: deviceID)),
        attributes: [.posixPermissions: 0o600])
    else { throw CocoaError(.fileWriteUnknown) }
    return deviceID
  }

  static func registeredDeviceID(in response: Data) -> String? {
    guard let json = try? JSONSerialization.jsonObject(with: response) as? [String: Any] else {
      return nil
    }
    // The service answers with 0 when it refuses a device.
    let candidates = [
      (json["device_id"] as? NSNumber)?.stringValue, json["device_id_str"] as? String,
    ]
    return candidates.compactMap { $0 }.first { !$0.isEmpty && $0 != "0" }
  }

  private static func registrationRequest() throws -> URLRequest {
    let now = Int(Date().timeIntervalSince1970 * 1_000)
    let installation = UUID().uuidString.lowercased()
    let device: [String: Any] = [
      "aid": appID,
      "app_name": "oime",
      "version_code": versionCode,
      "version_name": versionName,
      "manifest_version_code": versionCode,
      "update_version_code": versionCode,
      "channel": "official",
      "device_platform": "android",
      "os": "android",
      "os_api": "34",
      "os_version": "16",
      "device_type": "Pixel 7 Pro",
      "device_brand": "google",
      "resolution": "1080*2400",
      "dpi": "420",
      "language": "zh",
      "cdid": installation,
    ]

    var url = URLComponents(string: "https://log-klink.zijieapi.com/service/2/device_register/")!
    let query = device.merging(["ssmix": "a", "_rticket": now, "ac": "wifi"]) { $1 }
    url.queryItems = query.map { URLQueryItem(name: $0, value: "\($1)") }

    let header = device.merging([
      "device_id": 0,
      "install_id": 0,
      "package": "com.bytedance.android.doubaoime",
      "device_model": "Pixel 7 Pro",
      "timezone": 8,
      "access": "wifi",
      "rom": "UP1A.231005.007",
      "rom_version": "UP1A.231005.007",
      "region": "CN",
      "tz_name": "Asia/Shanghai",
      "tz_offset": 28_800,
      "sim_region": "cn",
      "carrier_region": "cn",
      "cpu_abi": "arm64-v8a",
      "build_serial": "unknown",
      "not_request_sender": 0,
      "sig_hash": "",
      "google_aid": "",
      "mc": "",
      "serial_number": "",
      "openudid": String(format: "%016llx", UInt64.random(in: .min ... .max)),
      "clientudid": UUID().uuidString.lowercased(),
    ]) { $1 }

    var request = URLRequest(url: url.url!)
    request.httpMethod = "POST"
    request.timeoutInterval = 10
    request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONSerialization.data(withJSONObject: [
      "magic_tag": "ss_app_log", "header": header, "_gen_time": now,
    ])
    return request
  }
}

private struct WebSocket: DoubaoImeSocket {
  let task: URLSessionWebSocketTask

  func send(_ message: Data) async throws {
    try await task.send(.data(message))
  }

  func receive() async throws -> Data? {
    do {
      while true {
        if case .data(let message) = try await task.receive() { return message }
      }
    } catch {
      guard task.closeCode == .invalid else { return nil }
      throw error
    }
  }

  func close() {
    task.cancel(with: .normalClosure, reason: nil)
  }
}
