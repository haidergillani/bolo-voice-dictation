import XCTest
@testable import MurmurCore

final class PipelineTests: XCTestCase {
    let pipeline = DictationPipeline()

    func run(_ raw: String, _ style: WritingStyle = .standard) -> String {
        pipeline.process(raw, style: style).text
    }

    // MARK: Fillers

    func testRemovesUmsAndUhs() {
        XCTAssertEqual(run("Um, I think we should, uh, ship it on Friday."), "I think we should ship it on Friday.")
    }

    func testRemovesLeadingSo() {
        XCTAssertEqual(run("So I was thinking we could grab lunch."), "I was thinking we could grab lunch.")
        XCTAssertEqual(run("Okay, so, the plan is simple."), "The plan is simple.")
    }

    func testKeepsSoInsideASentence() {
        XCTAssertEqual(run("It was late so we left."), "It was late so we left.")
    }

    func testRemovesYouKnowAndLike() {
        XCTAssertEqual(run("It's, you know, really good, like, honestly."), "It's really good, honestly.")
    }

    func testStutters() {
        XCTAssertEqual(run("I I think the the deck is ready."), "I think the deck is ready.")
        XCTAssertEqual(run("I think I think we're done."), "I think we're done.")
        XCTAssertEqual(run("Bye bye!"), "Bye bye!")
    }

    // MARK: Self-corrections

    func testWeekdayCorrection() {
        XCTAssertEqual(run("Let's meet Tuesday... no wait, Wednesday."), "Let's meet Wednesday.")
        XCTAssertEqual(run("Let's meet on Tuesday, no, Wednesday at noon."), "Let's meet on Wednesday at noon.")
    }

    func testUnpunctuatedCorrection() {
        XCTAssertEqual(run("lets meet tuesday no wait wednesday"), "Lets meet Wednesday.")
        XCTAssertEqual(run("there is no wait time today"), "There is no wait time today.")
    }

    func testTimeCorrectionWithAnchor() {
        XCTAssertEqual(run("The call is at 3, no, at 4."), "The call is at 4.")
    }

    func testNameCorrection() {
        XCTAssertEqual(run("Send it to John, sorry, Jane."), "Send it to Jane.")
    }

    func testSorryThatIsNotACorrection() {
        XCTAssertEqual(run("Hey, sorry, I missed your call."), "Hey, sorry, I missed your call.")
        XCTAssertEqual(run("Thanks so much, sorry for the delay."), "Thanks so much, sorry for the delay.")
    }

    func testQuestionThenNoIsNotACorrection() {
        XCTAssertEqual(run("Should we meet Monday? No, Tuesday works better."), "Should we meet Monday? No, Tuesday works better.")
    }

    func testNoWaitInNormalSpeechIsKept() {
        XCTAssertEqual(run("There's no wait at the restaurant."), "There's no wait at the restaurant.")
    }

    func testScratchThat() {
        XCTAssertEqual(run("Let's do lunch. Scratch that. Let's do dinner."), "Let's do dinner.")
    }

    func testIMeanCorrection() {
        XCTAssertEqual(run("Text her, I mean, text him, that I'm running late."), "Text him, that I'm running late.")
        XCTAssertEqual(run("I mean, it's fine."), "It's fine.")
    }

    func testFillerBetweenClauses() {
        XCTAssertEqual(run("Okay so basically the bug is in the login flow, like, the token expires too early."),
                       "The bug is in the login flow, the token expires too early.")
    }

    func testStrongMarkerFallback() {
        XCTAssertEqual(run("Bring the red folder, no wait, the blue folder."), "Bring the blue folder.")
    }

    // MARK: Spoken punctuation and commands

    func testNewLineAndQuestionMark() {
        XCTAssertEqual(run("Hey team new line are we still on for today question mark"),
                       "Hey team\nAre we still on for today?")
    }

    func testPeriodAsWordIsKept() {
        XCTAssertEqual(run("We have a trial period of two weeks."), "We have a trial period of two weeks.")
    }

