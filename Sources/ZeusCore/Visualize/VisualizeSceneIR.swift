import Foundation

/// Portable Scene IR, incremental streaming NDJSON parser, and single-source-of-truth Director
/// state machine for Zeus's native Visualize engine (adapted from Aaryan1524/Visualize, MIT License).

public struct VisualizeVec3: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double

    public static let zero = VisualizeVec3(x: 0, y: 0, z: 0)
    public static let one = VisualizeVec3(x: 1, y: 1, z: 1)

    public init(x: Double, y: Double, z: Double) {
        self.x = x.isFinite ? x : 0
        self.y = y.isFinite ? y : 0
        self.z = z.isFinite ? z : 0
    }

    private enum CodingKeys: String, CodingKey {
        case x, y, z
    }

    public init(from decoder: Decoder) throws {
        if var arr = try? decoder.unkeyedContainer() {
            let x = (try? arr.decode(Double.self)) ?? 0
            let y = (try? arr.decode(Double.self)) ?? 0
            let z = (try? arr.decode(Double.self)) ?? 0
            self.init(x: x, y: y, z: z)
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let x = (try? c.decodeIfPresent(Double.self, forKey: .x)) ?? 0
        let y = (try? c.decodeIfPresent(Double.self, forKey: .y)) ?? 0
        let z = (try? c.decodeIfPresent(Double.self, forKey: .z)) ?? 0
        self.init(x: x, y: y, z: z)
    }

    public func encode(to encoder: Encoder) throws {
        var arr = encoder.unkeyedContainer()
        try arr.encode(x)
        try arr.encode(y)
        try arr.encode(z)
    }
}

public struct VisualizeCameraPose: Codable, Equatable, Sendable {
    public var position: VisualizeVec3
    public var target: VisualizeVec3
    public var fov: Double
    public var orthographic: Bool

    public static let defaultPose = VisualizeCameraPose(
        position: VisualizeVec3(x: 7.2, y: 4.1, z: 8.6),
        target: VisualizeVec3(x: 0, y: 0.6, z: 0),
        fov: 26,
        orthographic: false
    )

    public init(
        position: VisualizeVec3,
        target: VisualizeVec3 = .zero,
        fov: Double = 26,
        orthographic: Bool = false
    ) {
        self.position = position
        self.target = target
        self.fov = min(65, max(12, fov.isFinite ? fov : 26))
        self.orthographic = orthographic
    }

    private enum CodingKeys: String, CodingKey {
        case position, pos, target, lookAt, fov, orthographic, ortho
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let pos = (try? c.decodeIfPresent(VisualizeVec3.self, forKey: .position))
            ?? (try? c.decodeIfPresent(VisualizeVec3.self, forKey: .pos))
            ?? Self.defaultPose.position
        let tgt = (try? c.decodeIfPresent(VisualizeVec3.self, forKey: .target))
            ?? (try? c.decodeIfPresent(VisualizeVec3.self, forKey: .lookAt))
            ?? .zero
        let fov = (try? c.decodeIfPresent(Double.self, forKey: .fov)) ?? 26
        let ortho = (try? c.decodeIfPresent(Bool.self, forKey: .orthographic))
            ?? (try? c.decodeIfPresent(Bool.self, forKey: .ortho))
            ?? false
        self.init(position: pos, target: tgt, fov: fov, orthographic: ortho)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(position, forKey: .position)
        try c.encode(target, forKey: .target)
        try c.encode(fov, forKey: .fov)
        try c.encode(orthographic, forKey: .orthographic)
    }
}

public struct VisualizeVariant: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let label: String
    public let shortLabel: String?

    public init(id: String, label: String, shortLabel: String? = nil) {
        self.id = id.trimmingCharacters(in: .whitespacesAndNewlines)
        self.label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        self.shortLabel = shortLabel?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public struct VisualizeControl: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let label: String
    public let unit: String
    public let min: Double
    public let max: Double
    public let step: Double
    public let defaultValue: Double
    public let decimals: Int

    public init(
        id: String,
        label: String,
        unit: String = "",
        min: Double = 0,
        max: Double = 100,
        step: Double = 1,
        defaultValue: Double = 50,
        decimals: Int = 0
    ) {
        self.id = id.trimmingCharacters(in: .whitespacesAndNewlines)
        self.label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        self.unit = unit
        let lo = Swift.min(1e6, Swift.max(-1e6, min.isFinite ? min : 0))
        let hiRaw = Swift.min(1e6, Swift.max(-1e6, max.isFinite ? max : lo + 100))
        let hi = hiRaw > lo ? hiRaw : lo + 1
        self.min = lo
        self.max = hi
        let span = hi - lo
        let rawStep = (step.isFinite && step > 0) ? Swift.min(step, span) : (span / 20.0)
        self.step = Swift.max(span / 200.0, rawStep)
        let clampedDefault = Swift.min(hi, Swift.max(lo, defaultValue.isFinite ? defaultValue : lo))
        self.defaultValue = clampedDefault
        self.decimals = Swift.min(3, Swift.max(0, decimals))
    }

    private enum CodingKeys: String, CodingKey {
        case id, label, unit, min, max, step, defaultValue, value, decimals
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let id = (try? c.decode(String.self, forKey: .id)) ?? "control"
        let label = (try? c.decodeIfPresent(String.self, forKey: .label)) ?? id
        let unit = (try? c.decodeIfPresent(String.self, forKey: .unit)) ?? ""
        let minVal = (try? c.decodeIfPresent(Double.self, forKey: .min)) ?? 0
        let maxVal = (try? c.decodeIfPresent(Double.self, forKey: .max)) ?? 100
        let stepVal = (try? c.decodeIfPresent(Double.self, forKey: .step)) ?? 1
        let defVal = (try? c.decodeIfPresent(Double.self, forKey: .defaultValue))
            ?? (try? c.decodeIfPresent(Double.self, forKey: .value))
            ?? minVal
        let dec = (try? c.decodeIfPresent(Int.self, forKey: .decimals)) ?? 0
        self.init(id: id, label: label, unit: unit, min: minVal, max: maxVal, step: stepVal, defaultValue: defVal, decimals: dec)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(label, forKey: .label)
        try c.encode(unit, forKey: .unit)
        try c.encode(min, forKey: .min)
        try c.encode(max, forKey: .max)
        try c.encode(step, forKey: .step)
        try c.encode(defaultValue, forKey: .defaultValue)
        try c.encode(decimals, forKey: .decimals)
    }
}

public struct VisualizeTelemetrySpec: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let label: String
    public let expr: String
    public let unit: String
    public let decimals: Int
    public let accent: VisualizeTone?

    public init(
        id: String,
        label: String,
        expr: String,
        unit: String = "",
        decimals: Int = 1,
        accent: VisualizeTone? = nil
    ) {
        self.id = id
        self.label = label
        self.expr = expr
        self.unit = unit
        self.decimals = min(3, max(0, decimals))
        self.accent = accent
    }

    private enum CodingKeys: String, CodingKey {
        case id, label, expr, unit, decimals, accent
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        let label = (try? c.decodeIfPresent(String.self, forKey: .label)) ?? id
        let expr = (try? c.decodeIfPresent(String.self, forKey: .expr)) ?? "0"
        let unit = (try? c.decodeIfPresent(String.self, forKey: .unit)) ?? ""
        let decimals = (try? c.decodeIfPresent(Int.self, forKey: .decimals)) ?? 1
        let accentRaw = try? c.decodeIfPresent(String.self, forKey: .accent)
        let accent = accentRaw.map { VisualizeTone.parse($0, default: .orange) }
        self.init(id: id, label: label, expr: expr, unit: unit, decimals: decimals, accent: accent)
    }
}

/// What a stream is for: the interactive Studio stage or a narrated Live Lesson.
public enum VisualizeMode: String, Codable, Equatable, Sendable {
    case studio
    case lesson

    public static func parse(_ raw: String?) -> VisualizeMode {
        raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "lesson" ? .lesson : .studio
    }
}

/// Where the scene is shown: the borderless hologram panel or the regular Studio stage.
public enum VisualizePresentation: String, Codable, Equatable, Sendable {
    case hologram
    case studio

    public static func parse(_ raw: String?) -> VisualizePresentation? {
        switch raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "hologram": .hologram
        case "studio": .studio
        default: nil
        }
    }
}

public struct VisualizeHeader: Codable, Equatable, Sendable {
    public var engine: VisualizeEngineKind
    public var title: String
    public var subtitle: String
    public var theme: VisualizeTheme
    public var camera: VisualizeCameraPose?
    public var variants: [VisualizeVariant]
    public var defaultVariant: String?
    public var controls: [VisualizeControl]
    public var telemetry: [VisualizeTelemetrySpec]
    public var mode: VisualizeMode
    public var presentation: VisualizePresentation

    public init(
        engine: VisualizeEngineKind,
        title: String,
        subtitle: String = "",
        theme: VisualizeTheme = .light,
        camera: VisualizeCameraPose? = nil,
        variants: [VisualizeVariant] = [],
        defaultVariant: String? = nil,
        controls: [VisualizeControl] = [],
        telemetry: [VisualizeTelemetrySpec] = [],
        mode: VisualizeMode = .studio,
        presentation: VisualizePresentation? = nil
    ) {
        self.engine = engine
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.subtitle = subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        self.theme = theme
        self.camera = camera
        self.variants = Array(variants.prefix(4))
        self.defaultVariant = defaultVariant ?? variants.first?.id
        self.controls = Array(controls.prefix(VisualizeStreamParser.maxControls))
        self.telemetry = Array(telemetry.prefix(VisualizeStreamParser.maxTelemetry))
        self.mode = mode
        // A lesson defaults to the hologram panel (decision U2); Studio streams stay on the stage.
        self.presentation = presentation ?? (mode == .lesson ? .hologram : .studio)
    }

