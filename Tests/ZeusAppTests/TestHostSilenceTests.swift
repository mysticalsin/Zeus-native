import Foundation
import Testing
@testable import Zeus

/// A test run must never be heard: the app's sound outputs start muted in a test host.
@MainActor
@Suite("Test host silence")
struct TestHostSilenceTests {
    /// What makes a source file able to make a sound.
    private static let outputs = ["AVAudioPlayer(", "AVAudioPlayerNode(", "NSSound(", "NSSound.beep",
                                  "AVSpeechSynthesizer(", "AVPlayer(", "AVQueuePlayer(", "AudioServicesPlay"]

    /// Never heard at all: VoiceSample renders speech into a file, and the onboarding film is always muted.
    private static let alwaysSilent: Set<String> = ["VoiceSample.swift", "OnboardingVisuals.swift"]

    private static func swiftFiles(_ folder: String) throws -> [URL] {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent(folder)
        let found = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
        return try #require(found.isEmpty ? nil : found).filter { $0.pathExtension == "swift" }
    }

    @Test func aTestHostStartsMuted() {
        #expect(ZeusSound.isMutedForTesting)
    }

    @Test func everySourceFileThatCanMakeASoundAsksTheOneRule() throws {
        var silentRuleMissing: [String] = []
        for file in try Self.swiftFiles("Sources/Zeus") {
            let text = try String(contentsOf: file, encoding: .utf8)
            guard Self.outputs.contains(where: text.contains), !Self.alwaysSilent.contains(file.lastPathComponent) else { continue }
            if !text.contains("ZeusSound.isMutedForTesting") && !text.contains("ZeusSound.audible(") {
                silentRuleMissing.append(file.lastPathComponent)
            }
        }
        #expect(silentRuleMissing.sorted() == [])
    }

    @Test func noTestTurnsTheSoundBackOn() throws {
        let unmute = "isMutedForTesting" + " = false"
        for file in try Self.swiftFiles("Tests") {
            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(!text.contains(unmute), "\(file.lastPathComponent)")
        }
    }
}
