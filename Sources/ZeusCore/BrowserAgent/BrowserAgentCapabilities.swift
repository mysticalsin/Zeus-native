import Foundation

// Clean-room native Zeus Browser Agent v2 capabilities:
// - Code-enforced Ask / Act / Dev modes and inline /ask, /act, /dev, /plan directives
// - Plan-before-Act approval models and pinned plan scratchpad
// - Bounded rolling context compaction for steps older than the verbatim tail
// - Seamless continuation after hitting the per-run step limit (capped at 150 total steps)
// - Value-free reusable workflow scrubber and 0600 atomic JSON store
// - Strict HTTPS-only scheduled page watch models, evaluator, and 0600 atomic JSON store
//
// Pure Foundation logic so ZeusCore compiles and runs identically across macOS, Linux, and Windows.

// MARK: Modes & Directives

/// Execution mode for a Browser Agent run, enforced deterministically in Swift code.
public enum BrowserAgentMode: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    /// Read-only inspection and reading: never clicks, types, selects, navigates, or submits.
    case ask
    /// Full browser interaction with Zeus's built-in safety and approval gates.
    case act
    /// Interaction plus read-only DOM/forms/tables/links/diagnostics inspection (`inspect`).
    case dev

    public var title: String {
        switch self {
        case .ask: "Ask"
        case .act: "Act"
        case .dev: "Dev"
        }
    }

    public var allowsMutation: Bool { self != .ask }

    /// Code-enforced op allowlist for this mode. The model never overrides this gate.
    public func allows(_ op: BrowserAgentOp) -> Bool {
        switch self {
        case .ask:
            switch op {
            case .extract, .scroll, .wait, .done, .blocked, .askUser:
                return true
            case .click, .type, .select, .back, .forward, .open, .switchTab, .inspect:
                return false
            }
        case .act:
            if case .inspect = op { return false }
            return true
        case .dev:
            return true
        }
    }

    /// Plain-English feedback fed back to the model when an op violates the current mode.
    public func refusal(for op: BrowserAgentOp) -> String? {
        guard !allows(op) else { return nil }
        if self == .ask {
            return "Ask mode is read-only, so \"\(op.name)\" isn't allowed. Use extract, scroll, wait, done, blocked, or ask_user."
        }
        if case .inspect = op {
            return "\"inspect\" is only available in Dev mode."
        }
        return "\"\(op.name)\" is not allowed in \(title) mode."
    }

    public static func parse(_ raw: String) -> BrowserAgentMode? {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "ask", "ask (read-only)", "readonly", "read-only": return .ask
        case "act": return .act
        case "dev", "developer": return .dev
        default: return nil
        }
    }
}

/// User preference in Settings › Features › Browser agent for selecting the default run mode.
public enum BrowserAgentModeSetting: String, Equatable, Sendable, CaseIterable {
    case auto = "Auto"
    case ask = "Ask (read-only)"
    case act = "Act"
    case dev = "Dev"

    public static var choices: [String] { allCases.map(\.rawValue) }

    public static func from(setting raw: String) -> BrowserAgentModeSetting {
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch normalized {
        case "ask", "ask (read-only)", "read-only": return .ask
        case "act": return .act
        case "dev", "developer": return .dev
        default: return .auto
        }
    }

    /// Resolves the active execution mode for `goal` when no explicit `/mode` or `--mode` override was given.
    public func resolve(goal: String) -> BrowserAgentMode {
        switch self {
        case .ask: return .ask
        case .act: return .act
        case .dev: return .dev
        case .auto: return Self.inferMode(for: goal)
        }
    }

    private static let actionVerbs: [String] = [
        "click", "press", "tap", "type", "enter", "fill", "submit", "buy", "purchase", "order",
        "book", "reserve", "send", "reply", "post", "publish", "delete", "remove", "cancel",
        "open", "go to", "navigate", "visit", "sign in", "log in", "login", "sign up", "register",
        "select", "choose", "pick", "download", "upload", "create", "add to cart", "checkout",
        "apply", "subscribe", "unsubscribe", "search for", "filter by", "sort by",
    ]

    private static let devPhrases: [String] = [
        "inspect dom", "inspect forms", "inspect form", "inspect table", "inspect tables",
        "inspect links", "page diagnostics", "dom structure", "broken links", "console errors",
        "html structure", "form fields", "accessibility landmarks",
    ]

    private static let interrogativePrefixes: [String] = [
        "what ", "what's ", "whats ", "who ", "when ", "where ", "why ",
        "is ", "are ", "does ", "summarize", "summarise", "explain",
        "read ", "extract ", "list ", "compare ", "tell me", "find out",
    ]

    private static let readOnlyPrefixes: [String] = interrogativePrefixes + ["how ", "do ", "can ", "check "]

    private static func inferMode(for goal: String) -> BrowserAgentMode {
        let trimmed = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .act }
        let lowered = trimmed.lowercased()
        let padded = BrowserAgentSafety.normalized(lowered)

        if devPhrases.contains(where: { BrowserAgentSafety.has(padded, $0) }) {
            return .dev
        }
        // Pure informational questions (e.g. "What is the cancel policy?") stay read-only in Ask mode
        // even when they mention a policy noun like "cancel" or "order".
        if interrogativePrefixes.contains(where: { lowered.hasPrefix($0) }) {
            return .ask
        }
        if actionVerbs.contains(where: { BrowserAgentSafety.has(padded, $0) }) {
            return .act
        }
        if lowered.hasSuffix("?") || readOnlyPrefixes.contains(where: { lowered.hasPrefix($0) }) {
            return .ask
        }
        return .act
    }
}

