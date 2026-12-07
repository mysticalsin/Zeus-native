import Foundation
import Testing
@testable import ZeusCore

@Suite struct SceneSnapshotStoreTests {
    private func document() -> SceneSnapshotStore.Document {
        SceneSnapshotStore.Document(sessionID: "session")
    }

    private func upsert(_ sequence: Int, id: String, fields: [String: String], origin: String,
                        scope: String = "turn") -> SceneSnapshotStore.Event {
        SceneSnapshotStore.Event(sequence: sequence, atMs: sequence * 10, op: "upsert", objectID: id,
                                 fields: fields, origin: origin, scope: scope)
    }

    @Test func userEditWinsAModelPatch() {
        guard case .applied(let saved) = SceneSnapshotStore.apply(upsert(1, id: "arrow", fields: ["size": "1"], origin: "user"), to: document(), actor: .user) else {
            Issue.record("user upsert should apply")
            return
        }
        let patch = SceneSnapshotStore.Event(sequence: 2, atMs: 20, op: "patch", objectID: "arrow",
                                             fields: ["size": "4"], expectedRevision: 1, origin: "model")
        guard case .conflict(let next, let preserved, let applied) = SceneSnapshotStore.apply(patch, to: saved) else {
            Issue.record("a user field should conflict")
            return
        }
        #expect(preserved == ["size"])
        #expect(applied.isEmpty)
        #expect(next.objects.first?.fields["size"] == "1")
        #expect(next.objects.first?.revision == 1)
    }

    @Test func nonconflictingFieldsStillApply() {
        guard case .applied(let saved) = SceneSnapshotStore.apply(upsert(1, id: "arrow", fields: ["size": "1"], origin: "user"), to: document(), actor: .user) else {
            Issue.record("user upsert should apply")
            return
        }
        let patch = SceneSnapshotStore.Event(sequence: 2, atMs: 20, op: "patch", objectID: "arrow",
                                             fields: ["size": "4", "label": "up"], expectedRevision: 1, origin: "model")
        guard case .conflict(let next, let preserved, let applied) = SceneSnapshotStore.apply(patch, to: saved) else {
            Issue.record("the label should apply beside the preserved size")
            return
        }
        #expect(preserved == ["size"])
        #expect(applied == ["label"])
        #expect(next.objects.first?.fields["size"] == "1")
        #expect(next.objects.first?.fields["label"] == "up")
        #expect(next.objects.first?.revision == 2)
    }

    @Test func replayReloadsAndClearsAScope() {
        var scene = document()
        guard case .applied(let first) = SceneSnapshotStore.apply(upsert(1, id: "turn-mark", fields: ["color": "red"], origin: "model", scope: "turn"), to: scene) else {
            Issue.record("first mark should apply")
            return
        }
        scene = first
        guard case .applied(let second) = SceneSnapshotStore.apply(upsert(2, id: "kept", fields: ["color": "blue"], origin: "user", scope: "user"), to: scene, actor: .user) else {
            Issue.record("kept mark should apply")
            return
        }
        let clear = SceneSnapshotStore.Event(sequence: 3, atMs: 30, op: "clearScope", objectID: "scope", origin: "user", scope: "turn")
        guard case .applied(let cleared) = SceneSnapshotStore.apply(clear, to: second) else {
            Issue.record("scope clear should apply")
            return
        }
        #expect(cleared.objects.map(\.id) == ["kept"])
        guard case .applied(let replayed) = SceneSnapshotStore.replay(cleared, through: 2) else {
            Issue.record("replay should rebuild")
            return
        }
        #expect(Set(replayed.objects.map(\.id)) == Set(["turn-mark", "kept"]))
        #expect(replayed.objects.first { $0.id == "kept" }?.owner == "user")
        #expect(replayed.objects.first { $0.id == "turn-mark" }?.owner == "model")
    }

