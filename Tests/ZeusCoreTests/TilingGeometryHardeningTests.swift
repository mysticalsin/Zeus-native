import Foundation
import Testing
@testable import ZeusCore

@Suite("Tiling frames, display overlap, neighbour focus, and window fill hardening")
struct TilingGeometryHardeningTests {
    private struct SplitMix64 {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func nextDouble(in range: ClosedRange<Double>) -> Double {
            let unit = Double(next() >> 11) / Double(1 << 53)
            return range.lowerBound + unit * (range.upperBound - range.lowerBound)
        }
    }

    private func isFiniteRect(_ rect: TileRect) -> Bool {
        rect.x.isFinite && rect.y.isFinite && rect.width.isFinite && rect.height.isFinite
            && rect.width >= 0 && rect.height >= 0
            && (rect.x + rect.width).isFinite && (rect.y + rect.height).isFinite
    }

    @Test func tileRectFramesAndDisplaysRejectOverflowedAndNonFiniteBounds() {
        let normal = TileRect(x: 0, y: 0, width: 1440, height: 900)
        let overflowed = TileRect(x: 1e308, y: 0, width: 1e308, height: 900)
        let nanOrigin = TileRect(x: .nan, y: 0, width: 800, height: 600)

        #expect(!overflowed.overlaps(normal))
        #expect(!nanOrigin.overlaps(normal))
        #expect(!normal.overlaps(nanOrigin))

        // Overflowed display rect must sanitize to empty finite frames rather than producing NaN widths.
        let a = TileWindowID(pid: 1, index: 0)
        let b = TileWindowID(pid: 1, index: 1)
        let root: TileNode = .split(axis: .horizontal, ratio: 0.5, pinned: false, first: .leaf(window: a), second: .leaf(window: b))
        let overflowFrames = TileFrames.frames(root, in: overflowed, innerGap: 8)
        #expect(overflowFrames.count == 2)
        for rect in overflowFrames.values {
            #expect(isFiniteRect(rect))
            #expect(rect.isEmpty)
        }

        // TileDisplays skips non-finite/overflowed display frames and rejects overflowed window frames.
        let badDisplay = TileDisplay(id: 1, appKitFrame: overflowed, appKitVisibleFrame: overflowed, engineFrame: overflowed)
        let goodDisplay = TileDisplay(id: 2, appKitFrame: normal, appKitVisibleFrame: normal, engineFrame: normal)
        let window = TileRect(x: 100, y: 100, width: 400, height: 300)
        #expect(TileDisplays.display(for: window, in: [badDisplay, goodDisplay])?.id == 2)
        #expect(TileDisplays.display(for: overflowed, in: [badDisplay, goodDisplay]) == nil)
        #expect(TileDisplays.display(for: nanOrigin, in: [goodDisplay]) == nil)
    }