    private enum CodingKeys: String, CodingKey {
        case engine, title, subtitle, theme, camera, variants, defaultVariant, controls, telemetry, mode, presentation
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let engineRaw = (try? c.decodeIfPresent(String.self, forKey: .engine))?.uppercased() ?? "A"
        let engine: VisualizeEngineKind = (engineRaw == "C" || engineRaw == "2D" || engineRaw == "CONCEPTUAL") ? .engineC : .engineA
        let title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? "Interactive Visualization"
        let subtitle = (try? c.decodeIfPresent(String.self, forKey: .subtitle)) ?? ""
        let themeRaw = (try? c.decodeIfPresent(String.self, forKey: .theme))?.lowercased() ?? "light"
        let theme: VisualizeTheme = themeRaw == "dark" ? .dark : .light
        let camera = try? c.decodeIfPresent(VisualizeCameraPose.self, forKey: .camera)
        let variants = (try? c.decodeIfPresent([VisualizeVariant].self, forKey: .variants)) ?? []
        let defaultVariant = try? c.decodeIfPresent(String.self, forKey: .defaultVariant)
        let controls = (try? c.decodeIfPresent([VisualizeControl].self, forKey: .controls)) ?? []
        let telemetry = (try? c.decodeIfPresent([VisualizeTelemetrySpec].self, forKey: .telemetry)) ?? []
        let mode = VisualizeMode.parse(try? c.decodeIfPresent(String.self, forKey: .mode))
        let presentation = VisualizePresentation.parse(try? c.decodeIfPresent(String.self, forKey: .presentation))
        self.init(
            engine: engine,
            title: title,
            subtitle: subtitle,
            theme: theme,
            camera: camera,
            variants: variants,
            defaultVariant: defaultVariant,
            controls: controls,
            telemetry: telemetry,
            mode: mode,
            presentation: presentation
        )
    }
}

// MARK: - Engine A (3D Physical CAD Studio) Parts

public enum VisualizeFinish: String, Codable, Equatable, Sendable, CaseIterable {
    case clay
    case carbon
    case brushed
    case hexMesh
    case panelSeams
    case tread
    case woodGrain
    case lacquer
    case felt
    case castBronze
    case glass
    case emissive

    public static func parse(_ raw: String?) -> VisualizeFinish {
        guard let raw else { return .clay }
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch key {
        case "carbon", "carbonfiber", "carbon_fiber", "weave": return .carbon
        case "brushed", "aluminum", "metal", "steel", "titanium": return .brushed
        case "hexmesh", "hex_mesh", "mesh", "grille": return .hexMesh
        case "panelseams", "panel_seams", "panels", "chassis": return .panelSeams
        case "tread", "tire", "rubber": return .tread
        case "woodgrain", "wood_grain", "wood", "spruce": return .woodGrain
        case "lacquer", "gloss", "paint", "body": return .lacquer
        case "felt", "matte", "fabric": return .felt
        case "castbronze", "cast_bronze", "bronze", "brass", "copper": return .castBronze
        case "glass", "acrylic", "polycarbonate", "clear": return .glass
        case "emissive", "glow", "plasma", "flame": return .emissive
        default: return .clay
        }
    }
}

/// All 32 Engine A procedural CAD & volumetric primitives (26 base primitives adapted from Aaryan1524/Visualize
/// plus carBody, sphere, cone, torus, arrow3D, and rayBeam for physics, optics, and vehicle cutaways).
public enum VisualizePartKind: String, Codable, Equatable, Sendable, CaseIterable {
    case loftedShell
    case carBody
    case airfoilWing
    case curvedRim
    case forgedWheel
    case cutawayCylinder
    case bladeRing
    case combustorRing
    case shaft
    case pipe
    case spring
    case gear
    case boxPlate
    case glassVessel
    case liquidVolume
    case gasVolume
    case pistonPlunger
    case fastenerRing
    case finArray
    case strut
    case strutBatch
    case tunedStrings
    case baseMount
    case sphere
    case cone
    case torus
    case arrow3D
    case airVolume
    case jetPlume
    case mistCone
    case flowRibbon
    case rayBeam

    public var isVolumetric: Bool {
        switch self {
        case .airVolume, .jetPlume, .mistCone, .flowRibbon, .gasVolume, .liquidVolume, .rayBeam: true
        default: false
        }
    }

    public static func parse(_ raw: String?) -> VisualizePartKind {
        guard let raw else { return .boxPlate }
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let exact = VisualizePartKind(rawValue: key) { return exact }
        switch key.lowercased().replacingOccurrences(of: "_", with: "").replacingOccurrences(of: "-", with: "") {
        case "carbody", "roadster", "car", "automobile", "vehicle": return .carBody
        case "loftedshell", "shell", "fuselage", "hull", "nacelle", "pod": return .loftedShell
        case "airfoilwing", "airfoil", "wing", "spoiler": return .airfoilWing
        case "curvedrim", "rim", "ring", "shroud": return .curvedRim
        case "forgedwheel", "wheel", "tire": return .forgedWheel
        case "cutawaycylinder", "cutaway", "tank", "copv", "cylinder", "casing", "drum": return .cutawayCylinder
        case "bladering", "fan", "rotor", "turbine", "compressor", "propeller", "impeller": return .bladeRing
        case "combustorring", "combustor", "burner", "flame": return .combustorRing
        case "shaft", "axle", "rod", "spindle": return .shaft
        case "pipe", "tube", "duct", "manifold", "conduit": return .pipe
        case "spring", "coil", "helix": return .spring
        case "gear", "cog", "sprocket": return .gear
        case "boxplate", "box", "plate", "block", "slab", "chassis": return .boxPlate
        case "glassvessel", "vessel", "chamber", "beaker", "bottle": return .glassVessel
        case "liquidvolume", "liquid", "fluid": return .liquidVolume
        case "gasvolume", "gas", "plenum": return .gasVolume
        case "pistonplunger", "piston", "plunger", "valve": return .pistonPlunger
        case "fastenerring", "bolts", "fasteners", "rivets": return .fastenerRing
        case "finarray", "fins", "heatsink", "radiator": return .finArray
        case "strut", "brace", "arm", "link": return .strut
        case "strutbatch", "truss", "frame", "lattice": return .strutBatch
        case "tunedstrings", "strings", "wires", "cables": return .tunedStrings
        case "basemount", "base", "track", "ground", "stand", "plinth": return .baseMount
        case "sphere", "orb", "planet", "ball", "atom", "nucleus", "electron": return .sphere
        case "cone", "nozzle", "funnel", "nosecone": return .cone
        case "torus", "donut", "ringcoil", "solenoid": return .torus
        case "arrow3d", "arrow", "vector", "forcevector", "velocityvector": return .arrow3D
        case "airvolume", "airflow", "suction", "bypass": return .airVolume
        case "jetplume", "plume", "thruster", "exhaust", "jet": return .jetPlume
        case "mistcone", "mist", "spray", "coldgas", "nozzleplume": return .mistCone
        case "flowribbon", "ribbon", "streamline", "thermal": return .flowRibbon
        case "raybeam", "ray", "laser", "beam", "lightray", "photon": return .rayBeam
        default: return .boxPlate
        }
    }
}

