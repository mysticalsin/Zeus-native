import Foundation

/// A curated board and the facts behind it. It plays with no model and no network.
public struct BuiltinBoard: Equatable, Sendable, Identifiable {
    public var id: String
    public var script: BoardScript
    public var card: FactCard

    public init(id: String, script: BoardScript, card: FactCard) {
        self.id = id
        self.script = script
        self.card = card
    }
}

/// The boards people see first, in English and French.
public enum BuiltinBoards {
    private static let checkedOn = "2026-12-22"

    public static func all(language: String) -> [BuiltinBoard] {
        let french = language.lowercased().hasPrefix("fr")
        return [tesla(french), sky(french), photosynthesis(french), compound(french)]
    }

    /// The board for a topic, decided by plain word rules. Nil when none fits.
    public static func match(topic: String, language: String) -> BuiltinBoard? {
        guard topic.utf8.count <= 300 else { return nil }
        let folded = ShowLint.fold(topic)
        let words = Set(folded.split { !$0.isLetter && !$0.isNumber }.map(String.init))
        func has(_ any: [String]) -> Bool { any.contains { words.contains($0) } }
        let french = language.lowercased().hasPrefix("fr")

        if has(["tesla", "roadster"]), has(["fly", "flies", "flying", "flight", "hover", "hovers", "voler", "vole", "volante", "vol"]) {
            return tesla(french)
        }
        if has(["sky", "ciel"]), has(["blue", "bleu"]) { return sky(french) }
        if has(["photosynthesis", "photosynthese"]) { return photosynthesis(french) }
        if folded.contains("compound interest") || folded.contains("interets composes")
            || folded.contains("interet compose") {
            return compound(french)
        }
        return nil
    }

    /// What a deposit becomes when each year's interest earns interest too.
    public static func compoundValue(principal: Double, rate: Double, years: Int) -> Double {
        principal * pow(1 + rate, Double(min(200, max(0, years))))
    }

    // MARK: - Building blocks

    private static func art(_ id: String, _ glyph: String, _ name: String, _ role: BoardRole = .neutral,
                            _ status: FactStatus = .real, at word: String? = nil,
                            on: BoardAttachment? = nil) -> BoardItem {
        BoardItem(id: id, ink: .glyph(glyph), name: name, role: role, status: status, anchorWord: word, at: on)
    }

    private static func put(_ host: String, _ part: String, _ place: BoardPlace) -> BoardAttachment {
        BoardAttachment(item: host, part: part, place: place)
    }

    private static func sketch(_ id: String, _ path: String, _ name: String, at word: String? = nil) -> BoardItem {
        BoardItem(id: id, ink: .path(path), name: name, anchorWord: word)
    }

    private static func tag(_ target: String, _ text: String, at word: String? = nil, part: String? = nil) -> BoardLabel {
        BoardLabel(target: target, text: text, anchorWord: word, part: part)
    }

    private static func move(_ target: String, _ kind: BoardMoveKind, part: String? = nil,
                             at word: String? = nil) -> BoardMove {
        BoardMove(target: target, kind: kind, part: part, anchorWord: word)
    }

    private static func arrow(_ kind: BoardRelationKind, _ from: String, _ to: String, at word: String? = nil) -> BoardRelation {
        BoardRelation(kind: kind, from: from, to: to, anchorWord: word)
    }

    private static func fact(_ value: Double, _ unit: String, _ status: FactStatus, _ source: String,
                             expression: String? = nil, asOf: String? = nil) -> FactClaim {
        FactClaim(value: value, unit: unit, status: status, asOf: asOf, source: source, expression: expression)
    }

    // MARK: - Tesla

    private static let press = "Aviation Week, NBC News, Electrek, Space.com"

