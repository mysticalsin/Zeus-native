import CoreGraphics
import Foundation
import Testing
@testable import ZeusCore

@Suite struct TalkSightPolicyTests {
    private static let shots = [
        ScreenShot(jpegData: Data([1]), label: "screen 1 of 2", pixelWidth: 1280, pixelHeight: 800,
                   displayFrame: CGRect(x: 0, y: 0, width: 1440, height: 900)),
        ScreenShot(jpegData: Data([2]), label: "screen 2 of 2", pixelWidth: 1000, pixelHeight: 600,
                   displayFrame: CGRect(x: -1920, y: 0, width: 1920, height: 1080)),
    ]

    private func plan(see: Bool = true, draw: Bool = false, restricted: Bool = false, page: Bool = false,
                      textEnough: Bool = false, shots: [ScreenShot] = TalkSightPolicyTests.shots) -> TalkSightPolicy.Plan {
        TalkSightPolicy.plan(seeScreen: see, drawConsent: draw, restricted: restricted, pageRoute: page,
                             textAnswersIt: textEnough, captured: shots)
    }

    @Test func seeingTheScreenSendsEveryDisplayToTheImageProviderWithoutDrawing() {
        let p = plan(see: true, draw: false)
        #expect(p.keptCount == 2)
        #expect(p.requestLabels == ["screen 1 of 2", "screen 2 of 2"])
        #expect(p.sendsImages)
        #expect(!p.drawing)
    }

    @Test func seeingTheScreenOffAndDrawingOffKeepsTheOldTextRoute() {
        let p = plan(see: false, draw: false)
        #expect(p.requestLabels.isEmpty, "no image is attached when seeing and drawing are both off")
        #expect(p.keptCount == 2, "POINT screenN and drive still keep every capture")
        #expect(!p.sendsImages)
        #expect(!p.drawing)
    }

    @Test func seeingTheScreenKeepsPixelsEvenWhenWindowTextAlreadyAnswers() {
        #expect(plan(see: true, textEnough: true).keptCount == 2)
        #expect(plan(see: true, textEnough: true).sendsImages)
        #expect(plan(see: false, textEnough: true).keptCount == 0)
    }

    @Test func drawingStillCutsTheRequestToTheCursorDisplayWhetherOrNotTheScreenIsSeen() {
        for see in [true, false] {
            let p = plan(see: see, draw: true)
            #expect(p.drawing, "see \(see)")
            #expect(p.sendsImages, "see \(see)")
            #expect(p.requestLabels == ["screen 1 of 2"], "see \(see)")
            #expect(p.keptCount == 2, "POINT screenN and drive keep every capture")
        }
    }

    @Test func drawingWithoutSeeingTheScreenNeverDrawsOnNothing() {
        let p = plan(see: false, draw: true, shots: [])
        #expect(!p.drawing && !p.sendsImages && p.requestLabels.isEmpty)
    }

    @Test func restrictedAndPageRouteTurnsStayImageFreeEvenWhenSeeingIsOn() {
        for p in [plan(see: true, draw: true, restricted: true), plan(see: true, draw: true, page: true)] {
            #expect(p.keptCount == 0)
            #expect(p.requestLabels.isEmpty)
            #expect(!p.sendsImages && !p.drawing)
        }
    }

    @Test func noCapturesMeansNoImageRouteEvenWhenSeeingIsOn() {
        let p = plan(see: true, shots: [])
        #expect(!p.sendsImages && p.keptCount == 0)
    }

    @Test func sightedEnginesIncludeClaudeAnthropicAPIAndOpenAIWhileBlindCLIsStayExcluded() {
        #expect(TalkDrawPolicy.accepts(winner: "claude"))
        #expect(TalkDrawPolicy.accepts(winner: "anthropic-api"))
        #expect(TalkDrawPolicy.accepts(winner: "openai"))
        #expect(!TalkDrawPolicy.accepts(winner: "codex"))
        #expect(!TalkDrawPolicy.accepts(winner: "ollama"))
    }

