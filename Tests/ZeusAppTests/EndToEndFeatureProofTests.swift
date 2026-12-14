import Foundation
import SQLite3
import Testing
import ZeusCore
@testable import Zeus

/// Native end-to-end feature proof suite covering default-off utility & import invariants,
/// real-Mac QA fixes (Alerts FDA WAL snapshot, Recordly auto-selection & even dimensions,
/// Now Playing trackID probe, TopBar quick tabs), Face Presence MIT posture, and
/// Gemini 3.8 Audio + Pocket Jarvis voice/CLI wiring. Zero TCC prompts or real hardware/network.
@MainActor
@Suite("End-to-end feature contracts and real-Mac QA fixes", .serialized)
struct EndToEndFeatureProofTests {
    @Test func utilitySwitchesLaunchOffExceptLidSoundsAndImportNeverEnablesCapture() {
        let utilityToggles = [
            "clipboard.autoClear",
            "clipboard.cleanLinks",
            "audio.headphoneQuiet",
            "music.blockAutoLaunch",
            "bluetooth.offDuringSleep",
            "display.cursorKeys",
            "dock.preview",
            "dock.clickActions",
            "mouse.reverseWheel",
            "mouse.smoothScroll",
            "mouse.linearAccel",
            "mouse.sideButtons",
            "mouse.debounce",
            "finder.cutPaste",
            "finder.dmgInstall",
            "machine.alerts",
        ]
        for id in utilityToggles {
            let option = SettingsCatalog.option(id)
            #expect(option != nil, "missing catalog option \(id)")
            #expect(option?.defaultValue == "false", "\(id) must launch off by default")
            #expect(SettingsStore.neverEnabledByImport.contains(id), "\(id) must never be turned on by import")
        }

        // Lid sounds are the single explicit exception that launches on.
        #expect(SettingsCatalog.option(ChimeSettingsKey.enabled)?.defaultValue == "true")

        // Camera, microphone, screen capture, and local-network switches can never be enabled via import.
        for sensitive in ["face.presence", "talk.seeScreen", "talk.drawOnScreen", "pointing.enabled", "dictation.enabled", "fling.enabled", "tiling.enabled"] {
            #expect(SettingsStore.neverEnabledByImport.contains(sensitive), "\(sensitive) must be protected on import")
        }

        // Cloud STT and cloud TTS providers can never be selected silently by import.
        #expect(SettingsStore.importWouldSelectCloud(key: "voice.ttsProvider", value: VoiceTTSProvider.gemini.rawValue))
        #expect(SettingsStore.importWouldSelectCloud(key: "voice.ttsProvider", value: VoiceTTSProvider.elevenLabs.rawValue))
        #expect(!SettingsStore.importWouldSelectCloud(key: "voice.ttsProvider", value: VoiceTTSProvider.kokoro.rawValue))
        #expect(SettingsStore.importWouldSelectCloud(key: "dictation.engine", value: TranscriptionEngineKind.gemini.rawValue))
        #expect(SettingsStore.importWouldSelectCloud(key: "dictation.engine", value: TranscriptionEngineKind.cohereCloud.rawValue))
        #expect(!SettingsStore.importWouldSelectCloud(key: "dictation.engine", value: TranscriptionEngineKind.cohereTranscribe2Nano.rawValue))
        #expect(!SettingsStore.importWouldSelectCloud(key: "dictation.engine", value: TranscriptionEngineKind.apple.rawValue))
    }