public struct VisualizePartSpec: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let kind: VisualizePartKind
    public let label: String?
    public let detail: String?
    public let parent: String?
    public let position: VisualizeVec3
    public let rotation: VisualizeVec3
    public let scale: VisualizeVec3
    public let size: VisualizeVec3
    public let radius: Double?
    public let innerRadius: Double?
    public let length: Double?
    public let thickness: Double?
    public let count: Int?
    public let pitch: Double?
    public let cutAngleDeg: Double?
    public let profile: [VisualizeVec3]?
    public let tone: VisualizeTone
    public let finish: VisualizeFinish
    public let opacity: Double
    public let edgeThresholdDeg: Double
    public let accent: VisualizeTone?
    public let visibleInVariants: [String]?

    public init(
        id: String,
        kind: VisualizePartKind,
        label: String? = nil,
        detail: String? = nil,
        parent: String? = nil,
        position: VisualizeVec3 = .zero,
        rotation: VisualizeVec3 = .zero,
        scale: VisualizeVec3 = .one,
        size: VisualizeVec3 = .one,
        radius: Double? = nil,
        innerRadius: Double? = nil,
        length: Double? = nil,
        thickness: Double? = nil,
        count: Int? = nil,
        pitch: Double? = nil,
        cutAngleDeg: Double? = nil,
        profile: [VisualizeVec3]? = nil,
        tone: VisualizeTone = .clayLight,
        finish: VisualizeFinish = .clay,
        opacity: Double = 1.0,
        edgeThresholdDeg: Double = 26,
        accent: VisualizeTone? = nil,
        visibleInVariants: [String]? = nil
    ) {
        self.id = id.trimmingCharacters(in: .whitespacesAndNewlines)
        self.kind = kind
        self.label = label
        let cleanDetail = detail?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.detail = (cleanDetail?.isEmpty == false) ? String(cleanDetail!.prefix(260)) : nil
        self.parent = parent
        self.position = position
        self.rotation = rotation
        self.scale = scale
        self.size = size
        self.radius = radius.flatMap { $0.isFinite ? max(0.01, $0) : nil }
        self.innerRadius = innerRadius.flatMap { $0.isFinite ? max(0.0, $0) : nil }
        self.length = length.flatMap { $0.isFinite ? max(0.01, $0) : nil }
        self.thickness = thickness.flatMap { $0.isFinite ? max(0.005, $0) : nil }
        self.count = count.map { min(64, max(1, $0)) }
        self.pitch = pitch.flatMap { $0.isFinite ? $0 : nil }
        self.cutAngleDeg = cutAngleDeg.flatMap { $0.isFinite ? min(300, max(0, $0)) : nil }
        self.profile = profile.map { Array($0.prefix(24)) }
        self.tone = tone
        self.finish = finish
        self.opacity = min(1.0, max(0.05, opacity.isFinite ? opacity : 1.0))
        self.edgeThresholdDeg = min(85, max(8, edgeThresholdDeg.isFinite ? edgeThresholdDeg : 26))
        self.accent = accent
        self.visibleInVariants = visibleInVariants
    }

    private enum CodingKeys: String, CodingKey {
        case id, kind, label, detail, description, role, parent, position, pos, rotation, rot, scale, size
        case radius, r, innerRadius, length, len, thickness, count, pitch
        case cutAngleDeg, cutDeg, profile, points, tone, color, finish, opacity
        case edgeThresholdDeg, accent, visibleInVariants, variants
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let id = (try? c.decode(String.self, forKey: .id)) ?? "part_\(Int.random(in: 100...999))"
        let kindRaw = try? c.decodeIfPresent(String.self, forKey: .kind)
        let kind = VisualizePartKind.parse(kindRaw)
        let label = try? c.decodeIfPresent(String.self, forKey: .label)
        let detail = (try? c.decodeIfPresent(String.self, forKey: .detail))
            ?? (try? c.decodeIfPresent(String.self, forKey: .description))
            ?? (try? c.decodeIfPresent(String.self, forKey: .role))
        let parent = try? c.decodeIfPresent(String.self, forKey: .parent)
        let position = (try? c.decodeIfPresent(VisualizeVec3.self, forKey: .position))
            ?? (try? c.decodeIfPresent(VisualizeVec3.self, forKey: .pos))
            ?? .zero
        let rotation = (try? c.decodeIfPresent(VisualizeVec3.self, forKey: .rotation))
            ?? (try? c.decodeIfPresent(VisualizeVec3.self, forKey: .rot))
            ?? .zero
        let scale = (try? c.decodeIfPresent(VisualizeVec3.self, forKey: .scale)) ?? .one
        let size = (try? c.decodeIfPresent(VisualizeVec3.self, forKey: .size)) ?? .one
        let radius = (try? c.decodeIfPresent(Double.self, forKey: .radius))
            ?? (try? c.decodeIfPresent(Double.self, forKey: .r))
        let innerRadius = try? c.decodeIfPresent(Double.self, forKey: .innerRadius)
        let length = (try? c.decodeIfPresent(Double.self, forKey: .length))
            ?? (try? c.decodeIfPresent(Double.self, forKey: .len))
        let thickness = try? c.decodeIfPresent(Double.self, forKey: .thickness)
        let count = try? c.decodeIfPresent(Int.self, forKey: .count)
        let pitch = try? c.decodeIfPresent(Double.self, forKey: .pitch)
        let cutAngleDeg = (try? c.decodeIfPresent(Double.self, forKey: .cutAngleDeg))
            ?? (try? c.decodeIfPresent(Double.self, forKey: .cutDeg))
        let profile = (try? c.decodeIfPresent([VisualizeVec3].self, forKey: .profile))
            ?? (try? c.decodeIfPresent([VisualizeVec3].self, forKey: .points))
        let toneRaw = (try? c.decodeIfPresent(String.self, forKey: .tone))
            ?? (try? c.decodeIfPresent(String.self, forKey: .color))
        let tone = VisualizeTone.parse(toneRaw, default: kind.isVolumetric ? .cobalt : .clayLight)
        let finishRaw = try? c.decodeIfPresent(String.self, forKey: .finish)
        let finish = VisualizeFinish.parse(finishRaw)
        let opacity = (try? c.decodeIfPresent(Double.self, forKey: .opacity)) ?? 1.0
        let edgeDeg = (try? c.decodeIfPresent(Double.self, forKey: .edgeThresholdDeg)) ?? 26
        let accentRaw = try? c.decodeIfPresent(String.self, forKey: .accent)
        let accent = accentRaw.map { VisualizeTone.parse($0, default: .orange) }
        let variants = (try? c.decodeIfPresent([String].self, forKey: .visibleInVariants))
            ?? (try? c.decodeIfPresent([String].self, forKey: .variants))
        self.init(
            id: id,
            kind: kind,
            label: label,
            detail: detail,
            parent: parent,
            position: position,
            rotation: rotation,
            scale: scale,
            size: size,
            radius: radius,
            innerRadius: innerRadius,
            length: length,
            thickness: thickness,
            count: count,
            pitch: pitch,
            cutAngleDeg: cutAngleDeg,
            profile: profile,
            tone: tone,
            finish: finish,
            opacity: opacity,
            edgeThresholdDeg: edgeDeg,
            accent: accent,
            visibleInVariants: variants
        )
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(kind, forKey: .kind)
        try c.encodeIfPresent(label, forKey: .label)
        try c.encodeIfPresent(detail, forKey: .detail)
        try c.encodeIfPresent(parent, forKey: .parent)
        try c.encode(position, forKey: .position)
        try c.encode(rotation, forKey: .rotation)
        try c.encode(scale, forKey: .scale)
        try c.encode(size, forKey: .size)
        try c.encodeIfPresent(radius, forKey: .radius)
        try c.encodeIfPresent(innerRadius, forKey: .innerRadius)
        try c.encodeIfPresent(length, forKey: .length)
        try c.encodeIfPresent(thickness, forKey: .thickness)
        try c.encodeIfPresent(count, forKey: .count)
        try c.encodeIfPresent(pitch, forKey: .pitch)
        try c.encodeIfPresent(cutAngleDeg, forKey: .cutAngleDeg)
        try c.encodeIfPresent(profile, forKey: .profile)
        try c.encode(tone, forKey: .tone)
        try c.encode(finish, forKey: .finish)
        try c.encode(opacity, forKey: .opacity)
        try c.encode(edgeThresholdDeg, forKey: .edgeThresholdDeg)
        try c.encodeIfPresent(accent, forKey: .accent)
        try c.encodeIfPresent(visibleInVariants, forKey: .visibleInVariants)
    }
}

// MARK: - Engine C (2D Tactile Braun/Rams Studio) Elements

public enum VisualizeElementKind: String, Codable, Equatable, Sendable, CaseIterable {
    case strip
    case track
    case arcLink
    case stageNode
    case flowPipe
    case plot
    case matrix

    public static func parse(_ raw: String?) -> VisualizeElementKind {
        guard let raw else { return .stageNode }
        if let exact = VisualizeElementKind(rawValue: raw) { return exact }
        switch raw.lowercased().replacingOccurrences(of: "_", with: "").replacingOccurrences(of: "-", with: "") {
        case "strip", "switchboard", "hashmap", "table", "keys", "array": return .strip
        case "track", "lane", "list", "queue", "ring", "slots": return .track
        case "arclink", "arc", "link", "pointer", "wire", "thread": return .arcLink
        case "flowpipe", "pipe", "bus", "channel", "stream": return .flowPipe
        case "plot", "graph", "chart", "curve", "wave", "function": return .plot
        case "matrix", "grid", "heatmap", "tensor", "attention", "table2d": return .matrix
        default: return .stageNode
        }
    }
}

