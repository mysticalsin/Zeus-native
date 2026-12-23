import Foundation
import Testing
@testable import ZeusCore

/// One show request: what is said, what is on screen, and the route it must take.
struct ShowRoute: Sendable, CustomTestStringConvertible {
    let text: String
    let active: ShowStageKind?
    let verb: ShowVerb
    let stage: ShowStageKind
    let language: String

    init(_ text: String, _ verb: ShowVerb, _ stage: ShowStageKind, _ language: String = "en", active: ShowStageKind? = nil) {
        self.text = text
        self.active = active
        self.verb = verb
        self.stage = stage
        self.language = language
    }

    var testDescription: String { text }
}

@Suite("Show intent classifier")
struct ShowIntentClassifierTests {
    static let planTable: [ShowRoute] = [
        .init("How can a Tesla car fly?", .explain, .board),
        .init("Comment une Tesla peut-elle voler ?", .explain, .board, "fr"),
        .init("Explain how a jet engine works", .explain, .hologram),
        .init("Explique-moi le moteur à réaction", .explain, .hologram, "fr"),
        .init("Show me how photosynthesis works", .explain, .board),
        .init("Montre-moi la photosynthèse", .showcase, .board, "fr"),
        .init("Why is the sky blue?", .explain, .board),
        .init("Pourquoi le ciel est bleu ?", .explain, .board, "fr"),
        .init("Showcase the history of the iPhone", .showcase, .board),
        .init("Présente-moi l'histoire de l'iPhone", .showcase, .board, "fr"),
        .init("How does a transformer model work?", .explain, .board),
        .init("C'est quoi un trou noir ?", .explain, .board, "fr"),
        .init("What is compound interest?", .explain, .board),
        .init("Compare le TGV et l'avion", .explain, .board, "fr"),
        .init("Build me a landing page for a coffee shop", .build, .page),
        .init("Crée-moi une page pour un café", .build, .page, "fr"),
        .init("Make a one-page site for my band", .build, .page),
        .init("Fais une page web sur Mars", .build, .page, "fr"),
        .init("3d cutaway of a gearbox", .explain, .hologram),
        .init("Montre-la en 3D", .refine, .hologram, "fr", active: .board),
        .init("What if the tank is empty?", .refine, .board, active: .board),
        .init("Plus lentement", .control, .board, "fr", active: .board),
        .init("Sketch how a heat pump works", .explain, .board),
    ]

    static let planNegatives: [String] = [
        "Ouvre Safari", "Fix the login bug in Zeus", "Quelle heure est-il ?", "Why is my build failing?",
        "Pourquoi mon Mac est lent ?", "Show me my calendar", "Explain this error on my screen",
        "How do I export a PDF in Preview?", "Click the blue button",
    ]

    static let spoken: [ShowRoute] = [
        .init("why is the sky blue", .explain, .board),
        .init("um why is the sky blue", .explain, .board),
        .init("hey zeus why is the sky blue", .explain, .board),
        .init("hey zeus um let's say why do planes fly", .explain, .board),
        .init("so uh how does a tesla car can fly", .explain, .board),
        .init("how a tesla can fly explain", .explain, .board),
        .init("can you explain how vaccines work", .explain, .board),
        .init("could you please explain gravity", .explain, .board),
        .init("explain gravity to me like i'm five", .explain, .board),
        .init("i was wondering why do cats purr", .explain, .board),
        .init("do you know how rainbows are formed", .explain, .board),
        .init("tell me how a jet engine works", .explain, .hologram),
        .init("tell me about the roman empire", .explain, .board),
        .init("how do black holes form", .explain, .board),
        .init("how are rainbows formed", .explain, .board),
        .init("how is steel made", .explain, .board),
        .init("how come the moon has phases", .explain, .board),
        .init("why do we have seasons", .explain, .board),
        .init("why do we dream", .explain, .board),
        .init("why did the roman empire fall", .explain, .board),
        .init("why bridges don't fall down", .explain, .board),
        .init("why do bridges fail", .explain, .board),
        .init("what causes tides", .explain, .board),
        .init("what happens when a star dies", .explain, .board),
        .init("whats a black hole", .explain, .board),
        .init("what's the theory of relativity", .explain, .board),
        .init("what is the difference between tcp and udp", .explain, .board),
        .init("compare nuclear and solar power", .explain, .board),
        .init("teach me about the water cycle", .explain, .board),
        .init("break down the french revolution", .explain, .board),
        .init("walk me through how a refrigerator works", .explain, .hologram),
        .init("visualize the krebs cycle", .explain, .board),
        .init("show me the water cycle", .showcase, .board),
        .init("present the history of aviation", .showcase, .board),
        .init("how does a car engine work", .explain, .hologram),
        .init("how does a gearbox work", .explain, .hologram),
        .init("how does a hard drive work", .explain, .hologram),
        .init("how does a washing machine work", .explain, .hologram),
        .init("how does a search engine work", .explain, .board),
        .init("history of the steam engine explain", .explain, .board, "en"),
        .init("explain the history of the jet engine", .explain, .board),
        .init("draw a jet engine", .explain, .board),
        .init("sketch me a volcano", .explain, .board),
        .init("explain the heart in 3d", .explain, .hologram),
        .init("show me a cutaway of a volcano", .explain, .hologram),
        .init("a jet engine in 3d", .explain, .hologram),
        .init("how does a smart contract work", .explain, .board),
        .init("how does a file system work", .explain, .board),
        .init("how does wifi work", .explain, .board),
        .init("how does zoom lens focusing work", .explain, .board),
        .init("explain the stock market", .explain, .board),
        .init("how do airbags deploy", .explain, .board),
        .init("explain like i'm five how magnets work", .explain, .board),
        .init("what is the function of the liver", .explain, .board),
    ]

