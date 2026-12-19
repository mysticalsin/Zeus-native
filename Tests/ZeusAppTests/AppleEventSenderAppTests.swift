import Foundation
import Testing
import ZeusCore
@testable import Zeus

@MainActor
@Suite("Apple Event sender")
struct AppleEventSenderAppTests {
    let request = AppleEventRequest(bundleID: "com.apple.Notes", verb: "create_note", parameters: ["name": "Hi", "body": "Body"])

    @Test func aGrantedTargetReceivesTheTypedEventInTheSyntheticSink() async {
        let desk = SyntheticDesktop()
        let transport = SyntheticAppleEventTransport(desk: desk)
        let sender = AppleEventSender(permission: FakeAutomationPermission(fallback: .granted), transport: transport)
        let outcome = await sender.send(request)
        #expect(outcome == .sent)
        #expect(desk.sentAppleEvents == [.init(bundleID: "com.apple.Notes", eventClass: "core", eventID: "crel", parameters: ["name": "Hi", "body": "Body"])])
    }

    @Test(arguments: [AutomationPermissionStatus.notDetermined, .denied])
    func aTargetWithoutAutomationPermissionIsReportedAndNothingIsSent(_ status: AutomationPermissionStatus) async {
        let desk = SyntheticDesktop()
        let transport = SyntheticAppleEventTransport(desk: desk)
        let permission = FakeAutomationPermission(fallback: status)
        let sender = AppleEventSender(permission: permission, transport: transport)
        let outcome = await sender.send(request)
        #expect(outcome == .needsAutomationPermission(bundleID: "com.apple.Notes"))
        #expect(transport.sendCount == 0)
        #expect(desk.sentAppleEvents.isEmpty)
        #expect(permission.questions == ["com.apple.Notes"], "the only call made is a status read")
    }

    @Test func aTargetThatIsNotRunningIsReportedAndNotLaunchedByTheEvent() async {
        let desk = SyntheticDesktop()
        let transport = SyntheticAppleEventTransport(desk: desk)
        let sender = AppleEventSender(permission: FakeAutomationPermission(fallback: .targetNotRunning), transport: transport)
        #expect(await sender.send(request) == .targetNotRunning(bundleID: "com.apple.Notes"))
        #expect(transport.sendCount == 0)
    }

    @Test func anInvalidRequestIsRejectedBeforeAnyPermissionQuestion() async {
        let desk = SyntheticDesktop()
        let permission = FakeAutomationPermission(fallback: .granted)
        let sender = AppleEventSender(permission: permission, transport: SyntheticAppleEventTransport(desk: desk))
        let outcome = await sender.send(AppleEventRequest(bundleID: "com.apple.Notes", verb: "do_shell_script", parameters: [:]))
        guard case .rejected = outcome else { Issue.record("expected rejected, got \(outcome)"); return }
        #expect(permission.questions.isEmpty)
        #expect(desk.sentAppleEvents.isEmpty)
    }

    @Test func aTransportErrorBecomesAFailedOutcomeWithTheCode() async {
        let desk = SyntheticDesktop()
        let transport = SyntheticAppleEventTransport(desk: desk)
        transport.failure = -1712
        let sender = AppleEventSender(permission: FakeAutomationPermission(fallback: .granted), transport: transport)
        #expect(await sender.send(request) == .failed(code: -1712))
    }

    @Test func theSystemPermissionMapsOSStatusCodesWithoutEverAsking() {
        #expect(SystemAutomationPermission.status(forOSStatus: 0) == .granted)
        #expect(SystemAutomationPermission.status(forOSStatus: -1743) == .denied)
        #expect(SystemAutomationPermission.status(forOSStatus: -1744) == .notDetermined)
        #expect(SystemAutomationPermission.status(forOSStatus: -600) == .targetNotRunning)
        #expect(SystemAutomationPermission.status(forOSStatus: -50) == .denied, "an unknown answer is never treated as granted")
    }

    // MARK: No consent-prompt path is reachable

    private static let affordanceSources: [URL] = {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let directories = ["Sources/Zeus/Affordance", "Sources/ZeusCore/Affordance"].map { root.appendingPathComponent($0) }
        return directories.flatMap { directory -> [URL] in
            (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        }.filter { $0.pathExtension == "swift" }
    }()

    @Test func theAffordanceSourcesAreFoundSoTheLintBelowIsNotVacuous() {
        #expect(Self.affordanceSources.count >= 8)
    }

    @Test func everyAutomationPermissionCallInTheSourcesPassesAskUserIfNeededFalse() throws {
        var callsSeen = 0
        for url in Self.affordanceSources {
            let text = try String(contentsOf: url, encoding: .utf8)
            var searchRange = text.startIndex..<text.endIndex
            while let found = text.range(of: "AEDeterminePermissionToAutomateTarget(", range: searchRange) {
                callsSeen += 1
                let tail = text[found.upperBound...]
                let call = tail.prefix { $0 != ")" } // arguments never nest parentheses
                #expect(call.replacingOccurrences(of: " ", with: "").hasSuffix(",false"), "\(url.lastPathComponent): \(call)")
                searchRange = found.upperBound..<text.endIndex
            }
        }
        #expect(callsSeen >= 1)
    }

    @Test func noAffordanceSourceMentionsAskingTheUserForAutomationConsent() throws {
        for url in Self.affordanceSources where url.lastPathComponent != "AppleEventSender.swift" {
            let text = try String(contentsOf: url, encoding: .utf8)
            #expect(!text.contains("AEDeterminePermissionToAutomateTarget"), "\(url.lastPathComponent)")
        }
        for url in Self.affordanceSources {
            let text = try String(contentsOf: url, encoding: .utf8)
            #expect(!text.lowercased().contains("askuserifneeded: true"), "\(url.lastPathComponent)")
        }
    }
}