public struct VisualizeElementSpec: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let kind: VisualizeElementKind
    public let label: String
    public let subtitle: String?
    public let detail: String?
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double
    public let items: [String]
    public let activeIndex: Int?
    public let promotedIndex: Int?
    public let evictedLabel: String?
    public let from: String?
    public let to: String?
    public let laneOffset: Double
    public let rate: Double
    public let tone: VisualizeTone
    public let accent: VisualizeTone?
    public let badge: String?
    public let headLabel: String?
    public let tailLabel: String?
    public let expr: String?
    public let xMin: Double?
    public let xMax: Double?
    public let yMin: Double?
    public let yMax: Double?
    public let xLabel: String?
    public let yLabel: String?
    public let rows: Int?
    public let cols: Int?
    public let values: [Double]?

    public init(
        id: String,
        kind: VisualizeElementKind,
        label: String,
        subtitle: String? = nil,
        detail: String? = nil,
        x: Double = 100,
        y: Double = 140,
        width: Double = 240,
        height: Double = 100,
        items: [String] = [],
        activeIndex: Int? = nil,
        promotedIndex: Int? = nil,
        evictedLabel: String? = nil,
        from: String? = nil,
        to: String? = nil,
        laneOffset: Double = 0,
        rate: Double = 1.0,
        tone: VisualizeTone = .clayLight,
        accent: VisualizeTone? = nil,
        badge: String? = nil,
        headLabel: String? = nil,
        tailLabel: String? = nil,
        expr: String? = nil,
        xMin: Double? = nil,
        xMax: Double? = nil,
        yMin: Double? = nil,
        yMax: Double? = nil,
        xLabel: String? = nil,
        yLabel: String? = nil,
        rows: Int? = nil,
        cols: Int? = nil,
        values: [Double]? = nil
    ) {
        self.id = id.trimmingCharacters(in: .whitespacesAndNewlines)
        self.kind = kind
        self.label = label
        self.subtitle = subtitle
        let cleanDetail = detail?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.detail = (cleanDetail?.isEmpty == false) ? String(cleanDetail!.prefix(260)) : nil
        self.x = min(980, max(20, x.isFinite ? x : 100))
        self.y = min(600, max(40, y.isFinite ? y : 140))
        self.width = min(920, max(40, width.isFinite ? width : 220))
        self.height = min(460, max(32, height.isFinite ? height : 92))
        self.items = Array(items.prefix(36))
        self.activeIndex = activeIndex
        self.promotedIndex = promotedIndex
        self.evictedLabel = evictedLabel
        self.from = from
        self.to = to
        self.laneOffset = min(240, max(-240, laneOffset.isFinite ? laneOffset : 0))
        self.rate = min(8, max(-8, rate.isFinite ? rate : 1.0))
        self.tone = tone
        self.accent = accent
        self.badge = badge
        self.headLabel = headLabel
        self.tailLabel = tailLabel
        self.expr = expr?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.xMin = xMin.flatMap { $0.isFinite ? $0 : nil }
        self.xMax = xMax.flatMap { $0.isFinite ? $0 : nil }
        self.yMin = yMin.flatMap { $0.isFinite ? $0 : nil }
        self.yMax = yMax.flatMap { $0.isFinite ? $0 : nil }
        self.xLabel = xLabel
        self.yLabel = yLabel
        self.rows = rows.map { min(8, max(1, $0)) }
        self.cols = cols.map { min(8, max(1, $0)) }
        self.values = values.map { Array($0.prefix(64)).map { $0.isFinite ? $0 : 0 } }
    }

    private enum CodingKeys: String, CodingKey {
        case id, kind, label, subtitle, detail, description, role, x, y, width, w, height, h
        case items, tiles, activeIndex, promotedIndex, evictedLabel
        case from, to, laneOffset, rate, tone, accent, badge
        case headLabel, tailLabel, expr, xMin, xMax, yMin, yMax, xLabel, yLabel
        case rows, cols, values
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let id = (try? c.decode(String.self, forKey: .id)) ?? "elem_\(Int.random(in: 100...999))"
        let kindRaw = try? c.decodeIfPresent(String.self, forKey: .kind)
        let kind = VisualizeElementKind.parse(kindRaw)
        let label = (try? c.decodeIfPresent(String.self, forKey: .label)) ?? id
        let subtitle = try? c.decodeIfPresent(String.self, forKey: .subtitle)
        let detail = (try? c.decodeIfPresent(String.self, forKey: .detail))
            ?? (try? c.decodeIfPresent(String.self, forKey: .description))
            ?? (try? c.decodeIfPresent(String.self, forKey: .role))
        let x = (try? c.decodeIfPresent(Double.self, forKey: .x)) ?? 100
        let y = (try? c.decodeIfPresent(Double.self, forKey: .y)) ?? 140
        let width = (try? c.decodeIfPresent(Double.self, forKey: .width))
            ?? (try? c.decodeIfPresent(Double.self, forKey: .w))
            ?? 240
        let height = (try? c.decodeIfPresent(Double.self, forKey: .height))
            ?? (try? c.decodeIfPresent(Double.self, forKey: .h))
            ?? 96
        let items = (try? c.decodeIfPresent([String].self, forKey: .items))
            ?? (try? c.decodeIfPresent([String].self, forKey: .tiles))
            ?? []
        let activeIndex = try? c.decodeIfPresent(Int.self, forKey: .activeIndex)
        let promotedIndex = try? c.decodeIfPresent(Int.self, forKey: .promotedIndex)
        let evictedLabel = try? c.decodeIfPresent(String.self, forKey: .evictedLabel)
        let from = try? c.decodeIfPresent(String.self, forKey: .from)
        let to = try? c.decodeIfPresent(String.self, forKey: .to)
        let laneOffset = (try? c.decodeIfPresent(Double.self, forKey: .laneOffset)) ?? 0
        let rate = (try? c.decodeIfPresent(Double.self, forKey: .rate)) ?? 1.0
        let toneRaw = try? c.decodeIfPresent(String.self, forKey: .tone)
        let tone = VisualizeTone.parse(toneRaw, default: .clayLight)
        let accentRaw = try? c.decodeIfPresent(String.self, forKey: .accent)
        let accent = accentRaw.map { VisualizeTone.parse($0, default: .orange) }
        let badge = try? c.decodeIfPresent(String.self, forKey: .badge)
        let headLabel = try? c.decodeIfPresent(String.self, forKey: .headLabel)
        let tailLabel = try? c.decodeIfPresent(String.self, forKey: .tailLabel)
        let expr = try? c.decodeIfPresent(String.self, forKey: .expr)
        let xMin = try? c.decodeIfPresent(Double.self, forKey: .xMin)
        let xMax = try? c.decodeIfPresent(Double.self, forKey: .xMax)
        let yMin = try? c.decodeIfPresent(Double.self, forKey: .yMin)
        let yMax = try? c.decodeIfPresent(Double.self, forKey: .yMax)
        let xLabel = try? c.decodeIfPresent(String.self, forKey: .xLabel)
        let yLabel = try? c.decodeIfPresent(String.self, forKey: .yLabel)
        let rows = try? c.decodeIfPresent(Int.self, forKey: .rows)
        let cols = try? c.decodeIfPresent(Int.self, forKey: .cols)
        let values = try? c.decodeIfPresent([Double].self, forKey: .values)
        self.init(
            id: id, kind: kind, label: label, subtitle: subtitle, detail: detail,
            x: x, y: y, width: width, height: height, items: items,
            activeIndex: activeIndex, promotedIndex: promotedIndex,
            evictedLabel: evictedLabel, from: from, to: to,
            laneOffset: laneOffset, rate: rate, tone: tone, accent: accent, badge: badge,
            headLabel: headLabel, tailLabel: tailLabel, expr: expr,
            xMin: xMin, xMax: xMax, yMin: yMin, yMax: yMax,
            xLabel: xLabel, yLabel: yLabel, rows: rows, cols: cols, values: values
        )
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(kind, forKey: .kind)
        try c.encode(label, forKey: .label)
        try c.encodeIfPresent(subtitle, forKey: .subtitle)
        try c.encodeIfPresent(detail, forKey: .detail)
        try c.encode(x, forKey: .x)
        try c.encode(y, forKey: .y)
        try c.encode(width, forKey: .width)
        try c.encode(height, forKey: .height)
        try c.encode(items, forKey: .items)
        try c.encodeIfPresent(activeIndex, forKey: .activeIndex)
        try c.encodeIfPresent(promotedIndex, forKey: .promotedIndex)
        try c.encodeIfPresent(evictedLabel, forKey: .evictedLabel)
        try c.encodeIfPresent(from, forKey: .from)
        try c.encodeIfPresent(to, forKey: .to)
        try c.encode(laneOffset, forKey: .laneOffset)
        try c.encode(rate, forKey: .rate)
        try c.encode(tone, forKey: .tone)
        try c.encodeIfPresent(accent, forKey: .accent)
        try c.encodeIfPresent(badge, forKey: .badge)
        try c.encodeIfPresent(headLabel, forKey: .headLabel)
        try c.encodeIfPresent(tailLabel, forKey: .tailLabel)
        try c.encodeIfPresent(expr, forKey: .expr)
        try c.encodeIfPresent(xMin, forKey: .xMin)
        try c.encodeIfPresent(xMax, forKey: .xMax)
        try c.encodeIfPresent(yMin, forKey: .yMin)
        try c.encodeIfPresent(yMax, forKey: .yMax)
        try c.encodeIfPresent(xLabel, forKey: .xLabel)
        try c.encodeIfPresent(yLabel, forKey: .yLabel)
        try c.encodeIfPresent(rows, forKey: .rows)
        try c.encodeIfPresent(cols, forKey: .cols)
        try c.encodeIfPresent(values, forKey: .values)
    }
}

public struct VisualizeElementOverride: Codable, Equatable, Sendable {
    public var items: [String]?
    public var activeIndex: Int?
    public var promotedIndex: Int?
    public var evictedLabel: String?
    public var from: String?
    public var to: String?
    public var rate: Double?
    public var badge: String?
    public var accent: VisualizeTone?
    public var values: [Double]?
    public var expr: String?

    public init(
        items: [String]? = nil,
        activeIndex: Int? = nil,
        promotedIndex: Int? = nil,
        evictedLabel: String? = nil,
        from: String? = nil,
        to: String? = nil,
        rate: Double? = nil,
        badge: String? = nil,
        accent: VisualizeTone? = nil,
        values: [Double]? = nil,
        expr: String? = nil
    ) {
        self.items = items
        self.activeIndex = activeIndex
        self.promotedIndex = promotedIndex
        self.evictedLabel = evictedLabel
        self.from = from
        self.to = to
        self.rate = rate
        self.badge = badge
        self.accent = accent
        self.values = values
        self.expr = expr
    }

    private enum CodingKeys: String, CodingKey {
        case items, activeIndex, promotedIndex, evictedLabel, from, to, rate, badge, accent, values, expr
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.items = try? c.decodeIfPresent([String].self, forKey: .items)
        self.activeIndex = try? c.decodeIfPresent(Int.self, forKey: .activeIndex)
        self.promotedIndex = try? c.decodeIfPresent(Int.self, forKey: .promotedIndex)
        self.evictedLabel = try? c.decodeIfPresent(String.self, forKey: .evictedLabel)
        self.from = try? c.decodeIfPresent(String.self, forKey: .from)
        self.to = try? c.decodeIfPresent(String.self, forKey: .to)
        self.rate = try? c.decodeIfPresent(Double.self, forKey: .rate)
        self.badge = try? c.decodeIfPresent(String.self, forKey: .badge)
        if let accentRaw = try? c.decodeIfPresent(String.self, forKey: .accent) {
            self.accent = VisualizeTone.parse(accentRaw, default: .orange)
        } else {
            self.accent = nil
        }
        self.values = try? c.decodeIfPresent([Double].self, forKey: .values)
        self.expr = try? c.decodeIfPresent(String.self, forKey: .expr)
    }
}

// MARK: - Live Rig & Choreography Steps

public struct VisualizeSimEquation: Codable, Equatable, Sendable {
    public let name: String
    public let expr: String

