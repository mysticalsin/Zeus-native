import Foundation

/// Decides, with fixed word rules and no model call, whether a request asks for a "show".
///
/// `nil` means "not a show": the turn carries on exactly as it did before. When unsure the answer
/// is `nil`.
///
/// Confidence is the fixed score of the rule that matched, never a model estimate:
///
///     0.95  control of the show on screen
///     0.90  build a page; explicit explain, teach, showcase, visualise, draw or 3D asks
///     0.85  how and why questions, refinements of the show on screen
///     0.75  comparisons
///     0.70  "what is" questions
///     0.65  "show me X" and "tell me about X"
///
/// Requests longer than `longRequestWords` lose 0.15. A score below `threshold` returns `nil`.
public enum ShowIntentClassifier {
    /// Scores below this are not shows.
    public static let threshold = 0.6
    static let maxCharacters = 400
    static let maxWords = 60
    static let longRequestWords = 25

    /// Classifies `text`. `active` is the stage of the show on screen, or `nil` when there is none;
    /// `.refine` and `.control` are only returned when it is set.
    public static func classify(_ text: String, active: ShowStageKind?) -> ShowIntent? {
        guard text.utf8.count <= maxCharacters * 4, text.count <= maxCharacters else { return nil }
        var request = Request(text)
        guard !request.tokens.isEmpty, request.tokens.count <= maxWords else { return nil }
        request.stripFiller()
        guard !request.tokens.isEmpty else { return nil }

        if let stage = active {
            if let found = control(request, stage: stage) { return found }
            if let found = refine(request, stage: stage) { return found }
        }
        if let found = build(request) { return found }
        return explain(request)
    }
}

// MARK: - Words

extension ShowIntentClassifier {
    struct Token {
        /// Lower case, accents folded, apostrophes removed.
        let word: String
        /// Position in the token stream before any filler was dropped.
        let position: Int
        let range: Range<String.Index>
    }

    struct Request {
        let source: String
        var tokens: [Token]
        /// Every word as heard, before filler was dropped.
        let heard: [String]

        init(_ raw: String) {
            source = raw.replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "\u{2018}", with: "'")
            tokens = ShowIntentClassifier.tokenize(source)
            heard = tokens.map(\.word)
        }

        var words: [String] { tokens.map(\.word) }

        /// The words from `start` on, in the person's own spelling.
        func said(from start: Int, to end: Int? = nil) -> String {
            let upper = min(end ?? tokens.count, tokens.count)
            guard start >= 0, start < upper else { return "" }
            var out = ""
            for index in start..<upper {
                let token = tokens[index]
                if index > start {
                    let previous = tokens[index - 1]
                    if previous.position + 1 == token.position {
                        out += source[previous.range.upperBound..<token.range.lowerBound]
                    } else {
                        out += " "
                    }
                }
                out += source[token.range]
            }
            return out
        }

