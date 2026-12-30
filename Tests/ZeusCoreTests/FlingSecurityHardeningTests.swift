import CryptoKit
import Foundation
import Testing
@testable import ZeusCore

@Suite("Fling security hardening: SSRF/IPv6, crypto/pairing deadlines, mute ledger, names, framing, and 500-seed fuzz")
struct FlingSecurityHardeningTests {

    private struct SplitMix64 {
        private var state: UInt64
        init(seed: UInt64) { self.state = seed }
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func nextInt(in range: ClosedRange<Int>) -> Int {
            let span = UInt64(range.upperBound - range.lowerBound + 1)
            return range.lowerBound + Int(next() % span)
        }
    }

    private func entropy(_ seed: UInt8) -> FlingPairingEntropy {
        let key = try! Curve25519.KeyAgreement.PrivateKey(rawRepresentation: Data(repeating: seed, count: 32))
        return FlingPairingEntropy(privateKey: key, nonce: Data(repeating: seed &+ 100, count: 16))
    }

    @Test func linkPolicyBlocksUserinfoNAT646to4TeredoBenchmarkingAndWildcardSuffixes() {
        let blocked = [
            // Userinfo & authority parser differentials
            "https://trusted.example.com@127.0.0.1/",
            "https://user:pass@example.com/",
            "https://example.com\\@127.0.0.1/",
            // IPv6 NAT64, 6to4 embedding private IPv4, Teredo, documentation, discard
            "http://[64:ff9b::127.0.0.1]/",
            "http://[64:ff9b::169.254.169.254]/",
            "http://[64:ff9b:1::10.0.0.1]/",
            "http://[2002:7f00:0001::1]/",
            "http://[2002:c0a8:0101::1]/",
            "http://[2002:0a00:0001::1]/",
            "http://[2001:0000:4136:e378:8000:63bf:3fff:fdd2]/",
            "http://[2001:db8::1]/",
            "http://[100::1]/",
            // Reserved IPv4 ranges (benchmarking, IETF protocol, TEST-NET-1/2/3)
            "http://198.18.0.1/",
            "http://198.19.255.254/",
            "http://192.0.0.1/",
            "http://192.0.2.1/",
            "http://198.51.100.1/",
            "http://203.0.113.1/",
            // Extra wildcard/rebinding DNS suffixes & control chars
            "http://app.localho.st/",
            "http://localho.st/",
            "http://api.vcap.me/",
            "http://foo.traefik.me/",
            "https://example.com/\r\nHost: evil",
        ]
        for url in blocked {
            #expect(!FlingLinkPolicy.opensWithoutAClick(url), "expected blocked: \(url)")
        }

        // Public 6to4 embedding 8.8.8.8 (0808:0808) and standard public hosts still pass.
        #expect(FlingLinkPolicy.opensWithoutAClick("https://[2002:0808:0808::1]/"))
        #expect(FlingLinkPolicy.opensWithoutAClick("https://example.com/path?q=1"))
    }

    @Test func cryptoVerificationRejectsShortKeysEmptyNoncesAndBadMACLengths() {
        let shortKey = Data(repeating: 1, count: 8)
        let goodKey = Data(repeating: 2, count: 32)
        let transcript = Data(repeating: 3, count: 32)

        // Empty/short keys must never verify even against a MAC computed with that same short key.
        let shortProof = FlingCrypto.helloProof(psk: shortKey, nonce: "n1", id: "idA")
        #expect(!FlingCrypto.isValidHelloProof(shortProof, psk: shortKey, nonce: "n1", id: "idA"))
        let emptyKeyProof = FlingCrypto.helloProof(psk: Data(), nonce: "n1", id: "idA")
        #expect(!FlingCrypto.isValidHelloProof(emptyKeyProof, psk: Data(), nonce: "n1", id: "idA"))

        // Empty nonce or empty peer id must fail closed.
        let emptyNonceProof = FlingCrypto.helloProof(psk: goodKey, nonce: "", id: "idA")
        #expect(!FlingCrypto.isValidHelloProof(emptyNonceProof, psk: goodKey, nonce: "", id: "idA"))
        let emptyIDProof = FlingCrypto.helloProof(psk: goodKey, nonce: "n1", id: "")
        #expect(!FlingCrypto.isValidHelloProof(emptyIDProof, psk: goodKey, nonce: "n1", id: ""))

        // Confirm MAC rejects short keys, empty transcript, and truncated MACs.
        let shortConfirm = FlingCrypto.confirmMAC(psk: shortKey, transcript: transcript, label: "initiator")
        #expect(!FlingCrypto.isValidConfirm(shortConfirm, psk: shortKey, transcript: transcript, label: "initiator"))
        let emptyTranscriptConfirm = FlingCrypto.confirmMAC(psk: goodKey, transcript: Data(), label: "initiator")
        #expect(!FlingCrypto.isValidConfirm(emptyTranscriptConfirm, psk: goodKey, transcript: Data(), label: "initiator"))
        let validConfirm = FlingCrypto.confirmMAC(psk: goodKey, transcript: transcript, label: "initiator")
        #expect(FlingCrypto.isValidConfirm(validConfirm, psk: goodKey, transcript: transcript, label: "initiator"))
        #expect(!FlingCrypto.isValidConfirm(Data(validConfirm.prefix(16)), psk: goodKey, transcript: transcript, label: "initiator"))
    }

