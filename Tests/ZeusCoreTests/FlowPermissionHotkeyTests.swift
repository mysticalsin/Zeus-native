import Testing
@testable import ZeusCore

@Suite("Flow permission and hotkey")
struct FlowPermissionHotkeyTests {
    private func ready(keys: Bool = true, typing: Bool = true, localEngine: Bool = false) -> FlowPermissionHotkey.Grants {
        FlowPermissionHotkey.Grants(keys: keys, typing: typing, microphone: .ready, speech: .ready, localEngine: localEngine)
    }

    @Test func talkPressMatchesTheCommandHotkey() {
        let down = FlowPermissionHotkey.Hotkey.admittedPress
        var up = down
        up.stillDown = false
        let pictures: [(FlowPermissionHotkey.VoicePicture, CommandHotkeyAccess.Voice)] = [
            (.ready, .ready),
            (.needsPrompt, .needsPrompt),
            (.denied(microphone: true, speech: false), .denied),
            (.denied(microphone: false, speech: true), .denied),
            (.denied(microphone: true, speech: true), .denied),
        ]
        for (picture, voice) in pictures {
            let grants = FlowPermissionHotkey.Grants.talk(picture: picture, keys: true, typing: false)
            let pressed = FlowPermissionHotkey.press(flow: .talk, grants: grants, hotkey: down)
            let recoveredDown = FlowPermissionHotkey.recover(flow: .talk, grants: grants, hotkey: down)
            let recoveredUp = FlowPermissionHotkey.recover(flow: .talk, grants: grants, hotkey: up)
            #expect(Self.command(pressed) == CommandHotkeyAccess.press(voice: voice))
            #expect(Self.command(recoveredDown) == CommandHotkeyAccess.recover(voice: voice, keyStillDown: true))
            #expect(Self.command(recoveredUp) == CommandHotkeyAccess.recover(voice: voice, keyStillDown: false))
        }
        #expect(FlowPermissionHotkey.press(flow: .talk, grants: ready(), hotkey: up) == .start)
    }

    @Test func wrongHotkeyOrMissingPermissionDoesNotStart() {
        let grants = ready()
        var foreign = FlowPermissionHotkey.Hotkey.admittedPress
        foreign.foreign = true
        var other = FlowPermissionHotkey.Hotkey.admittedPress
        other.own = false
        var global = FlowPermissionHotkey.Hotkey.admittedPress
        global.global = true
        let noKeys = ready(keys: false, typing: false)
        for flow in [FlowPermissionHotkey.Flow.talk, .type, .dictate] {
            #expect(FlowPermissionHotkey.press(flow: flow, grants: grants, hotkey: foreign) == .refuse(.hotkey))
            #expect(FlowPermissionHotkey.press(flow: flow, grants: grants, hotkey: other) == .refuse(.hotkey))
            #expect(FlowPermissionHotkey.recover(flow: flow, grants: noKeys, hotkey: global) == .refuse(.keys))
        }
        var held = FlowPermissionHotkey.Hotkey.admittedRelease
        held.stillDown = true
        #expect(FlowPermissionHotkey.press(flow: .type, grants: ready(typing: false), hotkey: .admittedRelease) == .refuse(.typing))
        #expect(FlowPermissionHotkey.press(flow: .type, grants: ready(keys: true, typing: false), hotkey: global) == .refuse(.typing))
        #expect(FlowPermissionHotkey.press(flow: .type, grants: ready(), hotkey: held) == .wait)
        let listening = FlowPermissionHotkey.pressReadout(flow: .dictate, grants: grants, hotkey: .admittedPress, note: "")
        #expect(listening == "Listening")
        #expect(!listening.contains("Secret"))
        #expect(FlowPermissionHotkey.pressReadout(flow: .dictate, grants: grants, hotkey: foreign, note: "Secret Field") == "")
    }

    @Test func anOwnWindowPressListensWithoutTheKeyGrant() {
        let grants = ready(keys: false, typing: false)
        #expect(FlowPermissionHotkey.press(flow: .talk, grants: grants, hotkey: .admittedPress) == .start)
        #expect(FlowPermissionHotkey.press(flow: .dictate, grants: grants, hotkey: .admittedPress) == .start)
        var global = FlowPermissionHotkey.Hotkey.admittedPress
        global.global = true
        #expect(FlowPermissionHotkey.press(flow: .talk, grants: grants, hotkey: global) == .refuse(.keys))
        #expect(FlowPermissionHotkey.pressReadout(flow: .talk, grants: grants, hotkey: global) == "Keys off")
    }

