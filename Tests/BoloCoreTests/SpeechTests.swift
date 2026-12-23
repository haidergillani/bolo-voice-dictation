import XCTest
@testable import BoloCore

final class SpeechTests: XCTestCase {
    private func tone(_ seconds: Double, _ level: Float = 0.1) -> [Float] {
        (0..<Int(seconds * 16_000)).map { level * sin(Float($0) * 0.15) }
    }

    func testEvidence() {
        let sure = LanguageChooser.Evidence(probabilities: [0.99, 0.98, 1, 0.99, 0.97])
        XCTAssertTrue(LanguageChooser.isClearlyEnglish(sure))
        // Mostly English with a few words it couldn't place: must not be waved through.
        let mixed = LanguageChooser.Evidence(probabilities: Array(repeating: 1, count: 40) + [0.4, 0.3, 0.5, 0.2])
        XCTAssertGreaterThan(mixed.average, -0.12)
        XCTAssertFalse(LanguageChooser.isClearlyEnglish(mixed))
        XCTAssertFalse(LanguageChooser.isClearlyEnglish(.init(probabilities: [])))
    }

    func testChoosing() {
        let vague = LanguageChooser.Evidence(average: -0.3, weakest: -0.8)
        XCTAssertEqual(LanguageChooser.choose(vague, englishProbability: 0.9999, seconds: 1.5, previous: nil), .english)
        XCTAssertEqual(LanguageChooser.choose(vague, englishProbability: 0.93, seconds: 1.5, previous: nil), .urdu)
        XCTAssertEqual(LanguageChooser.choose(vague, englishProbability: 0.93, seconds: 1.5, previous: .english), .english)
        XCTAssertEqual(LanguageChooser.choose(vague, englishProbability: 0.02, seconds: 6, previous: .english), .urdu)
        // Nothing the English engine could make out.
        XCTAssertEqual(LanguageChooser.choose(.init(probabilities: []), englishProbability: 0.999, seconds: 2, previous: nil), .urdu)
    }

    func testCutsAtAPause() {
        let speech = tone(9) + tone(0.5, 0.001) + tone(3)
        let cut = SpeechSplitter.cut(speech)
        XCTAssertNotNil(cut)
        XCTAssertEqual(Double(cut!) / 16_000, 9.25, accuracy: 0.1)
        XCTAssertNil(SpeechSplitter.cut(speech, isFinal: true), "short enough to finish in one go")
        XCTAssertNil(SpeechSplitter.cut(tone(10)), "no pause yet")
        XCTAssertNil(SpeechSplitter.cut(tone(2) + tone(0.5, 0.001) + tone(3)), "too early to cut")
        XCTAssertNil(SpeechSplitter.cut([Float](repeating: 0, count: 200_000)), "silence")
    }

    func testSilence() {
        XCTAssertTrue(SpeechSplitter.isSilent([]))
        XCTAssertTrue(SpeechSplitter.isSilent(tone(2, 0.00002)))
        XCTAssertTrue(SpeechSplitter.isSilent(tone(2, 0.003)), "steady hum")
        XCTAssertFalse(SpeechSplitter.isSilent(tone(1, 0.001) + tone(0.3, 0.02) + tone(1, 0.001)))
        XCTAssertFalse(SpeechSplitter.isSilent(tone(0.4, 0.0001) + tone(1, 0.0015) + tone(0.3, 0.0001)), "a very soft voice")
        // Room noise left over after the last word of a loud recording.
        let room = tone(1, 0.012)
        XCTAssertFalse(SpeechSplitter.isSilent(room))
        XCTAssertTrue(SpeechSplitter.isSilent(room, loudest: 0.09))
    }

    func testSoftVoicesAreOnlyCutAtRealPauses() {
        let soft = tone(9, 0.0015) + tone(0.5, 0.00005) + tone(3, 0.0015)
        XCTAssertEqual(Double(SpeechSplitter.cut(soft) ?? 0) / 16_000, 9.25, accuracy: 0.1)
        XCTAssertNil(SpeechSplitter.cut(tone(10, 0.0015)))
    }

    func testLongSpeechIsCoveredExactlyOnce() {
        let speech = tone(65)
        let pieces = SpeechSplitter.pieces(speech)
        XCTAssertEqual(pieces.flatMap { $0 }, speech)
        XCTAssertTrue(pieces.allSatisfy { $0.count <= 18 * 16_000 })
        XCTAssertEqual(SpeechSplitter.pieces([]).count, 1)
    }
}
