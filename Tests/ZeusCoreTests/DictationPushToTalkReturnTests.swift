import Foundation
import Testing
@testable import ZeusCore

/// The dictation push-to-talk release decides Return. A Shift that shows up only after that release does not.
@Suite("Dictation push-to-talk return")
struct DictationPushToTalkReturnTests {
    private static let shift: UInt16 = 56
    private static let cmdR: UInt16 = 54

    private struct Rig {
        var machine = VoiceKeyMachine()
        var config: VoiceKeyMachine.Config
        var down: Set<UInt16> = []

        init(_ config: VoiceKeyMachine.Config) { self.config = config }

        private var mods: ShortcutModifiers {
            down.reduce(into: ShortcutModifiers()) { $0.formUnion(ShortcutModifiers.modifier(forKeyCode: $1) ?? []) }
        }

        @discardableResult mutating func press(_ code: UInt16, at t: TimeInterval) -> [VoiceKeyMachine.Effect] {
            down.insert(code)
            return machine.handle(.key(.flags(keyCode: code, modifiers: mods), at: t), config: config)
        }

        @discardableResult mutating func release(_ code: UInt16, at t: TimeInterval) -> [VoiceKeyMachine.Effect] {
            down.remove(code)
            return machine.handle(.key(.flags(keyCode: code, modifiers: mods), at: t), config: config)
        }
    }

    @Test func aShiftedHoldReleasePressesReturn() {
        var rig = Rig(VoiceKeyMachine.Config(key: .rightCommand, role: .dictation, mode: .hold))
        rig.press(Self.cmdR, at: 0)
        #expect(rig.press(Self.shift, at: 0.5).isEmpty)
        #expect(rig.release(Self.cmdR, at: 1) == [.send])
        #expect(rig.machine.dictationReleaseShift)
        #expect(DictationPushToTalkReturn.pressesReturn(autoSend: false, holdRelease: true, shiftAtRelease: true))
        #expect(!DictationPushToTalkReturn.pressesReturn(autoSend: false, holdRelease: true, shiftAtRelease: false))
    }

    @Test func shiftUpBeforeTheKeyStillPressesReturn() {
        var rig = Rig(VoiceKeyMachine.Config(key: .rightCommand, role: .dictation, mode: .hold))
        rig.press(Self.cmdR, at: 0)
        rig.press(Self.shift, at: 0.06)
        #expect(rig.release(Self.shift, at: 0.09).isEmpty)
        #expect(rig.release(Self.cmdR, at: 0.12) == [.send])
        #expect(rig.machine.dictationReleaseShift)
        #expect(DictationPushToTalkReturn.pressesReturn(autoSend: false, holdRelease: true, shiftAtRelease: rig.machine.dictationReleaseShift))
    }

    @Test func aPlainHoldReleaseDoesNotPressReturn() {
        var rig = Rig(VoiceKeyMachine.Config(key: .rightCommand, role: .dictation, mode: .hold))
        rig.press(Self.cmdR, at: 0)
        #expect(rig.release(Self.cmdR, at: 1) == [.send])
        #expect(!rig.machine.dictationReleaseShift)
        #expect(!DictationPushToTalkReturn.pressesReturn(autoSend: false, holdRelease: true, shiftAtRelease: false))
        #expect(DictationPushToTalkReturn.pressesReturn(autoSend: true, holdRelease: false, shiftAtRelease: false))
    }

    @Test func aToggleStopIgnoresShift() {
        #expect(!DictationPushToTalkReturn.pressesReturn(autoSend: false, holdRelease: false, shiftAtRelease: true))
        var talk = Rig(VoiceKeyMachine.Config(key: .controlOption, role: .talk, mode: .hold))
        talk.press(59, at: 0)
        talk.press(58, at: 0)
        #expect(talk.release(58, at: 1) == [.send])
        #expect(!talk.machine.dictationReleaseShift)
    }

    @Test func aLaterPlainReleaseClearsTheShiftMark() {
        var rig = Rig(VoiceKeyMachine.Config(key: .rightCommand, role: .dictation, mode: .hold))
        rig.press(Self.cmdR, at: 0)
        rig.press(Self.shift, at: 0.2)
        _ = rig.release(Self.cmdR, at: 0.4)
        #expect(rig.machine.dictationReleaseShift)
        rig.release(Self.shift, at: 0.5)
        rig.press(Self.cmdR, at: 1)
        #expect(rig.release(Self.cmdR, at: 2) == [.send])
        #expect(!rig.machine.dictationReleaseShift)
        #expect(!DictationPushToTalkReturn.pressesReturn(
            autoSend: false, holdRelease: true, shiftAtRelease: rig.machine.dictationReleaseShift))
    }
}