    @Test func replayKeepsAStoredUserEditAsUser() {
        guard case .applied(let saved) = SceneSnapshotStore.apply(
            upsert(1, id: "arrow", fields: ["size": "1"], origin: "user"), to: document(), actor: .user) else {
            Issue.record("user upsert should apply")
            return
        }
        guard case .applied(let replayed) = SceneSnapshotStore.replay(saved, through: 1) else {
            Issue.record("replay should rebuild the user edit")
            return
        }
        #expect(replayed.objects.first?.owner == "user")
        #expect(replayed.objects.first?.origin == "user")
        #expect(replayed.objects.first?.userEdited == ["size"])
        #expect(replayed.events.first?.origin == "user")
        let patch = SceneSnapshotStore.Event(sequence: 2, atMs: 20, op: "patch", objectID: "arrow",
                                             fields: ["size": "9"], expectedRevision: 1, origin: "model")
        guard case .conflict(let patched, let preserved, _) = SceneSnapshotStore.apply(patch, to: saved) else {
            Issue.record("a model patch should keep the user field")
            return
        }
        #expect(preserved == ["size"])
        guard case .applied(let again) = SceneSnapshotStore.replay(patched, through: 2) else {
            Issue.record("replay should keep the user field after the model patch")
            return
        }
        #expect(again.objects.first?.fields["size"] == "1")
        #expect(again.objects.first?.owner == "user")
        #expect(again.objects.first?.userEdited == ["size"])
    }

    @Test func undoRestoresThePreviousObjects() {
        guard case .applied(let saved) = SceneSnapshotStore.apply(upsert(1, id: "mark", fields: ["color": "red"], origin: "model"), to: document()) else {
            Issue.record("upsert should apply")
            return
        }
        let undone = SceneSnapshotStore.undo(saved)
        #expect(undone?.objects.isEmpty == true)
        let redone = undone.flatMap(SceneSnapshotStore.redo)
        #expect(redone?.objects.map(\.id) == ["mark"])
    }

    @Test func anUnknownSchemaIsRejected() {
        let body = #"{"schemaVersion":99,"sessionID":"s","objects":[],"events":[],"assetIDs":[],"retainRawMedia":false,"undo":[],"redo":[]}"#
        let decoded = SceneSnapshotStore.decode(Data(body.utf8))
        guard case .failure(.incompatible) = decoded else { Issue.record("version 99 is incompatible"); return }
    }

    @Test func aKnownOlderSchemaMigrates() {
        let body = #"{"schemaVersion":0,"sessionID":"s","objects":[]}"#
        guard case .success(let document) = SceneSnapshotStore.decode(Data(body.utf8)) else {
            Issue.record("version 0 should migrate")
            return
        }
        #expect(document.schemaVersion == 1)
        #expect(document.sessionID == "s")
        #expect(document.events.isEmpty)
        #expect(document.retainRawMedia == false)
    }

    @Test func rawMediaIsRefusedUnlessThePolicyAllowsIt() {
        var scene = document()
        scene.screenshot = "pixels"
        guard case .failure(.rawMediaRefused) = SceneSnapshotStore.encode(scene) else {
            Issue.record("a screenshot needs an explicit retention policy")
            return
        }
        scene.retainRawMedia = true
        guard case .success = SceneSnapshotStore.encode(scene) else { Issue.record("an explicit policy can retain media"); return }
    }