    private static func teslaCard(_ french: Bool) -> FactCard {
        let claims: [FactClaim] = [
            fact(2026, "year", .prototype, press, asOf: "2026-10-15"),
            fact(10, "thrusters", .prototype, "Tesla engineering chief, via press", asOf: "2026-10"),
            fact(250, "kg", .prototype, "Tesla engineering chief, via press", asOf: "2026-10"),
            fact(600, "L", .prototype, "Tesla engineering chief, via press", asOf: "2026-10"),
            fact(80, "kN", .claimed, "Company claim, via press", asOf: "2026-10"),
            fact(2, "t", .estimate, "Estimate, weight not published"),
            fact(20, "kN", .estimate, "Estimate, weight not published"),
            fact(2028, "year", .claimed, "Targeted production, reported"),
        ]
        let notes: [String] = [
            "2026-10-15, McGregor, Texas: an uncrewed next-generation Roadster prototype made brief jumps, not sustained hover (reported).",
            "Reports disagree on how it left the ground (vertical jump or curved ramp). Do not state it.",
            "Ten cold-gas thrusters fed by about 600 litres, about 250 kg, of compressed air, not nitrogen (reported).",
            "Fans suck the car DOWN onto the road for grip and work against lift (company claim).",
            "Weight is not published: about 2 tonnes is an Estimate. Tank pressure is not published: never state it.",
            "Hover time, by estimate only: under 10 seconds.",
            "No Tesla on sale can fly. Production targeted around 2028; the Rocket version is not road approved (reported).",
        ]
        return FactCard(id: "tesla-fly", question: french ? "Comment une Tesla peut-elle voler ?" : "How can a Tesla fly?",
                        checkedOn: checkedOn, claims: claims, notes: notes, forbiddenUnits: ["bar", "psi", "mpa", "kpa"],
                        downwardOnly: ["suction", "aspir", "ventilateur"])
    }

    private static func tesla(_ french: Bool) -> BuiltinBoard {
        let card = teslaCard(french)
        let beats: [BoardBeat] = [teslaOpener(french), teslaBalloon(french), teslaTank(french),
                                  teslaForces(french), teslaFans(french), teslaEnd(french)]
        let title = french ? "Lancer de l'air vers le bas peut soulever une voiture, un instant"
            : "Throwing air down can lift a car, briefly"
        let script = BoardScript(title: title, subtitle: card.question, language: french ? "fr" : "en", beats: beats)
        return BuiltinBoard(id: "tesla-fly", script: script, card: card)
    }

    private static func teslaOpener(_ french: Bool) -> BoardBeat {
        let say = french
            ? "Aucune Tesla en vente ne vole. Mais en octobre 2026, un prototype de Roadster, sans personne à bord, a fait de petits bonds, aidé par des jets d'air comprimé vers le bas."
            : "No Tesla you can buy flies. But in October 2026, a Roadster prototype with nobody aboard made short hops, helped by blasting compressed air downwards."
        let car = art("car", ShowGlyphs.sportsCar, french ? "Prototype de Roadster" : "Roadster prototype",
                      .neutral, .prototype, at: french ? "prototype" : "Roadster")
        let label = tag("car", french ? "un petit bond, sans conducteur" : "a short hop, nobody aboard",
                        at: french ? "bonds" : "hops")
        return BoardBeat(id: "answer", say: say, layout: .hero, items: [car], labels: [label],
                         facts: [fact(2026, "year", .prototype, press, asOf: "2026-10-15")],
                         moves: [move("car", .rise, at: french ? "bonds" : "hops")])
    }

    private static func teslaBalloon(_ french: Bool) -> BoardBeat {
        let say = french
            ? "Lâchez un ballon gonflé sans le nouer : il file. L'air s'échappe d'un côté, le ballon est poussé de l'autre. Voilà toute l'astuce."
            : "Let go of a blown-up balloon and it shoots away. Air rushes out of one end, so the balloon is shoved the other way. That is the whole trick."
        let balloon = art("balloon", ShowGlyphs.balloon, french ? "Un ballon qui se dégonfle" : "A balloon letting go of its air",
                          at: french ? "ballon" : "balloon")
        let labels: [BoardLabel] = [
            tag("thrust", french ? "le ballon monte" : "balloon goes up", at: french ? "poussé" : "shoved"),
            tag("balloon", french ? "l'air sort en bas" : "air rushes out", at: french ? "air" : "Air", part: "mouth"),
        ]
        return BoardBeat(id: "balloon", say: say, layout: .hero, items: [balloon],
                         relations: [arrow(.pushesUp, "thrust", "balloon", at: french ? "poussé" : "shoved")],
                         labels: labels, moves: [move("balloon", .stream, part: "mouth", at: french ? "air" : "Air")])
    }

