import AVFoundation

/// Encodes 16 kHz mono, signed 16-bit PCM into Opus packets of 20 ms with the encoder in macOS.
final class OpusEncoder {
  static let bytesPerFrame = 640
  private static let samplesPerFrame: AVAudioFrameCount = 320

  struct EncodingFailed: Error {}

  private let converter: AVAudioConverter
  private let input: AVAudioPCMBuffer
  private let output: AVAudioCompressedBuffer

  init() throws {
    var opus = AudioStreamBasicDescription()
    opus.mSampleRate = 16_000
    opus.mFormatID = kAudioFormatOpus
    opus.mFramesPerPacket = Self.samplesPerFrame
    opus.mChannelsPerFrame = 1
    guard
      let pcm = AVAudioFormat(
        commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true),
      let format = AVAudioFormat(streamDescription: &opus),
      let converter = AVAudioConverter(from: pcm, to: format),
      let input = AVAudioPCMBuffer(pcmFormat: pcm, frameCapacity: Self.samplesPerFrame)
    else { throw EncodingFailed() }
    converter.bitRate = 24_000
    self.converter = converter
    self.input = input
    output = AVAudioCompressedBuffer(
      format: format, packetCapacity: 1, maximumPacketSize: converter.maximumOutputPacketSize)
  }

  /// `frame` must hold exactly `bytesPerFrame` bytes.
  func encode(_ frame: Data) throws -> Data {
    guard frame.count == Self.bytesPerFrame, let samples = input.int16ChannelData?[0] else {
      throw EncodingFailed()
    }
    frame.withUnsafeBytes {
      UnsafeMutableRawPointer(samples).copyMemory(from: $0.baseAddress!, byteCount: $0.count)
    }
    input.frameLength = Self.samplesPerFrame

    var provided = false
    let status = converter.convert(to: output, error: nil) { [input] _, status in
      status.pointee = provided ? .noDataNow : .haveData
      defer { provided = true }
      return provided ? nil : input
    }
    guard status != .error, output.packetCount == 1, output.byteLength > 0 else {
      throw EncodingFailed()
    }
    return Data(bytes: output.data, count: Int(output.byteLength))
  }
}
