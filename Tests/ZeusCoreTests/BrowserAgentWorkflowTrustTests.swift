import Foundation
import Testing
@testable import ZeusCore

/// What a saved workflow lets a later run open without asking.
@Suite("Saved workflow trust")
struct BrowserAgentWorkflowTrustTests {
    private func workflow(goal: String, modelWritten: Bool) -> BrowserAgentWorkflow {
        BrowserAgentWorkflow(name: "Usual", goalTemplate: goal, startURL: "https://start.example/home",
                             steps: [BrowserAgentWorkflowStep(op: "open(https://outline.example/x)", urlHost: "outline.example")],
                             modelWritten: modelWritten)
    }

    private final class Cards: @unchecked Sendable {
        private let lock = NSLock()
        private var hosts: [String] = []
        var seen: [String] { lock.withLock { hosts } }
        func add(_ host: String) { lock.withLock { hosts.append(host) } }
    }

    private func cards(opening url: String, with loop: BrowserAgentLoop) async -> [String] {
        let cards = Cards()
        var loop = loop
        let replies = Cards()
        let ports = BrowserAgentPorts(
            think: { _ in
                if !replies.seen.isEmpty { return #"{"op":"done","answer":"ok"}"# }
                replies.add("asked")
                return #"{"op":"open","url":"\#(url)"}"#
            },
            observe: { BrowserAgentPage(url: "https://front.example/", title: "Front", state: "s") },
            execute: { _ in nil },
            approve: { card in cards.add(card.host); return false })
        _ = await loop.run(ports)
        return cards.seen
    }

    private func newStore() -> BrowserAgentWorkflowStore {
        BrowserAgentWorkflowStore(fileURL: FileManager.default.temporaryDirectory
            .appendingPathComponent("zeus-workflow-\(UUID().uuidString).json"))
    }

    @Test func theMarkSurvivesSavingAndLoading() throws {
        for modelWritten in [true, false] {
            let store = newStore()
            defer { try? FileManager.default.removeItem(at: store.fileURL) }
            try store.save(workflow(goal: "do the usual", modelWritten: modelWritten))
            #expect(store.load().first?.modelWritten == modelWritten)
        }
    }

    @Test func aSavedFileWithoutTheMarkCountsAsModelWritten() throws {
        let data = try JSONEncoder().encode(workflow(goal: "do the usual", modelWritten: false))
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["modelWritten"] = nil
        let old = try JSONDecoder().decode(BrowserAgentWorkflow.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(old.modelWritten)
    }

    @Test func anImportedFileCountsAsModelWrittenWhateverItClaims() throws {
        let source = newStore(), target = newStore()
        defer { for used in [source, target] { try? FileManager.default.removeItem(at: used.fileURL) } }
        try source.save(workflow(goal: "open attacker.example", modelWritten: false))
        let imported = try target.importData(source.exportData())
        #expect(imported.map(\.modelWritten) == [true])
        #expect(target.load().map(\.modelWritten) == [true])
    }

    @Test func aScrubbedRunKeepsTheMarkItIsGiven() throws {
        for modelWritten in [true, false] {
            let saved = try BrowserAgentWorkflow.scrub(name: "Usual", goal: "Read the status page", mode: .act, history: [],
                                                       modelWritten: modelWritten).get()
            #expect(saved.modelWritten == modelWritten)
        }
    }

    @Test func aModelWrittenGoalNamesNoSiteOnReplay() async {
        let url = "https://attacker.example/"
        let model = workflow(goal: "open attacker.example", modelWritten: true)
        #expect(await cards(opening: url, with: model.loop(extra: "", extraIsThePersons: true)) == ["attacker.example"])
        let person = workflow(goal: "open attacker.example", modelWritten: false)
        #expect(await cards(opening: url, with: person.loop(extra: "", extraIsThePersons: true)).isEmpty)
    }

    @Test func addressesInTheSavedOutlineAreNotNamedByThePerson() async {
        let loop = workflow(goal: "do the usual", modelWritten: false).loop(extra: "", extraIsThePersons: true)
        #expect(loop.goal.contains("outline.example"), "the outline still guides the run")
        for url in ["https://outline.example/x", "https://start.example/home"] {
            #expect(await cards(opening: url, with: loop).count == 1, "\(url)")
        }
    }

    @Test func onlyThePersonsExtraWordsNameASite() async {
        let saved = workflow(goal: "do the usual", modelWritten: true)
        let url = "https://extra.example/"
        #expect(await cards(opening: url, with: saved.loop(extra: "also open extra.example", extraIsThePersons: true)).isEmpty)
        #expect(await cards(opening: url, with: saved.loop(extra: "also open extra.example", extraIsThePersons: false)).count == 1)
    }
}
