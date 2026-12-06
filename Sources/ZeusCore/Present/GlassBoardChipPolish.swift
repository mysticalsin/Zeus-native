import Foundation

/// Pass 2 of the glass board's tool chips: a row above the Dock, with a selection pill,
/// a focus ring, and a press that uses the shared motion tokens.
///
/// Coordinates are AppKit global points. The origin is the bottom left, so a larger y is higher
/// on the screen. The row does not draw a stroke, read the screen, or open a window.
public enum GlassBoardChipPolish {
    public static let panelLevel = 25
    public static let dockGap = 12.0
    public static let autoHideReserve = 20.0
    public static let chipHeight = 44.0
    public static let chipMinWidth = 58.0
    public static let chipGap = 6.0
    public static let rowPad = 8.0
    public static let screenMargin = 8.0
    public static let maxRows = 3
    public static let boardRadius = 22.0
    public static let chipRadius = 14.0
    public static let hairline = 1.0
    public static let focusRing = 2.0
    public static let pillInset = 3.0
    public static let horizontalPad = 12.0
    public static let symbolSlot = 16.0
    public static let titleAdvance = 7.5
    public static let checkSlot = 14.0
    public static let contentGap = 4.0
    public static let titleSize = 11.5
    public static let symbolSize = 13.0
    public static let boardFill = 0.78
    public static let boardFillSolid = 1.0
    /// The one press scale and the one page spring. Reduce Motion uses neither.
    public static let pressScale = MotionTokens.pressScale
    public static let pressDuration = MotionTokens.pressDuration
    public static let selectionResponse = MotionTokens.panelResize.response
    public static let selectionDamping = MotionTokens.panelResize.damping

    public struct Spec: Equatable, Sendable {
        public var id: String
        public var title: String
        public var symbol: String
        public var takesClick: Bool
        public var isTool: Bool
        public var isDismiss: Bool

        public init(id: String, title: String, symbol: String, takesClick: Bool, isTool: Bool, isDismiss: Bool) {
            self.id = id
            self.title = title
            self.symbol = symbol
            self.takesClick = takesClick
            self.isTool = isTool
            self.isDismiss = isDismiss
        }
    }

    /// Glass is a label. The tools follow, in tool order. Done is last.
    public static let catalog: [Spec] = [
        Spec(id: "glass", title: "Glass", symbol: "", takesClick: false, isTool: false, isDismiss: false),
        Spec(id: "select", title: "Select", symbol: "cursorarrow", takesClick: true, isTool: true, isDismiss: false),
        Spec(id: "box", title: "Box", symbol: "square", takesClick: true, isTool: true, isDismiss: false),
        Spec(id: "oval", title: "Oval", symbol: "circle", takesClick: true, isTool: true, isDismiss: false),
        Spec(id: "diamond", title: "Diamond", symbol: "rhombus", takesClick: true, isTool: true, isDismiss: false),
        Spec(id: "arrow", title: "Arrow", symbol: "arrow.up.right", takesClick: true, isTool: true, isDismiss: false),
        Spec(id: "pen", title: "Pen", symbol: "pencil", takesClick: true, isTool: true, isDismiss: false),
        Spec(id: "note", title: "Note", symbol: "note.text", takesClick: true, isTool: true, isDismiss: false),
        Spec(id: "done", title: "Done", symbol: "checkmark", takesClick: true, isTool: false, isDismiss: true),
    ]

    public enum DockEdge: String, Equatable, Sendable {
        case bottom, left, right
    }

    public enum Fill: String, Equatable, Sendable {
        case none, raised, pressed, pill
    }

    public enum Ink: String, Equatable, Sendable {
        case primary, secondary, onPill
    }

    /// How one chip is drawn. The check and the ring carry selection and focus when color is not enough.
    public struct Face: Equatable, Sendable {
        public var fill: Fill
        public var ink: Ink
        public var ring: Double
        public var scale: Double
        public var showsCheck: Bool
        public var showsTitle: Bool
    }

    public struct Layout: Equatable, Sendable {
        public var board: Rect
        public var chips: [Chip]
        public var panelLevel: Int
        public var dockEdge: DockEdge

        public init(board: Rect, chips: [Chip], panelLevel: Int, dockEdge: DockEdge) {
            self.board = board
            self.chips = chips
            self.panelLevel = panelLevel
            self.dockEdge = dockEdge
        }
    }

    public struct State: Equatable, Sendable {
        public var selected: String
        public var focused: String
        public var pressed: String?
        public var travel: Double
        public var dismissed: Bool

        public init(selected: String, focused: String, pressed: String?, travel: Double, dismissed: Bool) {
            self.selected = selected
            self.focused = focused
            self.pressed = pressed
            self.travel = travel
            self.dismissed = dismissed
        }

