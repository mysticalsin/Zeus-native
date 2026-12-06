import Foundation
import Testing
@testable import ZeusCore

@Suite("Biometric unlock")
struct BiometricUnlockTests {
    private let at = "2026-12-06T15:09:00Z"

    private func enabled() -> BiometricUnlock.State {
        BiometricUnlock.reduce(BiometricUnlock.State(), .setEnabled(true)).state
    }

    @Test func macOSHasNoFaceIDAndZeusCannotUnlockTheLoginScreen() {
        let presentation = BiometricUnlock.State().presentation(reduceMotion: false)
        #expect(presentation.headline == "macOS has no Face ID.")
        #expect(presentation.body == "Zeus cannot unlock the login screen. Touch ID or your Apple Watch can approve a Zeus action. Your password stays with macOS.")
        #expect(presentation.camera == "Camera presence can lock Zeus when you step away. It does not unlock anything, and it stays off until you turn it on.")
        #expect(presentation.introductionAccessibility.contains("macOS has no Face ID."))
        #expect(presentation.introductionAccessibility.contains("cannot unlock the login screen"))
        #expect(presentation.primaryTitle == "Use Touch ID")
        #expect(presentation.cancelTitle == "Cancel")
        #expect(BiometricUnlock.Copy.systemReason == "Approve this Zeus action")
        #expect(BiometricUnlock.settingID == "biometric.approvals")
        #expect(BiometricUnlock.measuredFaceThreshold == nil)
        #expect(!presentation.primaryEnabled)
        #expect(presentation.symbol == "touchid")
        #expect(presentation.status == "Off")
        #expect(presentation.statusAccessibility == "Unlock approvals status: Off")
    }

