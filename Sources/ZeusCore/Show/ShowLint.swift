import Foundation

/// The drawing names a script may use. These mirror the ink package's glyph list, so a change there
/// is a change here and nowhere else in the script code.
public enum ShowGlyphs {
    public static let sportsCar = "sportsCar", airTank = "airTank", thrusterNozzle = "thrusterNozzle", wheel = "wheel"
    public static let wing = "wing", fan = "fan", jetEngine = "jetEngine", propeller = "propeller", rocket = "rocket"
    public static let sun = "sun", earth = "earth", atmosphere = "atmosphere", cloud = "cloud", lightRay = "lightRay"
    public static let prism = "prism", waterDrop = "waterDrop", leaf = "leaf", tree = "tree", star = "star"
    public static let blackHole = "blackHole", eye = "eye", co2 = "co2", o2 = "o2", glucose = "glucose", cell = "cell"
    public static let mrna = "mrna", virus = "virus", heart = "heart", brain = "brain", neuron = "neuron"
    public static let chip = "chip", phone = "phone", laptop = "laptop", server = "server", database = "database"
    public static let networkPacket = "networkPacket", tokenBlock = "tokenBlock", coinStack = "coinStack"
    public static let growthCurve = "growthCurve", house = "house", person = "person", battery = "battery"
    public static let magnet = "magnet", gear = "gear"
    public static let balloon = "balloon", snowball = "snowball", tiltedEarth = "tiltedEarth", network = "network"
    public static let syringe = "syringe", antibody = "antibody", ribosome = "ribosome", spikeProtein = "spikeProtein"

    private static let vehicles: [String] = [sportsCar, airTank, thrusterNozzle, wheel, wing, fan, jetEngine, propeller, rocket]
    private static let nature: [String] = [sun, earth, atmosphere, cloud, lightRay, prism, waterDrop, leaf, tree, star, blackHole]
    private static let science: [String] = [eye, co2, o2, glucose, cell, mrna, virus, heart, brain, neuron]
    private static let things: [String] = [chip, phone, laptop, server, database, networkPacket, tokenBlock,
                                           coinStack, growthCurve, house, person, battery, magnet, gear]
    private static let props: [String] = [balloon, snowball, tiltedEarth, network, syringe, antibody, ribosome, spikeProtein]
    public static let all: [String] = vehicles + nature + science + things + props

    private static let aliases: Set<String> = [
        "car", "roadster", "tank", "gascylinder", "nozzle", "thruster", "tyre", "tire", "airfoil", "aerofoil",
        "jet", "turbine", "turbofan", "prop", "globe", "planet", "air", "sky", "ray", "mirror", "drop", "water",
        "carbondioxide", "oxygen", "sugar", "rna", "germ", "neurone", "nerve", "cpu", "processor", "smartphone",
        "computer", "db", "packet", "token", "tokens", "coins", "money", "growth", "chart", "home", "human",
        "magnetism", "cog",
        "snow", "earthaxis", "neuralnetwork", "model", "vaccine", "needle", "antibodies", "spike", "protein",
    ]
    private static let keys: Set<String> = Set(all.map(normalized)).union(aliases)

    private static func normalized(_ text: String) -> String {
        String(text.prefix(ShowLimits.glyphName)).lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// True when the ink package can draw this name (or a common other word for it).
    public static func isKnown(_ name: String) -> Bool { keys.contains(normalized(name)) }
}

extension ShowIssue.Code {
    public static let titleNoVerb = ShowIssue.Code(rawValue: "titleNoVerb")
    public static let titleEchoesQuestion = ShowIssue.Code(rawValue: "titleEchoesQuestion")
    public static let statusMismatch = ShowIssue.Code(rawValue: "statusMismatch")
    public static let forbiddenClaim = ShowIssue.Code(rawValue: "forbiddenClaim")
    public static let staleWording = ShowIssue.Code(rawValue: "staleWording")
}

/// The editorial and truth rules for a board script. Nothing here calls a model or the network.
///
/// Ids are shared across a script, so a beat may refer back to earlier ones for as long as they are
/// still on the sheet. The limits are on what is visible at one moment, as `ShowSheet` tracks it.
public enum ShowLint {
    public static let maxLabelsPerBeat = ShowLimits.labelsPerBeat
    /// Mirrors `BoardCompiler.visibleItems`.
    public static let maxVisibleItems = ShowLimits.visibleItems
    /// Mirrors `BoardCompiler.visibleLabels`. Older labels leave the sheet, so this is never an error.
    public static let maxVisibleLabels = ShowLimits.visibleLabels
    public static let spokenWords = 8...40