    @Test func seeScreenDefaultsOnAndIsSeparateFromDrawOnScreen() {
        let name = NSTemporaryDirectory() + "talk.seeScreen.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(FeatureSettings.talkSeeScreen(defaults: defaults))
        #expect(!FeatureSettings.talkDrawOnScreen(defaults: defaults))
        defaults.set("false", forKey: FeatureSettings.key("talk.seeScreen"))
        #expect(!FeatureSettings.talkSeeScreen(defaults: defaults))
        defaults.set("true", forKey: FeatureSettings.key("talk.drawOnScreen"))
        #expect(FeatureSettings.talkDrawOnScreen(defaults: defaults))
        #expect(!FeatureSettings.talkSeeScreen(defaults: defaults))
    }
}

@Suite struct ScreenSightNoteTests {
    @Test func attachedScreensAreListedAndNeverCalledOff() {
        let text = ScreenSightNote.line(labels: ["screen 1 of 2", "screen 2 of 2"], reason: nil)
        #expect(text.contains("Screenshots attached"))
        #expect(text.contains("- screen 1 of 2") && text.contains("- screen 2 of 2"))
        #expect(!text.lowercased().contains("permission"))
        #expect(!text.contains("No screenshots"))
    }

    @Test func permissionOffTellsTheModelItCannotSeeAndWhy() {
        let text = ScreenSightNote.line(labels: [], reason: .permissionOff)
        #expect(text.contains("No screenshots"))
        #expect(text.contains("Screen Recording permission is off"))
        #expect(text.contains("cannot see the screen"))
        #expect(text.contains("[POINT:none]"))
    }

    @Test func notCapturedThisTurnDoesNotBlameThePermission() {
        for reason in [ScreenSightReason.notCaptured, nil] {
            let text = ScreenSightNote.line(labels: [], reason: reason)
            #expect(text.contains("No screenshots"), "\(String(describing: reason))")
            #expect(text.contains("cannot see the screen"), "\(String(describing: reason))")
            #expect(!text.lowercased().contains("permission"), "\(String(describing: reason))")
        }
    }

    @Test func theScreenReasonSurvivesACopyOfTheRequest() {
        let request = BrainRequest(transcript: "x", systemPrompt: "s", screenReason: .permissionOff)
        #expect(request.screenReason == .permissionOff)
        #expect(request.with(deep: true, firstTextBudget: 8).screenReason == .permissionOff)
        #expect(BrainRequest(transcript: "x", systemPrompt: "s").screenReason == nil)
    }
}

@Suite struct TalkSightRoutingPolicyTests {
    private let shot = ScreenShot(jpegData: Data([1]), label: "screen 1 of 1", pixelWidth: 10, pixelHeight: 10, displayFrame: .zero)

    @Test func aTurnWithScreenshotsRacesOnlySightedEnginesAndHoldsTextEnginesBack() {
        let groups = TalkSightPolicy.raceGroups(ids: ["anthropic-api", "openai", "claude", "codex", "ollama"], carriesImages: true)
        #expect(groups.primary == ["anthropic-api", "openai", "claude"])
        #expect(groups.fallback == ["codex", "ollama"])
    }

    @Test func aTurnWithoutScreenshotsRacesEveryEngineTogether() {
        let groups = TalkSightPolicy.raceGroups(ids: ["anthropic-api", "claude", "codex"], carriesImages: false)
        #expect(groups.primary == ["anthropic-api", "claude", "codex"] && groups.fallback.isEmpty)
    }

    @Test func ifNoRacerCanSeeEveryoneRacesEvenWithScreenshots() {
        let groups = TalkSightPolicy.raceGroups(ids: ["ollama", "codex"], carriesImages: true)
        #expect(groups.primary == ["ollama", "codex"] && groups.fallback.isEmpty)
    }

