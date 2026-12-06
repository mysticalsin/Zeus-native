import Foundation

/// A public candidate and the Zeus module it maps to.
///
/// `integrate` is true only when Zeus already depends on that code or already
/// has an adapter. Unselected packages stay out. None of these rows is evidence
/// of another product's private stack.
public struct AssistantBuildingBlock: Equatable, Sendable {
    public var name: String
    public var url: String
    public var zeusModule: String
    public var integrate: Bool
    public var reason: String

    public init(name: String, url: String, zeusModule: String, integrate: Bool, reason: String) {
        self.name = name
        self.url = url
        self.zeusModule = zeusModule
        self.integrate = integrate
        self.reason = reason
    }
}

public enum AssistantBuildingBlocks {
    public static let blocks: [AssistantBuildingBlock] = [
        AssistantBuildingBlock(
            name: "FluidAudio",
            url: "https://github.com/FluidInference/FluidAudio",
            zeusModule: "Package.swift FluidAudio 0.18.0, used by the Zeus speech target",
            integrate: true,
            reason: "Already the local speech candidate. This delivery does not add another copy."),
        AssistantBuildingBlock(
            name: "Argmax WhisperKit",
            url: "https://github.com/argmaxinc/argmax-oss-swift",
            zeusModule: "ZeusWhisperKit, argmax-oss-swift from 1.1.1",
            integrate: true,
            reason: "WhisperKit is already behind ZeusWhisperKit. TTSKit is a separate product and is not added."),
        AssistantBuildingBlock(
            name: "LiveKit Agents",
            url: "https://github.com/livekit/agents",
            zeusModule: "none",
            integrate: false,
            reason: "Optional server orchestration. Zeus does not depend on it."),
        AssistantBuildingBlock(
            name: "OpenAI Realtime",
            url: "https://github.com/openai/openai-realtime-console",
            zeusModule: "Sources/ZeusCore/Voice/OpenAILiveProtocol.swift",
            integrate: true,
            reason: "Zeus already has an opt-in live protocol adapter. The console repository is a reference, not a dependency."),
        AssistantBuildingBlock(
            name: "ElevenLabs",
            url: "https://github.com/elevenlabs/elevenlabs-js",
            zeusModule: "Sources/ZeusCore/Pointing/PointingSpeechAlignment.swift and VoiceQuality.swift",
            integrate: true,
            reason: "Zeus already speaks through an ElevenLabs adapter with timestamp chunks. The JavaScript SDK is not added."),
        AssistantBuildingBlock(
            name: "Three.js",
            url: "https://github.com/mrdoob/three.js",
            zeusModule: "Sources/ZeusCore/Explanation/ExplanationModel3D.swift",
            integrate: false,
            reason: "3D stays on the native explanation primitives. A WebView renderer is not added."),
        AssistantBuildingBlock(
            name: "Excalidraw",
            url: "https://github.com/excalidraw/excalidraw",
            zeusModule: "none",
            integrate: false,
            reason: "Editing stays on the explanation reducer and the sibling scene snapshot. Excalidraw is not added."),
        AssistantBuildingBlock(
            name: "OBS Studio",
            url: "https://github.com/obsproject/obs-studio",
            zeusModule: "Sources/ZeusCore/Assistant/AssistantParityStudy.swift",
            integrate: false,
            reason: "The parity harness records paths and beat annotations. It does not vendor or launch OBS."),
    ]

    public static var newlyAddedPackages: [AssistantBuildingBlock] {
        blocks.filter { $0.integrate && $0.zeusModule == "none" }
    }
}