/// Leading slash directives parsed from a user goal: `/ask`, `/act`, `/dev`, `/plan`.
/// Combinable in any order (e.g. `/dev /plan audit the checkout form`).
public struct BrowserAgentDirective: Equatable, Sendable {
    public let goal: String
    public let modeOverride: BrowserAgentMode?
    public let forcePlan: Bool

    public init(goal: String, modeOverride: BrowserAgentMode? = nil, forcePlan: Bool = false) {
        self.goal = goal
        self.modeOverride = modeOverride
        self.forcePlan = forcePlan
    }

    public static func parse(_ raw: String) -> BrowserAgentDirective {
        var remaining = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var mode: BrowserAgentMode?
        var forcePlan = false

        while remaining.hasPrefix("/") {
            let splitIndex = remaining.firstIndex(where: { $0.isWhitespace }) ?? remaining.endIndex
            let token = String(remaining[..<splitIndex]).lowercased()
            let consumed: Bool
            switch token {
            case "/ask":
                mode = .ask
                consumed = true
            case "/act":
                mode = .act
                consumed = true
            case "/dev":
                mode = .dev
                consumed = true
            case "/plan":
                forcePlan = true
                consumed = true
            default:
                consumed = false
            }
            guard consumed else { break }
            remaining = String(remaining[splitIndex...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return BrowserAgentDirective(goal: remaining, modeOverride: mode, forcePlan: forcePlan)
    }
}

// MARK: Dev Inspection Topics

/// Read-only inspection topics supported by `inspect` in Dev mode.
public enum BrowserAgentInspectTopic: String, Codable, Equatable, Hashable, CaseIterable, Sendable {
    case structure
    case forms
    case tables
    case links
    case diagnostics

    public static func normalize(_ raw: String) -> BrowserAgentInspectTopic {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch cleaned {
        case "structure", "dom", "headings", "landmarks", "outline":
            return .structure
        case "forms", "form", "inputs", "fields":
            return .forms
        case "tables", "table", "grid":
            return .tables
        case "links", "link", "anchors":
            return .links
        case "diagnostics", "diagnostic", "diag", "meta", "perf", "errors", "status":
            return .diagnostics
        default:
            return .structure
        }
    }
}

// MARK: Plan Before Act

/// A short multi-step plan proposed by the model and approved by the user before mutating the page.
public struct BrowserAgentPlan: Codable, Equatable, Sendable {
    public static let maxSteps = 8

    public let summary: String
    public let steps: [String]

    public init(summary: String, steps: [String]) {
        let cleanSummary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSteps = steps
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .prefix(Self.maxSteps)
            .map { String($0.prefix(160)) }
        self.steps = Array(cleanSteps)
        if !cleanSummary.isEmpty {
            self.summary = String(cleanSummary.prefix(200))
        } else {
            self.summary = cleanSteps.first ?? ""
        }
    }

    public var isEmpty: Bool { summary.isEmpty && steps.isEmpty }

    /// Compact summary shown on Zeus's Notch approval card.
    public var approvalSummary: String {
        if steps.isEmpty {
            return summary.isEmpty ? "Run browser plan" : summary
        }
        let numbered = steps.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "; ")
        let prefix = "Plan (\(steps.count) \(steps.count == 1 ? "step" : "steps")): "
        let full = prefix + numbered
        return full.count <= 240 ? full : String(full.prefix(239)) + "…"
    }

    /// Pinned scratchpad block included in every step prompt after approval.
    public var promptBlock: String {
        var lines = ["Approved plan (follow in order and adapt only if the page differs):"]
        if !summary.isEmpty { lines.append("Summary: \(summary)") }
        for (idx, item) in steps.enumerated() {
            lines.append("\(idx + 1). \(item)")
        }
        return lines.joined(separator: "\n")
    }

    /// Parses either JSON (`{"summary":"...","steps":["..."]}`) or a numbered/bulleted fallback list.
    public static func parse(_ reply: String) -> BrowserAgentPlan? {
        if let open = reply.firstIndex(of: "{"),
           let end = ZeusTagParser.endOfJSONObject(in: reply[open...]),
           let data = String(reply[open..<end]).data(using: .utf8),
           let value = try? JSONDecoder().decode(JSONValue.self, from: data),
           case .object(let object) = value {
            let summary = object["summary"]?.stringValue ?? object["plan"]?.stringValue ?? ""
            let steps = object["steps"]?.arrayValue?.compactMap(\.stringValue) ?? []
            let plan = BrowserAgentPlan(summary: summary, steps: steps)
            if !plan.isEmpty { return plan }
        }

        // Fallback: numbered or bulleted plain text lines.
        var extractedSteps: [String] = []
        for rawLine in reply.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if let stripped = stripListPrefix(line), !stripped.isEmpty {
                extractedSteps.append(stripped)
            }
            if extractedSteps.count >= Self.maxSteps { break }
        }
        if !extractedSteps.isEmpty {
            return BrowserAgentPlan(summary: extractedSteps[0], steps: extractedSteps)
        }
        return nil
    }

    private static func stripListPrefix(_ line: String) -> String? {
        if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") {
            return String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
        }
        var idx = line.startIndex
        while idx < line.endIndex, line[idx].isNumber {
            idx = line.index(after: idx)
        }
        guard idx > line.startIndex, idx < line.endIndex,
              line[idx] == "." || line[idx] == ")" else { return nil }
        let afterPunct = line.index(after: idx)
        return String(line[afterPunct...]).trimmingCharacters(in: .whitespaces)
    }
}

