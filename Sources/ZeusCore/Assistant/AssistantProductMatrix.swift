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
    /// `required` is the product. `golden-fixture` is a check, not the product.
    /// `void` and `hold` stay out of the build.
    public var requirement: String

    public init(id: String, capability: String, evidence: String, implementationPath: String,
                normalTest: String, failureTest: String, accessibilityTest: String, measurement: String,
                status: String, evidenceLink: String, referenceParity: String, execution: String,
                blocker: String, requirement: String) {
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
        self.requirement = requirement
    }
}

public struct AssistantProductRule: Codable, Equatable, Sendable {
    public var generalExplain: String
    public var generalExplainId: String
    public var generalExplainPath: String
    public var goldenFixtures: [String]
    public var softDigests: String
    public var softDigestId: String
    public var zeusDesk: String
    public var zeusDeskPull: Int
    public var note: String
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
    public var productRule: AssistantProductRule
    public var rows: [AssistantMatrixRow]
}

public enum AssistantProductMatrix {
    public static let statuses = ["not started", "implemented", "tested", "blocked", "unsupported"]
    public static let evidenceCategories = ["observed", "user-described", "proposed", "unmeasured"]
    public static let requirements = ["required", "golden-fixture", "hold", "void", "row"]
    public static let requiredIDs: [String] = (1...38).map { String(format: "F%02d", $0) }

    public static func load() throws -> AssistantMatrixDocument {
        guard let data = document.data(using: .utf8) else { throw AssistantMatrixError.undecodable }
        return try JSONDecoder().decode(AssistantMatrixDocument.self, from: data)
    }

    public static func problems(in document: AssistantMatrixDocument) -> [String] {
        var problems: [String] = []
        if document.schema != 1 { problems.append("schema") }
        let rule = document.productRule
        if rule.generalExplain != "required" || rule.generalExplainId != "REQ-EXPLAIN" {
            problems.append("general explain must be required")
        }
        if rule.goldenFixtures != ["F22", "F23"] { problems.append("golden fixtures") }
        if rule.softDigests != "void" || rule.softDigestId != "SEAM-SOFT-DIGEST" {
            problems.append("soft digests must be void")
        }
        if rule.zeusDesk != "hold" || rule.zeusDeskPull != 754 { problems.append("754 hold") }
        if rule.generalExplainPath.contains("Roadster") || rule.generalExplainPath.contains("ComposerOutline") {
            problems.append("general explain path is a fixture")
        }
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
            if !requirements.contains(row.requirement) { problems.append("\(row.id) requirement") }
            if row.requirement == "required"
                && (row.implementationPath.contains("Roadster") || row.implementationPath.contains("ComposerOutline")) {
                problems.append("\(row.id) fixture marked required")
            }
            if (row.id == "F22" || row.id == "F23") && row.requirement != "golden-fixture" {
                problems.append("\(row.id) golden fixture")
            }
            if row.id == "REQ-EXPLAIN" && (row.requirement != "required" || row.status == "unsupported") {
                problems.append("REQ-EXPLAIN requirement")
            }
            if row.id == "SEAM-SOFT-DIGEST" && (row.requirement != "void" || row.status != "unsupported") {
                problems.append("soft digest void")
            }
            if row.id == "SEAM-754" && (row.requirement != "hold" || row.status != "unsupported") {
                problems.append("754 hold")
            }
        }
        if !seen.contains("REQ-EXPLAIN") { problems.append("missing REQ-EXPLAIN") }
        if !seen.contains("SEAM-SOFT-DIGEST") { problems.append("missing soft digest") }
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
        if !document.note.contains("f808aa66") { problems.append("950 tip") }
        let boardNote = document.whiteboard.note
        if document.whiteboard.present
            || !boardNote.contains("954") || !boardNote.contains("956") || !boardNote.contains("957") {
            problems.append("whiteboard pulls")
        }
        for row in document.rows where row.evidenceLink.contains("/pull/950") {
            if row.execution != "main-module-present-not-rerun" {
                problems.append("\(row.id) 950 landing")
            }
            if row.status == "tested" || row.referenceParity != "unmeasured" {
                problems.append("\(row.id) 950 not re-run")
            }
        }
        if let roadster = document.rows.first(where: { $0.id == "SEAM-950" }) {
            if !roadster.blocker.contains("f808aa66") || !roadster.blocker.contains("stub-pending-voice-clock") {
                problems.append("SEAM-950 landing")
            }
        } else {
            problems.append("SEAM-950 landing")
        }
        if let board = document.rows.first(where: { $0.id == "SEAM-whiteboard" }) {
            if board.status != "not started" || board.execution != "absent"
                || !board.blocker.contains("954") || !board.blocker.contains("956") || !board.blocker.contains("957") {
                problems.append("whiteboard row")
            }
        } else {
            problems.append("whiteboard row")
        }
        return problems
    }
}

public enum AssistantMatrixError: Error, Equatable {
    case undecodable
}

/// Totos and any Mac host cannot satisfy this delivery record.
public enum AssistantProofHost {
    public static func isForbidden(hardware: String, operatingSystem: String) -> Bool {
        let blob = (hardware + " " + operatingSystem).lowercased()
        return blob.contains("totos") || blob.contains("mac")
    }
}

/// General explain is the required product. Roadster and Message Zeus prompts stay fixtures.
/// A CI row. A pass on Ubuntu is a Linux check. A Mac or Totos row is not delivery proof.
public struct AssistantCICheck: Equatable, Sendable {
    public var name: String
    public var state: String
    public var host: String

    public init(name: String, state: String, host: String) {
        self.name = name
        self.state = state
        self.host = host
    }
}

public enum AssistantCIRecord {
    public static let selfMerge = false

    public static func isLinuxPass(_ check: AssistantCICheck) -> Bool {
        guard check.state == "passed" else { return false }
        if AssistantProofHost.isForbidden(hardware: check.host, operatingSystem: "") { return false }
        let host = check.host.lowercased()
        return host.contains("linux") || host.contains("ubuntu")
    }

    public static func isDeliveryProof(_ check: AssistantCICheck) -> Bool {
        _ = check
        return false
    }
}

public enum AssistantExplainScope {
    public static func satisfiesRequiredExplain(_ request: String) -> Bool {
        let key = request.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let asks = key == "explain" || key.hasPrefix("explain ") || key.contains(" explain ")
        guard asks, key != "explain", key != "explain how" else { return false }
        if key.contains("roadster") || key.contains("message zeus") { return false }
        return true
    }
}
