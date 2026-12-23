import CoreGraphics
import Foundation
import Testing
@testable import ZeusCore

@Suite struct MacToolsFixKeyboardTests {
    /// The old-style property list `hidutil` prints, where every number reads back as a string.
    @Test func userKeyMappingsPrintedByHidutilAreRead() throws {
        let printed = """
        (
                {
                HIDKeyboardModifierMappingDst = 30064771300;
                HIDKeyboardModifierMappingSrc = 30064771299;
            }
        )
        """
        #expect(HidKeyMapping.parse(Data(printed.utf8)) == [HidKeyMapping(source: 30064771299, destination: 30064771300)])
        #expect(HidKeyMapping.parse(Data("(null)\n".utf8)) == [])
        #expect(HidKeyMapping.parse(Data("(\n)\n".utf8)) == [])
    }

    @Test func mappingsThatCannotBeUnderstoodAreNotTreatedAsNone() {
        #expect(HidKeyMapping.parse(Data()) == nil)
        #expect(HidKeyMapping.parse(Data("hidutil: something went wrong".utf8)) == nil)
        #expect(HidKeyMapping.parse(Data("({ HIDKeyboardModifierMappingSrc = 1; })".utf8)) == nil)
    }
}

@Suite struct MacToolsFixCleanerTests {
    private func orphan(_ name: String) -> MaintenanceModels.CleanerCandidate {
        .init(category: .orphanContainer, name: name, path: "/h/Library/Containers/\(name)", bytes: 1, ageDays: 90)
    }

    @Test func aLiveAppsContainerIsNeverOfferedAsOrphaned() {
        let uuid = "0C9A2B4E-1111-2222-3333-444455556666"
        let unreadable = "1C9A2B4E-1111-2222-3333-444455556666"
        let kept = CleanerSafetyPolicy.orphans(
            [orphan("com.live.app"), orphan("com.live.app.share"), orphan(uuid), orphan(unreadable), orphan("com.gone.app")],
            containerID: { $0.hasSuffix(uuid) ? "com.live.ios" : nil },
            isInstalled: { ["com.live.app", "com.live.ios"].contains($0) })
        #expect(kept.map(\.name) == ["com.gone.app"])
    }

    @Test func selectAllLeavesOrphanedContainersUnticked() {
        let cache = MaintenanceModels.CleanerCandidate(category: .cache, name: "c", path: "/c", bytes: 1, ageDays: 90)
        #expect(CleanerSafetyPolicy.selectableByAll([cache, orphan("com.gone.app")]) == ["/c"])
    }

    @Test func aFolderInDailyUseIsNotOld() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("zeus-age-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        let now = Date()
        let old = now.addingTimeInterval(-90 * 86_400)
        var items: [MaintenanceModels.CleanerCandidate] = []
        for (name, fresh) in [("busy", true), ("idle", false)] {
            let dir = root.appendingPathComponent(name)
            let nested = dir.appendingPathComponent("a/b")
            try fm.createDirectory(at: nested, withIntermediateDirectories: true)
            let file = nested.appendingPathComponent("data")
            try Data("x".utf8).write(to: file)
            for url in [file, nested, nested.deletingLastPathComponent(), dir] {
                try fm.setAttributes([.modificationDate: fresh && url == file ? now : old], ofItemAtPath: url.path)
            }
            items.append(.init(category: .cache, name: name, path: dir.path, bytes: 1, ageDays: 90))
        }
        #expect(CleanerSafetyPolicy.untouched(items, minAgeDays: 30, now: now).map(\.name) == ["idle"])
        #expect(CleanerSafetyPolicy.untouched(items, minAgeDays: 0, now: now).count == 2)
    }

    @Test func aFolderThatCannotBeReadIsNotOld() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("zeus-locked-\(UUID().uuidString)")
        let locked = root.appendingPathComponent("cache/locked")
        try fm.createDirectory(at: locked, withIntermediateDirectories: true)
        let old = Date().addingTimeInterval(-90 * 86_400)
        for url in [locked, locked.deletingLastPathComponent()] {
            try fm.setAttributes([.modificationDate: old], ofItemAtPath: url.path)
        }
        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
        defer {
            try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked.path)
            try? fm.removeItem(at: root)
        }
        let item = MaintenanceModels.CleanerCandidate(
            category: .cache, name: "cache", path: locked.deletingLastPathComponent().path, bytes: 1, ageDays: 90)
        #expect(CleanerSafetyPolicy.untouched([item], minAgeDays: 30, now: Date()).isEmpty)
    }

    @Test func uninstallingAnAppLeavesItsSiblingsFilesAlone() {
        func item(_ name: String) -> MaintenanceModels.AppLeftoverItem {
            .init(bucket: "Preferences", name: name, path: "/p/\(name)", bytes: 1, ageDays: 1)
        }
        let kept = CleanerSafetyPolicy.leftovers(
            [item("com.g.Chrome.plist"), item("com.g.Chrome.canary.plist"), item("com.g.Chrome.canary.agent.plist"),
             item("com.g.Chrome.helper.plist"), item("Google Chrome")],
            uninstalling: "com.g.Chrome", otherInstalled: ["com.g.Chrome.canary", "com.other.app"])
        #expect(kept.map(\.name) == ["com.g.Chrome.plist", "com.g.Chrome.helper.plist", "Google Chrome"])
    }
}

@Suite struct MacToolsFixFinderTests {
    private func press(_ state: inout FinderCutPastePolicy.State, _ key: String, change: Int) -> FinderCutPastePolicy.ShortcutAction {
        state.handleKeyDown(enabled: true, frontmostBundleID: FinderCutPastePolicy.finderBundleID, focusedAXRole: nil,
                            keyCharacter: key, command: true, option: false, shift: false, control: false,
                            pasteboardChange: change)
    }