        mutating func stripFiller() {
            tokens.removeAll { ShowIntentClassifier.hesitations.contains($0.word) }
            var index = 0
            while index < tokens.count {
                if let length = ShowIntentClassifier.match(ShowIntentClassifier.asides, words, at: index) {
                    tokens.removeSubrange(index..<(index + length))
                } else {
                    index += 1
                }
            }
            var changed = true
            while changed, !tokens.isEmpty {
                changed = false
                if let length = ShowIntentClassifier.match(ShowIntentClassifier.leadingFiller, words, at: 0), length < tokens.count {
                    tokens.removeFirst(length); changed = true
                }
                // "tell me how ..." is the question that follows.
                if tokens.count > 2, words.starts(with: ["tell", "me"]), ["how", "why", "what"].contains(words[2]) {
                    tokens.removeFirst(2); changed = true
                }
                if let length = ShowIntentClassifier.suffix(ShowIntentClassifier.trailingFiller, words), length < tokens.count {
                    // "a page about Zeus" is about Zeus; "slower, Zeus" is addressed to it.
                    let before = words[words.count - length - 1]
                    if words.last == "zeus", ShowIntentClassifier.names.contains(before) { continue }
                    tokens.removeLast(length); changed = true
                }
            }
        }
    }

    static func tokenize(_ text: String) -> [Token] {
        var tokens: [Token] = []
        var start: String.Index?
        var index = text.startIndex
        func close(_ end: String.Index) {
            guard let lower = start else { return }
            start = nil
            append(text, lower..<end, to: &tokens)
        }
        while index < text.endIndex {
            let character = text[index]
            let next = text.index(after: index)
            var inside = character.isLetter || character.isNumber || character == "'"
            // "main.swift" and "2.5" stay whole.
            if character == ".", start != nil, next < text.endIndex, text[next].isLetter || text[next].isNumber { inside = true }
            if inside {
                if start == nil { start = index }
            } else {
                close(index)
            }
            index = next
        }
        close(text.endIndex)
        return tokens
    }

    private static func append(_ text: String, _ range: Range<String.Index>, to tokens: inout [Token]) {
        var lower = range.lowerBound, upper = range.upperBound
        while lower < upper, text[lower] == "'" { lower = text.index(after: lower) }
        while lower < upper, text[text.index(before: upper)] == "'" { upper = text.index(before: upper) }
        guard lower < upper else { return }
        let word = String(text[lower..<upper]).lowercased().folding(options: [.diacriticInsensitive], locale: nil)
        func add(_ value: String, _ span: Range<String.Index>) {
            tokens.append(Token(word: value, position: tokens.count, range: span))
        }
        // French elision: "l'histoire" is "l" and "histoire".
        if let quote = word.firstIndex(of: "'"), let cut = text[lower..<upper].firstIndex(of: "'") {
            let head = String(word[..<quote])
            let tail = String(word[word.index(after: quote)...])
            let after = text.index(after: cut)
            if elisions.contains(head), !tail.isEmpty {
                add(head, lower..<cut)
                add(tail.replacingOccurrences(of: "'", with: ""), after..<upper)
                return
            }
            if tail == "s", questionWords.contains(head) {
                add(head, lower..<cut)
                add("is", after..<upper)
                return
            }
        }
        // The recogniser often drops the apostrophe.
        if word == "whats" || word == "hows" || word == "cest" {
            let split = text.index(lower, offsetBy: word == "cest" ? 1 : word.count - 1)
            add(word == "cest" ? "c" : String(word.dropLast()), lower..<split)
            add(word == "cest" ? "est" : "is", split..<upper)
            return
        }
        add(word.replacingOccurrences(of: "'", with: ""), lower..<upper)
    }

    static func set(_ list: String) -> Set<String> {
        Set(list.split(separator: " ").map(String.init))
    }

    /// Phrases separated by "|", longest first so the longest match wins.
    static func phrases(_ list: String) -> [[String]] {
        let split: [[String]] = list.split(separator: "|").map { $0.split(separator: " ").map(String.init) }
        return split.sorted { $0.count > $1.count }
    }

    /// The length of the first phrase found at `index`.
    static func match(_ list: [[String]], _ words: [String], at index: Int) -> Int? {
        for phrase in list where index + phrase.count <= words.count {
            if words[index..<(index + phrase.count)].elementsEqual(phrase) { return phrase.count }
        }
        return nil
    }

    static func suffix(_ list: [[String]], _ words: [String]) -> Int? {
        for phrase in list where phrase.count <= words.count {
            if words.suffix(phrase.count).elementsEqual(phrase) { return phrase.count }
        }
        return nil
    }

    static func contains(_ list: [[String]], _ words: [String]) -> Bool {
        words.indices.contains { match(list, words, at: $0) != nil }
    }

    private static let elisions = set("l d j m t s n c qu")
    private static let questionWords = set("what how where who why it that there")

    static let names = set("in on at into inside for to with of from about the a how does is dans sur pour de le la")
    static let hesitations = set("um uh umm uhm erm euh heu hmm")
    static let asides = phrases("lets say|let s say|disons|like i m five|like im five|like i am five")
    static let leadingFiller = phrases("""
        hey zeus|hey|hi|hello|yo|zeus|okay|ok|so|now|well|like|alright|all right|actually|basically|just|maybe|please|\
        can you|could you|would you|will you|can we|could we|go ahead and|i want you to|i d like you to|id like you to|\
        i would like you to|i need you to|i want to know|i d like to know|id like to know|i want to understand|i was wondering|\
        i wonder|do you know|you know|help me understand|salut|coucou|alors|bon|donc|dis moi|dis|est ce que tu peux|est ce que vous pouvez|\
        tu peux|peux tu|pouvez vous|vous pouvez|j aimerais que tu|je voudrais que tu|j aimerais savoir|je voudrais savoir|\
        je veux savoir|je voudrais comprendre|j aimerais comprendre|je veux comprendre|je me demande|s il te plait|s il vous plait|stp|svp
        """)
    static let trailingFiller = phrases("""
        please|thanks|thank you|zeus|for me|right now|now|okay|ok|s il te plait|s il vous plait|stp|svp|merci|pour moi|\
        like i am five|like im five|like i m five|like i am 5|like im 5|in simple terms|in simple words|simply|\
        en termes simples|simplement|a bit|a little|a little bit|un peu
        """)
}

// MARK: - Shared checks

extension ShowIntentClassifier {
    static func result(_ verb: ShowVerb, _ stage: ShowStageKind, _ topic: String, french: Bool,
                       fresh: Bool = false, score: Double, request: Request, control: ShowControl? = nil) -> ShowIntent? {
        let cleaned = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        let confidence: Double = request.tokens.count > longRequestWords ? score - 0.15 : score
        guard !cleaned.isEmpty, confidence >= threshold else { return nil }
        return ShowIntent(verb: verb, stage: stage, topic: String(cleaned.prefix(ShowLimits.topic)),
                          language: french ? "fr" : "en", needsFreshFacts: fresh, confidence: confidence, control: control)
    }

    private static let frenchMarkers = set("""
        le la les un une des du est et pourquoi comment quoi moi explique montre dessine sur pour avec dans plus encore \
        ferme reprends enregistre suivant retour pause ajoute mets fais cree si zoome enleve retire
        """)

    static func looksFrench(_ words: [String]) -> Bool {
        words.contains { frenchMarkers.contains($0) }
    }

    /// Words that move with time, so a model's memory of them may be old.
    static func needsFreshFacts(_ words: [String]) -> Bool {
        if words.contains(where: { freshWords.contains($0) }) { return true }
        if contains(freshPhrases, words) { return true }
        for (index, word) in words.enumerated() where word == "current" {
            let previous = index > 0 ? words[index - 1] : ""
            if index + 1 < words.count, !currentIsPhysics.contains(previous), words[index + 1] != "flows" { return true }
        }
        return false
    }

    private static let freshWords = set("""
        latest newest recent recently currently nowadays price prices cost costs stock president presidents ceo mayor election \
        elections champion champions news 2025 2026 2027 actuel actuelle actuels actuelles actuellement dernier derniere \
        derniers dernieres recents recente prix cout president presidente maire elections nouvelles
        """)
    private static let freshPhrases = phrases("this year|cette annee|prime minister|premier ministre|en ce moment|these days")
    private static let currentIsPhysics = set("electric electrical direct alternating ocean eddy induced a")

    // MARK: Vetoes

