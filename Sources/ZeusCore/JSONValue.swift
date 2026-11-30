import Foundation

/// A loosely typed JSON value, used where ZEUS passes through payloads it does not own
/// (tool inputs from agent hooks, action parameters, bridge results).
public enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: JSONValue].self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }

    public subscript(key: String) -> JSONValue? {
        if case .object(let object) = self { return object[key] }
        return nil
    }

    public var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    public var arrayValue: [JSONValue]? {
        if case .array(let value) = self { return value }
        return nil
    }

    public var boolValue: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }

    public var numberValue: Double? {
        if case .number(let value) = self { return value }
        if case .string(let text) = self { return Double(text) }
        return nil
    }

    /// Words when a tool field has no string. A field that `stringValue` returns, once the five-scalar
    /// trim still has text, stays quiet. The key and the text are not spoken.
    public static func stringReadout(_ value: JSONValue, key: String, note: String = "") -> String {
        JSONStringReadout.title(value: value, key: key, note: note)
    }
}

/// Words when a tool payload field has no string.
///
/// A field that `stringValue` returns, once space, tab, newline, carriage return, and U+00A0 are
/// trimmed and text remains, stays quiet. A key that is empty or only those five scalars speaks
/// `No key`. A missing field, a null, or any other JSON kind speaks `Missing`. A string that is
/// empty or only those five scalars speaks `Empty`. A note is trimmed to those five scalars.
/// U+200B, U+000B, and U+3000 stay. The key and the text are not spoken.
public enum JSONStringReadout {
    /// Space, tab, newline, carriage return, and no-break space.
    /// A zero-width space, a vertical tab, and an ideographic space stay.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a note is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedNote(_ raw: String) -> String {
        let scalars = raw.unicodeScalars
        var start = scalars.startIndex
        var end = scalars.endIndex
        while start < end, blankScalars.contains(scalars[start]) {
            start = scalars.index(after: start)
        }
        while end > start {
            let previous = scalars.index(before: end)
            if blankScalars.contains(scalars[previous]) {
                end = previous
            } else {
                break
            }
        }
        return String(String.UnicodeScalarView(scalars[start..<end]))
    }

    /// Empty when the field is a string that still has text. Otherwise the reason, then the trimmed note.
    public static func title(value: JSONValue, key: String, note: String) -> String {
        let id = trimmedNote(key)
        let head: String
        if id.isEmpty {
            head = "No key"
        } else if let text = value[id]?.stringValue {
            if trimmedNote(text).isEmpty {
                head = "Empty"
            } else {
                return ""
            }
        } else {
            head = "Missing"
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}
