import Foundation
import Testing
import ZeusCore

/// Review finding 11: the risk words are not English only.
@Suite("Affordance risk words in six languages")
struct AffordanceRiskLanguageTests {
    private func risk(_ title: String) -> AffordanceRiskClass {
        AffordanceRiskPolicy.classifyMenuItem(title: title, path: ["Menu", title], shortcut: nil).riskClass
    }

    @Test(arguments: [
        // English words that were missing
        ("Order Now", AffordanceRiskClass.pay), ("Empty Bin", .delete), ("Quit Notes", .delete), ("Revert to Saved", .delete),
        // French
        ("Supprimer", .delete), ("Effacer l'historique", .delete), ("Vider la corbeille", .delete), ("Quitter Notes", .delete),
        ("Revenir à la dernière version enregistrée", .delete), ("Envoyer", .send), ("Publier", .send), ("Payer", .pay),
        ("Acheter", .pay), ("Commander", .pay),
        // Spanish
        ("Eliminar", .delete), ("Borrar", .delete), ("Vaciar papelera", .delete), ("Salir de Notas", .delete),
        ("Revertir a la versión guardada", .delete), ("Enviar", .send), ("Publicar", .send), ("Comprar", .pay), ("Pagar", .pay),
        // German
        ("Löschen", .delete), ("Papierkorb entleeren", .delete), ("Beenden", .delete), ("Zurücksetzen", .delete),
        ("Senden", .send), ("Veröffentlichen", .send), ("Bezahlen", .pay), ("Kaufen", .pay), ("Bestellen", .pay),
        // Portuguese
        ("Excluir", .delete), ("Esvaziar Lixeira", .delete), ("Sair do Notas", .delete), ("Reverter", .delete),
        ("Enviar mensagem", .send), ("Compartilhar", .send), ("Pagar agora", .pay),
        // Italian
        ("Elimina", .delete), ("Svuota il Cestino", .delete), ("Esci da Notes", .delete), ("Ripristina", .delete),
        ("Invia", .send), ("Pubblica", .send), ("Acquista", .pay), ("Paga", .pay),
    ])
    func aDangerousTitleInAnySupportedLanguageIsReviewedAndRatedByWhatItDoes(_ title: String, _ expected: AffordanceRiskClass) {
        #expect(risk(title) == expected, "\(title)")
        #expect(AffordanceRiskPolicy.classifyMenuItem(title: title, path: ["Menu", title], shortcut: nil).requiresReview)
    }

    @Test func shortWordsMatchWholeWordsSoOrdinaryTitlesAreNotRatedAsDeleting() {
        for title in ["Combine Layers", "Cabinet View", "Robin Hood", "Binary Mode", "Borders", "Sabine"] {
            #expect(risk(title) != .delete, "\(title)")
            #expect(risk(title) != .pay, "\(title)")
        }
    }

    @Test func aSpelledOutOrSeparatedForeignWordIsStillCaught() {
        #expect(risk("S.u.p.p.r.i.m.e.r") == .delete)
        #expect(risk("L\u{200B}öschen") == .delete)
    }

    @Test func theEnglishListsStillWork() {
        #expect(risk("Delete") == .delete)
        #expect(risk("Send") == .send)
        #expect(risk("Pay Now") == .pay)
    }
}
