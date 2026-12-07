import Foundation
import Testing
import ZeusCore
@testable import Zeus

@Suite("Kev settings isolation and engine naming")
struct KevSettingsTests {
    #if DEBUG
    @MainActor
    @Test func isolatedTestCenterBlocksAllKevWritesNetworkAndSidecarActions() async {
        let standard = UserDefaults.standard
        let enabledBefore = standard.object(forKey: KevConfig.Keys.enabled) as? Bool
        let endpointBefore = standard.string(forKey: KevConfig.Keys.endpoint)
        let modelBefore = standard.string(forKey: KevConfig.Keys.model)

        let center = IntelligenceCenter.isolatedSettingsTestCenter()
        #expect(!center.kevConfig.enabled)
        #expect(center.kevReadiness == .disabled)
        #expect(!center.kevAvailable)
        #expect(!center.hasKevKey)
        #expect(!center.kevManagedRunning)

        // Every Kev mutator and trigger must be a safe no-op in Test Mode.
        center.setKevEnabled(true)
        #expect(!center.kevConfig.enabled)
        #expect(!center.saveKevEndpoint("https://my-kev.modal.run"))
        center.setKevModel(.kev9B)
        #expect(center.kevConfig.model == .kev0_8B)
        #expect(!center.saveKevKey("synthetic-key"))
        #expect(!center.hasKevKey)
        center.refreshKevStatus(probeNetwork: true)
        center.probeKev()
        center.setUpKev()
        center.startKev()
        center.stopKev()

        let forcedKev = await center.decide("synthetic kev check", forceKev: true)
        #expect(forcedKev.decision == nil)
        #expect(center.kevReadiness == .disabled)

        #expect((standard.object(forKey: KevConfig.Keys.enabled) as? Bool) == enabledBefore)
        #expect(standard.string(forKey: KevConfig.Keys.endpoint) == endpointBefore)
        #expect(standard.string(forKey: KevConfig.Keys.model) == modelBefore)
    }
    #endif

    @Test func intelligenceCenterNamesKevAndFastPathThresholdAllowsCalibratedKev() {
        #expect(IntelligenceCenter.name(.kev) == "Kev")
        #expect(IntelligenceCenter.name(.rules) == "Rules")
        #expect(IntelligenceCenter.name(.jev) == "Jev")
        #expect(IntelligenceCenter.name(.ollama) == "Ollama")

        // Calibrated local Kev answers clear FastPath's 0.7 threshold, unlike uncalibrated 0.6 Ollama.
        let kevDecision = Decision(
            source: .kev,
            answers: ["intent": SystemOneAnswer(type: "choice", choice: "app.open", confidence: 0.92)]
        )
        let ollamaDecision = Decision(
            source: .ollama,
            answers: ["intent": SystemOneAnswer(type: "choice", choice: "app.open", confidence: 0.6)]
        )
        #expect(kevDecision.confidence >= 0.7)
        #expect(ollamaDecision.confidence < 0.7)
    }
}
