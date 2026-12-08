import AVFoundation
import LocalFlowCore

public enum AudioFile {
    /// Read any audio file as 16 kHz mono samples.
    public static func samples(at url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
        guard let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))
        else { throw SpeechError.badAudio(url.lastPathComponent) }
        try file.read(into: input)
        if file.processingFormat == target { return input.mono }

        guard let converter = AVAudioConverter(from: file.processingFormat, to: target) else {
            throw SpeechError.badAudio(url.lastPathComponent)
        }
        let ratio = target.sampleRate / file.processingFormat.sampleRate
        let capacity = AVAudioFrameCount(Double(input.frameLength) * ratio) + 1_024
        guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else {
            throw SpeechError.badAudio(url.lastPathComponent)
        }
        nonisolated(unsafe) var pending: AVAudioPCMBuffer? = input
        var failure: NSError?
        converter.convert(to: output, error: &failure) { _, status in
            defer { pending = nil }
            status.pointee = pending == nil ? .endOfStream : .haveData
            return pending
        }
        if let failure { throw failure }
        return output.mono
    }
}

extension AVAudioPCMBuffer {
    var mono: [Float] {
        guard let data = floatChannelData?[0] else { return [] }
        return Array(UnsafeBufferPointer(start: data, count: Int(frameLength)))
    }
}
