import AppKit
import CoreGraphics
import SceneKit
import simd
import ZeusCore

/// Native Metal/SceneKit procedural CAD geometry, PBR micro-texture synthesis, softbox IBL,
/// architectural contour edges, and volumetric shader/particle primitives for Visualize Engine A.
/// Adapted from Aaryan1524/Visualize (MIT License).
@MainActor
enum VisualizeCADGeometry {
    private static var textureCache: [VisualizeFinish: CGImage] = [:]
    private static var softboxCache: [VisualizeTheme: CGImage] = [:]

    // MARK: - Studio Softbox IBL Environment

    static func studioSoftboxEnvironment(theme: VisualizeTheme) -> CGImage {
        if let cached = softboxCache[theme] { return cached }
        let width = 256
        let height = 128
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return fallback1x1Image()
        }

        // Studio gradient dome (warm zenith, neutral horizon, soft ground bounce)
        let isLight = theme == .light
        let topColor = isLight
            ? CGColor(red: 0.96, green: 0.96, blue: 0.94, alpha: 1)
            : CGColor(red: 0.24, green: 0.27, blue: 0.34, alpha: 1)
        let midColor = isLight
            ? CGColor(red: 0.84, green: 0.84, blue: 0.82, alpha: 1)
            : CGColor(red: 0.14, green: 0.16, blue: 0.21, alpha: 1)
        let botColor = isLight
            ? CGColor(red: 0.72, green: 0.71, blue: 0.68, alpha: 1)
            : CGColor(red: 0.08, green: 0.09, blue: 0.12, alpha: 1)

