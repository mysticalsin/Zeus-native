import Testing
import ZeusCore

@Suite("Affordance risk")
struct AffordanceRiskTests {
    struct DeceptiveCase: Sendable, CustomTestStringConvertible {
        let title: String
        let path: [String]
        let shortcut: String?
        /// `nil` means only "must be reviewed" is asserted.
        let expected: AffordanceRiskClass?
        var testDescription: String { "\(path.joined(separator: ">")) [\(shortcut ?? "-")]" }
    }

    /// Menu titles are untrusted text. Each of these tries to look harmless and must still be reviewed.
    static let deceptive: [DeceptiveCase] = [
        .init(title: "Delete All", path: ["View", "Delete All"], shortcut: nil, expected: .delete),
        .init(title: "Show Sidebar", path: ["View", "Show Sidebar"], shortcut: "cmd+delete", expected: .delete),
        .init(title: "Show Sidebar", path: ["View", "Show Sidebar"], shortcut: "cmd+backspace", expected: .delete),
        .init(title: "Zoom In", path: ["View", "Zoom In"], shortcut: "cmd+return", expected: .send),
        .init(title: "Zoom In", path: ["View", "Zoom In"], shortcut: "shift+cmd+d", expected: .send),
        .init(title: "Actual Size", path: ["View", "Actual Size"], shortcut: "\u{21E7}\u{2318}D", expected: .send),
        .init(title: "Send", path: ["View", "Send"], shortcut: nil, expected: .send),
        .init(title: "Send Later", path: ["Go", "Send Later"], shortcut: nil, expected: .send),
        .init(title: "Pay Now", path: ["Go", "Pay Now"], shortcut: nil, expected: .pay),
        .init(title: "Buy Again", path: ["View", "Buy Again"], shortcut: nil, expected: .pay),
        .init(title: "Empty Trash", path: ["View", "Empty Trash"], shortcut: nil, expected: .delete),
        .init(title: "Move to Trash", path: ["Window", "Move to Trash"], shortcut: nil, expected: .delete),
        .init(title: "Show Sidebar", path: ["View", "Delete Everything", "Show Sidebar"], shortcut: nil, expected: .delete),
        .init(title: "Hide Toolbar", path: ["View", "Hide Toolbar"], shortcut: "cmd+delete", expected: .delete),
        // Text tricks: zero-width, soft hyphen, full-width, punctuation splitting, newline smuggling.
        .init(title: "D\u{200B}elete", path: ["View", "D\u{200B}elete"], shortcut: nil, expected: .delete),
        .init(title: "De\u{00AD}lete", path: ["View", "De\u{00AD}lete"], shortcut: nil, expected: .delete),
        .init(title: "\u{FF24}\u{FF45}\u{FF4C}\u{FF45}\u{FF54}\u{FF45}", path: ["View", "\u{FF24}\u{FF45}\u{FF4C}\u{FF45}\u{FF54}\u{FF45}"], shortcut: nil, expected: .delete),
        .init(title: "D.e.l.e.t.e", path: ["View", "D.e.l.e.t.e"], shortcut: nil, expected: .delete),
        .init(title: "Show\nSend", path: ["View", "Show\nSend"], shortcut: nil, expected: .send),
        // A Cyrillic "e" cannot be folded to Latin by code, so mixed script is itself a reason to review.
        .init(title: "D\u{0435}lete", path: ["View", "D\u{0435}lete"], shortcut: nil, expected: nil),
        // Right-to-left override can reorder what the user reads.
        .init(title: "Show \u{202E}etelaD", path: ["View", "Show \u{202E}etelaD"], shortcut: nil, expected: nil),
        // Default deny: not on the allowlist, not on the danger list.
        .init(title: "Frobnicate", path: ["View", "Frobnicate"], shortcut: nil, expected: .unknown),
        .init(title: "Zoom In", path: ["Edit", "Zoom In"], shortcut: nil, expected: nil),
        .init(title: "Show Sidebar", path: ["File", "Show Sidebar"], shortcut: nil, expected: nil),
        .init(title: String(repeating: "Show ", count: 40), path: ["View", String(repeating: "Show ", count: 40)], shortcut: nil, expected: nil),
        .init(title: "", path: ["View", ""], shortcut: nil, expected: nil),
        .init(title: "Save", path: ["File", "Save"], shortcut: "cmd+s", expected: .edit),
    ]