    static let french: [ShowRoute] = [
        .init("pourquoi le ciel est bleu", .explain, .board, "fr"),
        .init("euh pourquoi le ciel est bleu", .explain, .board, "fr"),
        .init("dis moi pourquoi la mer est salee", .explain, .board, "fr"),
        .init("explique moi la photosynthese", .explain, .board, "fr"),
        .init("Est-ce que tu peux m'expliquer la gravité", .explain, .board, "fr"),
        .init("comment fonctionne un moteur", .explain, .hologram, "fr"),
        .init("comment ca marche un frigo", .explain, .hologram, "fr"),
        .init("un frigo, comment ça marche", .explain, .hologram, "fr"),
        .init("comment se forment les trous noirs", .explain, .board, "fr"),
        .init("comment les avions volent-ils", .explain, .board, "fr"),
        .init("qu'est-ce qu'un trou noir", .explain, .board, "fr"),
        .init("qu est ce que la relativite", .explain, .board, "fr"),
        .init("c est quoi l interet compose", .explain, .board, "fr"),
        .init("quelle est la différence entre un virus et une bactérie", .explain, .board, "fr"),
        .init("dessine une pompe à chaleur", .explain, .board, "fr"),
        .init("fais un schéma du cycle de l'eau", .explain, .board, "fr"),
        .init("apprends-moi la révolution française", .explain, .board, "fr"),
        .init("que se passe-t-il quand une étoile meurt", .explain, .board, "fr"),
        .init("montre moi comment vole un helicoptere", .explain, .hologram, "fr"),
        .init("une boite de vitesses en 3d", .explain, .hologram, "fr"),
        .init("pourquoi y a-t-il des saisons", .explain, .board, "fr"),
        .init("je voudrais comprendre comment marche un moteur diesel", .explain, .hologram, "fr"),
        .init("fais moi un site vitrine pour mon salon de coiffure", .build, .page, "fr"),
        .init("construis une page d'accueil pour une boulangerie", .build, .page, "fr"),
    ]

    static let pages: [ShowRoute] = [
        .init("build me a website for a bakery", .build, .page),
        .init("make a landing page for my startup", .build, .page),
        .init("create a web page about the moon", .build, .page),
        .init("design a homepage for a yoga studio", .build, .page),
        .init("um can you build me a coffee shop website", .build, .page),
        .init("generate a one page site for a wedding", .build, .page),
        .init("whip up a quick page for our bake sale", .build, .page),
        .init("make a page about Zeus", .build, .page),
    ]

    static let followUps: [ShowRoute] = [
        .init("show it in 3d", .refine, .hologram, active: .board),
        .init("what if it rains", .refine, .hologram, active: .hologram),
        .init("zoom into the turbine", .refine, .hologram, active: .hologram),
        .init("add a slider for pressure", .refine, .board, active: .board),
        .init("make it simpler", .refine, .board, active: .board),
        .init("make the title bigger", .refine, .page, active: .page),
        .init("change the colour to green", .refine, .page, active: .page),
        .init("more detail", .refine, .board, active: .board),
        .init("why does that happen", .refine, .board, active: .board),
        .init("now show what happens when it stalls", .refine, .hologram, active: .hologram),
        .init("draw it", .refine, .board, active: .hologram),
        .init("et si le réservoir est vide", .refine, .board, "fr", active: .board),
        .init("ajoute les forces", .refine, .board, "fr", active: .board),
        .init("plus de détails", .refine, .board, "fr", active: .board),
        .init("how does a jet engine work", .explain, .hologram, active: .board),
    ]