    @Test func aLaterCopyFromAMenuCancelsThePendingCut() {
        var state = FinderCutPastePolicy.State()
        #expect(press(&state, "x", change: 10) == .rewriteCutToCopy)
        state.noteCutLanded(11)
        #expect(press(&state, "v", change: 12) == .passThrough)
        #expect(!state.cutPending)
    }

    @Test func anUntouchedCutStillMoves() {
        var state = FinderCutPastePolicy.State()
        _ = press(&state, "x", change: 10)
        state.noteCutLanded(11)
        #expect(press(&state, "v", change: 11) == .rewritePasteToMove)
    }

    @Test func aCutThatCopiedNothingDoesNotMoveOlderFiles() {
        var state = FinderCutPastePolicy.State()
        _ = press(&state, "x", change: 10)
        #expect(press(&state, "v", change: 10) == .passThrough)
    }
}

@Suite struct MacToolsFixDisplayTests {
    @Test func theSecondOfTwoIdenticalMonitorsGetsItsOwnService() {
        #expect(DisplayPickPolicy.pick(matching: [0, 1], targetIndex: 1) == 1)
        #expect(DisplayPickPolicy.pick(matching: [2], targetIndex: 0) == 2)
        #expect(DisplayPickPolicy.pick(matching: [], targetIndex: 0) == nil)
    }

    @Test func shadesOfUnpluggedDisplaysAreStale() {
        #expect(DisplayPickPolicy.stale(shaded: [1, 7], online: [1, 2]) == [7])
    }

    @Test func settingsNeverStandTallerThanTheScreen() {
        let visible = CGRect(x: 0, y: 0, width: 1280, height: 695)
        let size = SettingsWindowPlacement.fittedSize(CGSize(width: 1080, height: 780), visible: visible,
                                                      topOffset: 0, notchBand: 32)
        let origin = SettingsWindowPlacement.origin(size: size, visible: visible, topOffset: 0, notchBand: 32)
        #expect(size.width == 1080 && size.height < 695)
        #expect(origin.y >= visible.minY)
    }

    @Test func settingsOpenOnTheScreenUnderThePointer() {
        let frames = [CGRect(x: 0, y: 0, width: 100, height: 100), CGRect(x: 100, y: 0, width: 100, height: 100)]
        #expect(SettingsWindowPlacement.screenIndex(of: CGPoint(x: 150, y: 50), frames: frames) == 1)
        #expect(SettingsWindowPlacement.screenIndex(of: CGPoint(x: 500, y: 50), frames: frames) == nil)
    }
}

@Suite struct MacToolsFixHelperTests {
    private let current = Data("junk \(FanHelperIdentity.marker(ownerUID: 501)) junk".utf8)

    @Test func anOlderHelperIsNeverAskedToDriveTheFans() throws {
        let older = Data("an older helper".utf8)
        let why = try #require(FanHelperIdentity.refusal(arguments: ["set-rpm", "0", "3000"], binary: older, ownerUID: 501))
        #expect(why.contains("Reinstall"))
        #expect(FanHelperIdentity.refusal(arguments: ["set-rpm", "0", "3000"], binary: nil, ownerUID: 501) != nil)
    }

    @Test func aCurrentHelperRunsOnlyForTheAccountThatInstalledIt() {
        #expect(FanHelperIdentity.refusal(arguments: ["set-rpm", "0", "3000"], binary: current, ownerUID: 501) == nil)
        #expect(FanHelperIdentity.refusal(arguments: ["set-rpm", "0", "3000"], binary: current, ownerUID: 502) != nil)
    }

    @Test func handingTheFansBackToMacOSIsAlwaysAllowed() {
        let older = Data("an older helper".utf8)
        #expect(FanHelperIdentity.refusal(arguments: ["set-auto-all"], binary: older, ownerUID: 501) == nil)
        #expect(FanHelperIdentity.refusal(arguments: ["set-auto", "1"], binary: older, ownerUID: 501) == nil)
    }
}

@Suite struct MacToolsFixVaultTests {
    private func vault(_ count: Int) throws -> URL {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("zeus-vault-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        for i in 0..<count {
            try Data("- [ ] quokka task \(i) #today\n".utf8).write(to: root.appendingPathComponent("n\(i).md"))
        }
        return root
    }

    @Test func aVaultOverSixHundredNotesIsReadInFull() throws {
        let root = try vault(700)
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(BrainRecall.search(vault: root, topic: "quokka", limit: 1000).count == 700)
        #expect(BrainToday.scan(root: root, limit: 1000).count == 700)
        #expect(!BrainRecall.isPartial(vault: root))
    }

    @Test func aPartialSearchSaysSo() throws {
        let root = try vault(5)
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(BrainRecall.isPartial(vault: root, maxFiles: 3))
        #expect(BrainToday.isPartial(root: root, maxFiles: 3))
        #expect(BrainRecall.spokenAnswer(vault: root, topic: "quokka", maxFiles: 3).contains("only searched"))
    }
}

@Suite struct MacToolsFixResearchTests {
    @Test func citedLinksAreLabelledAsNotChecked() {
        let parsed = ResearchReport.parse("SUMMARY: Yes.\nREPORT:\n## Sources\n- [A](https://example.com/a) a")
        let note = ResearchReport.markdown(question: "q", depth: .quick, parsed: parsed, engine: "Claude", date: Date())
        #expect(note.contains("Zeus has not checked"))
        let bare = ResearchReport.parse("SUMMARY: Yes.\nREPORT:\nNo links.")
        #expect(!ResearchReport.markdown(question: "q", depth: .quick, parsed: bare, engine: "Claude", date: Date())
            .contains("Zeus has not checked"))
    }
}