    @Test func aLocalDictationEngineListensWithTheMicrophoneAlone() {
        let local = FlowPermissionHotkey.Grants(keys: true, typing: false, microphone: .ready, speech: .denied, localEngine: true)
        let apple = FlowPermissionHotkey.Grants(keys: true, typing: false, microphone: .ready, speech: .denied, localEngine: false)
        let undecided = FlowPermissionHotkey.Grants(keys: true, typing: false, microphone: .needsPrompt, speech: .needsPrompt, localEngine: true)
        #expect(FlowPermissionHotkey.press(flow: .dictate, grants: local, hotkey: .admittedPress) == .start)
        #expect(FlowPermissionHotkey.press(flow: .dictate, grants: apple, hotkey: .admittedPress) == .degrade)
        #expect(FlowPermissionHotkey.press(flow: .talk, grants: local, hotkey: .admittedPress) == .degrade)
        #expect(FlowPermissionHotkey.press(flow: .dictate, grants: undecided, hotkey: .admittedPress) == .ask)
        #expect(FlowPermissionHotkey.recover(flow: .dictate, grants: undecided, hotkey: .admittedPress) == .wait)
        var up = FlowPermissionHotkey.Hotkey.admittedPress
        up.stillDown = false
        #expect(FlowPermissionHotkey.recover(flow: .dictate, grants: local, hotkey: up) == .wait)
        #expect(FlowPermissionHotkey.recover(flow: .dictate, grants: local, hotkey: .admittedPress) == .start)
    }

    @Test func aDeniedGrantDoesNotAskAgain() {
        let denied = FlowPermissionHotkey.Grant(authorized: true, denied: true)
        #expect(denied == .denied)
        #expect(FlowPermissionHotkey.Grant(authorized: true, denied: false) == .ready)
        #expect(FlowPermissionHotkey.Grant(authorized: false, denied: false) == .needsPrompt)
        let grants = FlowPermissionHotkey.Grants(keys: true, typing: true, microphone: .denied, speech: .ready)
        let emptyDenial = FlowPermissionHotkey.Grants.talk(picture: .denied(microphone: false, speech: false), keys: true, typing: true)
        #expect(FlowPermissionHotkey.press(flow: .talk, grants: grants, hotkey: .admittedPress) == .degrade)
        #expect(FlowPermissionHotkey.press(flow: .talk, grants: emptyDenial, hotkey: .admittedPress) == .degrade)
        #expect(FlowPermissionHotkey.recover(flow: .dictate, grants: grants, hotkey: .admittedPress) == .degrade)
        #expect(FlowPermissionHotkey.pressReadout(flow: .talk, grants: grants, hotkey: .admittedPress, note: "") == "Voice off")
    }

