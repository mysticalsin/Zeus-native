import CoreGraphics
import CZeusVisual
import ZeusCore

/// The pointer stroke while show-me is held. Spacing, pauses, and corner smoothing come from
/// `crates/zeus-visual`. This type does not move the system pointer.
final class VisualInk {
    private let box: OpaquePointer
    private var xs = [Double](repeating: 0, count: 16 * 8192)
    private var ys = [Double](repeating: 0, count: 16 * 8192)
    private var lengths = [Int32](repeating: 0, count: 16)
    /// A stroke publish can re-enter while these buffers are exclusively borrowed. The nested
    /// call returns without touching them.
    private var exporting = false
    /// Invoked on the main actor while the export buffers are open. Tests use it to nest an export.
    /// Nil in the app. Stroke publish runs on the main actor.
    var duringExport: (@MainActor () -> Void)?

    init() {
        box = zeus_visual_ink_new()
    }

    deinit {
        zeus_visual_ink_free(box)
    }

    func reset() {
        guard !exporting else { return }
        exporting = true
        defer { exporting = false }
        zeus_visual_ink_reset(box)
    }

    func endStroke() {
        guard !exporting else { return }
        exporting = true
        defer { exporting = false }
        zeus_visual_ink_end(box)
    }

    func add(_ point: CGPoint, at time: Double) -> PointingInkTrail.Step {
        guard !exporting else { return .dropped }
        exporting = true
        defer { exporting = false }
        return record(point, at: time)
    }

    var smoothed: [[CGPoint]] {
        guard !exporting else { return [] }
        exporting = true
        defer { exporting = false }
        return copyOut()
    }

    @inline(never)
    private func record(_ point: CGPoint, at time: Double) -> PointingInkTrail.Step {
        switch zeus_visual_ink_add(box, Double(point.x), Double(point.y), time) {
        case 1: return .began
        case 2: return .extended
        default: return .dropped
        }
    }

    /// The buffer access ends when this returns, so a later SwiftUI publish cannot still hold it.
    @inline(never)
    private func copyOut() -> [[CGPoint]] {
        let strokeCount = xs.withUnsafeMutableBufferPointer { xsBuf in
            ys.withUnsafeMutableBufferPointer { ysBuf in
                lengths.withUnsafeMutableBufferPointer { lengthsBuf in
                    if let duringExport { MainActor.assumeIsolated { duringExport() } }
                    guard let xsPtr = xsBuf.baseAddress, let ysPtr = ysBuf.baseAddress,
                          let lengthsPtr = lengthsBuf.baseAddress else { return Int32(0) }
                    return zeus_visual_ink_smoothed(
                        box, xsPtr, ysPtr, lengthsPtr, Int32(lengths.count), Int32(xs.count))
                }
            }
        }
        guard strokeCount > 0 else { return [] }
        var strokes: [[CGPoint]] = []
        var start = 0
        for index in 0..<Int(strokeCount) {
            let count = Int(lengths[index])
            let points = (0..<count).map { offset in
                CGPoint(x: xs[start + offset], y: ys[start + offset])
            }
            strokes.append(points)
            start += count
        }
        return strokes
    }
}