    /// Every rule, over the whole script.
    public static func check(_ s: BoardScript, card: FactCard?, today: Date = Date()) -> [ShowIssue] {
        var issues = checkTitle(s, card: card)
        var earlier: [BoardBeat] = []
        for beat in s.beats.prefix(ShowLimits.beats) {
            issues += check(beat: beat, after: earlier, language: s.language, card: card, today: today)
            earlier.append(beat)
        }
        return issues
    }

    /// The rules for one beat as it arrives, given the beats already on the sheet.
    public static func check(beat: BoardBeat, after earlier: [BoardBeat], language: String,
                             card: FactCard?, today: Date = Date()) -> [ShowIssue] {
        var issues: [ShowIssue] = []
        func report(_ code: ShowIssue.Code, _ message: String, item: String? = nil) {
            issues.append(ShowIssue(code: code, beatID: beat.id, itemID: item, message: message))
        }

        if earlier.contains(where: { $0.id == beat.id }) { report(.duplicateID, "Two beats share one id.") }

        var sheet = ShowSheet()
        for past in earlier { sheet.add(past) }
        var names: [String: String] = [:]
        for item in (earlier.flatMap(\.items) + beat.items) { names[item.id] = item.id + " " + item.name }
        var drawn = sheet.drawn
        for item in beat.items {
            if !drawn.insert(item.id).inserted { report(.duplicateID, "Two drawings share one id.", item: item.id) }
            if !isDrawable(item.ink) { report(.badInk, "This drawing cannot be drawn.", item: item.id) }
        }
        if !sheet.add(beat).crowded.isEmpty { report(.tooManyItems, "Too many drawings are needed on the sheet at once.") }
        let known = sheet.visible

        for item in beat.items {
            if let at = item.at, at.item == item.id || !known.contains(at.item) {
                report(.unknownID, "An item sits on nothing.", item: item.id)
            }
        }
        for move in beat.moves where !known.contains(move.target) {
            report(.unknownID, "A movement names nothing.", item: move.target)
        }
        for label in beat.labels where !labelFits(label.text) {
            report(.clipped, "A label is too long to write without cutting it.", item: label.target)
        }

        if beat.labels.count > maxLabelsPerBeat { report(.tooManyLabels, "Too many labels.") }
        // Words may name what pushes or pulls without being drawn.
        let actors = Set(beat.relations.filter { $0.kind.isForce }.map(\.from))
        for label in beat.labels where !known.contains(label.target) && !actors.contains(label.target) {
            report(.unknownID, "A label points at nothing.", item: label.target)
        }

        var seen: [BoardRelation] = []
        for relation in beat.relations {
            let unseen = relation.kind.isForce && BoardRelation.unseenActors.contains(relation.from)
            if !(unseen || known.contains(relation.from)) || !known.contains(relation.to) {
                report(.unknownID, "An arrow points at nothing.", item: relation.from)
            } else if contradicts(relation, others: seen, name: names[relation.from] ?? "", card: card) {
                report(.arrowDirection, "An arrow points the wrong way.", item: relation.from)
            } else {
                seen.append(relation)
            }
        }

        let count = wordCount(beat.say)
        if !spokenWords.contains(count) { report(.spokenLength, "A spoken line needs 8 to 40 words.") }

        checkFacts(beat, earlier: earlier, language: language, card: card, report: report)

        if let card, card.isStale(on: today), mentionsLatest(beat.say) {
            report(.staleWording, "These facts are old, so they cannot be called the latest.")
        }
        return issues
    }