        public static let initial = State(selected: "select", focused: "select", pressed: nil, travel: 0, dismissed: false)
    }

    public enum Key: Equatable, Sendable {
        case left, right, escape, confirm
    }

    /// The menu bar is the top gap. The Dock is the widest of the other three gaps.
    /// A visible frame with no Dock gap is treated as an auto-hidden bottom Dock.
    public static func measure(screen: Rect, visible: Rect) -> (menuBar: Double, edge: DockEdge, thickness: Double, reserved: Double)? {
        guard screen.isUsable, visible.isUsable else { return nil }
        guard visible.minX >= screen.minX - 0.5, visible.minY >= screen.minY - 0.5,
              visible.maxX <= screen.maxX + 0.5, visible.maxY <= screen.maxY + 0.5 else { return nil }
        let top = max(0, screen.maxY - visible.maxY)
        let bottom = max(0, visible.minY - screen.minY)
        let left = max(0, visible.minX - screen.minX)
        let right = max(0, screen.maxX - visible.maxX)
        let sides: [(DockEdge, Double)] = [(.bottom, bottom), (.left, left), (.right, right)]
        let dock = sides.max { $0.1 < $1.1 } ?? (.bottom, 0)
        if dock.1 < 1 { return (top, .bottom, 0, autoHideReserve) }
        return (top, dock.0, dock.1, 0)
    }

    /// Lays the chips out inside the screen, clear of the menu bar and the Dock.
    /// Titles stay when wrapping into `maxRows` can hold them. Controls shrink only after that.
    /// Each line is centered on the board. Later lines sit higher, so a wrap stays above the Dock.
    public static func layout(
        screen: Rect,
        menuBar: Double,
        dockEdge: DockEdge,
        dockThickness: Double,
        dockReserved: Double,
        selected: String
    ) -> Layout? {
        guard screen.isUsable, menuBar.isFinite, dockThickness.isFinite, dockReserved.isFinite else { return nil }
        guard menuBar >= 0, dockThickness >= 0, dockReserved >= 0 else { return nil }
        guard menuBar + screenMargin < screen.height else { return nil }
        guard let region = placementRegion(screen: screen, menuBar: menuBar, dockEdge: dockEdge, dockThickness: dockThickness, dockReserved: dockReserved) else { return nil }
        let limit = region.width - 2 * rowPad
        guard limit >= chipMinWidth else { return nil }
        let preferred = catalog.map { preferredWidth($0) }
        let shrunk = catalog.map { spec -> Double in
            spec.id == "glass" ? preferredWidth(spec) : chipMinWidth
        }
        let packed: ([[Int]], [Double])
        if let lines = pack(preferred, limit: limit), lines.count <= maxRows {
            packed = (lines, preferred)
        } else if let lines = pack(shrunk, limit: limit), lines.count <= maxRows {
            packed = (lines, shrunk)
        } else {
            return nil
        }
        let lines = packed.0
        let widths = packed.1
        let lineWidths = lines.map { line -> Double in
            line.reduce(0) { $0 + widths[$1] } + chipGap * Double(max(0, line.count - 1))
        }
        guard let longest = lineWidths.max() else { return nil }
        let boardWidth = longest + 2 * rowPad
        let boardHeight = chipHeight * Double(lines.count) + chipGap * Double(max(0, lines.count - 1)) + 2 * rowPad
        guard boardWidth <= region.width + 0.001, boardHeight <= region.height + 0.001 else { return nil }
        var boardX = region.midX - boardWidth / 2
        boardX = min(max(boardX, region.minX), region.maxX - boardWidth)
        let board = Rect(x: boardX, y: region.minY, width: boardWidth, height: boardHeight)
        var chips: [Chip] = []
        for (lineIndex, line) in lines.enumerated() {
            let y = board.minY + rowPad + Double(lineIndex) * (chipHeight + chipGap)
            let content = lineWidths[lineIndex]
            var x = board.minX + (boardWidth - content) / 2
            for index in line {
                let spec = catalog[index]
                let frame = Rect(x: x, y: y, width: widths[index], height: chipHeight)
                let full = preferredWidth(spec)
                chips.append(Chip(
                    id: spec.id, title: spec.title, symbol: spec.symbol,
                    takesClick: spec.takesClick, isTool: spec.isTool, isDismiss: spec.isDismiss,
                    frame: frame, showsCheck: spec.isTool && spec.id == selected,
                    showsTitle: widths[index] + 0.001 >= full))
                x += widths[index] + chipGap
            }
        }
        guard chips.allSatisfy({ board.contains(rect: $0.frame) && region.contains(rect: $0.frame) }) else { return nil }
        return Layout(board: board, chips: chips, panelLevel: panelLevel, dockEdge: dockEdge)
    }

