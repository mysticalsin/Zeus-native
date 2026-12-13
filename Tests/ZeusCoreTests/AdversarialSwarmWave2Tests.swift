import Foundation
import Testing
@testable import ZeusCore

/// Permanent property and regression tests locking in all Wave 2 adversarial swarm fixes:
/// - Whiteboard geometry/motion/session NaN immunity, hypot overflow safety, Reduced Motion frame-0, cue pruning
/// - AudioQuiet mute and manual-volume-change preservation
/// - LockSurface turnOnAgain re-enablement
/// - PointingCardAnchorBuilder finite-geometry guards
/// - CaptureEditorPolicy corner radius clamping
/// - ExpiringLinkPolicy comprehensive SSRF host blocking (IPv4/legacy-IPv4/IPv6/mapped/NAT64/6to4/ULA/IMDS/local)
/// - InsomniaAdminScript TOCTOU-free root staging script
/// - QuickPanelPolicy & RadialMenuProfilePolicy bounds and SSRF sanitization
/// - MaintenanceModels.ListeningPort protected system daemon blocking
/// - ClipboardEntry precomputed metadata & Codable roundtrip
/// - 1,000-seed deterministic SplitMix64 property fuzzer across Wave 2 policies
@Suite("Adversarial swarm Wave 2 invariants")
struct AdversarialSwarmWave2Tests {

    private struct SplitMix64 {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func nextDouble(_ lo: Double, _ hi: Double) -> Double {
            let unit = Double(next() >> 11) / Double(1 << 53)
            return lo + (hi - lo) * unit
        }
    }

    // MARK: - Whiteboard Geometry, Motion & Session

    @Test func whiteboardDistanceUsesHypotAndNeverOverflowsLargeFiniteCoords() {
        let a = WhiteboardPoint(x: 0, y: 0)
        let b = WhiteboardPoint(x: 1e200, y: 1e200)
        let d = whiteboardDistance(a, b)
        #expect(d.isFinite)
        #expect(d > 1e200)

        let nanDist = whiteboardDistance(WhiteboardPoint(x: .nan, y: 0), WhiteboardPoint(x: 10, y: 20))
        #expect(nanDist.isNaN || nanDist == 0)
    }

    @Test func whiteboardReducedMotionShowsFrameZeroWithoutDropping() {
        let cue = WhiteboardCue(id: "c1", markID: "m1", atMs: 1000, durationMs: 400, kind: .reveal)
        #expect(WhiteboardMotion.fraction(nowMs: 999.9, cue: cue, reduceMotion: true) == 0)
        #expect(WhiteboardMotion.fraction(nowMs: 1000.0, cue: cue, reduceMotion: true) == 1)
        #expect(WhiteboardMotion.fraction(nowMs: 1200.0, cue: cue, reduceMotion: true) == 1)

        // Non-finite clocks/cues must never produce NaN fractions.
        let nanFraction = WhiteboardMotion.fraction(nowMs: .nan, cue: cue, reduceMotion: false)
        #expect(nanFraction.isFinite)
        let infFraction = WhiteboardMotion.fraction(nowMs: .infinity, cue: cue, reduceMotion: true)
        #expect(infFraction.isFinite)
    }

    @Test func whiteboardSketchAndHachureRejectNaNAndInfWithoutCrash() {
        let badPoints = [
            WhiteboardPoint(x: .nan, y: 10),
            WhiteboardPoint(x: .infinity, y: -.infinity),
        ]
        let stroked = WhiteboardSketch.stroke(badPoints, seed: 42, roughness: 0.7, weight: 2.5)
        #expect(stroked.count == 2)

        let hugePoints = [
            WhiteboardPoint(x: 0, y: 0),
            WhiteboardPoint(x: 1e200, y: 1e200),
        ]
        let strokedHuge = WhiteboardSketch.stroke(hugePoints, seed: 7, roughness: 0.5, weight: 2.0)
        #expect(strokedHuge.allSatisfy { $0.x.isFinite && $0.y.isFinite })

        let nanRect = WhiteboardRect(x: .nan, y: 0, width: 100, height: 100)
        #expect(WhiteboardHandDrawn.hachureLines(in: nanRect, kind: .rectangle, seed: 1).isEmpty)

        let infRect = WhiteboardRect(x: 0, y: 0, width: .infinity, height: 100)
        #expect(WhiteboardHandDrawn.hachureLines(in: infRect, kind: .rectangle, seed: 1).isEmpty)

        let zeroRect = WhiteboardRect(x: 10, y: 10, width: 0, height: 0)
        #expect(WhiteboardHandDrawn.hachureLines(in: zeroRect, kind: .ellipse, seed: 1).isEmpty)
    }