    /// Subjects that belong to other parts of Zeus: the calendar, messages, the weather, timers.
    private static let errandWords = set("""
        weather meteo forecast calendar calendrier agenda reminder reminders rappel rappels meeting meetings reunion reunions \
        email emails mail mails inbox message messages sms texto textos appointment appointments rendez schedule planning \
        timer timers alarm alarms alarme minuteur todo todos today tonight tomorrow yesterday demain hier aujourdhui playlist
        """)
    private static let errandPhrases = phrases("""
        last night|last week|next week|this morning|this afternoon|this evening|this week|ce soir|ce matin|what time|\
        quelle heure|to do list|semaine prochaine|an event|a task|a note|a todo
        """)
    private static let strongApps = set("""
        safari chrome firefox outlook excel powerpoint keynote xcode photoshop figma vscode obsidian whatsapp gmail spotify \
        finder slack sharepoint onedrive iterm jira macos
        """)
    private static let weakApps = set("""
        preview apercu mail word pages numbers notes calendar messages teams zoom terminal cursor notion settings reminders \
        music photos maps zeus
        """)
    private static let appPrepositions = set("in on with inside using dans sur avec")
    private static let codeWords = set("""
        bug bugs error errors erreur erreurs exception traceback stacktrace warning crash crashes crashed crashing codebase \
        repo repository commit failing failed broken plante deployment localhost
        """)
    private static let codePhrases = phrases("""
        stack trace|pull request|merge conflict|not working|ne marche pas|ne fonctionne pas|marche pas|fonctionne pas|\
        the code|le code|the deploy|in the project|in the app|dans le projet|dans l application|wont open|wont load|wont start|\
        won t open|wont connect|the build|the tests
        """)
    private static let fileExtensions = set("swift py js ts tsx jsx json md txt yml yaml sh rb go rs java kt c cpp h html css pdf docx xlsx csv")
    private static let devices = set("""
        mac macbook imac laptop computer pc phone iphone ipad wifi internet network server app browser printer bluetooth \
        fan fans keyboard mouse airpods connection ordinateur ordi reseau connexion imprimante serveur application website
        """)
    private static let symptoms = set("""
        slow lent lente lag lagging laggy frozen freeze freezing down broken hot loud noisy dying drain draining stuck offline \
        disconnected failing crashing bloque panne chaud rame disconnecting
        """)
    /// Vetoed only after "the", "le" and friends: "the report" is Tony's, "a smart contract" is a topic.
    private static let pointedNouns = set("""
        button bouton menu toolbar icon sidebar dialog popup checkbox dropdown window fenetre tab onglet screen ecran desktop \
        bureau folder dossier file fichier files fichiers clipboard screenshot selection link lien document doc pdf report \
        rapport contract contrat deck slide slides diapo diapos spreadsheet tableur email invoice facture proposal ticket thread \
        notes article attachment transcript recording chat conversation paragraph paragraphe sentence phrase section spec \
        budget agenda project projet account accounts pipeline dashboard deal bid roadmap sprint backlog numbers pricing team chart
        """)
    /// Figures and people from work: the answer is in Tony's own tools, not in a drawing.
    private static let officeWords = set("revenue sales unhappy quarterly client clients customer customers")
    private static let determiners = set("the this that these those le la les l ce cet cette ces")
    private static let reported = set("said says told sent wrote meant mentioned asked cancel cancelled canceled replied envoye ecrit repondu")
    private static let possessives = set("my mine our ours your yours mon ma mes notre nos ton ta tes votre vos")

    /// "project Falcon", "account Northwind": a marker followed by a name is Tony's own work.
    private static let privateMarkers = set("project projet account compte deal client affaire")
    /// Words that follow a marker in general talk, so they are not names.
    private static let notNames = set("""
        management manager managers planning plan lifecycle risk risks scope charter finance financing accounting server side \
        model architecture flow flows abstraction takeover structure type types cycle method methodology of is are and or with \
        works work for to in on a an the de du des est et ou avec pour bancaire courant tenu rebours
        """)
    private static let indefinite = set("a an un une")

    private static func namesPrivateWork(_ words: [String]) -> Bool {
        for index in words.indices.dropLast() where privateMarkers.contains(words[index]) {
            if index > 0, indefinite.contains(words[index - 1]) { continue }
            if !notNames.contains(words[index + 1]) { return true }
        }
        return false
    }

    /// Vetoes that hold for every explain, showcase and refine request.
    private static func isAnotherJob(_ words: [String]) -> Bool {
        if words.contains(where: { errandWords.contains($0) || strongApps.contains($0) || codeWords.contains($0) || officeWords.contains($0) }) { return true }
        if contains(errandPhrases, words) || contains(codePhrases, words) || namesPrivateWork(words) { return true }
        var device = false, symptom = false
        for (index, word) in words.enumerated() {
            if devices.contains(word) { device = true }
            if symptoms.contains(word) { symptom = true }
            if index > 0, weakApps.contains(word), appPrepositions.contains(words[index - 1]) { return true }
            if let dot = word.lastIndex(of: "."), fileExtensions.contains(String(word[word.index(after: dot)...])) { return true }
            if pointedNouns.contains(word) {
                // "the report" and "the blue button", but not "the file system".
                // "the org chart" and "the Smith account" have a word in between.
                let near = words[max(0, index - 2)..<index]
                if near.contains(where: { determiners.contains($0) }), index + 1 >= words.count || words[index + 1] != "system" { return true }
            }
            if word == "function" || word == "method" || word == "class" {
                let near = words[max(0, index - 3)..<index]
                if near.contains("the"), index + 1 >= words.count || words[index + 1] != "of" { return true }
            }
        }
        return device && symptom
    }

    /// Personal words and references to what is on screen or was said.
    private static let personal = set("""
        i im ive id my mine myself our ours ourselves your yours yourself you youre he she him his her hers this these here that \
        selected highlighted je j moi mon ma mes notre nos ton ta tes votre vos tu toi vous ici ca cela ce cet cette ces celui celle
        """)

