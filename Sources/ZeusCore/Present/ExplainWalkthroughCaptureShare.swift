import Foundation

/// Whether an explain or a walkthrough may capture the screen, and whether those
/// pixels may leave the Mac. This type does not capture, prompt, upload, draw,
/// or read a setting. Callers pass consent they already hold.
///
/// A local explain never attaches pixels to a model. A walkthrough may, and only
/// when the launch keeps images out of a saved session and the capture revision
/// still matches the step. Zeus surfaces stay hidden from an outward screen share
/// until the owner turns that on, including while a private teleprompter is up.
public enum ExplainWalkthroughCaptureShare {
    public enum Purpose: String, Sendable, Equatable {
        case explain
        case walkthrough
    }

    /// `local` stays on this Mac for a frame or a point. `model` may be attached
    /// to an image-capable request. `withheld` means nothing was captured.
    public enum PixelShare: String, Sendable, Equatable {
        case withheld
        case local
        case model
    }

    public enum Withhold: String, Sendable, Equatable {
        case permissionOff
        case notCaptured
        case turnedOff
        case imagesBlocked
    }

    public struct Input: Sendable, Equatable {
        public var purpose: Purpose
        public var permissionGranted: Bool
        public var seeScreen: Bool
        public var drawConsent: Bool
        public var restricted: Bool
        public var pageRoute: Bool
        public var launchKeepsImagesPrivate: Bool
        public var showInScreenSharing: Bool
        public var textAnswersIt: Bool
        public var meetingActive: Bool
        public var teleprompterSessionHidden: Bool
        public var stepRevision: Int?
        public var heldRevision: Int?

        public init(purpose: Purpose, permissionGranted: Bool, seeScreen: Bool, drawConsent: Bool,
                    restricted: Bool, pageRoute: Bool, launchKeepsImagesPrivate: Bool, showInScreenSharing: Bool,
                    textAnswersIt: Bool = false, meetingActive: Bool = false, teleprompterSessionHidden: Bool = false,
                    stepRevision: Int? = nil, heldRevision: Int? = nil) {
            self.purpose = purpose
            self.permissionGranted = permissionGranted
            self.seeScreen = seeScreen
            self.drawConsent = drawConsent
            self.restricted = restricted
            self.pageRoute = pageRoute
            self.launchKeepsImagesPrivate = launchKeepsImagesPrivate
            self.showInScreenSharing = showInScreenSharing
            self.textAnswersIt = textAnswersIt
            self.meetingActive = meetingActive
            self.teleprompterSessionHidden = teleprompterSessionHidden
            self.stepRevision = stepRevision
            self.heldRevision = heldRevision
        }
    }

    public struct Path: Sendable, Equatable {
        public var purpose: Purpose
        public var capture: Bool
        public var pixels: PixelShare
        public var surfacesVisibleInShare: Bool
        /// The walkthrough step named a different capture than the one being held.
        public var stale: Bool
        public var withhold: Withhold?

        public init(purpose: Purpose, capture: Bool, pixels: PixelShare, surfacesVisibleInShare: Bool,
                    stale: Bool, withhold: Withhold?) {
            self.purpose = purpose
            self.capture = capture
            self.pixels = pixels
            self.surfacesVisibleInShare = surfacesVisibleInShare
            self.stale = stale
            self.withhold = withhold
        }

        /// Pixels may be attached to a model request. A stale capture may not.
        public var sharesWithModel: Bool { pixels == .model && !stale }
    }

    public static func path(_ input: Input) -> Path {
        let visible = ZeusScreenSharePolicy.zeusSurfacesVisible(
            showInScreenSharing: input.showInScreenSharing,
            meetingActive: input.meetingActive,
            teleprompterSessionHidden: input.teleprompterSessionHidden)
        let stale = input.purpose == .walkthrough
            && input.stepRevision != nil
            && input.stepRevision != input.heldRevision
        if input.restricted || input.pageRoute {
            return withheld(input.purpose, visible: visible, stale: stale, reason: .notCaptured)
        }
        if !input.permissionGranted {
            return withheld(input.purpose, visible: visible, stale: stale, reason: .permissionOff)
        }
        if input.textAnswersIt && !input.seeScreen {
            return withheld(input.purpose, visible: visible, stale: stale, reason: .notCaptured)
        }
        guard input.seeScreen || input.drawConsent else {
            return withheld(input.purpose, visible: visible, stale: stale, reason: .turnedOff)
        }
        switch input.purpose {
        case .explain:
            return Path(purpose: .explain, capture: true, pixels: .local,
                        surfacesVisibleInShare: visible, stale: false, withhold: nil)
        case .walkthrough:
            if input.launchKeepsImagesPrivate {
                return Path(purpose: .walkthrough, capture: true, pixels: .model,
                            surfacesVisibleInShare: visible, stale: stale, withhold: nil)
            }
            return Path(purpose: .walkthrough, capture: true, pixels: .local,
                        surfacesVisibleInShare: visible, stale: stale, withhold: .imagesBlocked)
        }
    }

    private static func withheld(_ purpose: Purpose, visible: Bool, stale: Bool, reason: Withhold) -> Path {
        Path(purpose: purpose, capture: false, pixels: .withheld,
             surfacesVisibleInShare: visible, stale: purpose == .walkthrough && stale, withhold: reason)
    }
}