    @Test func whiteboardCameraAndSessionRejectNonFiniteInputsAndPruneCompletedCues() {
        let cam = WhiteboardCamera.identity
        #expect(cam.zoomed(by: .nan, around: WhiteboardPoint(x: 100, y: 100)) == cam)
        #expect(cam.zoomed(by: .infinity, around: WhiteboardPoint(x: 100, y: 100)) == cam)
        #expect(cam.zoomed(by: 2.0, around: WhiteboardPoint(x: .nan, y: 100)) == cam)

        let display = WhiteboardDisplayFrame(displayID: 1, globalX: 0, globalY: 0, width: 1440, height: 900, backingScale: 2)
        guard var session = WhiteboardOverlaySession.open(on: display) else {
            Issue.record("Expected usable display to open whiteboard session")
            return
        }
        session.zoom(by: .nan, around: WhiteboardPoint(x: 50, y: 50))
        #expect(session.camera == .identity)
        session.zoom(by: 1.5, around: WhiteboardPoint(x: .infinity, y: 50))
        #expect(session.camera == .identity)

        // Advance playhead past 150 stale cues; addCue must prune completed cues instead of failing at 128.
        session.setPlayhead(ms: 10_000)
        var addedCount = 0
        for i in 0..<160 {
            let cue = WhiteboardCue(
                id: "cue-\(i)",
                markID: "orphan-mark-\(i)",
                atMs: Double(i * 10),
                durationMs: 100,
                kind: .reveal
            )
            if session.addCue(cue) {
                addedCount += 1
            }
        }
        #expect(addedCount == 160)
        #expect(session.cues.count < 128)
    }

    // MARK: - AudioQuiet Mute & Manual Volume Respect

    @Test func audioQuietNeverUnmutesOrOverridesManualVolumeAdjustments() {
        var quiet = AudioQuiet(snapshotVolume: 0.8, snapshotMuted: false)
        let ducked = quiet.beginDuck(fraction: 0.35)
        #expect(ducked != nil)
        let duckVal = ducked ?? 0.28

        // Normal case: still unmuted and near ducked level -> restores original snapshot.
        #expect(quiet.restoreVolume(currentVolume: duckVal, currentMuted: false) == 0.8)
        #expect(quiet.restoreVolume(currentVolume: duckVal + 0.01, currentMuted: false) == 0.8)

        // User muted output while ducked -> must NOT restore / unmute.
        #expect(quiet.restoreVolume(currentVolume: duckVal, currentMuted: true) == nil)

        // User manually turned volume down or up while ducked -> must respect user's new volume.
        #expect(quiet.restoreVolume(currentVolume: 0.10, currentMuted: false) == nil)
        #expect(quiet.restoreVolume(currentVolume: 0.65, currentMuted: false) == nil)
    }

    // MARK: - LockSurface turnOnAgain

    @Test func lockSurfaceTurnOnAgainReEnablesSurfaceAfterStop() {
        let marker = LockMarker(bootID: "boot-1", osBuild: "26A100", failedStep: "attach")
        let (stopped, _) = LockSurface.reduce(
            LockSurface.State(),
            .launched(enabled: true, marker: marker, osMajor: 26, bootID: "boot-1", osBuild: "26A100")
        )
        #expect(stopped.phase == .stopped(.callFailed(step: "attach")))

        let (reEnabled, effects) = LockSurface.reduce(stopped, .turnOnAgain)
        #expect(reEnabled.enabled)
        #expect(reEnabled.phase == .off)
        #expect(effects.contains(.clearMarker))
        #expect(effects.contains(.loadSymbols))
    }

    // MARK: - PointingCardAnchors Finite Geometry