    static func hasPersonalOrScreenReference(_ words: [String]) -> Bool {
        for (index, word) in words.enumerated() {
            let next = index + 1 < words.count ? words[index + 1] : ""
            if word == "this", next == "year" { continue }
            if word == "cette", next == "annee" { continue }
            if personal.contains(word) || reported.contains(word) { return true }
            if word == "dit", index > 0 { return true }
        }
        return contains(screenPhrases, words)
    }

    private static let screenPhrases = phrases("on screen|on the screen|a l ecran|the second one|the first one|the other one|the last one")

    private static let empty = set("""
        a an the is are was were it its that this thing things stuff work works working how why what do does did of to more again \
        one ones two something anything everything up new going on happening happen happens le la les un une ca cela marche \
        fonctionne l d de du des s c chose truc exactly actually then me so first second last next other same part bit detail \
        all them these those about in out be can could would will get got there here quoi comment pourquoi est sont il elle and or \
        et ou with without come mean sense right wrong good bad well
        """)

    /// True when at least one word names something.
    static func hasSubject<S: Sequence>(_ words: S) -> Bool where S.Element == String {
        words.contains { !empty.contains($0) && ($0.count > 1 || $0.first?.isNumber == true) }
    }
}

// MARK: - Generic "you" and "I"

extension ShowIntentClassifier {
    /// Things done in software: "what happens when you delete a file" is a how-to, not a show.
    private static let inAppVerbs = set("""
        click clicks tap press delete export save drag select install uninstall restart update format paste copy type scroll \
        swipe download upload rename merge commit push tell ask say read \
        clique cliques supprime exporte installe enregistre copie colle telecharge selectionne appuie tape renomme
        """)
    /// What "how do you get ..." may name for "you" to mean anyone.
    private static let conditions = set("""
        sunburn sunburned sunburnt tan cold flu fever hiccups goosebumps cavity cavities headache migraine sick tired dizzy drunk \
        bruise blister cramp cramps rash allergy allergies infection hangover jetlag acne dandruff vertigo nosebleed \
        rhume grippe fievre hoquet carie caries ampoule crampe malade allergie
        """)
    private static let catching = set("get catch develop become attrape prend devient")
    private static let bodyParts = set("breath body brain heart muscles blood skin eyes ears stomach lungs")
    private static let whatHappens = phrases("what happens when|what happens if|que se passe t il quand|que se passe t il si|qu est ce qui se passe quand")
    private static let whereAmI = phrases("""
        where i am|where im|where i m|where i am going|where im going|where i m going|where we are|how fast i am going|\
        how fast im going|how fast i m going|which way i am facing|which way im facing|ou je suis|ou je vais|ou nous sommes
        """)
    private static let sensingThings = set("""
        a an the le la les un une gps phone phones smartphone smartwatch watch satellite satellites google compass radar
        """)

    /// `rest` without a "you" that means anyone or an "I" that any device could be asked about.
    private static func withoutGenericPeople(_ rest: [String], after lead: [String], kind: Lead.Kind) -> [String] {
        var out = rest
        if match(whatHappens, lead, at: 0) != nil {
            let subject = out.first ?? ""
            if ["you", "youre", "on"].contains(subject) {
                // Empty means "not a show": French "on" is otherwise no personal word.
                if out.contains(where: { inAppVerbs.contains($0) }) { return [] }
                out.removeFirst()
                if let index = out.firstIndex(of: "your"), index + 1 < out.count, bodyParts.contains(out[index + 1]) {
                    out.remove(at: index)
                }
            }
        } else if kind == .how || kind == .why || kind == .frenchHow {
            let index = out.first == "do" ? 1 : 0
            if index + 1 < out.count, out[index] == "you" || out[index] == "on", catching.contains(out[index + 1]),
               out.contains(where: { conditions.contains($0) }) {
                out.remove(at: index)
            }
        }
        // "how does gps know where i am": the subject is a thing, so "I" is whoever carries it.
        let subject = out.first == "how" ? out.dropFirst().first : out.first
        if let subject, sensingThings.contains(subject) {
            for start in out.indices {
                guard let length = match(whereAmI, out, at: start) else { continue }
                out.removeSubrange(start..<(start + length))
                break
            }
        }
        return out
    }

    /// "why did Sarah not reply to me" and "pourquoi Paul ne m'a pas répondu" are about people, not a mechanism.
    private static func involvesSpeaker(_ rest: [String]) -> Bool {
        for (index, word) in rest.enumerated() {
            if word == "me" || word == "m" || word == "moi" { return true }
            // "the us" is a country.
            if word == "us", index == 0 || rest[index - 1] != "the" { return true }
            if word == "nous", index + 1 < rest.count, ["a", "ont", "as", "avait", "avaient"].contains(rest[index + 1]) { return true }
        }
        return false
    }
}

// MARK: - Control and refine

extension ShowIntentClassifier {
    private struct Order {
        let control: ShowControl
        let french: Bool
        let spoken: [[String]]

        init(_ control: ShowControl, french: Bool, _ list: String) {
            self.control = control
            self.french = french
            spoken = ShowIntentClassifier.phrases(list)
        }
    }

