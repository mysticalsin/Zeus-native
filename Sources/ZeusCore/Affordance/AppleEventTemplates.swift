import Foundation

/// A typed Apple Event Zeus has vetted for one verb of one app. The model picks a verb and fills named
/// parameters; it never writes script source. Every template fixes its event codes, its parameters and its
/// risk class in code.
public struct AppleEventTemplate: Sendable {
    public enum ParameterKind: Sendable {
        /// Text. `multiline` allows line breaks; otherwise a newline is refused.
        case text(multiline: Bool)
        /// An absolute POSIX path with no `..`.
        case filePath
        /// An http or https URL.
        case webURL
        /// An ISO 8601 date and time.
        case date
    }

    public struct Parameter: Sendable {
        public let name: String
        public let kind: ParameterKind
        public let required: Bool
        /// The four-character key the value is stored under in the event's properties record.
        public let propertyCode: String?

        public init(_ name: String, _ kind: ParameterKind, required: Bool = true, propertyCode: String? = nil) {
            self.name = name
            self.kind = kind
            self.required = required
            self.propertyCode = propertyCode
        }
    }

    public enum Form: Sendable {
        /// The one parameter (if any) is the event's direct object.
        case simple(directObject: String?)
        /// `make new <classCode> with properties {...}`.
        case makeNew(classCode: String)
    }

    public let bundleID: String
    public let verb: String
    public let summary: String
    public let eventClass: String
    public let eventID: String
    public let form: Form
    public let parameters: [Parameter]
    public let riskClass: AffordanceRiskClass
    public let cannotUndo: Bool
}

public enum AppleEventTemplates {
    public enum Rejection: Error, Equatable {
        case unknownApp(String)
        case unknownVerb(String)
        case unknownParameter(String)
        case missingParameter(String)
        case invalidParameter(name: String, reason: String)
    }

    /// A request that passed validation, with every value cleaned.
    public struct Validated: Equatable, Sendable {
        public let template: AppleEventTemplateReference
        public let parameters: [String: String]
    }

    public static let maxParameterLength = 4096

    // MARK: Catalogue

    private static func activate(_ bundleID: String) -> AppleEventTemplate {
        AppleEventTemplate(
            bundleID: bundleID, verb: "activate", summary: "Bring the app to the front", eventClass: "misc", eventID: "actv",
            form: .simple(directObject: nil), parameters: [], riskClass: .navigation, cannotUndo: false
        )
    }

    private static func openDocument(_ bundleID: String, summary: String) -> AppleEventTemplate {
        AppleEventTemplate(
            bundleID: bundleID, verb: "open_document", summary: summary, eventClass: "aevt", eventID: "odoc",
            form: .simple(directObject: "path"), parameters: [.init("path", .filePath)], riskClass: .edit, cannotUndo: false
        )
    }

    // Event codes come from each app's scripting dictionary. They are checked against the real apps by the local
    // live suite, never by a test that sends an event; a wrong code makes the app report an error, nothing more.
    private static let catalogue: [AppleEventTemplate] = [
        // Finder
        activate("com.apple.finder"),
        AppleEventTemplate(
            bundleID: "com.apple.finder", verb: "reveal", summary: "Reveal the item in Finder", eventClass: "misc", eventID: "mvis",
            form: .simple(directObject: "path"), parameters: [.init("path", .filePath)], riskClass: .navigation, cannotUndo: false
        ),
        openDocument("com.apple.finder", summary: "Open the item"),
        AppleEventTemplate(
            bundleID: "com.apple.finder", verb: "empty_trash", summary: "Permanently empty the Trash", eventClass: "fndr", eventID: "empt",
            form: .simple(directObject: nil), parameters: [], riskClass: .delete, cannotUndo: true
        ),
        // Safari
        activate("com.apple.Safari"),
        AppleEventTemplate(
            bundleID: "com.apple.Safari", verb: "open_location", summary: "Open a web address", eventClass: "GURL", eventID: "GURL",
            // The address came from the model and its query string can carry data out, so it is reviewed.
            form: .simple(directObject: "url"), parameters: [.init("url", .webURL)], riskClass: .send, cannotUndo: true
        ),
        // Mail: composing a draft is typed; sending is deliberately absent and goes through review in the UI.
        activate("com.apple.mail"),
        AppleEventTemplate(
            bundleID: "com.apple.mail", verb: "compose_draft", summary: "Start a new draft", eventClass: "core", eventID: "crel",
            form: .makeNew(classCode: "bcke"),
            parameters: [
                .init("subject", .text(multiline: false), propertyCode: "subj"),
                .init("body", .text(multiline: true), required: false, propertyCode: "ctnt"),
            ],
            riskClass: .edit, cannotUndo: false
        ),
        // Notes
        activate("com.apple.Notes"),
        AppleEventTemplate(
            bundleID: "com.apple.Notes", verb: "create_note", summary: "Create a note", eventClass: "core", eventID: "crel",
            form: .makeNew(classCode: "cnot"),
            parameters: [
                .init("name", .text(multiline: false), propertyCode: "pnam"),
                .init("body", .text(multiline: true), propertyCode: "body"),
            ],
            riskClass: .edit, cannotUndo: false
        ),
        // Calendar
        activate("com.apple.iCal"),
        AppleEventTemplate(
            bundleID: "com.apple.iCal", verb: "create_event", summary: "Create a calendar event", eventClass: "core", eventID: "crel",
            form: .makeNew(classCode: "wrev"),
            parameters: [
                .init("summary", .text(multiline: false), propertyCode: "sum "),
                .init("start", .date, propertyCode: "sdt "),
                .init("end", .date, propertyCode: "edt "),
            ],
            riskClass: .edit, cannotUndo: false
        ),
        // Music
        activate("com.apple.Music"),
        transport("com.apple.Music", "play", "Play", "Play"),
        transport("com.apple.Music", "pause", "Paus", "Pause"),
        transport("com.apple.Music", "play_pause", "PlPs", "Play or pause"),
        transport("com.apple.Music", "next_track", "Next", "Skip to the next track"),
        transport("com.apple.Music", "previous_track", "Prev", "Go to the previous track"),
        // Keynote
        activate("com.apple.iWork.Keynote"),
        openDocument("com.apple.iWork.Keynote", summary: "Open a presentation"),
        // Terminal: activation only. There is deliberately no verb that runs text. A command the model writes is a
        // script: it goes through `ScriptRunner` behind a review card that shows the full text and a token bound to
        // its hash (decision 4), never through a typed event. Add no template whose parameter is a command, a
        // script or source text; AppleEventTemplatesTests scans the catalogue for exactly that.
        activate("com.apple.Terminal"),
    ]