    @Test func pointingCardAnchorsIgnoresNonFinitePointerAndInputArea() {
        let badPointer = ExplanationVector3(x: .nan, y: .infinity, z: 0)
        let badInput = ExplanationRect(x: .nan, y: 10, width: 100, height: 20)
        let anchors = PointingCardAnchorBuilder.make(pointer: badPointer, inputArea: badInput)
        #expect(anchors.anchor == nil)
        #expect(anchors.protected.isEmpty)

        let validPointer = ExplanationVector3(x: 200, y: 300, z: 0)
        let good = PointingCardAnchorBuilder.make(pointer: validPointer, inputArea: badInput)
        #expect(good.anchor != nil)
        #expect(good.protected.count == 1)
    }

    // MARK: - CaptureEditorPolicy Corner Radius

    @Test func captureEditorClampedCornerRadiusHandlesAdversarialInputs() {
        #expect(CaptureEditorPolicy.clampedCornerRadius(-50, width: 200, height: 100) == 0)
        #expect(CaptureEditorPolicy.clampedCornerRadius(.nan, width: 200, height: 100) == 0)
        #expect(CaptureEditorPolicy.clampedCornerRadius(.infinity, width: 200, height: 100) == 0)
        #expect(CaptureEditorPolicy.clampedCornerRadius(12, width: 0, height: 100) == 0)
        #expect(CaptureEditorPolicy.clampedCornerRadius(12, width: -10, height: 100) == 0)
        #expect(CaptureEditorPolicy.clampedCornerRadius(9999, width: 200, height: 100) == 50)
        #expect(CaptureEditorPolicy.clampedCornerRadius(16, width: 200, height: 100) == 16)
    }

    // MARK: - ExpiringLinkPolicy Comprehensive SSRF Host Blocking

    @Test func expiringLinkPolicyBlocksAllPrivateMetadataAndLegacyIPRepresentations() {
        let disallowed = [
            "",
            "   ",
            "localhost",
            "localhost.",
            "sub.localhost",
            "printer.local",
            "service.internal",
            "router.home.arpa",
            "host.localdomain",
            "metadata",
            "metadata.google.internal",
            "metadata.google.internal.",
            "metadata.goog",
            "instance-data",
            "169.254.169.254",
            "169.254.0.1",
            "100.100.100.200",
            "100.64.0.1",
            "127.0.0.1",
            "127.1",
            "127.0.1",
            "0.0.0.0",
            "0",
            "10.0.0.1",
            "172.16.0.1",
            "172.31.255.254",
            "192.168.1.1",
            "224.0.0.1",
            "255.255.255.255",
            // Legacy integer / hex / octal encodings for 169.254.169.254 & 127.0.0.1
            "2852039166",
            "2130706433",
            "0xa9fea9fe",
            "0x7f000001",
            "0xa9.0xfe.0xa9.0xfe",
            "0251.0376.0251.0376",
            "0000000000000177.0.0.1",
            "0x000000007f000001",
            "000000000251.0376.0251.0376",
            "169.254.43518",
            // IPv6 loopback, unspecified, ULA, AWS IMDSv6, link-local, mapped, NAT64, 6to4
            "[::1]",
            "::1",
            "::",
            "[fe80::1%en0]",
            "[fd00:ec2::254]",
            "[fc00::1]",
            "[::ffff:169.254.169.254]",
            "[::ffff:127.0.0.1]",
            "[::ffff:a9fe:a9fe]",
            "[64:ff9b::169.254.169.254]",
            "[2002:a9fe:a9fe::1]",
            "[ff02::1]",
            "bad:ipv6:literal",
            "user@example.com",
        ]
        for host in disallowed {
            #expect(ExpiringLinkPolicy.isDisallowedMetadataHost(host), "Expected host '\(host)' to be blocked")
        }

        let allowed = [
            "s3.us-east-1.amazonaws.com",
            "r2.cloudflarestorage.com",
            "uploads.example.com",
            "8.8.8.8",
            "1.1.1.1",
            "172.32.0.1",
            "100.128.0.1",
            "[2606:4700:4700::1111]",
        ]
        for host in allowed {
            #expect(!ExpiringLinkPolicy.isDisallowedMetadataHost(host), "Expected public host '\(host)' to be allowed")
        }

        // Reject embedded userinfo credentials on both upload and public base URLs.
        if case .ready = ExpiringLinkPolicy.validate(
            enabled: true,
            endpointURL: "https://user:pass@uploads.example.com/upload",
            methodChoice: "PUT"
        ) {
            Issue.record("Expected userinfo upload URL to be rejected")
        }
        if case .ready = ExpiringLinkPolicy.validate(
            enabled: true,
            endpointURL: "https://uploads.example.com/upload",
            methodChoice: "PUT",
            publicBaseURL: "https://user@cdn.example.com/files"
        ) {
            Issue.record("Expected userinfo public base URL to be rejected")
        }
    }