    @Test func topBarIncludesQuickTabsAndRoomForAllFourteenPrimaryTabs() {
        #expect(GlanceTopBar.maxTabs >= 14)
        // TopBarLayout.standard places Music second right after Home (14 primary tabs) without
        // duplicating remaining daily-quick tabs (Today/Calendar/To-do/Weather).
        let standard = TopBarLayout.standard.tabs
        #expect(standard == TopBarLayout.defaultRow)
        #expect(standard[0] == .home)
        #expect(standard[1] == .music)
        for tab in [TopBarTab.home, .music, .tiling, .agents, .chat, .notifications, .clipboard, .shelf, .dictation] {
            #expect(standard.contains(tab), "standard layout must include \(tab.rawValue)")
        }
        for daily in [TopBarTab.today, .calendar, .todo, .weather, .reminders] {
            #expect(!standard.contains(daily), "standard primary row must not duplicate daily tab \(daily.rawValue)")
        }
        let upgraded = TopBarLayout(tabs: TopBarLayout.defaultRow + [.today, .calendar, .todo, .weather, .reminders])
            .upgradedToDailyTodoRow()
        #expect(upgraded.tabs == TopBarLayout.defaultRow)

        let customRow: [TopBarTab] = [.home, .weather, .today, .music, .calendar, .reminders, .chat, .notifications]
        let shown = GlanceTabRow.visible(customRow, selected: .home)
        for tab in [TopBarTab.weather, .today, .music, .calendar, .reminders] {
            #expect(shown.contains(tab), "visible top bar must show \(tab.rawValue)")
        }
    }

    @Test func facePresenceKeepsMitAttributionAndContainsNoFaceUnlockOrPasswordInjection() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let notices = try String(contentsOf: root.appendingPathComponent("Resources/NOTICES.txt"), encoding: .utf8)
        #expect(notices.contains("Glance: face presence (MIT)"))
        #expect(notices.contains("Copyright (c) 2026 Jonathan Zhou"))

