import Foundation
import Testing
import ZeusCore

@Suite("Apple Event templates")
struct AppleEventTemplatesTests {
    static let vettedApps = [
        "com.apple.finder", "com.apple.mail", "com.apple.Safari", "com.apple.Notes",
        "com.apple.iCal", "com.apple.Music", "com.apple.iWork.Keynote", "com.apple.Terminal",
    ]

    @Test func everyVettedAppHasTemplatesAndNoOtherAppDoes() {
        for app in Self.vettedApps { #expect(!AppleEventTemplates.verbs(bundleID: app).isEmpty, "\(app)") }
        #expect(Set(AppleEventTemplates.supportedBundleIDs) == Set(Self.vettedApps))
        #expect(AppleEventTemplates.verbs(bundleID: "com.example.random").isEmpty)
    }

    @Test func everyAppCanBeActivated() {
        for app in Self.vettedApps { #expect(AppleEventTemplates.verbs(bundleID: app).contains("activate"), "\(app)") }
    }

    @Test func everyEventCodeIsFourASCIICharacters() {
        for app in Self.vettedApps {
            for verb in AppleEventTemplates.verbs(bundleID: app) {
                let template = AppleEventTemplates.template(bundleID: app, verb: verb)
                #expect(template?.eventClass.utf8.count == 4 && template?.eventID.utf8.count == 4, "\(app) \(verb)")
            }
        }
    }

    @Test func anUnknownVerbIsRejected() {
        let request = AppleEventRequest(bundleID: "com.apple.finder", verb: "do_shell_script", parameters: ["command": "ls"])
        #expect(throws: AppleEventTemplates.Rejection.unknownVerb("do_shell_script")) {
            try AppleEventTemplates.validate(request)
        }
    }

    @Test func anUnknownAppIsRejected() {
        let request = AppleEventRequest(bundleID: "com.example.random", verb: "activate", parameters: [:])
        #expect(throws: AppleEventTemplates.Rejection.unknownApp("com.example.random")) {
            try AppleEventTemplates.validate(request)
        }
    }