    // MARK: - InsomniaAdminScript TOCTOU-Free Root Staging

    @Test func insomniaAdminScriptStagesInsideRootSudoersDirWithoutUserTempFile() throws {
        let rule = try InsomniaSudoers.rule(user: "alice")
        let cmd = InsomniaAdminScript.install(
            ruleContent: rule,
            plist: "/Users/alice/Library/LaunchAgents/com.zeus.insomnia.backstop.plist",
            uid: 501
        )
        #expect(cmd.contains("umask 0377"))
        #expect(cmd.contains("/usr/bin/mktemp /etc/sudoers.d/.zeus-insomnia.XXXXXX"))
        #expect(cmd.contains("/usr/bin/base64 -D"))
        #expect(cmd.contains("/usr/sbin/visudo -cf"))
        #expect(cmd.contains("/bin/mv -f"))
        #expect(!cmd.contains("/tmp/"))
    }

    // MARK: - QuickPanelPolicy & RadialMenuProfilePolicy Bounds & SSRF

    @Test func quickPanelPortableTilesBlocksSSRFAndBoundsTileCount() {
        var input: [QuickPanelPolicy.Tile] = []
        input.append(QuickPanelPolicy.Tile(id: "b1", title: "Built-in", symbol: "bolt", shortcutHint: "1", kind: .builtIn, target: "/bin/sh"))
        input.append(QuickPanelPolicy.Tile(id: "u1", title: "Good HTTPS", symbol: "globe", shortcutHint: "2", kind: .url, target: "https://example.com/docs"))
        input.append(QuickPanelPolicy.Tile(id: "u2", title: "IMDS", symbol: "globe", shortcutHint: "3", kind: .url, target: "https://169.254.169.254/latest"))
        input.append(QuickPanelPolicy.Tile(id: "u3", title: "Decimal loopback", symbol: "globe", shortcutHint: "4", kind: .url, target: "https://2130706433/admin"))
        input.append(QuickPanelPolicy.Tile(id: "u4", title: "HTTP", symbol: "globe", shortcutHint: "5", kind: .url, target: "http://example.com"))
        input.append(QuickPanelPolicy.Tile(id: "u5", title: "Creds", symbol: "globe", shortcutHint: "6", kind: .url, target: "https://user:pass@example.com"))
        input.append(QuickPanelPolicy.Tile(id: "a1", title: "Local App", symbol: "app", shortcutHint: "7", kind: .app, target: "/Applications/Evil.app"))
        for i in 0..<50 {
            input.append(QuickPanelPolicy.Tile(id: "extra-\(i)", title: "Tile \(i)", symbol: "star", shortcutHint: "", kind: .builtIn, target: nil))
        }

        let portable = QuickPanelPolicy.portableTiles(input)
        #expect(portable.count <= QuickPanelPolicy.maxTiles)
        #expect(portable.first?.target == nil)
        let urls = portable.filter { $0.kind == .url }.compactMap(\.target)
        #expect(urls == ["https://example.com/docs"])
        #expect(portable.allSatisfy { $0.kind == .builtIn || $0.kind == .url })
    }