    @Test func typeWaitsUntilTheKeyIsUpAndAccessibilityIsOn() {
        let grants = ready(keys: true, typing: true)
        #expect(FlowPermissionHotkey.press(flow: .type, grants: grants, hotkey: .admittedPress) == .wait)
        #expect(FlowPermissionHotkey.press(flow: .type, grants: grants, hotkey: .admittedRelease) == .start)
        #expect(FlowPermissionHotkey.recover(flow: .type, grants: grants, hotkey: .admittedRelease) == .start)
        let monitoringOnly = ready(keys: true, typing: false)
        var global = FlowPermissionHotkey.Hotkey.admittedRelease
        global.global = true
        #expect(FlowPermissionHotkey.press(flow: .type, grants: monitoringOnly, hotkey: global) == .refuse(.typing))
        #expect(FlowPermissionHotkey.pressReadout(flow: .type, grants: monitoringOnly, hotkey: .admittedRelease, note: "") == "Can't type")
        var foreign = FlowPermissionHotkey.Hotkey.admittedRelease
        foreign.foreign = true
        #expect(FlowPermissionHotkey.pressReadout(flow: .type, grants: grants, hotkey: foreign, note: "Secret Field") == "")
        #expect(FlowPermissionHotkey.pressReadout(flow: .type, grants: grants, hotkey: .admittedRelease, note: "") == "Typing")
    }

    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(FlowPermissionReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(FlowPermissionReadout.blankScalars.count == 5)
        #expect(FlowPermissionReadout.blankScalars.contains(" "))
        #expect(FlowPermissionReadout.blankScalars.contains("\t"))
        #expect(FlowPermissionReadout.blankScalars.contains("\n"))
        #expect(FlowPermissionReadout.blankScalars.contains("\r"))
        #expect(FlowPermissionReadout.blankScalars.contains("\u{00A0}"))
        #expect(!FlowPermissionReadout.blankScalars.contains("\u{200B}"))
        #expect(!FlowPermissionReadout.blankScalars.contains("\u{000B}"))
        #expect(!FlowPermissionReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(FlowPermissionReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(FlowPermissionReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(FlowPermissionReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(FlowPermissionReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(FlowPermissionReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(FlowPermissionReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(FlowPermissionReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(FlowPermissionReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(FlowPermissionReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(FlowPermissionReadout.trimmedNote("a\nb") == "a\nb")
        #expect(FlowPermissionReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(FlowPermissionReadout.trimmedNote("") == "")
        #expect(FlowPermissionReadout.trimmedNote(" lid ") == "lid")
        #expect(FlowPermissionReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aWaitingOrForeignPressStaysQuiet() {
        let grants = ready()
        #expect(FlowPermissionReadout.title(flow: .talk, step: .wait, note: "Secret Key") == "")
        #expect(FlowPermissionReadout.title(flow: .type, step: .refuse(.hotkey), note: "Secret Field") == "")
        #expect(FlowPermissionReadout.title(flow: .dictate, step: .wait, note: "\u{200B}") == "")
        var foreign = FlowPermissionHotkey.Hotkey.admittedPress
        foreign.foreign = true
        #expect(FlowPermissionHotkey.pressReadout(flow: .talk, grants: grants, hotkey: foreign, note: "Secret Key") == "")
        #expect(FlowPermissionHotkey.recoverReadout(flow: .dictate, grants: grants, hotkey: foreign, note: "Secret Key") == "")
        let ask = FlowPermissionReadout.title(flow: .talk, step: .ask, note: " \u{200B} ")
        #expect(ask == "Ask \u{200B}")
        #expect(!ask.contains("Secret"))
    }

    @Test func aSpokenDecisionKeepsTheThreeScalars() {
        #expect(FlowPermissionReadout.title(flow: .talk, step: .ask, note: " \t\n\r\u{00A0}") == "Ask")
        #expect(FlowPermissionReadout.title(flow: .talk, step: .ask, note: " lid ") == "Ask lid")
        #expect(FlowPermissionReadout.title(flow: .dictate, step: .start, note: "\u{000B}") == "Listening \u{000B}")
        #expect(FlowPermissionReadout.title(flow: .dictate, step: .start, note: "\n\u{200B}\r") == "Listening \u{200B}")
        #expect(FlowPermissionReadout.title(flow: .type, step: .start, note: "\u{3000}") == "Typing \u{3000}")
        #expect(FlowPermissionReadout.title(flow: .type, step: .start, note: "\u{00A0}\u{3000}\u{00A0}") == "Typing \u{3000}")
        #expect(FlowPermissionReadout.title(flow: .talk, step: .degrade, note: "\u{3000}lid") == "Voice off \u{3000}lid")
        #expect(FlowPermissionReadout.title(flow: .talk, step: .refuse(.keys), note: "\t\u{200B}\n") == "Keys off \u{200B}")
        #expect(FlowPermissionReadout.title(flow: .type, step: .refuse(.typing), note: "\n\u{000B}\r") == "Can't type \u{000B}")
        let prompt = FlowPermissionHotkey.Grants(keys: true, typing: false, microphone: .needsPrompt, speech: .needsPrompt)
        #expect(FlowPermissionHotkey.pressReadout(flow: .talk, grants: prompt, hotkey: .admittedPress, note: "\t\u{200B}\n") == "Ask \u{200B}")
        var up = FlowPermissionHotkey.Hotkey.admittedPress
        up.stillDown = false
        #expect(FlowPermissionHotkey.recoverReadout(flow: .talk, grants: ready(), hotkey: up, note: "Secret Key") == "")
    }

    private static func command(_ step: FlowPermissionHotkey.Step) -> CommandHotkeyAccess.Step {
        switch step {
        case .start: .start
        case .ask: .ask
        case .wait, .refuse: .wait
        case .degrade: .degradeVoice
        }
    }
}
