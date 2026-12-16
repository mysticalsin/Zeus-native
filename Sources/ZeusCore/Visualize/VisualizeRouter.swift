import Foundation

/// Deterministic 2-Engine Topic Router adapted from Aaryan1524/Visualize (MIT License).
///
/// Maps any explanation prompt in sub-millisecond time to:
/// - `engineA`: 3D Physical CAD Studio for physical machines, vehicles, fluid/thermal/optical devices,
///   hardware, instruments, anatomy, and aerospace/automotive systems.
/// - `engineC`: 2D Tactile Conceptual Studio (Braun/Rams hardware instruments) for algorithms,
///   data structures, protocols, distributed systems, ML/transformers, circuits, math, and finance.
public enum VisualizeEngineKind: String, Codable, Equatable, Sendable {
    case engineA = "A"
    case engineC = "C"

    public var displayName: String {
        switch self {
        case .engineA: "3D Physical CAD"
        case .engineC: "2D Tactile Diagram"
        }
    }

    public var interactionHint: String {
        switch self {
        case .engineA: "Drag to orbit, click parts to inspect, scroll to zoom"
        case .engineC: "Click elements to inspect, step through or tune controls"
        }
    }
}

public struct VisualizeRouteDecision: Equatable, Sendable {
    public let engine: VisualizeEngineKind
    public let confidence: Double
    public let matchedSignals: [String]
    public let reason: String

    public init(engine: VisualizeEngineKind, confidence: Double, matchedSignals: [String], reason: String) {
        self.engine = engine
        self.confidence = confidence
        self.matchedSignals = matchedSignals
        self.reason = reason
    }
}

public enum VisualizeRouter {
    private struct Rule: Sendable {
        let label: String
        let pattern: String
        let weight: Int
    }

