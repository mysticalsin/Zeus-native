import Foundation

public enum AffordanceFileOperation: Equatable, Sendable {
    case reveal(path: String)
    case open(path: String)
    case trash(path: String)
    case move(from: String, to: String)
    case createFolder(path: String)
}

/// A typed Apple Event the model asked for: a vetted verb of a vetted app and plain-string parameters.
/// It is data, never script source.
public struct AppleEventRequest: Equatable, Sendable {
    public let bundleID: String
    public let verb: String
    public let parameters: [String: String]

    public init(bundleID: String, verb: String, parameters: [String: String]) {
        self.bundleID = bundleID
        self.verb = verb
        self.parameters = parameters
    }
}

/// Where the step lands: the app's bundle id and, when known, its process.
public struct AffordanceTarget: Equatable, Sendable {
    public let bundleID: String
    public let pid: Int32?

    public init(bundleID: String, pid: Int32?) {
        self.bundleID = bundleID
        self.pid = pid
    }
}

/// What the model (or a replayed program) wants done, with every way it knows to say it. The resolver turns
/// this into an ordered plan; fields it cannot use are simply not turned into steps.
/// Where a URL came from. Only a link read verbatim from the current screen's Accessibility tree is trusted
/// to open without a review card; a URL the model wrote can carry data out in its query string.
public enum AffordanceURLSource: Equatable, Sendable {
    case model
    case screenLink
}

public struct AffordanceIntent: Equatable, Sendable {
    /// Plain words, used to find a menu item by title when no path is given.
    public var name: String
    public var fileOperation: AffordanceFileOperation?
    public var url: String?
    public var urlSource: AffordanceURLSource = .model
    public var shortcutName: String?
    public var appleEvent: AppleEventRequest?
    public var menuPath: [String]?
    public var axElementID: String?
    public var axAction: String?
    public var axValue: String?
    public var keyChord: String?
    public var typedText: String?
    public var hidDescription: String?

    public init(
        name: String,
        fileOperation: AffordanceFileOperation? = nil,
        url: String? = nil,
        urlSource: AffordanceURLSource = .model,
        shortcutName: String? = nil,
        appleEvent: AppleEventRequest? = nil,
        menuPath: [String]? = nil,
        axElementID: String? = nil,
        axAction: String? = nil,
        axValue: String? = nil,
        keyChord: String? = nil,
        typedText: String? = nil,
        hidDescription: String? = nil
    ) {
        self.name = name
        self.fileOperation = fileOperation
        self.url = url
        self.urlSource = urlSource
        self.shortcutName = shortcutName
        self.appleEvent = appleEvent
        self.menuPath = menuPath
        self.axElementID = axElementID
        self.axAction = axAction
        self.axValue = axValue
        self.keyChord = keyChord
        self.typedText = typedText
        self.hidDescription = hidDescription
    }
}

public enum AffordanceAction: Equatable, Sendable {
    case fileOperation(AffordanceFileOperation)
    case openURL(String)
    case runShortcut(name: String)
    case appleEvent(AppleEventRequest)
    /// `itemID` is nil inside a lazy submenu, where the item was never indexed and the backend must find it by path.
    case menuCommand(path: [String], itemID: String?, lazyUnindexed: Bool, indexedEnabled: Bool)
    case axAction(elementID: String, action: String, value: String?)
    case keyShortcut(chord: String, pathHint: [String])
    case postToPid(pid: Int32, chord: String?, text: String?)
    case hid(description: String)
}

public struct AffordanceStep: Equatable, Sendable {
    public let tier: AffordanceTier
    public let action: AffordanceAction
    public let risk: AffordanceRisk

    public init(tier: AffordanceTier, action: AffordanceAction, risk: AffordanceRisk) {
        self.tier = tier
        self.action = action
        self.risk = risk
    }

    public var needsFrame: Bool { tier.needsFrame }
}

/// A ranked list of ways to do one intent, best first. It is a value: resolving never touches the machine.
public struct AffordancePlan: Equatable, Sendable {
    public let target: AffordanceTarget
    public let intentName: String
    public let steps: [AffordanceStep]

    public init(target: AffordanceTarget, intentName: String, steps: [AffordanceStep]) {
        self.target = target
        self.intentName = intentName
        self.steps = steps
    }

    /// Review is decided for the whole plan from its most severe step, so a fall-through to a lower tier can
    /// never be less reviewed than the tier the user approved.
    public var requiresReview: Bool { steps.contains { $0.risk.requiresReview } }
    public var cannotUndo: Bool { steps.contains { $0.risk.cannotUndo } }
    /// At least one step needs no screenshot.
    public var zeroFrame: Bool { steps.contains { !$0.needsFrame } }
}