// MARK: Smart Context Compaction

/// Compacts step history older than the verbatim `BrowserAgentPrompt.historyShown` window into a
/// bounded rolling summary so long runs keep visited-page and outcome context within token budgets.
public enum BrowserAgentContextCompactor {
    public static let defaultMaxChars = 900

    public static func summarize(earlier: [BrowserAgentRecord], maxChars: Int = defaultMaxChars) -> String? {
        guard !earlier.isEmpty else { return nil }
        let budget = max(64, maxChars)
        let firstStep = earlier.first?.step ?? 1
        let lastStep = earlier.last?.step ?? earlier.count

        // Unique visited host + path labels in chronological order (capped at 6).
        var visited: [String] = []
        for record in earlier {
            let pageLabel = compactURL(record.url)
            if !pageLabel.isEmpty, !visited.contains(pageLabel) {
                visited.append(pageLabel)
                if visited.count >= 6 { break }
            }
        }

        var header = "Steps \(firstStep)–\(lastStep) (\(earlier.count) compacted)"
        if !visited.isEmpty {
            header += " across \(visited.joined(separator: " → "))"
        }
        header += ": "

        // Condense individual step items, preferring the most recent compacted steps if tight.
        let items: [String] = earlier.map { record in
            let shortResult = compactResult(record.result)
            return "#\(record.step) \(record.op) (\(shortResult))"
        }

        var body = items.joined(separator: "; ")
        if header.count + body.count <= budget {
            return header + body
        }

        // Fit as many trailing items as possible inside the budget.
        let available = max(16, budget - header.count - 2)
        var kept: [String] = []
        var used = 0
        for item in items.reversed() {
            let cost = item.count + (kept.isEmpty ? 0 : 2)
            if used + cost > available { break }
            kept.append(item)
            used += cost
        }
        if kept.isEmpty {
            let clipped = String((header + body).prefix(budget - 1)) + "…"
            return clipped
        }
        body = "… " + kept.reversed().joined(separator: "; ")
        let assembled = header + body
        return assembled.count <= budget ? assembled : String(assembled.prefix(budget - 1)) + "…"
    }

    private static func compactURL(_ raw: String) -> String {
        guard let url = URL(string: raw), let host = url.host, !host.isEmpty else {
            return String(raw.prefix(40))
        }
        let path = url.path
        if path.isEmpty || path == "/" { return host }
        let combined = host + path
        return combined.count <= 48 ? combined : String(combined.prefix(47)) + "…"
    }

    private static func compactResult(_ result: String) -> String {
        let trimmed = result.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count <= 32 ? trimmed : String(trimmed.prefix(31)) + "…"
    }
}

// MARK: Continue After Step Limit

/// Captured state from a run that hit `.stepLimit`, allowing seamless continuation up to `maxTotalSteps`.
public struct BrowserAgentContinuation: Equatable, Sendable {
    public static let maxTotalSteps = 150

    public let goal: String
    public let mode: BrowserAgentMode
    public let approvedPlan: BrowserAgentPlan?
    public let history: [BrowserAgentRecord]
    public let stepsTaken: Int
    public let lastURL: String?
    /// What the paused run had been trusted with.
    public var guards = BrowserAgentGuardState()

    public init(goal: String, mode: BrowserAgentMode, approvedPlan: BrowserAgentPlan?,
                history: [BrowserAgentRecord], stepsTaken: Int, lastURL: String? = nil) {
        self.goal = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        self.mode = mode
        self.approvedPlan = approvedPlan
        self.history = history
        self.stepsTaken = max(0, stepsTaken)
        self.lastURL = lastURL
    }

    public var remainingAllowedSteps: Int {
        max(0, Self.maxTotalSteps - stepsTaken)
    }

    public var canContinue: Bool {
        remainingAllowedSteps > 0 && !goal.isEmpty
    }
}

// MARK: Value-Free Reusable Workflows

public enum BrowserAgentWorkflowError: Error, Equatable, LocalizedError, Sendable {
    case invalidName
    case emptyGoal
    case containsSensitiveData(String)
    case capacityExceeded
    case invalidImport(String)

    public var errorDescription: String? {
        switch self {
        case .invalidName: "Workflow needs a short name."
        case .emptyGoal: "Workflow needs a goal."
        case .containsSensitiveData(let detail): "Refused to save workflow: \(detail)"
        case .capacityExceeded: "You already have the maximum number of saved browser workflows (\(BrowserAgentWorkflowStore.maxWorkflows))."
        case .invalidImport(let detail): "Could not import browser workflows: \(detail)"
        }
    }
}

/// One scrubbed step inside a saved reusable browser workflow. Never holds literal typed values.
public struct BrowserAgentWorkflowStep: Codable, Equatable, Sendable {
    public let op: String
    public let urlHost: String
    public let placeholder: String?

