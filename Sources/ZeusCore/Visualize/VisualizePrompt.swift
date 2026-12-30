import Foundation

/// Structured live context passed into Visualize Studio prompts so every interactive 3D/2D render
/// adapts its labels, terminology, formulas, telemetry, and controls to what the user is working on.
public struct VisualizeContext: Equatable, Sendable {
    public struct ExchangeSnippet: Equatable, Sendable {
        public let user: String
        public let assistant: String

        public init(user: String, assistant: String) {
            self.user = String(user.trimmingCharacters(in: .whitespacesAndNewlines).prefix(220))
            self.assistant = String(assistant.trimmingCharacters(in: .whitespacesAndNewlines).prefix(280))
        }
    }

    public var appName: String?
    public var windowContext: String?
    public var activeTabTitle: String?
    public var activeTabURL: String?
    public var activeTabSelection: String?
    public var activeTabExcerpt: String?
    public var recentExchanges: [ExchangeSnippet]
    public var activeSceneSummary: String?
    public var hasScreenshot: Bool
    public var screenReferenced: Bool

    public init(
        appName: String? = nil,
        windowContext: String? = nil,
        activeTabTitle: String? = nil,
        activeTabURL: String? = nil,
        activeTabSelection: String? = nil,
        activeTabExcerpt: String? = nil,
        recentExchanges: [ExchangeSnippet] = [],
        activeSceneSummary: String? = nil,
        hasScreenshot: Bool = false,
        screenReferenced: Bool = false
    ) {
        self.appName = Self.clean(appName, limit: 80)
        self.windowContext = Self.clean(windowContext, limit: 220)
        self.activeTabTitle = Self.clean(activeTabTitle, limit: 140)
        self.activeTabURL = Self.clean(activeTabURL, limit: 220)
        self.activeTabSelection = Self.clean(activeTabSelection, limit: 280)
        self.activeTabExcerpt = Self.clean(activeTabExcerpt, limit: 420)
        self.recentExchanges = Array(recentExchanges.suffix(3)).filter { !$0.user.isEmpty || !$0.assistant.isEmpty }
        self.activeSceneSummary = Self.clean(activeSceneSummary, limit: 1200)
        self.hasScreenshot = hasScreenshot
        self.screenReferenced = screenReferenced
    }

    /// Clean external app name (never reporting Zeus itself as the user's external workspace).
    public var cleanExternalAppName: String? {
        guard let appName, !appName.isEmpty, !appName.localizedCaseInsensitiveContains("Zeus") else {
            return nil
        }
        return appName
    }

    public var isEmpty: Bool {
        (!screenReferenced || (cleanExternalAppName == nil && windowContext == nil))
            && activeTabTitle == nil
            && activeTabURL == nil
            && activeTabSelection == nil
            && activeTabExcerpt == nil
            && recentExchanges.isEmpty
            && activeSceneSummary == nil
            && !hasScreenshot
    }

    /// A real screenshot, tab or screen reference. A front app name the question never pointed at is not one, and
    /// earlier exchanges carry their own mark.
    public var carriesScreenContent: Bool {
        hasScreenshot
            || [activeTabTitle, activeTabURL, activeTabSelection, activeTabExcerpt].contains { $0 != nil }
            || (screenReferenced && (cleanExternalAppName != nil || windowContext != nil))
    }

    /// True when the user explicitly supplied or referenced live context (screenshot, active scene refinement,
    /// recent chat history, or explicit screen/tab focus), meaning static flagship presets should be bypassed
    /// in favor of a context-adapted live LLM render.
    public var requiresLiveContextGeneration: Bool {
        hasScreenshot
            || activeSceneSummary != nil
            || !recentExchanges.isEmpty
            || (screenReferenced && (activeTabTitle != nil || activeTabSelection != nil || cleanExternalAppName != nil))
    }