    func testPressEnter() {
        let r = pipeline.process("Sounds good, see you there. Press enter.", style: .casual)
        XCTAssertTrue(r.pressEnter)
        XCTAssertEqual(r.text, "Sounds good, see you there")
    }

    func testNoPressEnter() {
        let r = pipeline.process("Can you press enter on that form for me?", style: .standard)
        XCTAssertFalse(r.pressEnter)
    }

    // MARK: Lists

    func testOrdinalList() {
        XCTAssertEqual(run("I need three things: first, milk, second, eggs, and third, bread."),
                       "I need three things:\n1. Milk\n2. Eggs\n3. Bread")
    }

    func testListWithTrailingSentence() {
        XCTAssertEqual(run("For tomorrow, first, review the deck, second, email Ena, third, book the room. Thanks everyone."),
                       "For tomorrow:\n1. Review the deck\n2. Email Ena\n3. Book the room\n\nThanks everyone.")
    }

    func testWhisperDigitList() {
        XCTAssertEqual(run("Agenda 1. Budget 2. Hiring 3. Launch date"),
                       "Agenda:\n1. Budget\n2. Hiring\n3. Launch date")
    }

    func testFirstInProseIsNotAList() {
        XCTAssertEqual(run("It was the first time I saw it."), "It was the first time I saw it.")
    }

    func testBullets() {
        XCTAssertEqual(run("Notes bullet point fix login bullet point update docs"),
                       "Notes:\n- Fix login\n- Update docs")
    }

    // MARK: Style

    func testCasualDropsPeriod() {
        XCTAssertEqual(run("sounds good see you at 5.", .casual), "Sounds good see you at 5")
    }

    func testFormalEmail() {
        XCTAssertEqual(run("hi ena thanks for sending the deck. i'll review it tonight. best, haider", .formal),
                       "Hi Ena,\n\nThanks for sending the deck. I'll review it tonight.\n\nBest,\nHaider")
    }

    func testFormalTwoWordGreeting() {
        XCTAssertEqual(run("Dear professor Smith I'm writing to ask about the essay deadline. Thank you, Haider", .formal),
                       "Dear Professor Smith,\n\nI'm writing to ask about the essay deadline.\n\nThank you,\nHaider")
    }

    func testLowercaseI() {
        XCTAssertEqual(run("i think i'm ready"), "I think I'm ready.")
    }

    func testCodeStyleNoPeriod() {
        XCTAssertEqual(run("rename the function to fetch users.", .code), "Rename the function to fetch users")
    }

    func testHallucinationFilter() {
        XCTAssertTrue(DictationPipeline.isLikelyHallucination(" Thank you. "))
        XCTAssertTrue(DictationPipeline.isLikelyHallucination("[BLANK_AUDIO]".replacingOccurrences(of: "[BLANK_AUDIO]", with: "")))
        XCTAssertFalse(DictationPipeline.isLikelyHallucination("Thank you, Ena."))
    }

    func testNormalizesWhisperTags() {
        XCTAssertEqual(run("[BLANK_AUDIO] Okay let's go (music)"), "Okay let's go.")
    }
}

final class VocabularyTests: XCTestCase {
    func testFixesNearMissNames() {
        let v = Vocabulary(terms: ["Dayoung", "Ena", "Minerva"])
        XCTAssertEqual(v.apply(to: "Ask Day young and ena about minerva."), "Ask Dayoung and Ena about Minerva.")
        XCTAssertEqual(v.apply(to: "Ping Dayong please."), "Ping Dayoung please.")
        XCTAssertEqual(v.apply(to: "Talk to Minerba"), "Talk to Minerva")
    }

    func testShortNames() {
        let v = Vocabulary(terms: ["Ena", "Eva"])
        XCTAssertEqual(v.apply(to: "Invite Enna and Eva."), "Invite Ena and Eva.")
        XCTAssertEqual(v.apply(to: "See you at the end."), "See you at the end.")
    }