    @Test func theDeepFollowUpIsDroppedOnAScreenshotTurnUnlessItSeesTheScreen() {
        #expect(TalkSightPolicy.keepsDeepTier(deepID: "codex", carriesImages: false))
        #expect(!TalkSightPolicy.keepsDeepTier(deepID: "codex", carriesImages: true))
        #expect(TalkSightPolicy.keepsDeepTier(deepID: "anthropic-api", carriesImages: true))
        #expect(TalkSightPolicy.keepsDeepTier(deepID: "openai", carriesImages: true))
        #expect(TalkSightPolicy.keepsDeepTier(deepID: "claude", carriesImages: true))
        #expect(!TalkSightPolicy.keepsDeepTier(deepID: nil, carriesImages: false))
    }

    @Test func aLaunchWithoutNoSessionPersistenceSendsNoScreenshotsAndSaysSo() {
        let request = BrainRequest(transcript: "x", screenshots: [shot], systemPrompt: "s", firstTextBudget: 8, carriesDrawImage: true)
        let sent = TalkSightPolicy.launchRequest(request, voice: true, supportsNoSessionPersistence: false)
        #expect(sent.screenshots.isEmpty && !sent.carriesDrawImage)
        #expect(sent.screenReason == .imagesBlocked)
        #expect(ScreenSightNote.line(labels: [], reason: sent.screenReason).contains("cannot see the screen"))
    }

    @Test func aSpokenLaunchThatKeepsNoSessionKeepsItsScreenshots() {
        let request = BrainRequest(transcript: "x", screenshots: [shot], systemPrompt: "s", firstTextBudget: 8, carriesDrawImage: true)
        let sent = TalkSightPolicy.launchRequest(request, voice: true, supportsNoSessionPersistence: true)
        #expect(sent.screenshots.count == 1 && sent.carriesDrawImage && sent.screenReason == nil)
    }

    @Test func aNonSpokenLaunchKeepsScreenshotsOnlyWhenNoSessionPersistenceIsSupported() {
        let request = BrainRequest(transcript: "x", screenshots: [shot], systemPrompt: "s")
        let privateSent = TalkSightPolicy.launchRequest(request, voice: false, supportsNoSessionPersistence: true)
        #expect(privateSent.screenshots.count == 1 && privateSent.screenReason == nil)
        let blocked = TalkSightPolicy.launchRequest(request, voice: false, supportsNoSessionPersistence: false)
        #expect(blocked.screenshots.isEmpty && blocked.screenReason == .imagesBlocked)
        let none = BrainRequest(transcript: "x", systemPrompt: "s")
        #expect(TalkSightPolicy.launchRequest(none, voice: false, supportsNoSessionPersistence: false).screenReason == nil)
    }

    @Test func turnedOffAndBlockedImagesSayWhyWithoutBlamingThePermission() {
        for reason in [ScreenSightReason.turnedOff, .imagesBlocked] {
            let text = ScreenSightNote.line(labels: [], reason: reason)
            #expect(text.contains("No screenshots") && text.contains("cannot see the screen"), "\(reason)")
            #expect(!text.lowercased().contains("permission"), "\(reason)")
        }
    }

    @Test func aCopyCanChangeTheReasonAndDropTheImageFlag() {
        let request = BrainRequest(transcript: "x", systemPrompt: "s", carriesDrawImage: true, screenReason: .permissionOff)
        let copy = request.with(screenReason: .turnedOff, carriesDrawImage: false)
        #expect(copy.screenReason == .turnedOff && !copy.carriesDrawImage)
        #expect(request.with(deep: true).carriesDrawImage && request.with(deep: true).screenReason == .permissionOff)
    }
}

@Suite struct TextOnlyEngineSightTests {
    private let shot = ScreenShot(jpegData: Data([1]), label: "screen 1 of 1", pixelWidth: 10, pixelHeight: 10, displayFrame: .zero)

