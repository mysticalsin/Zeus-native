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

    /// `withUnsafeMutableBufferPointer` opens `ArrayBuffer.beginCOWMutation` on `xs`, `ys`, and
    /// `lengths`. Reading `.count` or a subscript of those arrays inside the closure is the other
    /// access: sample → smoothed → copyOut aborted at `lengths.count` / `xs.count` on that pair.
    /// Counts are taken first. Points are copied from the raw pointers, then the closures return
    /// and the mutation ends before any later Array use.
    @inline(never)
    private func copyOut() -> [[CGPoint]] {
        let xsCount = xs.count
        let lengthsCount = lengths.count
        return xs.withUnsafeMutableBufferPointer { xsBuf in
            ys.withUnsafeMutableBufferPointer { ysBuf in
                lengths.withUnsafeMutableBufferPointer { lengthsBuf in
                    if let duringExport { MainActor.assumeIsolated { duringExport() } }
                    guard xsCount > 0, lengthsCount > 0,
                          let xsPtr = xsBuf.baseAddress, let ysPtr = ysBuf.baseAddress,
                          let lengthsPtr = lengthsBuf.baseAddress else { return [] }
                    let strokeCount = Int(zeus_visual_ink_smoothed(
                        box, xsPtr, ysPtr, lengthsPtr, Int32(lengthsCount), Int32(xsCount)))
                    guard strokeCount > 0 else { return [] }
                    var strokes: [[CGPoint]] = []
                    var start = 0
                    let limit = min(strokeCount, lengthsCount)
                    for index in 0..<limit {
                        let count = Int(lengthsPtr[index])
                        guard count > 0, start >= 0, start + count <= xsCount else { break }
                        var points: [CGPoint] = []
                        points.reserveCapacity(count)
                        for offset in 0..<count {
                            points.append(CGPoint(x: xsPtr[start + offset], y: ysPtr[start + offset]))
                        }
                        strokes.append(points)
                        start += count
                    }
                    return strokes
                }
            }
        }
    }
}