    /// Labels are short: they are never cut to fit.
    static let maxLabelLength = 44

    static func labelFits(_ text: String) -> Bool {
        text.count <= maxLabelLength && text.split(whereSeparator: \.isWhitespace).allSatisfy { $0.count <= 24 }
    }

    // MARK: - Ink and arrows

    static func isDrawable(_ ink: InkSource) -> Bool {
        switch ink {
        case .glyph(let name): ShowGlyphs.isKnown(name)
        case .path(let commands): isPath(commands)
        case .plot(let spec): spec.series.contains { $0.samples.count > 1 }
        case .stat: true
        }
    }

    /// M, L, C, Q and Z, each with its own letter, numbers from 0 to 100, at most 60 commands.
    static func isPath(_ text: String) -> Bool {
        guard text.utf8.count <= ShowLimits.path else { return false }
        var spaced = ""
        for character in text {
            if "MLCQZ".contains(character) { spaced += " \(character) " } else { spaced.append(character) }
        }
        let tokens = spaced.split { $0 == " " || $0 == "," || $0.isNewline || $0 == "\t" }
        let needed: [Substring: Int] = ["M": 2, "L": 2, "Q": 4, "C": 6, "Z": 0]
        var index = 0
        var commands = 0
        var draws = false
        while index < tokens.count {
            let letter = tokens[index]
            guard let numbers = needed[letter], commands > 0 || letter == "M",
                  index + numbers < tokens.count else { return false }
            for token in tokens[(index + 1)..<(index + 1 + numbers)] {
                guard let value = Double(token), (0...100).contains(value) else { return false }
            }
            index += 1 + numbers
            commands += 1
            if letter != "M", letter != "Z" { draws = true }
            if commands > 60 { return false }
        }
        return draws
    }

    static func contradicts(_ relation: BoardRelation, others: [BoardRelation], name: String, card: FactCard?) -> Bool {
        guard let direction = relation.kind.direction else {
            return relation.from == relation.to
        }
        for other in others where other.from == relation.from && other.to == relation.to {
            if other.kind.direction == opposite(direction) { return true }
        }
        if let word = relation.anchorWord.map(fold), let said = directionWords[word], said == opposite(direction) {
            return true
        }
        if let card, direction != .down {
            let folded = fold(name)
            if card.downwardOnly.contains(where: { folded.contains($0) }) { return true }
        }
        return false
    }

    private static let directionWords: [String: BoardDirection] = [
        "up": .up, "upward": .up, "upwards": .up, "down": .down, "downward": .down, "downwards": .down,
        "left": .left, "right": .right, "haut": .up, "bas": .down, "gauche": .left, "droite": .right,
    ]

    private static func opposite(_ d: BoardDirection) -> BoardDirection {
        switch d {
        case .up: .down
        case .down: .up
        case .left: .right
        case .right: .left
        }
    }

    // MARK: - Words and title

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    static func wordCount(_ text: String) -> Int {
        text.split { $0.isWhitespace }.filter { $0.contains { $0.isLetter || $0.isNumber } }.count
    }