    static let controls: [(String, ShowControl)] = [
        ("pause", .pause), ("stop", .pause), ("hold on", .pause), ("resume", .resume), ("keep going", .resume),
        ("slower", .slower), ("slow down please", .slower), ("can you go a bit slower", .slower), ("faster", .faster),
        ("replay", .replay), ("show me again", .replay), ("next", .next), ("go back", .back), ("close", .close),
        ("close it", .close), ("save", .save), ("save this", .save), ("attends", .pause), ("reprends", .resume),
        ("un peu plus lentement", .slower), ("plus vite", .faster), ("recommence", .replay), ("suivant", .next),
        ("retour", .back), ("ferme", .close), ("enregistre ça", .save),
    ]

    static let negatives: [String] = [
        // Personal
        "why is my mac so slow", "how did my team do", "explain my taxes to me", "show me my photos", "what is my name",
        "what are my options", "why am i so tired", "how can i lose weight", "how do i tie a tie", "explain how i can do that",
        "tell me about your day", "how are you", "what are you doing", "why did we lose the bid", "explique moi mon contrat",
        "montre moi mes photos", "pourquoi je suis fatigué", "comment tu t'appelles", "comment vas tu",
        // Screen references and things pointed at
        "explain this", "explain this chart", "what is this", "why is that", "explain that", "how does this work",
        "how does it work", "explain it", "what's on the screen", "explain the selected text", "summarize this page",
        "explain the report", "explain the blue button", "what is that error", "explique ça", "explique cette erreur",
        "c'est quoi ça", "explain what Marie said", "why did he leave", "draw a circle around it", "sketch on my screen",
        // How-to in an app
        "how to export a pdf", "show me how to export a video", "explain how to merge cells in excel",
        "how do you take a screenshot", "comment faire une capture d'écran", "comment exporter un pdf",
        "comment installer chrome", "comment on fait une capture", "how does slack handle threads",
        "where is the save button", "walk me through exporting a deck", "explain how to add a table in word",
        // Coding
        "fix the login bug in zeus", "build the settings page in zeus", "build a login page for project zeus",
        "build a page in zeus", "make a dashboard for the project", "make a page fault handler", "build a sitemap parser",
        "explain the parse function", "explain main.swift", "why are the tests failing", "why is the app crashing",
        "how does the router work in the app", "refactor the router", "ask codex to build a website",
        "code a website in zeus", "research black holes", "deep research solar panels", "create a page in notion",
        // Work matters, status asks and places
        "why is nothing working", "why did Sarah cancel", "why is the client unhappy", "why is revenue down", "why so serious",
        "how does the sales pipeline look", "explain the quarterly numbers", "tell me about the Smith account",
        "show me the org chart", "show me the dashboard", "what is the next step", "what is the latest",
        "what's the fastest route home", "create a new page in my notebook", "show me recent activity",
        // Device commands and apps
        "open safari", "close chrome", "quit spotify", "turn the volume up", "set a timer for ten minutes",
        "play some jazz on spotify", "open a terminal", "mute", "show me the settings", "show me the battery",
        "why is the wifi down", "lance le terminal", "ferme safari", "take a screenshot",
        // Time, weather, calendar, reminders, messages
        "what time is it", "what is the time", "what's the date", "what's the weather", "how is the weather",
        "what is the weather like in paris", "show me the news", "remind me to call the dentist", "add milk to my list",
        "send a message to Ana", "explain what is on my calendar tomorrow", "show me the next meeting",
        "quel temps fait-il", "montre moi la météo", "what did I miss today", "what is for dinner",
        // Other asks and nothing much
        "what is 5 plus 5", "what is the capital of France", "what is a good restaurant", "what's up", "what is going on",
        "how much is a tesla", "who is the president", "tell me a joke", "thanks", "okay", "um", "", "   ",
        "hey zeus", "explain", "explain how", "why", "show me", "build", "make me a sandwich", "slower", "pause",
        "what if the tank is empty", "show it in 3d", "close",
    ]

    static let negativesWhileShowing: [String] = [
        "open safari", "close safari", "save my file", "add milk to my list", "add a reminder to call Sam",
        "what time is it", "make it louder", "what about tomorrow", "add", "remove this file", "send it to Marie",
        "show me my calendar", "why is my mac slow", "stop the timer",
    ]