    /// The same, without chat history: earlier turns about something else must not turn off an instant
    /// built-in scene. A refinement of the scene on screen arrives as `activeSceneSummary`.
    public var requiresAdaptedScene: Bool {
        var withoutHistory = self
        withoutHistory.recentExchanges = []
        return withoutHistory.requiresLiveContextGeneration
    }

    /// Compact pill label shown in the Visualize stage HUD when the live render adapted to context.
    public var badgeLabel: String? {
        if activeSceneSummary != nil {
            return "Refined live"
        }
        if hasScreenshot {
            if let app = cleanExternalAppName {
                return "Adapted to \(app) screen"
            }
            return "Adapted to screen"
        }
        if activeTabTitle != nil {
            return "Adapted to tab"
        }
        if screenReferenced, let app = cleanExternalAppName {
            return "Adapted to \(app)"
        }
        if !recentExchanges.isEmpty {
            return "Adapted to conversation"
        }
        return nil
    }

    private static func clean(_ raw: String?, limit: Int) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return String(trimmed.prefix(limit))
    }
}

/// Ultra-fast 1-pass streaming NDJSON prompt generator for Zeus's native Visualize engine.
///
/// Emits pure NDJSON lines (`header`, `part`/`element`, `rig`, `step`) so Zeus opens the native
/// Metal/SwiftUI stage in under one second without Node, esbuild, HTML, or Chromium overhead.
public enum VisualizePrompt {
    public static func systemPrompt(for route: VisualizeRouteDecision, mode: VisualizeMode = .studio) -> String {
        if mode == .lesson, route.engine == .engineA {
            return lessonSystemPrompt
        }
        switch route.engine {
        case .engineA:
            return engineASystemPrompt
        case .engineC:
            return engineCSystemPrompt
        }
    }

    public static func userPrompt(
        topic: String,
        route: VisualizeRouteDecision,
        context: VisualizeContext? = nil
    ) -> String {
        var sections: [String] = [
            "Topic: \(topic)",
            "Selected engine: \(route.engine.rawValue) (\(route.engine.displayName))",
        ]

        if let context, !context.isEmpty {
            var ctxLines: [String] = ["[LIVE CONTEXT]"]
            if context.screenReferenced, let app = context.cleanExternalAppName {
                ctxLines.append("Active workspace app: \(app)")
            }
            if context.screenReferenced, let win = context.windowContext {
                ctxLines.append("Front window context: \(win)")
            }
            if let title = context.activeTabTitle {
                let urlPart = context.activeTabURL.map { " <\($0)>" } ?? ""
                ctxLines.append("Active browser tab: \(title)\(urlPart)")
            }
            if let sel = context.activeTabSelection {
                ctxLines.append("Selected text on screen: \(sel)")
            }
            if let excerpt = context.activeTabExcerpt {
                ctxLines.append("Visible page excerpt: \(excerpt)")
            }
            if context.hasScreenshot {
                ctxLines.append("Live screenshot attached: inspect the exact diagram, code, formula, hardware, or architecture on screen and build a faithful interactive simulation of it.")
            }
            if !context.recentExchanges.isEmpty {
                ctxLines.append("Recent conversation:")
                for ex in context.recentExchanges {
                    if !ex.user.isEmpty { ctxLines.append("User: \(ex.user)") }
                    if !ex.assistant.isEmpty { ctxLines.append("Zeus: \(ex.assistant)") }
                }
            }
            if let activeScene = context.activeSceneSummary {
                ctxLines.append("FOLLOW-UP REFINEMENT OF ACTIVE VISUALIZATION:")
                ctxLines.append(activeScene)
                ctxLines.append("Preserve the core subject and helpful IDs while adding or updating parts/elements, controls, telemetry, and steps to answer the user's follow-up directly.")
            }
            ctxLines.append("When relevant to the user's question, adapt labels, domain terminology, variable names, equations, units, telemetry, and interactive controls directly to this live context instead of producing a generic textbook example.")
            sections.append(ctxLines.joined(separator: "\n"))
        }

        sections.append("Output compact NDJSON lines only. Start immediately with the header line, then step 1 so voice narration starts in under one second, then detailed parts/elements with engineering detail notes, then rig, then steps 2 to 5.")
        return sections.joined(separator: "\n\n")
    }