    @Test func genuineAndImpostorVectorsAreOrderedByDistance() {
        let owner: [Float] = [1, 0, 0]
        let genuine: [Float] = [0.99, 0.01, 0]
        let impostor: [Float] = [0, 1, 0]
        let near = FaceOrder.cosineDistance(owner, genuine)
        let far = FaceOrder.cosineDistance(owner, impostor)
        #expect(near < far)
        #expect(near.isFinite)
        #expect(FaceOrder.cosineDistance([], [1]) == .infinity)
        #expect(FaceOrder.cosineDistance([1], [1, 0]) == .infinity)
        #expect(FaceOrder.decide(genuineDistance: near, impostorDistance: far,
                                 measuredThreshold: nil, replay: false, virtualCamera: false) == .refuse)
        #expect(BiometricUnlock.measuredFaceThreshold == nil)
        let between = near + (far - near) / 2
        #expect(FaceOrder.decide(genuineDistance: near, impostorDistance: far,
                                 measuredThreshold: between, replay: false, virtualCamera: false) == .accept)
        #expect(FaceOrder.decide(genuineDistance: far, impostorDistance: near,
                                 measuredThreshold: between, replay: false, virtualCamera: false) == .refuse)
        #expect(FaceOrder.decide(genuineDistance: near, impostorDistance: near,
                                 measuredThreshold: 1, replay: false, virtualCamera: false) == .refuse)
        #expect(FaceOrder.decide(genuineDistance: near, impostorDistance: far,
                                 measuredThreshold: 2, replay: false, virtualCamera: false) == .refuse)
    }

    @Test func photoReplayAndVirtualCameraAreRejected() {
        let accepted = FaceOrder.decide(genuineDistance: 0, impostorDistance: 1,
                                        measuredThreshold: 0.2, replay: false, virtualCamera: false)
        #expect(accepted == .accept)
        #expect(FaceOrder.decide(genuineDistance: 0, impostorDistance: 1,
                                 measuredThreshold: 0.2, replay: true, virtualCamera: false) == .refuse)
        #expect(FaceOrder.decide(genuineDistance: 0, impostorDistance: 1,
                                 measuredThreshold: 0.2, replay: false, virtualCamera: true) == .refuse)
        var state = enabled()
        state = BiometricUnlock.reduce(state, .faceReading(genuineDistance: 0, impostorDistance: 1,
                                                           measuredThreshold: 0.2, replay: true, virtualCamera: false,
                                                           at: at)).state
        #expect(state.sides == .closed)
        #expect(state.presentation(reduceMotion: false).status == "A photo or a screen is not you. Use Touch ID.")
        #expect(state.presentation(reduceMotion: false).offersLocalAuthentication)
        state = BiometricUnlock.reduce(enabled(), .faceReading(genuineDistance: 0, impostorDistance: 1,
                                                               measuredThreshold: 0.2, replay: false, virtualCamera: true,
                                                               at: at)).state
        #expect(state.sides == .closed)
        #expect(state.presentation(reduceMotion: false).offersLocalAuthentication)
        #expect(state.presentation(reduceMotion: false).symbol == "rectangle.on.rectangle")
    }

    @Test func lowLightFarNearOccludedNoCameraDeniedAndTimeoutEachHaveASentenceAndATouchIDFallback() {
        #expect(BiometricUnlock.CameraCondition.allCases.count == 8)
        let messages = BiometricUnlock.CameraCondition.allCases.map { BiometricUnlock.message(for: $0) }
        #expect(Set(messages).count == messages.count)
        let state = enabled()
        for condition in BiometricUnlock.CameraCondition.allCases {
            let failed = BiometricUnlock.reduce(state, .camera(condition, at: at)).state
            let presentation = failed.presentation(reduceMotion: false)
            #expect(presentation.status == BiometricUnlock.message(for: condition))
            #expect(presentation.offersLocalAuthentication)
            #expect(!presentation.symbol.isEmpty)
            #expect(presentation.statusAccessibility == "Unlock approvals status: \(presentation.status)")
            #expect(failed.sides == .closed)
            let prompt = BiometricUnlock.reduce(failed, .useTouchID)
            #expect(prompt.effects == [.promptTouchID])
        }
    }

    @Test func lockoutAfterNFailuresCannotApprove() {
        let limit = 5
        #expect(BiometricUnlock.failureLimit == limit)
        var state = enabled()
        for _ in 0..<(limit - 1) {
            state = BiometricUnlock.reduce(state, .camera(.lowLight, at: at)).state
            #expect(!state.locked)
            #expect(state.sides == .closed)
        }
        state = BiometricUnlock.reduce(state, .camera(.timeout, at: at)).state
        #expect(state.locked)
        #expect(state.phase == .locked)
        #expect(state.sides == .closed)
        #expect(state.presentation(reduceMotion: false).offersLocalAuthentication == false)
        #expect(state.presentation(reduceMotion: false).primaryEnabled == false)
        #expect(state.presentation(reduceMotion: false).status == "Too many tries. Approvals stay locked.")
        let face = BiometricUnlock.reduce(state, .faceReading(genuineDistance: 0, impostorDistance: 1,
                                                              measuredThreshold: 0.2, replay: false, virtualCamera: false,
                                                              at: at))
        #expect(face.effects.isEmpty)
        #expect(face.state.sides == .closed)
        #expect(face.state.phase == .locked)
        let touch = BiometricUnlock.reduce(state, .useTouchID)
        #expect(touch.effects.isEmpty)
        let forced = BiometricUnlock.reduce(touch.state, .promptFinished(.approved, at: at))
        #expect(forced.state.sides == .closed)
        #expect(forced.state.phase == .locked)
        let reenabled = BiometricUnlock.reduce(BiometricUnlock.reduce(state, .setEnabled(false)).state, .setEnabled(true)).state
        #expect(reenabled.locked)
        #expect(reenabled.phase == .locked)
        #expect(reenabled.sides == .closed)
    }

    @Test func theAuditLineHasNoEmbeddingAndTheKillSwitchStopsTheCamera() throws {
        let hostile = BiometricUnlock.Audit(at: "0.123456", result: .refused, method: "[0.654321, 0.2]")
        #expect(hostile.line == "unknown refused none")
        #expect(!hostile.line.contains("0.123456"))
        #expect(!hostile.line.contains("0.654321"))
        let data = try JSONEncoder().encode(BiometricUnlock.Audit(at: at, result: .fallback, method: "camera"))
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: String])
        #expect(Set(object.keys) == ["at", "result", "method"])
        #expect(object["method"] == "camera")
        #expect(!String(decoding: data, as: UTF8.self).contains("embedding"))

        var state = enabled()
        let stopped = BiometricUnlock.reduce(state, .killSwitch(true))
        #expect(stopped.effects == [.stopCamera])
        #expect(stopped.state.cameraStopped)
        #expect(stopped.state.killSwitch)
        let face = BiometricUnlock.reduce(stopped.state, .faceReading(genuineDistance: 0, impostorDistance: 1,
                                                                      measuredThreshold: 0.2, replay: false, virtualCamera: false,
                                                                      at: at))
        #expect(face.effects == [.stopCamera])
        #expect(face.state.sides == .closed)
        #expect(face.state.phase != .approved)
        for audit in face.state.audits {
            #expect(!audit.line.contains("0.2"))
            #expect(!audit.line.contains("["))
        }
        let prompt = BiometricUnlock.reduce(face.state, .useTouchID)
        #expect(prompt.effects == [.promptTouchID])
        let approved = BiometricUnlock.reduce(prompt.state, .promptFinished(.approved, at: at)).state
        #expect(approved.sides == .cleared)
        state = BiometricUnlock.reduce(enabled(), .camera(.occluded, at: at)).state
        #expect(state.audits.last?.result == .fallback)
        #expect(state.audits.last?.line == "\(at) fallback camera")
    }

    @Test func enrolmentStoresNoImage() throws {
        let enrollment = BiometricEnrollment(touchIDReady: true)
        let data = try JSONEncoder().encode(enrollment)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Bool])
        #expect(object == ["touchIDReady": true])
        let text = String(decoding: data, as: UTF8.self)
        for banned in ["image", "thumbnail", "embedding", "samples", "password"] {
            #expect(!text.contains(banned))
        }
        let decoded = try JSONDecoder().decode(BiometricEnrollment.self, from: data)
        #expect(decoded == enrollment)
        let tainted = #"{"touchIDReady":true,"image":"abc","thumbnail":"crop","embedding":[0.1]}"#
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(BiometricEnrollment.self, from: Data(tainted.utf8))
        }
        let extra = #"{"touchIDReady":true,"note":"hello"}"#
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(BiometricEnrollment.self, from: Data(extra.utf8))
        }
    }

    @Test func approvalSyncUsesFaceBeforeItClearsBothSides() {
        var state = enabled()
        state = BiometricUnlock.reduce(state, .camera(.permissionDenied, at: at)).state
        #expect(state.sides == .closed)
        #expect(state.sides.card == state.sides.terminal)
        let refused = BiometricUnlock.reduce(state, .faceReading(genuineDistance: 0.4, impostorDistance: 0.5,
                                                                 measuredThreshold: nil, replay: false, virtualCamera: false,
                                                                 at: at)).state
        #expect(refused.sides == .closed)
        let cleared = BiometricUnlock.reduce(enabled(), .faceReading(genuineDistance: 0.05, impostorDistance: 0.9,
                                                                     measuredThreshold: 0.2, replay: false, virtualCamera: false,
                                                                     at: at)).state
        #expect(cleared.sides == .cleared)
        #expect(cleared.sides.card == cleared.sides.terminal)
        #expect(cleared.phase == .approved)
        let fallback = BiometricUnlock.reduce(enabled(), .camera(.noCamera, at: at)).state
        let prompted = BiometricUnlock.reduce(fallback, .useTouchID).state
        let touch = BiometricUnlock.reduce(prompted, .promptFinished(.approved, at: at)).state
        #expect(touch.sides == .cleared)
        let cancelled = BiometricUnlock.reduce(prompted, .promptFinished(.cancelled, at: at)).state
        #expect(cancelled.sides == .closed)
        #expect(cancelled.phase == .cancelled)
        let off = BiometricUnlock.reduce(prompted, .setEnabled(false)).state
        let late = BiometricUnlock.reduce(off, .promptFinished(.approved, at: at)).state
        #expect(late.sides == .closed)
        #expect(late.phase == .off)
    }

    @Test func faceUnlockWithNetworkAndLLMStubbedToThrowDoesNotCallEither() {
        struct Stub: Error {}
        var network = 0
        var model = 0
        let result = BiometricUnlockPipeline.run(
            network: { network += 1; throw Stub() },
            model: { model += 1; throw Stub() })
        #expect(network == 0)
        #expect(model == 0)
        #expect(result.finishedLocally)
        #expect(result.face == .refuse)
        #expect(result.offeredTouchID)
        #expect(result.approved)
        #expect(result.sidesMatch)
        #expect(result.presenceRead)
        #expect(!result.presenceUnlocked)
        #expect(!result.enrollmentKeptAnImage)
    }

    @Test func reduceMotionKeepsTheUnlockStill() {
        let state = enabled()
        let still = state.presentation(reduceMotion: true)
        let moving = state.presentation(reduceMotion: false)
        #expect(still.motion.reduceMotion)
        #expect(still.motion.pressScale == 1)
        #expect(still.motion.pressSeconds == 0)
        #expect(still.motion.statusChangesInPlace)
        #expect(moving.motion.pressScale == 0.98)
        #expect(moving.motion.pressSeconds == 0.12)
        #expect(moving.motion.statusChangesInPlace)
        #expect(still.status == moving.status)
        #expect(still.symbol == moving.symbol)
        #expect(still.headline == moving.headline)
        let away = BiometricUnlock.reduce(state, .camera(.tooFar, at: at)).state
        #expect(away.presentation(reduceMotion: true).status == away.presentation(reduceMotion: false).status)
    }

    @Test func aDisabledGateCannotApprove() {
        let fresh = BiometricUnlock.State()
        let prompt = BiometricUnlock.reduce(fresh, .useTouchID)
        #expect(prompt.effects.isEmpty)
        #expect(prompt.state.phase == .off)
        let late = BiometricUnlock.reduce(prompt.state, .promptFinished(.approved, at: at)).state
        #expect(late.sides == .closed)
        let presence = BiometricUnlock.reduce(enabled(), .presence(owner: true)).state
        #expect(presence.presenceOwner == true)
        #expect(presence.sides == .closed)
        #expect(presence.phase == .ready)
    }
}