    @Test func radialMenuPortableProfilesEnforcesDepthWidthLengthAndByteCaps() {
        // Deep 6-level nesting must be truncated to <= maxPortableDepth (3).
        var deep = RadialMenuProfilePolicy.Sector(id: "leaf", title: "Leaf", symbol: "star", kind: .builtIn)
        for level in 0..<6 {
            deep = RadialMenuProfilePolicy.Sector(id: "sub-\(level)", title: "Sub \(level)", symbol: "folder", kind: .submenu, submenu: [deep])
        }
        let wideSectors = (0..<30).map { i in
            RadialMenuProfilePolicy.Sector(
                id: "sec-\(i)-\(String(repeating: "x", count: 120))",
                title: String(repeating: "A", count: 150),
                symbol: "star",
                kind: i % 3 == 0 ? .app : .builtIn,
                target: i % 3 == 0 ? "/Applications/Bad.app" : nil
            )
        }
        let manyProfiles = (0..<25).map { idx in
            RadialMenuProfilePolicy.CustomProfile(
                id: "p-\(idx)",
                name: "Profile \(idx)",
                sectors: idx == 0 ? [deep] + wideSectors : wideSectors
            )
        }
        let portable = RadialMenuProfilePolicy.portableProfiles(manyProfiles)
        #expect(portable.count <= RadialMenuProfilePolicy.maxPortableProfiles)
        for profile in portable {
            #expect(profile.sectors.count <= RadialMenuProfilePolicy.maxPortableSectorsPerLevel)
            for sector in profile.sectors {
                #expect(sector.kind != .app && sector.kind != .shortcut)
                #expect(sector.title.count <= RadialMenuProfilePolicy.maxPortableTextLength)
                #expect(sector.id.count <= RadialMenuProfilePolicy.maxPortableTextLength)
            }
        }
        // Oversized (> 1 MB) profile data must decode to empty list.
        let oversized = Data(repeating: 0x20, count: 1_048_577)
        #expect(RadialMenuProfilePolicy.decodeCustomProfiles(oversized).isEmpty)
    }

    // MARK: - MaintenanceModels ListeningPort System Daemon Protection

    @Test func listeningPortProtectsAllCriticalSystemDaemons() {
        let protected = ["launchd", "kernel_task", "WindowServer", "Finder", "Dock", "loginwindow", "coreaudiod", "bluetoothd", "mds"]
        for name in protected {
            let port = MaintenanceModels.ListeningPort(pid: 4242, processName: name, port: 8080, address: "127.0.0.1")
            #expect(!port.canSafelyStop(ownPID: 9999), "Expected protected process '\(name)' to be unkillable")
        }
        let userServer = MaintenanceModels.ListeningPort(pid: 4242, processName: "node", port: 3000, address: "127.0.0.1")
        #expect(userServer.canSafelyStop(ownPID: 9999))
        #expect(!userServer.canSafelyStop(ownPID: 4242))
    }

    // MARK: - ClipboardEntry Precomputed Metadata & Codable Roundtrip

    @Test func clipboardEntryCachedMetadataUpdatesOnMutationAndRoundTripsCodable() throws {
        var entry = ClipboardEntry(text: "https://example.com/path")
        #expect(entry.kind == .link)
        #expect(entry.isLink)
        #expect(entry.preview == "https://example.com/path")

        entry.text = "  plain line one\nline two  "
        #expect(entry.kind == .text)
        #expect(!entry.isLink)
        #expect(entry.preview == "plain line one line two")

        let encoded = try JSONEncoder().encode(entry)
        let decoded = try JSONDecoder().decode(ClipboardEntry.self, from: encoded)
        #expect(decoded == entry)
        #expect(decoded.kind == .text)
        #expect(decoded.preview == "plain line one line two")
    }

    // MARK: - 1,000-Seed Deterministic Property Fuzzer