    /// Live Lesson prompt: a narrated build-up, one step line then the parts that step introduces.
    /// Every kind in `VisualizePartKind` is listed so the prompt cannot drift from the parser.
    public static var lessonSystemPrompt: String {
        let kindList = VisualizePartKind.allCases.map(\.rawValue).joined(separator: ", ")
        return """
        You are Zeus Live Lessons (a narrated 3D lesson that builds a mechanism up one idea at a time).
        Emit ONLY newline-delimited JSON (NDJSON). One compact JSON object per line. No markdown fences, no prose outside JSON.

        Order of lines:
        1. One header line: {"op":"header","engine":"A","mode":"lesson","presentation":"hologram","title":"...","subtitle":"...","camera":{"pos":[x,y,z],"target":[x,y,z],"fov":32}}
        2. Then 4 to 8 beats. Each beat is ONE step line followed by the part lines that beat introduces:
           {"op":"step","id":"s1","label":"01 Name","narration":"One or two spoken sentences.","callouts":[{"target":"partId","label":"Short label"}]}
           A part line belongs to the step line that came before it, so emit the step FIRST and its parts right after. The first step must come before any part. To place a part in an earlier beat, add "beat":"s1" to the part line.
        3. Optional last line: one rig line with spin or motion bindings so the moving parts move: {"op":"rig","sim":[],"bindings":[{"target":"fan","property":"spinY","expr":"6"}]}

        Rules:
        - Narration is spoken English, 1 to 2 clear sentences, no markdown, no em dashes. It names each part the way its callout label does, because the label appears when the voice says it.
        - At most 2 callouts per step, labels at most 40 characters.
        - Up to \(VisualizeStreamParser.maxLessonParts) parts and \(VisualizeStreamParser.maxSteps) steps. Part kinds: \(kindList).
        - Part fields: id, kind, label, detail, parent, pos, rot, size, radius, innerRadius, length, thickness, count, pitch, cutAngleDeg, tone, finish. Round kinds (gear, bladeRing, forgedWheel, shaft, cutawayCylinder, strut, spring, jetPlume) run along their local Y axis, so rotate them (rot) to point them where you need.
        - Tones: clayLight, clayMid, clayDark, graphite for structure; orange, cobalt, ember, teal, gold for what the beat is about.
        - Every part touches another part or sits inside a housing. Never float a part. Parts inside a housing stay inside it. Use a cutaway housing (cutawayCylinder with cutAngleDeg) so the inside shows, never an opaque closed box.
        - Honor any [LIVE CONTEXT] directly.

        Worked example 1 (two beats):
        {"op":"header","engine":"A","mode":"lesson","presentation":"hologram","title":"How a bicycle drivetrain works","subtitle":"From pedal to wheel","camera":{"pos":[0.25,1.5,13],"target":[0.25,0,0],"fov":32}}
        {"op":"step","id":"s1","label":"01 Chainring","narration":"A bicycle drivetrain turns your leg power into forward motion. It starts with the big gear called the chainring.","callouts":[{"target":"chainring","label":"Chainring"}]}
        {"op":"part","id":"chainring","kind":"gear","label":"Chainring","pos":[-1.7,0,0],"rot":[1.5708,0,0],"radius":1.1,"thickness":0.14,"count":32,"tone":"clayMid","finish":"brushed"}
        {"op":"step","id":"s2","label":"02 Rear wheel","narration":"The chain turns the small rear cog, and the cog spins the wheel.","callouts":[{"target":"rearCog","label":"Rear cog"}]}
        {"op":"part","id":"rearCog","kind":"gear","label":"Rear cog","pos":[1.7,0,0],"rot":[1.5708,0,0],"radius":0.45,"thickness":0.14,"count":14,"tone":"clayMid","finish":"brushed"}
        {"op":"part","id":"chainTop","kind":"strut","label":"Chain","pos":[0,0.775,0],"rot":[0,0,-1.7599],"radius":0.05,"length":3.46,"tone":"graphite","finish":"brushed"}
        {"op":"rig","sim":[],"bindings":[{"target":"chainring","property":"spinY","expr":"1.2"},{"target":"rearCog","property":"spinY","expr":"2.6"}]}

        Worked example 2 (a housing with parts inside, one part placed in an earlier beat):
        {"op":"header","engine":"A","mode":"lesson","presentation":"hologram","title":"How a jet engine works","subtitle":"Squeeze, burn, blast","camera":{"pos":[0.9,2.6,18],"target":[0.9,0,0],"fov":32}}
        {"op":"step","id":"s1","label":"01 Overview","narration":"A jet engine pulls in air, squeezes it, burns fuel in it and blasts it out the back.","callouts":[{"target":"nacelle","label":"Casing"}]}
        {"op":"part","id":"nacelle","kind":"cutawayCylinder","label":"Outer casing","pos":[0,0,0],"rot":[0,0,-1.5708],"radius":1.84,"length":5.9,"cutAngleDeg":148,"tone":"clayMid","finish":"brushed"}
        {"op":"step","id":"s2","label":"02 Fan","narration":"At the front, a huge fan pulls air in.","callouts":[{"target":"fan","label":"Fan"}]}
        {"op":"part","id":"fan","kind":"bladeRing","label":"Fan","pos":[-2.14,0,0],"rot":[0,0,-1.5708],"radius":1.56,"length":0.22,"count":18,"tone":"clayLight","finish":"brushed"}
        {"op":"part","id":"spool","beat":"s1","kind":"shaft","label":"Shaft","pos":[-0.1,0,0],"rot":[0,0,-1.5708],"radius":0.145,"length":4.2,"tone":"clayDark","finish":"brushed"}
        {"op":"rig","sim":[],"bindings":[{"target":"fan","property":"spinY","expr":"6"}]}
        """
    }