    public static func preferredWidth(id: String) -> Double? {
        catalog.first { $0.id == id }.map { preferredWidth($0) }
    }

    /// The white pill for a selected tool, inset so the focus ring can sit on the chip edge.
    public static func selectionPill(_ chip: Rect) -> Rect? {
        let width = chip.width - 2 * pillInset
        let height = chip.height - 2 * pillInset
        guard chip.isUsable, width > 0, height > 0 else { return nil }
        return Rect(x: chip.x + pillInset, y: chip.y + pillInset, width: width, height: height)
    }

    public static func boardOpacity(reduceTransparency: Bool) -> Double {
        reduceTransparency ? boardFillSolid : boardFill
    }

    public static func face(chip: Chip, state: State, reduceMotion: Bool) -> Face {
        let selected = chip.isTool && state.selected == chip.id
        let pressed = state.pressed == chip.id && chip.takesClick
        let focused = state.focused == chip.id && chip.takesClick
        let fill: Fill
        if selected {
            fill = .pill
        } else if pressed {
            fill = .pressed
        } else if chip.isDismiss {
            fill = .raised
        } else {
            fill = .none
        }
        let ink: Ink = selected ? .onPill : (chip.takesClick ? .primary : .secondary)
        let ring = focused ? focusRing : (chip.isDismiss ? hairline : 0)
        let scale = pressed && !reduceMotion ? pressScale : 1
        return Face(fill: fill, ink: ink, ring: ring, scale: scale, showsCheck: selected, showsTitle: chip.showsTitle)
    }

    /// Words for the chip. Selection and focus are both named, so neither is color alone.
    public static func spokenValue(chip: Chip, state: State) -> String {
        guard chip.takesClick else { return "" }
        let selected = chip.isTool && state.selected == chip.id
        let focused = state.focused == chip.id
        switch (selected, focused) {
        case (true, true): return "Selected, focused"
        case (true, false): return "Selected"
        case (false, true): return "Focused"
        case (false, false): return "Not selected"
        }
    }

    public static func spokenHint(chip: Chip) -> String {
        if chip.isDismiss { return "Hides the board" }
        if chip.isTool { return "Chooses this tool" }
        return ""
    }

    public static func dockBand(screen: Rect, dockEdge: DockEdge, dockThickness: Double, dockReserved: Double) -> Rect? {
        guard screen.isUsable, dockThickness.isFinite, dockReserved.isFinite, dockThickness >= 0, dockReserved >= 0 else { return nil }
        let thick = dockThickness > 0 ? dockThickness : dockReserved
        guard thick > 0 else { return nil }
        switch dockEdge {
        case .bottom:
            return Rect(x: screen.x, y: screen.y, width: screen.width, height: thick)
        case .left:
            return Rect(x: screen.x, y: screen.y, width: thick, height: screen.height)
        case .right:
            return Rect(x: screen.maxX - thick, y: screen.y, width: thick, height: screen.height)
        }
    }

    /// True when every chip, including Done, stays out of the Dock band by `dockGap`.
    public static func clearsDock(_ layout: Layout, band: Rect) -> Bool {
        for chip in layout.chips {
            if chip.frame.intersects(band) { return false }
            switch layout.dockEdge {
            case .bottom:
                if chip.frame.minY < band.maxY + dockGap - 0.001 { return false }
            case .left:
                if chip.frame.minX < band.maxX + dockGap - 0.001 { return false }
            case .right:
                if chip.frame.maxX > band.minX - dockGap + 0.001 { return false }
            }
        }
        return true
    }

    /// A chip that takes a click returns its id. The Glass label and the empty board return nil.
    public static func hit(_ layout: Layout, x: Double, y: Double) -> String? {
        guard x.isFinite, y.isFinite else { return nil }
        for chip in layout.chips.reversed() where chip.frame.contains(x, y) {
            return chip.takesClick ? chip.id : nil
        }
        return nil
    }

    public static func press(_ id: String, state: State, layout: Layout) -> State {
        guard let chip = layout.chips.first(where: { $0.id == id }), chip.takesClick else { return state }
        var next = state
        next.pressed = id
        return next
    }

    /// The pointer left the chip, or Escape landed. The selected tool stays.
    public static func cancelPress(_ state: State) -> State {
        var next = state
        next.pressed = nil
        next.travel = 0
        return next
    }