    public init(name: String, expr: String) {
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.expr = expr.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public enum VisualizeBindingProperty: String, Codable, Equatable, Sendable {
    case posX, posY, posZ
    case rotX, rotY, rotZ
    case scaleX, scaleY, scaleZ, scale
    case spinX, spinY, spinZ
    case intensity
    case fill
    case opacity
    case rate
    case activeIndex
    case visible

    public static func parse(_ raw: String?) -> VisualizeBindingProperty? {
        guard let raw else { return nil }
        if let exact = VisualizeBindingProperty(rawValue: raw) { return exact }
        switch raw.lowercased().replacingOccurrences(of: ".", with: "").replacingOccurrences(of: "_", with: "") {
        case "posx", "positionx", "x": return .posX
        case "posy", "positiony", "y": return .posY
        case "posz", "positionz", "z": return .posZ
        case "rotx", "rotationx", "pitch": return .rotX
        case "roty", "rotationy", "yaw": return .rotY
        case "rotz", "rotationz", "roll": return .rotZ
        case "scalex": return .scaleX
        case "scaley": return .scaleY
        case "scalez": return .scaleZ
        case "scale": return .scale
        case "spinx": return .spinX
        case "spiny": return .spinY
        case "spinz", "spin": return .spinZ
        case "intensity", "thrust", "power", "glow", "strength": return .intensity
        case "fill", "level": return .fill
        case "opacity", "alpha": return .opacity
        case "rate", "speed": return .rate
        case "activeindex", "active": return .activeIndex
        case "visible", "show": return .visible
        default: return nil
        }
    }
}

public struct VisualizeBindingSpec: Codable, Equatable, Sendable {
    public let target: String
    public let property: VisualizeBindingProperty
    public let expr: String

    public init(target: String, property: VisualizeBindingProperty, expr: String) {
        self.target = target.trimmingCharacters(in: .whitespacesAndNewlines)
        self.property = property
        self.expr = expr.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private enum CodingKeys: String, CodingKey {
        case target, part, property, prop, expr
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let target = (try? c.decodeIfPresent(String.self, forKey: .target))
            ?? (try? c.decodeIfPresent(String.self, forKey: .part))
            ?? ""
        let propRaw = (try? c.decodeIfPresent(String.self, forKey: .property))
            ?? (try? c.decodeIfPresent(String.self, forKey: .prop))
        let prop = VisualizeBindingProperty.parse(propRaw) ?? .intensity
        let expr = (try? c.decodeIfPresent(String.self, forKey: .expr)) ?? "0"
        self.init(target: target, property: prop, expr: expr)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(target, forKey: .target)
        try c.encode(property, forKey: .property)
        try c.encode(expr, forKey: .expr)
    }
}

public struct VisualizeRigSpec: Codable, Equatable, Sendable {
    public var sim: [VisualizeSimEquation]
    public var bindings: [VisualizeBindingSpec]

    public static let empty = VisualizeRigSpec(sim: [], bindings: [])

    public init(sim: [VisualizeSimEquation] = [], bindings: [VisualizeBindingSpec] = []) {
        self.sim = Array(sim.prefix(24))
        self.bindings = Array(bindings.prefix(96))
    }

    private enum CodingKeys: String, CodingKey {
        case sim, bindings
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let sim: [VisualizeSimEquation]
        if let arr = try? c.decodeIfPresent([VisualizeSimEquation].self, forKey: .sim) {
            sim = arr
        } else if let dict = try? c.decodeIfPresent([String: String].self, forKey: .sim) {
            sim = dict.keys.sorted().map { VisualizeSimEquation(name: $0, expr: dict[$0] ?? "0") }
        } else {
            sim = []
        }
        let bindings = (try? c.decodeIfPresent([VisualizeBindingSpec].self, forKey: .bindings)) ?? []
        self.init(sim: sim, bindings: bindings)
    }
}

public struct VisualizeCalloutSpec: Codable, Equatable, Sendable, Identifiable {
    public let target: String
    public let label: String
    public let accent: VisualizeTone?

    public var id: String { "\(target):\(label)" }

    public init(target: String, label: String, accent: VisualizeTone? = nil) {
        self.target = target.trimmingCharacters(in: .whitespacesAndNewlines)
        self.label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        self.accent = accent
    }

    private enum CodingKeys: String, CodingKey {
        case target, part, label, text, accent
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let target = (try? c.decodeIfPresent(String.self, forKey: .target))
            ?? (try? c.decodeIfPresent(String.self, forKey: .part))
            ?? ""
        let label = (try? c.decodeIfPresent(String.self, forKey: .label))
            ?? (try? c.decodeIfPresent(String.self, forKey: .text))
            ?? target
        let accentRaw = try? c.decodeIfPresent(String.self, forKey: .accent)
        let accent = accentRaw.map { VisualizeTone.parse($0, default: .orange) }
        self.init(target: target, label: label, accent: accent)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(target, forKey: .target)
        try c.encode(label, forKey: .label)
        try c.encodeIfPresent(accent, forKey: .accent)
    }
}

public struct VisualizeStepSpec: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let label: String
    public let narration: String
    public let duration: Double
    public let camera: VisualizeCameraPose?
    public let focus: [String]
    public let accent: [String]
    public let callouts: [VisualizeCalloutSpec]
    public let variant: String?
    public let controlOverrides: [String: Double]?
    public let elementOverrides: [String: VisualizeElementOverride]?

    public init(
        id: String,
        label: String,
        narration: String,
        duration: Double = 6.5,
        camera: VisualizeCameraPose? = nil,
        focus: [String] = [],
        accent: [String] = [],
        callouts: [VisualizeCalloutSpec] = [],
        variant: String? = nil,
        controlOverrides: [String: Double]? = nil,
        elementOverrides: [String: VisualizeElementOverride]? = nil
    ) {
        self.id = id.trimmingCharacters(in: .whitespacesAndNewlines)
        self.label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        self.narration = narration.trimmingCharacters(in: .whitespacesAndNewlines)
        self.duration = min(20.0, max(2.5, duration.isFinite ? duration : 6.5))
        self.camera = camera
        self.focus = focus
        self.accent = accent
        self.callouts = Array(callouts.prefix(2))
        self.variant = variant
        self.controlOverrides = controlOverrides
        self.elementOverrides = elementOverrides
    }

    private enum CodingKeys: String, CodingKey {
        case id, label, title, narration, say, duration, camera, focus, accent, callouts
        case variant, controlOverrides, controls, elementOverrides, elements
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? "step_\(Int.random(in: 100...999))"
        let label = (try? c.decodeIfPresent(String.self, forKey: .label))
            ?? (try? c.decodeIfPresent(String.self, forKey: .title))
            ?? id
        let narration = (try? c.decodeIfPresent(String.self, forKey: .narration))
            ?? (try? c.decodeIfPresent(String.self, forKey: .say))
            ?? label
        let duration = (try? c.decodeIfPresent(Double.self, forKey: .duration)) ?? 6.5
        let camera = try? c.decodeIfPresent(VisualizeCameraPose.self, forKey: .camera)
        let focus = (try? c.decodeIfPresent([String].self, forKey: .focus)) ?? []
        let accent = (try? c.decodeIfPresent([String].self, forKey: .accent)) ?? []
        let callouts = (try? c.decodeIfPresent([VisualizeCalloutSpec].self, forKey: .callouts)) ?? []
        let variant = try? c.decodeIfPresent(String.self, forKey: .variant)
        let controlOverrides = (try? c.decodeIfPresent([String: Double].self, forKey: .controlOverrides))
            ?? (try? c.decodeIfPresent([String: Double].self, forKey: .controls))
        let elementOverrides = (try? c.decodeIfPresent([String: VisualizeElementOverride].self, forKey: .elementOverrides))
            ?? (try? c.decodeIfPresent([String: VisualizeElementOverride].self, forKey: .elements))
        self.init(
            id: id,
            label: label,
            narration: narration,
            duration: duration,
            camera: camera,
            focus: focus,
            accent: accent,
            callouts: callouts,
            variant: variant,
            controlOverrides: controlOverrides,
            elementOverrides: elementOverrides
        )
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(label, forKey: .label)
        try c.encode(narration, forKey: .narration)
        try c.encode(duration, forKey: .duration)
        try c.encodeIfPresent(camera, forKey: .camera)
        try c.encode(focus, forKey: .focus)
        try c.encode(accent, forKey: .accent)
        try c.encode(callouts, forKey: .callouts)
        try c.encodeIfPresent(variant, forKey: .variant)
        try c.encodeIfPresent(controlOverrides, forKey: .controlOverrides)
        try c.encodeIfPresent(elementOverrides, forKey: .elementOverrides)
    }
}

public struct VisualizeScene: Codable, Equatable, Sendable {
    public var header: VisualizeHeader
    public var parts: [VisualizePartSpec]
    public var elements: [VisualizeElementSpec]
    public var rig: VisualizeRigSpec
    public var steps: [VisualizeStepSpec]
    /// Lesson streams only: the beat (index into `steps`) at which each part is revealed.
    /// Empty for Studio streams. A part missing from the map is visible from the start.
    public var revealStepByPart: [String: Int] = [:]

    public init(
        header: VisualizeHeader,
        parts: [VisualizePartSpec] = [],
        elements: [VisualizeElementSpec] = [],
        rig: VisualizeRigSpec = .empty,
        steps: [VisualizeStepSpec] = [],
        revealStepByPart: [String: Int] = [:]
    ) {
        self.header = header
        self.parts = Array(parts.prefix(VisualizeStreamParser.maxParts(for: header.mode)))
        self.elements = Array(elements.prefix(VisualizeStreamParser.maxElements))
        self.rig = rig
        self.steps = Array(steps.prefix(VisualizeStreamParser.maxSteps))
        self.revealStepByPart = revealStepByPart
    }

    private enum CodingKeys: String, CodingKey {
        case header, parts, elements, rig, steps, revealStepByPart
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            header: try c.decode(VisualizeHeader.self, forKey: .header),
            parts: try c.decode([VisualizePartSpec].self, forKey: .parts),
            elements: try c.decode([VisualizeElementSpec].self, forKey: .elements),
            rig: try c.decode(VisualizeRigSpec.self, forKey: .rig),
            steps: try c.decode([VisualizeStepSpec].self, forKey: .steps),
            // Scenes saved before lessons existed have no reveal steps.
            revealStepByPart: try c.decodeIfPresent([String: Int].self, forKey: .revealStepByPart) ?? [:]
        )
    }

    public var isRenderable: Bool {
        switch header.engine {
        case .engineA: !parts.isEmpty
        case .engineC: !elements.isEmpty
        }
    }

    public var combinedNarration: String {
        steps.map(\.narration).filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Produces a compact structural summary of the active scene for context-aware follow-up refinements.
    public func contextSummary(stepIndex: Int = 0) -> String {
        var lines: [String] = []
        lines.append("Title: \(header.title) (Engine \(header.engine.rawValue), \(header.engine.displayName))")
        if !header.subtitle.isEmpty {
            lines.append("Subtitle: \(header.subtitle)")
        }
        switch header.engine {
        case .engineA:
            if !parts.isEmpty {
                let listed = parts.prefix(16).map { part in
                    if let lbl = part.label, !lbl.isEmpty {
                        return "\(part.id) (\(lbl))"
                    }
                    return "\(part.id) (\(part.kind.rawValue))"
                }.joined(separator: ", ")
                lines.append("Parts: \(listed)")
            }
        case .engineC:
            if !elements.isEmpty {
                let listed = elements.prefix(12).map { elem in
                    "\(elem.id) (\(elem.label), \(elem.kind.rawValue))"
                }.joined(separator: ", ")
                lines.append("Elements: \(listed)")
            }
        }
        if !header.controls.isEmpty {
            let controls = header.controls.map { "\($0.id) (\($0.label))" }.joined(separator: ", ")
            lines.append("Controls: \(controls)")
        }
        if !header.variants.isEmpty {
            let variants = header.variants.map { "\($0.id) (\($0.label))" }.joined(separator: ", ")
            lines.append("Variants: \(variants)")
        }
        if steps.indices.contains(stepIndex) {
            let step = steps[stepIndex]
            lines.append("Current step: \(step.label): \(step.narration)")
        }
        return String(lines.joined(separator: "\n").prefix(1200))
    }
}

// MARK: - Incremental Streaming NDJSON Parser

public enum VisualizeStreamEvent: Equatable, Sendable {
    case header(VisualizeHeader)
    case part(VisualizePartSpec)
    case element(VisualizeElementSpec)
    case rig(VisualizeRigSpec)
    case step(VisualizeStepSpec)
}

public struct VisualizeStreamParser: Sendable {
    public static let maxParts = 64
    /// Lesson streams build richer assemblies than Studio ones.
    public static let maxLessonParts = 96
    public static let maxElements = 48
    public static let maxSteps = 10
    public static let maxControls = 6
    public static let maxTelemetry = 6
    public static let maxLineBytes = 32_768

    private var scanBuffer = ""
    private var rawTranscript = ""
    private var header: VisualizeHeader?
    private var parts: [VisualizePartSpec] = []
    private var partIDs: Set<String> = []
    private var elements: [VisualizeElementSpec] = []
    private var elementIDs: Set<String> = []
    private var rig: VisualizeRigSpec = .empty
    private var steps: [VisualizeStepSpec] = []
    private var stepIDs: Set<String> = []
    private var revealStepByPartID: [String: Int] = [:]
    /// Part id -> the step id its `"beat"` named before that step had arrived.
    private var unresolvedBeatByPartID: [String: String] = [:]
    private var skippedObjects = 0

    public init() {}

    public static func maxParts(for mode: VisualizeMode) -> Int {
        mode == .lesson ? maxLessonParts : maxParts
    }

    /// Lesson streams: the beat at which each part is revealed (see `VisualizeScene.revealStepByPart`).
    public var revealStepByPart: [String: Int] { revealStepByPartID }

    /// JSON objects that parsed to nothing (malformed, duplicate id, or over a bound).
    public var skippedObjectCount: Int { skippedObjects }

    /// Feeds an incremental text delta from the LLM stream and emits newly parsed scene events.
    /// Uses a brace-depth JSON object scanner so compact NDJSON, pretty-printed multi-line JSON,
    /// JSON arrays, and markdown-fenced responses all stream live as soon as each object closes.
    public mutating func feed(_ delta: String) -> [VisualizeStreamEvent] {
        guard !delta.isEmpty else { return [] }
        if rawTranscript.utf8.count < 262_144 {
            rawTranscript.append(delta)
        }
        scanBuffer.append(delta)
        return extractCompleteObjects()
    }

    /// Parses and returns any trailing buffered JSON object lacking a trailing newline.
    public mutating func flushPending() -> [VisualizeStreamEvent] {
        var events = extractCompleteObjects()
        let trimmed = scanBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
        scanBuffer.removeAll(keepingCapacity: false)
        if !trimmed.isEmpty {
            if let ev = parseObject(trimmed) {
                events.append(ev)
            } else {
                skippedObjects += 1
            }
        }
        return events
    }

    /// Flushes any trailing buffered object and returns the assembled renderable scene (falling back to monolithic JSON if needed).
    public mutating func finish() -> VisualizeScene? {
        _ = flushPending()
        if let header {
            let candidate = VisualizeScene(
                header: header,
                parts: parts,
                elements: elements,
                rig: rig,
                steps: steps,
                revealStepByPart: revealStepByPartID
            )
            if candidate.isRenderable {
                return candidate
            }
        }
        return parseMonolithicFallback(rawTranscript)
    }

    private mutating func extractCompleteObjects() -> [VisualizeStreamEvent] {
        var events: [VisualizeStreamEvent] = []
        var depth = 0
        var inString = false
        var escaped = false
        var objectStart: String.Index?
        var consumedEnd = scanBuffer.startIndex

        var idx = scanBuffer.startIndex
        while idx < scanBuffer.endIndex {
            let ch = scanBuffer[idx]
            if inString {
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inString = false
                }
            } else {
                if ch == "\"" {
                    if depth > 0 { inString = true }
                } else if ch == "{" {
                    if depth == 0 {
                        objectStart = idx
                    }
                    depth += 1
                } else if ch == "}" {
                    if depth > 0 {
                        depth -= 1
                        if depth == 0, let start = objectStart {
                            let slice = String(scanBuffer[start...idx])
                            if let ev = parseObject(slice) {
                                events.append(ev)
                            } else {
                                skippedObjects += 1
                            }
                            objectStart = nil
                            consumedEnd = scanBuffer.index(after: idx)
                        }
                    }
                }
            }
            idx = scanBuffer.index(after: idx)
        }

        if consumedEnd > scanBuffer.startIndex {
            scanBuffer.removeSubrange(..<consumedEnd)
        } else if objectStart == nil {
            // No open JSON object in buffer: discard leading prose/markdown fences cleanly.
            scanBuffer.removeAll(keepingCapacity: true)
        } else if let start = objectStart, start > scanBuffer.startIndex {
            // Trim prose/fence prefix before the active opening brace.
            scanBuffer.removeSubrange(..<start)
        }

        if scanBuffer.utf8.count > Self.maxLineBytes {
            // Prevent unbounded growth on pathological input (monolithic fallback still reads rawTranscript).
            scanBuffer.removeAll(keepingCapacity: true)
        }
        return events
    }

    private struct OpEnvelope: Decodable {
        let op: String?
        let type: String?
    }

    private mutating func parseObject(_ rawObject: String) -> VisualizeStreamEvent? {
        var trimmed = rawObject.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("```") else { return nil }
        if let brace = trimmed.firstIndex(of: "{") {
            trimmed = String(trimmed[brace...])
        } else {
            return nil
        }
        if let lastBrace = trimmed.lastIndex(of: "}") {
            trimmed = String(trimmed[...lastBrace])
        } else {
            return nil
        }
        guard trimmed.utf8.count <= Self.maxLineBytes, let data = trimmed.data(using: .utf8) else {
            return nil
        }
        let decoder = JSONDecoder()
        guard let env = try? decoder.decode(OpEnvelope.self, from: data),
              let rawOp = (env.op ?? env.type)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return nil
        }

        switch rawOp {
        case "header", "scene", "meta":
            guard let parsed = try? decoder.decode(VisualizeHeader.self, from: data) else { return nil }
            header = parsed
            return .header(parsed)

        case "part", "mesh", "cad":
            guard parts.count < Self.maxParts(for: header?.mode ?? .studio),
                  let parsed = try? decoder.decode(VisualizePartSpec.self, from: data),
                  !parsed.id.isEmpty else { return nil }
            if partIDs.insert(parsed.id).inserted {
                parts.append(parsed)
                if header?.mode == .lesson {
                    let (step, unresolvedBeatID) = revealStep(forPartLine: data, decoder: decoder)
                    revealStepByPartID[parsed.id] = step
                    if let unresolvedBeatID { unresolvedBeatByPartID[parsed.id] = unresolvedBeatID }
                }
                return .part(parsed)
            }
            return nil

        case "element", "node", "block":
            guard elements.count < Self.maxElements,
                  let parsed = try? decoder.decode(VisualizeElementSpec.self, from: data),
                  !parsed.id.isEmpty else { return nil }
            if elementIDs.insert(parsed.id).inserted {
                elements.append(parsed)
                return .element(parsed)
            }
            return nil

        case "rig", "sim", "physics":
            guard let parsed = try? decoder.decode(VisualizeRigSpec.self, from: data) else { return nil }
            rig.sim = Array((rig.sim + parsed.sim).prefix(24))
            rig.bindings = Array((rig.bindings + parsed.bindings).prefix(96))
            return .rig(rig)

        case "step", "beat":
            guard steps.count < Self.maxSteps,
                  let parsed = try? decoder.decode(VisualizeStepSpec.self, from: data),
                  !parsed.id.isEmpty else { return nil }
            var uniqueID = parsed.id
            var suffix = 2
            while !stepIDs.insert(uniqueID).inserted {
                uniqueID = "\(parsed.id)_\(suffix)"
                suffix += 1
            }
            let normalized = (uniqueID == parsed.id) ? parsed : VisualizeStepSpec(
                id: uniqueID,
                label: parsed.label,
                narration: parsed.narration,
                duration: parsed.duration,
                camera: parsed.camera,
                focus: parsed.focus,
                accent: parsed.accent,
                callouts: parsed.callouts,
                variant: parsed.variant,
                controlOverrides: parsed.controlOverrides,
                elementOverrides: parsed.elementOverrides
            )
            steps.append(normalized)
            resolveBeatReferences(toStepID: parsed.id, stepIndex: steps.count - 1)
            return .step(normalized)

        default:
            return nil
        }
    }

