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

    @Test func aConflictCardNamesWhatStayedAndOffersKeepYours() {
        guard case .applied(let saved) = SceneSnapshotStore.apply(
            upsert(1, id: "arrow", fields: ["size": "1"], origin: "user"), to: document(), actor: .user) else {
            Issue.record("user upsert should apply")
            return
        }
        let patch = SceneSnapshotStore.Event(sequence: 2, atMs: 20, op: "patch", objectID: "arrow",
                                             fields: ["size": "4", "label": "up"], expectedRevision: 1, origin: "model")
        guard case .conflict(let next, let preserved, let applied) = SceneSnapshotStore.apply(patch, to: saved) else {
            Issue.record("the label should apply beside the preserved size")
            return
        }
        let card = PersistenceConflictCard.scene(objectID: "arrow", preserved: preserved, applied: applied,
                                                 kept: next.objects.first?.fields ?? [:],
                                                 suggested: ["size": "4", "label": "up"])
        #expect(card?.title == "Your edits to Arrow stayed")
        #expect(card?.detail == "Size stays \"1\". The suggestion for Size is \"4\". Label is now \"up\".")
        #expect(card?.primaryAction == PersistenceConflictCard.keepYours)
        #expect(card?.secondaryAction == PersistenceConflictCard.useSuggestion)
        #expect(card?.suggestedFields == ["size": "4"])
        #expect(card?.keyboardActions == ["Keep yours", "Use the suggestion"])
        #expect(card?.focusOrder.first == card?.title)
        #expect(card?.focusOrder.last == PersistenceConflictCard.useSuggestion)
        #expect(card?.voiceOverLabel == "Your edits to Arrow stayed. Size stays \"1\". The suggestion for Size is \"4\". Label is now \"up\". Keep yours. Use the suggestion.")
        #expect(card?.voiceOverLabel.contains("generation") == false)
        #expect(card?.voiceOverLabel.contains("schema") == false)
        #expect(card?.voiceOverLabel.lowercased().contains("model") == false)
        #expect(card?.ink == GuidancePrivacyLog.instructionInk)
        #expect(card?.paper == GuidancePrivacyLog.instructionPaper)
        #expect((card?.textContrast ?? 0) >= GuidancePrivacyLog.bodyContrastMinimum)
        #expect(card?.ink != GuidancePrivacyLog.markRed)
        #expect(card?.reduceMotion == PersistenceConflictCard.reduceMotionLine)
        #expect(next.objects.first?.fields["size"] == "1")
        guard case .applied(let kept) = SceneSnapshotStore.resolve(next, objectID: "arrow", choice: .keepUser) else {
            Issue.record("keeping the user edit should succeed")
            return
        }
        #expect(kept.objects.first?.fields["size"] == "1")
        guard let fields = card?.suggestedFields,
              case .applied(let taken) = SceneSnapshotStore.resolve(next, objectID: "arrow", choice: .takeModel(fields)) else {
            Issue.record("taking the shown suggestion should succeed")
            return
        }
        #expect(taken.objects.first?.fields["size"] == "4")
        #expect(PersistenceConflictCard.scene(objectID: "arrow", preserved: [], applied: ["label"],
                                              kept: ["label": "up"], suggested: [:]) == nil)
    }

    @Test func aPrivateSuggestionAndAStaleSaveStayOffTheCard() {
        guard case .applied(let saved) = SceneSnapshotStore.apply(
            upsert(1, id: "arrow", fields: ["size": "otp 4242"], origin: "user"), to: document(), actor: .user) else {
            Issue.record("user upsert should apply")
            return
        }
        let patch = SceneSnapshotStore.Event(sequence: 2, atMs: 20, op: "patch", objectID: "arrow",
                                             fields: ["size": "password hunter2"], expectedRevision: 1, origin: "model")
        guard case .conflict(let next, let preserved, let applied) = SceneSnapshotStore.apply(patch, to: saved) else {
            Issue.record("a private user field should conflict")
            return
        }
        let hidden = PersistenceConflictCard.scene(objectID: "arrow", preserved: preserved, applied: applied,
                                                   kept: next.objects.first?.fields ?? [:],
                                                   suggested: ["size": "password hunter2"])
        let spoken = hidden?.voiceOverLabel ?? ""
        #expect(hidden?.secondaryAction == nil)
        #expect(hidden?.suggestedFields.isEmpty == true)
        #expect(hidden?.primaryAction == PersistenceConflictCard.keepYours)
        #expect(spoken.contains("4242") == false)
        #expect(spoken.contains("hunter2") == false)
        #expect(spoken.contains("password") == false)
        #expect(spoken.contains("otp") == false)
        #expect(spoken.contains("stayed as you set it"))
        #expect(next.objects.first?.fields["size"] == "otp 4242")

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-scene-card-\(UUID().uuidString).json")
        guard case .success = SceneSnapshotStore.save(document(), to: url, expecting: 0) else {
            Issue.record("the first scene save should land")
            return
        }
        guard case .failure(.conflict(expected: 0, found: 1)) = SceneSnapshotStore.save(document(), to: url, expecting: 0) else {
            Issue.record("a stale scene generation conflicts")
            return
        }
        let scene = PersistenceConflictCard.file(record: .scene, expected: 0, found: 1)
        let later = PersistenceConflictCard.file(record: .scene, expected: 4, found: 9)
        #expect(scene == later)
        #expect(scene?.title == PersistenceConflictCard.fileTitle)
        #expect(scene?.detail == "The scene already on this Mac was left as it is.")
        #expect(scene?.primaryAction == PersistenceConflictCard.keepSavedCopy)
        #expect(scene?.secondaryAction == nil)
        #expect(scene?.voiceOverLabel.contains("did not replace") == true)
        #expect(scene?.voiceOverLabel.contains("left as it is") == true)
        #expect(scene?.voiceOverLabel.contains("0") == false)
        #expect(scene?.voiceOverLabel.contains("1") == false)
        #expect(PersistenceConflictCard.file(record: .scene, expected: 1, found: 1) == nil)
        guard case .success(let reloaded) = SceneSnapshotStore.load(from: url) else {
            Issue.record("the stale save should have left the file")
            return
        }
        #expect(reloaded.generation == 1)
        try? FileManager.default.removeItem(at: url)

        let jobsURL = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-jobs-card-\(UUID().uuidString).json")
        let job = AssistantJobLedger.Job(goal: "Note the arrow", scope: "scene", idempotencyKey: "once")
        guard case .success = AssistantJobLedger.save([job], to: jobsURL, expecting: 0) else {
            Issue.record("the first jobs save should land")
            return
        }
        guard case .failure(.conflict(expected: 0, found: 1)) = AssistantJobLedger.save([job], to: jobsURL, expecting: 0) else {
            Issue.record("a stale jobs generation conflicts")
            return
        }
        let jobs = PersistenceConflictCard.file(record: .jobs, expected: 0, found: 1)
        #expect(jobs?.title == scene?.title)
        #expect(jobs?.primaryAction == scene?.primaryAction)
        #expect(jobs?.detail == "The saved work already on this Mac was left as it is.")
        #expect(jobs?.detail != scene?.detail)
        #expect(jobs?.voiceOverLabel.contains("did not replace") == true)
        #expect(jobs?.voiceOverLabel.contains("was replaced") == false)
        guard case .success(let loadedJobs) = AssistantJobLedger.load(from: jobsURL) else {
            Issue.record("the stale jobs save should have left the file")
            return
        }
        #expect(loadedJobs.generation == 1)
        #expect(loadedJobs.jobs.first?.goal == "Note the arrow")
        try? FileManager.default.removeItem(at: jobsURL)
    }
}
