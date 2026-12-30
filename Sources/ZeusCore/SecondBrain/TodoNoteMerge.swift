import Foundation

/// The three-way merge between ZEUS's list, the note, and what both held at the last sync.
enum TodoNoteMerge {
    /// Which item in `candidates` each of `tasks` is: note task index to candidate index. Equal titles first;
    /// with `renames`, a task left over between the same neighbours is the same item under a new title.
    static func match(_ tasks: [TodoItem], to candidates: [TodoItem], renames: Bool) -> [Int: Int] {
        var result: [Int: Int] = [:]
        var taken = Set<Int>()
        var byTitle: [String: [Int]] = [:]
        for (index, item) in candidates.enumerated().reversed() { byTitle[item.title, default: []].append(index) }
        for (index, task) in tasks.enumerated() {
            guard let found = byTitle[task.title]?.popLast() else { continue }
            result[index] = found
            taken.insert(found)
        }
        guard renames else { return result }
        var lower = -1
        var free = 0
        var upper: [Int] = Array(repeating: candidates.count, count: tasks.count)
        var next = candidates.count
        for index in tasks.indices.reversed() {
            upper[index] = next
            if let found = result[index] { next = found }
        }
        for index in tasks.indices {
            if let found = result[index] { lower = found; continue }
            free = max(free, lower + 1)
            while free < upper[index], taken.contains(free) { free += 1 }
            guard free < upper[index] else { continue }
            result[index] = free
            taken.insert(free)
        }
        return result
    }

