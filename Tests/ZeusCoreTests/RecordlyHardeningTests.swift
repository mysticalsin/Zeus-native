import CoreGraphics
import Foundation
import Testing
@testable import ZeusCore

@Suite("Recordly export plan and zoom geometry hardening")
struct RecordlyHardeningTests {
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

    private func isFiniteRect(_ rect: CGRect) -> Bool {
        rect.origin.x.isFinite && rect.origin.y.isFinite && rect.width.isFinite && rect.height.isFinite
    }

    @Test func exportPlanGuardsOutputSizeOverflowAndExtremeGIFSchedules() throws {
        // Huge longSide previously trapped on Int((value / 2).rounded()) * 2 overflow.
        #expect(RecordlyExportPlan.outputSize(sourceWidth: 1920, sourceHeight: 1080, longSide: Int.max) == nil)
        #expect(RecordlyExportPlan.outputSize(sourceWidth: 1920, sourceHeight: 1080, longSide: Int.max - 1) == nil)
        #expect(RecordlyExportPlan.outputSize(sourceWidth: .infinity, sourceHeight: 1080, longSide: 1920) == nil)
        let normal = try #require(RecordlyExportPlan.outputSize(sourceWidth: 1920, sourceHeight: 1080, longSide: 1920))
        #expect(normal == .init(width: 1920, height: 1080))

        // Extreme frameRate previously trapped when casting (span * frameRate) to Int before clamping to gifMaxFrames.
        let extremeFPS = try #require(RecordlyExportPlan.gifSchedule(range: .init(start: 0, end: 10), frameRate: 1e300))
        #expect(extremeFPS.times.count == RecordlyExportPlan.gifMaxFrames)
        #expect(extremeFPS.frameDelay.isFinite && extremeFPS.frameDelay > 0)
        #expect(extremeFPS.times.allSatisfy { $0.isFinite })

        // Non-finite ranges, negative start, or vanishingly small frameRate whose step overflows to Infinity must return nil.
        #expect(RecordlyExportPlan.gifSchedule(range: .init(start: .nan, end: 5), frameRate: 10) == nil)
        #expect(RecordlyExportPlan.gifSchedule(range: .init(start: 0, end: .infinity), frameRate: 10) == nil)
        #expect(RecordlyExportPlan.gifSchedule(range: .init(start: -1, end: 5), frameRate: 10) == nil)
        #expect(RecordlyExportPlan.gifSchedule(range: .init(start: 0, end: 5), frameRate: Double.leastNonzeroMagnitude) == nil)
    }

    @Test func zoomPlannerAndSmootherRejectNonFiniteGeometryAndClicks() {
        let full = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let space = CGRect(x: 0, y: 0, width: 1920, height: 1080)

        // Infinite or NaN scale/center/time must fall back to full without producing NaN or zero-sized crops.
        let infRegion = RecordlyZoomRegion(start: 0, end: 5, center: CGPoint(x: 500, y: 500), scale: .infinity)
        let nanCenterRegion = RecordlyZoomRegion(start: 0, end: 5, center: CGPoint(x: Double.nan, y: 500), scale: 2)
        #expect(RecordlyExportPlan.cropRect(at: 2, full: full, regions: [infRegion], cursorSpace: space) == full)
        #expect(RecordlyExportPlan.cropRect(at: 2, full: full, regions: [nanCenterRegion], cursorSpace: space) == full)
        #expect(RecordlyExportPlan.cropRect(at: .nan, full: full, regions: [infRegion], cursorSpace: space) == full)
        #expect(RecordlyExportPlan.zoomWeight(at: .nan, region: infRegion) == 0)
        #expect(RecordlyZoomPlanner.cropRect(full: full, center: CGPoint(x: Double.nan, y: 0), scale: 2) == full)
        #expect(RecordlyZoomPlanner.cropRect(full: full, center: CGPoint(x: 960, y: 540), scale: .infinity) == full)

        // Non-finite clicks are filtered out instead of poisoning regions(from:).
        let mixedClicks = [
            RecordlyCursorSample(time: .nan, point: .zero),
            RecordlyCursorSample(time: 1.0, point: CGPoint(x: Double.infinity, y: 200)),
            RecordlyCursorSample(time: 2.0, point: CGPoint(x: 400, y: 300)),
        ]
        let regions = RecordlyZoomPlanner.regions(from: mixedClicks)
        #expect(regions.count == 1)
        #expect(regions[0].start == 2.0)
        #expect(RecordlyZoomPlanner.regions(from: mixedClicks, scale: .nan, duration: 2.0).isEmpty)
        #expect(RecordlyZoomPlanner.regions(from: mixedClicks, scale: 2.0, duration: .infinity).isEmpty)

        // Smoother ignores non-finite samples and loop rejects non-finite endpoints.
        let smoothed = RecordlyCursorSmoother.smooth(samples: mixedClicks, dt: 1.0 / 30.0)
        #expect(!smoothed.isEmpty)
        #expect(smoothed.allSatisfy { $0.time.isFinite && $0.point.x.isFinite && $0.point.y.isFinite })
        let allBad = [RecordlyCursorSample(time: .nan, point: .zero)]
        #expect(RecordlyCursorSmoother.smooth(samples: allBad).isEmpty)

        let badLoopInput = [
            RecordlyCursorSample(time: 0, point: CGPoint(x: Double.nan, y: 0)),
            RecordlyCursorSample(time: 1, point: CGPoint(x: 100, y: 100)),
        ]
        #expect(RecordlyCursorSmoother.loop(samples: badLoopInput).count == 2)
    }

