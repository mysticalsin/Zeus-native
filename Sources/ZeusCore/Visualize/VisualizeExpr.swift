import Foundation

/// Safe, bounded, zero-`eval` declarative math expression parser and evaluator for Visualize rigs.
///
/// Supports numeric literals, string literals (`'rocket'`), variables (`t`, `variant`, slider ids,
/// prior sim fields), arithmetic (`+ - * / % ^`), comparisons (`< <= > >= == !=`), boolean logic
/// (`&& || !`), ternary (`cond ? a : b`), and math functions (`if`, `min`, `max`, `clamp`, `lerp`,
/// `smoothstep`, `sin`, `cos`, `abs`, `exp`, `sqrt`, `pow`, `floor`, `ceil`, `round`, `bump`).
public struct VisualizeExpr: Equatable, Sendable {
    public struct Context: Sendable {
        public var numbers: [String: Double]
        public var strings: [String: String]

        public init(numbers: [String: Double] = [:], strings: [String: String] = [:]) {
            self.numbers = numbers
            self.strings = strings
        }
    }

    private enum Token: Equatable, Sendable {
        case number(Double)
        case string(String)
        case ident(String)
        case op(String)
        case lParen
        case rParen
        case comma
        case question
        case colon
    }

    private indirect enum Node: Equatable, Sendable {
        case number(Double)
        case string(String)
        case ident(String)
        case unary(String, Node)
        case binary(String, Node, Node)
        case ternary(Node, Node, Node)
        case call(String, [Node])
    }

    private enum Value: Sendable {
        case number(Double)
        case string(String)

        var asNumber: Double {
            switch self {
            case .number(let v): v.isFinite ? v : 0
            case .string(let s): Double(s).flatMap { $0.isFinite ? $0 : nil } ?? 0
            }
        }

        var asBool: Bool {
            switch self {
            case .number(let v): v.isFinite && abs(v) > 1e-9
            case .string(let s): !s.isEmpty
            }
        }
    }

    public static let maxTokens = 256
    public static let maxDepth = 32

    public let source: String
    private let root: Node?

    public init(_ source: String) {
        self.source = source
        if let tokens = Self.tokenize(source), !tokens.isEmpty {
            var parser = Parser(tokens: tokens)
            self.root = parser.parseExpression(depth: 0)
        } else {
            self.root = nil
        }
    }

    public var isValid: Bool { root != nil }

    /// Evaluates the compiled AST to a guaranteed finite Double (0 on invalid/non-finite results).
    public func evaluate(in context: Context) -> Double {
        guard let root else { return 0 }
        let value = eval(root, in: context, depth: 0).asNumber
        return value.isFinite ? value : 0
    }

    // MARK: - Tokenizer