    private static func teslaTank(_ french: Bool) -> BoardBeat {
        let say = french
            ? "La voiture emporte environ 250 kilos d'air comprimé, qui alimente 10 tuyères. Rien ne brûle : c'est une fusée qui marche à l'air froid."
            : "The car carries about 250 kilograms of squeezed air to feed 10 nozzles. Nothing burns. It is a rocket that runs on cold air."
        let word = french ? "tuyères" : "nozzles"
        let tank = art("tank", ShowGlyphs.airTank, french ? "Réservoirs d'air comprimé" : "Compressed air tanks",
                       .flow, .prototype, at: "air", on: put("car", "cabin", .inside))
        let front = art("jets", ShowGlyphs.thrusterNozzle, french ? "Tuyères à air froid" : "Cold air nozzles",
                        .flow, .prototype, at: word, on: put("car", "underFront", .under))
        let rear = art("rearJets", ShowGlyphs.thrusterNozzle, french ? "Tuyères arrière" : "Rear nozzles",
                       .flow, .prototype, at: word, on: put("car", "underRear", .under))
        let labels: [BoardLabel] = [
            tag("tank", french ? "réservoirs d'air comprimé" : "squeezed air tanks", at: "air"),
            tag("jets", french ? "10 tuyères, air vers le bas" : "10 nozzles blast air down", at: "10"),
        ]
        let facts: [FactClaim] = [
            fact(250, "kg", .prototype, "Tesla engineering chief, via press", asOf: "2026-10"),
            fact(10, "thrusters", .prototype, "Tesla engineering chief, via press", asOf: "2026-10"),
        ]
        return BoardBeat(id: "air", say: say, layout: .cutaway, items: [tank, front, rear],
                         relations: [arrow(.flowsTo, "tank", "jets", at: french ? "alimente" : "feed"),
                                     arrow(.flowsTo, "tank", "rearJets", at: french ? "alimente" : "feed")],
                         labels: labels, facts: facts,
                         moves: [move("jets", .stream, at: word), move("rearJets", .stream, at: word)])
    }

    private static func teslaForces(_ french: Bool) -> BoardBeat {
        let say = french
            ? "La voiture pèse environ 2 tonnes, selon mon estimation. Pour flotter, les jets doivent la pousser vers le haut aussi fort : près de 20 kilonewtons, sans relâche."
            : "The car weighs about two tonnes, by my estimate. To hover, the jets must push just as hard the other way: roughly 20 kilonewtons, second after second."
        let relations: [BoardRelation] = [
            arrow(.pullsDown, "gravity", "car", at: french ? "pèse" : "weighs"),
            arrow(.pushesUp, "jets", "car", at: french ? "pousser" : "push"),
        ]
        let labels: [BoardLabel] = [
            tag("gravity", french ? "poids : 2 t (estimation)" : "weight: 2 t (estimate)", at: french ? "2" : "two"),
            tag("jets", french ? "poussée : environ 20 kN" : "lift: about 20 kN", at: "20"),
        ]
        let facts: [FactClaim] = [
            fact(2, "t", .estimate, "Estimate, weight not published"),
            fact(20, "kN", .estimate, "2 t times gravity", expression: "2000*9.81/1000"),
        ]
        return BoardBeat(id: "weight", say: say, layout: .forces, relations: relations, labels: labels, facts: facts,
                         moves: [move("balloon", .vanish), move("jets", .stream), move("rearJets", .stream)])
    }

    private static func teslaFans(_ french: Bool) -> BoardBeat {
        let say = french
            ? "Surprise : la voiture a aussi des ventilateurs qui font l'inverse. Ils l'aspirent vers la route pour l'adhérence, et luttent donc contre l'envol."
            : "Surprise: the car also has fans that do the opposite. They suck it down onto the road for grip, so they work against flying."
        let fans = art("fan", ShowGlyphs.fan, french ? "Ventilateurs qui aspirent vers le bas" : "Suction fans, pulling down",
                       .force, .claimed, at: french ? "ventilateurs" : "fans", on: put("car", "rear", .inside))
        return BoardBeat(id: "fans", say: say, layout: .forces, items: [fans],
                         relations: [arrow(.pullsDown, "fan", "car", at: french ? "aspirent" : "suck")],
                         labels: [tag("fan", french ? "aspirée vers le BAS" : "fans suck it DOWN",
                                      at: french ? "route" : "road")])
    }

    private static func teslaEnd(_ french: Bool) -> BoardBeat {
        let say = french
            ? "À retenir : on jette de l'air vers le bas et on monte, mais seulement tant qu'il reste de l'air. Selon mon estimation, moins de 10 secondes."
            : "Remember this: throw air down and you go up, but only while the air lasts. By my estimate, that is under 10 seconds of hovering."
        let stat = StatSpec(value: 10, unit: "s", caption: french ? "de vol, au plus" : "of hovering at most",
                            status: .estimate)
        let time = BoardItem(id: "time", ink: .stat(stat), name: french ? "Moins de 10 secondes" : "Under 10 seconds",
                             role: .energy, status: .estimate, anchorWord: "10")
        let facts: [FactClaim] = [
            fact(10, "s", .estimate, "Upper bound from the estimate below"),
            fact(7.5, "s", .estimate, "250 kg at about 600 m/s against 20 kN", expression: "250/(20000/600)"),
        ]
        return BoardBeat(id: "remember", say: say, layout: .hero, items: [time],
                         relations: [arrow(.pushesUp, "jets", "car")],
                         labels: [tag("car", french ? "Air en bas, voiture en haut" : "Air goes down, car goes up",
                                      at: french ? "monte" : "up")],
                         facts: facts, moves: [move("tank", .vanish), move("fan", .vanish),
                                               move("jets", .stream), move("rearJets", .stream)])
    }