    @Test func recordlyGeometryFuzzAcross500SeedsProducesFiniteBoundedOutputs() {
        var rng = SplitMix64(state: 0x3EC0_9D17_5EED_BEEF)
        let full = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let cursorSpace = CGRect(x: 0, y: 0, width: 1440, height: 900)

        for _ in 0..<500 {
            // Fuzz outputSize across valid, tiny, huge, and non-finite inputs.
            let w: Double = switch rng.next() % 6 {
            case 0: .nan
            case 1: .infinity
            case 2: -100
            default: rng.nextDouble(in: 1...8000)
            }
            let h: Double = switch rng.next() % 6 {
            case 0: .nan
            case 1: -.infinity
            default: rng.nextDouble(in: 1...8000)
            }
            let longSide: Int = switch rng.next() % 5 {
            case 0: Int.max
            case 1: 0
            case 2: -4
            default: Int(rng.next() % 4096) + 2
            }
            if let size = RecordlyExportPlan.outputSize(sourceWidth: w, sourceHeight: h, longSide: longSide) {
                #expect(size.width >= 2 && size.width % 2 == 0)
                #expect(size.height >= 2 && size.height % 2 == 0)
            }

            // Fuzz gifSchedule across extreme/hostile ranges and frame rates.
            let start: Double = (rng.next() % 7 == 0) ? .nan : rng.nextDouble(in: -2...10)
            let end: Double = (rng.next() % 7 == 0) ? .infinity : start + rng.nextDouble(in: -1...120)
            let fps: Double = switch rng.next() % 7 {
            case 0: .nan
            case 1: 1e300
            case 2: Double.leastNonzeroMagnitude
            case 3: 0
            default: rng.nextDouble(in: 1...60)
            }
            if let schedule = RecordlyExportPlan.gifSchedule(range: .init(start: start, end: end), frameRate: fps) {
                #expect(schedule.times.count >= 1 && schedule.times.count <= RecordlyExportPlan.gifMaxFrames)
                #expect(schedule.frameDelay.isFinite && schedule.frameDelay > 0)
                #expect(schedule.times.allSatisfy { $0.isFinite })
            }

            // Fuzz regions + cropRect invariants: finite, positive area, contained inside full.
            let scale: Double = switch rng.next() % 6 {
            case 0: .nan
            case 1: .infinity
            case 2: 0.5
            default: rng.nextDouble(in: 1.0...6.0)
            }
            let cx: Double = (rng.next() % 8 == 0) ? .nan : rng.nextDouble(in: -500...2500)
            let cy: Double = (rng.next() % 8 == 0) ? .infinity : rng.nextDouble(in: -500...1500)
            let region = RecordlyZoomRegion(start: 1, end: 6, center: CGPoint(x: cx, y: cy), scale: scale)
            let sampleTime: Double = (rng.next() % 8 == 0) ? .nan : rng.nextDouble(in: 0...8)
            let crop = RecordlyExportPlan.cropRect(at: sampleTime, full: full, regions: [region], cursorSpace: cursorSpace)
            #expect(isFiniteRect(crop))
            #expect(crop.width > 0 && crop.height > 0)
            #expect(crop.minX >= full.minX - 1e-6 && crop.maxX <= full.maxX + 1e-6)
            #expect(crop.minY >= full.minY - 1e-6 && crop.maxY <= full.maxY + 1e-6)
        }
    }
}
