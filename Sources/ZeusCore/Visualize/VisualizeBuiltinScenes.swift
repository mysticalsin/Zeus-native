import Foundation

/// Instant flagship parametric scenes (MIT-derived from Aaryan1524/Visualize) plus deterministic
/// offline fallback scenes so Zeus renders interactive 3D CAD and 2D Tactile animations immediately
/// even before or without a cloud LLM response.
public enum VisualizeBuiltinScenes {
    /// Matches a prompt to an instant flagship scene when the user asks cleanly about one of the
    /// signature topics without custom context, comparisons, or language/environment adaptations.
    public static func matchBuiltin(for prompt: String, hasContext: Bool = false) -> VisualizeScene? {
        guard !hasContext else { return nil }
        let lower = prompt.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return nil }
        if hasCustomVariationQualifier(lower) { return nil }
        return matchSignatureTopic(lower)
    }

    /// Returns a clean, interactive fallback scene when streaming fails or no brain provider is configured.
    public static func fallbackScene(for prompt: String, route: VisualizeRouteDecision) -> VisualizeScene {
        let lower = prompt.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let builtin = matchSignatureTopic(lower) {
            return builtin
        }
        switch route.engine {
        case .engineA:
            return genericMechanicalFallback(topic: prompt)
        case .engineC:
            return genericConceptualFallback(topic: prompt)
        }
    }

    private static func hasCustomVariationQualifier(_ lower: String) -> Bool {
        let qualifiers = [
            " in swift", " in python", " in rust", " in react", " in go", " in java",
            " in c++", " in typescript", " in javascript", " in redis", " in sql",
            " in my ", " for my ", " with my ", " on my screen", " on the screen",
            " this code", " this app", " on mars", " on the moon", " underwater",
            " compare ", " versus ", " vs ", " adapted to ", " at mach ",
            " failure mode", " compressor stall", " distributed ", " thread-safe",
            " concurrent ", " lock-free", " lfu", " sharded ", " multi-level",
        ]
        return qualifiers.contains(where: { lower.contains($0) })
    }

    private static func matchSignatureTopic(_ lower: String) -> VisualizeScene? {
        guard !lower.isEmpty else { return nil }

        if (lower.contains("tesla") && (lower.contains("fly") || lower.contains("hover") || lower.contains("thruster") || lower.contains("rocket") || lower.contains("ceiling") || lower.contains("suction")))
            || (lower.contains("roadster") && (lower.contains("fly") || lower.contains("hover") || lower.contains("thruster") || lower.contains("rocket") || lower.contains("ceiling") || lower.contains("suction")))
            || (lower.contains("car") && (lower.contains("fly") || lower.contains("hover")) && (lower.contains("thruster") || lower.contains("cold gas") || lower.contains("cold-gas") || lower.contains("suction")))
            || lower.contains("flying tesla")
        {
            return teslaRoadsterFlight()
        }

        if lower.contains("turbofan")
            || lower.contains("jet engine")
            || (lower.contains("jet") && lower.contains("bypass"))
        {
            return highBypassTurbofan()
        }

        if lower.contains("lru cache")
            || lower.contains("least recently used")
        {
            return lruCache()
        }

        return nil
    }

    // MARK: - Flagship 1: Tesla Roadster Cold-Gas Thrusters & Inverted Suction (Engine A)

    public static func teslaRoadsterFlight() -> VisualizeScene {
        let header = VisualizeHeader(
            engine: .engineA,
            title: "How a Tesla Can Fly",
            subtitle: "10,000 psi cold-gas COPV thrusters vs. underbody suction ground effect",
            theme: .light,
            camera: VisualizeCameraPose(
                position: VisualizeVec3(x: 6.8, y: 3.1, z: 7.4),
                target: VisualizeVec3(x: 0, y: 0.95, z: 0),
                fov: 26
            ),
            variants: [
                VisualizeVariant(id: "thruster", label: "Rocket Thruster Hop", shortLabel: "Thrusters"),
                VisualizeVariant(id: "suction", label: "Inverted Ceiling Suction", shortLabel: "Suction"),
            ],
            defaultVariant: "thruster",
            controls: [
                VisualizeControl(id: "valve", label: "Thruster Valve", unit: "%", min: 0, max: 100, step: 5, defaultValue: 85, decimals: 0),
                VisualizeControl(id: "fan", label: "Suction Fan", unit: "%", min: 0, max: 100, step: 5, defaultValue: 80, decimals: 0),
                VisualizeControl(id: "gap", label: "Skirt Gap", unit: "mm", min: 4, max: 35, step: 1, defaultValue: 10, decimals: 0),
            ],
            telemetry: [
                VisualizeTelemetrySpec(id: "lift", label: "Lift / Suction", expr: "activeForce", unit: "kN", decimals: 1, accent: .teal),
                VisualizeTelemetrySpec(id: "weight", label: "Car Weight", expr: "17.65", unit: "kN", decimals: 1, accent: .clayDark),
                VisualizeTelemetrySpec(id: "margin", label: "Net Margin", expr: "netMargin", unit: "kN", decimals: 1, accent: .orange),
                VisualizeTelemetrySpec(id: "height", label: "Hover Height", expr: "hoverMeters", unit: "m", decimals: 2, accent: .cobalt),
            ]
        )

        let parts: [VisualizePartSpec] = [
            VisualizePartSpec(
                id: "track",
                kind: .baseMount,
                label: "Test Track Deck",
                detail: "Rigid reference datum showing ground clearance as downward thrust overcomes the car's 17.65 kN weight.",
                position: VisualizeVec3(x: 0, y: -0.06, z: 0),
                size: VisualizeVec3(x: 9.0, y: 0.12, z: 5.2),
                tone: .clayMid,
                finish: .panelSeams
            ),
            VisualizePartSpec(
                id: "chassis",
                kind: .boxPlate,
                label: "Carbon Tub Chassis",
                detail: "Monocoque structural floor tying the 1,800 kg battery mass, COPV mounts, suction fan duct, and four corner thruster hardpoints together.",
                position: VisualizeVec3(x: 0, y: 0.44, z: 0),
                size: VisualizeVec3(x: 3.9, y: 0.22, z: 1.72),
                tone: .graphite,
                finish: .carbon
            ),
            VisualizePartSpec(
                id: "body",
                kind: .carBody,
                label: "Roadster Aero Body",
                detail: "Low-drag composite shell rendered semi-translucent so you can inspect the internal COPV tanks, manifold, and underbody fan.",
                parent: "chassis",
                position: VisualizeVec3(x: 0, y: 0.46, z: 0),
                size: VisualizeVec3(x: 4.35, y: 0.96, z: 1.92),
                tone: .clayLight,
                finish: .lacquer,
                opacity: 0.92
            ),
            VisualizePartSpec(
                id: "wing",
                kind: .airfoilWing,
                label: "Active Rear Wing",
                detail: "Trimmed rear airfoil that stabilizes pitch during high-speed runs and transitions during hover.",
                parent: "chassis",
                position: VisualizeVec3(x: -1.92, y: 0.78, z: 0),
                size: VisualizeVec3(x: 0.44, y: 0.12, z: 1.76),
                pitch: 0.14,
                tone: .graphite,
                finish: .carbon
            ),
            VisualizePartSpec(
                id: "wheelFL",
                kind: .forgedWheel,
                label: "Front Left Wheel",
                detail: "Lightweight forged wheel assembly; wheel spin slows once corner thrusters lift the tires off the deck.",
                parent: "chassis",
                position: VisualizeVec3(x: 1.32, y: -0.08, z: 0.92),
                radius: 0.36,
                thickness: 0.24,
                count: 5,
                tone: .graphite,
                finish: .tread,
                accent: .ember
            ),
            VisualizePartSpec(
                id: "wheelFR",
                kind: .forgedWheel,
                label: "Front Right Wheel",
                detail: "Lightweight forged wheel assembly matched to the front suspension load path.",
                parent: "chassis",
                position: VisualizeVec3(x: 1.32, y: -0.08, z: -0.92),
                rotation: VisualizeVec3(x: 0, y: .pi, z: 0),
                radius: 0.36,
                thickness: 0.24,
                count: 5,
                tone: .graphite,
                finish: .tread,
                accent: .ember
            ),
            VisualizePartSpec(
                id: "wheelRL",
                kind: .forgedWheel,
                label: "Rear Left Wheel",
                detail: "Wide rear traction wheel situated adjacent to the high-thrust rear De Laval nozzles.",
                parent: "chassis",
                position: VisualizeVec3(x: -1.32, y: -0.08, z: 0.92),
                radius: 0.38,
                thickness: 0.28,
                count: 5,
                tone: .graphite,
                finish: .tread,
                accent: .ember
            ),
            VisualizePartSpec(
                id: "wheelRR",
                kind: .forgedWheel,
                label: "Rear Right Wheel",
                detail: "Wide rear traction wheel supporting rear corner load before liftoff.",
                parent: "chassis",
                position: VisualizeVec3(x: -1.32, y: -0.08, z: -0.92),
                rotation: VisualizeVec3(x: 0, y: .pi, z: 0),
                radius: 0.38,
                thickness: 0.28,
                count: 5,
                tone: .graphite,
                finish: .tread,
                accent: .ember
            ),
            VisualizePartSpec(
                id: "copvLeft",
                kind: .cutawayCylinder,
                label: "10,000 psi N2 COPV Tank",
                detail: "Carbon-overwrapped pressure vessel storing compressed nitrogen at 690 bar (~10,000 psi) for instant cold-gas mass flow without combustion.",
                parent: "chassis",
                position: VisualizeVec3(x: -0.45, y: 0.36, z: 0.36),
                rotation: VisualizeVec3(x: 0, y: 0, z: .pi * 0.5),
                radius: 0.24,
                innerRadius: 0.20,
                length: 1.25,
                cutAngleDeg: 105,
                tone: .graphite,
                finish: .carbon,
                accent: .cobalt
            ),
            VisualizePartSpec(
                id: "copvRight",
                kind: .cutawayCylinder,
                label: "Secondary COPV Tank",
                detail: "Balanced twin nitrogen reservoir keeping the center of gravity symmetric across both sides of the chassis.",
                parent: "chassis",
                position: VisualizeVec3(x: -0.45, y: 0.36, z: -0.36),
                rotation: VisualizeVec3(x: 0, y: 0, z: .pi * 0.5),
                radius: 0.24,
                innerRadius: 0.20,
                length: 1.25,
                cutAngleDeg: 105,
                tone: .graphite,
                finish: .carbon,
                accent: .cobalt
            ),
            VisualizePartSpec(
                id: "manifold",
                kind: .pipe,
                label: "High-Pressure Feed Manifold",
                detail: "Titanium distribution manifold metering pressurized nitrogen through fast-acting solenoid valves to all four corner thrusters.",
                parent: "chassis",
                position: VisualizeVec3(x: 0, y: 0.20, z: 0),
                radius: 0.045,
                profile: [
                    VisualizeVec3(x: -0.95, y: 0.12, z: 0.34),
                    VisualizeVec3(x: -0.15, y: 0.08, z: 0.0),
                    VisualizeVec3(x: 0.95, y: 0.06, z: 0.0),
                ],
                tone: .clayMid,
                finish: .brushed,
                accent: .cobalt
            ),
            VisualizePartSpec(
                id: "suctionFan",
                kind: .bladeRing,
                label: "Counter-Rotating Suction Fan",
                detail: "High-static-pressure electric ducted fan evacuating air from beneath the underbody floor to create strong suction clamping.",
                parent: "chassis",
                position: VisualizeVec3(x: 0.1, y: 0.05, z: 0),
                rotation: .zero,
                radius: 0.52,
                innerRadius: 0.14,
                length: 0.16,
                count: 11,
                pitch: 0.42,
                tone: .clayMid,
                finish: .brushed,
                accent: .cobalt
            ),
            VisualizePartSpec(
                id: "suctionPlenum",
                kind: .airVolume,
                label: "Low-Pressure Suction Plenum",
                detail: "Sealed underbody vacuum chamber; atmospheric pressure acting over the car's footprint generates up to 23.5 kN when skirt gap stays tight.",
                parent: "chassis",
                position: VisualizeVec3(x: 0, y: -0.22, z: 0),
                size: VisualizeVec3(x: 3.1, y: 0.34, z: 1.48),
                count: 7,
                tone: .cobalt,
                finish: .emissive,
                opacity: 0.42,
                visibleInVariants: ["suction"]
            ),
            VisualizePartSpec(
                id: "thrusterFL",
                kind: .mistCone,
                label: "Front-Left Cold-Gas Thruster",
                detail: "Forward supersonic nitrogen jet balancing pitch moment so the Roadster hovers level instead of pitching nose-down.",
                parent: "chassis",
                position: VisualizeVec3(x: 1.15, y: -0.14, z: 0.58),
                radius: 0.18,
                length: 1.35,
                tone: .teal,
                finish: .emissive,
                visibleInVariants: ["thruster"]
            ),
            VisualizePartSpec(
                id: "thrusterFR",
                kind: .mistCone,
                label: "Front-Right Cold-Gas Thruster",
                detail: "Forward-right corner thruster providing roll stabilization and symmetric vertical lift.",
                parent: "chassis",
                position: VisualizeVec3(x: 1.15, y: -0.14, z: -0.58),
                radius: 0.18,
                length: 1.35,
                tone: .teal,
                finish: .emissive,
                visibleInVariants: ["thruster"]
            ),
            VisualizePartSpec(
                id: "thrusterRL",
                kind: .jetPlume,
                label: "Rear-Left De Laval Nozzle",
                detail: "Converging-diverging nozzle accelerating cold nitrogen past Mach 1 so mass flow times exit velocity produces high reaction thrust.",
                parent: "chassis",
                position: VisualizeVec3(x: -1.15, y: -0.14, z: 0.58),
                radius: 0.21,
                length: 1.45,
                tone: .teal,
                finish: .emissive,
                visibleInVariants: ["thruster"]
            ),
            VisualizePartSpec(
                id: "thrusterRR",
                kind: .jetPlume,
                label: "Rear-Right De Laval Nozzle",
                detail: "Rear-right supersonic exhaust plume combining with the other three nozzles for up to 26 kN peak lift.",
                parent: "chassis",
                position: VisualizeVec3(x: -1.15, y: -0.14, z: -0.58),
                radius: 0.21,
                length: 1.45,
                tone: .teal,
                finish: .emissive,
                visibleInVariants: ["thruster"]
            ),
        ]

        let rig = VisualizeRigSpec(
            sim: [
                VisualizeSimEquation(name: "isThruster", expr: "variant == 'thruster'"),
                VisualizeSimEquation(name: "thrustKN", expr: "26.0 * (valve / 100)"),
                VisualizeSimEquation(name: "sealFactor", expr: "clamp(1.08 - gap * 0.02, 0.35, 1.0)"),
                VisualizeSimEquation(name: "suctionKN", expr: "23.5 * (fan / 100) * sealFactor"),
                VisualizeSimEquation(name: "activeForce", expr: "if(isThruster, thrustKN, suctionKN)"),
                VisualizeSimEquation(name: "netMargin", expr: "activeForce - 17.65"),
                VisualizeSimEquation(name: "hoverMeters", expr: "if(isThruster, clamp(max(0, netMargin) * 0.145, 0, 1.35), 0.0)"),
                VisualizeSimEquation(name: "bob", expr: "if(isThruster && hoverMeters > 0.02, sin(t * 2.8) * 0.045, 0)"),
                VisualizeSimEquation(name: "plumePower", expr: "if(isThruster, clamp(valve / 100, 0, 1), 0)"),
                VisualizeSimEquation(name: "suctionPower", expr: "if(isThruster, 0.15, clamp((fan / 100) * sealFactor, 0, 1))"),
            ],
            bindings: [
                VisualizeBindingSpec(target: "chassis", property: .posY, expr: "0.44 + hoverMeters + bob"),
                VisualizeBindingSpec(target: "chassis", property: .rotZ, expr: "if(isThruster && hoverMeters > 0.02, sin(t * 1.9) * 0.028, 0)"),
                VisualizeBindingSpec(target: "suctionFan", property: .spinY, expr: "4.0 + fan * 0.24"),
                VisualizeBindingSpec(target: "suctionPlenum", property: .intensity, expr: "suctionPower"),
                VisualizeBindingSpec(target: "thrusterFL", property: .intensity, expr: "plumePower"),
                VisualizeBindingSpec(target: "thrusterFR", property: .intensity, expr: "plumePower"),
                VisualizeBindingSpec(target: "thrusterRL", property: .intensity, expr: "plumePower"),
                VisualizeBindingSpec(target: "thrusterRR", property: .intensity, expr: "plumePower"),
                VisualizeBindingSpec(target: "wheelFL", property: .spinZ, expr: "if(hoverMeters > 0.05, 0.4, 3.2)"),
                VisualizeBindingSpec(target: "wheelFR", property: .spinZ, expr: "if(hoverMeters > 0.05, -0.4, -3.2)"),
                VisualizeBindingSpec(target: "wheelRL", property: .spinZ, expr: "if(hoverMeters > 0.05, 0.4, 3.2)"),
                VisualizeBindingSpec(target: "wheelRR", property: .spinZ, expr: "if(hoverMeters > 0.05, -0.4, -3.2)"),
            ]
        )

        let steps: [VisualizeStepSpec] = [
            VisualizeStepSpec(
                id: "s1",
                label: "01 Weight vs Thrust",
                narration: "A 1,800 kilogram Roadster weighs 17.65 kilonewtons. To lift cleanly off the ground without wings, downward momentum must exceed that weight.",
                duration: 6.5,
                camera: VisualizeCameraPose(position: VisualizeVec3(x: 6.9, y: 3.0, z: 7.4), target: VisualizeVec3(x: 0, y: 1.0, z: 0), fov: 26),
                focus: ["body", "chassis", "thrusterFL", "thrusterFR", "thrusterRL", "thrusterRR"],
                accent: ["thrusterRL", "thrusterRR"],
                callouts: [
                    VisualizeCalloutSpec(target: "body", label: "1,800 kg (17.65 kN)", accent: .orange),
                    VisualizeCalloutSpec(target: "thrusterRL", label: "Up to 26 kN Total Lift", accent: .teal),
                ],
                variant: "thruster",
                controlOverrides: ["valve": 85]
            ),
            VisualizeStepSpec(
                id: "s2",
                label: "02 COPV Pressure Tanks",
                narration: "Twin carbon-overwrapped pressure vessels behind the seats store nitrogen at 10,000 psi, feeding a titanium manifold to nozzles hidden in the underbody.",
                duration: 6.8,
                camera: VisualizeCameraPose(position: VisualizeVec3(x: -3.2, y: 3.4, z: 5.4), target: VisualizeVec3(x: -0.35, y: 1.15, z: 0), fov: 24),
                focus: ["copvLeft", "copvRight", "manifold"],
                accent: ["copvLeft", "copvRight", "manifold"],
                callouts: [
                    VisualizeCalloutSpec(target: "copvLeft", label: "10,000 psi N2 COPV", accent: .cobalt),
                    VisualizeCalloutSpec(target: "manifold", label: "High-Pressure Feed", accent: .cobalt),
                ],
                variant: "thruster",
                controlOverrides: ["valve": 75]
            ),
            VisualizeStepSpec(
                id: "s3",
                label: "03 Cold-Gas Hover",
                narration: "When the valves open past 68 percent, supersonic cold-gas nitrogen plumes push past 17.65 kilonewtons and lift the car into a brief controlled hover.",
                duration: 7.0,
                camera: VisualizeCameraPose(position: VisualizeVec3(x: 5.6, y: 1.85, z: 6.6), target: VisualizeVec3(x: 0, y: 0.95, z: 0), fov: 26),
                focus: ["chassis", "thrusterFL", "thrusterFR", "thrusterRL", "thrusterRR"],
                accent: ["thrusterFL", "thrusterRL"],
                callouts: [
                    VisualizeCalloutSpec(target: "thrusterFL", label: "Supersonic De Laval Jet", accent: .teal),
                    VisualizeCalloutSpec(target: "chassis", label: "Net Positive Margin", accent: .orange),
                ],
                variant: "thruster",
                controlOverrides: ["valve": 95]
            ),
            VisualizeStepSpec(
                id: "s4",
                label: "04 Ceiling Suction Mode",
                narration: "Switch to Inverted Suction to compare an alternative: a sealed underbody fan evacuates air beneath the skirt, creating up to 23.5 kilonewtons of atmospheric clamping force.",
                duration: 7.2,
                camera: VisualizeCameraPose(position: VisualizeVec3(x: 5.8, y: 1.6, z: 6.2), target: VisualizeVec3(x: 0, y: 0.45, z: 0), fov: 26),
                focus: ["suctionFan", "suctionPlenum", "chassis"],
                accent: ["suctionFan", "suctionPlenum"],
                callouts: [
                    VisualizeCalloutSpec(target: "suctionFan", label: "Underbody Evacuation Fan", accent: .cobalt),
                    VisualizeCalloutSpec(target: "suctionPlenum", label: "Low-Pressure Plenum", accent: .cobalt),
                ],
                variant: "suction",
                controlOverrides: ["fan": 90, "gap": 8]
            ),
            VisualizeStepSpec(
                id: "s5",
                label: "05 Tune the Tradeoff",
                narration: "Drag the Thruster Valve, Suction Fan, and Skirt Gap controls to see the exact lift threshold and how quickly a wider skirt gap bleeds away suction.",
                duration: 6.5,
                camera: VisualizeCameraPose(position: VisualizeVec3(x: 6.6, y: 3.2, z: 7.1), target: VisualizeVec3(x: 0, y: 0.85, z: 0), fov: 26),
                focus: ["body", "copvLeft", "suctionFan", "thrusterRL", "suctionPlenum"],
                accent: ["body"],
                callouts: [
                    VisualizeCalloutSpec(target: "body", label: "Drag Sliders & Orbit 3D", accent: .orange),
                ]
            ),
        ]

        return VisualizeScene(header: header, parts: parts, rig: rig, steps: steps)
    }

    // MARK: - Flagship 2: High-Bypass Turbofan Jet Engine (Engine A)

    public static func highBypassTurbofan() -> VisualizeScene {
        let header = VisualizeHeader(
            engine: .engineA,
            title: "High-Bypass Turbofan",
            subtitle: "80 percent cold bypass thrust around a compact high-pressure core",
            theme: .light,
            camera: VisualizeCameraPose(
                position: VisualizeVec3(x: 5.8, y: 2.6, z: 6.8),
                target: VisualizeVec3(x: 0, y: 0.5, z: 0),
                fov: 26
            ),
            variants: [
                VisualizeVariant(id: "airliner", label: "Airliner 8:1 Bypass", shortLabel: "8:1 Airliner"),
                VisualizeVariant(id: "fighter", label: "Fighter 1:1 Low-Bypass", shortLabel: "1:1 Fighter"),
            ],
            defaultVariant: "airliner",
            controls: [
                VisualizeControl(id: "throttle", label: "Throttle", unit: "%", min: 15, max: 100, step: 5, defaultValue: 80, decimals: 0),
                VisualizeControl(id: "bypass", label: "Bypass Ratio", unit: ":1", min: 1, max: 10, step: 1, defaultValue: 8, decimals: 0),
            ],
            telemetry: [
                VisualizeTelemetrySpec(id: "thrust", label: "Total Thrust", expr: "thrustKN", unit: "kN", decimals: 1, accent: .orange),
                VisualizeTelemetrySpec(id: "rpm", label: "Fan Speed", expr: "fanRPM", unit: "RPM", decimals: 0, accent: .cobalt),
                VisualizeTelemetrySpec(id: "tit", label: "Core Temp", expr: "coreTemp", unit: "C", decimals: 0, accent: .ember),
            ]
        )

        let parts: [VisualizePartSpec] = [
            VisualizePartSpec(id: "stand", kind: .baseMount, label: "Test Cell Mount", detail: "Thrust-measuring dyno cradle reacting the full axial force from the nacelle pylon.", position: VisualizeVec3(x: 0, y: -1.15, z: 0), size: VisualizeVec3(x: 6.4, y: 0.14, z: 3.4), tone: .clayMid, finish: .panelSeams),
            VisualizePartSpec(id: "nacelle", kind: .cutawayCylinder, label: "Cutaway Nacelle", detail: "Acoustic-lined composite bypass duct shaping intake flow and directing cold fan air rearward.", position: VisualizeVec3(x: 0, y: 0.5, z: 0), rotation: VisualizeVec3(x: 0, y: 0, z: .pi * 0.5), radius: 1.32, innerRadius: 1.22, length: 4.2, cutAngleDeg: 118, tone: .clayLight, finish: .panelSeams),
            VisualizePartSpec(id: "coreCasing", kind: .cutawayCylinder, label: "High-Pressure Core Casing", detail: "Nickel-alloy containment case holding 30+ bar compressed air and 1,300+ C combustion gases.", position: VisualizeVec3(x: 0.15, y: 0.5, z: 0), rotation: VisualizeVec3(x: 0, y: 0, z: .pi * 0.5), radius: 0.64, innerRadius: 0.58, length: 3.2, cutAngleDeg: 115, tone: .clayDark, finish: .brushed),
            VisualizePartSpec(id: "shaft", kind: .shaft, label: "Coaxial Drive Shaft", detail: "Concentric steel torque shaft transmitting power forward from the hot rear turbine to the compressor and front fan.", position: VisualizeVec3(x: 0, y: 0.5, z: 0), rotation: VisualizeVec3(x: 0, y: 0, z: .pi * 0.5), radius: 0.11, length: 4.1, tone: .graphite, finish: .brushed),
            VisualizePartSpec(id: "fan", kind: .bladeRing, label: "Titanium Front Fan", detail: "Wide-chord swept titanium fan accelerating a massive column of cold bypass air for ~80% of total airliner thrust.", position: VisualizeVec3(x: -1.65, y: 0.5, z: 0), rotation: VisualizeVec3(x: 0, y: 0, z: .pi * 0.5), radius: 1.18, innerRadius: 0.28, length: 0.26, count: 18, pitch: 0.45, tone: .clayMid, finish: .brushed, accent: .cobalt),
            VisualizePartSpec(id: "compressor", kind: .bladeRing, label: "Axial Compressor", detail: "Multi-stage high-speed rotor squeezing core air past 30:1 pressure ratio to maximize Brayton cycle efficiency.", position: VisualizeVec3(x: -0.55, y: 0.5, z: 0), rotation: VisualizeVec3(x: 0, y: 0, z: .pi * 0.5), radius: 0.55, innerRadius: 0.18, length: 0.22, count: 16, pitch: 0.35, tone: .clayDark, finish: .brushed),
            VisualizePartSpec(id: "combustor", kind: .combustorRing, label: "Annular Combustor", detail: "Continuous-burn flame ring mixing atomized Jet-A fuel with high-pressure air at constant pressure.", position: VisualizeVec3(x: 0.35, y: 0.5, z: 0), rotation: VisualizeVec3(x: 0, y: 0, z: .pi * 0.5), radius: 0.48, innerRadius: 0.22, length: 0.55, count: 12, tone: .ember, finish: .emissive),
            VisualizePartSpec(id: "turbine", kind: .bladeRing, label: "High-Pressure Turbine", detail: "Single-crystal air-cooled blades extracting work from expanding exhaust gas to spin the compressor and fan.", position: VisualizeVec3(x: 1.15, y: 0.5, z: 0), rotation: VisualizeVec3(x: 0, y: 0, z: .pi * 0.5), radius: 0.56, innerRadius: 0.18, length: 0.22, count: 14, pitch: -0.4, tone: .gold, finish: .castBronze),
            VisualizePartSpec(id: "bypassAir", kind: .airVolume, label: "Cold Bypass Duct Flow", detail: "High-mass, moderate-velocity cold air stream giving high propulsive efficiency and quiet jet operation.", position: VisualizeVec3(x: -0.1, y: 0.5, z: 0), size: VisualizeVec3(x: 3.8, y: 2.1, z: 2.1), count: 8, tone: .cobalt, finish: .emissive, opacity: 0.44),
            VisualizePartSpec(id: "exhaust", kind: .jetPlume, label: "Core Exhaust Plume", detail: "Remaining hot core jet accelerated through the convergent nozzle for the remaining ~20% thrust.", position: VisualizeVec3(x: 2.25, y: 0.5, z: 0), rotation: VisualizeVec3(x: 0, y: 0, z: .pi * 0.5), radius: 0.48, length: 2.2, tone: .ember, finish: .emissive),
        ]

        let rig = VisualizeRigSpec(
            sim: [
                VisualizeSimEquation(name: "isFighter", expr: "variant == 'fighter'"),
                VisualizeSimEquation(name: "effBypass", expr: "if(isFighter, 1.0, bypass)"),
                VisualizeSimEquation(name: "pwr", expr: "throttle / 100"),
                VisualizeSimEquation(name: "thrustKN", expr: "(145 + effBypass * 18) * pwr"),
                VisualizeSimEquation(name: "fanRPM", expr: "900 + pwr * 2900"),
                VisualizeSimEquation(name: "coreTemp", expr: "620 + pwr * (isFighter ? 980 : 760)"),
            ],
            bindings: [
                VisualizeBindingSpec(target: "fan", property: .spinY, expr: "3.0 + pwr * 14.0"),
                VisualizeBindingSpec(target: "compressor", property: .spinY, expr: "5.5 + pwr * 22.0"),
                VisualizeBindingSpec(target: "turbine", property: .spinY, expr: "5.5 + pwr * 22.0"),
                VisualizeBindingSpec(target: "combustor", property: .intensity, expr: "0.25 + pwr * 0.75"),
                VisualizeBindingSpec(target: "bypassAir", property: .intensity, expr: "clamp(effBypass / 10 * pwr, 0.15, 1.0)"),
                VisualizeBindingSpec(target: "exhaust", property: .intensity, expr: "pwr * (isFighter ? 1.0 : 0.72)"),
            ]
        )

        let steps: [VisualizeStepSpec] = [
            VisualizeStepSpec(
                id: "s1", label: "01 Cold Bypass",
                narration: "A wide titanium front fan accelerates a huge mass of cold air around the core, delivering roughly 80 percent of an airliner's thrust quietly and efficiently.",
                duration: 6.5,
                camera: VisualizeCameraPose(position: VisualizeVec3(x: -5.4, y: 2.3, z: 5.8), target: VisualizeVec3(x: -0.9, y: 0.5, z: 0), fov: 26),
                focus: ["fan", "bypassAir", "nacelle"],
                accent: ["fan", "bypassAir"],
                callouts: [
                    VisualizeCalloutSpec(target: "fan", label: "Front Bypass Fan", accent: .cobalt),
                    VisualizeCalloutSpec(target: "bypassAir", label: "80% Cold Bypass Thrust", accent: .cobalt),
                ]
            ),
            VisualizeStepSpec(
                id: "s2", label: "02 Compression",
                narration: "Inside the core, closely spaced compressor blades squeeze incoming air to over 30 times ambient pressure before it enters the combustion chamber.",
                duration: 6.5,
                camera: VisualizeCameraPose(position: VisualizeVec3(x: -0.6, y: 2.1, z: 4.8), target: VisualizeVec3(x: -0.4, y: 0.5, z: 0), fov: 24),
                focus: ["compressor", "coreCasing", "shaft"],
                accent: ["compressor"],
                callouts: [VisualizeCalloutSpec(target: "compressor", label: "30:1 Axial Compression", accent: .orange)]
            ),
            VisualizeStepSpec(
                id: "s3", label: "03 Combustion",
                narration: "Atomized jet fuel burns continuously inside the annular combustor, rapidly expanding high-energy gas past 1,300 degrees Celsius.",
                duration: 6.5,
                camera: VisualizeCameraPose(position: VisualizeVec3(x: 1.1, y: 2.0, z: 4.6), target: VisualizeVec3(x: 0.45, y: 0.5, z: 0), fov: 24),
                focus: ["combustor", "coreCasing"],
                accent: ["combustor"],
                callouts: [VisualizeCalloutSpec(target: "combustor", label: "Annular Flame Ring", accent: .ember)]
            ),
            VisualizeStepSpec(
                id: "s4", label: "04 Turbine Loop",
                narration: "Hot exhaust spins the rear turbine, which drives the coaxial shaft back to the front fan and compressor before exiting through the exhaust nozzle.",
                duration: 6.8,
                camera: VisualizeCameraPose(position: VisualizeVec3(x: 5.6, y: 2.4, z: 6.2), target: VisualizeVec3(x: 0.8, y: 0.5, z: 0), fov: 26),
                focus: ["turbine", "shaft", "exhaust", "fan"],
                accent: ["turbine", "exhaust"],
                callouts: [
                    VisualizeCalloutSpec(target: "turbine", label: "Drives Coaxial Shaft", accent: .gold),
                    VisualizeCalloutSpec(target: "exhaust", label: "Core Jet Plume", accent: .ember),
                ]
            ),
        ]

        return VisualizeScene(header: header, parts: parts, rig: rig, steps: steps)
    }

    // MARK: - Flagship 3: LRU Cache O(1) Lookup & Promotion (Engine C)

    public static func lruCache() -> VisualizeScene {
        let header = VisualizeHeader(
            engine: .engineC,
            title: "LRU Cache in O(1)",
            subtitle: "Hash map switchboard wired directly to a doubly linked recency track",
            theme: .light,
            variants: [
                VisualizeVariant(id: "hit", label: "Cache Hit + Promote", shortLabel: "Hit"),
                VisualizeVariant(id: "evict", label: "Cache Miss + Evict", shortLabel: "Evict"),
            ],
            defaultVariant: "hit",
            controls: [
                VisualizeControl(id: "rate", label: "Traffic Rate", unit: "op/s", min: 1, max: 10, step: 1, defaultValue: 5, decimals: 0),
            ],
            telemetry: [
                VisualizeTelemetrySpec(id: "lookup", label: "Lookup Time", expr: "1", unit: "O(1)", decimals: 0, accent: .teal),
                VisualizeTelemetrySpec(id: "hitRate", label: "Hit Ratio", expr: "hitRatio", unit: "%", decimals: 0, accent: .orange),
                VisualizeTelemetrySpec(id: "slots", label: "Used Slots", expr: "4", unit: "/ 4", decimals: 0, accent: .cobalt),
            ]
        )

        let elements: [VisualizeElementSpec] = [
            VisualizeElementSpec(
                id: "request",
                kind: .stageNode,
                label: "Incoming Lookup",
                subtitle: "get('C')",
                detail: "Client cache operation; every get or put hashes the key once to find or insert its linked-list node in O(1).",
                x: 68, y: 120, width: 190, height: 108,
                tone: .clayLight, accent: .cobalt, badge: "READ"
            ),
            VisualizeElementSpec(
                id: "hashmap",
                kind: .strip,
                label: "Hash Map Switchboard",
                subtitle: "Key -> Node Pointer",
                detail: "Open-addressed or bucketed dictionary storing raw pointers to recency nodes so lookups skip scanning the list.",
                x: 330, y: 120, width: 590, height: 108,
                items: ["A -> #0", "B -> #1", "C -> #2", "D -> #3"],
                activeIndex: 2,
                tone: .clayLight, accent: .orange
            ),
            VisualizeElementSpec(
                id: "reqPipe",
                kind: .flowPipe,
                label: "Key Hash",
                from: "request", to: "hashmap",
                rate: 1.6,
                tone: .cobalt, accent: .cobalt
            ),
            VisualizeElementSpec(
                id: "ptrArc",
                kind: .arcLink,
                label: "Direct O(1) Pointer",
                from: "hashmap:2", to: "recency:2",
                laneOffset: 54,
                rate: 1.8,
                tone: .orange, accent: .orange
            ),
            VisualizeElementSpec(
                id: "recency",
                kind: .track,
                label: "Doubly Linked Recency Track (MRU -> LRU)",
                subtitle: "Head = Most Recent  |  Tail = Evict Next",
                detail: "Each node holds prev and next pointers, allowing instant O(1) unlink from any middle position and O(1) eviction at the tail.",
                x: 110, y: 330, width: 780, height: 124,
                items: ["A", "B", "C", "D"],
                activeIndex: 2,
                promotedIndex: nil,
                evictedLabel: nil,
                tone: .clayMid, accent: .orange,
                headLabel: "HEAD", tailLabel: "TAIL"
            ),
        ]

        let rig = VisualizeRigSpec(
            sim: [
                VisualizeSimEquation(name: "isEvict", expr: "variant == 'evict'"),
                VisualizeSimEquation(name: "hitRatio", expr: "if(isEvict, 68, clamp(94 - rate * 2, 70, 96))"),
            ],
            bindings: [
                VisualizeBindingSpec(target: "reqPipe", property: .rate, expr: "0.7 + rate * 0.25"),
                VisualizeBindingSpec(target: "ptrArc", property: .rate, expr: "0.8 + rate * 0.22"),
            ]
        )

        let steps: [VisualizeStepSpec] = [
            VisualizeStepSpec(
                id: "s1", label: "01 Hash Lookup",
                narration: "A lookup hashes key C in constant time and presses its switchboard slot, jumping straight to its node without scanning the list.",
                duration: 6.0,
                focus: ["request", "reqPipe", "hashmap", "ptrArc"],
                accent: ["hashmap", "ptrArc"],
                callouts: [VisualizeCalloutSpec(target: "hashmap", label: "O(1) Key-to-Node Jump", accent: .orange)],
                variant: "hit",
                elementOverrides: [
                    "request": VisualizeElementOverride(badge: "get('C')", accent: .cobalt),
                    "hashmap": VisualizeElementOverride(activeIndex: 2),
                    "ptrArc": VisualizeElementOverride(from: "hashmap:2", to: "recency:2", accent: .orange),
                    "recency": VisualizeElementOverride(items: ["A", "B", "C", "D"], activeIndex: 2, promotedIndex: nil, evictedLabel: nil),
                ]
            ),
            VisualizeStepSpec(
                id: "s2", label: "02 Lift-Arc Promote",
                narration: "Because C was just used, the doubly linked list splices C out of the middle and lifts it cleanly to the head slot while A and B shift right.",
                duration: 6.2,
                focus: ["recency", "ptrArc"],
                accent: ["recency"],
                callouts: [VisualizeCalloutSpec(target: "recency", label: "Unlink & Move to MRU Head", accent: .orange)],
                variant: "hit",
                elementOverrides: [
                    "request": VisualizeElementOverride(badge: "HIT", accent: .teal),
                    "hashmap": VisualizeElementOverride(items: ["C -> #0", "A -> #1", "B -> #2", "D -> #3"], activeIndex: 0),
                    "ptrArc": VisualizeElementOverride(from: "hashmap:0", to: "recency:0", accent: .teal),
                    "recency": VisualizeElementOverride(items: ["C", "A", "B", "D"], activeIndex: 0, promotedIndex: 0, evictedLabel: nil),
                ]
            ),
            VisualizeStepSpec(
                id: "s3", label: "03 Cache Miss & Evict",
                narration: "When new key E arrives at full capacity, the tail slot D is the least recently used entry, so it drops off the chamfered edge to make room at the head.",
                duration: 6.5,
                focus: ["request", "hashmap", "recency"],
                accent: ["recency"],
                callouts: [VisualizeCalloutSpec(target: "recency", label: "Tail D Evicted in O(1)", accent: .ember)],
                variant: "evict",
                elementOverrides: [
                    "request": VisualizeElementOverride(badge: "put('E')", accent: .ember),
                    "hashmap": VisualizeElementOverride(items: ["E -> #0", "C -> #1", "A -> #2", "B -> #3"], activeIndex: 0),
                    "ptrArc": VisualizeElementOverride(from: "hashmap:0", to: "recency:0", accent: .ember),
                    "recency": VisualizeElementOverride(items: ["E", "C", "A", "B"], activeIndex: 0, promotedIndex: 0, evictedLabel: "D"),
                ]
            ),
            VisualizeStepSpec(
                id: "s4", label: "04 Constant-Time Invariant",
                narration: "Combining direct hash map pointers with head-insert and tail-evict keeps every read, promotion, and eviction strictly O(1) regardless of cache size.",
                duration: 6.0,
                focus: ["hashmap", "ptrArc", "recency"],
                accent: ["hashmap", "recency"],
                callouts: [VisualizeCalloutSpec(target: "hashmap", label: "Zero Linear Scans", accent: .teal)],
                elementOverrides: [
                    "request": VisualizeElementOverride(badge: "O(1)", accent: .teal),
                    "hashmap": VisualizeElementOverride(items: ["E -> #0", "C -> #1", "A -> #2", "B -> #3"], activeIndex: 0),
                    "ptrArc": VisualizeElementOverride(from: "hashmap:0", to: "recency:0", accent: .teal),
                    "recency": VisualizeElementOverride(items: ["E", "C", "A", "B"], activeIndex: 0, promotedIndex: nil, evictedLabel: nil),
                ]
            ),
        ]

        return VisualizeScene(header: header, elements: elements, rig: rig, steps: steps)
    }

    // MARK: - Generic Fallbacks (Offline / Error Safety)

    private static func genericMechanicalFallback(topic: String) -> VisualizeScene {
        let title = cleanTitle(topic, defaultTitle: "3D Physical System")
        let header = VisualizeHeader(
            engine: .engineA,
            title: title,
            subtitle: "Interactive 3D cutaway mechanism",
            theme: .light,
            camera: VisualizeCameraPose(position: VisualizeVec3(x: 6.2, y: 3.1, z: 6.8), target: VisualizeVec3(x: 0, y: 0.7, z: 0), fov: 26),
            controls: [
                VisualizeControl(id: "drive", label: "Drive Input", unit: "%", min: 0, max: 100, step: 5, defaultValue: 70, decimals: 0),
            ],
            telemetry: [
                VisualizeTelemetrySpec(id: "output", label: "Output Force", expr: "drive * 0.42", unit: "kN", decimals: 1, accent: .orange),
                VisualizeTelemetrySpec(id: "rpm", label: "Rotor Speed", expr: "300 + drive * 18", unit: "RPM", decimals: 0, accent: .cobalt),
            ]
        )
        let parts: [VisualizePartSpec] = [
            VisualizePartSpec(id: "base", kind: .baseMount, label: "Machined Base", position: VisualizeVec3(x: 0, y: -0.05, z: 0), size: VisualizeVec3(x: 5.8, y: 0.14, z: 3.2), tone: .clayMid, finish: .panelSeams),
            VisualizePartSpec(id: "casing", kind: .cutawayCylinder, label: "Cutaway Housing", position: VisualizeVec3(x: 0, y: 0.95, z: 0), rotation: VisualizeVec3(x: 0, y: 0, z: .pi * 0.5), radius: 0.95, innerRadius: 0.84, length: 3.2, cutAngleDeg: 115, tone: .clayLight, finish: .brushed),
            VisualizePartSpec(id: "shaft", kind: .shaft, label: "Main Shaft", position: VisualizeVec3(x: 0, y: 0.95, z: 0), rotation: VisualizeVec3(x: 0, y: 0, z: .pi * 0.5), radius: 0.12, length: 3.8, tone: .graphite, finish: .brushed),
            VisualizePartSpec(id: "rotor", kind: .bladeRing, label: "Drive Rotor", position: VisualizeVec3(x: -0.55, y: 0.95, z: 0), rotation: VisualizeVec3(x: 0, y: 0, z: .pi * 0.5), radius: 0.76, innerRadius: 0.2, length: 0.24, count: 12, pitch: 0.38, tone: .clayDark, finish: .brushed, accent: .orange),
            VisualizePartSpec(id: "flow", kind: .airVolume, label: "Active Flow", position: VisualizeVec3(x: 0.1, y: 0.95, z: 0), size: VisualizeVec3(x: 3.4, y: 1.5, z: 1.5), count: 6, tone: .cobalt, finish: .emissive, opacity: 0.42),
            VisualizePartSpec(id: "plume", kind: .jetPlume, label: "Output Plume", position: VisualizeVec3(x: 1.8, y: 0.95, z: 0), rotation: VisualizeVec3(x: 0, y: 0, z: .pi * 0.5), radius: 0.42, length: 1.6, tone: .teal, finish: .emissive),
        ]
        let rig = VisualizeRigSpec(
            sim: [VisualizeSimEquation(name: "p", expr: "drive / 100")],
            bindings: [
                VisualizeBindingSpec(target: "rotor", property: .spinY, expr: "2.0 + p * 16.0"),
                VisualizeBindingSpec(target: "flow", property: .intensity, expr: "0.2 + p * 0.8"),
                VisualizeBindingSpec(target: "plume", property: .intensity, expr: "p"),
            ]
        )
        let steps: [VisualizeStepSpec] = [
            VisualizeStepSpec(
                id: "s1", label: "01 Core Assembly",
                narration: "This cutaway model highlights the housing, main shaft, rotor, and active energy transfer for \(title).",
                duration: 6.5,
                focus: ["casing", "rotor", "flow", "plume"],
                accent: ["rotor", "plume"],
                callouts: [VisualizeCalloutSpec(target: "rotor", label: "Active Energy Transfer", accent: .orange)]
            ),
        ]
        return VisualizeScene(header: header, parts: parts, rig: rig, steps: steps)
    }

    private static func genericConceptualFallback(topic: String) -> VisualizeScene {
        let title = cleanTitle(topic, defaultTitle: "Interactive System Model")
        let header = VisualizeHeader(
            engine: .engineC,
            title: title,
            subtitle: "Step-by-step system signal flow",
            theme: .light,
            controls: [
                VisualizeControl(id: "rate", label: "Throughput", unit: "x", min: 1, max: 10, step: 1, defaultValue: 5, decimals: 0),
            ],
            telemetry: [
                VisualizeTelemetrySpec(id: "flow", label: "Flow Rate", expr: "rate * 12", unit: "op/s", decimals: 0, accent: .orange),
            ]
        )
        let elements: [VisualizeElementSpec] = [
            VisualizeElementSpec(id: "input", kind: .stageNode, label: "Input Signal", subtitle: "Trigger", x: 70, y: 200, width: 210, height: 112, tone: .clayLight, accent: .cobalt, badge: "IN"),
            VisualizeElementSpec(id: "core", kind: .strip, label: "Processing Stages", subtitle: "State Transform", x: 350, y: 200, width: 320, height: 112, items: ["Parse", "Route", "Apply"], activeIndex: 1, tone: .clayLight, accent: .orange),
            VisualizeElementSpec(id: "output", kind: .stageNode, label: "Verified Output", subtitle: "Result", x: 740, y: 200, width: 200, height: 112, tone: .clayLight, accent: .teal, badge: "OUT"),
            VisualizeElementSpec(id: "p1", kind: .flowPipe, label: "Ingress", from: "input", to: "core", rate: 1.5, tone: .cobalt, accent: .cobalt),
            VisualizeElementSpec(id: "p2", kind: .flowPipe, label: "Egress", from: "core", to: "output", rate: 1.5, tone: .teal, accent: .teal),
        ]
        let rig = VisualizeRigSpec(
            bindings: [
                VisualizeBindingSpec(target: "p1", property: .rate, expr: "0.5 + rate * 0.25"),
                VisualizeBindingSpec(target: "p2", property: .rate, expr: "0.5 + rate * 0.25"),
            ]
        )
        let steps: [VisualizeStepSpec] = [
            VisualizeStepSpec(
                id: "s1", label: "01 Signal Flow",
                narration: "Inputs move through each processing stage into the verified output for \(title).",
                duration: 6.0,
                focus: ["input", "p1", "core", "p2", "output"],
                accent: ["core"],
                callouts: [VisualizeCalloutSpec(target: "core", label: "Active Transform Stage", accent: .orange)]
            ),
        ]
        return VisualizeScene(header: header, elements: elements, rig: rig, steps: steps)
    }

    private static func cleanTitle(_ prompt: String, defaultTitle: String) -> String {
        let stripped = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !stripped.isEmpty else { return defaultTitle }
        let clipped = stripped.count > 44 ? String(stripped.prefix(44)).trimmingCharacters(in: .whitespacesAndNewlines) : stripped
        return clipped.prefix(1).uppercased() + clipped.dropFirst()
    }
}