    private static func words(_ text: String) -> [String] {
        fold(String(text.prefix(ShowLimits.say))).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    private static func mentionsLatest(_ say: String) -> Bool {
        let latest: Set<String> = ["latest", "newest", "currently", "recently", "dernier", "derniere", "actuellement", "recemment"]
        return words(say).contains { latest.contains($0) }
    }

    static func checkTitle(_ s: BoardScript, card: FactCard?) -> [ShowIssue] {
        let title = words(s.title)
        let asked = [s.subtitle, card?.question ?? ""].map(words).filter { !$0.isEmpty }
        let openers: Set<String> = ["how", "why", "what", "comment", "pourquoi"]
        if s.title.hasSuffix("?") || openers.contains(title.first ?? "") || asked.contains(title) {
            return [ShowIssue(code: .titleEchoesQuestion, message: "The title repeats the question instead of answering it.")]
        }
        if !title.contains(where: isVerb) {
            return [ShowIssue(code: .titleNoVerb, message: "The title has no verb.")]
        }
        return []
    }

    /// A short list, not a grammar: a miss only marks a title, it never stops a show.
    private static let verbs: Set<String> = Set((
        "is are am was were be can could will would may might must do does did has have had get gets make makes "
        + "build builds built lift lifts throw throws scatter scatters turn turns grow grows earn earns snowball snowballs "
        + "push pushes pull pulls move moves fly flies hop hops carry carries take takes give gives keep keeps become becomes "
        + "eat eats cook cooks work works run runs beat beats win wins need needs use uses bend bends split splits trap traps "
        + "spread spreads fall falls rise rises hold holds send sends let lets save saves pay pays add adds double doubles "
        + "multiply multiplies spin spins burn burns heat heats cool cools flow flows store stores feed feeds light lights "
        + "paint paints colour colours color colors bounce bounces capture captures power powers drive drives start starts "
        + "stop stops change changes create creates form forms learn learns read reads see sees hear hears protect protects "
        + "teach teaches copy copies fight fights travel travels float floats swim swims squeeze squeezes blow blows "
        + "est sont etait peut peuvent a ont fait font va vont devient deviennent soulever souleve soulevent eparpille "
        + "eparpillent diffuse diffusent construit construisent fabrique fabriquent transforme transforment rapporte "
        + "rapportent grossit grossissent pousse poussent tire tirent vole volent donne donnent prend prennent garde "
        + "gardent monte montent descend descendent tombe tombent marche marchent cree creent permet permettent "
        + "envoie envoient change changent double doublent").split(separator: " ").map(String.init))

    private static func isVerb(_ word: String) -> Bool {
        verbs.contains(word) || (word.count > 4 && word.hasSuffix("ed"))
    }

    // MARK: - Facts

    private static func checkFacts(_ beat: BoardBeat, earlier: [BoardBeat], language: String, card: FactCard?,
                                   report: (ShowIssue.Code, String, String?) -> Void) {
        let cardClaims: [FactClaim] = card?.claims ?? []
        let claims: [FactClaim] = beat.facts + earlier.flatMap(\.facts) + cardClaims

        for fact in beat.facts {
            if let expression = fact.expression, !ShowArithmetic.agrees(expression, with: fact) {
                report(.arithmetic, "A calculation does not add up.", nil)
            }
            if let card {
                if card.forbiddenUnits.contains(fold(fact.unit)) {
                    report(.forbiddenClaim, "That figure is not published, so it must not be stated.", nil)
                }
                if let known = card.claim(matching: fact), isSurer(fact.status, than: known.status) {
                    report(.statusMismatch, "A figure is stated with more certainty than the facts allow.", nil)
                }
            }
        }

        let spoken = ShowNumbers.find(beat.say, language: language)
        if spoken.contains(where: { number in !claims.contains { number.matches($0) } }) {
            report(.unbackedNumber, "A spoken number has no source.", nil)
        }
        for label in beat.labels {
            let numbers = ShowNumbers.find(label.text, language: language)
            if numbers.contains(where: { number in !claims.contains { number.matches($0) } }) {
                report(.unbackedNumber, "A written number has no source.", label.target)
            }
        }
        for item in beat.items {
            guard case .stat(let stat) = item.ink else { continue }
            let number = ShowNumbers.Number(value: stat.value, mantissa: stat.value, decimals: stat.decimals, scale: nil)
            let backing = (beat.facts + earlier.flatMap(\.facts)).filter { number.matches($0) }
            if backing.isEmpty, !cardClaims.contains(where: { number.matches($0) }) {
                report(.unbackedNumber, "A written number has no source.", item.id)
            } else if let first = backing.first, !backing.contains(where: { $0.status == stat.status }),
                      isSurer(stat.status, than: first.status) || isSurer(first.status, than: stat.status) {
                report(.statusMismatch, "A drawn figure and its source disagree on how sure it is.", item.id)
            }
        }
    }

    static func isSurer(_ status: FactStatus, than other: FactStatus) -> Bool { rank(status) > rank(other) }

    private static func rank(_ status: FactStatus) -> Int {
        switch status {
        case .hypothetical: 0
        case .estimate: 1
        case .claimed: 2
        case .prototype: 3
        case .real: 4
        }
    }
}

// MARK: - The sheet

/// Which drawings are on the sheet, beat by beat, by the rule of `BoardCompiler`: when the sheet is
/// full, the drawing made longest ago that this beat does not mention leaves, and never comes back.
/// The compiler may also retire one early for lack of room, which depends on geometry and is not
/// modelled here.
struct ShowSheet {
    /// Every id ever drawn.
    private(set) var drawn: Set<String> = []
    private var order: [(id: String, beat: Int)] = []
    private var beatNumber = 0

