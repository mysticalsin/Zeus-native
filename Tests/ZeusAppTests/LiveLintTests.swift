import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// Source lint for Zeus Live: no shadows, and every button has the pointer cursor and a hover state.
@Suite("Live lint")
struct LiveLintTests {
    private static var packageRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    private static func swiftFiles(in relativeDirectory: String) throws -> [URL] {
        let directory = packageRoot.appendingPathComponent(relativeDirectory)
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        return names.filter { $0.hasSuffix(".swift") }.sorted().map { directory.appendingPathComponent($0) }
    }

    private static func source(_ relativePath: String) throws -> String {
        try String(contentsOf: packageRoot.appendingPathComponent(relativePath), encoding: .utf8)
    }

    /// Every file under `Z/Live` plus the overlay views the Live cursor lives in.
    private static func shadowFreeFiles() throws -> [(name: String, text: String)] {
        var files = try swiftFiles(in: "Sources/Zeus/Live")
        for name in ["BuddyOverlayView", "BuddyModel", "BuddyController"] {
            files.append(packageRoot.appendingPathComponent("Sources/Zeus/Overlay/\(name).swift"))
        }
        return try files.map { ($0.lastPathComponent, try String(contentsOf: $0, encoding: .utf8)) }
    }

    @Test func noShadowOrBlurGlowInLiveOrTheTouchedOverlayViews() throws {
        let banned = [".shadow(", "hasShadow = true", "NSShadow", ".blur(", "shadowRadius", "shadowOpacity"]
        for file in try Self.shadowFreeFiles() {
            for pattern in banned {
                #expect(!file.text.contains(pattern), "\(file.name) uses \(pattern)")
            }
        }
    }

    @Test func theNotchStripMountCarriesNoShadowEither() throws {
        let view = try Self.source("Sources/Zeus/Notch/NotchView.swift")
        let start = try #require(view.range(of: "if let live = model.live, live.isVisible"))
        let end = try #require(view.range(of: "} else if NotchHoverNotify.mountAlert", range: start.upperBound..<view.endIndex))
        #expect(!view[start.lowerBound..<end.upperBound].contains(".shadow("))
    }

    @Test func onlyTheLiveButtonBuildsAButton() throws {
        for file in try Self.swiftFiles(in: "Sources/Zeus/Live") where file.lastPathComponent != "LiveButton.swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(text.range(of: #"(?<![A-Za-z])Button\("#, options: .regularExpression) == nil, "\(file.lastPathComponent) builds a raw Button")
            #expect(!text.contains("NSButton"), "\(file.lastPathComponent) builds a raw NSButton")
        }
    }

    @Test func theLiveButtonHasThePointerCursorAndAHoverState() throws {
        let text = try Self.source("Sources/Zeus/Live/LiveButton.swift")
        #expect(text.contains("NSCursor.pointingHand.push()"))
        #expect(text.contains("NSCursor.pop()"))
        #expect(text.contains(".onHover"))
        #expect(text.contains("isHovering"))
        #expect(text.contains("strokeBorder(LiveRimStyle.outerLight.opacity(isHovering ? 1 : 0.55)"), "rim goes to full opacity on hover")
        #expect(text.contains("duration: 0.12"), "120 ms press")
    }

    @Test func everyLiveButtonCarriesAHelpLabel() throws {
        for file in try Self.swiftFiles(in: "Sources/Zeus/Live") where file.lastPathComponent != "LiveButton.swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            let uses = text.components(separatedBy: "LiveButton(").count - 1
            let labelled = text.components(separatedBy: "LiveButton(help:").count - 1
            #expect(uses == labelled, "\(file.lastPathComponent): a LiveButton without help text")
        }
    }