    /// "you" and "i" that mean anyone, not the speaker.
    static let genericPeople: [ShowRoute] = [
        .init("what happens when you get a vaccine", .explain, .board),
        .init("what happens if you stop sleeping", .explain, .board),
        .init("what happens when you hold your breath", .explain, .board),
        .init("what happens when you're dehydrated", .explain, .board),
        .init("how do you get a sunburn", .explain, .board),
        .init("how do you catch a cold", .explain, .board),
        .init("why do you get hiccups", .explain, .board),
        .init("que se passe-t-il quand on se fait vacciner", .explain, .board, "fr"),
        .init("que se passe-t-il si on ne dort pas", .explain, .board, "fr"),
        .init("comment on attrape un rhume", .explain, .board, "fr"),
        .init("how does gps know where i am", .explain, .board),
        .init("how does a satellite know where i'm going", .explain, .board),
        .init("explain how gps knows where i am", .explain, .board),
        .init("comment le gps sait-il où je suis", .explain, .board, "fr"),
        .init("why did the us leave vietnam", .explain, .board),
        .init("what is project management", .explain, .board),
        .init("explain how a project manager works", .explain, .board),
    ]

    static let privateOrHowTo: [String] = [
        // How-to in an app stays a how-to, whoever "you" is
        "how do you export a pdf in keynote", "how do you get to the settings", "how do you get a new tab",
        "what happens when you click a link", "what happens if you delete a file", "what happens when you merge a branch",
        "que se passe-t-il quand on supprime un fichier", "comment on exporte un pdf", "why do you think that",
        "what happens when you tell me a secret", "what happens when you read your inbox",
        // A question about a person and the speaker
        "why did sarah not reply to me", "why hasn't marc answered us", "why didn't the bank call me back",
        "why does sarah ignore me", "how did julie find me", "pourquoi Sarah ne m'a pas répondu",
        "pourquoi Paul ne nous a pas rappelé", "explain why sarah did not reply to me",
        // "I" that is still the speaker
        "how does sarah know where i am", "how does my boss know where i am", "how do i know where i am",
        // Private names
        "tell me about project falcon", "explain project falcon", "what is deal orion", "tell me about account northwind",
        "parle moi du projet faucon", "tell me about client acme",
    ]

    @Test(arguments: genericPeople) func genericPeopleRoutes(_ route: ShowRoute) { check(route) }

    @Test(arguments: privateOrHowTo) func privateAsksStayAsToday(_ text: String) {
        #expect(ShowIntentClassifier.classify(text, active: nil) == nil, "\(text)")
    }

    private func check(_ route: ShowRoute) {
        guard let found = ShowIntentClassifier.classify(route.text, active: route.active) else {
            Issue.record("not a show: \(route.text)")
            return
        }
        #expect(found.verb == route.verb, "verb of \(route.text)")
        #expect(found.stage == route.stage, "stage of \(route.text)")
        #expect(found.language == route.language, "language of \(route.text)")
        #expect(!found.topic.isEmpty)
        #expect(found.confidence >= ShowIntentClassifier.threshold && found.confidence <= 1)
    }

    @Test(arguments: planTable) func planRoutes(_ route: ShowRoute) { check(route) }
    @Test(arguments: spoken) func spokenEnglish(_ route: ShowRoute) { check(route) }
    @Test(arguments: french) func spokenFrench(_ route: ShowRoute) { check(route) }
    @Test(arguments: pages) func pageBuilds(_ route: ShowRoute) { check(route) }
    @Test(arguments: followUps) func followUpsOnTheShow(_ route: ShowRoute) { check(route) }

    @Test(arguments: controls) func controlsNeedAShow(_ text: String, _ control: ShowControl) {
        let found = ShowIntentClassifier.classify(text, active: .board)
        #expect(found?.verb == .control, "\(text)")
        #expect(found?.control == control, "\(text)")
        #expect(ShowIntentClassifier.classify(text, active: nil) == nil, "\(text)")
    }

    @Test(arguments: planNegatives + negatives) func staysAsToday(_ text: String) {
        #expect(ShowIntentClassifier.classify(text, active: nil) == nil, "\(text)")
    }

    @Test(arguments: negativesWhileShowing) func staysAsTodayWithAShowOpen(_ text: String) {
        #expect(ShowIntentClassifier.classify(text, active: .board) == nil, "\(text)")
    }

    @Test func tableIsBigEnough() {
        let shows = Self.planTable.count + Self.spoken.count + Self.french.count + Self.pages.count
            + Self.followUps.count + Self.controls.count
        let not = Self.planNegatives.count + Self.negatives.count + Self.negativesWhileShowing.count
        #expect(shows + not >= 150)
        #expect(not >= 60)
    }