/// Picks the ways an intent can be done and ranks them by the ladder. Pure: no dispatch, no I/O.
public enum AffordanceResolver {
    public static func resolve(intent: AffordanceIntent, target: AffordanceTarget, graph: AffordanceGraph?) -> AffordancePlan {
        var steps: [AffordanceStep] = []

        // 1. file operation (reject relative, traversing, root or control-character paths before creating a step)
        if let operation = intent.fileOperation, hasSafePaths(operation) {
            steps.append(AffordanceStep(
                tier: .fileOperation, action: .fileOperation(operation), risk: AffordanceRiskPolicy.classifyFileOperation(operation)
            ))
        }

        // 2. URL scheme (web links only: javascript:, data: and file: never become a step)
        if let url = intent.url, isPlainWebURL(url) {
            // `urlSource` is the caller's claim. It counts only when this exact address is a link the world
            // model read from the screen (`graph.screenLinks`); any other claim is treated as model-written.
            let effectiveSource: AffordanceURLSource = intent.urlSource == .screenLink && graph?.screenLinks.contains(url) == true ? .screenLink : .model
            steps.append(AffordanceStep(tier: .urlScheme, action: .openURL(url), risk: AffordanceRiskPolicy.classifyURL(url, source: effectiveSource)))
        }

        // 3. the user's own Shortcut, by the exact name in their list
        if let name = intent.shortcutName, let canonical = graph?.userShortcut(named: name) {
            steps.append(AffordanceStep(
                tier: .userShortcut, action: .runShortcut(name: canonical), risk: AffordanceRiskPolicy.classifyUserShortcut(canonical)
            ))
        }

        // 4. typed Apple Event, only for the target app's vetted verb with valid parameters; store the sanitised
        //    parameters so the plan digest, review card and sent descriptor agree byte for byte.
        if let request = intent.appleEvent,
           request.bundleID == target.bundleID,
           let validated = try? AppleEventTemplates.validate(request) {
            let cleaned = AppleEventRequest(
                bundleID: validated.template.bundleID,
                verb: validated.template.verb,
                parameters: validated.parameters
            )
            if let risk = AppleEventTemplates.risk(of: cleaned) {
                steps.append(AffordanceStep(tier: .typedAppleEvent, action: .appleEvent(cleaned), risk: risk))
            }
        }

        // 5 and 7. menu command, and the key equivalent printed in that same menu
        if let graph, let menu = resolveMenu(intent: intent, graph: graph) {
            steps.append(menu.command)
            if let key = menu.key { steps.append(key) }
        }

        // 6. AX action or setValue
        if let elementID = intent.axElementID {
            let action = intent.axAction ?? (intent.axValue == nil ? "AXPress" : "AXSetValue")
            var risk = AffordanceRiskPolicy.classifyMenuItem(title: intent.name, path: [intent.name], shortcut: nil)
            // A value written into a field is text the model chose: rate it like typed text.
            if let value = intent.axValue { risk = risk.merged(with: AffordanceRiskPolicy.classifyTypedText(value)) }
            steps.append(AffordanceStep(
                tier: .axAction, action: .axAction(elementID: elementID, action: action, value: intent.axValue), risk: risk
            ))
        }

        // 8. postToPid: a chord or text addressed to one process
        if let pid = target.pid, intent.keyChord != nil || intent.typedText != nil {
            // Both signals count: a navigation chord does not make the text that goes with it safe.
            var risk = intent.keyChord.map(AffordanceRiskPolicy.classifyShortcut)
            if let text = intent.typedText {
                let textRisk = AffordanceRiskPolicy.classifyTypedText(text)
                risk = risk.map { $0.merged(with: textRisk) } ?? textRisk
            }
            let stepRisk = risk ?? AffordanceRisk(riskClass: .edit, reasons: ["types text"], cannotUndo: false)
            steps.append(AffordanceStep(
                tier: .postToPid, action: .postToPid(pid: pid, chord: intent.keyChord, text: intent.typedText), risk: stepRisk
            ))
        }

        // 9. HID, last resort: the executor grounds it on a frame
        if let description = intent.hidDescription {
            steps.append(AffordanceStep(
                tier: .hid, action: .hid(description: description),
                risk: AffordanceRisk(riskClass: .edit, reasons: ["a pointer or key event the app cannot name"], cannotUndo: false)
            ))
        }

        return AffordancePlan(target: target, intentName: intent.name, steps: steps.sorted { $0.tier < $1.tier })
    }

    // MARK: Helpers

    private static func hasSafePaths(_ operation: AffordanceFileOperation) -> Bool {
        switch operation {
        case .reveal(let path), .open(let path), .trash(let path), .createFolder(let path):
            return AffordancePathValidator.isSafePath(path)
        case .move(let from, let to):
            return AffordancePathValidator.isSafePath(from) && AffordancePathValidator.isSafePath(to)
        }
    }

    private static func isPlainWebURL(_ string: String) -> Bool {
        guard !string.unicodeScalars.contains(where: { scalar in
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator: return true
            default: return false
            }
        }) else { return false }
        guard let url = URL(string: string), let scheme = url.scheme?.lowercased() else { return false }
        return (scheme == "http" || scheme == "https") && url.host?.isEmpty == false
    }

    private static func resolveMenu(intent: AffordanceIntent, graph: AffordanceGraph) -> (command: AffordanceStep, key: AffordanceStep?)? {
        var item: MenuAffordance?
        if let path = intent.menuPath, !path.isEmpty {
            item = graph.menuItem(path: path)
            if item == nil, graph.lazySubmenu(containing: path) != nil {
                let risk = AffordanceRiskPolicy.classifyMenuItem(title: path.last ?? intent.name, path: path, shortcut: nil)
                let command = AffordanceStep(
                    tier: .menuCommand,
                    action: .menuCommand(path: path, itemID: nil, lazyUnindexed: true, indexedEnabled: true),
                    risk: risk
                )
                return (command, nil)
            }
        } else if !intent.name.isEmpty {
            let matches = graph.menuItems(titled: intent.name)
            if matches.count == 1 { item = matches[0] }
        }
        guard let item else { return nil }

        let risk = AffordanceRiskPolicy.classifyMenuItem(title: item.title, path: item.path, shortcut: item.shortcut?.chord)
        let command = AffordanceStep(
            tier: .menuCommand,
            action: .menuCommand(path: item.path, itemID: item.id, lazyUnindexed: false, indexedEnabled: item.enabled),
            risk: risk
        )
        var key: AffordanceStep?
        if item.enabled, let chord = item.shortcut?.chord {
            key = AffordanceStep(tier: .keyShortcut, action: .keyShortcut(chord: chord, pathHint: item.path), risk: risk)
        }
        return (command, key)
    }
}
