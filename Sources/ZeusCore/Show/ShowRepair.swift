import Foundation

/// The repair policy, the same every time: fix or drop locally, then one model call naming only the
/// broken beats, then play when at least three valid beats remain, otherwise say so.
public enum ShowRepair {
    public static let minimumBeats = 3
    /// With less time than this, a second model call is not worth starting.
    public static let modelSeconds: Double = 8

    private static let fixable: Set<ShowIssue.Code> = [
        .tooManyLabels, .tooManyItems, .unknownID, .duplicateID, .badInk, .arrowDirection, .statusMismatch, .clipped,
    ]
    /// Worth noting, never worth a model call or a dropped beat.
    private static let cosmetic: Set<ShowIssue.Code> = [.titleNoVerb, .titleEchoesQuestion]

    /// - Parameters:
    ///   - attempt: model repair calls already made.
    ///   - beatIDs: every beat of the script, plus any the parser rejected by name.
    ///   - didFixLocally: true once `fixLocally` has run, so it is never asked for twice.
    public static func next(_ i: [ShowIssue], attempt: Int, secondsLeft: Double, beatIDs: [String],
                            didFixLocally: Bool = false) -> RepairAction {
        if !didFixLocally, i.contains(where: { fixable.contains($0.code) }) { return .fixLocally }
        var broken: [String] = []
        for issue in i where !fixable.contains(issue.code) && !cosmetic.contains(issue.code) {
            if let id = issue.beatID, !broken.contains(id), broken.count < ShowLimits.beats { broken.append(id) }
        }
        let valid = beatIDs.filter { !broken.contains($0) }.count
        let canAsk = attempt == 0 && secondsLeft.isFinite && secondsLeft >= modelSeconds
        if canAsk, !broken.isEmpty { return .askModel(beatIDs: broken) }
        guard valid >= minimumBeats else { return .fail }
        return broken.isEmpty ? .play : .playValidBeats(droppingBeatIDs: broken)
    }

    /// The script without the named beats, then fixed again in case later beats leaned on them.
    public static func dropping(_ beatIDs: [String], from script: BoardScript, card: FactCard?) -> BoardScript {
        var result = script
        result.beats.removeAll { beatIDs.contains($0.id) }
        return fixLocally(result, card: card)
    }

    /// Drops or corrects everything that needs no model. Running it twice changes nothing.
    public static func fixLocally(_ script: BoardScript, card: FactCard?) -> BoardScript {
        var result = script
        var beats: [BoardBeat] = []
        var beatIDs = Set<String>()
        var items: [String: String] = [:]
        var sheet = ShowSheet()
        for var beat in script.beats.prefix(ShowLimits.beats) {
            guard beatIDs.insert(beat.id).inserted else { continue }
            var kept: [BoardItem] = []
            var fresh = Set<String>()
            for item in beat.items
            where !sheet.drawn.contains(item.id) && ShowLint.isDrawable(item.ink) && fresh.insert(item.id).inserted {
                items[item.id] = item.id + " " + item.name
                kept.append(aligned(item, with: beat.facts + beats.flatMap(\.facts)))
            }
            beat.items = kept
            let reachable = sheet.visible.union(fresh)

            var relations: [BoardRelation] = []
            for relation in beat.relations {
                let unseen = relation.kind.isForce && BoardRelation.unseenActors.contains(relation.from)
                    && items[relation.from] == nil
                guard let name = unseen ? relation.from : items[relation.from],
                      unseen || reachable.contains(relation.from), reachable.contains(relation.to),
                      !ShowLint.contradicts(relation, others: relations, name: name, card: card) else { continue }
                relations.append(relation)
            }
            beat.relations = relations
            let actors = Set(beat.relations.filter { $0.kind.isForce }.map(\.from))
            beat.labels = Array(beat.labels.filter { (reachable.contains($0.target) || actors.contains($0.target))
                && ShowLint.labelFits($0.text) }
                .prefix(ShowLint.maxLabelsPerBeat))
            beat.items = beat.items.map { item in
                var item = item
                if let at = item.at, at.item == item.id || !reachable.contains(at.item) { item.at = nil }
                return item
            }
            beat.moves = beat.moves.filter { reachable.contains($0.target) }

            // What is drawn now may push older drawings off, so references are checked again after it.
            let refused = sheet.add(beat, refusing: true).refused
            let visible = sheet.visible
            beat.items.removeAll { refused.contains($0.id) }
            beat.relations.removeAll {
                !(visible.contains($0.from) || ($0.kind.isForce && BoardRelation.unseenActors.contains($0.from)))
                    || !visible.contains($0.to)
            }
            beat.moves.removeAll { !visible.contains($0.target) }
            beat.labels.removeAll { !visible.contains($0.target) && !actors.contains($0.target) }

            if let card {
                beat.facts = beat.facts.map { fact in
                    var fact = fact
                    if let known = card.claim(matching: fact), ShowLint.isSurer(fact.status, than: known.status) {
                        fact.status = known.status
                    }
                    return fact
                }
            }
            beats.append(beat)
        }
        result.beats = beats
        return result
    }

    /// A drawn figure takes the certainty of the claim behind it.
    private static func aligned(_ item: BoardItem, with facts: [FactClaim]) -> BoardItem {
        guard case .stat(var stat) = item.ink else { return item }
        let number = ShowNumbers.Number(value: stat.value, mantissa: stat.value, decimals: stat.decimals, scale: nil)
        let backing = facts.filter { number.matches($0) }
        guard let first = backing.first, !backing.contains(where: { $0.status == stat.status }) else { return item }
        stat.status = first.status
        var result = item
        result.ink = .stat(stat)
        result.status = first.status
        return result
    }
}