    var visible: Set<String> { Set(order.map(\.id)) }

    /// Draws the new items of `beat`. `crowded` holds those that found the sheet full of drawings the
    /// beat still needs; with `refusing`, they are left off.
    @discardableResult
    mutating func add(_ beat: BoardBeat, refusing: Bool = false) -> (crowded: Set<String>, refused: Set<String>) {
        let items = Array(beat.items.prefix(ShowLimits.items))
        let relations = Array(beat.relations.prefix(ShowLimits.relations))
        var needed = Set<String>(items.map(\.id))
        for relation in relations {
            needed.insert(relation.from)
            needed.insert(relation.to)
        }
        for label in beat.labels.prefix(ShowLimits.labels) { needed.insert(label.target) }
        for item in items { if let host = item.at?.item { needed.insert(host) } }
        for move in beat.moves.prefix(ShowLimits.moves) { needed.insert(move.target) }

        var seen = Set<String>()
        var fresh: [BoardItem] = items.filter { seen.insert($0.id).inserted && !drawn.contains($0.id) }
        if beat.layout == .forces {
            // The compiler draws the body being pushed or pulled first, which decides what is oldest later.
            let targets = Set(relations.filter { $0.kind.isForce }.map(\.to))
            fresh = fresh.filter { targets.contains($0.id) } + fresh.filter { !targets.contains($0.id) }
        }

        var crowded = Set<String>()
        for item in fresh {
            while order.count >= ShowLint.maxVisibleItems {
                guard let oldest = order.firstIndex(where: { $0.beat < beatNumber && !needed.contains($0.id) })
                else { break }
                order.remove(at: oldest)
            }
            if order.count >= ShowLint.maxVisibleItems {
                crowded.insert(item.id)
                if refusing { continue }
            }
            order.append((item.id, beatNumber))
            drawn.insert(item.id)
        }
        beatNumber += 1
        return (crowded, refusing ? crowded : [])
    }
}

// MARK: - Numbers

/// Finds the numbers in a sentence, written as digits or as English or French words.
enum ShowNumbers {
    struct Number: Equatable {
        var value: Double
        /// The number before "million" or "billion".
        var mantissa: Double
        var decimals: Int
        var scale: String?

        /// True when the claim holds this number, to the precision it was said with.
        func matches(_ claim: FactClaim) -> Bool {
            if Self.close(value, claim.value, decimals: scale == nil ? decimals : 0) { return true }
            guard let scale, ShowLint.fold(claim.unit).contains(scale) else { return false }
            return Self.close(mantissa, claim.value, decimals: decimals)
        }