    private static func tokenize(_ input: String) -> [Token]? {
        var tokens: [Token] = []
        let chars = Array(input)
        var i = 0
        while i < chars.count {
            if tokens.count >= maxTokens { return nil }
            let ch = chars[i]
            if ch.isWhitespace {
                i += 1
                continue
            }
            if ch == "(" { tokens.append(.lParen); i += 1; continue }
            if ch == ")" { tokens.append(.rParen); i += 1; continue }
            if ch == "," { tokens.append(.comma); i += 1; continue }
            if ch == "?" { tokens.append(.question); i += 1; continue }
            if ch == ":" { tokens.append(.colon); i += 1; continue }

            // Two-character operators
            if i + 1 < chars.count {
                let two = String([ch, chars[i + 1]])
                if ["==", "!=", "<=", ">=", "&&", "||", "**"].contains(two) {
                    tokens.append(.op(two == "**" ? "^" : two))
                    i += 2
                    continue
                }
            }
            if "+-*/%^<>!".contains(ch) {
                tokens.append(.op(String(ch)))
                i += 1
                continue
            }
            // String literal ('...' or "...")
            if ch == "'" || ch == "\"" {
                let quote = ch
                i += 1
                var buf = ""
                while i < chars.count && chars[i] != quote {
                    if chars[i] == "\\", i + 1 < chars.count {
                        i += 1
                    }
                    buf.append(chars[i])
                    i += 1
                }
                guard i < chars.count else { return nil }
                i += 1
                tokens.append(.string(buf))
                continue
            }
            // Number literal
            if ch.isNumber || (ch == "." && i + 1 < chars.count && chars[i + 1].isNumber) {
                let start = i
                var seenDot = (ch == ".")
                i += 1
                while i < chars.count {
                    let c = chars[i]
                    if c.isNumber {
                        i += 1
                    } else if c == "." && !seenDot {
                        seenDot = true
                        i += 1
                    } else if (c == "e" || c == "E"), i + 1 < chars.count {
                        let next = chars[i + 1]
                        if next.isNumber || ((next == "+" || next == "-") && i + 2 < chars.count && chars[i + 2].isNumber) {
                            i += (next == "+" || next == "-") ? 2 : 1
                        } else {
                            break
                        }
                    } else {
                        break
                    }
                }
                let raw = String(chars[start..<i])
                guard let val = Double(raw), val.isFinite else { return nil }
                tokens.append(.number(val))
                continue
            }
            // Identifier (letters, digits, underscore, dot for sim.foo)
            if ch.isLetter || ch == "_" {
                let start = i
                i += 1
                while i < chars.count && (chars[i].isLetter || chars[i].isNumber || chars[i] == "_" || chars[i] == ".") {
                    i += 1
                }
                tokens.append(.ident(String(chars[start..<i])))
                continue
            }
            return nil
        }
        return tokens
    }

    // MARK: - Recursive Descent Parser

    private struct Parser {
        let tokens: [Token]
        var pos = 0

        var peek: Token? { pos < tokens.count ? tokens[pos] : nil }

        mutating func consume() -> Token? {
            guard pos < tokens.count else { return nil }
            let t = tokens[pos]
            pos += 1
            return t
        }

        mutating func parseExpression(depth: Int) -> Node? {
            guard depth <= maxDepth else { return nil }
            guard let expr = parseTernary(depth: depth) else { return nil }
            return pos == tokens.count ? expr : nil
        }

        mutating func parseTernary(depth: Int) -> Node? {
            guard depth <= maxDepth else { return nil }
            guard let cond = parseOr(depth: depth) else { return nil }
            if peek == .question {
                _ = consume()
                guard let yes = parseTernary(depth: depth + 1), peek == .colon else { return nil }
                _ = consume()
                guard let no = parseTernary(depth: depth + 1) else { return nil }
                return .ternary(cond, yes, no)
            }
            return cond
        }

        mutating func parseOr(depth: Int) -> Node? {
            guard depth <= maxDepth, var lhs = parseAnd(depth: depth) else { return nil }
            while peek == .op("||") {
                _ = consume()
                guard let rhs = parseAnd(depth: depth) else { return nil }
                lhs = .binary("||", lhs, rhs)
            }
            return lhs
        }

        mutating func parseAnd(depth: Int) -> Node? {
            guard depth <= maxDepth, var lhs = parseEquality(depth: depth) else { return nil }
            while peek == .op("&&") {
                _ = consume()
                guard let rhs = parseEquality(depth: depth) else { return nil }
                lhs = .binary("&&", lhs, rhs)
            }
            return lhs
        }

        mutating func parseEquality(depth: Int) -> Node? {
            guard depth <= maxDepth, var lhs = parseComparison(depth: depth) else { return nil }
            while case .op(let op) = peek, op == "==" || op == "!=" {
                _ = consume()
                guard let rhs = parseComparison(depth: depth) else { return nil }
                lhs = .binary(op, lhs, rhs)
            }
            return lhs
        }