    private static let orders: [Order] = [
        Order(.pause, french: false, "pause|pause it|pause that|stop|stop it|hold on|hang on|wait|wait a second|one second|freeze"),
        Order(.resume, french: false, "resume|continue|go on|keep going|carry on|unpause|play"),
        Order(.slower, french: false, "slower|slow down|more slowly|go slower|a bit slower|a little slower|go a bit slower|go a little slower|not so fast|talk slower|speak slower|too fast|slow it down"),
        Order(.faster, french: false, "faster|speed up|go faster|a bit faster|a little faster|go a bit faster|quicker|talk faster|speak faster|too slow|speed it up"),
        Order(.replay, french: false, "replay|replay it|replay that|again|play it again|play that again|show me again|show it again|show that again|start over|from the start|from the beginning|one more time|repeat|repeat that"),
        Order(.next, french: false, "next|next one|next step|next beat|skip|skip ahead"),
        Order(.back, french: false, "back|go back|previous|previous one|previous step|back one"),
        Order(.close, french: false, "close|close it|close that|close this|close the board|close the show|dismiss|dismiss it|hide it|hide that"),
        Order(.save, french: false, "save|save it|save that|save this|save the board|save the show|save the page|keep it|keep this"),
        Order(.pause, french: true, "mets en pause|mets sur pause|arrete|arrete toi|stop la|attends|attends une seconde|une seconde"),
        Order(.resume, french: true, "reprends|reprend|continue la suite|vas y|on continue|continuez"),
        Order(.slower, french: true, "plus lentement|un peu plus lentement|un peu moins vite|moins vite|ralentis|ralenti|doucement|plus doucement|trop vite|parle plus lentement|va plus lentement"),
        Order(.faster, french: true, "plus vite|un peu plus vite|accelere|plus rapidement|trop lent|va plus vite|parle plus vite"),
        Order(.replay, french: true, "rejoue|rejoue le|rejoue la|recommence|repete|encore une fois|depuis le debut|remontre|remontre moi|revoir"),
        Order(.next, french: true, "suivant|la suite|etape suivante|passe a la suite|ensuite"),
        Order(.back, french: true, "retour|reviens|reviens en arriere|precedent|etape precedente|en arriere"),
        Order(.close, french: true, "ferme|ferme le|ferme la|ferme ca|fermer|masque le|cache le|ferme le tableau"),
        Order(.save, french: true, "enregistre|enregistre le|enregistre la|enregistre ca|sauvegarde|sauvegarde le|sauvegarde ca|garde le|garde ca"),
    ]

    /// Only a whole utterance is a control, so "close Safari" and "save my file" are not.
    static func control(_ request: Request, stage: ShowStageKind) -> ShowIntent? {
        let words = request.words
        for order in orders where order.spoken.contains(words) {
            return result(.control, stage, request.said(from: 0), french: order.french, score: 0.95,
                          request: request, control: order.control)
        }
        return nil
    }

    private static let refineLeads = phrases("""
        what if|and if|what happens if|what happens when|what about|show it|show that|show this|now show|now add|now compare|\
        zoom|focus on|add|remove|highlight|label|make it|make that|make this|make the|change the|change it|change that|turn it|\
        turn that|compare it|compare that|compare this|go deeper|dive deeper|more detail|more details|simpler|why does it|\
        why does that|why is that|how does it|how does that|in 3d|show me in 3d|show me that in 3d|draw it|sketch it|\
        explain that|explain it|show what happens
        """)
    private static let frenchRefineLeads = phrases("""
        et si|que se passe t il si|que se passe t il quand|qu arrive t il si|montre le|montre la|montre les|montre moi ca|en 3d|\
        montre moi en 3d|ajoute|enleve|retire|zoom sur|zoome|change le|change la|change les|rends le|rends la|mets le|mets la|\
        plus de details|plus simple|compare le|compare la|et pour|pourquoi ca|dessine le|dessine la|explique ca|explique le|\
        explique la
        """)
    private static let otherControls = set("louder quieter volume music musique")
    private static let needsObject = set("add remove highlight label ajoute enleve retire")

    static func refine(_ request: Request, stage: ShowStageKind) -> ShowIntent? {
        let words = request.words
        let french: Bool
        if match(frenchRefineLeads, words, at: 0) != nil {
            french = true
        } else if match(refineLeads, words, at: 0) != nil {
            french = false
        } else {
            return nil
        }
        if words.count == 1, needsObject.contains(words[0]) { return nil }
        if words.contains(where: { possessives.contains($0) || otherControls.contains($0) }) || isAnotherJob(words) { return nil }
        if contains(screenPhrases, words) { return nil }
        let target: ShowStageKind
        if stage == .page { target = .page } else { target = forcedStage(words) ?? stage }
        return result(.refine, target, request.said(from: 0), french: french,
                      fresh: needsFreshFacts(request.heard), score: 0.85, request: request)
    }
}

// MARK: - Build a page

extension ShowIntentClassifier {
    private static let buildLeads = phrases("""
        build|make|create|design|generate|put together|whip up|mock up
        """)
    private static let frenchBuildLeads = phrases("""
        cree|creez|creer|fais|faites|construis|concois|genere|prepare|monte|realise
        """)
    private static let recipients = set("me us moi nous")
    private static let articles = set("a an the un une le la new nouvelle nouveau simple quick small little nice petite petit")
    private static let pageNouns = set("page site website webpage homepage webpages sites")
    private static let pageTails = phrases("web|internet|vitrine|d accueil|de vente|perso")
    private static let objectEnds = set("for about on with that which showing featuring to in called named pour sur avec qui dedie dediee a consacre consacree")
    /// Pages that are part of a program, so asking for one is a coding task.
    private static let programPages = set("""
        settings login logout signin signup sign checkout admin dashboard preferences onboarding account profile error 404 \
        component route endpoint react nextjs vue swift swiftui django rails fault table reglages connexion inscription \
        parametres compte
        """)
    private static let programPhrases = phrases("""
        for project|for the project|for my project|in the project|in my project|to the project|to my project|in the repo|\
        in my repo|to the repo|in the app|in my app|to the app|to my app|in the codebase|dans le projet|dans mon projet|\
        dans l application|dans mon application|au projet|pour le projet|in zeus|to zeus|dans zeus
        """)
    private static let stores = set("notion confluence obsidian wiki vault word pages docs sharepoint coffre notebook notebooks carnet")