    func testDoesNotTouchCommonWords() {
        let v = Vocabulary(terms: ["Ena", "Dayoung"])
        XCTAssertEqual(v.apply(to: "At the end of the day you know."), "At the end of the day you know.")
    }

    func testPossessive() {
        let v = Vocabulary(terms: ["Dayoung"])
        XCTAssertEqual(v.apply(to: "That's Dayong's laptop."), "That's Dayoung's laptop.")
    }

    func testReplacements() {
        var v = Vocabulary()
        v.learn(Correction(from: "Ina", to: "Ena"))
        XCTAssertEqual(v.apply(to: "Thanks Ina!"), "Thanks Ena!")
        XCTAssertEqual(v.terms, ["Ena"])
    }

    func testMultiWordTerm() {
        let v = Vocabulary(terms: ["Claude Code"])
        XCTAssertEqual(v.apply(to: "open claude code and run it"), "open Claude Code and run it")
    }

    func testWhisperPrompt() {
        let v = Vocabulary(terms: ["Ena", "Dayoung"])
        XCTAssertEqual(v.whisperPrompt(), "Names and terms: Ena, Dayoung.")
        XCTAssertNil(Vocabulary().whisperPrompt())
    }
}

final class LearnerTests: XCTestCase {
    func testLearnsNameFix() {
        let c = CorrectionLearner.learn(inserted: "Thanks Ina, see you Tuesday.", edited: "Thanks Ena, see you Tuesday.")
        XCTAssertEqual(c, [Correction(from: "Ina", to: "Ena")])
    }

    func testLearnsSplitName() {
        let c = CorrectionLearner.learn(inserted: "Ask Day young about it.", edited: "Ask Dayoung about it.")
        XCTAssertEqual(c, [Correction(from: "Day young", to: "Dayoung")])
    }

    func testIgnoresRewrites() {
        let c = CorrectionLearner.learn(inserted: "I think we should go to the park today",
                                        edited: "Honestly we could visit a museum tomorrow instead")
        XCTAssertEqual(c, [])
    }

    func testIgnoresEverydayWordSwaps() {
        let c = CorrectionLearner.learn(inserted: "Send the file.", edited: "Send them file.")
        XCTAssertEqual(c, [])
    }
}

final class StyleTests: XCTestCase {
    func testApps() {
        XCTAssertEqual(StyleResolver.resolve(AppContext(bundleID: "com.tinyspeck.slackmacgap")), .casual)
        XCTAssertEqual(StyleResolver.resolve(AppContext(bundleID: "com.apple.mail")), .formal)
        XCTAssertEqual(StyleResolver.resolve(AppContext(bundleID: "com.microsoft.VSCode")), .code)
        XCTAssertEqual(StyleResolver.resolve(AppContext(bundleID: "com.apple.Notes")), .standard)
    }

    func testBrowserTabs() {
        XCTAssertEqual(StyleResolver.resolve(AppContext(bundleID: "com.google.Chrome", windowTitle: "Inbox (3) - me@x.com - Gmail")), .formal)
        XCTAssertEqual(StyleResolver.resolve(AppContext(bundleID: "com.apple.Safari", windowTitle: "WhatsApp")), .casual)
        XCTAssertEqual(StyleResolver.resolve(AppContext(bundleID: "com.apple.Safari", windowTitle: "Wikipedia")), .standard)
    }

    func testOverrides() {
        XCTAssertEqual(StyleResolver.resolve(AppContext(bundleID: "com.apple.mail"), overrides: ["com.apple.mail": .casual]), .casual)
    }

    func testPolishGuards() {
        XCTAssertTrue(PolishPrompt.isAcceptable(original: "um so I think we should uh go", polished: "I think we should go."))
        XCTAssertFalse(PolishPrompt.isAcceptable(original: "what's the capital of France",
                                                 polished: "The capital of France is Paris, a city known for the Eiffel Tower and great food."))
        XCTAssertEqual(PolishPrompt.sanitize("Here's the cleaned-up text: \"Hi there\""), "Hi there")
    }
}