        private static func close(_ said: Double, _ held: Double, decimals: Int) -> Bool {
            var step = 1.0
            for _ in 0..<min(decimals, 6) { step /= 10 }
            return abs(said - abs(held)) <= max(step / 2, abs(held) * 0.005)
        }
    }

    private static let small: [String: Double] = [
        "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
        "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16, "seventeen": 17,
        "eighteen": 18, "nineteen": 19, "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60,
        "seventy": 70, "eighty": 80, "ninety": 90,
    ]
    private static let smallFrench: [String: Double] = [
        "deux": 2, "trois": 3, "quatre": 4, "cinq": 5, "six": 6, "sept": 7, "huit": 8, "neuf": 9, "dix": 10,
        "onze": 11, "douze": 12, "treize": 13, "quatorze": 14, "quinze": 15, "seize": 16, "vingt": 20, "vingts": 20,
        "trente": 30, "quarante": 40, "cinquante": 50, "soixante": 60,
    ]
    private static let scales: [String: (Double, String?)] = [
        "hundred": (100, nil), "cent": (100, nil), "thousand": (1000, nil), "mille": (1000, nil),
        "million": (1e6, "million"), "millions": (1e6, "million"), "billion": (1e9, "billion"),
        "milliard": (1e9, "milliard"), "milliards": (1e9, "milliard"),
    ]

    static func find(_ text: String, language: String) -> [Number] {
        let french = language.lowercased().hasPrefix("fr")
        let characters = Array(text.prefix(ShowLimits.say))
        var found: [Number] = []
        var current: Number?
        var index = 0

        func flush() {
            if let number = current { found.append(number) }
            current = nil
        }

        while index < characters.count {
            let character = characters[index]
            if character.isASCII, character.isNumber {
                flush()
                let start = index
                let read = digits(characters, &index, french: french)
                // "CO2" and "3D" are names, not figures.
                let namedBefore = start > 0 && characters[start - 1].isLetter
                let suffix = String(characters[index..<min(characters.count, index + 1)])
                if namedBefore || suffix == "D" { continue }
                current = read
            } else if character.isLetter {
                let start = index
                while index < characters.count, characters[index].isLetter { index += 1 }
                if index < characters.count, characters[index].isASCII, characters[index].isNumber {
                    while index < characters.count, characters[index].isLetter || characters[index].isNumber { index += 1 }
                    flush()
                    continue
                }
                let word = String(characters[start..<index]).lowercased()
                take(word, french: french, into: &current, found: &found)
            } else {
                if character != " " && character != "-" && character != "\u{00A0}" && character != "\u{202F}" { flush() }
                index += 1
            }
        }
        flush()
        return found
    }

    private static func take(_ word: String, french: Bool, into current: inout Number?, found: inout [Number]) {
        let table = french ? smallFrench : small
        if let value = table[word] {
            if var number = current, number.scale == nil {
                if french, value == 20, number.value.truncatingRemainder(dividingBy: 100) == 4 {
                    number.value += 76
                } else if number.value >= 20, value < number.value, number.value.truncatingRemainder(dividingBy: 10) == 0 || french {
                    number.value += value
                } else {
                    found.append(number)
                    number = Number(value: value, mantissa: value, decimals: 0, scale: nil)
                }
                number.mantissa = number.value
                current = number
            } else {
                if let number = current { found.append(number) }
                current = Number(value: value, mantissa: value, decimals: 0, scale: nil)
            }
        } else if let (factor, name) = scales[word], current != nil || word != "cent" {
            // A bare "a million" still states a figure; bare plurals ("millions of") do not.
            if current == nil, word.hasSuffix("s") { return }
            var number = current ?? Number(value: 1, mantissa: 1, decimals: 0, scale: nil)
            number.mantissa = number.value
            number.value *= factor
            number.scale = name ?? number.scale
            current = number
        } else if !(current != nil && (word == "and" || word == "et")) {
            if let number = current { found.append(number) }
            current = nil
        }
    }

