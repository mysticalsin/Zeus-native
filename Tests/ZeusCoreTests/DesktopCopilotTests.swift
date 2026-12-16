import Foundation
import Testing
@testable import ZeusCore

@Suite("Desktop Copilot portable core")
struct DesktopCopilotTests {
    // MARK: - Action Schema & Validation

    @Test func validatesAll14ActionsAndEnforcesBounds() throws {
        let validBatch: [DesktopActionStep] = [
            DesktopActionStep(action: .open, text: "Google Chrome.app"),
            DesktopActionStep(action: .move, x: 500, y: 400),
            DesktopActionStep(action: .click, x: 250, y: 300),
            DesktopActionStep(action: .doubleClick, x: 260, y: 310),
            DesktopActionStep(action: .rightClick, x: 270, y: 320),
            DesktopActionStep(action: .scroll, dy: 600),
            DesktopActionStep(action: .press, text: "primary+l"),
            DesktopActionStep(action: .type, text: "hello world"),
        ]
        let validated = try DesktopActionValidator.validate(validBatch)
        #expect(validated.count == 8)
        #expect(validated[0].text == "chrome")

        let secondBatch: [DesktopActionStep] = [
            DesktopActionStep(action: .label, x: 100, y: 200, text: "Search"),
            DesktopActionStep(action: .box, x: 100, y: 100, w: 300, h: 200, text: "Region"),
            DesktopActionStep(action: .line, x: 100, y: 100, w: 200, h: 150),
            DesktopActionStep(action: .copyRegion, x: 0, y: 0, w: 1000, h: 1000),
            DesktopActionStep(action: .record, seconds: 5),
            DesktopActionStep(action: .wait),
        ]
        let validated2 = try DesktopActionValidator.validate(secondBatch)
        #expect(validated2.count == 6)

        // Batch limit = 8
        let nineSteps = Array(repeating: DesktopActionStep(action: .wait), count: 9)
        #expect(throws: DesktopActionValidationError.invalidBatchCount(max: 8)) {
            _ = try DesktopActionValidator.validate(nineSteps)
        }
        #expect(throws: DesktopActionValidationError.invalidBatchCount(max: 8)) {
            _ = try DesktopActionValidator.validate([])
        }

        // Unsupported app rejected
        #expect(throws: DesktopActionValidationError.unsupportedApp("Terminal")) {
            _ = try DesktopActionValidator.validate([DesktopActionStep(action: .open, text: "Terminal")])
        }

        // Record bounds 1...15
        #expect(throws: DesktopActionValidationError.invalidRecordDuration) {
            _ = try DesktopActionValidator.validate([DesktopActionStep(action: .record, seconds: 0)])
        }
        #expect(throws: DesktopActionValidationError.invalidRecordDuration) {
            _ = try DesktopActionValidator.validate([DesktopActionStep(action: .record, seconds: 16)])
        }

        // Scroll bounds -3000...3000 (including Int.min overflow check)
        #expect(throws: DesktopActionValidationError.invalidScrollAmount) {
            _ = try DesktopActionValidator.validate([DesktopActionStep(action: .scroll, dy: 4000)])
        }
        #expect(throws: DesktopActionValidationError.invalidScrollAmount) {
            _ = try DesktopActionValidator.validate([DesktopActionStep(action: .scroll, dy: Int.min)])
        }

        // JSON null for optional dy/seconds decodes cleanly without throwing
        let nullFieldsJSON = #"{"steps":[{"action":"click","x":100,"y":200,"dy":null,"seconds":null}]}"#
        let decodedWithNulls = try DesktopActionValidator.decodeToolArguments(nullFieldsJSON)
        #expect(decodedWithNulls.count == 1)
        #expect(decodedWithNulls[0].dy == nil && decodedWithNulls[0].seconds == nil)

        // Region overflow beyond 1000 rejected
        #expect(throws: DesktopActionValidationError.invalidRegion) {
            _ = try DesktopActionValidator.validate([DesktopActionStep(action: .box, x: 900, y: 100, w: 200, h: 100)])
        }
    }

    @Test func chordValidatorEnforcesStrictGrammar() {
        #expect(DesktopChordValidator.isValid("primary+l"))
        #expect(DesktopChordValidator.isValid("ctrl+shift+tab"))
        #expect(DesktopChordValidator.isValid("primary+shift+alt+meta+a"))
        #expect(DesktopChordValidator.isValid("primary+["))
        #expect(DesktopChordValidator.isValid("primary+="))
        #expect(DesktopChordValidator.isValid("pagedown"))
        #expect(!DesktopChordValidator.isValid(""))
        #expect(!DesktopChordValidator.isValid("super+a"))
        #expect(!DesktopChordValidator.isValid("primary+f12"))
        #expect(!DesktopChordValidator.isValid("primary+ctrl+alt+shift+meta+a")) // 5 modifiers rejected
        #expect(!DesktopChordValidator.isValid("primary+"))
    }

    @Test func structuredReplyAndPointingMarkerDecodersWorkCleanly() throws {
        let fenced = """
        ```json
        {"answer":"","steps":[{"action":"scroll","dy":600}]}
        ```
        """
        let reply = try DesktopActionValidator.decodeStructuredReply(fenced)
        #expect(reply.answer.isEmpty)
        #expect(reply.steps == [DesktopActionStep(action: .scroll, dy: 600)])

        let point1 = try DesktopActionValidator.decodePointingMarker("[420, 615]", target: "Save")
        #expect(point1 == [DesktopActionStep(action: .label, x: 420, y: 615, text: "Save")])

        let point2 = try DesktopActionValidator.decodePointingMarker("[(120, 80)]", target: "Menu")
        #expect(point2 == [DesktopActionStep(action: .label, x: 120, y: 80, text: "Menu")])

        #expect(throws: DesktopActionValidationError.invalidPosition) {
            _ = try DesktopActionValidator.decodePointingMarker("[1200, 50]", target: "Bad")
        }
    }

    @Test func coordinateSpaceRoundTripsScreenAndCropRects() throws {
        let bounds = DesktopRect(x: 0, y: 0, width: 1440, height: 900)
        let pt = DesktopCoordinateSpace.screenPoint(normalizedX: 500, normalizedY: 500, in: bounds)
        #expect(pt == DesktopPoint(x: 720, y: 450))
        let norm = try #require(DesktopCoordinateSpace.normalizedPoint(screen: pt, in: bounds))
        #expect(abs(norm.x - 500) < 0.01)
        #expect(abs(norm.y - 500) < 0.01)
        #expect(DesktopCoordinateSpace.normalizedPoint(screen: DesktopPoint(x: -10, y: 10), in: bounds) == nil)

        let crop = DesktopCoordinateSpace.pixelCropRect(x: 250, y: 500, w: 500, h: 250, imageWidth: 2000, imageHeight: 1000)
        #expect(crop.x == 500 && crop.y == 500 && crop.width == 1000 && crop.height == 250)
    }

    @Test func toolSchemasContainDesktopDeclaration() {
        let oai = DesktopCopilotToolSchema.openAIRealtimeTool()
        #expect(oai["name"] as? String == "desktop")
        let chat = DesktopCopilotToolSchema.chatCompletionsTool()
        let fn = chat["function"] as? [String: Any]
        #expect(fn?["name"] as? String == "desktop")
        let gem = DesktopCopilotToolSchema.geminiLiveTool()
        let decls = gem["functionDeclarations"] as? [[String: Any]]
        #expect(decls?.first?["behavior"] as? String == "NON_BLOCKING")
        let ollama = DesktopCopilotToolSchema.ollamaStructuredFormat()
        #expect((ollama["required"] as? [String]) == ["answer", "steps"])
    }

    // MARK: - Local Commands, 15 s Repeat & 67-Locale Phrasebook

    @Test func localCommandParserHandlesShortcutsAppsFoldersAndVoiceSafety() {
        #expect(DesktopLocalCommandParser.parse("Hey Zeus, scroll down please") == DesktopActionStep(action: .scroll, dy: 600))
        #expect(DesktopLocalCommandParser.parse("scroll up a little") == DesktopActionStep(action: .scroll, dy: -200))
        #expect(DesktopLocalCommandParser.parse("open my downloads folder") == DesktopActionStep(action: .open, text: "downloads"))
        #expect(DesktopLocalCommandParser.parse("open calculator") == DesktopActionStep(action: .open, text: "calculator"))
        #expect(DesktopLocalCommandParser.parse("go back") == DesktopActionStep(action: .press, text: "primary+["))
        #expect(DesktopLocalCommandParser.parse("next tab") == DesktopActionStep(action: .press, text: "ctrl+tab"))
        #expect(DesktopLocalCommandParser.parse("switch to tab 3") == DesktopActionStep(action: .press, text: "primary+3"))
        #expect(DesktopLocalCommandParser.parse("zoom in") == DesktopActionStep(action: .press, text: "primary+="))
        #expect(DesktopLocalCommandParser.parse("type Hello World!") == DesktopActionStep(action: .type, text: "Hello World!"))
        #expect(DesktopLocalCommandParser.parse("label Check here") == DesktopActionStep(action: .label, x: 500, y: 400, text: "Check here"))
        #expect(DesktopLocalCommandParser.parse("press primary+.") == DesktopActionStep(action: .press, text: "primary+."))
        #expect(DesktopLocalCommandParser.parse("take a screenshot") == DesktopActionStep(action: .copyRegion, x: 0, y: 0, w: 1000, h: 1000))
        #expect(DesktopLocalCommandParser.parse("record 6 seconds") == DesktopActionStep(action: .record, seconds: 6))

        // Voice safety policy: navigation/open/label are instant-safe; click/type/record require review
        #expect(DesktopLocalCommandParser.isInstantSafeVoiceStep(DesktopActionStep(action: .scroll, dy: 600)))
        #expect(DesktopLocalCommandParser.isInstantSafeVoiceStep(DesktopActionStep(action: .open, text: "downloads")))
        #expect(DesktopLocalCommandParser.isInstantSafeVoiceStep(DesktopActionStep(action: .press, text: "primary+[")))
        #expect(!DesktopLocalCommandParser.isInstantSafeVoiceStep(DesktopActionStep(action: .click)))
        #expect(!DesktopLocalCommandParser.isInstantSafeVoiceStep(DesktopActionStep(action: .type, text: "secret")))
        #expect(!DesktopLocalCommandParser.isInstantSafeVoiceStep(DesktopActionStep(action: .record, seconds: 3)))
    }

    @Test func localCommandSessionRepeatsScrollWithin15SecondsInEnglishAndChinese() {
        var session = DesktopLocalCommandSession()
        let first = session.match("scroll down", language: "auto", nowMs: 1_000)
        #expect(first == DesktopActionStep(action: .scroll, dy: 600))
        session.recordCompleted(first!, atMs: 1_100)

        let repeatEN = session.match("a little more", language: "auto", nowMs: 5_000)
        #expect(repeatEN == DesktopActionStep(action: .scroll, dy: 200))
        session.recordCompleted(repeatEN!, atMs: 5_100)

        let repeatZH = session.match("再滚动一点。", language: "zh-Hans", nowMs: 10_000)
        #expect(repeatZH == DesktopActionStep(action: .scroll, dy: 200))
        session.recordCompleted(repeatZH!, atMs: 10_100)

        // Expired after 15 seconds
        let expired = session.match("a little more", language: "auto", nowMs: 30_000)
        #expect(expired == nil)
    }

    @Test func multilingualPhrasebookCovers67LocalesAndNormalizesArabicDiacritics() {
        #expect(DesktopPhrasebookData.rows.count == 67)
        #expect(DesktopLanguageCatalog.quickCommand("baja la página", language: "es") == DesktopActionStep(action: .scroll, dy: 600))
        #expect(DesktopLanguageCatalog.quickCommand("ouvre la calculatrice", language: "fr") == DesktopActionStep(action: .open, text: "calculator"))
        #expect(DesktopLanguageCatalog.quickCommand("向下滚动。", language: "zh-Hans") == DesktopActionStep(action: .scroll, dy: 600))
        // Arabic diacritics stripped during normalization
        let withDiacritics = "اِفْتَحِ الآلَةَ الحَاسِبَةَ"
        let withoutDiacritics = DesktopLanguageCatalog.normalize(withDiacritics)
        #expect(!withoutDiacritics.contains("\u{0650}"))
        #expect(DesktopLanguageCatalog.whisperLanguage("fil") == "tl")
        #expect(DesktopLanguageCatalog.whisperLanguage("nb") == "no")
        #expect(DesktopLanguageCatalog.languageCode("not-a-lang") == "auto")
    }

    @Test func conversationRouterSkipsScreenshotsOnlyOnMetaFollowUps() {
        #expect(!DesktopConversationRouter.isConversationOnlyFollowUp("What did I just ask?", hasHistory: false))
        #expect(DesktopConversationRouter.isConversationOnlyFollowUp("What did I just ask?", hasHistory: true))
        #expect(DesktopConversationRouter.isConversationOnlyFollowUp("Actually, I meant the second option", hasHistory: true))
        #expect(!DesktopConversationRouter.isConversationOnlyFollowUp("What button did I click on screen?", hasHistory: true))
        #expect(!DesktopConversationRouter.isConversationOnlyFollowUp("Please click the Save button", hasHistory: true))
    }

    // MARK: - Control Map, Secret Redaction, OCR & Action Guards

    @Test func controlNameFilterRedactsSecretsTokensEmailsAndDigits() {
        #expect(DesktopControlNameFilter.clean("  Save   Changes ") == "Save Changes")
        #expect(DesktopControlNameFilter.clean("sk-1234567890abcdef") == "")
        #expect(DesktopControlNameFilter.clean("ghp_abcdef1234567890") == "")
        #expect(DesktopControlNameFilter.clean("user@example.com") == "")
        #expect(DesktopControlNameFilter.clean("https://secret.internal/auth") == "")
        #expect(DesktopControlNameFilter.clean("OTP 123456") == "")
        #expect(DesktopControlNameFilter.clean("Card 4242 42") == "")
        #expect(DesktopControlNameFilter.clean("Your password field") == "")
        #expect(DesktopControlNameFilter.clean(String(repeating: "a", count: 26)) == "")
        #expect(DesktopControlNameFilter.clean("Hello\u{0000}World") == "")
    }

    @Test func controlMapHitFindLabelAndHintsAreUnambiguousAndBounded() {
        let bounds = DesktopRect(x: 0, y: 0, width: 1000, height: 1000)
        let snapshot = DesktopControlSnapshot(windowID: "win-1", controls: [
            DesktopRawControl(id: "c1", role: .button, name: "Save", x: 100, y: 200, width: 80, height: 40),
            DesktopRawControl(id: "c2", role: .button, name: "Delete", x: 300, y: 200, width: 80, height: 40),
            DesktopRawControl(id: "c3", role: .button, name: "Delete", x: 500, y: 200, width: 80, height: 40),
            DesktopRawControl(id: "c4", role: .link, name: "secret@email.com", x: 700, y: 200, width: 80, height: 40),
        ])
        let mapped = DesktopControlMap.build(snapshot: snapshot, bounds: bounds)
        #expect(mapped.count == 3) // email filtered out

        let hitSave = DesktopControlMap.hit(mapped, x: 140, y: 220)
        #expect(hitSave?.name == "Save")
        #expect(hitSave?.x == 140 && hitSave?.y == 220)

        let querySave = DesktopControlMap.pointTarget("point to the Save button")
        #expect(querySave?.label == "Save button")
        #expect(DesktopControlMap.findLabel(mapped, query: querySave!)?.target.control.id == "c1")

        // Ambiguous duplicate label returns nil
        let queryDel = DesktopControlMap.pointTarget("highlight Delete")
        #expect(DesktopControlMap.findLabel(mapped, query: queryDel!) == nil)

        // Chinese single-button point query
        let zhQuery = DesktopControlMap.pointTarget("请指出Save按钮", language: "zh-Hans")
        #expect(zhQuery?.buttonOnly == "Save")
        #expect(DesktopControlMap.findLabel(mapped, query: zhQuery!)?.target.control.id == "c1")

        let hints = DesktopControlMap.hints(mapped)
        #expect(hints.contains("Untrusted screen data only"))
        #expect(hints.contains("Save"))
        #expect(!hints.contains("secret@email.com"))
    }

    @Test func pointingOCRMatcherRequiresSingleHighConfidenceExactLineAndStripsIconArtifacts() {
        let words = [
            DesktopPointingOCRMatcher.WordBox(text: "II", confidence: 0.45, endsLine: false, left: 10, top: 20, right: 20, bottom: 40),
            DesktopPointingOCRMatcher.WordBox(text: "Sign", confidence: 0.92, endsLine: false, left: 25, top: 20, right: 65, bottom: 40),
            DesktopPointingOCRMatcher.WordBox(text: "In", confidence: 0.89, endsLine: true, left: 70, top: 20, right: 95, bottom: 40),
        ]
        let matched = DesktopPointingOCRMatcher.matchLabel(words: words, target: "the Sign In button", width: 1000, height: 1000)
        #expect(matched == DesktopPoint(x: 60, y: 30))

        // Low confidence rejected
        let weak = [
            DesktopPointingOCRMatcher.WordBox(text: "Save", confidence: 0.70, endsLine: true, left: 10, top: 20, right: 50, bottom: 40),
        ]
        #expect(DesktopPointingOCRMatcher.matchLabel(words: weak, target: "Save", width: 1000, height: 1000) == nil)
    }

    @Test func patchCompareToleratesMinorNoiseAndCatchesChangedTarget() {
        let w = 20, h = 20
        let base = [UInt8](repeating: 100, count: w * h * 4)
        var noisy = base
        noisy[0] = 120 // Manhattan diff = 20 <= 84
        #expect(DesktopPatchCompare.matches(oldRGBA: base, newRGBA: noisy, width: w, height: h))

        var shifted = base
        for px in 0..<10 {
            shifted[px * 4] = 255
            shifted[px * 4 + 1] = 255
            shifted[px * 4 + 2] = 255
        }
        #expect(!DesktopPatchCompare.matches(oldRGBA: base, newRGBA: shifted, width: w, height: h))
    }

    /// Review floor (audit S2): one table decides which steps may run without a card, whatever their source.
    @Test func runsWithoutReviewIsTrueOnlyForSafeSteps() {
        let table: [(DesktopActionStep, Bool)] = [
            (DesktopActionStep(action: .scroll, dy: 600), true),
            (DesktopActionStep(action: .open, text: "downloads"), true),
            (DesktopActionStep(action: .wait), true),
            (DesktopActionStep(action: .move, x: 500, y: 400), true),
            (DesktopActionStep(action: .label, x: 500, y: 400, text: "Here"), true),
            (DesktopActionStep(action: .box, x: 100, y: 100, w: 300, h: 200), true),
            (DesktopActionStep(action: .line, x: 100, y: 100, w: 200, h: 150), true),
            (DesktopActionStep(action: .press, text: "primary+l"), true),
            (DesktopActionStep(action: .press, text: "ctrl+shift+tab"), true),
            (DesktopActionStep(action: .press, text: "pagedown"), true),
            (DesktopActionStep(action: .press, text: "primary+q"), false),
            (DesktopActionStep(action: .press, text: "primary+c"), false),
            (DesktopActionStep(action: .press, text: "primary+w"), false),
            (DesktopActionStep(action: .press), false),
            (DesktopActionStep(action: .type, text: "hello"), false),
            (DesktopActionStep(action: .click), false),
            (DesktopActionStep(action: .click, x: 500, y: 500), false),
            (DesktopActionStep(action: .doubleClick), false),
            (DesktopActionStep(action: .rightClick), false),
            (DesktopActionStep(action: .record, seconds: 5), false),
            (DesktopActionStep(action: .copyRegion, x: 0, y: 0, w: 1000, h: 1000), false),
        ]
        for (step, expected) in table {
            #expect(DesktopActionGuardPolicy.runsWithoutReview(step) == expected, "\(step.action.rawValue) \(step.text ?? "")")
        }
        // A batch skips review only when every step does.
        #expect(DesktopActionGuardPolicy.runsWithoutReview(steps: [DesktopActionStep(action: .scroll, dy: 600), DesktopActionStep(action: .wait)]))
        #expect(!DesktopActionGuardPolicy.runsWithoutReview(steps: [DesktopActionStep(action: .scroll, dy: 600), DesktopActionStep(action: .type, text: "x")]))
        // Every local command the parser can produce is either safe or reviewed, never in between.
        for phrase in ["type x", "click", "right click", "record 5", "screenshot", "copy selection", "scroll down", "open downloads", "label Here"] {
            let step = DesktopLocalCommandParser.parse(phrase)
            #expect(step != nil, "\(phrase)")
            if let step { #expect(DesktopActionGuardPolicy.runsWithoutReview(step) == !DesktopActionGuardPolicy.needsReview(step), "\(phrase)") }
        }
    }

    @Test func actionGuardPolicyAndStateBlockRepeatsAndRequireReview() {
        #expect(DesktopActionGuardPolicy.isSafeKey("primary+l"))
        #expect(DesktopActionGuardPolicy.isSafeKey("ctrl+shift+tab"))
        #expect(!DesktopActionGuardPolicy.isSafeKey("primary+q"))
        #expect(DesktopActionGuardPolicy.needsReview(DesktopActionStep(action: .click, x: 500, y: 500)))
        #expect(DesktopActionGuardPolicy.needsReview(DesktopActionStep(action: .type, text: "hi")))
        #expect(DesktopActionGuardPolicy.needsReview(DesktopActionStep(action: .press, text: "primary+w")))
        #expect(!DesktopActionGuardPolicy.needsReview(DesktopActionStep(action: .press, text: "primary+l")))
        #expect(!DesktopActionGuardPolicy.needsReview(DesktopActionStep(action: .scroll, dy: 600)))

        var state = DesktopActionGuardState()
        let click = DesktopActionStep(action: .click, x: 200, y: 300)
        state.beginObservation()
        let firstCheck = state.checkBefore(step: click, item: nil)
        #expect(firstCheck == nil)
        let fb = state.recordAfter(step: click, screenChanged: false, hasMoreSteps: true)
        #expect(fb.contains("No visible change"))
        #expect(fb.contains("Remaining actions were skipped"))
        // Without a fresh observation, blocked
        let waitingBlock = state.checkBefore(step: click, item: nil)
        #expect(waitingBlock?.contains("Waiting for a new screen") == true)
        // Even with a fresh observation, exact same signature stays blocked
        state.beginObservation()
        let repeatBlock = state.checkBefore(step: click, item: nil)
        #expect(repeatBlock?.contains("no visible effect") == true)
    }

    // MARK: - Takeover Watcher, Early Speech Gate, Gateway URL & Bar Bounds

    @Test func movementWatcherRespectsSensitiveStandardAndControllerDriftWithHardCap() {
        var sensitive = DesktopMovementWatcher(mode: .sensitive)
        let s0 = sensitive.observe(point: DesktopPoint(x: 100, y: 100), nowMs: 0)
        let s1 = sensitive.observe(point: DesktopPoint(x: 105, y: 100), nowMs: 50)
        let s2 = sensitive.observe(point: DesktopPoint(x: 107, y: 100), nowMs: 100)
        #expect(!s0)
        #expect(!s1)
        #expect(s2)

        var controller = DesktopMovementWatcher(mode: .controller)
        let c0 = controller.observe(point: DesktopPoint(x: 100, y: 100), nowMs: 0)
        #expect(!c0)
        // Gradual drift stays tolerated until 64 px hard cap from origin
        var triggered = false
        for step in 1...40 {
            let pt = DesktopPoint(x: 100 + Double(step) * 2.0, y: 100)
            if controller.observe(point: pt, nowMs: Double(step) * 100) {
                triggered = true
                #expect(pt.x - 100 > 64.0)
                break
            }
        }
        #expect(triggered)
    }

    @Test func earlySpeechGateSpeculatesBeforePauseAndDiscardsOnResumedSpeech() {
        var gate = DesktopEarlySpeechGate(sampleRate: 16_000, localTranscription: true)
        let blockSamples = gate.expectedBlockBytes / 2
        let loudSample = Int16(2000).littleEndian
        let loudBlock = Data(bytes: Array(repeating: loudSample, count: blockSamples), count: gate.expectedBlockBytes)
        let quietBlock = Data(count: gate.expectedBlockBytes)
        var unaligned = Data([0xAA])
        unaligned.append(loudBlock)
        #expect(DesktopEarlySpeechGate.isLoudPCM16(unaligned.dropFirst()))

        var sawStart = false
        for _ in 0..<4 {
            if gate.push(pcm16Block: loudBlock).contains(.started) { sawStart = true }
        }
        #expect(sawStart)

        // 6 quiet blocks (= pauseBlocks 13 - 7) trigger speculative early transcription
        var sawSpeculate = false
        for _ in 0..<6 {
            for ev in gate.push(pcm16Block: quietBlock) {
                if case .prepareAndSpeculate = ev { sawSpeculate = true }
            }
        }
        #expect(sawSpeculate)
        #expect(gate.hasPendingEarly)

        // Resuming speech discards early attempt immediately
        let resumeEvents = gate.push(pcm16Block: loudBlock)
        #expect(resumeEvents.contains(.discardEarlyTranscript))
        #expect(!gate.hasPendingEarly)

        // 13 quiet blocks submit the full utterance with a second speculative attempt
        var submitted = false
        for _ in 0..<13 {
            for ev in gate.push(pcm16Block: quietBlock) {
                if case .submit(let pcm, let hadEarly) = ev {
                    submitted = true
                    #expect(!pcm.isEmpty)
                    #expect(hadEarly)
                }
            }
        }
        #expect(submitted)
    }

    @Test func gatewayURLAndCredentialValidationEnforceSecurityBoundaries() throws {
        #expect(try DesktopGatewayURL.normalize("https://gateway.example.com/v1/chat/completions/") == "https://gateway.example.com/v1")
        #expect(try DesktopGatewayURL.normalize("http://127.0.0.1:1234/v1/") == "http://127.0.0.1:1234/v1")
        #expect(throws: DesktopGatewayURL.ValidationError.remoteHTTPDisallowed) {
            _ = try DesktopGatewayURL.normalize("http://gateway.example.com/v1")
        }
        #expect(throws: DesktopGatewayURL.ValidationError.repeatedChatCompletionsPath) {
            _ = try DesktopGatewayURL.normalize("https://gateway.example.com/chat/completions/chat/completions")
        }
        #expect(throws: DesktopGatewayURL.ValidationError.invalidFormat) {
            _ = try DesktopGatewayURL.normalize("https://user:pass@gateway.example.com/v1")
        }

        #expect(DesktopCredentialValidator.validateKey("vck_abc", for: .openRouter)?.contains("Vercel") == true)
        #expect(DesktopCredentialValidator.validateKey("sk-or-v1-abc", for: .openRouter) == nil)
        #expect(DesktopCredentialValidator.validateKey("AIzaSy123", for: .openAILive)?.contains("Gemini") == true)
        #expect(DesktopCredentialValidator.isLocalOllamaModel("qwen3-vl:2b-instruct"))
        #expect(!DesktopCredentialValidator.isLocalOllamaModel("qwen3-vl:cloud"))

        let packed = DesktopCredentialValidator.packCustomSecret(baseURL: "https://a.test/v1", key: "secret-1")
        #expect(DesktopCredentialValidator.unpackCustomSecret(packed, expectedBaseURL: "https://a.test/v1") == "secret-1")
        #expect(DesktopCredentialValidator.unpackCustomSecret(packed, expectedBaseURL: "https://b.test/v1") == nil)
    }

    @Test func barBoundsPreservesUserDragAnchorAndClampsWithinWorkArea() {
        var layout = DesktopBarBounds()
        let work = DesktopRect(x: 0, y: 25, width: 1440, height: 875)
        let first = layout.place(workArea: work, current: nil, height: 60, expanded: false)
        #expect(first.width == 380)
        #expect(first.x == 530)
        #expect(first.y == 41)

        // User drags bar near right edge; expanding clamps inside work area without drifting center
        let dragged = DesktopRect(x: 1040, y: 200, width: 380, height: 60)
        let expanded = layout.place(workArea: work, current: dragged, height: 140, expanded: true)
        #expect(expanded.width == 460)
        #expect(expanded.x + expanded.width <= work.x + work.width)
        #expect(expanded.y == 200)
    }
}