    // MARK: - Blue sky

    private static let optics = "Rayleigh scattering, standard optics"

    private static func sky(_ french: Bool) -> BuiltinBoard {
        let card = FactCard(id: "sky-blue", question: french ? "Pourquoi le ciel est-il bleu ?" : "Why is the sky blue?",
                            checkedOn: checkedOn,
                            claims: [fact(5.9, "times", .real, optics, expression: "(700/450)^4")],
                            notes: ["Rayleigh scattering goes as one over wavelength to the fourth power."])
        let beats: [BoardBeat] = [skyAnswer(french), skyMix(french), skyMolecules(french), skyRatio(french),
                                  skyViolet(french), skySunset(french), skyMoon(french)]
        let title = french ? "L'air éparpille la lumière bleue dans tout le ciel" : "Air throws blue light all over the sky"
        let script = BoardScript(title: title, subtitle: card.question, language: french ? "fr" : "en", beats: beats)
        return BuiltinBoard(id: "sky-blue", script: script, card: card)
    }

    private static func skyAnswer(_ french: Bool) -> BoardBeat {
        let say = french
            ? "Le ciel est bleu parce que l'air renvoie la lumière bleue dans tous les sens, bien plus que la rouge. Elle vous arrive de partout au-dessus."
            : "The sky is blue because air bounces blue light around far more than red. That bounced light reaches you from every direction overhead."
        let sun = art("sun", ShowGlyphs.sun, french ? "Le Soleil" : "The Sun", .energy, at: french ? "lumière" : "light")
        let air = art("air", ShowGlyphs.atmosphere, french ? "La couche d'air" : "The layer of air", .flow, at: "air")
        return BoardBeat(id: "answer", say: say, layout: .hero, items: [air, sun],
                         relations: [arrow(.flowsTo, "sun", "air")],
                         labels: [tag("air", french ? "l'air renvoie le bleu partout" : "air bounces blue everywhere",
                                      at: "air")],
                         moves: [move("air", .scatter, at: french ? "bleue" : "blue")])
    }

    private static func skyMix(_ french: Bool) -> BoardBeat {
        let say = french
            ? "La lumière du Soleil paraît blanche, mais elle mélange toutes les couleurs. Une goutte de pluie le montre : elle l'étale en arc-en-ciel."
            : "Sunlight looks white, but it is every colour mixed together. A raindrop shows this: it fans the white light out into a rainbow."
        return BoardBeat(id: "mix", say: say, layout: .rays,
                         labels: [tag("sun", french ? "blanc = toutes les couleurs" : "white = every colour",
                                      at: french ? "blanche" : "white")])
    }

    private static func skyMolecules(_ french: Bool) -> BoardBeat {
        let say = french
            ? "Les molécules d'air sont minuscules à côté d'une onde de lumière. Si petites, elles bousculent bien plus les ondes courtes, bleues, que les longues, rouges."
            : "Air molecules are tiny next to a wave of light. Things that small knock short blue waves around much harder than long red ones."
        let molecule = art("molecule", ShowGlyphs.o2, french ? "Une molécule d'air" : "An air molecule", .flow,
                           at: french ? "molécules" : "molecules", on: put("air", "lower", .inside))
        return BoardBeat(id: "size", say: say, layout: .rays, items: [molecule],
                         labels: [tag("molecule", french ? "molécule d'air, minuscule" : "tiny air molecule")],
                         moves: [move("molecule", .scatter, at: french ? "bleues" : "blue")])
    }

    private static func skyRatio(_ french: Bool) -> BoardBeat {
        let say = french
            ? "Le bleu est diffusé environ six fois plus que le rouge. On appelle cela la diffusion de Rayleigh : plus l'onde est courte, plus elle rebondit."
            : "Blue gets scattered about six times more than red. Scientists call this Rayleigh scattering: the shorter the wave, the wilder the bounce."
        let stat = StatSpec(value: 6, unit: french ? "fois" : "times",
                            caption: french ? "plus de bleu que de rouge" : "more blue than red")
        let ratio = BoardItem(id: "ratio", ink: .stat(stat), name: french ? "Environ six fois" : "About six times",
                              role: .energy, anchorWord: "six")
        return BoardBeat(id: "ratio", say: say, layout: .compare, items: [ratio],
                         facts: [fact(5.9, "times", .real, optics, expression: "(700/450)^4")],
                         moves: [move("air", .scatter)])
    }