    /// The merged list, and the merged item each note task stands for (nil: the task's line goes).
    /// `base` nil means these two have never been synced: nothing is deleted, both sides are kept.
    static func merge(ours: [TodoItem], base: [TodoItem]?, note tasks: [TodoItem]) -> (items: [TodoItem], noteIDs: [UUID?]) {
        let known = base ?? []
        let matched = match(tasks, to: base ?? ours, renames: base != nil)
        var theirs = tasks
        for index in theirs.indices {
            if let found = matched[index] { theirs[index].id = (base ?? ours)[found].id }
        }
        // The same task typed into both since the last sync is one task.
        let knownIDs = Set(known.map(\.id))
        var added = ours.filter { !knownIDs.contains($0.id) }
        if base != nil {
            for index in theirs.indices where matched[index] == nil {
                guard let same = added.firstIndex(where: { $0.title == theirs[index].title }) else { continue }
                theirs[index].id = added.remove(at: same).id
            }
        }
        let oursByID = Dictionary(ours.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let baseByID = Dictionary(known.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let theirsByID = Dictionary(theirs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        func value(_ id: UUID) -> TodoItem? {
            let mine = oursByID[id], before = baseByID[id], other = theirsByID[id]
            guard let before else {
                guard var merged = mine else { return other }
                if let other { merged.done = merged.done || other.done; merged.due = other.due ?? merged.due }
                return merged
            }
            switch (mine, other) {
            case (nil, nil): return nil
            // Deleted on one side: it goes, unless the other side changed it since.
            case (nil, let other?): return same(other, before) ? nil : other
            case (let mine?, nil): return same(mine, before) ? nil : mine
            case (let mine?, let other?):
                var merged = mine
                if mine.title == before.title { merged.title = other.title }
                if mine.done == before.done { merged.done = other.done }
                if mine.due == before.due { merged.due = other.due }
                return merged
            }
        }

        var seen = Set<UUID>()
        let every = (ours.map(\.id) + theirs.map(\.id)).filter { seen.insert($0).inserted }
        var values: [UUID: TodoItem] = [:]
        for id in every { values[id] = value(id) }

        // The note's order wins only when the note itself was reordered.
        let shared = knownIDs.intersection(theirsByID.keys)
        let reordered = theirs.map(\.id).filter(shared.contains) != known.map(\.id).filter(shared.contains)
        var order = (reordered ? theirs : ours).map(\.id).filter { values[$0] != nil }
        let other = (reordered ? ours : theirs).map(\.id).filter { values[$0] != nil }
        var placed = Set(order)
        for (index, id) in other.enumerated() where !placed.contains(id) {
            if base == nil { order.append(id) }
            else if index == 0 { order.insert(id, at: 0) }
            else if let previous = order.firstIndex(of: other[index - 1]) { order.insert(id, at: previous + 1) }
            else { order.append(id) }
            placed.insert(id)
        }
        return (order.compactMap { values[$0] }, theirs.map { values[$0.id] == nil ? nil : $0.id })
    }

    /// The first pass over a new daily note. Its own tasks say done and due, unless ZEUS changed them since
    /// the last sync. Unfinished tasks carry over. Tasks already finished at the last sync stay in the
    /// earlier note and leave the list.
    static func rollOver(ours: [TodoItem], base: [TodoItem], note tasks: [TodoItem]) -> (items: [TodoItem], noteIDs: [UUID?]) {
        let baseByID = Dictionary(base.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let recorded = Set(ours.filter { $0.done && baseByID[$0.id]?.done == true }.map(\.id))
        // A title in today's note is the unfinished task of that name before it is the finished one.
        let candidates = ours.filter { !recorded.contains($0.id) } + ours.filter { recorded.contains($0.id) }
        let matched = match(tasks, to: candidates, renames: false)
        var today: [TodoItem] = []
        for (index, task) in tasks.enumerated() {
            var item = task
            if let found = matched[index] {
                let mine = candidates[found]
                item.id = mine.id
                if let before = baseByID[mine.id] {
                    if mine.done != before.done { item.done = mine.done }
                    if mine.due != before.due { item.due = mine.due }
                }
            }
            today.append(item)
        }
        let todayByID = Dictionary(today.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var items = ours.compactMap { item in todayByID[item.id] ?? (recorded.contains(item.id) ? nil : item) }
        let kept = Set(items.map(\.id))
        items += today.filter { !kept.contains($0.id) }
        return (items, today.map { $0.id })
    }

    private static func same(_ a: TodoItem, _ b: TodoItem) -> Bool {
        a.title == b.title && a.done == b.done && a.due == b.due
    }
}

extension TodoMarkdown {
    /// Rewrites only task lines. `noteIDs` names the item each top-level task line stands for, in order
    /// (nil: the line goes). A task never moves past a heading or other text, and an unchanged task keeps
    /// its own bytes. Lines change places only with `reorder`, when the order was changed in ZEUS.
    /// Returns the text and the ids of the task lines, in the order they are now written.
    static func rewrite(_ items: [TodoItem], noteIDs: [UUID?], reorder: Bool, in text: String, heading: String = "## To-do")
        -> (text: String, order: [UUID]) {
        var lines = text.isEmpty ? [] : text.components(separatedBy: "\n")
        let ending = lines.contains { $0.hasSuffix("\r") } ? "\r" : ""
        var slots: [Int] = []
        var sections: [Int] = []
        var section = 0
        for (index, line) in lines.enumerated() {
            if let parsed = parse(line: line), parsed.indent.isEmpty {
                slots.append(index)
                sections.append(section)
            } else if let first = line.first, !first.isWhitespace {
                section += 1
            }
        }
        let byID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let rank = Dictionary(items.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
        var childEnds: [Int] = []
        childEnds.reserveCapacity(slots.count)
        for line in slots {
            var end = line + 1
            while end < lines.count, let first = lines[end].first, first == " " || first == "\t" { end += 1 }
            childEnds.append(end)
        }
        var originals: [UUID: String] = [:]
        var childrenByID: [UUID: [String]] = [:]
        var members: [Int: [UUID]] = [:]
        for (slot, line) in slots.enumerated() {
            guard slot < noteIDs.count, let id = noteIDs[slot], byID[id] != nil else { continue }
            originals[id] = lines[line]
            childrenByID[id] = Array(lines[(line + 1)..<childEnds[slot]])
            members[sections[slot], default: []].append(id)
        }
        for key in Array(members.keys) where reorder { members[key]?.sort { (rank[$0] ?? 0) < (rank[$1] ?? 0) } }
        let bullet = slots.first.flatMap { parse(line: lines[$0])?.bullet } ?? "-"

        var replacements: [(range: Range<Int>, lines: [String])] = []
        var order: [UUID] = []
        for (slot, line) in slots.enumerated() {
            guard slot < noteIDs.count, let id = noteIDs[slot], byID[id] != nil,
                  var queue = members[sections[slot]], !queue.isEmpty else {
                // Only remove the deleted top-level task line; any indented detail lines stay untouched.
                replacements.append((line..<(line + 1), []))
                continue
            }
            let next = queue.removeFirst()
            members[sections[slot]] = queue
            order.append(next)
            guard let item = byID[next], let original = originals[next], let parsed = parse(line: original) else { continue }
            let untouched = parsed.title == item.title && parsed.done == item.done && parsed.due == item.due
            let renderedParent = untouched ? original
                : render(item, bullet: parsed.bullet) + (original.hasSuffix("\r") ? "\r" : "")
            if reorder {
                replacements.append((line..<childEnds[slot], [renderedParent] + (childrenByID[next] ?? [])))
            } else {
                replacements.append((line..<(line + 1), [renderedParent]))
            }
        }

        let extra = items.filter { originals[$0.id] == nil }
        var insertion: Int?
        if let lastEnd = childEnds.last {
            var delta = 0
            for rep in replacements where rep.range.upperBound <= lastEnd {
                delta += rep.lines.count - rep.range.count
            }
            insertion = lastEnd + delta
        }
        for rep in replacements.reversed() {
            lines.replaceSubrange(rep.range, with: rep.lines)
        }
        if !extra.isEmpty {
            let added = extra.map { render($0, bullet: bullet) + ending }
            order.append(contentsOf: extra.map(\.id))
            var at: Int
            if let insertion {
                at = insertion
            } else if let existing = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines) == heading }) {
                at = existing + 1
            } else {
                while lines.last?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true { lines.removeLast() }
                if !lines.isEmpty { lines.append(ending) }
                lines.append(heading + ending)
                at = lines.count
            }
            // Never past the empty piece that stands for the final newline.
            if at == lines.count, lines.last == "" { at -= 1 }
            lines.insert(contentsOf: added, at: max(at, 0))
            if lines.last != "" { lines.append("") }
        }
        return (lines.joined(separator: "\n"), order)
    }
}