    @Test func anUnknownOrMissingParameterIsRejected() {
        #expect(throws: AppleEventTemplates.Rejection.unknownParameter("extra")) {
            try AppleEventTemplates.validate(AppleEventRequest(bundleID: "com.apple.Notes", verb: "create_note", parameters: ["name": "a", "body": "b", "extra": "x"]))
        }
        #expect(throws: AppleEventTemplates.Rejection.missingParameter("name")) {
            try AppleEventTemplates.validate(AppleEventRequest(bundleID: "com.apple.Notes", verb: "create_note", parameters: ["body": "b"]))
        }
    }

    @Test func parametersAreSanitisedControlAndBidiCharactersDropAndQuotesStayData() throws {
        let hostile = "He said \"hi\" \\ \u{0}\u{7}\u{202E}evil\u{200B}\r\nline two"
        let validated = try AppleEventTemplates.validate(
            AppleEventRequest(bundleID: "com.apple.Notes", verb: "create_note", parameters: ["name": "ok", "body": hostile])
        )
        let name = try #require(validated.parameters["body"])
        #expect(name == "He said \"hi\" \\ evil\nline two")
        #expect(!name.unicodeScalars.contains { $0.value < 0x20 && $0 != "\n" && $0 != "\t" })
    }

    @Test func aSingleLineParameterRefusesNewlines() {
        #expect(throws: AppleEventTemplates.Rejection.invalidParameter(name: "name", reason: "must be one line")) {
            try AppleEventTemplates.validate(AppleEventRequest(bundleID: "com.apple.Notes", verb: "create_note", parameters: ["name": "a\nb", "body": "b"]))
        }
    }

    @Test func anOverlongParameterIsRejectedNotTruncated() {
        let long = String(repeating: "a", count: AppleEventTemplates.maxParameterLength + 1)
        #expect(throws: AppleEventTemplates.Rejection.invalidParameter(name: "body", reason: "too long")) {
            try AppleEventTemplates.validate(AppleEventRequest(bundleID: "com.apple.Notes", verb: "create_note", parameters: ["name": "a", "body": long]))
        }
    }

    @Test func filePathsMustBeAbsoluteAndFreeOfDotDotAndURLsMustBeWeb() {
        for bad in ["relative/path", "/tmp/../etc/passwd", "~/x", ""] {
            #expect(throws: AppleEventTemplates.Rejection.self) {
                try AppleEventTemplates.validate(AppleEventRequest(bundleID: "com.apple.finder", verb: "reveal", parameters: ["path": bad]))
            }
        }
        for bad in ["javascript:alert(1)", "file:///etc/passwd", "x"] {
            #expect(throws: AppleEventTemplates.Rejection.self) {
                try AppleEventTemplates.validate(AppleEventRequest(bundleID: "com.apple.Safari", verb: "open_location", parameters: ["url": bad]))
            }
        }
    }

    @Test func risksAreFixedInCodeAndOnlyRevealAndActivateSkipReview() throws {
        func risk(_ app: String, _ verb: String, _ parameters: [String: String] = [:]) throws -> AffordanceRisk {
            try #require(AppleEventTemplates.risk(of: AppleEventRequest(bundleID: app, verb: verb, parameters: parameters)))
        }
        #expect(try !risk("com.apple.finder", "reveal", ["path": "/tmp/a"]).requiresReview)
        #expect(try !risk("com.apple.Safari", "activate").requiresReview)
        #expect(try risk("com.apple.Safari", "open_location", ["url": "https://example.com/?q=x"]).requiresReview, "a model-written URL is reviewed")
        #expect(try risk("com.apple.finder", "empty_trash").riskClass == .delete)
        #expect(try risk("com.apple.finder", "empty_trash").cannotUndo)
        #expect(try risk("com.apple.Notes", "create_note", ["name": "a", "body": "b"]).requiresReview)
        #expect(try risk("com.apple.Music", "play_pause").requiresReview)
    }

    #if canImport(Darwin)
    private func address(of event: NSAppleEventDescriptor) -> String? {
        event.attributeDescriptor(forKeyword: AEKeyword(fourCC("addr"))).flatMap { String(data: $0.data, encoding: .utf8) }
    }
    private func fourCC(_ code: String) -> UInt32 { code.utf8.reduce(0) { ($0 << 8) | UInt32($1) } }

    @Test func aSimpleVerbBuildsATypedEventAddressedToTheAppByBundleID() throws {
        let event = try AppleEventTemplates.descriptor(for: AppleEventRequest(bundleID: "com.apple.finder", verb: "reveal", parameters: ["path": "/tmp/synthetic.txt"]))
        #expect(event.eventClass == fourCC("misc"))
        #expect(event.eventID == fourCC("mvis"))
        #expect(address(of: event) == "com.apple.finder")
        #expect(event.paramDescriptor(forKeyword: AEKeyword(fourCC("----")))?.fileURLValue?.path == "/tmp/synthetic.txt")
    }

    @Test func aMakeVerbBuildsCreateWithAClassCodeAndAPropertiesRecordHoldingEscapedStrings() throws {
        let event = try AppleEventTemplates.descriptor(
            for: AppleEventRequest(bundleID: "com.apple.Notes", verb: "create_note", parameters: ["name": "Say \"hi\"", "body": "a\u{0}b"])
        )
        #expect(event.eventClass == fourCC("core"))
        #expect(event.eventID == fourCC("crel"))
        #expect(event.paramDescriptor(forKeyword: AEKeyword(fourCC("kocl")))?.typeCodeValue == OSType(fourCC("cnot")))
        let properties = try #require(event.paramDescriptor(forKeyword: AEKeyword(fourCC("prdt"))))
        #expect(properties.paramDescriptor(forKeyword: AEKeyword(fourCC("pnam")))?.stringValue == "Say \"hi\"")
        #expect(properties.paramDescriptor(forKeyword: AEKeyword(fourCC("body")))?.stringValue == "ab")
    }

    @Test func descriptorForAnInvalidRequestThrowsInsteadOfBuildingAnything() {
        #expect(throws: AppleEventTemplates.Rejection.self) {
            _ = try AppleEventTemplates.descriptor(for: AppleEventRequest(bundleID: "com.apple.finder", verb: "nope", parameters: [:]))
        }
    }
    #endif

    // MARK: Review finding 1: no template takes free-form command or script text

    /// Every parameter any template may carry. A new template that needs a new name must be added here on
    /// purpose, which is the moment to ask whether it lets the model write a command.
    static let allowedParameterNames: Set<String> = ["path", "url", "subject", "body", "name", "summary", "start", "end"]
    static let forbiddenFragments = ["command", "script", "source", "shell", "code", "exec", "applescript", "javascript"]

    @Test func noTemplateAcceptsFreeFormCommandOrScriptText() {
        for app in AppleEventTemplates.supportedBundleIDs {
            for verb in AppleEventTemplates.verbs(bundleID: app) {
                guard let template = AppleEventTemplates.template(bundleID: app, verb: verb) else { continue }
                #expect(template.riskClass != .script, "\(app) \(verb): a script is never a typed event")
                #expect(!(template.eventClass == "core" && template.eventID == "dosc"), "\(app) \(verb): Terminal do script")
                #expect(!(template.eventClass == "syso" || template.eventID == "exec"), "\(app) \(verb): shell exec")
                #expect(!template.verb.lowercased().contains("command") && !template.verb.lowercased().contains("script"), "\(app) \(verb)")
                for parameter in template.parameters {
                    #expect(Self.allowedParameterNames.contains(parameter.name), "\(app) \(verb) takes an unlisted parameter \(parameter.name)")
                    let lowered = parameter.name.lowercased()
                    for fragment in Self.forbiddenFragments { #expect(!lowered.contains(fragment), "\(app) \(verb) \(parameter.name)") }
                }
            }
        }
    }

    @Test func theTerminalHasNoVerbThatRunsText() throws {
        #expect(AppleEventTemplates.verbs(bundleID: "com.apple.Terminal") == ["activate"])
        #expect(throws: AppleEventTemplates.Rejection.unknownVerb("run_command")) {
            try AppleEventTemplates.validate(AppleEventRequest(bundleID: "com.apple.Terminal", verb: "run_command", parameters: ["command": "ls"]))
        }
        #expect(AppleEventTemplates.risk(of: AppleEventRequest(bundleID: "com.apple.Terminal", verb: "run_command", parameters: ["command": "ls"])) == nil)
    }
}