        mutating func parseComparison(depth: Int) -> Node? {
            guard depth <= maxDepth, var lhs = parseAdditive(depth: depth) else { return nil }
            while case .op(let op) = peek, ["<", "<=", ">", ">="].contains(op) {
                _ = consume()
                guard let rhs = parseAdditive(depth: depth) else { return nil }
                lhs = .binary(op, lhs, rhs)
            }
            return lhs
        }

        mutating func parseAdditive(depth: Int) -> Node? {
            guard depth <= maxDepth, var lhs = parseMultiplicative(depth: depth) else { return nil }
            while case .op(let op) = peek, op == "+" || op == "-" {
                _ = consume()
                guard let rhs = parseMultiplicative(depth: depth) else { return nil }
                lhs = .binary(op, lhs, rhs)
            }
            return lhs
        }

        mutating func parseMultiplicative(depth: Int) -> Node? {
            guard depth <= maxDepth, var lhs = parseUnary(depth: depth) else { return nil }
            while case .op(let op) = peek, op == "*" || op == "/" || op == "%" {
                _ = consume()
                guard let rhs = parseUnary(depth: depth) else { return nil }
                lhs = .binary(op, lhs, rhs)
            }
            return lhs
        }

        mutating func parseUnary(depth: Int) -> Node? {
            guard depth <= maxDepth else { return nil }
            if case .op(let op) = peek, op == "-" || op == "+" || op == "!" {
                _ = consume()
                guard let operand = parseUnary(depth: depth + 1) else { return nil }
                return .unary(op, operand)
            }
            return parsePower(depth: depth)
        }

        mutating func parsePower(depth: Int) -> Node? {
            guard depth <= maxDepth, let base = parsePrimary(depth: depth) else { return nil }
            if peek == .op("^") {
                _ = consume()
                guard let exp = parseUnary(depth: depth + 1) else { return nil }
                return .binary("^", base, exp)
            }
            return base
        }

        mutating func parsePrimary(depth: Int) -> Node? {
            guard depth <= maxDepth, let tok = consume() else { return nil }
            switch tok {
            case .number(let n):
                return .number(n)
            case .string(let s):
                return .string(s)
            case .ident(let name):
                if peek == .lParen {
                    _ = consume()
                    var args: [Node] = []
                    if peek != .rParen {
                        while true {
                            guard args.count < 8, let arg = parseTernary(depth: depth + 1) else { return nil }
                            args.append(arg)
                            if peek == .comma {
                                _ = consume()
                            } else {
                                break
                            }
                        }
                    }
                    guard consume() == .rParen else { return nil }
                    return .call(name.lowercased(), args)
                }
                return .ident(name)
            case .lParen:
                guard let inner = parseTernary(depth: depth + 1), consume() == .rParen else { return nil }
                return inner
            default:
                return nil
            }
        }
    }

    // MARK: - Evaluator

    private static let maxEvalDepth = 160