    static func build(_ request: Request) -> ShowIntent? {
        let words = request.words
        var index = 0
        let french: Bool
        if let length = match(frenchBuildLeads, words, at: 0) {
            index = length; french = true
        } else if let length = match(buildLeads, words, at: 0) {
            index = length; french = false
        } else {
            return nil
        }
        while index < words.count, recipients.contains(words[index]) { index += 1 }
        let start = index
        while index < words.count, articles.contains(words[index]) { index += 1 }

        // The thing asked for must itself be a page or site, within its first few words.
        var noun: Int?
        for position in index..<min(words.count, index + 6) {
            if pageNouns.contains(words[position]) { noun = position }
            if noun == nil, objectEnds.contains(words[position]) { break }
            if noun != nil { break }
        }
        guard let head = noun else { return nil }
        // "a page fault handler" and "a site map" are not pages; "page web" and "website for" are.
        var after = head + 1
        while after < words.count, pageNouns.contains(words[after]) { after += 1 }
        if after < words.count, !objectEnds.contains(words[after]), match(pageTails, words, at: after) == nil { return nil }

        if words.contains(where: { programPages.contains($0) || strongApps.contains($0) || codeWords.contains($0) }) { return nil }
        if words.contains(where: { $0 == "this" || $0 == "these" || $0 == "screen" || $0 == "ecran" }) { return nil }
        if words.contains(where: { $0 == "repo" || $0 == "repository" || $0 == "codebase" || $0 == "branch" }) { return nil }
        if contains(programPhrases, request.heard) { return nil }
        for position in 1..<words.count where stores.contains(words[position]) {
            // "in Notion" and "in my notebook".
            if words[max(0, position - 2)..<position].contains(where: { appPrepositions.contains($0) }) { return nil }
        }
        return result(.build, .page, request.said(from: start), french: french,
                      fresh: needsFreshFacts(request.heard), score: 0.9, request: request)
    }
}

// MARK: - Stage

extension ShowIntentClassifier {
    private static let threeD = phrases("in 3d|en 3d|3d|in three d|en trois dimensions|hologram|hologramme|as a hologram")
    private static let drawing = set("draw sketch doodle dessine dessiner esquisse croquis schema")
    private static let cutaways = phrases("cutaway|cut away|exploded view|cross section|vue eclatee|vue en coupe|en coupe")
    private static let machines = set("""
        engine engines turbine turbines turbofan motor motors gearbox gearboxes gear gears transmission differential clutch \
        piston pistons pump pumps compressor reactor refrigerator fridge carburetor alternator escapement gyroscope \
        helicopter submarine microwave microscope telescope loudspeaker piano derailleur turbocharger thruster \
        moteur moteurs reacteur turboreacteur engrenage engrenages embrayage pompe compresseur refrigerateur frigo serrure \
        helicoptere sousmarin boite
        """)
    private static let machinePhrases = phrases("""
        hard drive|hard disk|washing machine|espresso machine|sewing machine|mechanical watch|automatic watch|door lock|\
        pin tumbler|disc brake|car brake|car brakes|electrical transformer|power transformer|machine a laver|micro ondes|\
        boite de vitesses|montre mecanique|disque dur|sous marin
        """)
    /// Uses of a machine word that name no machine.
    private static let notMachines = phrases("""
        search engine|search engines|game engine|rendering engine|recommendation engine|inference engine|matching engine|\
        rules engine|physics engine|moteur de recherche|motor neuron|motor neurons|motor cortex|motor skills|boite mail|\
        boite noire|gene pump
        """)
    private static let abstractAsks = set("history histoire timeline compare comparison difference versus vs evolution invention invented invente")

    /// The stage named in the words themselves, if any.
    static func forcedStage(_ words: [String]) -> ShowStageKind? {
        if contains(threeD, words) { return .hologram }
        if words.contains(where: { drawing.contains($0) }) { return .board }
        if contains(cutaways, words) { return .hologram }
        return nil
    }

    static func stage(_ words: [String]) -> ShowStageKind {
        if let forced = forcedStage(words) { return forced }
        if words.contains(where: { abstractAsks.contains($0) }) || contains(notMachines, words) { return .board }
        // "boite" alone is a box; only the gearbox phrase counts.
        if words.contains(where: { $0 != "boite" && machines.contains($0) }) || contains(machinePhrases, words) { return .hologram }
        return .board
    }
}

// MARK: - Explain and showcase

extension ShowIntentClassifier {
    private struct Lead {
        enum Kind {
            /// "explain X": the topic is what follows.
            case command
            /// "show me X": may name a thing to look up rather than to explain.
            case show
            /// "how does X work": the topic is the whole question.
            case how
            /// "how is X made": needs a word about making or working.
            case mechanism
            case why
            case definition
            case compare
            case frenchHow
        }

        let kind: Kind
        let verb: ShowVerb
        let french: Bool
        let score: Double
        let spoken: [[String]]

        init(_ kind: Kind, french: Bool = false, _ score: Double, _ list: String) {
            self.init(kind, .explain, french: french, score, list)
        }

        init(_ kind: Kind, _ verb: ShowVerb, french: Bool = false, _ score: Double, _ list: String) {
            self.kind = kind
            self.verb = verb
            self.french = french
            self.score = score
            spoken = ShowIntentClassifier.phrases(list)
        }
    }