    public init(op: String, urlHost: String, placeholder: String? = nil) {
        self.op = op
        self.urlHost = urlHost
        self.placeholder = placeholder
    }
}

/// A value-free, reusable browser workflow scrubbed of typed text, URL query strings, and sensitive tokens.
public struct BrowserAgentWorkflow: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public var name: String
    public var goalTemplate: String
    public var mode: BrowserAgentMode
    public var startURL: String?
    public var placeholders: [String]
    public var steps: [BrowserAgentWorkflowStep]
    public var createdAt: Date
    /// A model wrote the goal, so it names no site as the person's on a later run.
    public var modelWritten: Bool = true

    private enum CodingKeys: String, CodingKey {
        case id, name, goalTemplate, mode, startURL, placeholders, steps, createdAt, modelWritten
    }

    /// A file saved before the mark existed cannot say who wrote its goal, so it counts as model-written.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        goalTemplate = try values.decode(String.self, forKey: .goalTemplate)
        mode = try values.decode(BrowserAgentMode.self, forKey: .mode)
        startURL = try values.decodeIfPresent(String.self, forKey: .startURL)
        placeholders = try values.decode([String].self, forKey: .placeholders)
        steps = try values.decode([BrowserAgentWorkflowStep].self, forKey: .steps)
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        modelWritten = try values.decodeIfPresent(Bool.self, forKey: .modelWritten) ?? true
    }

    public init(id: String = UUID().uuidString, name: String, goalTemplate: String, mode: BrowserAgentMode = .act,
                startURL: String? = nil, placeholders: [String] = [], steps: [BrowserAgentWorkflowStep] = [],
                createdAt: Date = Date(), modelWritten: Bool = true) {
        self.modelWritten = modelWritten
        self.id = id
        self.name = name
        self.goalTemplate = goalTemplate
        self.mode = mode
        self.startURL = startURL
        self.placeholders = placeholders
        self.steps = steps
        self.createdAt = createdAt
    }

    /// Renders the workflow into a runnable goal prompt with optional placeholder values filled in.
    public func renderGoal(values: [String: String] = [:]) -> String {
        var rendered = goalTemplate
        for (key, value) in values {
            rendered = rendered.replacingOccurrences(of: "{{\(key)}}", with: value)
        }
        var lines = [rendered]
        if let startURL, !startURL.isEmpty {
            lines.append("Start page: \(startURL)")
        }
        if !steps.isEmpty {
            let guide = steps.prefix(12).enumerated().map { "\($0.offset + 1). \($0.element.op)" }.joined(separator: "; ")
            lines.append("Saved workflow outline (adapt to current page elements): \(guide)")
        }
        return lines.joined(separator: "\n")
    }

    /// The run that replays this workflow.
    public func loop(extra: String, extraIsThePersons: Bool, maxSteps: Int = BrowserAgentLoop.defaultMaxSteps,
                     mode: BrowserAgentMode = .act, planBeforeAct: Bool = false) -> BrowserAgentLoop {
        let goal = extra.isEmpty ? renderGoal() : "\(renderGoal())\nAdditional context: \(extra)"
        var loop = BrowserAgentLoop(goal: goal, maxSteps: maxSteps, mode: mode, planBeforeAct: planBeforeAct)
        // The outline and start page in `goal` came from a past run, not from the person: they name nothing.
        loop.guards.personWords = [modelWritten ? "" : goalTemplate, extraIsThePersons ? extra : ""].joined(separator: "\n")
        return loop
    }

    /// Creates a value-free workflow from a completed run, replacing every typed string with `{{input_N}}`
    /// and refusing any residual secret, card, IBAN, email, or phone number.
    public static func scrub(name rawName: String, goal rawGoal: String, mode: BrowserAgentMode,
                             history: [BrowserAgentRecord], now: Date = Date(),
                             modelWritten: Bool = true) -> Result<BrowserAgentWorkflow, BrowserAgentWorkflowError> {
        let name = String(rawName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        guard !name.isEmpty else { return .failure(.invalidName) }
        let goal = String(rawGoal.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500))
        guard !goal.isEmpty else { return .failure(.emptyGoal) }

        if let problem = sensitiveProblem(in: name) {
            return .failure(.containsSensitiveData("workflow name contains \(problem)"))
        }
        if let problem = sensitiveProblem(in: goal) {
            return .failure(.containsSensitiveData("goal contains \(problem)"))
        }
        let normalizedName = BrowserAgentSafety.normalized(name)
        if BrowserAgentSafety.sensitiveWords.contains(where: { BrowserAgentSafety.has(normalizedName, $0) }) {
            return .failure(.containsSensitiveData("workflow name references a sensitive credential field"))
        }

        var placeholders: [String] = []
        var scrubbedSteps: [BrowserAgentWorkflowStep] = []
        var inputCounter = 0

        let okHistory = history.filter { $0.result == "ok" }
        for record in okHistory {
            let host = URL(string: record.url)?.host ?? ""
            if record.op.hasPrefix("type(") {
                inputCounter += 1
                let placeholder = "input_\(inputCounter)"
                placeholders.append(placeholder)
                let scrubbedOp = scrubTypeOp(record.op, placeholder: placeholder)
                scrubbedSteps.append(BrowserAgentWorkflowStep(op: scrubbedOp, urlHost: host, placeholder: placeholder))
            } else if record.op.hasPrefix("open(") {
                let scrubbedOp = scrubOpenOp(record.op)
                scrubbedSteps.append(BrowserAgentWorkflowStep(op: scrubbedOp, urlHost: host))
            } else if record.op.hasPrefix("select(") {
                if sensitiveProblem(in: record.op) != nil {
                    inputCounter += 1
                    let placeholder = "input_\(inputCounter)"
                    placeholders.append(placeholder)
                    let scrubbedOp = scrubSelectOp(record.op, placeholder: placeholder)
                    scrubbedSteps.append(BrowserAgentWorkflowStep(op: scrubbedOp, urlHost: host, placeholder: placeholder))
                } else {
                    scrubbedSteps.append(BrowserAgentWorkflowStep(op: record.op, urlHost: host))
                }
            } else {
                if sensitiveProblem(in: record.op) != nil {
                    return .failure(.containsSensitiveData("step \(record.step) contains sensitive data"))
                }
                scrubbedSteps.append(BrowserAgentWorkflowStep(op: record.op, urlHost: host))
            }
        }

        let startURL = history.first.flatMap { sanitizeWorkflowURL($0.url) }
        let workflow = BrowserAgentWorkflow(
            name: name,
            goalTemplate: goal,
            mode: mode,
            startURL: startURL,
            placeholders: placeholders,
            steps: scrubbedSteps,
            createdAt: now,
            modelWritten: modelWritten
        )
        if let problem = validateSafe(workflow) {
            return .failure(.containsSensitiveData(problem))
        }
        return .success(workflow)
    }

    static func validateSafe(_ workflow: BrowserAgentWorkflow) -> String? {
        if let problem = sensitiveProblem(in: workflow.name) { return "name contains \(problem)" }
        let normalizedName = BrowserAgentSafety.normalized(workflow.name)
        if BrowserAgentSafety.sensitiveWords.contains(where: { BrowserAgentSafety.has(normalizedName, $0) }) {
            return "workflow name references a sensitive credential field"
        }
        if let problem = sensitiveProblem(in: workflow.goalTemplate) { return "goal contains \(problem)" }
        if let startURL = workflow.startURL {
            if let problem = sensitiveProblem(in: startURL) { return "start URL contains \(problem)" }
            if sanitizeWorkflowURL(startURL) != startURL { return "start URL contains query parameters or credentials" }
        }
        for step in workflow.steps {
            if let problem = sensitiveProblem(in: step.op) { return "step contains \(problem)" }
            let trimmedOp = step.op.trimmingCharacters(in: .whitespacesAndNewlines)
            let loweredOp = trimmedOp.lowercased()
            if loweredOp.hasPrefix("type(") && !isPlaceholderTypeOp(trimmedOp) {
                return "type step contains a raw literal instead of a {{placeholder}}"
            }
            if loweredOp.hasPrefix("open(") {
                let inner = String(trimmedOp.dropFirst("open(".count).dropLast(trimmedOp.hasSuffix(")") ? 1 : 0))
                if sanitizeWorkflowURL(inner) != inner {
                    return "open step URL contains query parameters or credentials"
                }
            }
        }
        return nil
    }

    private static func isPlaceholderTypeOp(_ op: String) -> Bool {
        // Must match type(<digits>,"{{<word>}}"[,submit]) with no extra literal characters.
        let lowered = op.lowercased()
        guard lowered.hasPrefix("type("), op.hasSuffix(")") else { return false }
        let inner = op.dropFirst("type(".count).dropLast()
        guard let comma = inner.firstIndex(of: ",") else { return false }
        let idxPart = inner[..<comma]
        guard !idxPart.isEmpty, idxPart.allSatisfy(\.isNumber) else { return false }
        var rest = inner[inner.index(after: comma)...]
        if rest.lowercased().hasSuffix(",submit") { rest = rest.dropLast(",submit".count) }
        guard rest.hasPrefix("\"{{"), rest.hasSuffix("}}\"") else { return false }
        let placeholder = rest.dropFirst(3).dropLast(3)
        return !placeholder.isEmpty && placeholder.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" }
    }

    private static let blockedFindingKinds: Set<SensitiveFinding.Kind> = [.card, .iban, .secret, .email, .phone]

    private static func sensitiveProblem(in text: String) -> String? {
        let findings = SensitiveInfoScanner.scan(text)
        if let blocked = findings.first(where: { blockedFindingKinds.contains($0.kind) }) {
            return blocked.kind.label.lowercased()
        }
        return nil
    }

    /// Rewrites `type(4,"some secret",submit)` -> `type(4,"{{input_1}}",submit)`.
    private static func scrubTypeOp(_ compact: String, placeholder: String) -> String {
        let inner = compact.dropFirst("type(".count).dropLast(compact.hasSuffix(")") ? 1 : 0)
        let indexPart = inner.prefix(while: { $0.isNumber })
        let hasSubmit = compact.hasSuffix(",submit)")
        let idx = indexPart.isEmpty ? "1" : String(indexPart)
        return "type(\(idx),\"{{\(placeholder)}}\"\(hasSubmit ? ",submit" : ""))"
    }

    /// Rewrites `select(4,"secret")` -> `select(4,"{{input_1}}")`.
    private static func scrubSelectOp(_ compact: String, placeholder: String) -> String {
        let inner = compact.dropFirst("select(".count).dropLast(compact.hasSuffix(")") ? 1 : 0)
        let indexPart = inner.prefix(while: { $0.isNumber })
        let idx = indexPart.isEmpty ? "1" : String(indexPart)
        return "select(\(idx),\"{{\(placeholder)}}\")"
    }

    /// Strips query strings, fragments, and credentials from `open(url)`.
    private static func scrubOpenOp(_ compact: String) -> String {
        let inner = String(compact.dropFirst("open(".count).dropLast(compact.hasSuffix(")") ? 1 : 0))
        if let cleaned = sanitizeWorkflowURL(inner) {
            return "open(\(cleaned))"
        }
        return "open(https://example.invalid)"
    }

    /// Keeps only `scheme://host[:port]/path` (http/https), dropping query, fragment, user, and password.
    public static func sanitizeWorkflowURL(_ raw: String) -> String? {
        guard var components = URLComponents(string: raw),
              let scheme = components.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = components.host, !host.isEmpty else { return nil }
        components.user = nil
        components.password = nil
        components.query = nil
        components.fragment = nil
        return components.string
    }
}