    private static func digits(_ characters: [Character], _ index: inout Int, french: Bool) -> Number {
        func isDigit(_ at: Int) -> Bool {
            at < characters.count && characters[at].isASCII && characters[at].isNumber
        }
        func threeDigits(after at: Int) -> Bool {
            isDigit(at + 1) && isDigit(at + 2) && isDigit(at + 3) && !isDigit(at + 4)
        }
        var whole = ""
        var fraction = ""
        var inFraction = false
        while index < characters.count {
            let character = characters[index]
            if isDigit(index) {
                if inFraction { fraction.append(character) } else { whole.append(character) }
            } else if !inFraction, french, [" ", "\u{00A0}", "\u{202F}"].contains(character), threeDigits(after: index) {
                // French thousands separator.
            } else if !inFraction, !french, character == ",", threeDigits(after: index) {
                // English thousands separator.
            } else if !inFraction, character == "." || character == ",", isDigit(index + 1) {
                inFraction = true
            } else {
                break
            }
            index += 1
        }
        let value = Double(fraction.isEmpty ? whole : whole + "." + fraction) ?? .greatestFiniteMagnitude
        return Number(value: value, mantissa: value, decimals: fraction.count, scale: nil)
    }
}

// MARK: - Arithmetic

/// Recomputes a claim's expression: numbers, + - * / ^ and brackets only.
enum ShowArithmetic {
    static func agrees(_ expression: String, with claim: FactClaim) -> Bool {
        guard let result = evaluate(expression) else { return false }
        let tolerance: Double = claim.status == .estimate ? 0.05 : 0.015
        return abs(result - claim.value) <= max(1e-9, abs(claim.value) * tolerance)
    }

    static func evaluate(_ expression: String) -> Double? {
        guard expression.count <= ShowLimits.expression else { return nil }
        let cleaned = expression.replacingOccurrences(of: "×", with: "*").replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "−", with: "-")
        var reader = Reader(bytes: cleaned.utf8.filter { $0 != 32 })
        guard let value = reader.sum(depth: 0), reader.index == reader.bytes.count, value.isFinite else { return nil }
        return value
    }

    private struct Reader {
        let bytes: [UInt8]
        var index = 0

        mutating func eat(_ character: Character) -> Bool {
            guard index < bytes.count, bytes[index] == character.asciiValue else { return false }
            index += 1
            return true
        }

        mutating func sum(depth: Int) -> Double? {
            guard depth < 16, var value = product(depth: depth) else { return nil }
            while true {
                if eat("+") {
                    guard let next = product(depth: depth) else { return nil }
                    value += next
                } else if eat("-") {
                    guard let next = product(depth: depth) else { return nil }
                    value -= next
                } else {
                    return value
                }
            }
        }

        mutating func product(depth: Int) -> Double? {
            guard var value = power(depth: depth) else { return nil }
            while true {
                if eat("*") {
                    guard let next = power(depth: depth) else { return nil }
                    value *= next
                } else if eat("/") {
                    guard let next = power(depth: depth), next != 0 else { return nil }
                    value /= next
                } else {
                    return value
                }
            }
        }

        mutating func power(depth: Int) -> Double? {
            guard depth < 16, let base = unit(depth: depth) else { return nil }
            guard eat("^") else { return base }
            guard let exponent = power(depth: depth + 1) else { return nil }
            return pow(base, exponent)
        }

        mutating func unit(depth: Int) -> Double? {
            if eat("-") { return unit(depth: depth + 1).map { -$0 } }
            if depth >= 16 { return nil }
            if eat("(") {
                guard let value = sum(depth: depth + 1), eat(")") else { return nil }
                return value
            }
            let start = index
            while index < bytes.count, (bytes[index] >= 48 && bytes[index] <= 57) || bytes[index] == 46 { index += 1 }
            return Double(String(decoding: bytes[start..<index], as: UTF8.self))
        }
    }
}