    private struct BeatEnvelope: Decodable {
        let beat: String?
    }

    /// Lesson grammar: a part belongs to the step line that came before it (lines before the first
    /// step belong to step 0). An explicit `"beat": "<stepId>"` overrides when that step already
    /// exists. When it does not exist yet, the part keeps its position for now and the id is returned
    /// so it can move to that step when the step arrives (see `resolveBeatReferences`).
    private func revealStep(forPartLine data: Data, decoder: JSONDecoder) -> (step: Int, unresolvedBeatID: String?) {
        let positionalStep = max(0, steps.count - 1)
        guard let explicitBeatID = (try? decoder.decode(BeatEnvelope.self, from: data))?.beat?
            .trimmingCharacters(in: .whitespacesAndNewlines), !explicitBeatID.isEmpty else {
            return (positionalStep, nil)
        }
        if let explicitIndex = steps.firstIndex(where: { $0.id == explicitBeatID }) {
            return (explicitIndex, nil)
        }
        return (positionalStep, explicitBeatID)
    }

    private mutating func resolveBeatReferences(toStepID stepID: String, stepIndex: Int) {
        for (partID, beatID) in unresolvedBeatByPartID where beatID == stepID {
            revealStepByPartID[partID] = stepIndex
            unresolvedBeatByPartID[partID] = nil
        }
    }