/// Atomic 0600 JSON persistence for saved browser workflows (capped at `maxWorkflows`).
public struct BrowserAgentWorkflowStore: Sendable {
    public static let maxWorkflows = 64
    public static let maxImportBytes = 512 * 1024

    public let fileURL: URL

    public init(fileURL: URL = ZeusPaths.supportDirectory.appendingPathComponent("browser-workflows.json")) {
        self.fileURL = fileURL
    }

    public func load() -> [BrowserAgentWorkflow] {
        guard let data = try? Data(contentsOf: fileURL),
              data.count <= Self.maxImportBytes,
              let items = try? Self.decoder().decode([BrowserAgentWorkflow].self, from: data) else { return [] }
        return Array(items.filter { BrowserAgentWorkflow.validateSafe($0) == nil }.prefix(Self.maxWorkflows))
    }

    @discardableResult
    public func save(_ workflow: BrowserAgentWorkflow) throws -> [BrowserAgentWorkflow] {
        if let problem = BrowserAgentWorkflow.validateSafe(workflow) {
            throw BrowserAgentWorkflowError.containsSensitiveData(problem)
        }
        var current = load()
        let key = workflow.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let existing = current.firstIndex(where: { $0.id == workflow.id || $0.name.lowercased() == key }) {
            current[existing] = workflow
        } else {
            guard current.count < Self.maxWorkflows else {
                throw BrowserAgentWorkflowError.capacityExceeded
            }
            current.append(workflow)
        }
        try writeAll(current)
        return current
    }