    private static func skyViolet(_ french: Bool) -> BoardBeat {
        let say = french
            ? "Surprise : le violet est encore plus diffusé. Mais le Soleil en envoie moins, et vos yeux voient bien mieux le bleu. Alors le bleu gagne."
            : "Surprise: violet scatters even more. But sunlight carries less of it, and your eyes are far better at seeing blue, so blue wins."
        var eye = art("eye", ShowGlyphs.eye, french ? "Votre œil" : "Your eye", at: french ? "yeux" : "eyes")
        eye.level = 0.76
        return BoardBeat(id: "violet", say: say, layout: .flow, items: [eye],
                         relations: [arrow(.flowsTo, "air", "eye")],
                         labels: [tag("eye", french ? "l'œil préfère le bleu" : "eyes like blue best")])
    }

    private static func skySunset(_ french: Bool) -> BoardBeat {
        let say = french
            ? "Au coucher du Soleil, la lumière traverse bien plus d'air. Le bleu est éparpillé en route, et il vous reste les rouges et les oranges."
            : "At sunset, light crosses far more air. The blue is scattered away before it reaches you, leaving you the reds and oranges."
        var low = art("lowSun", ShowGlyphs.sun, french ? "Le Soleil du soir" : "The evening Sun", .energy,
                      at: french ? "coucher" : "sunset")
        low.level = 0.76
        return BoardBeat(id: "sunset", say: say, layout: .rays, items: [low],
                         relations: [BoardRelation(kind: .flowsTo, from: "lowSun", to: "eye",
                                                   anchorWord: french ? "traverse" : "crosses", role: .force)],
                         labels: [tag("eye", french ? "le soir : long trajet, rouge" : "evening: long path, red",
                                      at: french ? "rouges" : "reds")],
                         moves: [move("sun", .vanish)])
    }

    private static func skyMoon(_ french: Bool) -> BoardBeat {
        let say = french
            ? "À retenir : le ciel bleu, c'est de la lumière qui a fait un détour. L'air éparpille le bleu, qui vous arrive alors de tous les côtés."
            : "Remember: a blue sky is sunlight that took a detour. The air scatters the blue, so it reaches your eyes from every direction."
        return BoardBeat(id: "remember", say: say, layout: .compare,
                         labels: [tag("air", french ? "l'air éparpille le bleu" : "air scatters blue",
                                      at: french ? "bleu" : "blue")],
                         moves: [move("air", .scatter)])
    }

    // MARK: - Photosynthesis

    private static let biology = "Photosynthesis equation, standard biology"

    private static func photosynthesis(_ french: Bool) -> BuiltinBoard {
        let card = FactCard(id: "photosynthesis",
                            question: french ? "Comment marche la photosynthèse ?" : "How does photosynthesis work?",
                            checkedOn: checkedOn, claims: [fact(6, "molecules", .real, biology)],
                            notes: ["6 CO2 + 6 H2O + light gives 1 glucose + 6 O2. The released oxygen comes from water."])
        let beats: [BoardBeat] = [leafAnswer(french), leafWater(french), leafAir(french), leafLight(french),
                                  leafSugar(french), leafEnd(french)]
        let title = french ? "Les plantes se construisent surtout avec de l'air" : "Plants build themselves mostly out of air"
        let script = BoardScript(title: title, subtitle: card.question, language: french ? "fr" : "en", beats: beats)
        return BuiltinBoard(id: "photosynthesis", script: script, card: card)
    }

    private static func leafAnswer(_ french: Bool) -> BoardBeat {
        let say = french
            ? "Une plante fabrique sa nourriture avec de la lumière, de l'eau et de l'air. La surprise : le bois sec d'un arbre vient surtout de l'air, pas du sol."
            : "A plant makes its own food from light, water and air. Here is the surprise: a tree's dry wood comes mostly from that air, not from the soil."
        let leaf = art("leaf", ShowGlyphs.leaf, french ? "Une feuille" : "A leaf", at: french ? "plante" : "plant")
        let sun = art("sun", ShowGlyphs.sun, french ? "Le Soleil" : "The Sun", .energy, at: french ? "lumière" : "light")
        return BoardBeat(id: "answer", say: say, layout: .hero, items: [leaf, sun],
                         relations: [arrow(.flowsTo, "sun", "leaf")],
                         labels: [tag("sun", french ? "lumière" : "light"),
                                  tag("leaf", french ? "la feuille : une cuisine" : "the leaf is a kitchen")])
    }