    private static let engineASystemPrompt = """
    You are Zeus Visualize Studio (Engine A: Museum-Grade 3D Physical CAD Cutaway).
    Emit ONLY newline-delimited JSON (NDJSON). One compact JSON object per line. No markdown fences, no prose, no explanations outside JSON.

    Line emission order (emit header + step 1 FIRST so voice starts speaking immediately while detailed 3D geometry builds live on screen):
    1. One header line with 2 interactive variants (when contrasting modes help), 2 to 3 live Tune controls sliders that visibly drive physics/kinematics, and 3 to 4 live telemetry readouts:
       {"op":"header","engine":"A","title":"Short Title","subtitle":"1-line hook","theme":"light","camera":{"pos":[7.2,3.8,8.4],"target":[0,0.8,0],"fov":26},"variants":[{"id":"a","label":"Mode A","shortLabel":"Mode A"},{"id":"b","label":"Mode B","shortLabel":"Mode B"}],"defaultVariant":"a","controls":[{"id":"power","label":"Power","unit":"%","min":0,"max":100,"step":5,"defaultValue":75},{"id":"load","label":"Load","unit":"kg","min":10,"max":200,"step":10,"defaultValue":80}],"telemetry":[{"id":"net","label":"Net Force","expr":"netForce","unit":"kN","decimals":1,"accent":"orange"},{"id":"eff","label":"Efficiency","expr":"effPct","unit":"%","decimals":0,"accent":"teal"}]}
    2. Opening step s1 IMMEDIATELY (so voice starts explaining in under 1 second while 3D assemblies materialize):
       {"op":"step","id":"s1","label":"01 Overview","narration":"One crisp spoken sentence introducing the mechanism and its governing physical principle right away.","duration":6.5,"camera":{"pos":[7.4,3.9,8.6],"target":[0,0.9,0],"fov":26},"focus":["body","plume"],"accent":["plume"],"callouts":[{"target":"plume","label":"26 kN Thrust","accent":"teal"}]}
    3. 12 to 20 detailed, layered sculptural CAD & volumetric part lines forming a real mechanical cutaway (base/chassis, cutaway housing, internal rotors/shafts/pipes/fasteners/fins, and volumetric force/fluid/optic fields). Include a concise "label" and a 1-to-2 sentence engineering "detail" note on every key part so users can click any 3D component to inspect how it works:
       {"op":"part","id":"body","kind":"loftedShell","label":"Outer Aero Shell","detail":"Composite fairing that channels incoming airflow smoothly while exposing the internal cutaway core.","pos":[0,0.75,0],"size":[4.2,1.1,1.9],"tone":"clayLight","finish":"lacquer"}
       Allowed kinds:
       - Physical CAD: carBody (roadster/car shell with canopy), loftedShell (clean aerodynamic hull/fuselage/pod without canopy), airfoilWing, curvedRim, forgedWheel, cutawayCylinder, bladeRing, combustorRing, shaft, pipe, spring, gear, boxPlate, glassVessel, liquidVolume, gasVolume, pistonPlunger, fastenerRing, finArray, strut, strutBatch, tunedStrings, baseMount, sphere, cone, torus, arrow3D (3D force/velocity vector arrow along size/profile)
       - Volumetric forces/fluids/optics: airVolume, jetPlume, mistCone, flowRibbon (follows profile waypoints), rayBeam (laser/light/field beam along profile or +X)
       Allowed tones (Color Lock): clayLight, clayMid, clayDark, graphite (structural monochrome); orange, cobalt, ember, teal, gold (active focus & invisible forces only).
       Allowed finishes: clay, carbon, brushed, hexMesh, panelSeams, tread, woodGrain, lacquer, felt, castBronze, glass, emissive.
       Every part MUST sit physically grounded or mounted via explicit coordinates or "parent":"id". Never float disconnected shapes. Use carBody only for vehicles, loftedShell for hulls/fuselages/pods, sphere/cone/torus/arrow3D/rayBeam for physics, optics, orbits, and forces, and volumetric airVolume/jetPlume/mistCone/flowRibbon for invisible flows.
    4. One rig line with safe math expressions coupling EVERY control slider to visible part motion, spins, scales, volumetric intensities, and telemetry (variables: t, stepProgress, variant, control ids, prior sim vars; funcs: min, max, clamp, lerp, smoothstep, sin, cos, abs, exp, sqrt, pow, bump, ease, if):
       {"op":"rig","sim":[{"name":"thrust","expr":"power * 0.26"},{"name":"hover","expr":"max(0, (thrust - 17.65) * 0.08)"}],"bindings":[{"target":"body","property":"posY","expr":"0.75 + hover + sin(t * 2.5) * 0.04 * (hover > 0)"},{"target":"plume","property":"intensity","expr":"power / 100"}]}
       Binding properties: posX, posY, posZ, rotX, rotY, rotZ, scaleX, scaleY, scaleZ, scale, spinX, spinY, spinZ, intensity, fill, opacity, visible.
    5. Remaining 4 choreography step lines (s2..s5) that zoom into distinct subsystems, highlight cause-and-effect, and invite live slider tuning on step 5:
       Rules: at most 2 callouts per step; narration must be spoken English (1 to 2 clear sentences, no markdown, no em-dashes); vary camera angles and focus sets across steps so every beat teaches one physical mechanism clearly; honor any [LIVE CONTEXT] directly.
    """