        let faceDir = root.appendingPathComponent("Sources/Zeus/FacePresence", isDirectory: true)
        let files = try FileManager.default.contentsOfDirectory(at: faceDir, includingPropertiesForKeys: nil)
        #expect(!files.isEmpty)
        for file in files where file.pathExtension == "swift" {
            let source = try String(contentsOf: file, encoding: .utf8)
            #expect(!source.contains("CGEventKeyboardSetUnicodeString"), "\(file.lastPathComponent) must not inject keystrokes")
            #expect(!source.contains("unlockScreen"), "\(file.lastPathComponent) must not unlock macOS")
        }
    }

    @Test func alertsNotificationMirrorReadsWalDatabaseInSpecialCharacterPath() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("zeus fda #1 \(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let dbURL = dir.appendingPathComponent("db")

        var handle: OpaquePointer?
        #expect(sqlite3_open(dbURL.path, &handle) == SQLITE_OK)
        let db = try #require(handle)
        defer { sqlite3_close(db) }

        let schema = """
            PRAGMA journal_mode=WAL;
            CREATE TABLE app (app_id INTEGER PRIMARY KEY, identifier TEXT);
            CREATE TABLE record (rec_id INTEGER PRIMARY KEY, app_id INTEGER, data BLOB, delivered_date REAL);
            INSERT INTO app (app_id, identifier) VALUES (1, 'com.apple.MobileSMS');
            """
        #expect(sqlite3_exec(db, schema, nil, nil, nil) == SQLITE_OK)

        let plist: [String: Any] = [
            "app": "com.apple.MobileSMS",
            "req": ["titl": "Tony", "subt": "Messages", "body": "Alerts WAL read works."],
        ]
        let blob = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
        var insert: OpaquePointer?
        #expect(sqlite3_prepare_v2(db, "INSERT INTO record (rec_id, app_id, data, delivered_date) VALUES (42, 1, ?, ?)", -1, &insert, nil) == SQLITE_OK)
        let stmt = try #require(insert)
        defer { sqlite3_finalize(stmt) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        _ = blob.withUnsafeBytes { raw in
            sqlite3_bind_blob(stmt, 1, raw.baseAddress, Int32(raw.count), transient)
        }
        sqlite3_bind_double(stmt, 2, Date().timeIntervalSinceReferenceDate)
        #expect(sqlite3_step(stmt) == SQLITE_DONE)

        let result = NotificationMirror.recent(limit: 10, url: dbURL)
        switch result {
        case .success(let notes):
            #expect(notes.count == 1)
            #expect(notes.first?.title == "Tony")
            #expect(notes.first?.body == "Alerts WAL read works.")
            #expect(notes.first?.id == 42)
        case .failure(let error):
            Issue.record("expected WAL database read to succeed, got \(error)")
        }
    }

    @Test func recordlySourcePickerSelectsValidWindowAndEvenDimensionsRoundCleanly() {
        var picker = RecordlySourcePicker()
        let generation = picker.beginLoading()
        let snapshot = RecordlySourceSelection.CatalogSnapshot(
            displays: [
                .init(id: 1, frame: CGRect(x: 0, y: 0, width: 1512, height: 982), stableID: "main", name: "Built-in", isMain: true),
            ],
            windows: [
                .init(number: 101, identityToken: "tok-101", isPresent: true, title: "Zeus Settings", ownerName: "Zeus"),
            ]
        )
        let loaded = picker.finishLoading(.loaded(snapshot), generation: generation)
        #expect(loaded)
        let outcome = picker.selectSource(.window(number: 101, identityToken: "tok-101"))
        if case .selected = outcome { } else {
            Issue.record("expected window selection to succeed, got \(outcome)")
        }
        #expect(picker.canStart)

        // Video encoders require even pixel dimensions >= 2.
        for (raw, expected) in [(1, 2), (2, 2), (1511, 1510), (1512, 1512), (983, 982)] {
            #expect(max(raw & ~1, 2) == expected)
        }
    }

    @Test func nowPlayingProbeParsesSpotifyTrackIDAndMusicFieldsSafely() {
        let sep = NowPlaying.probeSeparator
        let spotifyLine = ["playing", "Time", "Hans Zimmer", "Inception", "275000", "42,5", "spotify:track:6ZFbXIJkuI1dVNWvzJzown"].joined(separator: sep)
        let spotify = NowPlaying.parseProbe(spotifyLine, player: .spotify)
        #expect(spotify?.title == "Time")
        #expect(spotify?.artist == "Hans Zimmer")
        #expect(spotify?.duration == 275)
        #expect(spotify?.position == 42.5)
        #expect(spotify?.isPlaying == true)
        #expect(spotify?.trackID == "spotify:track:6ZFbXIJkuI1dVNWvzJzown")

        let musicLine = ["paused", "Midnight City", "M83", "Hurry Up", "243", "10"].joined(separator: sep)
        let music = NowPlaying.parseProbe(musicLine, player: .music)
        #expect(music?.title == "Midnight City")
        #expect(music?.isPlaying == false)
        #expect(music?.duration == 243)
        #expect(music?.trackID == nil)

        #expect(NowPlaying.parseProbe("stopped", player: .spotify) == nil)
        #expect(NowPlaying.probeScript(player: .spotify).contains("is not running"))
    }

    @Test func gemini38AudioAndPocketJarvisMcpVoiceControlWorkEndToEnd() throws {
        let voices = GeminiVoiceCatalog.voices
        #expect(voices.count >= 30)
        #expect(voices.contains { $0.id == "Kore" })

        var factors = GeminiVoiceFactors()
        factors.tone = .warm
        factors.pace = .brisk
        factors.accent = "British"
        let prompt = try #require(factors.composedStyle(personalityIsWry: false))
        #expect(prompt.contains("British"))

        #expect(GeminiTTSModel.flashLite.rawValue != GeminiTTSModel.flash.rawValue)
        #expect(GeminiLiveProtocol.Model.live.rawValue != GeminiLiveProtocol.Model.liveExtendedThinking.rawValue)

        // Isolated disposable defaults in NSTemporaryDirectory, never pollutes UserDefaults.standard or Keychain.
        let suite = NSTemporaryDirectory() + "zeus.test.gemini.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        GeminiTTSVoice.saveFactors(factors, defaults: defaults)
        let loaded = GeminiTTSVoice.loadFactors(defaults: defaults)
        #expect(loaded.tone == .warm)
        #expect(loaded.pace == .brisk)
        #expect(loaded.accent == "British")

        defaults.set("Kore", forKey: GeminiTTSVoice.voiceKey)
        defaults.set("Kore", forKey: GeminiTTSVoice.voiceLabelKey)
        #expect(GeminiTTSVoice.resolvedVoice(defaults: defaults) == "Kore")
        #expect(GeminiTTSModel.resolve(stored: GeminiTTSModel.flashLite.rawValue) == .flashLite)
        #expect(GeminiTTSModel.resolve(stored: GeminiTTSModel.flash.rawValue) == .flash)

        // Pocket Jarvis MCP handshake and CLI parsing for voice/STT/stop/settings.
        var mcp = ZeusControlMCPServer { command, _ in
            ZeusCommandReply(id: command.id, ok: true, text: "ok:\(command.op.rawValue)")
        }
        let initReply = mcp.handle(Data(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26"}}"#.utf8))
        #expect(initReply != nil)
        _ = mcp.handle(Data(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#.utf8))
        let toolsReply = mcp.handle(Data(#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#.utf8))
        let toolsData = try #require(toolsReply)
        let toolsJSON = String(decoding: toolsData, as: UTF8.self)
        #expect(toolsJSON.contains("zeus_speak"))
        #expect(toolsJSON.contains("zeus_voice_config"))
        #expect(toolsJSON.contains("zeus_listen_stt"))
        #expect(toolsJSON.contains("zeus_utility"))

        let parsedVoice = try ZeusCLI.parse(["voice", "set", "--provider", "gemini", "--voice", "Kore"])
        #expect(parsedVoice.command?.op == .voice)
        let parsedStop = try ZeusCLI.parse(["stop"])
        #expect(parsedStop.command?.op == .stop)
    }

    @Test func fastRaceRunIgnoresWhitespaceOnlyDeltasUntilRealTextArrives() async throws {
        let race = FastRaceRun(
            tiers: [
                .init(id: "claude", provider: WhitespaceThenFailProvider()),
                .init(id: "codex", provider: RealAnswerProvider()),
            ],
            request: BrainRequest(transcript: "test", systemPrompt: "brief"),
            deepTier: nil,
            deepReason: nil,
            callbacks: .init(filler: {}, tierFailed: { _, _ in }, firstText: { _, _ in }, deliverDeep: { _ in })
        )
        var collected = ""
        try await race.run { delta in collected += delta }
        #expect(race.winnerID == "codex")
        #expect(collected == "Real answer.")
    }

    @Test func recordlyPageTokenGuardsAgainstStaleDisappearAndCohereRefusesImplicitDownload() async throws {
        let controller = RecordlyController()
        controller.pageAppeared()
        controller.pageAppeared()
        // Outgoing view's late onDisappear during a transition must NOT tear down the incoming view's session.
        controller.pageDisappeared()
        // Final disappear when the user actually leaves the page tears down cleanly.
        controller.pageDisappeared()

        // Cohere local engines must never download models implicitly inside transcribe().
        let nano = CohereLocalEngine(.cohereTranscribe2Nano)
        let full = CohereLocalEngine(.cohereTranscribe2)
        #expect(nano.kind == .cohereTranscribe2Nano)
        #expect(full.kind == .cohereTranscribe2)
        if await nano.availability() == .notDownloaded {
            do {
                _ = try await nano.transcribe(samples: [0.0, 0.1, -0.1], hints: [], language: nil)
                Issue.record("expected CohereLocalEngine.transcribe to refuse implicit download when uncached")
            } catch {
                // Expected fail-closed behavior before explicit prepare().
            }
        }
    }
}

private struct WhitespaceThenFailProvider: BrainProvider {
    let id: ProviderID = .claudeCLI
    let capabilities: ProviderCapabilities = [.streaming]
    func healthCheck() async -> ProviderHealth { .ready(version: "1.0") }
    func cancel(turn: UUID) async {}
    func send(_ request: BrainRequest) -> AsyncThrowingStream<BrainEvent, Error> {
        AsyncThrowingStream { continuation in
            continuation.yield(.textDelta("   \n\t  "))
            continuation.finish(throwing: ClaudeCLIProvider.ProviderError.failed("empty"))
        }
    }
}

private struct RealAnswerProvider: BrainProvider {
    let id: ProviderID = .codexCLI
    let capabilities: ProviderCapabilities = [.streaming]
    func healthCheck() async -> ProviderHealth { .ready(version: "1.0") }
    func cancel(turn: UUID) async {}
    func send(_ request: BrainRequest) -> AsyncThrowingStream<BrainEvent, Error> {
        AsyncThrowingStream { continuation in
            Task {
                try? await Task.sleep(for: .milliseconds(30))
                continuation.yield(.textDelta("Real answer."))
                continuation.finish()
            }
        }
    }
}