    private static func leafWater(_ french: Bool) -> BoardBeat {
        let say = french
            ? "Les racines puisent l'eau dans le sol et la font monter jusqu'aux feuilles, un peu comme lorsqu'on boit avec une paille."
            : "Roots pull water out of the ground and send it up to the leaves, rather like you sipping a drink through a straw."
        let water = art("water", ShowGlyphs.waterDrop, french ? "L'eau du sol" : "Water from the soil", .flow,
                        at: french ? "eau" : "water")
        return BoardBeat(id: "water", say: say, layout: .flow, items: [water],
                         relations: [arrow(.flowsTo, "water", "leaf")],
                         labels: [tag("water", french ? "eau des racines" : "water from roots")])
    }

    private static func leafAir(_ french: Bool) -> BoardBeat {
        let say = french
            ? "Sous chaque feuille, de tout petits pores laissent entrer le dioxyde de carbone. C'est le gaz que vous rejetez en expirant."
            : "Tiny pores, mostly under each leaf, let carbon dioxide in. It is the very gas you breathe out."
        let gas = art("co2", ShowGlyphs.co2, french ? "Dioxyde de carbone" : "Carbon dioxide", .flow,
                      at: french ? "dioxyde" : "carbon")
        return BoardBeat(id: "gas", say: say, layout: .flow, items: [gas],
                         relations: [arrow(.flowsTo, "co2", "leaf")],
                         labels: [tag("co2", french ? "CO2 pris à l'air" : "CO2 from the air")])
    }

    private static func leafLight(_ french: Bool) -> BoardBeat {
        let say = french
            ? "Un pigment vert, la chlorophylle, attrape la lumière et s'en sert pour casser l'eau. L'oxygène en trop repart dans l'air que vous respirez."
            : "A green pigment called chlorophyll catches sunlight and uses that energy to split water apart. The spare oxygen drifts into the air you breathe."
        let oxygen = art("o2", ShowGlyphs.o2, french ? "Oxygène" : "Oxygen", .flow, at: french ? "oxygène" : "oxygen")
        return BoardBeat(id: "light", say: say, layout: .cycle, items: [oxygen],
                         relations: [arrow(.flowsTo, "leaf", "o2")],
                         labels: [tag("leaf", french ? "la chlorophylle capte la lumière" : "chlorophyll catches light",
                                      part: "surface"),
                                  tag("o2", french ? "l'oxygène sort" : "oxygen goes out")],
                         moves: [move("leaf", .pulse)])
    }

    private static func leafSugar(_ french: Bool) -> BoardBeat {
        let say = french
            ? "La plante assemble ensuite ces morceaux en sucre. Il faut 6 molécules de dioxyde de carbone et 6 d'eau pour en faire une seule de glucose."
            : "The plant then stitches the pieces into sugar. It takes 6 molecules of carbon dioxide and 6 of water to build just a single glucose."
        let sugar = art("sugar", ShowGlyphs.glucose, french ? "Glucose, un sucre" : "Glucose, a sugar", .energy,
                        at: french ? "sucre" : "sugar")
        return BoardBeat(id: "sugar", say: say, layout: .cycle, items: [sugar],
                         relations: [arrow(.flowsTo, "leaf", "sugar")],
                         labels: [tag("sugar", french ? "6 CO2 + 6 eau = 1 sucre" : "6 CO2 + 6 water = 1 sugar", at: "6")],
                         facts: [fact(6, "molecules", .real, biology), fact(1, "molecule", .real, biology)])
    }

    private static func leafEnd(_ french: Bool) -> BoardBeat {
        let say = french
            ? "Ce sucre est le carburant d'aujourd'hui et le bois de demain. À retenir : un arbre, c'est surtout de l'air et de l'eau mis en boîte par la lumière."
            : "That sugar is fuel today and wood tomorrow. Remember: a tree is mostly air and water, packed together using sunlight."
        let tree = art("tree", ShowGlyphs.tree, french ? "Un arbre" : "A tree", at: french ? "arbre" : "tree")
        return BoardBeat(id: "remember", say: say, layout: .cycle, items: [tree],
                         relations: [arrow(.flowsTo, "leaf", "tree", at: french ? "bois" : "wood")],
                         labels: [tag("tree", french ? "bois : surtout de l'air" : "wood: mostly air")])
    }

    // MARK: - Compound interest