    @Test func noEmDashesInLiveSourcesOrCopy() throws {
        var files = try Self.swiftFiles(in: "Sources/Zeus/Live") + Self.swiftFiles(in: "Sources/ZeusCore/Live")
        files += try Self.swiftFiles(in: "Tests/ZeusCoreTests").filter { $0.lastPathComponent.hasPrefix("Live") || $0.lastPathComponent.hasPrefix("AnswerCard") }
        files += try Self.swiftFiles(in: "Tests/ZeusAppTests").filter { $0.lastPathComponent.hasPrefix("Live") }
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(!text.contains("\u{2014}"), "\(file.lastPathComponent) has an em dash")
        }
    }

    // MARK: Review findings

    @Test func everyLiveSessionMessageIsMeteredAtItsOneSendFunction() throws {
        for name in ["GeminiLiveSession", "OpenAILiveSession"] {
            let text = try Self.source("Sources/Zeus/Voice/\(name).swift")
            #expect(text.components(separatedBy: "activeSocket.send(").count - 1 == 1, "\(name): one place a message leaves for the network")
            #expect(text.components(separatedBy: "LiveTransportMeter.shared.add(kind").count - 1 == 1, "\(name): metered once, in that function")
            for old in ["LiveTransportMeter.shared.addAudio", "LiveTransportMeter.shared.addFrame", "LiveTransportMeter.shared.addText"] {
                #expect(!text.contains(old), "\(name) meters at a call site (\(old)) and so misses other sends")
            }
            let meter = try #require(text.range(of: "LiveTransportMeter.shared.add(kind"))
            let send = try #require(text.range(of: "activeSocket.send("))
            #expect(meter.lowerBound < send.lowerBound, "\(name): counted before it is sent")
            #expect(text.contains("private func sendText(") && text.contains("kind: LiveTransportMeter.Kind"))
        }
    }

    @Test func toolResponsesAndToolOutputsThatCarryAScreenshotCountAsFrames() throws {
        let gemini = try Self.source("Sources/Zeus/Voice/GeminiLiveSession.swift")
        #expect(gemini.contains("kind: (inlineJPEG?.isEmpty ?? true) ? .text : .frame"))
        let openAI = try Self.source("Sources/Zeus/Voice/OpenAILiveSession.swift")
        #expect(openAI.contains("let kind: LiveTransportMeter.Kind = (jpeg?.isEmpty ?? true) ? .text : .frame"))
    }

    @Test func bothVoiceControllersKeepTheScreenShareOffWhenLiveStreamIsOff() throws {
        for name in ["GeminiLiveSession", "OpenAILiveSession"] {
            let text = try Self.source("Sources/Zeus/Voice/\(name).swift")
            #expect(text.contains("streamsScreen: Bool = true"), "\(name): start takes the flag")
            #expect(text.contains("streamsScreenFrames = streamsScreen"), "\(name): start stores it")
            #expect(text.contains("guard streamsScreenFrames else { return }"), "\(name): the share loop honours it")
        }
        let hub = try Self.source("Sources/Zeus/Live/LiveVoiceTransport.swift")
        #expect(hub.contains("streamsScreen: streamsScreen"), "the transport forwards the flag to both backends")
    }

    @Test func theAnswerCardNeverReachesForATestingSeamAndPlacesThroughTheAvoidList() throws {
        for file in try Self.swiftFiles(in: "Sources/Zeus/Live") {
            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(!text.contains("ForTesting"), "\(file.lastPathComponent) uses a testing seam in production")
        }
        let card = try Self.source("Sources/Zeus/Live/LiveAnswerCardPanel.swift")
        #expect(card.contains("AnswerCardPlacement.placed(remembered:"), "a remembered place still passes through the avoid list")
        #expect(card.contains("let chrome = style.chromeColor"), "the hint and buttons use the guaranteed-contrast colour")
    }

    @Test func aLiveButtonPopsItsCursorWhenItDisappearsHovered() throws {
        let text = try Self.source("Sources/Zeus/Live/LiveButton.swift")
        #expect(text.contains(".onDisappear { setCursor(pushed: false) }"))
        #expect(text.contains("guard pushed != pushedCursor else { return }"), "popped exactly once, never twice")
    }

    @Test func theSettingsCardOffersNothingItDoesNotWire() throws {
        let text = try Self.source("Sources/Zeus/Live/GSZeusLiveCard.swift")
        #expect(text.components(separatedBy: "oming soon").count - 1 >= 2, "review and speculation are marked coming soon")
        #expect(!text.contains("binding(\\.speculation)") && !text.contains("LiveReviewMode.allCases"))
        #expect(text.contains("shortcutSummary"), "the card shows the key that was actually registered")
        #expect(!text.contains("shortcutTitle"))
        #expect(text.contains("binding(\\.wakeStartsLive)") && text.contains("binding(\\.notchClickStartsLive)"))
    }

    // MARK: Re-review

    @Test func neitherToolPathSendsAScreenshotWhenLiveStreamIsOff() throws {
        for name in ["GeminiLiveSession", "OpenAILiveSession"] {
            let text = try Self.source("Sources/Zeus/Voice/\(name).swift")
            #expect(text.contains("LiveToolImagePolicy.image(result.freshJPEG, streamsScreen: "), "\(name) must filter the tool screenshot")
            #expect(!text.contains("inlineJPEG: result.freshJPEG"), "\(name) passes the raw screenshot to the tool response")
            #expect(!text.contains("jpeg: result.freshJPEG"), "\(name) passes the raw screenshot to the tool output")
        }
    }

    @Test func noToolOutputIsBuiltWithAnImageWhenTheFilterSaysNone() {
        let jpeg = Data(repeating: 0xAB, count: 64)
        let none = LiveToolImagePolicy.image(jpeg, streamsScreen: false)
        let gemini = GeminiLiveProtocol.toolResponseJSON(id: "c1", name: "desktop", output: "Done", inlineJPEG: none)
        #expect(!gemini.contains("inlineData") && !gemini.contains(jpeg.base64EncodedString()))
        let openAI = OpenAILiveProtocol.toolOutputWithImageEvents(callID: "c1", output: "Done", jpeg: none, label: "updated screen", itemID: "i1")
        #expect(openAI.count == 2, "the output and the response request only: \(openAI.count) events")
        #expect(openAI.allSatisfy { !$0.contains("image") && !$0.contains(jpeg.base64EncodedString()) })
    }

    @Test func theTalkKeyIsSwallowedOnlyWhileTheMicrophoneIsOpen() throws {
        let delegate = try Self.source("Sources/Zeus/App/AppDelegate.swift")
        #expect(delegate.contains("LiveSessionHub.shared.controller.microphoneOpen"))
        #expect(!delegate.contains("if LiveSessionHub.shared.controller.isActive { return false }"),
                "a text-mode session has no microphone, so it must not eat the talk key")
    }

    @Test func theHubTakesTheTalkChordWithoutItselfAmongTheHolders() throws {
        let hub = try Self.source("Sources/Zeus/Live/LiveSessionHub.swift")
        #expect(hub.contains("excludingLive: true"), "the chord Live must stay off is computed without Live among the holders")
    }
}
