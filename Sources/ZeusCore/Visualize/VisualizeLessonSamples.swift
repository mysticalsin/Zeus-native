import Foundation

/// A built-in lesson stream that plays with no model and no network: the same NDJSON a model
/// would stream, so a sample exercises the real parser, plan and presenter.
public struct VisualizeLessonSample: Equatable, Sendable {
    public let slug: String
    public let title: String
    /// What the intro line says the lesson is about ("how a bicycle drivetrain works").
    public let topic: String
    public let ndjson: String
}

public enum VisualizeLessonSamples {
    public static let all: [VisualizeLessonSample] = [bicycle, jetEngine]

    public static func sample(forSlug slug: String) -> VisualizeLessonSample? {
        let wanted = slug.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return all.first { $0.slug == wanted }
    }

    public static let bicycle = VisualizeLessonSample(
        slug: "bicycle",
        title: "Bicycle drivetrain",
        topic: "a bicycle drivetrain",
        ndjson: #"""
{"op":"header","engine":"A","mode":"lesson","presentation":"hologram","title":"How a bicycle drivetrain works","subtitle":"From pedal to wheel","camera":{"pos":[0.25,1.5,13],"target":[0.25,0,0],"fov":32}}
{"op":"step","id":"s1","label":"01 Chainring","narration":"A bicycle drivetrain turns your leg power into forward motion. It starts at the front, with the big gear called the chainring.","callouts":[{"target":"chainring","label":"Chainring"}]}
{"op":"part","id":"chainring","kind":"gear","label":"Chainring","detail":"The large front gear that the chain wraps around.","pos":[-1.7,0,0],"rot":[1.5708,0,0],"radius":1.1,"thickness":0.14,"count":32,"tone":"clayMid","finish":"brushed"}
{"op":"step","id":"s2","label":"02 Pedals","narration":"Your feet push the pedals, and the pedals turn the crank arm, which spins the chainring.","callouts":[{"target":"crankArm","label":"Crank arm"}]}
{"op":"part","id":"crankArm","kind":"boxPlate","label":"Crank arm","detail":"The lever that carries your push from the pedal to the chainring.","pos":[-1.7,-0.65,0.1],"rot":[0,0,1.45],"size":[1.3,0.14,0.12],"tone":"orange","finish":"brushed"}
{"op":"part","id":"pedal","kind":"boxPlate","label":"Pedal","detail":"Where your foot pushes down.","pos":[-1.5,-1.27,0.3],"size":[0.6,0.1,0.35],"tone":"graphite","finish":"felt"}
{"op":"step","id":"s3","label":"03 Chain","narration":"The chainring pulls the chain, a loop of steel links. The top run of the chain carries the pulling force toward the back.","callouts":[{"target":"chainTop","label":"Chain"}]}
{"op":"part","id":"chainTop","kind":"strut","label":"Chain, pulling side","detail":"The tight upper run of the chain, under tension.","pos":[0,0.775,0],"rot":[0,0,-1.7599],"radius":0.05,"length":3.46,"tone":"graphite","finish":"brushed"}
{"op":"part","id":"chainBottom","kind":"strut","label":"Chain, slack side","detail":"The loose lower run of the chain.","pos":[0,-0.775,0],"rot":[0,0,-1.3817],"radius":0.05,"length":3.46,"tone":"graphite","finish":"brushed"}
{"op":"step","id":"s4","label":"04 Rear wheel","narration":"At the back, the chain turns the small rear cog, and the cog spins the wheel, so the bike moves.","callouts":[{"target":"rearCog","label":"Rear cog"}]}
{"op":"part","id":"rearCog","kind":"gear","label":"Rear cog","detail":"The small gear on the rear wheel.","pos":[1.7,0,0],"rot":[1.5708,0,0],"radius":0.45,"thickness":0.14,"count":14,"tone":"clayMid","finish":"brushed"}
{"op":"part","id":"rearWheel","kind":"forgedWheel","label":"Rear wheel","detail":"Turns with the cog and pushes the bike forward.","pos":[1.7,0,-0.2],"rot":[1.5708,0,0],"radius":1.6,"thickness":0.2,"tone":"clayLight","finish":"tread"}
{"op":"step","id":"s5","label":"05 Gear ratio","narration":"Because the cog is smaller than the chainring, the wheel turns more than once for every pedal turn. A spring in the derailleur keeps the chain tight.","callouts":[{"target":"derailleurSpring","label":"Derailleur spring","accent":"teal"}],"accent":["derailleurSpring"]}
{"op":"part","id":"derailleurSpring","kind":"spring","label":"Derailleur spring","detail":"Pulls the slack side of the chain taut.","pos":[1.1,-0.95,0.2],"rot":[0,0,0.6],"radius":0.18,"length":0.9,"tone":"teal","finish":"brushed"}
{"op":"rig","sim":[],"bindings":[{"target":"chainring","property":"spinY","expr":"1.2"},{"target":"rearCog","property":"spinY","expr":"2.6"},{"target":"rearWheel","property":"spinY","expr":"2.6"}]}
"""#
    )

    public static let jetEngine = VisualizeLessonSample(
        slug: "jetengine",
        title: "Jet engine",
        topic: "a jet engine",
        ndjson: #"""
{"op":"header","engine":"A","mode":"lesson","presentation":"hologram","title":"How a jet engine works","subtitle":"Squeeze, burn, blast","camera":{"pos":[0.9,2.6,18],"target":[0.9,0,0],"fov":32}}
{"op":"step","id":"s1","label":"01 Overview","narration":"A jet engine pulls in air, squeezes it, burns fuel in it and blasts it out the back. The outer casing is cut open so you can see inside.","callouts":[{"target":"nacelle","label":"Casing"}]}
{"op":"part","id":"nacelle","kind":"cutawayCylinder","label":"Outer casing","detail":"The outer casing, cut open to show the parts inside.","pos":[0,0,0],"rot":[0,0,-1.5708],"radius":1.84,"length":5.9,"cutAngleDeg":148,"tone":"clayMid","finish":"brushed"}
{"op":"step","id":"s2","label":"02 Fan","narration":"At the front, a huge fan pulls air in. Most of it goes around the core, and that cool bypass air makes most of the push.","callouts":[{"target":"fan","label":"Fan"}]}
{"op":"part","id":"fan","kind":"bladeRing","label":"Fan","detail":"Pulls air in and pushes most of it around the core.","pos":[-2.14,0,0],"rot":[0,0,-1.5708],"radius":1.56,"innerRadius":0.28,"length":0.22,"count":18,"pitch":0.8,"tone":"clayLight","finish":"brushed"}
{"op":"step","id":"s3","label":"03 Compressor","narration":"The rest of the air goes into the core, where rows of small blades squeeze it tighter and tighter.","callouts":[{"target":"stageB","label":"Compressor"}]}
{"op":"part","id":"coreCasing","kind":"cutawayCylinder","label":"Core casing","detail":"The housing around the hot core.","pos":[0.4,0,0],"rot":[0,0,-1.5708],"radius":0.94,"length":5.2,"cutAngleDeg":148,"tone":"clayDark","finish":"brushed"}
{"op":"part","id":"stageA","kind":"bladeRing","label":"Compressor stage 1","pos":[-1.0,0,0],"rot":[0,0,-1.5708],"radius":0.74,"length":0.22,"count":24,"pitch":0.5,"tone":"clayLight","finish":"brushed"}
{"op":"part","id":"stageB","kind":"bladeRing","label":"Compressor stage 2","pos":[-0.62,0,0],"rot":[0,0,-1.5708],"radius":0.7,"length":0.22,"count":28,"pitch":0.5,"tone":"clayLight","finish":"brushed"}
{"op":"part","id":"stageC","kind":"bladeRing","label":"Compressor stage 3","pos":[-0.24,0,0],"rot":[0,0,-1.5708],"radius":0.66,"length":0.22,"count":32,"pitch":0.5,"tone":"clayLight","finish":"brushed"}
{"op":"step","id":"s4","label":"04 Combustor","narration":"Fuel sprays into the squeezed air and burns in a ring of burners. The hot gas expands fast.","callouts":[{"target":"combustor","label":"Combustor","accent":"orange"}],"accent":["combustor"]}
{"op":"part","id":"combustor","kind":"combustorRing","label":"Combustor","detail":"Burns fuel in the compressed air.","pos":[0.78,0,0],"rot":[0,0,-1.5708],"radius":0.64,"length":0.72,"tone":"orange","finish":"emissive"}
{"op":"step","id":"s5","label":"05 Turbine","narration":"The hot gas spins the turbine, and a long shaft carries that spin forward to turn the fan and the compressor.","callouts":[{"target":"turbineA","label":"Turbine"},{"target":"spool","label":"Shaft"}]}
{"op":"part","id":"turbineA","kind":"bladeRing","label":"Turbine stage 1","pos":[1.46,0,0],"rot":[0,0,-1.5708],"radius":0.6,"length":0.22,"count":26,"pitch":-0.5,"tone":"graphite","finish":"castBronze"}
{"op":"part","id":"turbineB","kind":"bladeRing","label":"Turbine stage 2","pos":[1.84,0,0],"rot":[0,0,-1.5708],"radius":0.63,"length":0.22,"count":22,"pitch":-0.5,"tone":"graphite","finish":"castBronze"}
{"op":"part","id":"spool","kind":"shaft","label":"Shaft","detail":"Links the turbine to the fan and compressor.","pos":[-0.1,0,0],"rot":[0,0,-1.5708],"radius":0.145,"length":4.2,"tone":"clayDark","finish":"brushed"}
{"op":"step","id":"s6","label":"06 Exhaust","narration":"What is left rushes out the back as a fast, hot jet, and that jet pushes the engine forward.","callouts":[{"target":"jet","label":"Hot jet","accent":"ember"}],"accent":["jet"]}
{"op":"part","id":"jet","kind":"jetPlume","label":"Hot jet","detail":"The exhaust that pushes the engine forward.","pos":[3.5,0,0],"rot":[0,0,1.5708],"radius":0.5,"length":2.8,"tone":"ember"}
{"op":"rig","sim":[],"bindings":[{"target":"fan","property":"spinY","expr":"6"},{"target":"stageA","property":"spinY","expr":"9"},{"target":"stageB","property":"spinY","expr":"9"},{"target":"stageC","property":"spinY","expr":"9"},{"target":"turbineA","property":"spinY","expr":"9"},{"target":"turbineB","property":"spinY","expr":"9"},{"target":"spool","property":"spinY","expr":"9"},{"target":"jet","property":"intensity","expr":"0.9"}]}
"""#
    )
}

/// Replays NDJSON in small timed chunks, the way a model stream arrives, through the real parser.
public struct VisualizeFixtureStream: Equatable, Sendable {
    public struct Chunk: Equatable, Sendable {
        public let text: String
        /// Seconds to wait before delivering this chunk.
        public let delaySeconds: TimeInterval
    }

    public let chunks: [Chunk]

    public init(ndjson: String, charactersPerChunk: Int = 48, secondsPerChunk: TimeInterval = 0.02) {
        let size = max(1, charactersPerChunk)
        var built: [Chunk] = []
        var current = ""
        for character in ndjson {
            current.append(character)
            if current.count >= size {
                built.append(Chunk(text: current, delaySeconds: secondsPerChunk))
                current = ""
            }
        }
        if !current.isEmpty { built.append(Chunk(text: current, delaySeconds: secondsPerChunk)) }
        self.chunks = built
    }

    public init(sample: VisualizeLessonSample, charactersPerChunk: Int = 48, secondsPerChunk: TimeInterval = 0.02) {
        self.init(ndjson: sample.ndjson, charactersPerChunk: charactersPerChunk, secondsPerChunk: secondsPerChunk)
    }

    /// Feeds every chunk to `parser` without waiting and returns the events in arrival order.
    public func replay(into parser: inout VisualizeStreamParser) -> [VisualizeStreamEvent] {
        var events: [VisualizeStreamEvent] = []
        for chunk in chunks {
            events.append(contentsOf: parser.feed(chunk.text))
        }
        events.append(contentsOf: parser.flushPending())
        return events
    }
}