    @Test func aTextOnlyEngineIsToldItCannotSeeEvenWhenScreenshotsRideTheRequest() {
        let request = BrainRequest(transcript: "what is this", screenshots: [shot], systemPrompt: "SYS")
        let prompt = ScreenSightNote.textOnlySystemPrompt(for: request)
        #expect(prompt.hasPrefix("SYS"))
        #expect(prompt.contains("you cannot see the screen"))
        #expect(!prompt.contains("Screenshots attached"))
    }

    @Test func aSpokenTurnWithNoCaptureIsToldTheSameToATextOnlyEngine() {
        let spoken = BrainRequest(transcript: "hi", systemPrompt: "SYS", firstTextBudget: 8)
        #expect(ScreenSightNote.textOnlySystemPrompt(for: spoken).contains("you cannot see the screen"))
        let blocked = BrainRequest(transcript: "hi", systemPrompt: "SYS", screenReason: .permissionOff)
        #expect(ScreenSightNote.textOnlySystemPrompt(for: blocked).contains("you cannot see the screen"))
    }

    @Test func aPlainChatRequestKeepsItsSystemPromptAsWritten() {
        let chat = BrainRequest(transcript: "hi", systemPrompt: "SYS")
        #expect(ScreenSightNote.textOnlySystemPrompt(for: chat) == "SYS")
    }
}

@Suite struct ScreenSightNoticeTests {
    @Test func theFirstTurnWithoutPermissionGetsOnePlainNotice() {
        var notice = ScreenSightNotice()
        let text = notice.take(permissionGranted: false)
        #expect(text == ScreenSightNotice.message)
        #expect(text?.contains("can't see your screen") == true)
        #expect(text?.contains("Screen Recording") == true)
        #expect(text?.contains("System Settings") == true)
        #expect(text?.contains("Privacy") == true)
        #expect(text?.contains("\u{2014}") == false && text?.contains("\u{2013}") == false)
    }

    @Test func laterTurnsWithoutPermissionStayQuietForTheRestOfTheLaunch() {
        var notice = ScreenSightNotice()
        _ = notice.take(permissionGranted: false)
        for _ in 0..<5 { #expect(notice.take(permissionGranted: false) == nil) }
    }

    @Test func grantedTurnsNeverGetANoticeAndDoNotUseItUp() {
        var notice = ScreenSightNotice()
        #expect(notice.take(permissionGranted: true) == nil)
        #expect(notice.take(permissionGranted: true) == nil)
        #expect(notice.take(permissionGranted: false) == ScreenSightNotice.message)
        #expect(notice.take(permissionGranted: false) == nil)
    }

    @Test func aFreshLaunchGetsItsOwnNotice() {
        var first = ScreenSightNotice(), second = ScreenSightNotice()
        #expect(first.take(permissionGranted: false) != nil)
        #expect(second.take(permissionGranted: false) != nil)
    }
}

@Suite struct MultimodalVisionWireTests {
    @Test func claudeLaunchFlagDetectionSeparatesNoSessionPersistenceAndToolsFlag() {
        let modernHelp = "Usage: claude [options]\n  --strict-mcp-config\n  --no-session-persistence\n  --tools <tools>"
        #expect(ClaudeLaunch.supportsStrictMCP(modernHelp))
        #expect(ClaudeLaunch.supportsNoSessionPersistence(modernHelp))
        #expect(ClaudeLaunch.supportsToolsFlag(modernHelp))

        let olderHelp = "Usage: claude -p --strict-mcp-config"
        #expect(ClaudeLaunch.supportsStrictMCP(olderHelp))
        #expect(!ClaudeLaunch.supportsNoSessionPersistence(olderHelp))
        #expect(!ClaudeLaunch.supportsToolsFlag(olderHelp))
    }