    private static let engineARules: [Rule] = [
        Rule(label: "tesla flight", pattern: #"\btesla\b.*\b(fly|flying|hover|thruster|roadster|lift ?off|rocket)\b|\b(fly|flying|hover)\b.*\btesla\b"#, weight: 8),
        Rule(label: "flying car", pattern: #"\bflying cars?\b|\bcar\b.*\b(fly|flying|hover|thrusters?)\b|\bevtol\b|\bcold[- ]gas thrusters?\b"#, weight: 7),
        Rule(label: "jet engine", pattern: #"\bjet engines?\b|\bturbofans?\b|\bafterburners?\b"#, weight: 6),
        Rule(label: "rocket engine", pattern: #"\brocket( engines?| boosters?| nozzles?)?\b|\braptor engine\b|\bmechazilla\b|\bthrusters?\b"#, weight: 6),
        Rule(label: "venturi atomizer", pattern: #"\bventuri\b|\batomizers?\b|\bperfume (bottle|spray|atomizer)\b|\bbernoulli\b"#, weight: 6),
        Rule(label: "battery", pattern: #"\b(lithium[- ]ion|li[- ]ion|solid[- ]state)?\s*batter(y|ies)\b|\bfuel cells?\b|\bgalvanic cells?\b|\belectrolysis\b"#, weight: 5),
        Rule(label: "refrigeration", pattern: #"\bheat pumps?\b|\bheat exchangers?\b|\brefrigeration( cycle)?\b|\brefrigerators?\b|\bfridges?\b|\bair conditioners?\b|\bheat ?sinks?\b"#, weight: 6),
        Rule(label: "nuclear reactor", pattern: #"\b(nuclear|fission|fusion|tokamak)\s+reactors?\b|\bnuclear (fission|fusion)\b|\bpulsed fusion\b"#, weight: 6),
        Rule(label: "electrical transformer", pattern: #"\b(electrical|power|power[- ]grid|step[- ]up|step[- ]down|high[- ]voltage|isolation|distribution)\s+transformers?\b|\btransformers?\s+(steps?\s+(up|down)|voltage|windings?|coils?|cores?)\b"#, weight: 6),
        Rule(label: "acoustic instrument", pattern: #"\b(grand )?pianos?\b|\bviolins?\b|\bguitars?\b|\bloudspeakers?\b|\bspeaker drivers?\b|\bmicrophones?\b|\bsubwoofers?\b"#, weight: 6),
        Rule(label: "astronomy", pattern: #"\bblack holes?\b|\bevent horizons?\b|\bgravitational lensing\b|\baccretion disks?\b|\borbital mechanics?\b|\bsolar system\b|\bplanetary orbits?\b"#, weight: 6),
        Rule(label: "neurotech", pattern: #"\bneuralink\b|\bbrain implants?\b|\bcochlear implants?\b|\bpacemakers?\b|\bprostheti(c|cs)\b"#, weight: 6),
        Rule(label: "everyday mechanisms", pattern: #"\b(automatic|mechanical|swiss) watch(es)?\b|\bescapements?\b|\btourbillons?\b|\bcamera shutters?\b|\bsewing machines?\b|\bescalators?\b|\belevators?\b"#, weight: 6),
        Rule(label: "optics & semi", pattern: #"\blasers?\b|\beuv lithography\b|\bsolar (cells?|panels?)\b|\bphotovoltaics?\b|\btransistors?\b|\bmosfets?\b|\bhard (disk )?drives?\b|\bcamera lens(es)?\b|\bmicroscopes?\b|\btelescopes?\b"#, weight: 6),
        Rule(label: "automotive", pattern: #"\b(car |open |limited[- ]slip )?differentials?\b(?! equations?)|\b(car |vehicle |double[- ]wishbone )?suspension\b|\bbrake calipers?\b|\bdisc brakes?\b|\bfuel injectors?\b|\b(v6|v8|four[- ]stroke|two[- ]stroke|internal combustion|stirling|diesel|wankel|rotary) engines?\b"#, weight: 6),
        Rule(label: "airfoil & flight", pattern: #"\bairfoils?\b|\bwing lift\b|\baerodynamic(s| lift)?\b|\bairplanes?\b|\bplanes?\b|\bhelicopters?\b|\bdrones?\b|\bhow things (can )?fly\b|\bhow .* fly\b"#, weight: 5),
        Rule(label: "appliances", pattern: #"\bespresso( machines?)?\b|\bcoffee (machines?|makers?)\b|\bmicrowaves?\b|\bwashing machines?\b|\bsyringes?\b|\bplungers?\b"#, weight: 5),
        Rule(label: "biology", pattern: #"\bdna(\s+replication)?\b|\bcrispr\b|\bribosomes?\b|\bmitochondri(a|on)\b|\batp synthase\b|\b(human )?heart( valves?| chambers?)?\b|\blungs?\b|\bsynapses?\b|\bneurons?\b|\b(human )?eyes?\b|\b(human |inner )?ears?\b"#, weight: 6),
        Rule(label: "physical lock", pattern: #"\bpin[- ]tumbler\b|\b(door |pad)?(?<!mutex |spin |read |write |dead|rw)locks?\b(?!-free)"#, weight: 4),
        Rule(label: "machinery", pattern: #"\bplanetary gears?\b|\bderailleurs?\b|\bwind turbines?\b|\bsteam engines?\b|\belectric motors?\b|\bbrushless motors?\b|\bsubmarines?\b|\bbicycles?\b"#, weight: 5),
        Rule(label: "3d cutaway", pattern: #"\b3d\b|\bcutaway\b|\bexploded view\b|\bcad\b"#, weight: 4),
        Rule(label: "engine general", pattern: #"\b(?<!matching |search |query |inference |rendering |game |rule |workflow |policy )engines?\b|\bturbines?\b|\bpistons?\b|\bnozzles?\b|\bgear(box|s|train)?\b|\b(crank|cam)shafts?\b|\bclutch(es)?\b|\btransmissions?\b|\bcompressors?\b|\bimpellers?\b|\brotors?\b"#, weight: 3),
        Rule(label: "fluid & thermal", pattern: #"\bfluids?\b|\bstreamlines?\b|\bpressure drop\b|\bviscosity\b|\bbuoyancy\b|\blaminar flow\b|\bturbulent flow\b|\bthermodynamics?\b|\bconvection\b|\bradiators?\b|\bvehicles?\b|\bcars?\b|\baircraft\b"#, weight: 3),
    ]

    private static let engineCRules: [Rule] = [
        Rule(label: "lru cache", pattern: #"\b(lru|lfu) caches?\b"#, weight: 6),
        Rule(label: "bloom filter", pattern: #"\bbloom filters?\b"#, weight: 6),
        Rule(label: "trees", pattern: #"\bb\+?-?trees?\b|\bred[- ]black trees?\b|\bavl trees?\b|\blsm[- ]trees?\b|\bmerkle trees?\b"#, weight: 6),
        Rule(label: "hash table", pattern: #"\bhash (tables?|maps?)\b|\bconsistent hashing\b"#, weight: 6),
        Rule(label: "tcp & tls", pattern: #"\btcp( handshake| congestion| flow| window)?\b|\bthree[- ]way handshake\b|\btls handshake\b"#, weight: 6),
        Rule(label: "consensus", pattern: #"\braft( consensus)?\b|\bpaxos\b|\bbyzantine fault\b|\btwo[- ]phase commit\b|\b2pc\b"#, weight: 6),
        Rule(label: "self-attention", pattern: #"\btransformer\s+(self[- ]?attention|architecture|model|block|layer|decoder|encoder)\b|\bself[- ]?attention\b|\bmulti[- ]?head attention\b"#, weight: 6),
        Rule(label: "ml & llm", pattern: #"\bgradient descent\b|\bbackpropagation\b|\bneural networks?\b|\bdiffusion models?\b|\bkv cache\b|\bbeam search\b|\brag pipeline\b|\btokeniz(er|ation)\b|\bsoftmax\b|\bllms?\b"#, weight: 6),
        Rule(label: "data pipelines", pattern: #"\bmap[- ]?reduce\b|\bdata pipeline\b|\bmulti[- ]agent\b|\bevent sourcing\b|\bmessage queues?\b|\bmicroservices?\b"#, weight: 5),
        Rule(label: "finance & econ", pattern: #"\border books?\b|\bmatching engines?\b|\bmarket makers?\b|\bsupply[- ]and[- ]demand\b|\bprice elasticity\b|\bdouble[- ]entry\b|\bliquidity pools?\b"#, weight: 6),
        Rule(label: "circuits & logic", pattern: #"\b(rc|rl|rlc|lc) circuits?\b|\blogic gates?\b|\bflip[- ]flops?\b|\bboolean logic\b|\bop[- ]amps?\b|\bvoltage dividers?\b|\bwheatstone bridge\b|\b(bridge|full[- ]wave|half[- ]wave)\s+rectifiers?\b"#, weight: 6),
        Rule(label: "state machines", pattern: #"\b(finite )?state machines?\b|\bautomata\b|\bturing machines?\b|\bpid controller\b|\bfeedback loop\b"#, weight: 5),
        Rule(label: "distributed & net", pattern: #"\bdistributed systems?\b|\bvector clocks?\b|\bcrdts?\b|\bgossip protocol\b|\b(dns|http\/?[23]?|quic|bgp|grpc|oauth|jwt|websocket)s?\b"#, weight: 5),
        Rule(label: "database & concurrency", pattern: #"\b(mvcc|write[- ]ahead log|query planner|database index|sql joins?|sharding)\b|\b(database|raft|paxos|leader|log|async|sync)\s+replication\b|\bmutex(es)?\b|\block[- ]free\b|\bdeadlocks?\b|\bevent loop\b|\bgarbage collection\b"#, weight: 5),
        Rule(label: "rate limiter", pattern: #"\brate limiters?\b|\btoken bucket\b|\bload balancers?\b|\bcircuit breakers?\b|\bexponential backoff\b|\bretr(y|ies)\b"#, weight: 5),
        Rule(label: "algorithms & math", pattern: #"\b(quicksort|mergesort|heapsort|dijkstra|dynamic programming|topological sort|binary search)\b|\bdifferential equations?\b|\blinear algebra\b|\bbayes'? theorem\b|\bfourier transform\b|\balgorithms?\b|\bdata structures?\b|\bbig[- ]o\b"#, weight: 5),
        Rule(label: "software general", pattern: #"\bcach(e|es|ing)\b|\bprotocols?\b|\bhandshakes?\b|\bpackets?\b|\bconsensus\b|\bquorum\b|\bdatabases?\b|\bencryption\b|\bpublic[- ]key\b|\bdiffie[- ]hellman\b|\bzero[- ]knowledge\b|\bblockchain\b|\bcompilers?\b|\bparsers?\b"#, weight: 3),
    ]

    /// Routes any explanation prompt deterministically to Engine A (3D CAD) or Engine C (2D Tactile).
    public static func route(_ prompt: String, override: String? = nil) -> VisualizeRouteDecision {
        if let raw = override?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(), !raw.isEmpty {
            if ["A", "3D", "PHYSICAL"].contains(raw) {
                return VisualizeRouteDecision(engine: .engineA, confidence: 1.0, matchedSignals: ["override:A"],
                                              reason: "Manual override selected 3D Physical CAD.")
            }
            if ["C", "2D", "CONCEPTUAL"].contains(raw) {
                return VisualizeRouteDecision(engine: .engineC, confidence: 1.0, matchedSignals: ["override:C"],
                                              reason: "Manual override selected 2D Tactile Diagram.")
            }
        }

        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !text.isEmpty else {
            return VisualizeRouteDecision(engine: .engineC, confidence: 0.35, matchedSignals: [],
                                          reason: "Empty prompt defaulted to 2D Tactile Diagram.")
        }

        var scoreA = 0
        var maxA = 0
        var hitsA: [(label: String, weight: Int)] = []
        for rule in engineARules where matches(rule.pattern, in: text) {
            scoreA += rule.weight
            maxA = max(maxA, rule.weight)
            hitsA.append((rule.label, rule.weight))
        }

        var scoreC = 0
        var maxC = 0
        var hitsC: [(label: String, weight: Int)] = []
        for rule in engineCRules where matches(rule.pattern, in: text) {
            scoreC += rule.weight
            maxC = max(maxC, rule.weight)
            hitsC.append((rule.label, rule.weight))
        }

        if scoreA == 0 && scoreC == 0 {
            return VisualizeRouteDecision(engine: .engineC, confidence: 0.35, matchedSignals: [],
                                          reason: "No physical CAD signals detected; defaulted to 2D Tactile Diagram.")
        }

        let pickA: Bool
        if scoreA != scoreC {
            pickA = scoreA > scoreC
        } else if maxA != maxC {
            pickA = maxA > maxC
        } else {
            pickA = false
        }

        let winner: VisualizeEngineKind = pickA ? .engineA : .engineC
        let winScore = pickA ? scoreA : scoreC
        let loseScore = pickA ? scoreC : scoreA
        let winHits = (pickA ? hitsA : hitsC).sorted { lhs, rhs in
            if lhs.weight != rhs.weight { return lhs.weight > rhs.weight }
            return lhs.label < rhs.label
        }
        var seen = Set<String>()
        let signals = winHits.compactMap { hit -> String? in
            guard seen.insert(hit.label).inserted else { return nil }
            return hit.label
        }

        let margin = winScore - loseScore
        let total = max(1, winScore + loseScore)
        let rawConfidence: Double
        if margin == 0 {
            rawConfidence = min(0.55, 0.45 + min(0.10, (Double(winScore) / 12.0) * 0.10))
        } else {
            rawConfidence = 0.58
                + min(0.24, (Double(winScore) / 12.0) * 0.24)
                + min(0.17, (Double(margin) / Double(total)) * 0.17)
        }
        let confidence = max(0.45, min(0.99, (rawConfidence * 100.0).rounded() / 100.0))
        let cited = signals.prefix(3).joined(separator: ", ")
        return VisualizeRouteDecision(
            engine: winner,
            confidence: confidence,
            matchedSignals: signals,
            reason: "Matched \(winner.displayName) signals (\(cited)) with score \(winScore) vs \(loseScore)."
        )
    }

    /// Returns true when the user explicitly asked for the hand-drawn desktop whiteboard overlay
    /// rather than the interactive Visualize Studio stage.
    public static func prefersDesktopWhiteboard(_ transcript: String) -> Bool {
        let lower = stripPoliteLead(transcript)
        let whiteboardPrefixes = [
            "whiteboard ", "sketch ", "hand draw ", "doodle ",
        ]
        if whiteboardPrefixes.contains(where: { lower.hasPrefix($0) }) {
            return true
        }
        let explicitPhrases = [
            "on the whiteboard", "draw on screen", "draw on my screen",
        ]
        return explicitPhrases.contains(where: { lower.contains($0) })
    }

    /// Returns true when a prompt explicitly asks to visualize something (works in Chat, Voice, and CLI).
    public static func isExplicitVisualizeAsk(_ transcript: String) -> Bool {
        let lower = stripPoliteLead(transcript)
        let leads = [
            "visualize ", "visualise ", "animate ", "show an animation of ",
            "show me an animation of ", "3d explain ", "3d cutaway ",
            "interactive diagram of ", "interactive model of ",
            "build an interactive ", "make an interactive ",
        ]
        return leads.contains { lower.hasPrefix($0) }
    }

    /// Catches natural mechanism questions starting with "how is ..." or "how are ..." (for example,
    /// "how is a Tesla car able to fly" or "how are microchips made") while excluding status/stock/weather/personal asks.
    public static func isMechanismHowIsAsk(_ transcript: String) -> Bool {
        let lower = stripPoliteLead(transcript)
        guard lower.hasPrefix("how is ") || lower.hasPrefix("how are ") else { return false }
        let excludedPrefixes = [
            "how is the weather", "how is weather", "how is my ", "how is your ", "how is our ",
            "how are my ", "how are your ", "how are we ", "how is it going", "how are you",
            "how is today", "how is tomorrow", "how is the battery", "how is battery",
            "how is the time", "how is the price", "how is the stock", "how is the status",
        ]
        if excludedPrefixes.contains(where: { lower.hasPrefix($0) }) { return false }
        let statusTerms = [" doing", " looking", " stock", " price", " tonight", " feeling", " status", " set"]
        if statusTerms.contains(where: { lower.contains($0) }) { return false }

        let mechanismCues = [
            " able to ", " made", " built", " powered", " designed", " propelled",
            " generated", " stored", " cooled", " lifted", " routed", " scheduled",
            " encrypted", " transmitted", " calculated", " structured", " working",
            " fly", " hover", " operate", " function",
        ]
        return mechanismCues.contains(where: { lower.contains($0) })
    }

    /// Returns true when the user asks for an interactive conceptual explanation of a diagram, chart,
    /// code, formula, or architecture currently visible on their screen (excluding error debugging & UI walkthroughs).
    public static func isScreenConceptExplainAsk(_ transcript: String) -> Bool {
        let lower = stripPoliteLead(transcript)
        guard !lower.isEmpty, !prefersDesktopWhiteboard(transcript) else { return false }
        let excludedPrefixes = [
            "how do i ", "how can i ", "how could i ", "how to ",
            "where do i ", "where is ", "walk me through ", "show me how to ",
            "guide me through ", "step by step how to ",
        ]
        if excludedPrefixes.contains(where: { lower.hasPrefix($0) }) { return false }
        let excluded = [
            "this error", "this bug", "this warning", "this crash", "this exception",
            "stack trace", "fix this", "debug this", "why is this failing",
            "this button", "this menu", "walk me through ", "show me how to ",
            "guide me through ", "step by step how to ", "exporting ",
        ]
        if excluded.contains(where: { lower.contains($0) }) { return false }
        let screenConceptCues = [
            "this diagram", "this chart", "this graph", "this architecture",
            "this code", "this algorithm", "this formula", "this equation",
            "this paper", "this concept", "this mechanism", "this circuit",
            "this model", "this system", "on my screen", "on the screen",
            "what i'm looking at", "what i am looking at",
            "what's on my screen", "what is on my screen",
        ]
        guard screenConceptCues.contains(where: { lower.contains($0) }) else { return false }
        let explainCues = [
            "explain ", "explain to me ", "visualize ", "visualise ", "animate ",
            "break down ", "teach me ", "diagram ", "illustrate ",
            "how does ", "how do ", "how is ", "how are ", "how can ", "how would ",
            "show me how ", "understand ",
        ]
        return explainCues.contains(where: { lower.hasPrefix($0) || lower.contains(" " + $0) })
    }

    /// True when a request should open a narrated Live Lesson: an explicit lesson lead ("teach me",
    /// "give me a lesson on"), or a plain mechanism question. Either way the router must send it to the
    /// 3D engine, and how-to, screen-concept and explicit "visualize" / "3d cutaway" asks never qualify
    /// (those keep the Studio stage or other routes).
    public static func isLessonAsk(_ transcript: String) -> Bool {
        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !prefersDesktopWhiteboard(trimmed) else { return false }
        guard !isExplicitVisualizeAsk(trimmed), !isScreenConceptExplainAsk(trimmed) else { return false }
        let lower = stripPoliteLead(trimmed)
        let howToCues = ["how to ", "how do i ", "how can i ", "how could i ", "how would i "]
        guard !howToCues.contains(where: { lower.contains($0) }) else { return false }

        let lessonLeads = ["teach me ", "give me a lesson", "lesson on ", "lesson about ", "live lesson"]
        let hasLessonLead = lessonLeads.contains(where: { lower.hasPrefix($0) })
        if !hasLessonLead, !shouldTriggerVisualize(trimmed, allowScreenConceptExplain: false) { return false }
        return route(trimmed).engine == .engineA
    }

    /// Where a lesson is shown. Hologram by default (decision U2); the phrases "in the studio" and
    /// "as a hologram" (or an explicit `preferred` setting) choose. A topic that merely contains the
    /// word "hologram" or "studio" does not.
    public static func lessonPresentation(for transcript: String, preferred: VisualizePresentation? = nil) -> VisualizePresentation {
        let lower = transcript.lowercased()
        if lower.contains("in the studio") || lower.contains("in studio mode") { return .studio }
        if lower.contains("as a hologram") || lower.contains("as hologram") { return .hologram }
        return preferred ?? .hologram
    }

    /// Unified natural-language trigger for Visualize Studio across Voice and Chat.
    /// Matches conceptual explanations ("explain how ...", "can you explain ...", "teach me ...",
    /// "break down ...", "how does ...", "show me how ...", "visualize ...") while strictly excluding
    /// status/time/weather/personal/UI-action/error-debug prompts.
    public static func shouldTriggerVisualize(_ transcript: String, allowScreenConceptExplain: Bool = true) -> Bool {
        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !prefersDesktopWhiteboard(trimmed) else { return false }
        if isExplicitVisualizeAsk(trimmed) || isMechanismHowIsAsk(trimmed) { return true }

        let rawLower = trimmed.lowercased()
        let lower = stripPoliteLead(trimmed)
        let nonVisualPrefixes = [
            "what is the time", "what's the time", "what time",
            "what is the weather", "what's the weather",
            "what is the date", "what's the date",
            "what is my ", "what's my ", "what are my ", "what are your ",
            "what are you", "what are we ", "what are good ", "what are some ",
            "what is a good ", "what is a synonym", "what is the meaning of ",
            "how much is ", "how many ", "how old is ",
            "how do i ", "how can i ", "how could i ", "how to ",
            "how do you say ", "how do you spell ", "how do you pronounce ",
            "how do we ", "how would i ", "how would you ",
            "point at ", "click ", "scroll ", "open ", "close ", "quit ",
            "draw on screen", "add a reminder", "add a todo", "add to my ", "add event",
            "set a timer", "play ", "pause ", "send ", "email ", "message ", "remind me",
            "walk me through ", "show me how to ", "guide me through ", "step by step how to ",
            "translate ", "summarize my ", "check my ", "read my ",
        ]
        if nonVisualPrefixes.contains(where: { rawLower.hasPrefix($0) || lower.hasPrefix($0) }) {
            return false
        }

        let liveActionOrDebugCues = [
            "this error", "this bug", "this warning", "this crash", "this exception",
            "stack trace", "this button", "right here", "in this app",
        ]
        if liveActionOrDebugCues.contains(where: { lower.contains($0) }) {
            return false
        }

        let screenRefs = [
            "on my screen", "on the screen", "this screen", "this window",
            "this page", "this tab", "this file", "this code",
            "this chart", "this diagram", "this architecture",
            "what i'm looking at", "what i am looking at",
        ]
        if screenRefs.contains(where: { lower.contains($0) }) {
            return allowScreenConceptExplain && isScreenConceptExplainAsk(trimmed)
        }

        let explainLeads = [
            "explain to me ", "explain ", "teach me ", "break down ",
            "understand ", "show me how ", "how does ", "how do ",
            "how can ", "how would ", "what is a ", "what is an ",
            "what is the difference between ", "what are ",
            "compare ", "diagram ", "illustrate ",
        ]
        for lead in explainLeads where lower.hasPrefix(lead) {
            let rest = lower.dropFirst(lead.count)
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
            let words = rest.split(separator: " ")
            guard !words.isEmpty else { return false }
            // Bare "explain how" / "explain why" without a subject is not a renderable topic.
            if words.count == 1 && ["how", "why", "what", "this", "that", "it"].contains(String(words[0])) {
                return false
            }
            if lead == "compare " && words.count < 2 {
                return false
            }
            if lead == "how can " && (rest.hasPrefix("you ") || rest.hasPrefix("we ")) {
                return false
            }
            return true
        }
        return false
    }

    /// Returns true when the Visualize stage is currently visible and the user asks a natural
    /// follow-up refinement ("now show what happens when it stalls", "zoom into the turbine",
    /// "add a slider for pressure", "adapt this to Python", "explain step 3 deeper").
    public static func shouldRefineActiveScene(_ transcript: String, hasActiveScene: Bool) -> Bool {
        guard hasActiveScene else { return false }
        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !prefersDesktopWhiteboard(trimmed) else { return false }
        let lower = stripPoliteLead(trimmed)

        let stopOrControlWords: Set<String> = [
            "stop", "close", "dismiss", "hide", "cancel", "pause", "play", "resume",
            "next", "previous", "back", "thanks", "thank you", "never mind", "nevermind",
        ]
        let bare = lower.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
        if stopOrControlWords.contains(bare) { return false }

        let commandPrefixes = [
            "open ", "close ", "quit ", "play ", "set a timer", "remind me",
            "add a reminder", "add a todo", "add a note", "send ", "email ",
            "what time", "what is the time", "what's the time",
            "what is the weather", "what's the weather",
            "what is the date", "what's the date",
        ]
        if commandPrefixes.contains(where: { lower.hasPrefix($0) }) { return false }

        // Word-boundary unrelated domain check so engineering terms like "candidate", "over time",
        // "battery pack", "cylinder volume", or "open differential" remain eligible refinements.
        let unrelatedDomainPattern = #"\b(weather|calendar|reminders?|todos?|to-dos?|emails?|spotify|music|songs?|alarms?|meetings?|brightness|safari|chrome)\b"#
        if matches(unrelatedDomainPattern, in: lower) {
            return false
        }

        let refineLeads = [
            "now show ", "now add ", "now compare ", "now switch ", "now zoom ",
            "zoom in", "zoom into ", "focus on ", "inspect ",
            "show what happens ", "what happens when ", "what happens if ", "what if ",
            "add a slider", "add a control", "add telemetry", "add a cutaway",
            "add a label", "add a variant", "add a mode", "add a force",
            "change the camera", "change the angle", "change the view", "switch to ",
            "compare this ", "compare with ", "compare it ",
            "adapt this ", "adapt it ", "apply this ",
            "make this 3d", "make this 2d", "make it 3d", "make it 2d",
            "show the failure", "show the stall", "show the cutaway", "show the cross",
            "also show ", "explain step ", "break down step ",
            "go deeper", "dive deeper", "more detail", "more details",
            "why does that ", "why does it ", "how does that ", "how does it ",
            "turn it into ", "do that in ", "show that in ",
        ]
        return refineLeads.contains(where: { lower.hasPrefix($0) })
    }

    /// Keeps follow-up refinements on the currently open engine unless the user explicitly asks to switch to 3D or 2D.
    public static func refinementEngineOverride(for prompt: String, activeEngine: VisualizeEngineKind) -> String {
        let lower = prompt.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.contains("3d") || lower.contains("cutaway") {
            return VisualizeEngineKind.engineA.rawValue
        }
        if lower.contains("2d") || lower.contains("2-d") {
            return VisualizeEngineKind.engineC.rawValue
        }
        return activeEngine.rawValue
    }

    private static func stripPoliteLead(_ transcript: String) -> String {
        var text = transcript.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let politePrefixes = [
            "hey zeus, ", "hey zeus ", "zeus, ", "zeus ",
            "can you ", "could you ", "would you ", "please ",
            "help me ", "i want you to ", "i'd like you to ",
        ]
        var changed = true
        while changed {
            changed = false
            for prefix in politePrefixes where text.hasPrefix(prefix) {
                text = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                changed = true
                break
            }
        }
        return text
    }

    private static func matches(_ pattern: String, in text: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return false }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.firstMatch(in: text, options: [], range: range) != nil
    }
}