    private static func transport(_ bundleID: String, _ verb: String, _ code: String, _ summary: String) -> AppleEventTemplate {
        AppleEventTemplate(
            bundleID: bundleID, verb: verb, summary: summary, eventClass: "hook", eventID: code,
            form: .simple(directObject: nil), parameters: [], riskClass: .edit, cannotUndo: false
        )
    }

    public static var supportedBundleIDs: [String] {
        var seen = Set<String>()
        return catalogue.map(\.bundleID).filter { seen.insert($0).inserted }
    }

    public static func verbs(bundleID: String) -> [String] {
        catalogue.filter { $0.bundleID == bundleID }.map(\.verb)
    }

    public static func template(bundleID: String, verb: String) -> AppleEventTemplate? {
        catalogue.first { $0.bundleID == bundleID && $0.verb == verb }
    }

    // MARK: Validation and escaping

    /// Cleans one text value: line endings normalised, control and invisible characters dropped, quotes and
    /// backslashes left alone because a typed event carries them as data, not as source.
    public static func sanitize(_ value: String, multiline: Bool) -> String {
        var out = String.UnicodeScalarView()
        var previousWasCarriageReturn = false
        for scalar in value.unicodeScalars {
            if scalar == "\r" { out.append("\n"); previousWasCarriageReturn = true; continue }
            defer { previousWasCarriageReturn = false }
            if scalar == "\n" { if !previousWasCarriageReturn { out.append("\n") }; continue }
            if scalar == "\t" { out.append("\t"); continue }
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .unassigned: continue
            default: out.append(scalar)
            }
        }
        return String(out)
    }

    public static func validate(_ request: AppleEventRequest) throws -> Validated {
        guard supportedBundleIDs.contains(request.bundleID) else { throw Rejection.unknownApp(request.bundleID) }
        guard let template = template(bundleID: request.bundleID, verb: request.verb) else {
            throw Rejection.unknownVerb(request.verb)
        }
        let known = Set(template.parameters.map(\.name))
        for name in request.parameters.keys.sorted() where !known.contains(name) { throw Rejection.unknownParameter(name) }

        var cleaned: [String: String] = [:]
        for parameter in template.parameters {
            guard let raw = request.parameters[parameter.name] else {
                if parameter.required { throw Rejection.missingParameter(parameter.name) }
                continue
            }
            if raw.count > maxParameterLength {
                throw Rejection.invalidParameter(name: parameter.name, reason: "too long")
            }
            let value: String
            switch parameter.kind {
            case .text(let multiline):
                value = sanitize(raw, multiline: multiline)
                if !multiline, value.contains("\n") {
                    throw Rejection.invalidParameter(name: parameter.name, reason: "must be one line")
                }
                if parameter.required, value.isEmpty {
                    throw Rejection.invalidParameter(name: parameter.name, reason: "is empty")
                }
            case .filePath:
                value = sanitize(raw, multiline: false)
                guard value.hasPrefix("/"), !value.contains("\n"),
                      !value.split(separator: "/").contains("..") else {
                    throw Rejection.invalidParameter(name: parameter.name, reason: "must be an absolute path without ..")
                }
            case .webURL:
                value = sanitize(raw, multiline: false)
                guard let url = URL(string: value), let scheme = url.scheme?.lowercased(),
                      scheme == "http" || scheme == "https", url.host?.isEmpty == false else {
                    throw Rejection.invalidParameter(name: parameter.name, reason: "must be an http or https address")
                }
            case .date:
                value = sanitize(raw, multiline: false)
                guard ISO8601DateFormatter().date(from: value) != nil else {
                    throw Rejection.invalidParameter(name: parameter.name, reason: "must be an ISO 8601 date")
                }
            }
            if value.count > maxParameterLength {
                throw Rejection.invalidParameter(name: parameter.name, reason: "too long")
            }
            cleaned[parameter.name] = value
        }
        return Validated(template: AppleEventTemplateReference(bundleID: template.bundleID, verb: template.verb), parameters: cleaned)
    }

    /// Risk comes from the template, escalated when `open_document` targets an executable, script, installer or
    /// internet location file. `nil` for a request that has no template.
    public static func risk(of request: AppleEventRequest) -> AffordanceRisk? {
        guard let template = template(bundleID: request.bundleID, verb: request.verb) else { return nil }
        if template.verb == "open_document", let rawPath = request.parameters["path"] {
            let path = sanitize(rawPath, multiline: false)
            if AffordanceRiskPolicy.isExecutableFilePath(path) {
                return AffordanceRisk(riskClass: .script, reasons: ["opening this file can run a script or program"], cannotUndo: true)
            }
        }
        return AffordanceRisk(riskClass: template.riskClass, reasons: [template.summary], cannotUndo: template.cannotUndo)
    }

    /// The plain-words sentence for a review card, built from the template and not from the parameter values.
    public static func summary(of request: AppleEventRequest) -> String? {
        template(bundleID: request.bundleID, verb: request.verb)?.summary
    }
}

