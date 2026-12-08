import AVFoundation
import Foundation

/// Records the default microphone as 16 kHz mono Float32, the format Whisper wants.
final class AudioRecorder {
    enum RecorderError: LocalizedError {
        case noInput
        case converterFailed

        var errorDescription: String? {
            switch self {
            case .noInput: return "No microphone found."
            case .converterFailed: return "Couldn't read audio from the microphone."
            }
        }
    }

    static let sampleRate: Double = 16_000
    /// Hard stop so a stuck key can't record forever (10 minutes).
    static let maxSamples = Int(sampleRate * 600)

    /// Called on the main queue with a 0...1 loudness value, ~20 times a second.
    var onLevel: (@MainActor (Float) -> Void)?

    private var engine: AVAudioEngine?
    private var converter: AVAudioConverter?
    private var samples: [Float] = []
    private let lock = NSLock()
    private let targetFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: AudioRecorder.sampleRate, channels: 1, interleaved: false
    )!

    var isRecording: Bool { engine?.isRunning ?? false }

    func start() throws {
        lock.lock()
        samples.removeAll(keepingCapacity: true)
        lock.unlock()

        // A fresh engine each time picks up the current default mic (AirPods, etc.).
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else { throw RecorderError.noInput }
        guard let converter = AVAudioConverter(from: inputFormat, to: targetFormat) else {
            throw RecorderError.converterFailed
        }
        self.converter = converter

        input.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, _ in
            self?.process(buffer)
        }
        engine.prepare()
        try engine.start()
        self.engine = engine
    }

    /// Stops and returns everything recorded since start().
    func stop() -> [Float] {
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        engine = nil
        converter = nil
        lock.lock()
        let out = samples
        samples.removeAll()
        lock.unlock()
        return out
    }

    private func process(_ buffer: AVAudioPCMBuffer) {
        guard let converter else { return }
        let ratio = targetFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
        guard let output = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else { return }

        var fed = false
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, inputStatus in
            if fed {
                inputStatus.pointee = .noDataNow
                return nil
            }
            fed = true
            inputStatus.pointee = .haveData
            return buffer
        }
        guard status != .error, let channel = output.floatChannelData else { return }
        let count = Int(output.frameLength)
        guard count > 0 else { return }
        let chunk = Array(UnsafeBufferPointer(start: channel[0], count: count))

        var sum: Float = 0
        for s in chunk { sum += s * s }
        let rms = (sum / Float(count)).squareRoot()

        lock.lock()
        if samples.count < AudioRecorder.maxSamples { samples.append(contentsOf: chunk) }
        lock.unlock()

        // Map typical speech RMS (~0.01-0.2) onto 0...1 for the waveform.
        let level = min(1, max(0, (20 * log10(max(rms, 1e-5)) + 50) / 40))
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.onLevel?(level) }
        }
    }

    /// Rough check for "nobody said anything".
    static func isSilent(_ samples: [Float]) -> Bool {
        guard !samples.isEmpty else { return true }
        var peakWindow: Float = 0
        let window = 1600  // 100 ms
        var i = 0
        while i < samples.count {
            let end = min(i + window, samples.count)
            var sum: Float = 0
            for j in i..<end { sum += samples[j] * samples[j] }
            peakWindow = max(peakWindow, (sum / Float(end - i)).squareRoot())
            i = end
        }
        return peakWindow < 0.008
    }
}
