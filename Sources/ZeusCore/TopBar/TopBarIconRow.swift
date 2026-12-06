import CoreGraphics
import Foundation

/// Placement and press scale for the open notch's icon row.
///
/// The row uses the full width it is given. Every icon, including the last, uses the same
/// click-grow scale. Home content drops by about 2% of the screen height so the cards sit
/// clear of the camera housing. This type does not draw, and a passing unit test is not
/// on-screen acceptance.
public enum TopBarIconRow {
    /// Click grows an icon. The shared control scale (`MotionTokens.pressScale`) still shrinks.
    public static let growScale: CGFloat = 1.08
    /// Home sits this fraction of the screen height lower than the other pages.
    public static let homeDropFraction: CGFloat = 0.02

    /// Half the overflow of a grown trailing icon, so the last icon is not flush with the clip.
    public static func edgeSlack(icon: CGFloat = GlanceTopBar.moreSize) -> CGFloat {
        guard icon.isFinite, icon > 0 else { return 0 }
        return icon * (growScale - 1) / 2
    }

    /// Leading edge of each icon. Equal gaps fill `width`. A row that does not fit still
    /// places every icon, including the last; it is not dropped.
    public static func origins(sizes: [CGFloat], width: CGFloat, edge: CGFloat) -> [CGFloat] {
        let count = sizes.count
        guard count > 0 else { return [] }
        guard width.isFinite, width > 0 else { return Array(repeating: 0, count: count) }
        let finite = sizes.map { $0.isFinite && $0 > 0 ? $0 : 0 }
        let safeEdge = edge.isFinite ? max(0, edge) : 0
        let content = finite.reduce(0, +)
        if count == 1 {
            return [(width - finite[0]) / 2]
        }
        let room = width - 2 * safeEdge - content
        if room <= 0 {
            var cursor = safeEdge
            return finite.map { size in
                let origin = cursor
                cursor += size
                return origin
            }
        }
        let gap = room / CGFloat(count - 1)
        var cursor = safeEdge
        return finite.map { size in
            let origin = cursor
            cursor += size + gap
            return origin
        }
    }

    /// Pressed scale for one icon. The last index grows by the same amount as the first.
    /// Reduce Motion, a release, and an index outside the row stay at 1.
    public static func clickScale(index: Int, count: Int, pressed: Bool, reduceMotion: Bool) -> CGFloat {
        guard pressed, !reduceMotion, count > 0, (0..<count).contains(index) else { return 1 }
        return growScale
    }

    /// How far Home drops on a screen of `screenHeight` points. Zero when the height is unusable.
    /// Rounded to a tenth of a point so the "~2%" is stable.
    public static func homeDrop(screenHeight: CGFloat) -> CGFloat {
        guard screenHeight.isFinite, screenHeight > 0 else { return 0 }
        return (screenHeight * homeDropFraction * 10).rounded() / 10
    }
}