    private func parseMonolithicFallback(_ text: String) -> VisualizeScene? {
        guard let first = text.firstIndex(of: "{"), let last = text.lastIndex(of: "}"), first < last else {
            return nil
        }
        let slice = String(text[first...last])
        guard let data = slice.data(using: .utf8) else { return nil }
        guard let scene = try? JSONDecoder().decode(VisualizeScene.self, from: data),
              scene.isRenderable else {
            return nil
        }
        return scene
    }
}

// MARK: - Single-Source-of-Truth Director State & Frame Evaluation

public struct VisualizeTelemetryReading: Equatable, Sendable, Identifiable {
    public let id: String
    public let label: String
    public let value: Double
    public let formattedValue: String
    public let unit: String
    public let accent: VisualizeTone?
}

public struct VisualizePartTransformState: Equatable, Sendable {
    public let id: String
    public let position: VisualizeVec3
    public let rotation: VisualizeVec3
    public let scale: VisualizeVec3
    public let spinVelocity: VisualizeVec3
    public let intensity: Double
    public let fill: Double
    public let opacity: Double
    public let visible: Bool
    public let focusWeight: Double
    public let accentWeight: Double
}

public struct VisualizeElementState: Equatable, Sendable, Identifiable {
    public let id: String
    public let kind: VisualizeElementKind
    public let label: String
    public let subtitle: String?
    public let detail: String?
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double
    public let items: [String]
    public let activeIndex: Int?
    public let promotedIndex: Int?
    public let evictedLabel: String?
    public let from: String?
    public let to: String?
    public let laneOffset: Double
    public let rate: Double
    public let tone: VisualizeTone
    public let accent: VisualizeTone?
    public let badge: String?
    public let focusWeight: Double
    public let accentWeight: Double
    public let intensity: Double
    public let headLabel: String?
    public let tailLabel: String?
    public let plotPoints: [VisualizePoint2D]
    public let xMin: Double
    public let xMax: Double
    public let yMin: Double
    public let yMax: Double
    public let xLabel: String?
    public let yLabel: String?
    public let rows: Int
    public let cols: Int
    public let values: [Double]
}

public struct VisualizeEvaluatedFrame: Equatable, Sendable {
    public let time: Double
    public let stepIndex: Int
    public let stepProgress: Double
    public let activeVariant: String
    public let simValues: [String: Double]
    public let telemetry: [VisualizeTelemetryReading]
    public let partStates: [String: VisualizePartTransformState]
    public let elementStates: [VisualizeElementState]
    public let camera: VisualizeCameraPose
    public let callouts: [VisualizeCalloutSpec]
    public let narration: String
    public let reducedMotion: Bool
}

public enum VisualizeAdvanceOutcome: Equatable, Sendable {
    case none
    case stepped(Int)
    case wrappedToStart
}

public struct VisualizeDirectorState: Sendable {
    public private(set) var scene: VisualizeScene
    public private(set) var stepIndex: Int = 0
    public var isPlaying: Bool = true
    public private(set) var stepElapsed: Double = 0
    public private(set) var totalElapsed: Double = 0
    public private(set) var activeVariant: String
    public private(set) var userLockedVariant: Bool = false
    public private(set) var controlValues: [String: Double] = [:]
    public private(set) var userTouchedControls: Set<String> = []
    public var theme: VisualizeTheme
    public var showLabels: Bool = true
    public var reducedMotion: Bool = false
    public private(set) var cameraRevision: Int = 0

    // Precompiled expression caches so frame evaluation at 120Hz does zero parsing.
    private var compiledSim: [(name: String, expr: VisualizeExpr)] = []
    private var compiledBindings: [(target: String, property: VisualizeBindingProperty, expr: VisualizeExpr)] = []
    private var compiledTelemetry: [(spec: VisualizeTelemetrySpec, expr: VisualizeExpr)] = []
    private var compiledPlotExprs: [String: VisualizeExpr] = [:]

    public init(scene: VisualizeScene, reducedMotion: Bool = false) {
        self.scene = scene
        self.activeVariant = scene.header.defaultVariant ?? scene.header.variants.first?.id ?? "default"
        self.theme = scene.header.theme
        self.reducedMotion = reducedMotion
        for c in scene.header.controls {
            controlValues[c.id] = c.defaultValue
        }
        rebuildExpressionCaches()
        applyStepDefaults(at: 0)
    }

    public var currentStep: VisualizeStepSpec? {
        guard scene.steps.indices.contains(stepIndex) else { return nil }
        return scene.steps[stepIndex]
    }

    public mutating func apply(event: VisualizeStreamEvent) {
        switch event {
        case .header(let header):
            scene.header = header
            theme = header.theme
            if !userLockedVariant {
                activeVariant = header.defaultVariant ?? header.variants.first?.id ?? "default"
            }
            for c in header.controls where controlValues[c.id] == nil {
                controlValues[c.id] = c.defaultValue
            }
            if header.camera != nil {
                cameraRevision &+= 1
            }
            rebuildTelemetryCache()
        case .part(let part):
            if scene.parts.count < VisualizeStreamParser.maxParts(for: scene.header.mode),
               !scene.parts.contains(where: { $0.id == part.id }) {
                scene.parts.append(part)
            }
        case .element(let element):
            if scene.elements.count < VisualizeStreamParser.maxElements,
               !scene.elements.contains(where: { $0.id == element.id }) {
                scene.elements.append(element)
                if element.kind == .plot, let expr = element.expr, !expr.isEmpty {
                    compiledPlotExprs[element.id] = VisualizeExpr(expr)
                }
            }
        case .rig(let rig):
            scene.rig = rig
            rebuildRigCache()
        case .step(let step):
            let wasEmpty = scene.steps.isEmpty
            if scene.steps.count < VisualizeStreamParser.maxSteps {
                scene.steps.append(step)
            }
            if let overrides = step.elementOverrides {
                for (id, ov) in overrides {
                    if let expr = ov.expr, !expr.isEmpty {
                        compiledPlotExprs["\(step.id):\(id)"] = VisualizeExpr(expr)
                    }
                }
            }
            if wasEmpty {
                stepIndex = 0
                stepElapsed = 0
                applyStepDefaults(at: 0)
                cameraRevision &+= 1
            }
        }
    }

    public mutating func selectStep(_ index: Int, byUser: Bool = false) {
        guard !scene.steps.isEmpty else { return }
        let clamped = min(scene.steps.count - 1, max(0, index))
        stepIndex = clamped
        stepElapsed = 0
        if byUser {
            isPlaying = false
        }
        applyStepDefaults(at: clamped)
        cameraRevision &+= 1
    }

    public mutating func nextStep(byUser: Bool = false) {
        guard !scene.steps.isEmpty else { return }
        let next = (stepIndex + 1) % scene.steps.count
        selectStep(next, byUser: byUser)
    }

    public mutating func previousStep(byUser: Bool = false) {
        guard !scene.steps.isEmpty else { return }
        let prev = (stepIndex - 1 + scene.steps.count) % scene.steps.count
        selectStep(prev, byUser: byUser)
    }

    public mutating func selectVariant(_ variantID: String, byUser: Bool = true) {
        guard scene.header.variants.contains(where: { $0.id == variantID }) else { return }
        activeVariant = variantID
        if byUser {
            userLockedVariant = true
        }
    }

    public mutating func setControl(_ id: String, value: Double, byUser: Bool = true) {
        guard let spec = scene.header.controls.first(where: { $0.id == id }) else { return }
        let safe = value.isFinite ? value : spec.defaultValue
        controlValues[id] = min(spec.max, max(spec.min, safe))
        if byUser {
            userTouchedControls.insert(id)
        }
    }

    public mutating func resetView() {
        cameraRevision &+= 1
    }

    public mutating func toggleTheme() {
        theme = (theme == .light) ? .dark : .light
    }

    /// Commits a single step transition (or wrap to start) directly, bypassing per-frame dt clamping.
    @discardableResult
    public mutating func commitStepAdvance(advanceCameraOnStep: Bool = true) -> VisualizeAdvanceOutcome {
        if scene.steps.count <= 1 {
            stepElapsed = 0
            return .none
        }
        if stepIndex + 1 < scene.steps.count {
            stepIndex += 1
            stepElapsed = 0
            applyStepDefaults(at: stepIndex)
            if advanceCameraOnStep { cameraRevision &+= 1 }
            return .stepped(stepIndex)
        } else {
            stepIndex = 0
            stepElapsed = 0
            applyStepDefaults(at: 0)
            if advanceCameraOnStep { cameraRevision &+= 1 }
            return .wrappedToStart
        }
    }

    /// Advances playback timers only while `isPlaying` is true.
    /// Pass `allowStepAdvance: false` while TTS is still narrating the current step so steps wait cleanly.
    @discardableResult
    public mutating func advance(dt: Double, allowStepAdvance: Bool = true, advanceCameraOnStep: Bool = true) -> VisualizeAdvanceOutcome {
        guard dt.isFinite, dt > 0, isPlaying else { return .none }
        let clampedDT = min(dt, 0.25)
        if !reducedMotion {
            totalElapsed += clampedDT
        }
        guard let step = currentStep else { return .none }
        stepElapsed += clampedDT
        guard allowStepAdvance, stepElapsed >= step.duration else { return .none }
        return commitStepAdvance(advanceCameraOnStep: advanceCameraOnStep)
    }

