import Foundation

/// Turns the world into compact text for a model prompt, and a delta into an even shorter line block.
///
/// Token budget: the estimate is UTF-8 bytes over four, rounded up. For ASCII that is the usual characters over
/// four rule of thumb (assumed, not measured against a real tokenizer); for multibyte text it counts more, so it
/// errs high rather than low. The serializer shrinks names, then drops the least useful elements, until the text
/// fits, and says how many it dropped.
///
/// Privacy: names are filtered again here, so a state built by hand cannot leak. Element values are never
/// serialized at all, not even filtered: a field's contents are the user's text, and a name and a position are
/// enough to pick it. Secure fields are never in a state (the model drops them on ingest); a secure focus is
/// reported as the word "secure" only. The prompt carries no process identifier either.
public enum WorldSerializer {
    public static let stateTokenBudget = 600
    public static let deltaTokenBudget = 150
    public static let maxElements = 40

    public static func estimatedTokens(_ text: String) -> Int {
        (text.utf8.count + 3) / 4
    }

    // MARK: State

    public static func serialize(
        _ state: WorldState, bounds: DesktopRect, tokenBudget: Int = stateTokenBudget, maxElements: Int = maxElements
    ) -> String {
        // Only a window of the app in front is "front". Another app's window is background, and its controls are
        // not offered as the front window's. With no known front app the window is only "win".
        let frontPID = state.frontmostPID
        let front: WorldWindow? = {
            if let frontPID {
                return state.windows.first { $0.id == state.focusedWindowID && $0.pid == frontPID }
                    ?? state.windows.first { $0.pid == frontPID }
            }
            return state.windows.first { $0.id == state.focusedWindowID } ?? state.windows.first
        }()
        var header = ["W r\(state.revision)"]
        if let focus = state.focus {
            if focus.isSecure {
                header.append("focus secure")
            } else if let id = focus.elementID, let element = front?.elements.first(where: { $0.id == id }) {
                header.append("focus \(element.ref)")
            }
        }
        if let front {
            header.append("\(front.ref) \(frontPID == nil ? "win" : "front")")
        }
        for window in state.windows where window.id != front?.id {
            header.append("\(window.ref) bg n=\(window.elements.count)")
        }

        let ordered = prioritized(front?.elements ?? [], focusID: state.focus?.elementID)
        let capped = Array(ordered.prefix(maxElements))
        let droppedByCap = ordered.count - capped.count

        for nameLimit in [40, 24, 12, 6] {
            let lines = capped.map { elementLine($0, bounds: bounds, nameLimit: nameLimit) }
            let text = assemble(header: header, lines: lines, dropped: droppedByCap)
            if estimatedTokens(text) <= tokenBudget { return text }
        }
        var lines = capped.map { elementLine($0, bounds: bounds, nameLimit: 6) }
        var dropped = droppedByCap
        while !lines.isEmpty {
            lines.removeLast()
            dropped += 1
            let text = assemble(header: header, lines: lines, dropped: dropped)
            if estimatedTokens(text) <= tokenBudget { return text }
        }
        return assemble(header: header, lines: [], dropped: dropped)
    }

    // MARK: Delta

    public static func serialize(_ delta: WorldDelta, bounds: DesktopRect, tokenBudget: Int = deltaTokenBudget) -> String {
        let header = "D r\(delta.fromRevision)>\(delta.toRevision)"
        var parts: [(priority: Int, text: String)] = []
        for ref in delta.removedRefs { parts.append((0, "-\(ref)")) }
        if let focus = delta.focus {
            if focus.isSecure {
                parts.append((0, "focus secure"))
            } else if let id = focus.elementID {
                let ref = delta.focusedRef ?? (delta.added + delta.changed).first { $0.id == id }?.ref
                parts.append((0, ref.map { "focus \($0)" } ?? "focus moved"))
            } else {
                parts.append((0, "focus moved"))
            }
        }
        for nameLimit in [24, 12, 6] {
            var rows = parts.map(\.text)
            rows += delta.added.map { "+" + elementLine($0, bounds: bounds, nameLimit: nameLimit) }
            rows += delta.changed.map { "~" + elementLine($0, bounds: bounds, nameLimit: nameLimit) }
            let text = ([header] + rows).joined(separator: "\n")
            if estimatedTokens(text) <= tokenBudget { return text }
        }
        var rows = parts.map(\.text)
        rows += delta.added.map { "+" + elementLine($0, bounds: bounds, nameLimit: 6) }
        rows += delta.changed.map { "~" + elementLine($0, bounds: bounds, nameLimit: 6) }
        var dropped = 0
        while !rows.isEmpty {
            rows.removeLast()
            dropped += 1
            let text = ([header] + rows + ["+\(dropped) more"]).joined(separator: "\n")
            if estimatedTokens(text) <= tokenBudget { return text }
        }
        // Everything was clipped: still say how many rows were left out.
        return dropped > 0 ? [header, "+\(dropped) more"].joined(separator: "\n") : header
    }

    // MARK: Pieces

    private static func assemble(header: [String], lines: [String], dropped: Int) -> String {
        var all = header + lines
        if dropped > 0 { all.append("+\(dropped) more") }
        return all.joined(separator: "\n")
    }

    /// Focused first, then named actionable, then nameless actionable, then passive; reading order inside each.
    private static func prioritized(_ elements: [WorldElement], focusID: String?) -> [WorldElement] {
        func rank(_ element: WorldElement) -> Int {
            if let focusID, element.id == focusID { return 0 }
            if element.isActionable { return DesktopControlNameFilter.clean(element.name).isEmpty ? 2 : 1 }
            return 3
        }
        return elements.sorted { lhs, rhs in
            let lhsRank = rank(lhs)
            let rhsRank = rank(rhs)
            if lhsRank != rhsRank { return lhsRank < rhsRank }
            if lhs.y != rhs.y { return lhs.y < rhs.y }
            if lhs.x != rhs.x { return lhs.x < rhs.x }
            return lhs.id < rhs.id
        }
    }

    private static func abbreviation(for role: String) -> String {
        switch role {
        case "button": return "btn"
        case "link": return "lnk"
        case "tab": return "tab"
        case "radio": return "rad"
        case "checkbox": return "chk"
        case "menuitem": return "mnu"
        case "switch": return "sw"
        case "textfield": return "txt"
        default: return String(role.lowercased().filter { $0.isLetter || $0.isNumber }.prefix(4))
        }
    }

    private static func clipped(_ text: String, to limit: Int) -> String {
        guard text.count > limit else { return text }
        return String(text.prefix(max(limit - 1, 1))) + "~"
    }

    private static func elementLine(_ element: WorldElement, bounds: DesktopRect, nameLimit: Int) -> String {
        let name = DesktopControlNameFilter.clean(element.name)
        let nameText = name.isEmpty ? "#" : "\"\(clipped(name, to: nameLimit))\""
        return "\(element.ref) \(abbreviation(for: element.role)) \(nameText) \(position(element, bounds: bounds))"
    }

    /// Centre on the 0...1000 scale `DesktopControlMap` uses, so a pick maps straight to a click.
    private static func position(_ element: WorldElement, bounds: DesktopRect) -> String {
        guard bounds.isValid else { return "\(Int(element.centerX.rounded())),\(Int(element.centerY.rounded()))" }
        let x = (element.centerX - bounds.x) * 1000.0 / bounds.width
        let y = (element.centerY - bounds.y) * 1000.0 / bounds.height
        return "\(Int(x.rounded())),\(Int(y.rounded()))"
    }
}