    @Test func pairingRejectsShortCommitmentsZeroNoncesExpiredConfirmsAndBoundsMuteLedger() throws {
        let t0 = Date(timeIntervalSince1970: 1_000_000)

        // Short commitment (not 32-byte SHA-256) is refused immediately.
        var rShort = FlingPairingMachine(role: .responder, localID: "idB", remoteID: "idA", entropy: entropy(2))
        _ = rShort.handle(.received(.pairCommit(FlingPairCommit(h: Data([1, 2, 3]).base64EncodedString())), now: t0))
        #expect(rShort.state == .failed(.unexpectedMessage))

        // Zero-byte nonce reveal is refused even if commitment matches sha256(pub + empty).
        let e1 = entropy(1)
        let pub1 = e1.privateKey.publicKey.rawRepresentation
        let zeroNonceCommit = FlingCrypto.commitment(pub: pub1, nonce: Data())
        var rZero = FlingPairingMachine(role: .responder, localID: "idB", remoteID: "idA", entropy: entropy(2))
        _ = rZero.handle(.received(.pairCommit(FlingPairCommit(h: zeroNonceCommit.base64EncodedString())), now: t0))
        #expect(rZero.state == .awaitingReveal)
        _ = rZero.handle(.received(.pairReveal(FlingPairReveal(pub: pub1.base64EncodedString(), nonce: "")), now: t0))
        #expect(rZero.state == .failed(.commitmentMismatch))

        // Late pairConfirm arriving after deadline expires even if tick never ran.
        var initM = FlingPairingMachine(role: .initiator, localID: "idA", remoteID: "idB", entropy: entropy(3))
        var respM = FlingPairingMachine(role: .responder, localID: "idB", remoteID: "idA", entropy: entropy(4))
        let startEffects = initM.handle(.start(now: t0))
        var commitMsg: FlingMessage?
        for case .send(let m) in startEffects { commitMsg = m }
        let keyEffects = respM.handle(.received(try #require(commitMsg), now: t0))
        var keyMsg: FlingMessage?
        for case .send(let m) in keyEffects { keyMsg = m }
        let revealEffects = initM.handle(.received(try #require(keyMsg), now: t0))
        var revealMsg: FlingMessage?
        for case .send(let m) in revealEffects { revealMsg = m }
        _ = respM.handle(.received(try #require(revealMsg), now: t0))
        let respAccept = respM.handle(.userAccept)
        var confirmMsg: FlingMessage?
        for case .send(let m) in respAccept { confirmMsg = m }

        let lateEffects = initM.handle(.received(try #require(confirmMsg), now: t0.addingTimeInterval(FlingLimits.promptTimeout + 1)))
        #expect(initM.state == .expired)
        #expect(!lateEffects.contains { if case .storePSK = $0 { return true } else { return false } })

        // Mute ledger drops clock-backjump timestamps and caps tracked keys under LAN flood.
        var ledger = FlingMuteLedger()
        ledger.recordDecline("clockPeer", now: t0.addingTimeInterval(100))
        ledger.recordDecline("clockPeer", now: t0.addingTimeInterval(10)) // backward jump drops future entry
        ledger.recordDecline("clockPeer", now: t0.addingTimeInterval(11))
        #expect(!ledger.isMuted("clockPeer", now: t0.addingTimeInterval(12)))

        for idx in 0..<900 {
            ledger.recordAddressFailure("10.0.\(idx / 256).\(idx % 256)", now: t0.addingTimeInterval(Double(idx)))
        }
        #expect(ledger.trackedKeyCount <= FlingMuteLedger.maxTrackedKeys)
    }

    @Test func namesRejectLineSeparatorsAndKeepLongExtensionsWithin255Bytes() {
        for bad in ["line\u{2028}sep.txt", "para\u{2029}sep.pdf"] {
            #expect(FlingNames.validate(bad) == .failure(.unsafe))
            let cleaned = FlingNames.clean(bad)
            #expect(FlingNames.validate(cleaned) == .success(cleaned))
        }

        // Tiny maxBytes with multi-byte emoji stays strictly within UTF-8 limit.
        let tiny = FlingNames.clean("\u{1F600}\u{1F600}", maxBytes: 2)
        #expect(tiny.utf8.count <= 2 && !tiny.isEmpty)

        // Pathological 253-byte extension still produces <= 255-byte valid freeName.
        let hugeExt = "a." + String(repeating: "x", count: 253)
        #expect(hugeExt.utf8.count == 255)
        let candidate = FlingNames.freeName(hugeExt, taken: [hugeExt])
        #expect(candidate.utf8.count <= FlingLimits.maxNameBytes)
        #expect(FlingNames.validate(candidate) == .success(candidate))
    }

    @Test func wireAndTransferRejectOversizedOrEmptyChunksAndPrematureItemResults() {
        // Encoding an empty or oversized chunk throws instead of emitting undecodable bytes.
        #expect(throws: FlingWireError.malformed) {
            _ = try FlingWire.encode(.chunk(FlingChunk(index: 0, bytes: Data())))
        }
        #expect(throws: FlingWireError.frameTooLarge) {
            _ = try FlingWire.encode(.chunk(FlingChunk(index: 0, bytes: Data(count: FlingLimits.maxChunkPayloadBytes))))
        }

        // Premature itemResult during hashing/awaitingAccept is ignored by FlingSendMachine.
        let sid = UUID()
        var sender = FlingSendMachine(
            stackID: sid,
            items: [FlingSendItem(index: 0, name: "a.bin", size: 4, kind: .file, uti: nil, url: nil)]
        )
        _ = sender.handle(.start)
        #expect(sender.handle(.received(.itemResult(FlingItemResult(index: 0, ok: false)))).isEmpty)
        #expect(sender.state == .hashing)

        // Empty chunk in FlingReceiveMachine fails cleanly as malformed instead of looping forever.
        let sha = FlingCrypto.sha256Hex(Data("test".utf8))
        let offer = FlingOffer(
            stackID: sid,
            items: [FlingOfferItem(index: 0, name: "a.bin", size: 4, kind: .file, uti: nil, sha256: sha, url: nil)]
        )
        let ctx = FlingReceiveContext(peerID: "p1", peerName: "Mac", paired: true, autoAccept: true, freeBytes: 10 << 30, isReplay: false)
        var receiver = FlingReceiveMachine(context: ctx)
        _ = receiver.handle(.received(.offer(offer), now: Date(timeIntervalSince1970: 100)))
        let emptyOut = receiver.handle(.received(.chunk(FlingChunk(index: 0, bytes: Data())), now: Date(timeIntervalSince1970: 101)))
        #expect(receiver.state == .failed(.malformed))
        #expect(emptyOut.contains(.deleteTemp))
    }

    @Test func splitMix64Fuzz500SeedsFlingPairingTransferAndNamesPreserveInvariants() {
        let scalars: [Unicode.Scalar] = [
            "a", "Z", "0", ".", "/", "\\", ":", "-", "_", " ", "\u{0000}", "\u{000A}",
            "\u{202E}", "\u{2028}", "\u{2029}", "\u{FEFF}", "\u{00E9}", "\u{1F600}",
        ]
        for seed in UInt64(1)...500 {
            var rng = SplitMix64(seed: seed ^ 0x9E37_79B9_1234_5678)

            // 1. FlingNames.clean ALWAYS produces a name that passes FlingNames.validate and respects maxBytes.
            let len = rng.nextInt(in: 0...40)
            var rawScalars = String.UnicodeScalarView()
            for _ in 0..<len {
                rawScalars.append(scalars[rng.nextInt(in: 0...(scalars.count - 1))])
            }
            let maxB = rng.nextInt(in: 4...255)
            let cleaned = FlingNames.clean(String(rawScalars), maxBytes: maxB)
            #expect(cleaned.utf8.count <= maxB, "seed \(seed): cleaned bytes \(cleaned.utf8.count) > \(maxB)")
            #expect(FlingNames.validate(cleaned) == .success(cleaned), "seed \(seed): cleaned failed validate")

            // 2. FlingPairingMachine never stores PSK unless state == .confirmed and final states stay terminal.
            let t0 = Date(timeIntervalSince1970: Double(1_000_000 + seed))
            var machine = FlingPairingMachine(
                role: (seed % 2 == 0) ? .initiator : .responder,
                localID: "local-\(seed)",
                remoteID: "remote-\(seed)",
                entropy: entropy(UInt8((seed % 250) + 1))
            )
            var wasFinal = false
            for step in 0..<12 {
                let now = t0.addingTimeInterval(Double(rng.nextInt(in: 0...120)))
                let event: FlingPairingEvent
                switch rng.nextInt(in: 0...7) {
                case 0: event = .start(now: now)
                case 1: event = .userAccept
                case 2: event = .userDecline
                case 3: event = .userCancel
                case 4: event = .tick(now: now)
                case 5: event = .connectionLost
                case 6: event = .received(.pairCommit(FlingPairCommit(h: Data(repeating: UInt8(step), count: rng.nextInt(in: 0...32)).base64EncodedString())), now: now)
                default: event = .received(.pairConfirm(FlingPairConfirm(mac: Data(repeating: 9, count: 32).base64EncodedString())), now: now)
                }
                let effects = machine.handle(event)
                if wasFinal {
                    #expect(effects.isEmpty, "seed \(seed): final pairing state emitted \(effects)")
                }
                if effects.contains(where: { if case .storePSK = $0 { return true } else { return false } }) {
                    #expect(machine.state == .confirmed, "seed \(seed): stored PSK outside confirmed state")
                }
                if machine.state.isFinal { wasFinal = true }
            }
        }
    }
}