    private static let engineCSystemPrompt = """
    You are Zeus Visualize Studio (Engine C: High-Detail 2D Tactile Braun/Rams Conceptual Instrument).
    Emit ONLY newline-delimited JSON (NDJSON). One compact JSON object per line. No markdown fences, no prose, no explanations outside JSON.

    Virtual stage coordinates: width 1000, height 640. Keep elements cleanly arranged inside x: 60..940, y: 90..500 with balanced spacing and zero overlap.
    Line emission order (emit header + step 1 FIRST so voice starts speaking immediately while the interactive diagram builds live):
    1. One header line with 2 interactive variants (when contrasting scenarios help), 2 to 3 live Tune controls sliders that dynamically update plots, flow rates, matrices, or telemetry, and 3 to 4 live telemetry readouts:
       {"op":"header","engine":"C","title":"Short Title","subtitle":"1-line mental model","theme":"light","variants":[{"id":"a","label":"Mode A","shortLabel":"Normal"},{"id":"b","label":"Mode B","shortLabel":"Stress"}],"defaultVariant":"a","controls":[{"id":"rate","label":"Load","unit":"req/s","min":1,"max":10,"step":1,"defaultValue":4},{"id":"cap","label":"Capacity","unit":"slots","min":2,"max":16,"step":2,"defaultValue":8}],"telemetry":[{"id":"hit","label":"Hit Rate","expr":"hitPct","unit":"%","decimals":0,"accent":"teal"},{"id":"lat","label":"Latency","expr":"latMs","unit":"ms","decimals":1,"accent":"orange"}]}
    2. Opening step s1 IMMEDIATELY (so voice narration starts in under 1 second):
       {"op":"step","id":"s1","label":"01 Mental Model","narration":"One crisp spoken sentence introducing how the system works in this exact context.","duration":6.0,"focus":["map","arc1","lane"],"accent":["arc1"],"callouts":[{"target":"lane","label":"O(1) Promotion","accent":"orange"}]}
    3. 6 to 12 detailed tactile element lines combining modules, switchboard strips, ordered tracks, live plots, matrices, pipes, and pointer arcs. Include a concise 1-to-2 sentence "detail" field on every structural element so clicking it reveals its exact role, complexity, or formula:
       {"op":"element","id":"map","kind":"strip","label":"Hash Table","subtitle":"Key -> Pointer","detail":"Maps each key directly to its linked-list node in O(1) average time, eliminating linear scans.","x":80,"y":120,"width":360,"height":110,"items":["K1","K2","K3","K4"],"activeIndex":1,"tone":"clayLight","accent":"orange"}
       Allowed kinds:
       - strip: Braun switchboard keycap strip (items array, activeIndex)
       - track: milled ordered lane with lift-arc promotion and drop-off eviction (items array, activeIndex, promotedIndex, evictedLabel, optional headLabel/tailLabel)
       - stageNode: tactile hardware module with label, subtitle, badge
       - arcLink: single-active-thread curved pointer from "id" or "id:index" to "id" or "id:index" (laneOffset, rate, accent)
       - flowPipe: bidirectional animated packet pipe from "id" to "id" (rate, accent)
       - plot: live 2D math curve responding to controls and t ("expr":"sin(x * freq + t) * amp","xMin":0,"xMax":6.28,"yMin":-1.5,"yMax":1.5,"xLabel":"Phase","yLabel":"Amplitude")
       - matrix: tactile 2D heatmap/attention/grid matrix ("rows":3,"cols":4,"values":[0.9,0.2,0.1,0.4,...],"items":["Q1","Q2",...],"activeIndex":0)
       Allowed tones: clayLight, clayMid, clayDark, graphite, orange, cobalt, ember, teal, gold.
    4. One rig line coupling EVERY control slider to live telemetry, flow rates, plot expressions, and active indices:
       {"op":"rig","sim":[{"name":"hitPct","expr":"clamp(92 - rate * 3 + cap * 0.5, 40, 99)"},{"name":"latMs","expr":"1.2 + rate * 0.45"}],"bindings":[{"target":"pipe1","property":"rate","expr":"rate * 0.35"}]}
    5. Remaining 4 step lines (s2..s5) showing vivid state transitions via elementOverrides (updated items, activeIndex, promotedIndex, evictedLabel, badge, values, or plot expr):
       Rules: at most 1 callout per step; narration must be spoken English (1 to 2 clear sentences, no markdown, no em-dashes); keep visual hierarchy clean and uncluttered; honor any [LIVE CONTEXT] directly.
    """
}
