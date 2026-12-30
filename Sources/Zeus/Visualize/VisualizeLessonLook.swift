import AppKit
import SceneKit
import ZeusCore

/// The one place that decides how a lesson part and a lesson scene look. A later materials and quality
/// upgrade replaces the two functions here (`material(for:theme:doubleSided:)` and
/// `scenePost(for:)`) and nothing else in the hologram or Studio code has to change.
///
/// Today: the Visualize studio light rig, clay tones and edge lines, exactly as Studio renders them,
/// with no cast shadows in hologram mode.
@MainActor
enum VisualizeLessonLook {
    /// A new part grows in over this long (scale 0.85 to 1, opacity 0 to 1, ease-out). Reduce Motion: none.
    static let growInDuration: Double = 0.3
    static let growInStartScale: Double = 0.85

    /// Scene-level render settings, so quality lives in one table.
    struct ScenePost: Equatable {
        var antialiasing: SCNAntialiasingMode
        var wantsHDR: Bool
        var exposureOffset: Double
        /// Whether the key light casts a shadow map. Never in hologram mode: the object floats clean.
        var castsShadows: Bool
        var environmentIntensityLight: Double
        var environmentIntensityDark: Double
    }

    static func scenePost(for presentation: VisualizePresentation) -> ScenePost {
        ScenePost(
            antialiasing: .multisampling4X,
            wantsHDR: true,
            exposureOffset: 0.05,
            castsShadows: presentation == .studio,
            environmentIntensityLight: 0.95,
            environmentIntensityDark: 0.72
        )
    }

    /// The material for one part. The part's tone is its role (clay tones, accent, glass-like opacity).
    static func material(for spec: VisualizePartSpec, theme: VisualizeTheme, doubleSided: Bool) -> SCNMaterial {
        VisualizeCADGeometry.makeMaterial(
            tone: spec.tone,
            finish: spec.finish,
            opacity: spec.opacity,
            theme: theme,
            doubleSided: doubleSided
        )
    }
}