    private static let leads: [Lead] = [
        Lead(.command, 0.9, """
            explain|explain to me|explain me|teach me|teach me about|teach me how|break down|walk me through how|\
            walk me through why|give me a lesson on|give me a lesson about|lesson on|visualize|visualise|animate|illustrate|\
            diagram|draw|draw me|sketch|sketch me|sketch out|draw out|make a diagram of|make me a diagram of|draw a diagram of|\
            make an animation of|show me an animation of|show an animation of|show me a diagram of|3d cutaway of|\
            3d cutaway|cutaway of|cutaway view of|show me a cutaway of|show a cutaway of|exploded view of|3d model of|\
            show me a 3d model of|build a 3d model of|build an interactive model of
            """),
        Lead(.command, french: true, 0.9, """
            m expliquer|nous expliquer|explique|explique moi|explique nous|expliquez moi|expliquez|apprends moi|enseigne moi|dessine|dessine moi|\
            esquisse|esquisse moi|fais un schema de|fais moi un schema de|fais un schema du|fais moi un schema du|\
            illustre|visualise moi|anime|coupe en 3d de|coupe 3d de|vue eclatee de|vue en coupe de
            """),
        Lead(.command, .showcase, 0.9, "showcase|present|present me|give me a tour of"),
        Lead(.command, .showcase, french: true, 0.9, "presente|presente moi|presentez moi|presente nous"),
        Lead(.show, .showcase, 0.65, "show me|show us|show"),
        Lead(.show, .showcase, french: true, 0.65, "montre|montre moi|montre nous|montrez moi|fais moi voir|fais voir"),
        Lead(.show, 0.65, "tell me about"),
        Lead(.show, french: true, 0.65, "parle moi de|parle moi du|parle moi des|parle moi d"),
        Lead(.how, 0.85, "how does|how do|how can|how could|how would|how did|how come"),
        Lead(.mechanism, 0.85, "how|how is|how are|how was|how were"),
        Lead(.why, 0.85, "why|what causes|what makes|what happens when|what happens if|what happens inside|what happens during|what happens to"),
        Lead(.why, french: true, 0.85, """
            pourquoi|que se passe t il quand|que se passe t il si|qu est ce qui cause|qu est ce qui provoque|qu est ce qui fait que|\
            qu est ce qui se passe quand
            """),
        Lead(.definition, 0.7, "what is|what are|what exactly is|what exactly are"),
        Lead(.definition, french: true, 0.7, """
            c est quoi|qu est ce que|qu est ce qu|qu est ce que c est que|qu est ce que c est qu|qu est ce qu est|\
            en quoi consiste|a quoi sert
            """),
        Lead(.compare, 0.75, "compare|what is the difference between|what is the difference in|difference between|explain the difference between"),
        Lead(.compare, french: true, 0.75, """
            compare|quelle est la difference entre|c est quoi la difference entre|difference entre|la difference entre
            """),
        Lead(.frenchHow, french: true, 0.85, "comment ca marche|comment ca fonctionne|comment"),
    ]

    private static let howToInfinitives = set("""
        faire dire exporter installer desinstaller supprimer effacer creer changer modifier ouvrir fermer envoyer partager copier \
        coller enregistrer sauvegarder configurer activer desactiver ajouter imprimer convertir telecharger trouver mettre reparer \
        regler utiliser compresser signer renommer annuler connecter obtenir cuisiner reserver
        """)
    private static let notFrenchHow = set("va vas allez tu je on puis peux pouvez t vous appelle dit")
    private static let mechanismCues = set("""
        made make built build powered designed propelled generated stored cooled heated lifted routed encrypted transmitted \
        produced created formed manufactured mined recycled fly flying hover work working operate function able measured \
        processed refined grown extracted
        """)
    private static let attributes = set("""
        time date day price cost name capital population meaning definition synonym age height score password number address \
        value status best answer word spelling temperature percentage sum total email phone deadline plan point next latest last \
        first rest other update problem issue matter fastest nearest closest quickest shortest
        """)
    private static let amounts = set("much many long old far often big about are is i we")
    private static let notThings = set("for on in at going happening wrong next new left up playing due")
    private static let opinions = set("good best better some ideas recommend recommendation favorite favourite worth")
    /// Things "show me" looks up or opens instead of explaining.
    private static let lookups = set("""
        time date news activity recent score price prices list tasks photos pictures picture images image videos video map directions route \
        menu dock notifications notification windows apps app battery history results result files file folder options \
        option details latest way nearest restaurants restaurant flights flight hotels hotel money \
        actualites nouvelles images photo videos carte itineraire liste heure date resultats fichiers historique \
        volume brightness settings preferences downloads music songs reglages luminosite musique telechargements
        """)
    private static let pronounSubjects = set("it that this they these those he she ca cela nothing everything something anyone nobody so")