    private static let sums = "Arithmetic on an example rate"
    private static let deposit: Double = 1000
    private static let rate: Double = 0.07

    private static func grown(_ years: Int) -> Double {
        compoundValue(principal: deposit, rate: rate, years: years).rounded()
    }

    private static func simple(_ years: Int) -> Double { deposit + deposit * rate * Double(years) }

    private static func money(_ value: Double, _ french: Bool) -> String {
        let whole = Int(min(1e12, max(0, value.rounded())))
        guard whole >= 1000 else { return String(whole) }
        let rest = String(1000 + whole % 1000).dropFirst()
        return String(whole / 1000) + (french ? " " : ",") + rest
    }

    private static func sum(_ value: Double, _ french: Bool, _ expression: String? = nil) -> FactClaim {
        fact(value, french ? "euros" : "dollars", .hypothetical, sums, expression: expression)
    }

    private static func compound(_ french: Bool) -> BuiltinBoard {
        let card = FactCard(id: "compound-interest",
                            question: french ? "Qu'est-ce que les intérêts composés ?" : "What is compound interest?",
                            checkedOn: checkedOn,
                            notes: ["Compound value is principal times (1 + rate) to the power of years."])
        let beats: [BoardBeat] = [coinsAnswer(french), coinsFirstYear(french), coinsLater(french), coinsThirty(french),
                                  coinsSurprise(french), coinsShortcut(french), coinsEnd(french)]
        let title = french ? "Les intérêts qui rapportent des intérêts font boule de neige"
            : "Interest that earns interest snowballs"
        let script = BoardScript(title: title, subtitle: card.question, language: french ? "fr" : "en", beats: beats)
        return BuiltinBoard(id: "compound-interest", script: script, card: card)
    }

    private static func coinsAnswer(_ french: Bool) -> BoardBeat {
        let say = french
            ? "Avec les intérêts composés, vos intérêts rapportent à leur tour des intérêts. C'est petit au début, puis cela grossit comme une boule de neige."
            : "Compound interest means your interest starts earning interest too. It is small at first, then swells like a snowball rolling downhill."
        let curve = PlotSeries(name: french ? "composés" : "compound", role: .energy,
                               samples: (0...6).map { PlotSample(x: Double($0 * 5), y: grown($0 * 5)) })
        let flat = PlotSeries(name: french ? "simples" : "simple",
                              samples: (0...6).map { PlotSample(x: Double($0 * 5), y: simple($0 * 5)) })
        let plot = PlotSpec(kind: .line, xLabel: french ? "années" : "years", yLabel: french ? "euros" : "dollars",
                            series: [curve, flat])
        let item = BoardItem(id: "curve", ink: .plot(plot), name: french ? "La courbe qui s'envole" : "The curve taking off",
                             role: .energy, status: .hypothetical, anchorWord: french ? "intérêts" : "interest",
                             premise: french ? "7 %" : "7%")
        let ball = art("ball", ShowGlyphs.snowball, french ? "Une boule de neige" : "A snowball",
                       at: french ? "boule" : "snowball")
        let facts: [FactClaim] = [fact(7, "percent", .hypothetical, sums)]
        return BoardBeat(id: "answer", say: say, layout: .hero, items: [item, ball],
                         labels: [tag("ball", french ? "elle grossit en roulant" : "it grows as it rolls")],
                         facts: facts, moves: [move("ball", .pulse, at: french ? "boule" : "snowball"),
                                               BoardMove(target: "curve", kind: .reveal, upTo: 10)])
    }

    private static func coinsFirstYear(_ french: Bool) -> BoardBeat {
        let start = money(deposit, french), first = money(deposit * rate, french)
        let next = money(deposit * (1 + rate), french)
        let say = french
            ? "Placez \(start) euros à 7 pour cent par an, un taux d'exemple. La première année rapporte \(first) euros. La suivante, vous touchez des intérêts sur \(next)."
            : "Put \(start) dollars away at 7 percent a year, an example rate. The first year earns \(first) dollars. Next year, you earn on \(next)."
        let coins = art("coins", ShowGlyphs.coinStack, french ? "Une pile de pièces" : "A stack of coins", .energy,
                        at: french ? "Placez" : "Put")
        let facts: [FactClaim] = [
            sum(deposit, french),
            fact(7, "percent", .hypothetical, sums),
            sum(70, french, "1000*0.07"),
            sum(1070, french, "1000*1.07"),
        ]
        return BoardBeat(id: "first", say: say, layout: .flow, items: [coins],
                         relations: [arrow(.flowsTo, "coins", "curve")],
                         labels: [tag("coins", french ? "départ : \(start), à 7 %" : "start: \(start) at 7%", at: "7")],
                         facts: facts, moves: [BoardMove(target: "curve", kind: .reveal, upTo: 10)])
    }

