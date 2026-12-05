import Foundation

public struct AssistantMatrixRow: Codable, Equatable, Sendable {
    public var id: String
    public var capability: String
    public var evidence: String
    public var implementationPath: String
    public var normalTest: String
    public var failureTest: String
    public var accessibilityTest: String
    public var measurement: String
    public var status: String
    public var evidenceLink: String
    public var referenceParity: String
    public var execution: String
    public var blocker: String

    public init(id: String, capability: String, evidence: String, implementationPath: String,
                normalTest: String, failureTest: String, accessibilityTest: String, measurement: String,
                status: String, evidenceLink: String, referenceParity: String, execution: String, blocker: String) {
        self.id = id
        self.capability = capability
        self.evidence = evidence
        self.implementationPath = implementationPath
        self.normalTest = normalTest
        self.failureTest = failureTest
        self.accessibilityTest = accessibilityTest
        self.measurement = measurement
        self.status = status
        self.evidenceLink = evidenceLink
        self.referenceParity = referenceParity
        self.execution = execution
        self.blocker = blocker
    }
}

public struct AssistantMatrixWhiteboard: Codable, Equatable, Sendable {
    public var present: Bool
    public var lookedFor: String
    public var note: String
}

public struct AssistantMatrixHold: Codable, Equatable, Sendable {
    public var pull: Int
    public var state: String
    public var note: String
}

public struct AssistantMatrixDocument: Codable, Equatable, Sendable {
    public var schema: Int
    public var note: String
    public var whiteboard: AssistantMatrixWhiteboard
    public var holds: [AssistantMatrixHold]
    public var rows: [AssistantMatrixRow]
}

public enum AssistantProductMatrix {
    public static let statuses = ["not started", "implemented", "tested", "blocked", "unsupported"]
    public static let evidenceCategories = ["observed", "user-described", "proposed", "unmeasured"]
    public static let requiredIDs: [String] = (1...38).map { String(format: "F%02d", $0) }

    public static func load() throws -> AssistantMatrixDocument {
        guard let data = document.data(using: .utf8) else { throw AssistantMatrixError.undecodable }
        return try JSONDecoder().decode(AssistantMatrixDocument.self, from: data)
    }

    public static func problems(in document: AssistantMatrixDocument) -> [String] {
        var problems: [String] = []
        if document.schema != 1 { problems.append("schema") }
        if document.whiteboard.present { problems.append("whiteboard marked present") }
        let holdPulls = Set(document.holds.map(\.pull))
        if !holdPulls.contains(754) || document.holds.first(where: { $0.pull == 754 })?.state != "hold" {
            problems.append("754 hold missing")
        }
        for pull in [944, 946] {
            if document.holds.first(where: { $0.pull == pull })?.state != "preserve" {
                problems.append("\(pull) preserve missing")
            }
        }
        var seen = Set<String>()
        for row in document.rows {
            if !seen.insert(row.id).inserted { problems.append("duplicate \(row.id)") }
            if !statuses.contains(row.status) || row.status == "matched" {
                problems.append("\(row.id) status")
            }
            if !evidenceCategories.contains(row.evidence) || row.evidence == "observed" {
                problems.append("\(row.id) evidence")
            }
            if row.referenceParity != "unmeasured" {
                problems.append("\(row.id) parity")
            }
            if row.status == "tested" && !row.execution.hasPrefix("this-branch") {
                problems.append("\(row.id) tested without this branch")
            }
            if row.capability.isEmpty || row.normalTest.isEmpty || row.failureTest.isEmpty
                || row.accessibilityTest.isEmpty || row.measurement.isEmpty
                || row.implementationPath.isEmpty || row.evidenceLink.isEmpty {
                problems.append("\(row.id) blank column")
            }
        }
        for id in requiredIDs where !seen.contains(id) {
            problems.append("missing \(id)")
        }
        if let parity = document.rows.first(where: { $0.id == "F38" }) {
            if parity.evidence != "unmeasured" || parity.status != "blocked" || parity.referenceParity != "unmeasured" {
                problems.append("F38 must stay unmeasured and blocked")
            }
        } else {
            problems.append("F38 must stay unmeasured and blocked")
        }
        let links = document.rows.map(\.evidenceLink).joined(separator: "\n")
        for pull in 947...952 where !links.contains("/pull/\(pull)") && !links.contains("PR \(pull)") {
            problems.append("missing sibling \(pull)")
        }
        return problems
    }
}

public enum AssistantMatrixError: Error, Equatable {
    case undecodable
}
