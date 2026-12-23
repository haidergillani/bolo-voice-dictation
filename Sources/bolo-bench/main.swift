// Runs Bolo's speech engine on recordings, exactly as the app would, and prints what it typed,
// which language it picked, and how long you'd have waited after letting go of the key.
//   swift run -c release bolo-bench <models folder> <language> file.wav …
import AVFoundation
import BoloCore
import BoloSpeech
import Foundation

func samples(_ path: String) throws -> [Float] {
    let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
    let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
    guard file.processingFormat.sampleRate == 16_000, file.processingFormat.channelCount == 1,
          let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)) else {
        throw CocoaError(.fileReadCorruptFile)
    }
    try file.read(into: buffer)
    return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
}

@MainActor func run() async throws {
    let args = Array(CommandLine.arguments.dropFirst())
    guard args.count >= 3 else { print("usage: bolo-bench <models folder> <language> file.wav …"); exit(2) }
    let transcriber = Transcriber(modelsFolder: URL(fileURLWithPath: args[0], isDirectory: true))
    let loading = Date()
    transcriber.use(language: args[1])
    while transcriber.state != .ready {
        if case .failed(let why) = transcriber.state { print("load failed: \(why)"); exit(1) }
        try await Task.sleep(nanoseconds: 100_000_000)
    }
    print(String(format: "loaded in %.1f s", Date().timeIntervalSince(loading)))
    RomanUrdu.warmUp()

    var empty = 0
    for path in args.dropFirst(2) {
        let audio = try samples(path)
        let session = SpeechSession(transcriber: transcriber)
        // Feed it like a live recording (but without waiting in between).
        for end in stride(from: 6_400, to: audio.count, by: 6_400) where end > session.position {
            session.feed(Array(audio[session.position..<end]))
        }
        let released = Date()
        let result = try await session.finish(audio)
        print(String(format: "%@\t%.1f s of speech\t%.2f s wait\t%@\t%@", (path as NSString).lastPathComponent,
                     Double(audio.count) / 16_000, Date().timeIntervalSince(released), result.hasUrdu ? "urdu" : "english", result.text))
        if result.text.isEmpty { empty += 1 }
    }
    if empty > 0 { print("\(empty) recordings came back empty"); exit(1) }
}
try await run()