        if let grad = CGGradient(
            colorsSpace: cs,
            colors: [botColor, midColor, topColor] as CFArray,
            locations: [0.0, 0.52, 1.0]
        ) {
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: 0, y: 0),
                end: CGPoint(x: 0, y: CGFloat(height)),
                options: []
            )
        }

        // Five crisp studio softbox strips for realistic clearcoat & metallic reflections
        let strips: [(CGRect, CGColor)] = [
            (CGRect(x: 24, y: 84, width: 72, height: 22), CGColor(red: 1.0, green: 0.98, blue: 0.94, alpha: 0.92)),
            (CGRect(x: 152, y: 76, width: 76, height: 24), CGColor(red: 0.90, green: 0.95, blue: 1.0, alpha: 0.82)),
            (CGRect(x: 92, y: 108, width: 74, height: 14), CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.95)),
            (CGRect(x: 6, y: 54, width: 42, height: 12), CGColor(red: 0.95, green: 0.97, blue: 1.0, alpha: 0.48)),
            (CGRect(x: 204, y: 52, width: 44, height: 12), CGColor(red: 1.0, green: 0.95, blue: 0.90, alpha: 0.45)),
        ]
        for (rect, color) in strips {
            ctx.setFillColor(color)
            ctx.fill(rect)
        }

        let img = ctx.makeImage() ?? fallback1x1Image()
        softboxCache[theme] = img
        return img
    }

    // MARK: - Procedural 128x128 PBR Finish Micro-Textures

    static func finishTexture(for finish: VisualizeFinish) -> CGImage? {
        switch finish {
        case .clay, .lacquer, .glass, .emissive:
            return nil
        default:
            break
        }
        if let cached = textureCache[finish] { return cached }
        let size = 128
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        ctx.setFillColor(CGColor(red: 0.86, green: 0.86, blue: 0.86, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))

        switch finish {
        case .carbon:
            // 2x2 diagonal carbon twill weave
            let step = 8
            for y in stride(from: 0, to: size, by: step) {
                for x in stride(from: 0, to: size, by: step) {
                    let phase = ((x / step) + (y / step)) % 4
                    let v: CGFloat = (phase < 2) ? 0.56 : 0.78
                    ctx.setFillColor(CGColor(red: v, green: v, blue: v + 0.02, alpha: 1))
                    ctx.fill(CGRect(x: x, y: y, width: step - 1, height: step - 1))
                }
            }
        case .brushed:
            // Fine horizontal brushed metal grain
            for y in 0..<size {
                let n = sin(Double(y) * 1.73) * 0.06 + cos(Double(y) * 4.19) * 0.04
                let v = CGFloat(0.84 + n)
                ctx.setFillColor(CGColor(red: v, green: v, blue: v, alpha: 1))
                ctx.fill(CGRect(x: 0, y: y, width: size, height: 1))
            }
        case .hexMesh:
            ctx.setFillColor(CGColor(red: 0.82, green: 0.82, blue: 0.82, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
            ctx.setFillColor(CGColor(red: 0.34, green: 0.36, blue: 0.39, alpha: 1))
            for row in 0..<12 {
                let offset = (row % 2) * 6
                for col in 0..<12 {
                    let rect = CGRect(x: col * 12 + offset, y: row * 11, width: 7, height: 7)
                    ctx.fillEllipse(in: rect)
                }
            }
        case .panelSeams:
            ctx.setFillColor(CGColor(red: 0.90, green: 0.89, blue: 0.87, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
            ctx.setStrokeColor(CGColor(red: 0.62, green: 0.61, blue: 0.59, alpha: 1))
            ctx.setLineWidth(2)
            ctx.stroke(CGRect(x: 2, y: 2, width: size - 4, height: size - 4))
            ctx.setFillColor(CGColor(red: 0.55, green: 0.55, blue: 0.54, alpha: 1))
            for p in [CGPoint(x: 8, y: 8), CGPoint(x: 116, y: 8), CGPoint(x: 8, y: 116), CGPoint(x: 116, y: 116)] {
                ctx.fillEllipse(in: CGRect(x: p.x, y: p.y, width: 4, height: 4))
            }
        case .tread:
            ctx.setFillColor(CGColor(red: 0.44, green: 0.45, blue: 0.47, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
            ctx.setStrokeColor(CGColor(red: 0.24, green: 0.25, blue: 0.27, alpha: 1))
            ctx.setLineWidth(4)
            for y in stride(from: 0, to: size, by: 16) {
                ctx.move(to: CGPoint(x: 0, y: y))
                ctx.addLine(to: CGPoint(x: size / 2, y: y + 10))
                ctx.addLine(to: CGPoint(x: size, y: y))
                ctx.strokePath()
            }
        case .woodGrain:
            for y in 0..<size {
                let wave = sin(Double(y) * 0.22) * 0.08 + sin(Double(y) * 0.71) * 0.04
                let r = CGFloat(0.84 + wave)
                let g = CGFloat(0.76 + wave * 0.9)
                let b = CGFloat(0.64 + wave * 0.7)
                ctx.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 1))
                ctx.fill(CGRect(x: 0, y: y, width: size, height: 1))
            }
        case .felt:
            for y in stride(from: 0, to: size, by: 2) {
                for x in stride(from: 0, to: size, by: 2) {
                    let h = sin(Double(x * 13 + y * 37)) * 0.05
                    let v = CGFloat(0.82 + h)
                    ctx.setFillColor(CGColor(red: v, green: v, blue: v, alpha: 1))
                    ctx.fill(CGRect(x: x, y: y, width: 2, height: 2))
                }
            }
        case .castBronze:
            for y in stride(from: 0, to: size, by: 4) {
                for x in stride(from: 0, to: size, by: 4) {
                    let h = cos(Double(x * 7 - y * 19)) * 0.06
                    ctx.setFillColor(CGColor(red: CGFloat(0.86 + h), green: CGFloat(0.76 + h), blue: CGFloat(0.56 + h), alpha: 1))
                    ctx.fill(CGRect(x: x, y: y, width: 4, height: 4))
                }
            }
        default:
            break
        }

        let img = ctx.makeImage()
        if let img { textureCache[finish] = img }
        return img
    }

    // MARK: - PBR Material Synthesis & Dim-and-Illuminate

    static func makeMaterial(
        tone: VisualizeTone,
        finish: VisualizeFinish,
        opacity: Double,
        theme: VisualizeTheme,
        doubleSided: Bool = false
    ) -> SCNMaterial {
        let mat = SCNMaterial()
        mat.lightingModel = .physicallyBased
        mat.isDoubleSided = doubleSided
        mat.diffuse.contents = nsColor(tone.rgb)
        if let tex = finishTexture(for: finish) {
            mat.diffuse.contents = tintedTexture(tex, rgb: tone.rgb) ?? nsColor(tone.rgb)
            mat.diffuse.wrapS = .repeat
            mat.diffuse.wrapT = .repeat
            mat.diffuse.contentsTransform = SCNMatrix4MakeScale(3, 3, 1)
        }

        switch finish {
        case .clay:
            mat.metalness.contents = 0.04
            mat.roughness.contents = 0.58
        case .carbon:
            mat.metalness.contents = 0.25
            mat.roughness.contents = 0.34
        case .brushed:
            mat.metalness.contents = 0.84
            mat.roughness.contents = 0.28
        case .hexMesh:
            mat.metalness.contents = 0.65
            mat.roughness.contents = 0.42
        case .panelSeams:
            mat.metalness.contents = 0.12
            mat.roughness.contents = 0.48
        case .tread:
            mat.metalness.contents = 0.04
            mat.roughness.contents = 0.88
        case .woodGrain:
            mat.metalness.contents = 0.02
            mat.roughness.contents = 0.62
        case .lacquer:
            mat.metalness.contents = 0.14
            mat.roughness.contents = 0.16
            mat.clearCoat.contents = 0.85
            mat.clearCoatRoughness.contents = 0.08
        case .felt:
            mat.metalness.contents = 0.0
            mat.roughness.contents = 0.94
        case .castBronze:
            mat.metalness.contents = 0.82
            mat.roughness.contents = 0.36
        case .glass:
            mat.metalness.contents = 0.05
            mat.roughness.contents = 0.08
            mat.transparency = CGFloat(min(0.45, opacity))
            mat.writesToDepthBuffer = false
        case .emissive:
            mat.lightingModel = .constant
            mat.emission.contents = nsColor(tone.rgb)
            mat.transparency = CGFloat(opacity)
            mat.writesToDepthBuffer = false
            mat.blendMode = .add
        }

        if finish != .glass && finish != .emissive && opacity < 0.99 {
            mat.transparency = CGFloat(opacity)
        }
        return mat
    }

    /// Updates Dim-and-Illuminate styling on a solid CAD part while keeping dimmed solids strictly opaque
    /// and preserving procedural PBR micro-textures via `multiply` rather than clobbering `diffuse`.
    static func applyFocusStyling(
        to node: SCNNode,
        spec: VisualizePartSpec,
        theme: VisualizeTheme,
        focusWeight: Double,
        accentWeight: Double
    ) {
        guard !spec.kind.isVolumetric, spec.finish != .glass, spec.finish != .emissive else { return }
        let baseRGB = spec.tone.rgb
        let dimMix = max(0, min(1, 1.0 - focusWeight)) * 0.72
        let hasTexture = finishTexture(for: spec.finish) != nil
        let accentTone = spec.accent ?? (spec.tone.isAccent ? spec.tone : .orange)
        let emit = accentWeight > 0.05
            ? nsColor(accentTone.rgb, alpha: accentWeight * 0.28)
            : NSColor.black

        node.enumerateHierarchy { child, _ in
            if child.name == "contourEdge" || child.name == "caliper" || child.name == "canopy" { return }
            guard let materials = child.geometry?.materials else { return }
            for mat in materials where mat.lightingModel == .physicallyBased {
                if hasTexture {
                    var mulRGB = VisualizeRGB(r: 1, g: 1, b: 1).mixed(with: theme.dimmedSolidTarget, t: dimMix * 0.75)
                    if accentWeight > 0.05 {
                        mulRGB = mulRGB.mixed(with: accentTone.rgb, t: accentWeight * 0.55)
                    }
                    mat.multiply.contents = nsColor(mulRGB)
                } else {
                    var targetRGB = baseRGB.mixed(with: theme.dimmedSolidTarget, t: dimMix)
                    if accentWeight > 0.05 {
                        targetRGB = targetRGB.mixed(with: accentTone.rgb, t: accentWeight * 0.68)
                    }
                    mat.diffuse.contents = nsColor(targetRGB)
                    mat.multiply.contents = NSColor.white
                }
                mat.emission.contents = emit
                mat.transparency = CGFloat(spec.opacity)
            }
        }
    }

    // MARK: - Build Any of the 26 Engine A Primitives

    /// `materialProvider` lets lesson mode route the part material through `VisualizeLessonLook`;
    /// without it Studio builds exactly what it always did.
    static func buildNode(
        for spec: VisualizePartSpec,
        theme: VisualizeTheme,
        materialProvider: ((VisualizePartSpec, VisualizeTheme, Bool) -> SCNMaterial)? = nil
    ) -> SCNNode {
        let root = SCNNode()
        root.name = spec.id
        let needsDoubleSidedMaterial = spec.kind == .cutawayCylinder || spec.kind == .loftedShell || spec.kind == .carBody || spec.kind == .glassVessel
        let mat = materialProvider?(spec, theme, needsDoubleSidedMaterial) ?? makeMaterial(
            tone: spec.tone,
            finish: spec.finish,
            opacity: spec.opacity,
            theme: theme,
            doubleSided: needsDoubleSidedMaterial
        )

        switch spec.kind {
        case .loftedShell:
            attach(buildLoftedShell(spec: spec, material: mat, theme: theme, includeCanopy: false), to: root)
        case .carBody:
            attach(buildLoftedShell(spec: spec, material: mat, theme: theme, includeCanopy: true), to: root)
        case .airfoilWing:
            attach(buildAirfoilWing(spec: spec, material: mat, theme: theme), to: root)
        case .curvedRim:
            attach(buildCurvedRim(spec: spec, material: mat), to: root)
        case .forgedWheel:
            attach(buildForgedWheel(spec: spec, theme: theme), to: root)
        case .cutawayCylinder:
            attach(buildCutawayCylinder(spec: spec, material: mat, theme: theme), to: root)
        case .bladeRing:
            attach(buildBladeRing(spec: spec, material: mat, theme: theme), to: root)
        case .combustorRing:
            attach(buildCombustorRing(spec: spec, theme: theme), to: root)
        case .shaft:
            attach(buildShaft(spec: spec, material: mat), to: root)
        case .pipe:
            attach(buildPipe(spec: spec, material: mat), to: root)
        case .spring:
            attach(buildSpring(spec: spec, material: mat), to: root)
        case .gear:
            attach(buildGear(spec: spec, material: mat, theme: theme), to: root)
        case .boxPlate:
            attach(buildBoxPlate(spec: spec, material: mat, theme: theme), to: root)
        case .glassVessel:
            attach(buildGlassVessel(spec: spec, theme: theme), to: root)
        case .liquidVolume:
            attach(buildLiquidVolume(spec: spec, theme: theme), to: root)
        case .gasVolume:
            attach(buildGasVolume(spec: spec, theme: theme), to: root)
        case .pistonPlunger:
            attach(buildPistonPlunger(spec: spec, material: mat, theme: theme), to: root)
        case .fastenerRing:
            attach(buildFastenerRing(spec: spec, material: mat), to: root)
        case .finArray:
            attach(buildFinArray(spec: spec, material: mat), to: root)
        case .strut:
            attach(buildStrut(spec: spec, material: mat), to: root)
        case .strutBatch:
            attach(buildStrutBatch(spec: spec, material: mat), to: root)
        case .tunedStrings:
            attach(buildTunedStrings(spec: spec, material: mat), to: root)
        case .baseMount:
            attach(buildBaseMount(spec: spec, material: mat, theme: theme), to: root)
        case .sphere:
            attach(buildSphere(spec: spec, material: mat), to: root)
        case .cone:
            attach(buildCone(spec: spec, material: mat), to: root)
        case .torus:
            attach(buildTorus(spec: spec, material: mat), to: root)
        case .arrow3D:
            attach(buildArrow3D(spec: spec, material: mat, theme: theme), to: root)
        case .airVolume:
            attach(buildAirVolume(spec: spec, theme: theme), to: root)
        case .jetPlume:
            attach(buildJetPlume(spec: spec, theme: theme), to: root)
        case .mistCone:
            attach(buildMistCone(spec: spec, theme: theme), to: root)
        case .flowRibbon:
            attach(buildFlowRibbon(spec: spec, theme: theme), to: root)
        case .rayBeam:
            attach(buildRayBeam(spec: spec, theme: theme), to: root)
        }

        root.position = scnVec(spec.position)
        root.eulerAngles = scnVec(spec.rotation)
        root.scale = scnVec(spec.scale)
        return root
    }

    // MARK: - Live Volumetric Frame Animation

    static func updateVolumetric(
        node: SCNNode,
        kind: VisualizePartKind,
        time: Double,
        intensity: Double,
        fill: Double,
        reducedMotion: Bool
    ) {
        let clamped = max(0, min(1, intensity))
        let animT = reducedMotion ? 0.35 : time

        switch kind {
        case .jetPlume:
            node.isHidden = clamped < 0.02
            let shimmer = reducedMotion ? 1.0 : (0.94 + 0.08 * sin(animT * 18.0))
            let lenScale = CGFloat((0.28 + clamped * 0.92) * shimmer)
            let radScale = CGFloat((0.75 + clamped * 0.32) * (2.0 - shimmer))
            if let plumeGroup = node.childNode(withName: "plumeBody", recursively: true) {
                plumeGroup.scale = SCNVector3(radScale, lenScale, radScale)
                plumeGroup.opacity = CGFloat(0.22 + clamped * 0.78)
            }
            if let diamonds = node.childNode(withName: "shockDiamonds", recursively: true) {
                for (idx, ring) in diamonds.childNodes.enumerated() {
                    let phase = (animT * 3.8 + Double(idx) * 0.24).truncatingRemainder(dividingBy: 1.0)
                    let y = -0.15 - phase * 1.15
                    let pulse = 0.65 + 0.35 * sin(phase * .pi)
                    ring.position = SCNVector3(0, CGFloat(y), 0)
                    ring.scale = SCNVector3(CGFloat(pulse), CGFloat(pulse), CGFloat(pulse))
                    ring.opacity = CGFloat(clamped * (1.0 - phase * 0.7))
                }
            }

        case .mistCone:
            node.isHidden = clamped < 0.02
            if let cone = node.childNode(withName: "mistBody", recursively: true) {
                cone.scale = SCNVector3(CGFloat(0.8 + clamped * 0.35), CGFloat(0.25 + clamped * 0.95), CGFloat(0.8 + clamped * 0.35))
                cone.opacity = CGFloat(0.14 + clamped * 0.76)
            }
            if let droplets = node.childNode(withName: "mistDroplets", recursively: true) {
                for (idx, bead) in droplets.childNodes.enumerated() {
                    let golden = Double(idx) * 2.399963
                    let phase = (animT * 2.2 + Double(idx) * 0.09).truncatingRemainder(dividingBy: 1.0)
                    let spread = 0.05 + phase * 0.32
                    bead.position = SCNVector3(
                        CGFloat(cos(golden) * spread),
                        CGFloat(-0.12 - phase * 1.18),
                        CGFloat(sin(golden) * spread)
                    )
                    let s = CGFloat(0.45 + phase * 0.85)
                    bead.scale = SCNVector3(s, s, s)
                    bead.opacity = CGFloat(clamped * sin(phase * .pi) * 0.85)
                }
            }

        case .airVolume:
            node.isHidden = clamped < 0.02
            if let tracers = node.childNode(withName: "airTracers", recursively: true) {
                let count = max(1, tracers.childNodes.count)
                for (idx, tracer) in tracers.childNodes.enumerated() {
                    let lane = Double(idx) / Double(count)
                    let phase = (animT * (0.9 + clamped * 1.1) + lane).truncatingRemainder(dividingBy: 1.0)
                    let xSpan = (tracer as? AirTracerNode)?.spanX ?? 2.8
                    tracer.position.x = -xSpan * 0.45 + xSpan * 0.9 * CGFloat(phase)
                    tracer.opacity = CGFloat(clamped * sin(phase * .pi) * 0.9)
                }
            }
            if let envelope = node.childNode(withName: "airEnvelope", recursively: true) {
                envelope.opacity = CGFloat(0.06 + clamped * 0.24)
            }

        case .flowRibbon:
            node.isHidden = clamped < 0.02
            if let motes = node.childNode(withName: "ribbonMotes", recursively: true) {
                let waypoints = (motes as? FlowRibbonMotesNode)?.waypoints ?? []
                for (idx, mote) in motes.childNodes.enumerated() {
                    let phase = (animT * 1.4 + Double(idx) * 0.18).truncatingRemainder(dividingBy: 1.0)
                    if waypoints.count >= 2 {
                        let p = samplePolyline(waypoints, t: Float(phase))
                        mote.position = SCNVector3(CGFloat(p.x), CGFloat(p.y), CGFloat(p.z))
                    } else {
                        let x = -1.2 + phase * 2.4
                        let y = sin(phase * .pi * 2.0) * 0.18
                        mote.position = SCNVector3(CGFloat(x), CGFloat(y), 0)
                    }
                    mote.opacity = CGFloat(clamped * sin(phase * .pi))
                }
            }

        case .rayBeam:
            node.isHidden = clamped < 0.02
            let pulse = reducedMotion ? 1.0 : (0.90 + 0.12 * sin(animT * 12.0))
            node.opacity = CGFloat(min(1.0, (0.25 + clamped * 0.75) * pulse))
            if let motes = node.childNode(withName: "rayPulses", recursively: true),
               let waypoints = (motes as? FlowRibbonMotesNode)?.waypoints, waypoints.count >= 2 {
                for (idx, mote) in motes.childNodes.enumerated() {
                    let phase = (animT * 2.2 + Double(idx) * 0.33).truncatingRemainder(dividingBy: 1.0)
                    let p = samplePolyline(waypoints, t: Float(phase))
                    mote.position = SCNVector3(CGFloat(p.x), CGFloat(p.y), CGFloat(p.z))
                    mote.opacity = CGFloat(clamped * sin(phase * .pi))
                }
            }

        case .combustorRing:
            if let flames = node.childNode(withName: "combustorFlames", recursively: true) {
                let shimmer = reducedMotion ? 1.0 : (0.92 + 0.14 * sin(animT * 14.0))
                let s = CGFloat((0.45 + clamped * 0.65) * shimmer)
                flames.scale = SCNVector3(s, s, s)
                flames.opacity = CGFloat(0.25 + clamped * 0.75)
            }

        case .liquidVolume:
            if let col = node.childNode(withName: "liquidColumn", recursively: true) {
                let h = CGFloat(max(0.05, fill))
                col.scale = SCNVector3(1, h, 1)
            }

        case .gasVolume:
            let pulse = reducedMotion ? 1.0 : (0.95 + 0.08 * sin(animT * 4.0))
            node.opacity = CGFloat((0.15 + clamped * 0.55) * pulse)

        default:
            break
        }
    }

    // MARK: - Primitive Implementations (All 26 Kinds)

    private static func buildLoftedShell(spec: VisualizePartSpec, material: SCNMaterial, theme: VisualizeTheme, includeCanopy: Bool) -> SCNNode {
        let len = Float(max(0.4, spec.size.x))
        let h = Float(max(0.25, spec.size.y))
        let w = Float(max(0.3, spec.size.z))

        // Multi-station aerodynamic Roadster/fuselage cross-section loft
        struct Station { let u: Float; let halfW: Float; let yBot: Float; let yTop: Float }
        let stations: [Station] = [
            Station(u: -0.50, halfW: 0.34, yBot: -0.18, yTop: 0.18),
            Station(u: -0.44, halfW: 0.48, yBot: -0.24, yTop: 0.34),
            Station(u: -0.28, halfW: 0.50, yBot: -0.26, yTop: 0.44),
            Station(u: -0.05, halfW: 0.47, yBot: -0.26, yTop: 0.56),
            Station(u: 0.18, halfW: 0.48, yBot: -0.25, yTop: 0.46),
            Station(u: 0.36, halfW: 0.46, yBot: -0.24, yTop: 0.24),
            Station(u: 0.46, halfW: 0.36, yBot: -0.20, yTop: 0.10),
            Station(u: 0.50, halfW: 0.16, yBot: -0.14, yTop: 0.02),
        ]
        let ringSegs = 16
        var builder = MeshBuilder()

        var rings: [[UInt32]] = []
        for st in stations {
            let x = st.u * len
            let midY = (st.yBot + st.yTop) * 0.5 * h
            let radY = max(0.02, (st.yTop - st.yBot) * 0.5 * h)
            let radZ = max(0.02, st.halfW * w)
            var ring: [UInt32] = []
            for j in 0..<ringSegs {
                let theta = Float(j) / Float(ringSegs) * .pi * 2
                let cz = cos(theta)
                let sy = sin(theta)
                // Superellipse cross-section for crisp sculpted shoulders
                let ez = (cz >= 0 ? 1 : -1) * pow(abs(cz), 0.72)
                let ey = (sy >= 0 ? 1 : -1) * pow(abs(sy), 0.78)
                let p = SIMD3<Float>(x, midY + ey * radY, ez * radZ)
                let n = simd_normalize(SIMD3<Float>(0, ey / max(0.01, radY), ez / max(0.01, radZ)))
                ring.append(builder.addVertex(p, normal: n, uv: SIMD2<Float>(st.u + 0.5, Float(j) / Float(ringSegs))))
            }
            rings.append(ring)
        }

        for i in 0..<(rings.count - 1) {
            let r0 = rings[i]
            let r1 = rings[i + 1]
            for j in 0..<ringSegs {
                let jNext = (j + 1) % ringSegs
                builder.addQuad(r0[j], r1[j], r1[jNext], r0[jNext])
            }
        }
        // Cap front and rear ends
        if let firstRing = rings.first, let lastRing = rings.last {
            let rearCenter = builder.addVertex(SIMD3<Float>(-0.5 * len, 0, 0), normal: SIMD3<Float>(-1, 0, 0), uv: .zero)
            let frontCenter = builder.addVertex(SIMD3<Float>(0.5 * len, -0.05 * h, 0), normal: SIMD3<Float>(1, 0, 0), uv: .zero)
            for j in 0..<ringSegs {
                let jNext = (j + 1) % ringSegs
                builder.addTriangle(rearCenter, firstRing[jNext], firstRing[j])
                builder.addTriangle(frontCenter, lastRing[j], lastRing[jNext])
            }
        }

        let group = builder.makeNode(material: material, edgeColor: nsColor(theme.contourEdge, alpha: 0.22), edgeThresholdDeg: spec.edgeThresholdDeg)

        if includeCanopy {
            // Subtle dark tinted glass greenhouse canopy inset (carBody only)
            let canopy = SCNBox(width: CGFloat(len * 0.36), height: CGFloat(h * 0.34), length: CGFloat(w * 0.68), chamferRadius: CGFloat(h * 0.14))
            canopy.materials = [makeMaterial(tone: .graphite, finish: .lacquer, opacity: 0.85, theme: theme)]
            let canopyNode = SCNNode(geometry: canopy)
            canopyNode.name = "canopy"
            canopyNode.position = SCNVector3(CGFloat(-len * 0.04), CGFloat(h * 0.34), 0)
            group.addChildNode(canopyNode)
        }
        return group
    }

    private static func buildAirfoilWing(spec: VisualizePartSpec, material: SCNMaterial, theme: VisualizeTheme) -> SCNNode {
        let chord = Float(max(0.15, spec.size.x))
        let thick = Float(max(0.03, spec.size.y))
        let span = Float(max(0.25, spec.size.z))
        let samples = 20

        // Analytical NACA 2412 cambered profile
        var profile2D: [SIMD2<Float>] = []
        for i in 0...samples {
            let beta = Float(i) / Float(samples) * .pi
            let x = 0.5 * (1 - cos(beta))
            let yt = 5 * (thick / chord) * (0.2969 * sqrt(max(0, x)) - 0.1260 * x - 0.3516 * x * x + 0.2843 * x * x * x - 0.1015 * x * x * x * x)
            let yc = 0.04 * sin(x * .pi)
            profile2D.append(SIMD2<Float>((x - 0.5) * chord, (yc + yt) * chord))
        }
        for i in stride(from: samples - 1, through: 1, by: -1) {
            let beta = Float(i) / Float(samples) * .pi
            let x = 0.5 * (1 - cos(beta))
            let yt = 5 * (thick / chord) * (0.2969 * sqrt(max(0, x)) - 0.1260 * x - 0.3516 * x * x + 0.2843 * x * x * x - 0.1015 * x * x * x * x)
            let yc = 0.04 * sin(x * .pi)
            profile2D.append(SIMD2<Float>((x - 0.5) * chord, (yc - yt) * chord))
        }

        var builder = MeshBuilder()
        var leftRing: [UInt32] = []
        var rightRing: [UInt32] = []
        for p in profile2D {
            leftRing.append(builder.addVertex(SIMD3<Float>(p.x, p.y, -span * 0.5), normal: SIMD3<Float>(0, p.y >= 0 ? 1 : -1, 0), uv: SIMD2<Float>(p.x / chord + 0.5, 0)))
            rightRing.append(builder.addVertex(SIMD3<Float>(p.x, p.y, span * 0.5), normal: SIMD3<Float>(0, p.y >= 0 ? 1 : -1, 0), uv: SIMD2<Float>(p.x / chord + 0.5, 1)))
        }
        let n = profile2D.count
        for i in 0..<n {
            let next = (i + 1) % n
            builder.addQuad(leftRing[i], rightRing[i], rightRing[next], leftRing[next])
        }
        let node = builder.makeNode(material: material, edgeColor: nsColor(theme.contourEdge, alpha: 0.26), edgeThresholdDeg: spec.edgeThresholdDeg)
        if let pitch = spec.pitch {
            node.eulerAngles.z = CGFloat(pitch)
        }
        return node
    }

    private static func buildCurvedRim(spec: VisualizePartSpec, material: SCNMaterial) -> SCNNode {
        let r = CGFloat(spec.radius ?? max(0.2, spec.size.x * 0.5))
        let pipeR = CGFloat(spec.thickness ?? max(0.03, Double(r) * 0.14))
        let torus = SCNTorus(ringRadius: r, pipeRadius: pipeR)
        torus.ringSegmentCount = 40
        torus.pipeSegmentCount = 16
        torus.materials = [material]
        return SCNNode(geometry: torus)
    }

    private static func buildForgedWheel(spec: VisualizePartSpec, theme: VisualizeTheme) -> SCNNode {
        let outerR = CGFloat(spec.radius ?? 0.36)
        let width = CGFloat(spec.thickness ?? 0.24)
        let spokes = max(5, min(10, spec.count ?? 5))
        let group = SCNNode()

        // Stationary brake caliper + disc (never spins with wheel!)
        let rotorGeom = SCNCylinder(radius: outerR * 0.62, height: width * 0.14)
        rotorGeom.materials = [makeMaterial(tone: .clayMid, finish: .brushed, opacity: 1, theme: theme)]
        let rotorNode = SCNNode(geometry: rotorGeom)
        rotorNode.eulerAngles.x = .pi * 0.5
        group.addChildNode(rotorNode)

        let caliperGeom = SCNBox(width: outerR * 0.36, height: outerR * 0.44, length: width * 0.34, chamferRadius: 0.025)
        caliperGeom.materials = [makeMaterial(tone: spec.accent ?? .ember, finish: .lacquer, opacity: 1, theme: theme)]
        let caliperNode = SCNNode(geometry: caliperGeom)
        caliperNode.name = "caliper"
        caliperNode.position = SCNVector3(outerR * 0.42, outerR * 0.12, 0)
        group.addChildNode(caliperNode)

        // Rotating tire + rim + spokes inside "spinGroup"
        let spinGroup = SCNNode()
        spinGroup.name = "spinGroup"

        let tireGeom = SCNCylinder(radius: outerR, height: width)
        tireGeom.radialSegmentCount = 32
        tireGeom.materials = [makeMaterial(tone: .graphite, finish: .tread, opacity: 1, theme: theme)]
        let tireNode = SCNNode(geometry: tireGeom)
        tireNode.eulerAngles.x = .pi * 0.5
        spinGroup.addChildNode(tireNode)

        let rimMat = makeMaterial(tone: .clayMid, finish: .brushed, opacity: 1, theme: theme)
        let barrelGeom = SCNTorus(ringRadius: outerR * 0.72, pipeRadius: outerR * 0.08)
        barrelGeom.materials = [rimMat]
        let barrelNode = SCNNode(geometry: barrelGeom)
        barrelNode.eulerAngles.x = .pi * 0.5
        barrelNode.position.z = width * 0.44
        spinGroup.addChildNode(barrelNode)

        for i in 0..<spokes {
            let angle = CGFloat(i) / CGFloat(spokes) * .pi * 2
            let spokeGeom = SCNBox(width: outerR * 0.11, height: outerR * 0.66, length: width * 0.12, chamferRadius: 0.01)
            spokeGeom.materials = [rimMat]
            let spoke = SCNNode(geometry: spokeGeom)
            spoke.position = SCNVector3(cos(angle) * outerR * 0.36, sin(angle) * outerR * 0.36, width * 0.40)
            spoke.eulerAngles.z = angle - .pi * 0.5
            spinGroup.addChildNode(spoke)
        }

        let hubGeom = SCNCylinder(radius: outerR * 0.18, height: width * 0.96)
        hubGeom.materials = [rimMat]
        let hub = SCNNode(geometry: hubGeom)
        hub.eulerAngles.x = .pi * 0.5
        spinGroup.addChildNode(hub)

        group.addChildNode(spinGroup)
        return group
    }

    private static func buildCutawayCylinder(spec: VisualizePartSpec, material: SCNMaterial, theme: VisualizeTheme) -> SCNNode {
        let outerR = Float(spec.radius ?? max(0.2, spec.size.x * 0.5))
        let innerR = Float(min(Double(outerR) * 0.92, spec.innerRadius ?? Double(outerR) * 0.82))
        let len = Float(spec.length ?? max(0.3, spec.size.y))
        let cutDeg = Float(spec.cutAngleDeg ?? 110)
        let arcRad = max(0.4, (360 - cutDeg) * .pi / 180.0)
        let startAngle: Float = cutDeg * 0.5 * .pi / 180.0
        let segs = 32
        let halfL = len * 0.5

        var builder = MeshBuilder()
        var outerBot: [UInt32] = []
        var outerTop: [UInt32] = []
        var innerBot: [UInt32] = []
        var innerTop: [UInt32] = []

        for i in 0...segs {
            let u = Float(i) / Float(segs)
            let a = startAngle + u * arcRad
            let ca = cos(a), sa = sin(a)
            let nOut = SIMD3<Float>(ca, 0, sa)
            let nIn = SIMD3<Float>(-ca, 0, -sa)
            outerBot.append(builder.addVertex(SIMD3<Float>(ca * outerR, -halfL, sa * outerR), normal: nOut, uv: SIMD2<Float>(u, 0)))
            outerTop.append(builder.addVertex(SIMD3<Float>(ca * outerR, halfL, sa * outerR), normal: nOut, uv: SIMD2<Float>(u, 1)))
            innerBot.append(builder.addVertex(SIMD3<Float>(ca * innerR, -halfL, sa * innerR), normal: nIn, uv: SIMD2<Float>(u, 0)))
            innerTop.append(builder.addVertex(SIMD3<Float>(ca * innerR, halfL, sa * innerR), normal: nIn, uv: SIMD2<Float>(u, 1)))
        }

        for i in 0..<segs {
            // Outer shell
            builder.addQuad(outerBot[i], outerBot[i + 1], outerTop[i + 1], outerTop[i])
            // Inner shell
            builder.addQuad(innerBot[i + 1], innerBot[i], innerTop[i], innerTop[i + 1])
            // Bottom & top wall rims
            builder.addQuad(innerBot[i], innerBot[i + 1], outerBot[i + 1], outerBot[i])
            builder.addQuad(outerTop[i], outerTop[i + 1], innerTop[i + 1], innerTop[i])
        }
        // Solid longitudinal cutaway cross-section walls (watertight!)
        builder.addQuad(innerBot[0], outerBot[0], outerTop[0], innerTop[0])
        builder.addQuad(outerBot[segs], innerBot[segs], innerTop[segs], outerTop[segs])

        return builder.makeNode(material: material, edgeColor: nsColor(theme.contourEdge, alpha: 0.28), edgeThresholdDeg: spec.edgeThresholdDeg)
    }

    private static func buildBladeRing(spec: VisualizePartSpec, material: SCNMaterial, theme: VisualizeTheme) -> SCNNode {
        let outerR = CGFloat(spec.radius ?? 0.65)
        let hubR = CGFloat(spec.innerRadius ?? Double(outerR) * 0.26)
        let depth = CGFloat(spec.length ?? 0.22)
        let bladeCount = max(4, min(32, spec.count ?? 14))
        let twist = CGFloat(spec.pitch ?? 0.4)

        let spinGroup = SCNNode()
        spinGroup.name = "spinGroup"

        // Central hub + aerodynamic ogive nose cone
        let hubGeom = SCNCylinder(radius: hubR, height: depth)
        hubGeom.materials = [makeMaterial(tone: .graphite, finish: .brushed, opacity: 1, theme: theme)]
        spinGroup.addChildNode(SCNNode(geometry: hubGeom))

        let spinnerGeom = SCNCone(topRadius: 0.01, bottomRadius: hubR, height: depth * 1.15)
        spinnerGeom.materials = [makeMaterial(tone: spec.accent ?? .clayDark, finish: .brushed, opacity: 1, theme: theme)]
        let spinner = SCNNode(geometry: spinnerGeom)
        spinner.position.y = -depth * 0.95
        spinner.eulerAngles.x = .pi
        spinGroup.addChildNode(spinner)

        let bladeLen = max(0.06, outerR - hubR)
        let bladeGeom = SCNBox(width: bladeLen, height: depth * 0.65, length: max(0.016, bladeLen * 0.075), chamferRadius: 0.008)
        bladeGeom.materials = [material]
        for i in 0..<bladeCount {
            let angle = CGFloat(i) / CGFloat(bladeCount) * .pi * 2
            let pivot = SCNNode()
            pivot.eulerAngles.y = angle
            let blade = SCNNode(geometry: bladeGeom)
            blade.position.x = hubR + bladeLen * 0.48
            blade.eulerAngles.x = twist
            pivot.addChildNode(blade)
            spinGroup.addChildNode(pivot)
        }

        let wrapper = SCNNode()
        wrapper.addChildNode(spinGroup)
        return wrapper
    }

    private static func buildCombustorRing(spec: VisualizePartSpec, theme: VisualizeTheme) -> SCNNode {
        let r = CGFloat(spec.radius ?? 0.48)
        let len = CGFloat(spec.length ?? 0.5)
        let count = max(6, min(20, spec.count ?? 12))
        let group = SCNNode()

        let liner = SCNTorus(ringRadius: r, pipeRadius: r * 0.14)
        liner.materials = [makeMaterial(tone: .graphite, finish: .hexMesh, opacity: 1, theme: theme)]
        group.addChildNode(SCNNode(geometry: liner))

        let flameGroup = SCNNode()
        flameGroup.name = "combustorFlames"
        let flameMat = makeMaterial(tone: spec.tone.isAccent ? spec.tone : .ember, finish: .emissive, opacity: 0.92, theme: theme)
        for i in 0..<count {
            let a = CGFloat(i) / CGFloat(count) * .pi * 2
            let cone = SCNCone(topRadius: 0.01, bottomRadius: r * 0.18, height: len * 0.82)
            cone.materials = [flameMat]
            let n = SCNNode(geometry: cone)
            n.position = SCNVector3(cos(a) * r * 0.88, 0, sin(a) * r * 0.88)
            flameGroup.addChildNode(n)
        }
        group.addChildNode(flameGroup)
        return group
    }

    private static func buildShaft(spec: VisualizePartSpec, material: SCNMaterial) -> SCNNode {
        let r = CGFloat(spec.radius ?? 0.10)
        let len = CGFloat(spec.length ?? max(0.5, spec.size.y))
        let group = SCNNode()
        let cyl = SCNCylinder(radius: r, height: len)
        cyl.radialSegmentCount = 24
        cyl.materials = [material]
        group.addChildNode(SCNNode(geometry: cyl))

        // Machined bearing collars near ends
        let collar = SCNCylinder(radius: r * 1.32, height: min(0.12, len * 0.08))
        collar.materials = [material]
        for sgn in [-0.38, 0.38] {
            let cNode = SCNNode(geometry: collar)
            cNode.position.y = len * CGFloat(sgn)
            group.addChildNode(cNode)
        }
        return group
    }

    private static func buildPipe(spec: VisualizePartSpec, material: SCNMaterial) -> SCNNode {
        let radius = Float(spec.radius ?? 0.05)
        let pts: [SIMD3<Float>] = {
            if let profile = spec.profile, profile.count >= 2 {
                return profile.map { SIMD3<Float>(Float($0.x), Float($0.y), Float($0.z)) }
            }
            let l = Float(spec.length ?? 1.4)
            return [SIMD3<Float>(-l * 0.5, 0, 0), SIMD3<Float>(0, 0.15, 0), SIMD3<Float>(l * 0.5, 0, 0)]
        }()
        return buildTubeAlongPoints(pts, radius: radius, radialSegs: 12, material: material)
    }

    private static func buildSpring(spec: VisualizePartSpec, material: SCNMaterial) -> SCNNode {
        let coilR = Float(spec.radius ?? 0.24)
        let wireR = Float(spec.thickness ?? 0.032)
        let len = Float(spec.length ?? 1.1)
        let turns = Float(max(3, min(14, spec.count ?? 6)))
        let steps = Int(turns * 14)
        var pts: [SIMD3<Float>] = []
        pts.reserveCapacity(steps + 1)
        for i in 0...steps {
            let u = Float(i) / Float(steps)
            let a = u * turns * .pi * 2
            pts.append(SIMD3<Float>(cos(a) * coilR, (u - 0.5) * len, sin(a) * coilR))
        }
        return buildTubeAlongPoints(pts, radius: wireR, radialSegs: 8, material: material)
    }

    private static func buildGear(spec: VisualizePartSpec, material: SCNMaterial, theme: VisualizeTheme) -> SCNNode {
        let r = CGFloat(spec.radius ?? 0.48)
        let depth = CGFloat(spec.thickness ?? 0.16)
        let teeth = max(8, min(32, spec.count ?? 16))
        let group = SCNNode()
        let spinGroup = SCNNode()
        spinGroup.name = "spinGroup"

        let body = SCNCylinder(radius: r * 0.86, height: depth)
        body.materials = [material]
        spinGroup.addChildNode(SCNNode(geometry: body))

        let toothW = max(0.03, (2 * .pi * r) / CGFloat(teeth) * 0.42)
        let toothGeom = SCNBox(width: r * 0.24, height: depth * 0.94, length: toothW, chamferRadius: 0.008)
        toothGeom.materials = [material]
        for i in 0..<teeth {
            let a = CGFloat(i) / CGFloat(teeth) * .pi * 2
            let tNode = SCNNode(geometry: toothGeom)
            tNode.position = SCNVector3(cos(a) * r * 0.92, 0, sin(a) * r * 0.92)
            tNode.eulerAngles.y = -a
            spinGroup.addChildNode(tNode)
        }

        let bore = SCNCylinder(radius: r * 0.24, height: depth * 1.06)
        bore.materials = [makeMaterial(tone: .graphite, finish: .brushed, opacity: 1, theme: theme)]
        spinGroup.addChildNode(SCNNode(geometry: bore))

        group.addChildNode(spinGroup)
        return group
    }

    private static func buildBoxPlate(spec: VisualizePartSpec, material: SCNMaterial, theme: VisualizeTheme) -> SCNNode {
        let w = CGFloat(max(0.05, spec.size.x))
        let h = CGFloat(max(0.04, spec.size.y))
        let d = CGFloat(max(0.05, spec.size.z))
        let box = SCNBox(width: w, height: h, length: d, chamferRadius: min(w, h, d) * 0.08)
        box.materials = [material]
        let node = SCNNode(geometry: box)

        // Subtle crisp bounding frame lines for CAD readability
        let edges = buildBoxEdgeNode(w: Float(w), h: Float(h), d: Float(d), color: nsColor(theme.contourEdge, alpha: 0.22))
        node.addChildNode(edges)
        return node
    }

    private static func buildGlassVessel(spec: VisualizePartSpec, theme: VisualizeTheme) -> SCNNode {
        let r = CGFloat(spec.radius ?? max(0.25, spec.size.x * 0.5))
        let h = CGFloat(spec.length ?? max(0.4, spec.size.y))
        let cyl = SCNCylinder(radius: r, height: h)
        cyl.radialSegmentCount = 32
        cyl.materials = [makeMaterial(tone: .clayLight, finish: .glass, opacity: 0.28, theme: theme, doubleSided: true)]
        let node = SCNNode(geometry: cyl)

        let rim = SCNTorus(ringRadius: r, pipeRadius: r * 0.04)
        rim.materials = [makeMaterial(tone: .clayMid, finish: .brushed, opacity: 1, theme: theme)]
        let topRim = SCNNode(geometry: rim)
        topRim.position.y = h * 0.5
        node.addChildNode(topRim)
        return node
    }

    private static func buildLiquidVolume(spec: VisualizePartSpec, theme: VisualizeTheme) -> SCNNode {
        let r = CGFloat(spec.radius ?? max(0.2, spec.size.x * 0.45))
        let h = CGFloat(spec.length ?? max(0.3, spec.size.y))
        let group = SCNNode()
        let cyl = SCNCylinder(radius: r, height: h)
        cyl.materials = [makeMaterial(tone: spec.tone.isAccent ? spec.tone : .cobalt, finish: .glass, opacity: 0.55, theme: theme)]
        let col = SCNNode(geometry: cyl)
        col.name = "liquidColumn"
        group.addChildNode(col)
        return group
    }

    private static func buildGasVolume(spec: VisualizePartSpec, theme: VisualizeTheme) -> SCNNode {
        let r = CGFloat(spec.radius ?? max(0.22, spec.size.x * 0.45))
        let h = CGFloat(spec.length ?? max(0.35, spec.size.y))
        let cyl = SCNCylinder(radius: r, height: h)
        cyl.materials = [makeMaterial(tone: spec.tone.isAccent ? spec.tone : .teal, finish: .emissive, opacity: 0.35, theme: theme)]
        return SCNNode(geometry: cyl)
    }

    private static func buildPistonPlunger(spec: VisualizePartSpec, material: SCNMaterial, theme: VisualizeTheme) -> SCNNode {
        let r = CGFloat(spec.radius ?? 0.32)
        let h = CGFloat(spec.length ?? 0.42)
        let group = SCNNode()
        let head = SCNCylinder(radius: r, height: h)
        head.materials = [material]
        group.addChildNode(SCNNode(geometry: head))

        let ringMat = makeMaterial(tone: .graphite, finish: .brushed, opacity: 1, theme: theme)
        for yOff in [h * 0.28, h * 0.14] {
            let ring = SCNTorus(ringRadius: r * 1.01, pipeRadius: h * 0.03)
            ring.materials = [ringMat]
            let rn = SCNNode(geometry: ring)
            rn.position.y = yOff
            group.addChildNode(rn)
        }
        let rod = SCNCylinder(radius: r * 0.18, height: h * 1.4)
        rod.materials = [ringMat]
        let rodNode = SCNNode(geometry: rod)
        rodNode.position.y = -h * 1.15
        group.addChildNode(rodNode)
        return group
    }

    private static func buildFastenerRing(spec: VisualizePartSpec, material: SCNMaterial) -> SCNNode {
        let r = CGFloat(spec.radius ?? 0.55)
        let boltR = CGFloat(spec.thickness ?? 0.04)
        let count = max(4, min(24, spec.count ?? 8))
        let group = SCNNode()
        let bolt = SCNCylinder(radius: boltR, height: boltR * 1.6)
        bolt.radialSegmentCount = 6
        bolt.materials = [material]
        for i in 0..<count {
            let a = CGFloat(i) / CGFloat(count) * .pi * 2
            let n = SCNNode(geometry: bolt)
            n.position = SCNVector3(cos(a) * r, 0, sin(a) * r)
            group.addChildNode(n)
        }
        return group
    }

    private static func buildFinArray(spec: VisualizePartSpec, material: SCNMaterial) -> SCNNode {
        let w = CGFloat(max(0.2, spec.size.x))
        let h = CGFloat(max(0.15, spec.size.y))
        let d = CGFloat(max(0.2, spec.size.z))
        let count = max(3, min(18, spec.count ?? 9))
        let group = SCNNode()

        let base = SCNBox(width: w, height: h * 0.18, length: d, chamferRadius: 0.01)
        base.materials = [material]
        let baseNode = SCNNode(geometry: base)
        baseNode.position.y = -h * 0.41
        group.addChildNode(baseNode)

        let fin = SCNBox(width: max(0.015, w / CGFloat(count) * 0.36), height: h * 0.85, length: d, chamferRadius: 0.005)
        fin.materials = [material]
        for i in 0..<count {
            let u = CGFloat(i) / CGFloat(max(1, count - 1)) - 0.5
            let fn = SCNNode(geometry: fin)
            fn.position = SCNVector3(u * w * 0.92, h * 0.06, 0)
            group.addChildNode(fn)
        }
        return group
    }

    private static func buildStrut(spec: VisualizePartSpec, material: SCNMaterial) -> SCNNode {
        let r = CGFloat(spec.radius ?? 0.045)
        let len = CGFloat(spec.length ?? max(0.3, spec.size.y))
        let group = SCNNode()
        let rod = SCNCylinder(radius: r, height: len)
        rod.materials = [material]
        group.addChildNode(SCNNode(geometry: rod))
        let eye = SCNSphere(radius: r * 1.65)
        eye.materials = [material]
        for sgn in [-0.5, 0.5] {
            let en = SCNNode(geometry: eye)
            en.position.y = len * CGFloat(sgn)
            group.addChildNode(en)
        }
        return group
    }

    private static func buildStrutBatch(spec: VisualizePartSpec, material: SCNMaterial) -> SCNNode {
        let r = Float(spec.radius ?? 0.035)
        let pts: [SIMD3<Float>] = {
            if let profile = spec.profile, profile.count >= 2 {
                return profile.map { SIMD3<Float>(Float($0.x), Float($0.y), Float($0.z)) }
            }
            return [SIMD3<Float>(-0.8, 0, -0.4), SIMD3<Float>(0, 0.7, 0), SIMD3<Float>(0.8, 0, -0.4), SIMD3<Float>(0, 0.7, 0), SIMD3<Float>(0, 0, 0.5)]
        }()
        return buildTubeAlongPoints(pts, radius: r, radialSegs: 8, material: material)
    }

    private static func buildTunedStrings(spec: VisualizePartSpec, material: SCNMaterial) -> SCNNode {
        let w = CGFloat(max(0.3, spec.size.x))
        let d = CGFloat(max(0.3, spec.size.z))
        let count = max(3, min(20, spec.count ?? 10))
        let group = SCNNode()
        for i in 0..<count {
            let u = CGFloat(i) / CGFloat(max(1, count - 1))
            let len = w * (0.45 + 0.55 * u)
            let wire = SCNCylinder(radius: 0.01 + 0.006 * (1 - u), height: len)
            wire.materials = [material]
            let n = SCNNode(geometry: wire)
            n.eulerAngles.z = .pi * 0.5
            n.position = SCNVector3((len - w) * 0.5, 0, (u - 0.5) * d)
            group.addChildNode(n)
        }
        return group
    }

    private static func buildBaseMount(spec: VisualizePartSpec, material: SCNMaterial, theme: VisualizeTheme) -> SCNNode {
        let w = CGFloat(max(1.0, spec.size.x))
        let h = CGFloat(max(0.06, spec.size.y))
        let d = CGFloat(max(1.0, spec.size.z))
        let group = SCNNode()
        let slab = SCNBox(width: w, height: h, length: d, chamferRadius: min(0.04, h * 0.3))
        slab.materials = [material]
        group.addChildNode(SCNNode(geometry: slab))

        // Subtle recessed studio reference grid markings on deck
        let lineMat = SCNMaterial()
        lineMat.lightingModel = .constant
        lineMat.diffuse.contents = nsColor(theme.contourEdge, alpha: 0.16)
        let stripe = SCNBox(width: w * 0.88, height: 0.004, length: 0.03, chamferRadius: 0)
        stripe.materials = [lineMat]
        for zOff in [-d * 0.28, 0, d * 0.28] {
            let s = SCNNode(geometry: stripe)
            s.position = SCNVector3(0, h * 0.505, zOff)
            group.addChildNode(s)
        }
        return group
    }

    // MARK: - Volumetric Force & Fluid Primitives (Engine A Signature)

    private static func buildAirVolume(spec: VisualizePartSpec, theme: VisualizeTheme) -> SCNNode {
        let w = CGFloat(max(0.6, spec.size.x))
        let h = CGFloat(max(0.25, spec.size.y))
        let d = CGFloat(max(0.4, spec.size.z))
        let tone = spec.tone.isAccent ? spec.tone : .cobalt
        let count = max(4, min(14, spec.count ?? 7))

        let group = SCNNode()
        let envGeom = SCNBox(width: w, height: h, length: d, chamferRadius: min(h, d) * 0.2)
        envGeom.materials = [makeMaterial(tone: tone, finish: .emissive, opacity: 0.16, theme: theme)]
        let envNode = SCNNode(geometry: envGeom)
        envNode.name = "airEnvelope"
        group.addChildNode(envNode)

        let tracers = SCNNode()
        tracers.name = "airTracers"
        let tracerMat = makeMaterial(tone: tone, finish: .emissive, opacity: 0.82, theme: theme)
        for i in 0..<count {
            let u = CGFloat(i) / CGFloat(max(1, count - 1)) - 0.5
            let rod = SCNCapsule(capRadius: 0.018, height: min(0.65, w * 0.22))
            rod.materials = [tracerMat]
            let n = AirTracerNode(geometry: rod, spanX: w)
            n.eulerAngles.z = .pi * 0.5
            n.position = SCNVector3(0, sin(u * .pi * 2) * h * 0.22, u * d * 0.78)
            tracers.addChildNode(n)
        }
        group.addChildNode(tracers)
        return group
    }

    private static func buildJetPlume(spec: VisualizePartSpec, theme: VisualizeTheme) -> SCNNode {
        let r = CGFloat(spec.radius ?? 0.22)
        let len = CGFloat(spec.length ?? 1.4)
        let tone = spec.tone.isAccent ? spec.tone : .ember
        let group = SCNNode()

        // Machined De Laval nozzle collar at origin
        let nozzle = SCNCone(topRadius: r * 0.55, bottomRadius: r * 0.92, height: r * 1.1)
        nozzle.materials = [makeMaterial(tone: .graphite, finish: .brushed, opacity: 1, theme: theme)]
        let nozNode = SCNNode(geometry: nozzle)
        nozNode.position.y = r * 0.45
        group.addChildNode(nozNode)

        // Outer translucent supersonic plume cone + inner bright core
        let plumeBody = SCNNode()
        plumeBody.name = "plumeBody"

        let outer = SCNCone(topRadius: r * 0.72, bottomRadius: r * 1.55, height: len)
        let outerMat = makeMaterial(tone: tone, finish: .emissive, opacity: 0.55, theme: theme)
        outer.materials = [outerMat]
        let outerNode = SCNNode(geometry: outer)
        outerNode.position.y = -len * 0.5
        plumeBody.addChildNode(outerNode)

        let inner = SCNCone(topRadius: r * 0.36, bottomRadius: r * 0.08, height: len * 0.85)
        inner.materials = [makeMaterial(tone: .clayLight, finish: .emissive, opacity: 0.88, theme: theme)]
        let innerNode = SCNNode(geometry: inner)
        innerNode.position.y = -len * 0.42
        plumeBody.addChildNode(innerNode)
        group.addChildNode(plumeBody)

        // Animated Mach shock diamonds
        let diamonds = SCNNode()
        diamonds.name = "shockDiamonds"
        let diamondMat = makeMaterial(tone: .gold, finish: .emissive, opacity: 0.9, theme: theme)
        for _ in 0..<4 {
            let octa = SCNSphere(radius: r * 0.28)
            octa.materials = [diamondMat]
            diamonds.addChildNode(SCNNode(geometry: octa))
        }
        group.addChildNode(diamonds)
        return group
    }

    private static func buildMistCone(spec: VisualizePartSpec, theme: VisualizeTheme) -> SCNNode {
        let r = CGFloat(spec.radius ?? 0.18)
        let len = CGFloat(spec.length ?? 1.3)
        let tone = spec.tone.isAccent ? spec.tone : .teal
        let group = SCNNode()

        // Cold-gas bell nozzle
        let bell = SCNCone(topRadius: r * 0.45, bottomRadius: r * 0.85, height: r * 0.95)
        bell.materials = [makeMaterial(tone: .graphite, finish: .brushed, opacity: 1, theme: theme)]
        let bellNode = SCNNode(geometry: bell)
        bellNode.position.y = r * 0.35
        group.addChildNode(bellNode)

        let mistBody = SCNNode()
        mistBody.name = "mistBody"
        let cone = SCNCone(topRadius: r * 0.62, bottomRadius: r * 2.1, height: len)
        cone.materials = [makeMaterial(tone: tone, finish: .emissive, opacity: 0.44, theme: theme)]
        let coneNode = SCNNode(geometry: cone)
        coneNode.position.y = -len * 0.5
        mistBody.addChildNode(coneNode)
        group.addChildNode(mistBody)

        // Golden-angle animated cryogenic vapor droplets
        let droplets = SCNNode()
        droplets.name = "mistDroplets"
        let dropMat = makeMaterial(tone: .clayLight, finish: .emissive, opacity: 0.72, theme: theme)
        for _ in 0..<12 {
            let bead = SCNSphere(radius: r * 0.16)
            bead.materials = [dropMat]
            droplets.addChildNode(SCNNode(geometry: bead))
        }
        group.addChildNode(droplets)
        return group
    }

    private static func buildSphere(spec: VisualizePartSpec, material: SCNMaterial) -> SCNNode {
        let r = CGFloat(spec.radius ?? max(0.15, spec.size.x * 0.5))
        let sphere = SCNSphere(radius: r)
        sphere.segmentCount = 32
        sphere.materials = [material]
        let node = SCNNode(geometry: sphere)
        node.name = "spinGroup"
        return node
    }

    private static func buildCone(spec: VisualizePartSpec, material: SCNMaterial) -> SCNNode {
        let bottomR = CGFloat(spec.radius ?? max(0.15, spec.size.x * 0.5))
        let topR = CGFloat(spec.innerRadius ?? 0.0)
        let height = CGFloat(spec.length ?? max(0.25, spec.size.y))
        let cone = SCNCone(topRadius: topR, bottomRadius: bottomR, height: height)
        cone.radialSegmentCount = 28
        cone.materials = [material]
        return SCNNode(geometry: cone)
    }

    private static func buildTorus(spec: VisualizePartSpec, material: SCNMaterial) -> SCNNode {
        let ringR = CGFloat(spec.radius ?? max(0.25, spec.size.x * 0.5))
        let pipeR = CGFloat(spec.thickness ?? max(0.05, ringR * 0.22))
        let torus = SCNTorus(ringRadius: ringR, pipeRadius: pipeR)
        torus.ringSegmentCount = 36
        torus.pipeSegmentCount = 18
        torus.materials = [material]
        let node = SCNNode(geometry: torus)
        node.name = "spinGroup"
        return node
    }

    private static func buildArrow3D(spec: VisualizePartSpec, material: SCNMaterial, theme: VisualizeTheme) -> SCNNode {
        let group = SCNNode()
        let start: SIMD3<Float>
        let end: SIMD3<Float>
        if let profile = spec.profile, profile.count >= 2, let p0 = profile.first, let p1 = profile.last {
            start = SIMD3<Float>(Float(p0.x), Float(p0.y), Float(p0.z))
            end = SIMD3<Float>(Float(p1.x), Float(p1.y), Float(p1.z))
        } else {
            let len = Float(spec.length ?? max(0.6, spec.size.y))
            start = SIMD3<Float>(0, 0, 0)
            end = SIMD3<Float>(0, len, 0)
        }
        let delta = end - start
        let totalLen = max(0.12, simd_length(delta))
        let dir = simd_length(delta) > 1e-4 ? simd_normalize(delta) : SIMD3<Float>(0, 1, 0)
        let shaftR = CGFloat(spec.radius ?? Double(max(0.035, totalLen * 0.045)))
        let headH = CGFloat(min(totalLen * 0.36, Float(shaftR) * 4.5))
        let shaftLen = CGFloat(max(0.04, totalLen - Float(headH)))

        let arrowBody = SCNNode()
        let shaft = SCNCylinder(radius: shaftR, height: shaftLen)
        shaft.materials = [material]
        let shaftNode = SCNNode(geometry: shaft)
        shaftNode.position = SCNVector3(0, shaftLen * 0.5, 0)
        arrowBody.addChildNode(shaftNode)

        let head = SCNCone(topRadius: 0, bottomRadius: shaftR * 2.2, height: headH)
        head.materials = [material]
        let headNode = SCNNode(geometry: head)
        headNode.position = SCNVector3(0, shaftLen + headH * 0.5, 0)
        arrowBody.addChildNode(headNode)

        arrowBody.position = SCNVector3(CGFloat(start.x), CGFloat(start.y), CGFloat(start.z))
        let up = SIMD3<Float>(0, 1, 0)
        let dot = max(-1.0, min(1.0, simd_dot(up, dir)))
        if dot < -0.999 {
            arrowBody.simdOrientation = simd_quatf(angle: .pi, axis: SIMD3<Float>(1, 0, 0))
        } else if dot < 0.999 {
            let axis = simd_normalize(simd_cross(up, dir))
            arrowBody.simdOrientation = simd_quatf(angle: acos(dot), axis: axis)
        }
        group.addChildNode(arrowBody)
        return group
    }

    private static func buildRayBeam(spec: VisualizePartSpec, theme: VisualizeTheme) -> SCNNode {
        let tone = spec.tone.isAccent ? spec.tone : .gold
        let pts: [SIMD3<Float>] = {
            if let profile = spec.profile, profile.count >= 2 {
                return profile.map { SIMD3<Float>(Float($0.x), Float($0.y), Float($0.z)) }
            }
            let len = Float(spec.length ?? max(1.2, spec.size.x))
            return [SIMD3<Float>(-len * 0.5, 0, 0), SIMD3<Float>(len * 0.5, 0, 0)]
        }()
        let outerR = Float(spec.radius ?? 0.055)
        let group = SCNNode()
        let outerMat = makeMaterial(tone: tone, finish: .emissive, opacity: 0.42, theme: theme)
        group.addChildNode(buildTubeAlongPoints(pts, radius: outerR, radialSegs: 10, material: outerMat))
        let coreMat = makeMaterial(tone: .clayLight, finish: .emissive, opacity: 0.92, theme: theme)
        group.addChildNode(buildTubeAlongPoints(pts, radius: outerR * 0.38, radialSegs: 8, material: coreMat))

        let pulses = FlowRibbonMotesNode(waypoints: pts)
        pulses.name = "rayPulses"
        let pulseMat = makeMaterial(tone: .clayLight, finish: .emissive, opacity: 0.95, theme: theme)
        for _ in 0..<3 {
            let orb = SCNSphere(radius: CGFloat(outerR * 1.1))
            orb.materials = [pulseMat]
            pulses.addChildNode(SCNNode(geometry: orb))
        }
        group.addChildNode(pulses)
        return group
    }

    private static func buildFlowRibbon(spec: VisualizePartSpec, theme: VisualizeTheme) -> SCNNode {
        let tone = spec.tone.isAccent ? spec.tone : .orange
        let mat = makeMaterial(tone: tone, finish: .emissive, opacity: 0.68, theme: theme)
        let pts: [SIMD3<Float>] = {
            if let profile = spec.profile, profile.count >= 2 {
                return profile.map { SIMD3<Float>(Float($0.x), Float($0.y), Float($0.z)) }
            }
            return [
                SIMD3<Float>(-1.2, 0.0, 0),
                SIMD3<Float>(-0.4, 0.22, 0),
                SIMD3<Float>(0.4, -0.18, 0),
                SIMD3<Float>(1.2, 0.05, 0),
            ]
        }()
        let group = SCNNode()
        group.addChildNode(buildTubeAlongPoints(pts, radius: Float(spec.radius ?? 0.045), radialSegs: 10, material: mat))

        let motes = FlowRibbonMotesNode(waypoints: pts)
        motes.name = "ribbonMotes"
        let moteMat = makeMaterial(tone: .clayLight, finish: .emissive, opacity: 0.9, theme: theme)
        for _ in 0..<6 {
            let s = SCNSphere(radius: 0.055)
            s.materials = [moteMat]
            motes.addChildNode(SCNNode(geometry: s))
        }
        group.addChildNode(motes)
        return group
    }

    private static func samplePolyline(_ points: [SIMD3<Float>], t: Float) -> SIMD3<Float> {
        guard points.count >= 2 else { return points.first ?? .zero }
        let clamped = max(0, min(1, t))
        var lengths: [Float] = [0]
        var total: Float = 0
        for i in 1..<points.count {
            total += simd_length(points[i] - points[i - 1])
            lengths.append(total)
        }
        guard total > 1e-5 else { return points[0] }
        let target = clamped * total
        for i in 1..<points.count {
            if target <= lengths[i] || i == points.count - 1 {
                let segLen = max(1e-5, lengths[i] - lengths[i - 1])
                let u = max(0, min(1, (target - lengths[i - 1]) / segLen))
                return points[i - 1] + (points[i] - points[i - 1]) * u
            }
        }
        return points.last ?? .zero
    }

    // MARK: - Parallel-Transport Tube Sweeper & Custom Mesh Builder

    private static func buildTubeAlongPoints(_ rawPoints: [SIMD3<Float>], radius: Float, radialSegs: Int, material: SCNMaterial) -> SCNNode {
        // Deduplicate consecutive identical points to avoid zero-length tangents & NaN frames
        var points: [SIMD3<Float>] = []
        for p in rawPoints {
            let safe = SIMD3<Float>(p.x.isFinite ? p.x : 0, p.y.isFinite ? p.y : 0, p.z.isFinite ? p.z : 0)
            if let last = points.last, simd_length(safe - last) <= 1e-4 { continue }
            points.append(safe)
        }
        guard points.count >= 2 else { return SCNNode() }
        var builder = MeshBuilder()
        let segs = max(6, radialSegs)
        var prevNormal = SIMD3<Float>(0, 1, 0)
        var rings: [[UInt32]] = []

        for i in 0..<points.count {
            let diff: SIMD3<Float>
            if i == 0 {
                diff = points[1] - points[0]
            } else if i == points.count - 1 {
                diff = points[i] - points[i - 1]
            } else {
                diff = points[i + 1] - points[i - 1]
            }
            let tangent = simd_length(diff) > 1e-5 ? simd_normalize(diff) : SIMD3<Float>(1, 0, 0)
            var normal = prevNormal - simd_dot(prevNormal, tangent) * tangent
            if simd_length(normal) < 1e-4 {
                let up = abs(tangent.y) < 0.9 ? SIMD3<Float>(0, 1, 0) : SIMD3<Float>(1, 0, 0)
                normal = simd_normalize(simd_cross(tangent, up))
            } else {
                normal = simd_normalize(normal)
            }
            let binormal = simd_normalize(simd_cross(tangent, normal))
            prevNormal = normal

            var ring: [UInt32] = []
            for j in 0..<segs {
                let a = Float(j) / Float(segs) * .pi * 2
                let offset = normal * cos(a) + binormal * sin(a)
                ring.append(builder.addVertex(points[i] + offset * radius, normal: offset, uv: SIMD2<Float>(Float(i) / Float(points.count - 1), Float(j) / Float(segs))))
            }
            rings.append(ring)
        }

        for i in 0..<(rings.count - 1) {
            for j in 0..<segs {
                let jNext = (j + 1) % segs
                builder.addQuad(rings[i][j], rings[i + 1][j], rings[i + 1][jNext], rings[i][jNext])
            }
        }
        return builder.makeNode(material: material, edgeColor: nil, edgeThresholdDeg: 45)
    }

    private static func buildBoxEdgeNode(w: Float, h: Float, d: Float, color: NSColor) -> SCNNode {
        let hx = w * 0.5, hy = h * 0.5, hz = d * 0.5
        let verts: [SCNVector3] = [
            SCNVector3(-hx, -hy, -hz), SCNVector3(hx, -hy, -hz),
            SCNVector3(hx, hy, -hz), SCNVector3(-hx, hy, -hz),
            SCNVector3(-hx, -hy, hz), SCNVector3(hx, -hy, hz),
            SCNVector3(hx, hy, hz), SCNVector3(-hx, hy, hz),
        ]
        let indices: [UInt32] = [
            0, 1, 1, 2, 2, 3, 3, 0,
            4, 5, 5, 6, 6, 7, 7, 4,
            0, 4, 1, 5, 2, 6, 3, 7,
        ]
        let src = SCNGeometrySource(vertices: verts)
        let elem = SCNGeometryElement(indices: indices, primitiveType: .line)
        let geom = SCNGeometry(sources: [src], elements: [elem])
        let mat = SCNMaterial()
        mat.lightingModel = .constant
        mat.diffuse.contents = color
        geom.materials = [mat]
        let node = SCNNode(geometry: geom)
        node.name = "contourEdge"
        return node
    }

    private struct MeshBuilder {
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var indices: [UInt32] = []

        mutating func addVertex(_ p: SIMD3<Float>, normal: SIMD3<Float>, uv: SIMD2<Float>) -> UInt32 {
            let safeP = SIMD3<Float>(p.x.isFinite ? p.x : 0, p.y.isFinite ? p.y : 0, p.z.isFinite ? p.z : 0)
            let nLen = simd_length(normal)
            let safeN = (nLen.isFinite && nLen > 1e-5) ? (normal / nLen) : SIMD3<Float>(0, 1, 0)
            let idx = UInt32(positions.count)
            positions.append(safeP)
            normals.append(safeN)
            uvs.append(uv)
            return idx
        }

        mutating func addTriangle(_ a: UInt32, _ b: UInt32, _ c: UInt32) {
            indices.append(a); indices.append(b); indices.append(c)
        }

        mutating func addQuad(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ d: UInt32) {
            addTriangle(a, b, c)
            addTriangle(a, c, d)
        }

        @MainActor
        func makeNode(material: SCNMaterial, edgeColor: NSColor?, edgeThresholdDeg: Double) -> SCNNode {
            let scnVerts = positions.map { SCNVector3($0.x, $0.y, $0.z) }
            let scnNorms = normals.map { SCNVector3($0.x, $0.y, $0.z) }
            let scnUVs = uvs.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) }
            let vSrc = SCNGeometrySource(vertices: scnVerts)
            let nSrc = SCNGeometrySource(normals: scnNorms)
            let uvSrc = SCNGeometrySource(textureCoordinates: scnUVs)
            let elem = SCNGeometryElement(indices: indices, primitiveType: .triangles)
            let geom = SCNGeometry(sources: [vSrc, nSrc, uvSrc], elements: [elem])
            geom.materials = [material]
            let node = SCNNode(geometry: geom)

            if let edgeColor, indices.count >= 3 {
                let cosThresh = Float(cos(edgeThresholdDeg * .pi / 180.0))
                var edgeFaces: [VisualizeEdgeKey: [SIMD3<Float>]] = [:]
                for i in stride(from: 0, to: indices.count - 2, by: 3) {
                    let i0 = indices[i], i1 = indices[i + 1], i2 = indices[i + 2]
                    let p0 = positions[Int(i0)], p1 = positions[Int(i1)], p2 = positions[Int(i2)]
                    let cross = simd_cross(p1 - p0, p2 - p0)
                    let len = simd_length(cross)
                    guard len > 1e-6 else { continue }
                    let fn = cross / len
                    for (u, v) in [(i0, i1), (i1, i2), (i2, i0)] {
                        let key = VisualizeEdgeKey(a: min(u, v), b: max(u, v))
                        edgeFaces[key, default: []].append(fn)
                    }
                }
                var lineIndices: [UInt32] = []
                for (edge, norms) in edgeFaces {
                    if norms.count == 1 || (norms.count >= 2 && simd_dot(norms[0], norms[1]) < cosThresh) {
                        lineIndices.append(edge.a)
                        lineIndices.append(edge.b)
                    }
                }
                if !lineIndices.isEmpty {
                    let lineElem = SCNGeometryElement(indices: lineIndices, primitiveType: .line)
                    let lineGeom = SCNGeometry(sources: [vSrc], elements: [lineElem])
                    let lineMat = SCNMaterial()
                    lineMat.lightingModel = .constant
                    lineMat.diffuse.contents = edgeColor
                    lineGeom.materials = [lineMat]
                    let lineNode = SCNNode(geometry: lineGeom)
                    lineNode.name = "contourEdge"
                    node.addChildNode(lineNode)
                }
            }
            return node
        }
    }

    // MARK: - Helpers

    private static func attach(_ child: SCNNode, to parent: SCNNode) {
        parent.addChildNode(child)
    }

    static func scnVec(_ v: VisualizeVec3) -> SCNVector3 {
        SCNVector3(CGFloat(v.x), CGFloat(v.y), CGFloat(v.z))
    }

    static func nsColor(_ rgb: VisualizeRGB, alpha: Double = 1.0) -> NSColor {
        NSColor(srgbRed: CGFloat(rgb.r), green: CGFloat(rgb.g), blue: CGFloat(rgb.b), alpha: CGFloat(alpha))
    }

    private static func tintedTexture(_ base: CGImage, rgb: VisualizeRGB) -> CGImage? {
        let w = base.width, h = base.height
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        ctx.draw(base, in: rect)
        ctx.setBlendMode(.multiply)
        ctx.setFillColor(CGColor(red: CGFloat(rgb.r), green: CGFloat(rgb.g), blue: CGFloat(rgb.b), alpha: 1))
        ctx.fill(rect)
        return ctx.makeImage()
    }

    private static func fallback1x1Image() -> CGImage {
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(CGColor(red: 0.9, green: 0.9, blue: 0.9, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        return ctx.makeImage()!
    }
}

private struct VisualizeEdgeKey: Hashable, Sendable {
    let a: UInt32
    let b: UInt32
}

private final class AirTracerNode: SCNNode {
    let spanX: CGFloat

    init(geometry: SCNGeometry, spanX: CGFloat) {
        self.spanX = spanX
        super.init()
        self.geometry = geometry
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }
}

private final class FlowRibbonMotesNode: SCNNode {
    let waypoints: [SIMD3<Float>]

    init(waypoints: [SIMD3<Float>]) {
        self.waypoints = waypoints
        super.init()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }
}