    @discardableResult
    public func remove(id: String) throws -> [BrowserAgentWorkflow] {
        var current = load()
        current.removeAll { $0.id == id }
        try writeAll(current)
        return current
    }

    public func clear() throws {
        try writeAll([])
    }

    public func find(named query: String) -> BrowserAgentWorkflow? {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return nil }
        let items = load()
        return items.first { $0.name.lowercased() == needle }
            ?? items.first { $0.name.lowercased().contains(needle) }
    }

    public func exportData() throws -> Data {
        try Self.encoder().encode(load())
    }

    @discardableResult
    public func importData(_ data: Data) throws -> [BrowserAgentWorkflow] {
        guard data.count <= Self.maxImportBytes else {
            throw BrowserAgentWorkflowError.invalidImport("file exceeds 512 KB limit")
        }
        let decoded: [BrowserAgentWorkflow]
        do {
            decoded = try Self.decoder().decode([BrowserAgentWorkflow].self, from: data)
        } catch {
            throw BrowserAgentWorkflowError.invalidImport("invalid JSON workflow format")
        }
        var current = load()
        for var workflow in decoded {
            let trimmedName = String(workflow.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
            let trimmedGoal = String(workflow.goalTemplate.trimmingCharacters(in: .whitespacesAndNewlines).prefix(500))
            guard !trimmedName.isEmpty, !trimmedGoal.isEmpty else {
                throw BrowserAgentWorkflowError.invalidImport("workflow is missing name or goal")
            }
            workflow.name = trimmedName
            workflow.goalTemplate = trimmedGoal
            // A file from outside cannot vouch for who wrote its goal.
            workflow.modelWritten = true
            if let problem = BrowserAgentWorkflow.validateSafe(workflow) {
                throw BrowserAgentWorkflowError.containsSensitiveData(problem)
            }
            if let start = workflow.startURL {
                workflow.startURL = BrowserAgentWorkflow.sanitizeWorkflowURL(start)
            }
            let key = workflow.name.lowercased()
            if let existing = current.firstIndex(where: { $0.name.lowercased() == key }) {
                current[existing] = workflow
            } else if current.count < Self.maxWorkflows {
                current.append(workflow)
            } else {
                throw BrowserAgentWorkflowError.capacityExceeded
            }
        }
        try writeAll(current)
        return current
    }

    private func writeAll(_ workflows: [BrowserAgentWorkflow]) throws {
        let data = try Self.encoder().encode(workflows)
        try BrowserAgentAtomicStore.write(data, to: fileURL)
    }

    private static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    private static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

// MARK: Opt-In Scheduled Page Watches

/// One read-only scheduled HTTPS page watch. Disabled by default and strictly validated against SSRF.
public struct BrowserPageWatch: Codable, Equatable, Identifiable, Sendable {
    public enum MatchMode: String, Codable, Equatable, CaseIterable, Sendable {
        /// Alert when normalized page text contains `needle` (case-insensitive).
        case contains
        /// Alert when normalized page text does NOT contain `needle` (case-insensitive).
        case missing
        /// Alert when the page text digest changes compared to the previous check (never on first baseline).
        case changed
    }

    public struct Evaluation: Equatable, Sendable {
        public let matched: Bool
        public let digest: String
        public let summary: String

        public init(matched: Bool, digest: String, summary: String) {
            self.matched = matched
            self.digest = digest
            self.summary = summary
        }
    }

    public static let minIntervalMinutes = 5
    public static let maxIntervalMinutes = 1_440
    public static let maxURLLength = 2_048

    public let id: String
    public var name: String
    public var url: String
    public var matchMode: MatchMode
    public var needle: String
    public var intervalMinutes: Int
    public var enabled: Bool
    public var lastCheckedAt: Date?
    public var lastDigest: String?
    public var lastTriggeredAt: Date?
    /// Whether the rule held at the last check.
    public var lastMatched: Bool?

    public init(id: String = UUID().uuidString, name: String, url: String, matchMode: MatchMode,
                needle: String = "", intervalMinutes: Int = 60, enabled: Bool = false,
                lastCheckedAt: Date? = nil, lastDigest: String? = nil, lastTriggeredAt: Date? = nil) {
        self.id = id
        self.name = name
        self.url = url
        self.matchMode = matchMode
        self.needle = needle
        self.intervalMinutes = min(max(intervalMinutes, Self.minIntervalMinutes), Self.maxIntervalMinutes)
        self.enabled = enabled
        self.lastCheckedAt = lastCheckedAt
        self.lastDigest = lastDigest
        self.lastTriggeredAt = lastTriggeredAt
    }

    /// Validated constructor that enforces strict HTTPS URL safety, non-empty name, and needle requirements.
    public static func make(id: String = UUID().uuidString, name: String, url: String, matchMode: MatchMode,
                            needle: String = "", intervalMinutes: Int = 60, enabled: Bool = false) -> BrowserPageWatch? {
        let cleanName = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        guard !cleanName.isEmpty, let safeURL = validatedURL(url) else { return nil }
        let cleanNeedle = String(needle.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        if (matchMode == .contains || matchMode == .missing), cleanNeedle.isEmpty { return nil }
        return BrowserPageWatch(id: id, name: cleanName, url: safeURL, matchMode: matchMode,
                                needle: cleanNeedle, intervalMinutes: intervalMinutes, enabled: enabled)
    }

    /// Strict HTTPS-only public URL check: rejects http, non-443 ports, credentials, trailing-dot/empty-label bypasses,
    /// cloud metadata hosts, IPv6 literals, shorthand/octal/hex IPv4, and private/loopback/reserved IP ranges.
    public static func validatedURL(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maxURLLength,
              let components = URLComponents(string: trimmed),
              components.scheme?.lowercased() == "https",
              components.port == nil || components.port == 443,
              components.user == nil, components.password == nil,
              let rawHost = components.host, !rawHost.isEmpty else { return nil }

        var host = rawHost.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        guard !host.contains(":") else { return nil }
        while host.hasSuffix(".") { host.removeLast() }
        guard !host.isEmpty, host.contains(".") else { return nil }

        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, labels.allSatisfy({ !$0.isEmpty }) else { return nil }

        let blockedSuffixes = [".localhost", ".local", ".internal", ".lan", ".home.arpa"]
        if host == "localhost" || host == "metadata.goog"
            || blockedSuffixes.contains(where: { host.hasSuffix($0) }) {
            return nil
        }
        if isNumericOrDisallowedIPHost(labels: labels) { return nil }
        return components.string
    }

    private static func isNumericOrDisallowedIPHost(labels: [Substring]) -> Bool {
        guard let last = labels.last else { return true }
        let lastIsNumeric = last.allSatisfy(\.isNumber)
            || (last.hasPrefix("0x") && last.count > 2 && last.dropFirst(2).allSatisfy(\.isHexDigit))
        guard lastIsNumeric else { return false }

        // Only canonical dotted-quad decimal IPv4 without leading zeros is accepted, and only if public unicast.
        guard labels.count == 4 else { return true }
        var octets: [Int] = []
        for label in labels {
            guard !label.isEmpty, label.allSatisfy(\.isNumber) else { return true }
            if label.count > 1 && label.hasPrefix("0") { return true }
            guard let val = Int(label), (0...255).contains(val) else { return true }
            octets.append(val)
        }
        let a = octets[0], b = octets[1], c = octets[2]
        if a == 0 || a == 10 || a == 127 || a >= 224 { return true }
        if a == 169 && b == 254 { return true }
        if a == 192 && b == 168 { return true }
        if a == 172 && (16...31).contains(b) { return true }
        if a == 100 && (64...127).contains(b) { return true }
        if a == 192 && b == 0 && (c == 0 || c == 2) { return true }
        if a == 198 && (b == 18 || b == 19) { return true }
        if a == 198 && b == 51 && c == 100 { return true }
        if a == 203 && b == 0 && c == 113 { return true }
        return false
    }

    public func isDue(now: Date) -> Bool {
        guard enabled else { return false }
        guard let lastCheckedAt else { return true }
        return now.timeIntervalSince(lastCheckedAt) >= TimeInterval(intervalMinutes * 60)
    }

    public func shouldAlert(_ evaluation: Evaluation) -> Bool {
        // "contains" and "missing" describe a state: say so when it starts, not at every check.
        evaluation.matched && (matchMode == .changed || lastMatched != true)
    }

    /// Pure deterministic evaluation of fetched page plain text against this watch's match rule.
    public func evaluate(pageText: String, previousDigest: String? = nil) -> Evaluation {
        let normalized = pageText
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        let digest = Self.fnv1aHex(normalized)
        let lowered = normalized.lowercased()
        let loweredNeedle = needle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        switch matchMode {
        case .contains:
            let hit = !loweredNeedle.isEmpty && lowered.contains(loweredNeedle)
            let summary = hit ? "Found \"\(needle)\" on \(name)" : "\"\(needle)\" not found on \(name)"
            return Evaluation(matched: hit, digest: digest, summary: summary)
        case .missing:
            let hit = !loweredNeedle.isEmpty && !lowered.contains(loweredNeedle)
            let summary = hit ? "\"\(needle)\" is no longer on \(name)" : "\"\(needle)\" is still present on \(name)"
            return Evaluation(matched: hit, digest: digest, summary: summary)
        case .changed:
            let baseline = previousDigest ?? lastDigest
            let hit = baseline != nil && baseline != digest
            let summary = hit ? "\(name) changed since the last check" : "\(name) is unchanged"
            return Evaluation(matched: hit, digest: digest, summary: summary)
        }
    }

    public static func fnv1aHex(_ text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        let hex = String(hash, radix: 16)
        return String(repeating: "0", count: max(0, 16 - hex.count)) + hex
    }
}

/// Atomic 0600 JSON persistence for scheduled page watches (capped at `maxWatches`).
public struct BrowserPageWatchStore: Sendable {
    public static let maxWatches = 20

    public let fileURL: URL

    public init(fileURL: URL = ZeusPaths.supportDirectory.appendingPathComponent("browser-page-watches.json")) {
        self.fileURL = fileURL
    }

    public func load() -> [BrowserPageWatch] {
        guard let data = try? Data(contentsOf: fileURL),
              let items = try? Self.decoder().decode([BrowserPageWatch].self, from: data) else { return [] }
        return items.compactMap { item in
            guard let safeURL = BrowserPageWatch.validatedURL(item.url) else { return nil }
            var clean = item
            clean.url = safeURL
            clean.intervalMinutes = min(max(item.intervalMinutes, BrowserPageWatch.minIntervalMinutes), BrowserPageWatch.maxIntervalMinutes)
            return clean
        }.prefix(Self.maxWatches).map { $0 }
    }

    public func save(_ watches: [BrowserPageWatch]) throws {
        let valid: [BrowserPageWatch] = watches.compactMap { watch in
            guard let safeURL = BrowserPageWatch.validatedURL(watch.url) else { return nil }
            var clean = watch
            clean.url = safeURL
            clean.intervalMinutes = min(max(watch.intervalMinutes, BrowserPageWatch.minIntervalMinutes), BrowserPageWatch.maxIntervalMinutes)
            return clean
        }
        let capped = Array(valid.prefix(Self.maxWatches))
        let data = try Self.encoder().encode(capped)
        try BrowserAgentAtomicStore.write(data, to: fileURL)
    }

    @discardableResult
    public func upsert(_ watch: BrowserPageWatch) throws -> [BrowserPageWatch] {
        guard BrowserPageWatch.validatedURL(watch.url) != nil else {
            throw BrowserAgentWorkflowError.invalidImport("Watch URL must be a valid public https:// address.")
        }
        var current = load()
        if let idx = current.firstIndex(where: { $0.id == watch.id }) {
            current[idx] = watch
        } else {
            guard current.count < Self.maxWatches else {
                throw BrowserAgentWorkflowError.capacityExceeded
            }
            current.append(watch)
        }
        try save(current)
        return current
    }

    @discardableResult
    public func remove(id: String) throws -> [BrowserPageWatch] {
        var current = load()
        current.removeAll { $0.id == id }
        try save(current)
        return current
    }

    public func clear() throws {
        try save([])
    }

    private static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    private static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

// MARK: Shared Atomic 0600 File Helper

enum BrowserAgentAtomicStore {
    static func write(_ data: Data, to fileURL: URL) throws {
        let manager = FileManager.default
        let directory = fileURL.deletingLastPathComponent()
        if !manager.fileExists(atPath: directory.path) {
            #if !os(Windows)
            try manager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            #else
            try manager.createDirectory(at: directory, withIntermediateDirectories: true)
            #endif
        }
        let tempURL = directory.appendingPathComponent(".\(fileURL.lastPathComponent).tmp.\(UUID().uuidString)")
        do {
            try data.write(to: tempURL, options: .atomic)
            #if !os(Windows)
            try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tempURL.path)
            #endif
            if manager.fileExists(atPath: fileURL.path) {
                _ = try manager.replaceItemAt(fileURL, withItemAt: tempURL)
            } else {
                try manager.moveItem(at: tempURL, to: fileURL)
            }
            #if !os(Windows)
            try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
            #endif
        } catch {
            try? manager.removeItem(at: tempURL)
            throw error
        }
    }
}
