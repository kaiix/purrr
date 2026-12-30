import Foundation

/// Runs one recognition session from connection to final text.
struct DoubaoImeSession: Sendable {
  enum Failure: Error {
    case unreachable(any Error)
    case closed
    case timedOut
    case refused(String)
    case recognition(any Error)

    /// Shown to the user. `detail` is only logged.
    var message: String {
      switch self {
      case .unreachable, .closed: "Couldn’t reach speech recognition."
      case .timedOut: "Speech recognition timed out."
      case .refused, .recognition: "Speech recognition failed."
      }
    }

    var detail: String {
      switch self {
      case .unreachable(let error): (error as? Failure)?.detail ?? error.localizedDescription
      case .recognition(let error): error.localizedDescription
      case .closed: "The service closed the connection."
      case .timedOut: "No answer in time."
      case .refused(let reason): reason
      }
    }
  }

  private enum Step {
    /// The response is nil once the service has closed the connection.
    case response(DoubaoImeResponse?)
    case inputFinished
    case timedOut
  }

  let connect: @Sendable () async throws -> DoubaoImeConnection
  /// For each step of opening a session.
  var connectTimeout: Duration = .seconds(5)
  /// For the final text, once all audio is sent.
  var resultTimeout: Duration = .seconds(8)
  /// How far the audio sent may run ahead of real time. At about 10 seconds, the service ends the
  /// session and returns only part of the text as if it were everything. Speech never gets there,
  /// but a saved recording does.
  var maximumLead: Duration = .seconds(8)

  func transcribe(
    _ audio: AsyncStream<Data>, onProgress: @Sendable (SpeechEngineEvent) -> Void
  ) async throws -> String {
    onProgress(.connecting)
    let request = DoubaoImeRequest(id: UUID().uuidString.lowercased())
    let socket: any DoubaoImeSocket
    do {
      let connection = try await connect()
      socket = connection.socket
      try await open(socket, with: request.startTask())
      try await open(socket, with: request.startSession(deviceID: connection.deviceID))
    } catch {
      throw Failure.unreachable(error)
    }
    onProgress(.ready)

    let (steps, feed) = AsyncThrowingStream.makeStream(of: Step.self)
    return try await withThrowingTaskGroup(of: Void.self) { group in
      defer {
        // A pending receive ignores cancellation.
        socket.close()
        group.cancelAll()
      }
      group.addTask {
        do {
          while let message = try await socket.receive() {
            feed.yield(.response(try DoubaoImeResponse(message)))
          }
          feed.yield(.response(nil))
        } catch {
          feed.finish(throwing: error)
        }
      }
      group.addTask {
        do {
          try await send(audio, to: socket, using: request) { feed.yield(.inputFinished) }
          try await Task.sleep(for: resultTimeout)
          feed.yield(.timedOut)
        } catch {
          feed.finish(throwing: error)
        }
      }
      return try await text(from: steps, onProgress: onProgress)
    }
  }

  /// Sends one of the messages that open a session and waits for the service to accept it.
  private func open(_ socket: any DoubaoImeSocket, with message: Data) async throws {
    try await withThrowingTaskGroup(of: Void.self) { group in
      group.addTask {
        try await socket.send(message)
        guard let reply = try await socket.receive() else { throw Failure.closed }
        if case .failed(let reason) = try DoubaoImeResponse(reply).content {
          throw Failure.refused(reason)
        }
      }
      group.addTask {
        try await Task.sleep(for: connectTimeout)
        throw Failure.timedOut
      }
      defer { group.cancelAll() }
      do {
        try await group.next()
      } catch {
        socket.close()
        throw error
      }
    }
  }

  private func send(
    _ audio: AsyncStream<Data>, to socket: any DoubaoImeSocket, using request: DoubaoImeRequest,
    onInputFinished: () -> Void
  ) async throws {
    let encoder = try OpusEncoder()
    var frames = DoubaoImeFrames()
    var timestamp = UInt64(Date().timeIntervalSince1970 * 1_000)
    var nextFrame = ContinuousClock.now - maximumLead

    func send(_ frames: [DoubaoImeFrames.Frame]) async throws {
      for frame in frames {
        try await Task.sleep(until: nextFrame, clock: .continuous)
        nextFrame += .milliseconds(20)
        let packet = try encoder.encode(frame.pcm)
        try await socket.send(request.audio(packet, state: frame.state, timestamp: timestamp))
        timestamp += 20
      }
    }

    for await pcm in audio {
      try await send(frames.append(pcm))
    }
    // The loop also ends when the session is cancelled.
    try Task.checkCancellation()
    // Before the last messages, so their answer cannot arrive first.
    onInputFinished()
    try await send(frames.finish())
    try await socket.send(request.finishSession())
  }

  private func text(
    from steps: AsyncThrowingStream<Step, any Error>,
    onProgress: @Sendable (SpeechEngineEvent) -> Void
  ) async throws -> String {
    var transcript = DoubaoImeTranscript()
    var inputFinished = false
    var text: String { transcript.text.trimmingCharacters(in: .whitespacesAndNewlines) }

    for try await step in steps {
      switch step {
      case .inputFinished:
        inputFinished = true
      case .timedOut:
        guard !text.isEmpty else { throw Failure.timedOut }
        return text
      case .response(let response):
        switch response?.content {
        case nil, .finished:
          guard inputFinished else { throw Failure.closed }
          return text
        case .failed(let reason):
          throw Failure.refused(reason)
        case .interim(let value):
          transcript.updateInterim(value)
          onProgress(.interim(text))
        case .definite(let value):
          transcript.updateDefinite(value)
          onProgress(.interim(text))
        case .final(let value):
          transcript.updateFinal(value)
          if inputFinished { return text }
        case .other:
          break
        }
      }
    }
    throw CancellationError()
  }
}

/// Cuts PCM into 20 ms frames and marks where the audio starts and ends.
struct DoubaoImeFrames {
  struct Frame: Equatable {
    let pcm: Data
    let state: DoubaoImeRequest.FrameState
  }

  private var pending = Data()
  private var isStarted = false

  mutating func append(_ pcm: Data) -> [Frame] {
    pending.append(pcm)
    var frames: [Frame] = []
    while pending.count >= OpusEncoder.bytesPerFrame {
      frames.append(next(isStarted ? .middle : .first))
    }
    return frames
  }

  /// The rest of the audio, padded with silence. The service rejects a last frame without a first
  /// one.
  mutating func finish() -> [Frame] {
    guard isStarted || !pending.isEmpty else { return [] }
    return isStarted ? [next(.last)] : [next(.first), next(.last)]
  }

  private mutating func next(_ state: DoubaoImeRequest.FrameState) -> Frame {
    isStarted = true
    var pcm = Data(pending.prefix(OpusEncoder.bytesPerFrame))
    pending = Data(pending.dropFirst(OpusEncoder.bytesPerFrame))
    pcm.append(Data(count: OpusEncoder.bytesPerFrame - pcm.count))
    return Frame(pcm: pcm, state: state)
  }
}