    private func eval(_ node: Node, in ctx: Context, depth: Int) -> Value {
        guard depth <= Self.maxEvalDepth else { return .number(0) }
        switch node {
        case .number(let n):
            return .number(n)
        case .string(let s):
            return .string(s)
        case .ident(let name):
            if let num = ctx.numbers[name] { return .number(num) }
            if let str = ctx.strings[name] { return .string(str) }
            switch name.lowercased() {
            case "pi": return .number(.pi)
            case "true": return .number(1)
            case "false": return .number(0)
            default:
                if name.hasPrefix("sim."), let num = ctx.numbers[String(name.dropFirst(4))] {
                    return .number(num)
                }
                return .number(0)
            }
        case .unary(let op, let child):
            let v = eval(child, in: ctx, depth: depth + 1)
            switch op {
            case "-": return .number(-v.asNumber)
            case "+": return .number(v.asNumber)
            case "!": return .number(v.asBool ? 0 : 1)
            default: return .number(0)
            }
        case .ternary(let cond, let yes, let no):
            return eval(cond, in: ctx, depth: depth + 1).asBool
                ? eval(yes, in: ctx, depth: depth + 1)
                : eval(no, in: ctx, depth: depth + 1)
        case .binary(let op, let lhs, let rhs):
            if op == "&&" {
                guard eval(lhs, in: ctx, depth: depth + 1).asBool else { return .number(0) }
                return .number(eval(rhs, in: ctx, depth: depth + 1).asBool ? 1 : 0)
            }
            if op == "||" {
                if eval(lhs, in: ctx, depth: depth + 1).asBool { return .number(1) }
                return .number(eval(rhs, in: ctx, depth: depth + 1).asBool ? 1 : 0)
            }
            let a = eval(lhs, in: ctx, depth: depth + 1)
            let b = eval(rhs, in: ctx, depth: depth + 1)
            if op == "==" || op == "!=" {
                let eq: Bool
                switch (a, b) {
                case (.string(let sa), .string(let sb)):
                    eq = sa.caseInsensitiveCompare(sb) == .orderedSame
                case (.number(let na), .number(let nb)):
                    eq = abs(na - nb) < 1e-9
                case (.string, .number), (.number, .string):
                    eq = false
                }
                return .number((op == "==" ? eq : !eq) ? 1 : 0)
            }
            let x = a.asNumber
            let y = b.asNumber
            switch op {
            case "+": return .number(x + y)
            case "-": return .number(x - y)
            case "*": return .number(x * y)
            case "/": return .number(abs(y) > 1e-12 ? x / y : 0)
            case "%": return .number(abs(y) > 1e-12 ? x.truncatingRemainder(dividingBy: y) : 0)
            case "^": return .number(pow(x, max(-32, min(32, y))))
            case "<": return .number(x < y ? 1 : 0)
            case "<=": return .number(x <= y ? 1 : 0)
            case ">": return .number(x > y ? 1 : 0)
            case ">=": return .number(x >= y ? 1 : 0)
            default: return .number(0)
            }
        case .call(let name, let args):
            if name == "if", args.count == 3 {
                return eval(args[0], in: ctx, depth: depth + 1).asBool
                    ? eval(args[1], in: ctx, depth: depth + 1)
                    : eval(args[2], in: ctx, depth: depth + 1)
            }
            let nums = args.map { eval($0, in: ctx, depth: depth + 1).asNumber }
            switch (name, nums.count) {
            case ("abs", 1): return .number(abs(nums[0]))
            case ("sin", 1): return .number(sin(nums[0]))
            case ("cos", 1): return .number(cos(nums[0]))
            case ("tan", 1): return .number(tan(nums[0]))
            case ("sqrt", 1): return .number(nums[0] >= 0 ? sqrt(nums[0]) : 0)
            case ("exp", 1): return .number(exp(max(-40, min(40, nums[0]))))
            case ("floor", 1): return .number(floor(nums[0]))
            case ("ceil", 1): return .number(ceil(nums[0]))
            case ("round", 1): return .number(nums[0].rounded())
            case ("bump", 1): return .number(VisualizeMotionMath.bump(nums[0]))
            case ("ease", 1), ("easeinout", 1): return .number(VisualizeMotionMath.easeInOut(nums[0]))
            case ("min", 2): return .number(min(nums[0], nums[1]))
            case ("max", 2): return .number(max(nums[0], nums[1]))
            case ("pow", 2): return .number(pow(nums[0], max(-32, min(32, nums[1]))))
            case ("clamp", 3):
                let lo = min(nums[1], nums[2])
                let hi = max(nums[1], nums[2])
                return .number(min(hi, max(lo, nums[0])))
            case ("lerp", 3):
                return .number(VisualizeMotionMath.lerp(nums[0], nums[1], nums[2]))
            case ("smoothstep", 3):
                let e0 = nums[0], e1 = nums[1], x = nums[2]
                let t = VisualizeMotionMath.clamp01(abs(e1 - e0) > 1e-12 ? (x - e0) / (e1 - e0) : 0)
                return .number(t * t * (3 - 2 * t))
            default:
                return .number(0)
            }
        }
    }
}