    public func evaluate(at explicitTime: Double? = nil, stepElapsed explicitStepElapsed: Double? = nil) -> VisualizeEvaluatedFrame {
        let evalTime = reducedMotion ? 0.0 : (explicitTime ?? totalElapsed)
        let evalStepElapsed = explicitStepElapsed ?? stepElapsed
        let step = currentStep
        let stepDuration = step?.duration ?? 6.5
        let stepProgress = reducedMotion ? 0.65 : VisualizeMotionMath.clamp01(evalStepElapsed / stepDuration)

        var numbers: [String: Double] = [
            "t": evalTime,
            "stepTime": reducedMotion ? stepDuration * 0.65 : evalStepElapsed,
            "stepProgress": stepProgress,
            "stepIndex": Double(stepIndex),
            "reducedMotion": reducedMotion ? 1.0 : 0.0,
        ]
        for c in scene.header.controls {
            numbers[c.id] = controlValues[c.id] ?? c.defaultValue
        }
        var ctx = VisualizeExpr.Context(
            numbers: numbers,
            strings: [
                "variant": activeVariant,
                "step": step?.id ?? "",
            ]
        )

        var simValues: [String: Double] = [:]
        for item in compiledSim {
            let v = item.expr.evaluate(in: ctx)
            simValues[item.name] = v
            ctx.numbers[item.name] = v
        }

        let telemetry: [VisualizeTelemetryReading] = compiledTelemetry.map { entry in
            let v = entry.expr.evaluate(in: ctx)
            let formatted = String(format: "%.\(entry.spec.decimals)f", v)
            return VisualizeTelemetryReading(
                id: entry.spec.id,
                label: entry.spec.label,
                value: v,
                formattedValue: formatted,
                unit: entry.spec.unit,
                accent: entry.spec.accent
            )
        }

        let focusSet = Set(step?.focus ?? [])
        let accentSet = Set(step?.accent ?? [])
        let hasFocus = !focusSet.isEmpty

        // Evaluate Engine A parts
        var partMap: [String: VisualizePartTransformState] = [:]
        partMap.reserveCapacity(scene.parts.count)
        for part in scene.parts {
            var pos = part.position
            var rot = part.rotation
            var scl = part.scale
            var spin = VisualizeVec3.zero
            var intensity = 1.0
            var fill = 0.6
            var opacity = part.opacity
            var visible = part.visibleInVariants.map { $0.contains(activeVariant) } ?? true

            for b in compiledBindings where b.target == part.id {
                let v = b.expr.evaluate(in: ctx)
                switch b.property {
                case .posX: pos.x = v
                case .posY: pos.y = v
                case .posZ: pos.z = v
                case .rotX: rot.x = v
                case .rotY: rot.y = v
                case .rotZ: rot.z = v
                case .scaleX: scl.x = max(0.01, v)
                case .scaleY: scl.y = max(0.01, v)
                case .scaleZ: scl.z = max(0.01, v)
                case .scale:
                    let s = max(0.01, v)
                    scl = VisualizeVec3(x: s, y: s, z: s)
                case .spinX: spin.x = reducedMotion ? 0 : v
                case .spinY: spin.y = reducedMotion ? 0 : v
                case .spinZ: spin.z = reducedMotion ? 0 : v
                case .intensity: intensity = VisualizeMotionMath.clamp01(v)
                case .fill: fill = VisualizeMotionMath.clamp01(v)
                case .opacity: opacity = VisualizeMotionMath.clamp01(v)
                case .visible: visible = visible && (v > 0.5)
                case .rate, .activeIndex: break
                }
            }

            let isFocused = !hasFocus || focusSet.contains(part.id) || accentSet.contains(part.id)
            let isAccented = accentSet.contains(part.id)
            partMap[part.id] = VisualizePartTransformState(
                id: part.id,
                position: pos,
                rotation: rot,
                scale: scl,
                spinVelocity: spin,
                intensity: intensity,
                fill: fill,
                opacity: opacity,
                visible: visible,
                focusWeight: isFocused ? 1.0 : 0.25,
                accentWeight: isAccented ? 1.0 : 0.0
            )
        }

        // Evaluate Engine C elements
        let elemStates: [VisualizeElementState] = scene.elements.map { elem in
            let ov = step?.elementOverrides?[elem.id]
            var items = ov?.items ?? elem.items
            var activeIdx = ov?.activeIndex ?? elem.activeIndex
            let promotedIdx = ov?.promotedIndex ?? elem.promotedIndex
            let evictedLabel = ov?.evictedLabel ?? elem.evictedLabel
            let from = ov?.from ?? elem.from
            let to = ov?.to ?? elem.to
            var rate = ov?.rate ?? elem.rate
            var intensity = 1.0
            let badge = ov?.badge ?? elem.badge
            let accent = ov?.accent ?? elem.accent
            let values = ov?.values ?? elem.values ?? []

            for b in compiledBindings where b.target == elem.id {
                let v = b.expr.evaluate(in: ctx)
                switch b.property {
                case .rate: rate = min(8, max(-8, v))
                case .activeIndex: activeIdx = Int(v.rounded())
                case .intensity: intensity = VisualizeMotionMath.clamp01(v)
                default: break
                }
            }
            if items.isEmpty { items = elem.items }

            let xMin = elem.xMin ?? 0.0
            let xMax = (elem.xMax ?? 6.2831853) > xMin ? (elem.xMax ?? 6.2831853) : (xMin + 1.0)
            let yMin = elem.yMin ?? -1.5
            let yMax = (elem.yMax ?? 1.5) > yMin ? (elem.yMax ?? 1.5) : (yMin + 1.0)
            var plotPoints: [VisualizePoint2D] = []
            if elem.kind == .plot {
                let plotExpr: VisualizeExpr? = {
                    if let stepID = step?.id, let overrideCompiled = compiledPlotExprs["\(stepID):\(elem.id)"] {
                        return overrideCompiled
                    }
                    if let baseCompiled = compiledPlotExprs[elem.id] {
                        return baseCompiled
                    }
                    if let raw = ov?.expr ?? elem.expr, !raw.isEmpty {
                        return VisualizeExpr(raw)
                    }
                    return nil
                }()
                let samples = 48
                plotPoints.reserveCapacity(samples)
                var plotCtx = ctx
                for i in 0..<samples {
                    let frac = Double(i) / Double(samples - 1)
                    let xVal = xMin + (xMax - xMin) * frac
                    plotCtx.numbers["x"] = xVal
                    let yVal: Double
                    if let plotExpr {
                        yVal = plotExpr.evaluate(in: plotCtx)
                    } else {
                        yVal = sin(xVal + evalTime * 1.5)
                    }
                    plotPoints.append(VisualizePoint2D(x: xVal, y: yVal.isFinite ? yVal : 0))
                }
            }

            let rows = elem.rows ?? max(1, Int(sqrt(Double(max(1, values.count))).rounded(.down)))
            let cols = elem.cols ?? max(1, (max(1, values.count) + rows - 1) / rows)

            let isFocused = !hasFocus || focusSet.contains(elem.id) || accentSet.contains(elem.id)
            let isAccented = accentSet.contains(elem.id)
            return VisualizeElementState(
                id: elem.id,
                kind: elem.kind,
                label: elem.label,
                subtitle: elem.subtitle,
                detail: elem.detail,
                x: elem.x,
                y: elem.y,
                width: elem.width,
                height: elem.height,
                items: items,
                activeIndex: activeIdx,
                promotedIndex: promotedIdx,
                evictedLabel: evictedLabel,
                from: from,
                to: to,
                laneOffset: elem.laneOffset,
                rate: reducedMotion ? 0 : rate,
                tone: elem.tone,
                accent: accent,
                badge: badge,
                focusWeight: isFocused ? 1.0 : 0.28,
                accentWeight: isAccented ? 1.0 : 0.0,
                intensity: intensity,
                headLabel: elem.headLabel,
                tailLabel: elem.tailLabel,
                plotPoints: plotPoints,
                xMin: xMin,
                xMax: xMax,
                yMin: yMin,
                yMax: yMax,
                xLabel: elem.xLabel,
                yLabel: elem.yLabel,
                rows: rows,
                cols: cols,
                values: values
            )
        }

        let camera = step?.camera ?? scene.header.camera ?? .defaultPose
        let cap = scene.header.engine == .engineC ? 1 : 2
        let callouts = Array((step?.callouts ?? []).prefix(cap))

        return VisualizeEvaluatedFrame(
            time: evalTime,
            stepIndex: stepIndex,
            stepProgress: stepProgress,
            activeVariant: activeVariant,
            simValues: simValues,
            telemetry: telemetry,
            partStates: partMap,
            elementStates: elemStates,
            camera: camera,
            callouts: callouts,
            narration: step?.narration ?? scene.header.subtitle,
            reducedMotion: reducedMotion
        )
    }

    private mutating func applyStepDefaults(at index: Int) {
        guard scene.steps.indices.contains(index) else { return }
        let step = scene.steps[index]
        if !userLockedVariant, let v = step.variant, scene.header.variants.contains(where: { $0.id == v }) {
            activeVariant = v
        }
        if let overrides = step.controlOverrides {
            for (k, val) in overrides where !userTouchedControls.contains(k) {
                setControl(k, value: val, byUser: false)
            }
        }
    }

    private mutating func rebuildExpressionCaches() {
        rebuildRigCache()
        rebuildTelemetryCache()
        rebuildPlotCache()
    }

    private mutating func rebuildRigCache() {
        compiledSim = scene.rig.sim.map { ($0.name, VisualizeExpr($0.expr)) }
        compiledBindings = scene.rig.bindings.map { ($0.target, $0.property, VisualizeExpr($0.expr)) }
    }

    private mutating func rebuildTelemetryCache() {
        compiledTelemetry = scene.header.telemetry.map { ($0, VisualizeExpr($0.expr)) }
    }

    private mutating func rebuildPlotCache() {
        compiledPlotExprs.removeAll()
        for elem in scene.elements where elem.kind == .plot {
            if let expr = elem.expr, !expr.isEmpty {
                compiledPlotExprs[elem.id] = VisualizeExpr(expr)
            }
        }
        for step in scene.steps {
            if let overrides = step.elementOverrides {
                for (id, ov) in overrides {
                    if let expr = ov.expr, !expr.isEmpty {
                        compiledPlotExprs["\(step.id):\(id)"] = VisualizeExpr(expr)
                    }
                }
            }
        }
    }
}