    @Test func windowFillToggleAndTileOpsGuardPoisonedFramesAndRatios() {
        let visible = TileRect(x: 0, y: 25, width: 1440, height: 875)
        let validSmall = TileRect(x: 100, y: 120, width: 600, height: 500)
        let nanOrigin = TileRect(x: .nan, y: 120, width: 600, height: 500)
        let infVisible = TileRect(x: .infinity, y: 0, width: 1440, height: 875)
        let zeroCurrent = TileRect(x: 10, y: 10, width: 0, height: 500)

        // WindowFillToggle rejects non-finite origins, non-positive sizes, and poisoned saved frames.
        #expect(WindowFillToggle.nextFrame(current: nanOrigin, visibleFrame: visible, remembered: nil) == nil)
        #expect(WindowFillToggle.nextFrame(current: validSmall, visibleFrame: infVisible, remembered: nil) == nil)
        #expect(WindowFillToggle.nextFrame(current: zeroCurrent, visibleFrame: visible, remembered: nil) == nil)
        #expect(WindowFillToggle.nextFrame(current: visible, visibleFrame: visible, remembered: nanOrigin) == .fill(target: visible, saving: visible))
        #expect(!WindowFillToggle.matches(visible, visible, tolerance: .nan))
        #expect(!WindowFillToggle.matches(visible, visible, tolerance: -1))
        #expect(!WindowFillToggle.matches(visible, visible, tolerance: .infinity))

        // TileOps.neighbour ignores non-finite/overflowed candidate frames and rejects non-finite source frames.
        let w1 = TileWindowID(pid: 1, index: 1)
        let w2 = TileWindowID(pid: 1, index: 2)
        let w3 = TileWindowID(pid: 1, index: 3)
        let frames: [TileWindowID: TileRect] = [
            w1: TileRect(x: 0, y: 0, width: 500, height: 500),
            w2: TileRect(x: 520, y: .nan, width: 500, height: 500),
            w3: TileRect(x: 520, y: 0, width: 500, height: 500),
        ]
        #expect(TileOps.neighbour(of: w1, direction: .right, frames: frames) == w3)
        #expect(TileOps.neighbour(of: w2, direction: .left, frames: frames) == nil)

        // Nudging a split with a corrupted NaN ratio starts cleanly from the clamped standard ratio.
        let badRatioTree = TileTree(
            displayID: 1,
            root: .split(axis: .horizontal, ratio: .nan, pinned: false, first: .leaf(window: w1), second: .leaf(window: w3))
        )
        let nudged = TileOps.nudgeRatio(at: w1, direction: .right, step: 0.05, in: badRatioTree)
        if case .split(_, let ratio, _, _, _)? = nudged.root {
            #expect(abs(ratio - 0.55) < 1e-9)
        } else {
            Issue.record("Expected nudged root split")
        }
    }

    @Test func tilingGeometryFuzzAcross500SeedsProducesFiniteNonOverlappingFrames() {
        var rng = SplitMix64(state: 0x711E_9E00_5EED_CAFE)
        let config = TileConfig(innerGap: 8, outerGap: 12, maxDepth: 3, minTileSize: 120)

        for seed in 0..<500 {
            let displayW: Double = (rng.next() % 10 == 0) ? 1e308 : rng.nextDouble(in: 300...3840)
            let displayH: Double = (rng.next() % 10 == 0) ? .nan : rng.nextDouble(in: 300...2160)
            let displayX: Double = (rng.next() % 10 == 0) ? 1e308 : rng.nextDouble(in: -1920...1920)
            let display = TileRect(x: displayX, y: 0, width: displayW, height: displayH)

            var tree = TileTree(displayID: 1)
            let count = 1 + Int(rng.next() % 6)
            for i in 0..<count {
                let win = TileWindowID(pid: Int32(seed + 1), index: i)
                if case .inserted(let next) = TileOps.insert(win, into: tree, focused: nil, display: display, config: config) {
                    tree = next
                }
            }
            let frames = TileFrames.frames(of: tree, display: display, config: config)
            let rects = Array(frames.values)
            for rect in rects {
                #expect(isFiniteRect(rect))
            }
            for i in 0..<rects.count {
                for j in (i + 1)..<rects.count {
                    #expect(!rects[i].overlaps(rects[j]))
                }
            }

            // WindowFillToggle with fuzzed current/remembered rects never returns a non-finite target or saved frame.
            let current = TileRect(
                x: (rng.next() % 8 == 0) ? .nan : rng.nextDouble(in: -500...1000),
                y: rng.nextDouble(in: -500...1000),
                width: (rng.next() % 8 == 0) ? -10 : rng.nextDouble(in: 1...2000),
                height: rng.nextDouble(in: 1...1200)
            )
            if let decision = WindowFillToggle.nextFrame(current: current, visibleFrame: display, remembered: current) {
                switch decision {
                case .fill(let target, let saving):
                    #expect(isFiniteRect(target) && !target.isEmpty)
                    #expect(isFiniteRect(saving) && !saving.isEmpty)
                case .restore(let target):
                    #expect(isFiniteRect(target) && !target.isEmpty)
                }
            }
        }
    }
}
