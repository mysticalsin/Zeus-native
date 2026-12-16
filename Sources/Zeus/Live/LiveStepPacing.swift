import CoreGraphics
import Foundation
import ZeusCore

/// The seam for steps that post HID events. `post(_:)` on the host is synchronous, so the tap cannot hold a HID
/// step back in Watch mode on its own. The HID poster (lane L3) calls `await LiveStepPacing.shared.beforeStep(...)`
/// just before it posts, and the cursor glides to the target and, in Watch, arrives before the event goes out.
/// With no Live session running the call returns at once.
@MainActor
final class LiveStepPacing {
    static let shared = LiveStepPacing()

    /// Installed by `LiveHostTap` while a session owns the host: glide to a point (AppKit coordinates) and say
    /// how many milliseconds the step must wait before it acts.
    var glideAndDelay: (@MainActor (CGPoint) -> Int)?
    /// The host's sleep, so tests and the synthetic desktop control time.
    var sleep: (@MainActor (Int) async -> Void)?

    /// Waits for the cursor at `point` (AppKit points). Returns false when Live ended the run meanwhile and the
    /// step must not post.
    func beforeStep(at point: CGPoint) async -> Bool {
        guard let glideAndDelay else { return true }
        let waitMs = glideAndDelay(point)
        if waitMs > 0, let sleep { await sleep(waitMs) }
        return isRunAllowed?() ?? true
    }

    /// True while the session lets steps post (false once stop or takeover set the kill flag).
    var isRunAllowed: (@MainActor () -> Bool)?
}
