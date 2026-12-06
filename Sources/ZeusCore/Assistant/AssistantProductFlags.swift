import Foundation

/// Opt-in switches for the assistant product. Defaults stay off.
///
/// Camera capture is never a screen-assistance path. Zeus Desk (#754) stays off.
/// Generated images require both consent and a spend approval; either missing
/// turns the switch off. These flags do not grant a permission by themselves.
public struct AssistantProductFlags: Equatable, Sendable {
    public var screenContext: Bool
    public var systemAudio: Bool
    public var cameraForScreenAssistance: Bool
    public var generatedImages: Bool
    public var generatedImageConsent: Bool
    public var generatedImageSpendApproved: Bool
    public var realtimeDuplex: Bool
    public var continuousCapture: Bool
    public var retainRawMedia: Bool
    public var zeusDesk: Bool

    public init(screenContext: Bool = false, systemAudio: Bool = false,
                cameraForScreenAssistance: Bool = false, generatedImages: Bool = false,
                generatedImageConsent: Bool = false, generatedImageSpendApproved: Bool = false,
                realtimeDuplex: Bool = false, continuousCapture: Bool = false,
                retainRawMedia: Bool = false, zeusDesk: Bool = false) {
        self.screenContext = screenContext
        self.systemAudio = systemAudio
        self.cameraForScreenAssistance = cameraForScreenAssistance
        self.generatedImages = generatedImages
        self.generatedImageConsent = generatedImageConsent
        self.generatedImageSpendApproved = generatedImageSpendApproved
        self.realtimeDuplex = realtimeDuplex
        self.continuousCapture = continuousCapture
        self.retainRawMedia = retainRawMedia
        self.zeusDesk = zeusDesk
    }

    public static let productDefaults = AssistantProductFlags()

    /// Forces the held and unsafe switches off. Consent without spend, or spend
    /// without consent, cannot leave generated images on.
    public func sanitized() -> AssistantProductFlags {
        var copy = self
        copy.cameraForScreenAssistance = false
        copy.zeusDesk = false
        if !generatedImageConsent || !generatedImageSpendApproved {
            copy.generatedImages = false
        }
        return copy
    }

    public var allowsGeneratedImage: Bool { sanitized().generatedImages }
}