/// A cheap Equatable handle for "which template" so `Validated` stays a plain value.
public struct AppleEventTemplateReference: Equatable, Sendable {
    public let bundleID: String
    public let verb: String
}

#if canImport(Darwin)
#if canImport(CoreServices)
import CoreServices
#endif
extension AppleEventTemplates {
    static func fourCC(_ code: String) -> UInt32 { code.utf8.reduce(0) { ($0 << 8) | UInt32($1) } }

    /// The typed event, addressed to the app by bundle id. Values are set as typed descriptors, so they are
    /// data in every case and cannot be read as script.
    public static func descriptor(for request: AppleEventRequest) throws -> NSAppleEventDescriptor {
        let validated = try validate(request)
        guard let template = template(bundleID: validated.template.bundleID, verb: validated.template.verb) else {
            throw Rejection.unknownVerb(request.verb)
        }
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(fourCC(template.eventClass)), eventID: AEEventID(fourCC(template.eventID)),
            targetDescriptor: NSAppleEventDescriptor(bundleIdentifier: template.bundleID),
            returnID: Int16(-1), transactionID: 0
        )
        func value(_ name: String, kind: AppleEventTemplate.ParameterKind) -> NSAppleEventDescriptor? {
            guard let text = validated.parameters[name] else { return nil }
            switch kind {
            case .text: return NSAppleEventDescriptor(string: text)
            case .filePath: return NSAppleEventDescriptor(fileURL: URL(fileURLWithPath: text))
            case .webURL: return NSAppleEventDescriptor(string: text)
            case .date: return ISO8601DateFormatter().date(from: text).map { NSAppleEventDescriptor(date: $0) }
            }
        }
        switch template.form {
        case .simple(let directObject):
            if let directObject, let parameter = template.parameters.first(where: { $0.name == directObject }),
               let descriptor = value(directObject, kind: parameter.kind) {
                event.setParam(descriptor, forKeyword: AEKeyword(fourCC("----")))
            }
        case .makeNew(let classCode):
            event.setParam(NSAppleEventDescriptor(typeCode: OSType(fourCC(classCode))), forKeyword: AEKeyword(fourCC("kocl")))
            let properties = NSAppleEventDescriptor.record()
            for parameter in template.parameters {
                guard let code = parameter.propertyCode, let descriptor = value(parameter.name, kind: parameter.kind) else { continue }
                properties.setDescriptor(descriptor, forKeyword: AEKeyword(fourCC(code)))
            }
            event.setParam(properties, forKeyword: AEKeyword(fourCC("prdt")))
        }
        return event
    }
}
#endif