    @Test func whyIsTheSkyBlueIsAShow() {
        let found = ShowIntentClassifier.classify("Why is the sky blue?", active: nil)
        #expect(found == ShowIntent(verb: .explain, stage: .board, topic: "Why is the sky blue", confidence: 0.85))
    }

    @Test func coffeeShopPageIsNotACodingTask() {
        let text = "Build me a landing page for a coffee shop"
        let found = ShowIntentClassifier.classify(text, active: nil)
        #expect(found?.verb == .build)
        #expect(found?.stage == .page)
        #expect(found?.topic == "a landing page for a coffee shop")
    }

    @Test func personalQuestionsAreNeverShows() {
        let asks = ["why is my build failing", "how is my portfolio built", "explain my payslip", "why do i sleep badly",
                    "what is our plan", "how does my heart work", "pourquoi mon chat dort", "explique-moi notre budget"]
        for text in asks {
            #expect(ShowIntentClassifier.classify(text, active: nil) == nil, "\(text)")
            #expect(ShowIntentClassifier.classify(text, active: .board) == nil, "\(text)")
        }
    }

    @Test func frenchMatchesEnglish() {
        let pairs = [
            ("How can a Tesla car fly?", "Comment une Tesla peut-elle voler ?"),
            ("Explain how a jet engine works", "Explique-moi le moteur à réaction"),
            ("Why is the sky blue?", "Pourquoi le ciel est bleu ?"),
            ("Showcase the history of the iPhone", "Présente-moi l'histoire de l'iPhone"),
            ("What is a black hole?", "C'est quoi un trou noir ?"),
            ("Build me a page for a coffee shop", "Crée-moi une page pour un café"),
        ]
        for (english, french) in pairs {
            let a = ShowIntentClassifier.classify(english, active: nil)
            let b = ShowIntentClassifier.classify(french, active: nil)
            #expect(a != nil && b != nil, "\(english) / \(french)")
            #expect(a?.verb == b?.verb, "\(french)")
            #expect(a?.stage == b?.stage, "\(french)")
            #expect(a?.language == "en" && b?.language == "fr", "\(french)")
        }
    }

    @Test func topicKeepsThePersonsWording() {
        let topic = ShowIntentClassifier.classify("Hey Zeus, um, explain the Krebs cycle please", active: nil)?.topic
        #expect(topic == "the Krebs cycle")
        let french = ShowIntentClassifier.classify("Présente-moi l'histoire de l'iPhone", active: nil)?.topic
        #expect(french == "l'histoire de l'iPhone")
    }

    @Test func walkingThroughKeepsTheQuestionWord() {
        let found = ShowIntentClassifier.classify("walk me through how elections work", active: nil)
        #expect(found?.topic == "how elections work")
    }

    @Test func freshFacts() {
        for text in ["explain the latest mars mission", "why is the price of gold rising",
                     "explain how the current president is elected", "explique la dernière mission vers Mars"] {
            #expect(ShowIntentClassifier.classify(text, active: nil)?.needsFreshFacts == true, "\(text)")
        }
        for text in ["why is the sky blue", "how does alternating current work", "how does electric current flow"] {
            #expect(ShowIntentClassifier.classify(text, active: nil)?.needsFreshFacts == false, "\(text)")
        }
    }

    @Test func existingCommandsStayCommands() {
        let commands = ["open safari", "set a timer for 5 minutes", "volume 50", "quit slack", "play some music",
                        "fix the login bug in zeus", "open a terminal in zeus", "research black holes",
                        "add milk to my shopping list", "remind me to call mum"]
        for text in commands {
            #expect(ShowIntentClassifier.classify(text, active: nil) == nil, "\(text)")
        }
    }

    @Test func hostileInputIsBounded() {
        let long = String(repeating: "why is the sky blue ", count: 5000)
        #expect(ShowIntentClassifier.classify(long, active: nil) == nil)
        #expect(ShowIntentClassifier.classify(String(repeating: "'", count: 400), active: .board) == nil)
        #expect(ShowIntentClassifier.classify("why \u{0} \u{FFFD} ... !!!", active: nil) == nil)
        let odd = ShowIntentClassifier.classify("why is the sky 🌌 blue", active: nil)
        #expect(odd?.topic.isEmpty == false)
    }

    @Test func classifyingIsQuick() {
        let texts = Self.planTable.map(\.text) + Self.negatives
        let clock = ContinuousClock()
        let spent = clock.measure {
            for text in texts { _ = ShowIntentClassifier.classify(text, active: .board) }
        }
        // The budget is well under 1 ms; the bound is loose so a busy machine does not fail it.
        #expect(spent < .milliseconds(5) * texts.count)
    }
}