    @Test func drawAllowedPermitsDirectSightedAPIsWithoutLocalClaudeFlags() {
        let shot = ScreenShot(jpegData: Data([1]), label: "screen 1 of 1", pixelWidth: 1280, pixelHeight: 800, displayFrame: .zero)
        let drawRequest = BrainRequest(
            transcript: "where is Export",
            screenshots: [shot],
            systemPrompt: "SYS",
            firstTextBudget: 8,
            carriesDrawImage: true
        )
        let noDrawRequest = BrainRequest(
            transcript: "where is Export",
            screenshots: [shot],
            systemPrompt: "SYS",
            firstTextBudget: 8,
            carriesDrawImage: false
        )
        #expect(TalkSightPolicy.drawAllowed(winner: "anthropic-api", request: drawRequest, supportsNoSessionPersistence: false))
        #expect(TalkSightPolicy.drawAllowed(winner: "openai", request: drawRequest, supportsNoSessionPersistence: false))
        #expect(!TalkSightPolicy.drawAllowed(winner: "claude", request: drawRequest, supportsNoSessionPersistence: false))
        #expect(TalkSightPolicy.drawAllowed(winner: "claude", request: drawRequest, supportsNoSessionPersistence: true))
        #expect(!TalkSightPolicy.drawAllowed(winner: "codex", request: drawRequest, supportsNoSessionPersistence: true))
        #expect(!TalkSightPolicy.drawAllowed(winner: "anthropic-api", request: noDrawRequest, supportsNoSessionPersistence: true))
    }

    @Test func anthropicVoiceBodyEncodesMultimodalImageBlocksAndTextFallback() throws {
        let plain = AnthropicVoiceBody.userContent(text: "hello", screenshots: [])
        #expect(plain as? String == "hello")

        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0])
        let shot = ScreenShot(jpegData: jpeg, label: "screen 1 of 1", pixelWidth: 1920, pixelHeight: 1080, displayFrame: .zero)
        let blocks = try #require(AnthropicVoiceBody.userContent(text: "what is this", screenshots: [shot]) as? [[String: Any]])
        #expect(blocks.count == 2)
        #expect(blocks[0]["type"] as? String == "text")
        #expect(blocks[0]["text"] as? String == "what is this")
        #expect(blocks[1]["type"] as? String == "image")
        let source = try #require(blocks[1]["source"] as? [String: Any])
        #expect(source["type"] as? String == "base64")
        #expect(source["media_type"] as? String == "image/jpeg")
        #expect(source["data"] as? String == jpeg.base64EncodedString())

        let body = AnthropicVoiceBody.make(
            model: "claude-haiku-4-5",
            system: "SYS",
            contentMessages: [["role": "user", "content": blocks]],
            maxTokens: 512,
            lean: true
        )
        #expect(JSONSerialization.isValidJSONObject(body))
    }

    @Test func openAICompatEncodesHistoryAndHighDetailImageBlocks() throws {
        let plain = OpenAICompat.userContent(text: "hello", jpegImages: [])
        #expect(plain as? String == "hello")

        let jpeg = Data([0xFF, 0xD8, 0xAA, 0xBB])
        let messages = OpenAICompat.messages(
            system: "SYS",
            history: [(user: "prev q", assistant: "prev a")],
            userText: "what is on screen",
            jpegImages: [jpeg]
        )
        #expect(messages.count == 4)
        #expect(messages[0]["role"] as? String == "system")
        #expect(messages[1]["role"] as? String == "user")
        #expect(messages[2]["role"] as? String == "assistant")
        let blocks = try #require(messages[3]["content"] as? [[String: Any]])
        #expect(blocks.count == 2)
        #expect(blocks[0]["type"] as? String == "text")
        #expect(blocks[1]["type"] as? String == "image_url")
        let imageURL = try #require(blocks[1]["image_url"] as? [String: Any])
        #expect(imageURL["detail"] as? String == "high")
        #expect(imageURL["url"] as? String == "data:image/jpeg;base64,\(jpeg.base64EncodedString())")

        let body = OpenAICompat.body(model: "gpt-4o", messages: messages, keepAlive: nil, maxTokens: 512)
        #expect(JSONSerialization.isValidJSONObject(body))
    }
}
