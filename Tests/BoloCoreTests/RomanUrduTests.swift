import XCTest
@testable import BoloCore

final class RomanUrduTests: XCTestCase {
    func r(_ s: String) -> String { RomanUrdu.romanize(s) }

    func testCommonPhrases() {
        XCTAssertEqual(r("आप कैसे हैं?"), "ap kaise hain?")
        XCTAssertEqual(r("मैं ठीक हूँ, शुक्रिया।"), "main theek hoon, shukriya.")
        XCTAssertEqual(r("कल मीटिंग है"), "kal meeting hai")
        XCTAssertEqual(r("मुझे समझ नहीं आया"), "mujhe samajh nahi aaya")
    }

    func testRulesForUnknownWords() {
        XCTAssertEqual(r("करना"), "karna")
        XCTAssertEqual(r("समझना"), "samajhna")
        XCTAssertEqual(r("कमरा"), "kamra")
        XCTAssertEqual(r("बाज़ार"), "bazar")
        XCTAssertEqual(r("खाना"), "khana")
        XCTAssertEqual(r("पानी"), "pani")
        XCTAssertEqual(r("किताब"), "kitab")
        XCTAssertEqual(r("जाएंगे"), "jayenge")
        XCTAssertEqual(r("उसके"), "uske")
        XCTAssertEqual(r("पहला"), "pahla")
        XCTAssertEqual(r("दिल"), "dil")
        XCTAssertEqual(r("हमेशा"), "hamesha")
        XCTAssertEqual(r("अपना"), "apna")
        XCTAssertEqual(r("बच्चा"), "bacha")
        XCTAssertEqual(r("अंदर"), "andar")
    }

    func testUrduScript() {
        XCTAssertEqual(r("آپ کیسے ہیں؟"), "ap kaise hain?")
        XCTAssertEqual(r("میں ٹھیک ہوں۔"), "main theek hoon.")
        XCTAssertEqual(r("کل"), "kal")
    }

    func testMainOrMein() {
        XCTAssertEqual(r("میں کل آفس میں تھا"), "main kal office mein tha")
        XCTAssertEqual(r("آج میں گھر میں ہوں"), "aaj main ghar mein hoon")
        XCTAssertEqual(r("میں نے کام کیا ہے"), "maine kaam kiya hai")
        XCTAssertEqual(r("یہ کیا ہے؟"), "ye kya hai?")
        XCTAssertEqual(r("کیا حال ہے؟"), "kya haal hai?")
        XCTAssertEqual(r("اس نے مجھے بتایا"), "us ne mujhe bataya")
        XCTAssertEqual(r("اس طرح کرو"), "is tarah karo")
    }

    func testEnglishInsideUrdu() {
        XCTAssertEqual(r("میٹنگ کی پریزنٹیشن بھیج دو"), "meeting ki presentation bhej do")
        XCTAssertEqual(r("مجھے ای میل کر دو"), "mujhe email kar do")
        XCTAssertEqual(r("کل ڈیڈلائن ہے، پراجیکٹ اپڈیٹ کرو"), "kal deadline hai, project update karo")
        XCTAssertEqual(r("میں office میں ہوں"), "main office mein hoon")
        XCTAssertEqual(r("دو میٹنگز ہیں"), "do meetings hain")
    }

    func testUnlistedUrduWordsStayReadable() {
        for word in ["بلغارین", "چھپنا", "اندردخش"] {
            let out = r(word)
            XCTAssertFalse(RomanUrdu.needsRomanizing(out), out)
            XCTAssertNil(out.range(of: "[^aeiou]{5}", options: .regularExpression), out)
        }
    }

    func testLeavesLatinAlone() {
        XCTAssertEqual(r("Ena ko message karo"), "Ena ko message karo")
        XCTAssertFalse(RomanUrdu.needsRomanizing("hello there"))
        XCTAssertTrue(RomanUrdu.needsRomanizing("hello है"))
    }

    func testPipeline() {
        var o = DictationPipeline.Options()
        o.romanUrdu = true
        let p = DictationPipeline(options: o)
        XCTAssertEqual(p.process("आप कैसे हैं?", style: .standard).text, "Ap kaise hain?")
        // "so" means sleep here; it must not be removed as a filler.
        XCTAssertEqual(p.process("अब सो जाओ", style: .casual).text, "Ab so jao")
    }

    func testLanguageRouting() {
    }
}