    private static func coinsLater(_ french: Bool) -> BoardBeat {
        let ten = money(grown(10), french), twenty = money(grown(20), french)
        let say = french
            ? "Au bout de 10 ans, vous avez environ \(ten) euros. Au bout de 20, environ \(twenty). La somme double presque, encore et encore."
            : "After 10 years you have about \(ten) dollars. After 20, about \(twenty). The money keeps very nearly doubling, again and again."
        let facts: [FactClaim] = [
            fact(10, "years", .hypothetical, sums), fact(20, "years", .hypothetical, sums),
            sum(grown(10), french, "1000*1.07^10"), sum(grown(20), french, "1000*1.07^20"),
        ]
        let line = french ? "composés" : "compound"
        return BoardBeat(id: "later", say: say, layout: .plot,
                         labels: [BoardLabel(target: "curve", text: ten, anchorWord: ten, part: line, x: 10),
                                  BoardLabel(target: "curve", text: twenty, anchorWord: twenty, part: line, x: 20)],
                         facts: facts, moves: [BoardMove(target: "curve", kind: .reveal, anchorWord: ten, upTo: 20)])
    }

    private static func coinsThirty(_ french: Bool) -> BoardBeat {
        let total = money(grown(30), french), flat = money(simple(30), french)
        let say = french
            ? "Après 30 ans, on atteint environ \(total) euros. Si seuls les \(money(deposit, french)) euros de départ rapportaient, vous n'en auriez que \(flat)."
            : "After 30 years it reaches about \(total) dollars. If only your first deposit ever earned interest, you would have just \(flat)."
        let facts: [FactClaim] = [
            fact(30, "years", .hypothetical, sums), sum(deposit, french),
            sum(grown(30), french, "1000*1.07^30"), sum(simple(30), french, "1000+1000*0.07*30"),
        ]
        return BoardBeat(id: "thirty", say: say, layout: .compare,
                         labels: [BoardLabel(target: "curve", text: total, anchorWord: total,
                                             part: french ? "composés" : "compound", x: 30),
                                  BoardLabel(target: "curve", text: flat, anchorWord: flat,
                                             part: french ? "simples" : "simple", x: 30)],
                         facts: facts, moves: [BoardMove(target: "curve", kind: .reveal, upTo: 30)])
    }

    private static func coinsSurprise(_ french: Bool) -> BoardBeat {
        let say = french
            ? "La surprise est à la fin : les 10 dernières années ajoutent plus d'argent que les 20 premières réunies."
            : "The surprise is at the end: the final 10 years add more money than the first 20 years did altogether."
        let facts: [FactClaim] = [fact(10, "years", .hypothetical, sums), fact(20, "years", .hypothetical, sums)]
        return BoardBeat(id: "surprise", say: say, layout: .plot,
                         labels: [tag("curve", french ? "les 10 dernières années font le plus" : "the last 10 years add the most",
                                      at: french ? "fin" : "end")],
                         facts: facts)
    }

    private static func coinsShortcut(_ french: Bool) -> BoardBeat {
        let say = french
            ? "Un raccourci pratique : divisez 72 par le taux pour deviner le temps qu'il faut pour doubler. À 7 pour cent, environ 10 ans."
            : "A handy shortcut: divide 72 by your interest rate to guess how long doubling takes. At 7 percent, that is roughly 10 years."
        let facts: [FactClaim] = [
            fact(72, "rule", .real, "Rule of 72"),
            fact(7, "percent", .hypothetical, sums),
            fact(10, "years", .estimate, "Rule of 72", expression: "72/7"),
        ]
        return BoardBeat(id: "rule", say: say, layout: .compare,
                         labels: [tag("coins", french ? "72 ÷ 7 : environ 10 ans" : "72 ÷ 7: about 10 years", at: "72")],
                         facts: facts)
    }

    private static func coinsEnd(_ french: Bool) -> BoardBeat {
        let say = french
            ? "À retenir : le temps compte plus qu'on ne croit. Commencez tôt, et méfiez-vous, car les dettes grossissent exactement de la même façon."
            : "Remember: time matters more than you think. Start early, and watch out, because debt snowballs in exactly the same way."
        return BoardBeat(id: "remember", say: say, layout: .hero,
                         labels: [tag("ball", french ? "les dettes aussi font boule" : "debt snowballs too",
                                      at: french ? "dettes" : "debt")],
                         moves: [move("ball", .pulse)])
    }
}
