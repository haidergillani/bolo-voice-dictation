import AVFoundation
import CoreAudio
import Foundation

/// Records the default microphone as 16 kHz mono Float32, the format the speech engines want.
///
/// Starting a microphone can take a moment (a second or more with Bluetooth), so everything here
/// happens on its own queue and never holds up the app. The audio engine is set up ahead of time
/// and reused until you switch microphones.
final class AudioRecorder: @unchecked Sendable {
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
    /// The last bit of sound is still on its way from the microphone when you let go.
    private static let tail: TimeInterval = 0.1

    /// Called on the main queue with a 0...1 loudness value, several times a second.
    var onLevel: (@MainActor (Float) -> Void)?

    /// An audio engine that's ready to start, and the microphone it was made for.
    private struct Rig {
        let engine: AVAudioEngine
        let microphone: Microphone
    }
    private struct Microphone: Equatable {
        var device: AudioDeviceID
        var sampleRate: Double
    }

    private let queue = DispatchQueue(label: "bolo.recorder", qos: .userInteractive)
    // Only touched on `queue`.
    private var rig: Rig?
    private var recording = false
    private var restarts = 0
    /// Hands over the last recording once its tail is in.
    private var pendingFinish: (() -> Void)?
    // Shared with the audio thread.
    private let lock = NSLock()
    private var samples: [Float] = []
    private var collecting = false

    private let targetFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: AudioRecorder.sampleRate, channels: 1, interleaved: false
    )!

    init() {
        NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: nil, queue: nil
        ) { [weak self] note in
            let changed = note.object as? AVAudioEngine
            self?.queue.async { self?.configurationChanged(changed) }
        }
    }

    /// Set up ahead of the first key press. Doesn't turn the microphone on.
    func prepare() {
        queue.async { if self.rig == nil, !self.recording { self.rig = try? self.makeRig() } }
    }

    func start(onFailure: @escaping @MainActor (Error) -> Void) {
        queue.async { [self] in
            // You pressed the key again before the last recording's tail was in.
            completeFinish()
            lock.lock()
            samples.removeAll(keepingCapacity: true)
            collecting = true
            lock.unlock()
            recording = true
            restarts = 0
            do {
                try startEngine()
            } catch {
                recording = false
                DispatchQueue.main.async { MainActor.assumeIsolated { onFailure(error) } }
            }
        }
    }

    /// What's been recorded since `position`, while still recording.
    func samples(since position: Int) -> [Float] {
        lock.lock()
        defer { lock.unlock() }
        return position < samples.count ? Array(samples[position...]) : []
    }

    /// Stops, and gives everything recorded since start(). It's safe to start() again right away.
    func finish() -> Task<[Float], Never> {
        let (stream, continuation) = AsyncStream.makeStream(of: [Float].self)
        queue.async { [self] in
            pendingFinish = {
                continuation.yield(self.stop())
                continuation.finish()
            }
            queue.asyncAfter(deadline: .now() + Self.tail) { self.completeFinish() }
        }
        return Task {
            for await samples in stream { return samples }
            return []
        }
    }

    func cancel() {
        queue.async { _ = self.stop() }
    }

    // MARK: On the queue

    private func completeFinish() {
        let finish = pendingFinish
        pendingFinish = nil
        finish?()
    }

    private func stop() -> [Float] {
        recording = false
        rig?.engine.stop()
        lock.lock()
        defer { lock.unlock() }
        collecting = false
        let out = samples
        samples = []
        return out
    }

    private func startEngine() throws {
        // Reuse the engine unless you've switched microphones since.
        if let rig, let now = Self.currentMicrophone(), rig.microphone == now {
            rig.engine.prepare()
            if (try? rig.engine.start()) != nil { return }
        }
        discardRig()
        let fresh = try makeRig()
        rig = fresh
        try fresh.engine.start()
    }

    private func makeRig() throws -> Rig {
        guard let microphone = Self.currentMicrophone() else { throw RecorderError.noInput }
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw RecorderError.noInput }
        guard let converter = AVAudioConverter(from: format, to: targetFormat) else {
            throw RecorderError.converterFailed
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.process(buffer, with: converter)
        }
        engine.prepare()
        return Rig(engine: engine, microphone: microphone)
    }

    private func discardRig() {
        rig?.engine.inputNode.removeTap(onBus: 0)
        rig?.engine.stop()
        rig = nil
    }

    /// You connected or removed headphones, or a Bluetooth microphone changed quality. The engine
    /// has stopped; if you're mid-sentence, carry on with a new one.
    private func configurationChanged(_ engine: AVAudioEngine?) {
        guard let rig, engine === rig.engine else { return }
        guard recording else { return discardRig() }
        guard !rig.engine.isRunning, restarts < 5 else { return }
        restarts += 1
        discardRig()
        self.rig = try? makeRig()
        try? self.rig?.engine.start()
    }

    private static func currentMicrophone() -> Microphone? {
        func read<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ value: T) -> T? {
            var address = AudioObjectPropertyAddress(
                mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            var out = value
            var size = UInt32(MemoryLayout<T>.size)
            return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &out) == noErr ? out : nil
        }
        guard let device = read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice, AudioDeviceID(0)),
              device != kAudioObjectUnknown,
              let rate = read(device, kAudioDevicePropertyNominalSampleRate, Float64(0)) else { return nil }
        return Microphone(device: device, sampleRate: rate)
    }

    // MARK: On the audio thread

    private func process(_ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter) {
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
        let active = collecting
        if active, samples.count < AudioRecorder.maxSamples { samples.append(contentsOf: chunk) }
        lock.unlock()
        guard active else { return }

        // Map typical speech loudness (~0.01-0.2) onto 0...1 for the waveform.
        let level = min(1, max(0, (20 * log10(max(rms, 1e-5)) + 50) / 40))
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.onLevel?(level) }
        }
    }
}