    public static func release(_ id: String, state: State, layout: Layout, reduceMotion: Bool) -> State {
        if let pressed = state.pressed, pressed != id { return cancelPress(state) }
        guard let chip = layout.chips.first(where: { $0.id == id }), chip.takesClick else { return state }
        var next = state
        next.pressed = nil
        next.focused = id
        if chip.isDismiss {
            next.dismissed = true
            next.travel = 0
            return next
        }
        let from = layout.chips.first { $0.id == state.selected }
        next.selected = id
        next.dismissed = false
        if reduceMotion || from?.id == id || from == nil {
            next.travel = 0
        } else if let from {
            let dx = chip.frame.midX - from.frame.midX
            let dy = chip.frame.midY - from.frame.midY
            let distance = (dx * dx + dy * dy).squareRoot()
            next.travel = distance > 0.5 ? distance : 0
        }
        return next
    }

    /// Arrow keys follow tool order: the first line, then the line above it. They move focus only.
    public static func key(_ key: Key, state: State, layout: Layout, reduceMotion: Bool) -> State {
        let clickable = layout.chips.filter(\.takesClick).map(\.id)
        switch key {
        case .left, .right:
            guard let index = clickable.firstIndex(of: state.focused), !clickable.isEmpty else { return state }
            let step = key == .right ? 1 : -1
            let moved = (index + step + clickable.count) % clickable.count
            var next = state
            next.focused = clickable[moved]
            next.pressed = nil
            return next
        case .escape:
            var next = cancelPress(state)
            next.focused = state.selected
            return next
        case .confirm:
            return release(state.focused, state: state, layout: layout, reduceMotion: reduceMotion)
        }
    }

    private static func preferredWidth(_ spec: Spec) -> Double {
        let text = titleAdvance * Double(spec.title.count)
        let pieces: Double
        if spec.symbol.isEmpty {
            pieces = text
        } else if spec.isTool {
            pieces = symbolSlot + contentGap + text + contentGap + checkSlot
        } else {
            pieces = symbolSlot + contentGap + text
        }
        return max(chipMinWidth, horizontalPad * 2 + pieces)
    }

    private static func pack(_ widths: [Double], limit: Double) -> [[Int]]? {
        var lines: [[Int]] = []
        var current: [Int] = []
        var used = 0.0
        for (index, width) in widths.enumerated() {
            guard width <= limit + 0.001 else { return nil }
            let next = current.isEmpty ? width : used + chipGap + width
            if next <= limit + 0.001 {
                current.append(index)
                used = next
            } else {
                lines.append(current)
                current = [index]
                used = width
            }
        }
        if !current.isEmpty { lines.append(current) }
        return lines.isEmpty ? nil : lines
    }

    private static func placementRegion(screen: Rect, menuBar: Double, dockEdge: DockEdge, dockThickness: Double, dockReserved: Double) -> Rect? {
        let clear = dockThickness + (dockThickness > 0 ? 0 : dockReserved) + dockGap
        guard clear.isFinite, clear > 0 else { return nil }
        var minX = screen.minX + screenMargin
        var maxX = screen.maxX - screenMargin
        var minY = screen.minY + screenMargin
        let maxY = screen.maxY - menuBar - screenMargin
        switch dockEdge {
        case .bottom:
            minY = screen.minY + clear
        case .left:
            minX = screen.minX + clear
        case .right:
            maxX = screen.maxX - clear
        }
        guard minX < maxX, minY < maxY else { return nil }
        return Rect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

extension GlassBoardChipPolish {
    public struct Rect: Equatable, Sendable {
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double

        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }

        public var minX: Double { x }
        public var minY: Double { y }
        public var maxX: Double { x + width }
        public var maxY: Double { y + height }
        public var midX: Double { x + width / 2 }
        public var midY: Double { y + height / 2 }

        public var isUsable: Bool {
            x.isFinite && y.isFinite && width.isFinite && height.isFinite && width > 0 && height > 0
        }

        public func contains(_ px: Double, _ py: Double) -> Bool {
            px >= minX && px < maxX && py >= minY && py < maxY
        }

        public func contains(rect: Rect) -> Bool {
            rect.minX >= minX - 0.001 && rect.minY >= minY - 0.001 && rect.maxX <= maxX + 0.001 && rect.maxY <= maxY + 0.001
        }

        public func intersects(_ other: Rect) -> Bool {
            minX < other.maxX && maxX > other.minX && minY < other.maxY && maxY > other.minY
        }
    }

    public struct Chip: Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var symbol: String
        public var takesClick: Bool
        public var isTool: Bool
        public var isDismiss: Bool
        public var frame: Rect
        public var showsCheck: Bool
        public var showsTitle: Bool

        public init(id: String, title: String, symbol: String, takesClick: Bool, isTool: Bool, isDismiss: Bool, frame: Rect, showsCheck: Bool, showsTitle: Bool) {
            self.id = id
            self.title = title
            self.symbol = symbol
            self.takesClick = takesClick
            self.isTool = isTool
            self.isDismiss = isDismiss
            self.frame = frame
            self.showsCheck = showsCheck
            self.showsTitle = showsTitle
        }
    }
}