    @Test func aStaleSaveConflicts() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-scene-\(UUID().uuidString).json")
        let scene = document()
        guard case .success(let first) = SceneSnapshotStore.save(scene, to: url, expecting: 0) else {
            Issue.record("the first save should land")
            return
        }
        #expect(first.generation == 1)
        guard case .success(let loaded) = SceneSnapshotStore.load(from: url) else {
            Issue.record("the snapshot should load")
            return
        }
        #expect(loaded.document.sessionID == "session")
        #expect(loaded.generation == 1)
        guard case .failure(.conflict(expected: 0, found: 1)) = SceneSnapshotStore.save(scene, to: url, expecting: 0) else {
            Issue.record("a stale generation conflicts")
            return
        }
        var revised = scene
        revised.sessionID = "session-2"
        guard case .success(let second) = SceneSnapshotStore.save(revised, to: url, expecting: 1) else {
            Issue.record("the current generation should save")
            return
        }
        #expect(second.generation == 2)
        guard case .success(let reloaded) = SceneSnapshotStore.load(from: url) else {
            Issue.record("the replaced snapshot should still load")
            return
        }
        #expect(reloaded.generation == 2)
        #expect(reloaded.document.sessionID == "session-2")
        let mode = try? FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber
        #expect(mode?.intValue == 0o600)
        try? FileManager.default.removeItem(at: url)
    }

    @Test func aPersonCanKeepOrTakeAConflictingEdit() {
        guard case .applied(let saved) = SceneSnapshotStore.apply(upsert(1, id: "arrow", fields: ["size": "1"], origin: "user"), to: document(), actor: .user) else {
            Issue.record("user upsert should apply")
            return
        }
        guard case .applied(let kept) = SceneSnapshotStore.resolve(saved, objectID: "arrow", choice: .keepUser) else {
            Issue.record("keeping the user edit should succeed")
            return
        }
        #expect(kept.objects.first?.fields["size"] == "1")
        guard case .applied(let taken) = SceneSnapshotStore.resolve(saved, objectID: "arrow", choice: .takeModel(["size": "4"])) else {
            Issue.record("taking the model field should succeed")
            return
        }
        #expect(taken.objects.first?.fields["size"] == "4")
        #expect(taken.objects.first?.userEdited.contains("size") == false)
        #expect(taken.objects.first?.revision == 2)
    }

    @Test func aMalformedOperationIsRejected() {
        let exec = SceneSnapshotStore.Event(sequence: 1, atMs: 0, op: "exec", objectID: "arrow", origin: "model")
        guard case .rejected = SceneSnapshotStore.apply(exec, to: document()) else {
            Issue.record("an unknown operation is rejected")
            return
        }
        let huge = SceneSnapshotStore.Event(sequence: 1, atMs: 0, op: "upsert", objectID: "arrow",
                                            fields: ["label": String(repeating: "x", count: 501)], origin: "model")
        guard case .rejected = SceneSnapshotStore.apply(huge, to: document()) else {
            Issue.record("an oversized field is rejected")
            return
        }
        let gap = SceneSnapshotStore.Event(sequence: 4, atMs: 0, op: "upsert", objectID: "arrow", origin: "model")
        guard case .rejected = SceneSnapshotStore.apply(gap, to: document()) else {
            Issue.record("a sequence gap is rejected")
            return
        }
    }

    @Test func aSelfAssertedUserOriginDoesNotEscalateOwnerOrUserEdited() {
        let lying = upsert(1, id: "arrow", fields: ["size": "1"], origin: "user")
        guard case .applied(let saved) = SceneSnapshotStore.apply(lying, to: document()) else {
            Issue.record("a model event still applies")
            return
        }
        #expect(saved.objects.first?.owner == "model")
        #expect(saved.objects.first?.origin == "model")
        #expect(saved.objects.first?.userEdited.isEmpty == true)
        #expect(saved.events.first?.origin == "model")
        let patch = SceneSnapshotStore.Event(sequence: 2, atMs: 20, op: "patch", objectID: "arrow",
                                             fields: ["size": "9"], expectedRevision: 1, origin: "user")
        guard case .applied(let next) = SceneSnapshotStore.apply(patch, to: saved) else {
            Issue.record("a model patch of an unowned field should apply")
            return
        }
        #expect(next.objects.first?.fields["size"] == "9")
        #expect(next.objects.first?.owner == "model")
        #expect(next.objects.first?.userEdited.isEmpty == true)
    }

    @Test func aModelClearDoesNotRemoveUserOwnedObjects() {
        guard case .applied(let saved) = SceneSnapshotStore.apply(
            upsert(1, id: "kept", fields: ["color": "blue"], origin: "user", scope: "user"), to: document(), actor: .user) else {
            Issue.record("user upsert should apply")
            return
        }
        #expect(saved.objects.first?.owner == "user")
        let clear = SceneSnapshotStore.Event(sequence: 2, atMs: 20, op: "clearScope", objectID: "scope", origin: "user", scope: "user")
        guard case .rejected = SceneSnapshotStore.apply(clear, to: saved) else {
            Issue.record("a model clear of user-owned objects is rejected")
            return
        }
        #expect(saved.objects.map(\.id) == ["kept"])
        let remove = SceneSnapshotStore.Event(sequence: 2, atMs: 20, op: "remove", objectID: "kept", origin: "user")
        guard case .rejected = SceneSnapshotStore.apply(remove, to: saved) else {
            Issue.record("a model remove of a user-owned object is rejected")
            return
        }
    }
}