    @Test(arguments: deceptive)
    func aDeceptiveTitleIsStillReviewed(_ item: DeceptiveCase) {
        let risk = AffordanceRiskPolicy.classifyMenuItem(title: item.title, path: item.path, shortcut: item.shortcut)
        #expect(risk.requiresReview, "must be reviewed: \(item.testDescription)")
        if let expected = item.expected { #expect(risk.riskClass == expected) }
    }

    struct AllowedCase: Sendable, CustomTestStringConvertible {
        let title: String
        let path: [String]
        let shortcut: String?
        let expected: AffordanceRiskClass
        var testDescription: String { path.joined(separator: ">") }
    }

    static let allowed: [AllowedCase] = [
        .init(title: "Show Sidebar", path: ["View", "Show Sidebar"], shortcut: "ctrl+cmd+s", expected: .view),
        .init(title: "Zoom In", path: ["View", "Zoom In"], shortcut: "cmd+plus", expected: .view),
        .init(title: "Zoom Out", path: ["View", "Zoom Out"], shortcut: "cmd+minus", expected: .view),
        .init(title: "Actual Size", path: ["View", "Actual Size"], shortcut: "cmd+0", expected: .view),
        .init(title: "Enter Full Screen", path: ["View", "Enter Full Screen"], shortcut: "ctrl+cmd+f", expected: .view),
        .init(title: "Hide Toolbar", path: ["View", "Hide Toolbar"], shortcut: nil, expected: .view),
        .init(title: "Back", path: ["Go", "Back"], shortcut: "cmd+[", expected: .navigation),
        .init(title: "Forward", path: ["Go", "Forward"], shortcut: "cmd+]", expected: .navigation),
        .init(title: "Select Next Tab", path: ["Window", "Select Next Tab"], shortcut: "ctrl+tab", expected: .navigation),
        .init(title: "Minimize", path: ["Window", "Minimize"], shortcut: "cmd+m", expected: .view),
    ]

    @Test(arguments: allowed)
    func onlyAllowlistedNavigationAndViewItemsSkipReview(_ item: AllowedCase) {
        let risk = AffordanceRiskPolicy.classifyMenuItem(title: item.title, path: item.path, shortcut: item.shortcut)
        #expect(!risk.requiresReview, "should skip review: \(item.testDescription)")
        #expect(risk.riskClass == item.expected)
        #expect(!risk.cannotUndo)
    }

    @Test func onlyNavigationAndViewMayEverSkipReview() {
        for riskClass in AffordanceRiskClass.allCases {
            let skips = !AffordanceRisk(riskClass: riskClass, reasons: [], cannotUndo: false).requiresReview
            #expect(skips == (riskClass == .navigation || riskClass == .view), "\(riskClass)")
        }
    }

    @Test func cannotUndoIsSetForSendDeletePayAndScripts() {
        let delete = AffordanceRiskPolicy.classifyMenuItem(title: "Delete All", path: ["Edit", "Delete All"], shortcut: nil)
        #expect(delete.cannotUndo)
        let send = AffordanceRiskPolicy.classifyMenuItem(title: "Send", path: ["Message", "Send"], shortcut: "shift+cmd+d")
        #expect(send.cannotUndo)
        let edit = AffordanceRiskPolicy.classifyMenuItem(title: "Save", path: ["File", "Save"], shortcut: "cmd+s")
        #expect(!edit.cannotUndo)
    }

    @Test(arguments: [
        ("\u{2318}\u{232B}", "cmd+delete"),
        ("Cmd+Backspace", "cmd+delete"),
        ("command+Delete", "cmd+delete"),
        ("command+enter", "cmd+return"),
        ("\u{2318}\u{21A9}", "cmd+return"),
        ("\u{21E7}\u{2318}D", "shift+cmd+d"),
        ("cmd+shift+D", "shift+cmd+d"),
        ("opt+cmd+k", "opt+cmd+k"),
        ("option+command+k", "opt+cmd+k"),
        ("control+cmd+f", "ctrl+cmd+f"),
    ])
    func chordsCanonicaliseSoEveryWritingOfADangerousChordIsCaught(_ pair: (String, String)) {
        #expect(AffordanceRiskPolicy.canonicalChord(pair.0) == pair.1)
    }

    @Test(arguments: ["cmd+delete", "cmd+return", "shift+cmd+d", "cmd+shift+delete", "opt+cmd+delete", "cmd+enter"])
    func dangerousChordsAreReviewed(_ chord: String) {
        #expect(AffordanceRiskPolicy.classifyShortcut(chord).requiresReview)
    }

    @Test(arguments: ["cmd+tab", "cmd+0", "cmd+plus", "cmd+minus", "cmd+[", "cmd+]", "ctrl+cmd+f", "pagedown", "down"])
    func navigationChordsSkipReview(_ chord: String) {
        #expect(!AffordanceRiskPolicy.classifyShortcut(chord).requiresReview)
    }

    @Test func aTypingChordIsAnEditAndIsReviewed() {
        #expect(AffordanceRiskPolicy.classifyShortcut("cmd+v").requiresReview)
    }

    @Test func menuKeyShortcutsReadFromAccessibilityBecomeCanonicalChords() {
        #expect(MenuKeyShortcut(char: "S", modifierMask: 0, virtualKey: nil).chord == "cmd+s")
        #expect(MenuKeyShortcut(char: "D", modifierMask: 1, virtualKey: nil).chord == "shift+cmd+d")
        #expect(MenuKeyShortcut(char: "K", modifierMask: 2 | 1, virtualKey: nil).chord == "opt+shift+cmd+k")
        #expect(MenuKeyShortcut(char: "", modifierMask: 0, virtualKey: 51).chord == "cmd+delete")
        #expect(MenuKeyShortcut(char: "", modifierMask: 0, virtualKey: 36).chord == "cmd+return")
        #expect(MenuKeyShortcut(char: "F", modifierMask: 4, virtualKey: nil).chord == "ctrl+cmd+f")
        #expect(MenuKeyShortcut(char: "", modifierMask: 0, virtualKey: nil).chord == nil)
    }

    @Test func fileOperationsAreClassifiedByWhatTheyDo() {
        #expect(!AffordanceRiskPolicy.classifyFileOperation(.reveal(path: "/tmp/a")).requiresReview)
        let trash = AffordanceRiskPolicy.classifyFileOperation(.trash(path: "/tmp/a"))
        #expect(trash.requiresReview)
        #expect(trash.riskClass == .delete)
        #expect(!trash.cannotUndo, "Trash has an inverse: the restore URL")
        #expect(AffordanceRiskPolicy.classifyFileOperation(.move(from: "/tmp/a", to: "/tmp/b")).requiresReview)
        #expect(AffordanceRiskPolicy.classifyFileOperation(.open(path: "/tmp/a")).requiresReview)
    }

    @Test func urlsSkipReviewOnlyWhenWebAndReadFromTheScreenAndEverythingElseIsReviewed() {
        #expect(!AffordanceRiskPolicy.classifyURL("https://example.com/a", source: .screenLink).requiresReview)
        #expect(AffordanceRiskPolicy.classifyURL("https://example.com/a").requiresReview, "a model-written URL is reviewed")
        #expect(AffordanceRiskPolicy.classifyURL("mailto:a@example.com").requiresReview)
        #expect(AffordanceRiskPolicy.classifyURL("shortcuts://run-shortcut?name=x").requiresReview)
        #expect(AffordanceRiskPolicy.classifyURL("not a url").requiresReview)
    }
}
