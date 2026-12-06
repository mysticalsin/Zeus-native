import Foundation

/// Whether an explain turn or a walkthrough may capture the screen, treat those pixels as current,
/// and show its guidance in someone else's screen share.
///
/// Capture runs only when Screen Recording is already granted. This decision never requests
/// permission. Zeus pixels are never part of an image sent onward: the capture sites exclude
/// this app. A walkthrough step aimed at a different capture waits for a matching one. One failed
/// refresh does not ask again. Guidance follows the share switch, including during a meeting, and
/// stays hidden during a private teleprompter session.
public enum CaptureSharePlan {
    public enum Lane: String, Equatable, Sendable {
        case explain
        case walkthrough
    }

    public struct Input: Equatable, Sendable {
        public var lane: Lane
        public var screenRecordingGranted: Bool
        public var showInScreenSharing: Bool
        public var meetingActive: Bool
        public var teleprompterSessionHidden: Bool
        /// Explain attaches pixels only when the owner allowed seeing the screen.
        public var seeScreen: Bool
        /// The capture a step was aimed at. Nil when this moment has no aimed capture.
        public var aimedCapture: Int?
        /// The capture currently held. Nil when nothing is held.
        public var heldCapture: Int?
        /// A refresh was already attempted and returned no pixels. Do not ask again for this step.
        public var refreshFailed: Bool

        public init(lane: Lane, screenRecordingGranted: Bool, showInScreenSharing: Bool, meetingActive: Bool,
                    teleprompterSessionHidden: Bool, seeScreen: Bool, aimedCapture: Int?, heldCapture: Int?,
                    refreshFailed: Bool = false) {
            self.lane = lane
            self.screenRecordingGranted = screenRecordingGranted
            self.showInScreenSharing = showInScreenSharing
            self.meetingActive = meetingActive
            self.teleprompterSessionHidden = teleprompterSessionHidden
            self.seeScreen = seeScreen
            self.aimedCapture = aimedCapture
            self.heldCapture = heldCapture
            self.refreshFailed = refreshFailed
        }
    }

    public struct Decision: Equatable, Sendable {
        /// Explain cards, explain drawings, and the walkthrough ring follow the share switch.
        public var guidanceVisibleInShare: Bool
        /// The image sent onward never includes Zeus windows.
        public var excludeZeusFromModelImage: Bool
        /// A capture may run. False means do not capture and do not request permission.
        public var mayCapture: Bool
        /// The held pixels are not the ones this step needs, and a capture is allowed.
        public var needsFreshCapture: Bool
        /// The held pixels match this step and may be used. A mismatched or missing capture does not.
        public var attachPixels: Bool

        public init(guidanceVisibleInShare: Bool, excludeZeusFromModelImage: Bool, mayCapture: Bool,
                    needsFreshCapture: Bool, attachPixels: Bool) {
            self.guidanceVisibleInShare = guidanceVisibleInShare
            self.excludeZeusFromModelImage = excludeZeusFromModelImage
            self.mayCapture = mayCapture
            self.needsFreshCapture = needsFreshCapture
            self.attachPixels = attachPixels
        }
    }

    public static func decide(_ input: Input) -> Decision {
        let visible = ZeusScreenSharePolicy.zeusSurfacesVisible(
            showInScreenSharing: input.showInScreenSharing,
            meetingActive: input.meetingActive,
            teleprompterSessionHidden: input.teleprompterSessionHidden)
        let mayCapture = input.screenRecordingGranted
        let matchesAim = input.aimedCapture == nil || input.heldCapture == input.aimedCapture
        let asking: Bool
        switch input.lane {
        case .walkthrough:
            asking = input.aimedCapture != nil && input.heldCapture != input.aimedCapture
        case .explain:
            let missing = input.heldCapture == nil
            let mismatched = input.aimedCapture != nil && input.heldCapture != input.aimedCapture
            asking = input.seeScreen && (missing || mismatched)
        }
        let needsFreshCapture = asking && mayCapture && !input.refreshFailed
        let attach: Bool
        switch input.lane {
        case .explain:
            attach = input.seeScreen && mayCapture && input.heldCapture != nil && matchesAim && !needsFreshCapture
        case .walkthrough:
            attach = mayCapture && input.heldCapture != nil && matchesAim && !needsFreshCapture
        }
        return Decision(
            guidanceVisibleInShare: visible,
            excludeZeusFromModelImage: true,
            mayCapture: mayCapture,
            needsFreshCapture: needsFreshCapture,
            attachPixels: attach)
    }
}