    @Test func wave2DeterministicPropertyFuzzer1000Seeds() {
        var rng = SplitMix64(state: 0x2026_1213_CAFE_BABE)
        var history = ClipboardHistory(limit: 12)

        for seed in 0..<1_000 {
            // 1. CaptureEditorPolicy corner radius always within [0, min(w,h)/2] and finite.
            let rawR = (seed % 11 == 0) ? Double.nan : (seed % 13 == 0 ? Double.infinity : rng.nextDouble(-500, 5000))
            let rawW = (seed % 17 == 0) ? 0.0 : rng.nextDouble(-100, 4000)
            let rawH = (seed % 19 == 0) ? Double.nan : rng.nextDouble(-100, 4000)
            let clamped = CaptureEditorPolicy.clampedCornerRadius(rawR, width: rawW, height: rawH)
            #expect(clamped.isFinite)
            #expect(clamped >= 0)
            if rawW.isFinite && rawH.isFinite && rawW > 0 && rawH > 0 {
                #expect(clamped <= min(rawW, rawH) * 0.5 + 1e-9)
            } else {
                #expect(clamped == 0)
            }

            // 2. Private IPv4 ranges generated across decimal, dotted, hex, and IPv4-mapped IPv6 are ALWAYS blocked.
            let b = UInt32(rng.next() % 256)
            let c = UInt32(rng.next() % 256)
            let d = UInt32(rng.next() % 256)
            let privateV4: UInt32
            switch seed % 4 {
            case 0: privateV4 = (10 << 24) | (b << 16) | (c << 8) | d
            case 1: privateV4 = (127 << 24) | (b << 16) | (c << 8) | d
            case 2: privateV4 = (169 << 24) | (254 << 16) | (c << 8) | d
            default: privateV4 = (192 << 24) | (168 << 16) | (c << 8) | d
            }
            let repr: String
            switch seed % 4 {
            case 0: repr = "\(privateV4)"
            case 1: repr = String(format: "0x%08x", privateV4)
            case 2: repr = "[::ffff:\((privateV4 >> 24) & 0xFF).\((privateV4 >> 16) & 0xFF).\((privateV4 >> 8) & 0xFF).\(privateV4 & 0xFF)]"
            default: repr = "\((privateV4 >> 24) & 0xFF).\((privateV4 >> 16) & 0xFF).\((privateV4 >> 8) & 0xFF).\(privateV4 & 0xFF)"
            }
            #expect(ExpiringLinkPolicy.isDisallowedMetadataHost(repr), "Seed \(seed) failed to block \(repr)")

            // 3. Whiteboard geometry & motion never produce NaN outputs for finite or pathological inputs.
            let x1 = rng.nextDouble(-1e6, 1e6)
            let y1 = rng.nextDouble(-1e6, 1e6)
            let x2 = rng.nextDouble(-1e6, 1e6)
            let y2 = rng.nextDouble(-1e6, 1e6)
            let dist = whiteboardDistance(WhiteboardPoint(x: x1, y: y1), WhiteboardPoint(x: x2, y: y2))
            #expect(dist.isFinite && dist >= 0)

            let cam = WhiteboardCamera(originX: rng.nextDouble(-1000, 1000), originY: rng.nextDouble(-1000, 1000), zoom: rng.nextDouble(0.25, 6.0))
            let zoomed = cam.zoomed(by: rng.nextDouble(0.1, 4.0), around: WhiteboardPoint(x: rng.nextDouble(-500, 1500), y: rng.nextDouble(-500, 1500)))
            #expect(zoomed.originX.isFinite && zoomed.originY.isFinite && zoomed.zoom.isFinite)
            #expect(zoomed.zoom >= WhiteboardLimits.minZoom && zoomed.zoom <= WhiteboardLimits.maxZoom)

            // 4. AudioQuiet never returns a restore volume above snapshot or when muted.
            let snapVol = Float(rng.nextDouble(0, 1))
            let snapMuted = (seed % 5 == 0)
            var quiet = AudioQuiet(snapshotVolume: snapVol, snapshotMuted: snapMuted)
            let target = quiet.beginDuck(fraction: 0.35)
            if snapMuted || snapVol <= 0.0001 {
                #expect(target == nil)
                #expect(quiet.restoreVolume(currentVolume: snapVol, currentMuted: false) == nil)
            } else if let target {
                #expect(target <= snapVol)
                #expect(quiet.restoreVolume(currentVolume: target, currentMuted: true) == nil)
                if let restored = quiet.restoreVolume(currentVolume: target, currentMuted: false) {
                    #expect(restored <= snapVol)
                }
            }

            // 5. ClipboardHistory never exceeds limit for unpinned entries.
            _ = history.add("entry-\(seed % 25)")
            let unpinnedCount = history.entries.filter { !$0.pinned }.count
            #expect(unpinnedCount <= history.limit)
        }
    }
}