    static func explain(_ heard: Request) -> ShowIntent? {
        var request = heard
        // "how a jet engine works explain": the verb said last.
        if request.tokens.count > 2, request.words.last == "explain", ["how", "why", "history"].contains(request.words[0]) {
            request.tokens.removeLast()
        }
        let words = request.words
        var best: (lead: Lead, length: Int)?
        for lead in leads {
            guard let length = match(lead.spoken, words, at: 0) else { continue }
            if best == nil || length > best!.length { best = (lead, length) }
        }
        guard let found = best else {
            if heard.words.last == "explain", words.first == "history", hasSubject(words.dropFirst()),
               !hasPersonalOrScreenReference(words), !isAnotherJob(words) {
                return result(.explain, .board, request.said(from: 0), french: false, score: 0.85, request: request)
            }
            return suffixAsk(request)
        }
        var lead = found.lead
        var start = found.length
        // "walk me through how elections work" keeps its "how".
        if lead.kind == .command, start > 1, ["how", "why"].contains(words[start - 1]) { start -= 1 }
        var french = lead.french
        // "compare" reads the same in both languages.
        if lead.kind == .compare, !french { french = looksFrench(Array(words.dropFirst(start))) }

        // "show me how X works" and "montre-moi comment X" are explanations.
        if lead.kind == .show || lead.kind == .command, start < words.count,
           ["how", "why", "comment", "pourquoi"].contains(words[start]) {
            lead = Lead(.command, lead.verb == .showcase && lead.kind == .show ? .explain : lead.verb, french: french, 0.9, "")
        }
        guard start < words.count else { return nil }
        var rest = withoutGenericPeople(Array(words[start...]), after: Array(words[..<start]), kind: lead.kind)
        guard !rest.isEmpty else { return nil }

        let asksHowOrWhy: Bool
        switch lead.kind {
        case .how, .mechanism, .why, .frenchHow: asksHowOrWhy = true
        case .command, .show, .definition, .compare: asksHowOrWhy = ["how", "why", "comment", "pourquoi"].contains(rest[0])
        }
        if asksHowOrWhy, involvesSpeaker(rest) { return nil }

        if rest.first == "to" || rest.starts(with: ["how", "to"]) || rest.starts(with: ["comment", "faire"]) { return nil }
        if rest.starts(with: ["comment"]), rest.count > 1, howToInfinitives.contains(rest[1]) { return nil }

        switch lead.kind {
        case .command, .compare:
            break
        case .show:
            if rest.contains(where: { lookups.contains($0) }), !contains(phrases("history of|histoire de|histoire du|histoire des|evolution of"), rest) { return nil }
            if ["me", "us", "it", "up", "what", "where", "who", "which", "when"].contains(rest[0]) { return nil }
        case .how:
            guard rest.count >= 2, !pronounSubjects.contains(rest[0]), rest[0] != "i", rest[0] != "we" else { return nil }
            if ["go", "going", "doing", "look", "looking", "feel", "feeling"].contains(rest[rest.count - 1]) { return nil }
        case .mechanism:
            // Bare "how rainbows are formed" counts; "how many are made" and "how about" do not.
            guard !pronounSubjects.contains(rest[0]), !amounts.contains(rest[0]),
                  rest.contains(where: { mechanismCues.contains($0) || $0 == "works" }) else { return nil }
        case .why:
            guard rest[0] != "not" else { return nil }
            let auxiliaries: Set<String> = ["is", "are", "do", "does", "did", "can", "cant", "was", "were", "would", "will", "wont", "has", "have"]
            let subject = auxiliaries.contains(rest[0]) && rest.count > 1 ? rest[1] : rest[0]
            if pronounSubjects.contains(subject) { return nil }
            // "why do we dream" is a question about people; "why did we lose" is about us.
            if subject == "we", rest[0] != "do", rest[0] != "cant" { return nil }
        case .definition:
            if rest.contains(where: { $0.first?.isNumber == true }), rest.count > 1 { return nil }
            if rest.contains(where: { opinions.contains($0) }) { return nil }
            // "what is for dinner" and "what is on tonight" ask about now, not about a thing.
            if notThings.contains(rest[0]) || rest.last == "doing" { return nil }
            if ["the", "la", "le"].contains(rest[0]), rest.count > 1, attributes.contains(rest[1]) { return nil }
            if rest.count <= 2, rest.contains(where: { attributes.contains($0) }) { return nil }
        case .frenchHow:
            if notFrenchHow.contains(rest[0]) || howToInfinitives.contains(rest[0]) { return nil }
        }

        // Inversion in "comment une Tesla peut-elle voler" and filler after the verb are not references.
        if lead.kind == .why || lead.kind == .definition || lead.kind == .frenchHow || lead.kind == .how {
            if rest.first == "ca" || rest.first == "cela" { return nil }
        }
        // "comment ça marche" inside a topic is not a pointer at the screen.
        rest = withoutFrenchWorks(rest)
        if hasPersonalOrScreenReference(rest) || isAnotherJob(words) { return nil }
        if rest.contains("we") || rest.contains("us") {
            if lead.kind != .why && lead.kind != .how { return nil }
        }
        guard hasSubject(rest) else { return nil }
        if lead.kind == .compare, rest.filter({ !empty.contains($0) }).count < 2 { return nil }
        // "draw a circle around it" marks the screen.
        if contains(phrases("circle around|arrow to|around it|under it|underline"), words) { return nil }

        let wholeQuestion: Bool
        switch lead.kind {
        case .how, .mechanism, .why, .frenchHow: wholeQuestion = true
        case .command, .show, .definition, .compare: wholeQuestion = false
        }
        if wholeQuestion { start = 0 }
        // Keep the drawing or 3D words in view for the stage, wherever they were said.
        return result(lead.verb, stage(words), request.said(from: start), french: french,
                      fresh: needsFreshFacts(request.heard), score: lead.score, request: request)
    }

    private static func withoutFrenchWorks(_ words: [String]) -> [String] {
        var out: [String] = []
        var index = 0
        while index < words.count {
            if words[index] == "ca", index + 1 < words.count, words[index + 1] == "marche" || words[index + 1] == "fonctionne" {
                index += 2
                continue
            }
            out.append(words[index])
            index += 1
        }
        return out
    }

    private static let suffixes = phrases("comment ca marche|comment ca fonctionne|c est quoi|how does it work|in 3d|en 3d")

    /// The question said last: "un frigo, comment ça marche", "a jet engine in 3D".
    private static func suffixAsk(_ request: Request) -> ShowIntent? {
        let words = request.words
        guard let length = suffix(suffixes, words) else { return nil }
        let rest = Array(words.dropLast(length))
        // Only a bare noun phrase: "a ...", "the ...", "un ...", "les ...".
        guard let first = rest.first, ["a", "an", "the", "un", "une", "le", "la", "les", "l"].contains(first), rest.count <= 6 else { return nil }
        if hasPersonalOrScreenReference(rest) || isAnotherJob(words) || !hasSubject(rest) { return nil }
        let french = looksFrench(words)
        return result(.explain, stage(words), request.said(from: 0, to: rest.count), french: french,
                      fresh: needsFreshFacts(request.heard), score: 0.85, request: request)
    }
}
