import CZeusVisual
import Foundation

/// Safe Swift bridge over Wave 3 Rust engines (`calc`, `units`, `emoji`, `url`, `agents`)
/// linked through `CZeusVisual`.
enum ZeusRustToolsBridge {
    struct CalcHit: Equatable, Sendable {
        var value: Double
        var formatted: String
        var detail: String
    }

    struct EmojiHit: Equatable, Sendable, Identifiable {
        var id: String { "\(glyph):\(name)" }
        var glyph: String
        var name: String
        var category: String
    }

    struct CleanURLHit: Equatable, Sendable {
        enum Status: Int32, Sendable {
            case notURL = 0
            case kept = 1
            case cleaned = 2
            case plain = 3
        }
        var status: Status
        var cleaned: String
        var strippedCount: Int
    }

    struct ParsedAgentRecord: Equatable, Sendable {
        var timestamp: String
        var model: String
        var project: String
        var inputTokens: Int
        var outputTokens: Int
        var cacheWriteTokens: Int
        var cacheReadTokens: Int
    }

    nonisolated static func evaluateQuery(_ query: String) -> CalcHit? {
        let input = Array(query.utf8)
        var out = [UInt8](repeating: 0, count: 2048)
        var written: Int = 0
        var value: Double = 0
        let matched = input.withUnsafeBufferPointer { inBuf in
            out.withUnsafeMutableBufferPointer { outBuf in
                zeus_utils_calc_eval(inBuf.baseAddress, inBuf.count, outBuf.baseAddress, outBuf.count, &written, &value)
            }
        }
        guard matched != 0, value.isFinite, written > 0, written <= out.count else { return nil }
        let str = String(decoding: out[0..<written], as: UTF8.self)
        let parts = str.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
        let formatted = parts.first.map(String.init) ?? str
        let detail = parts.count > 1 ? String(parts[1]) : query
        return CalcHit(value: value, formatted: formatted, detail: detail)
    }

    nonisolated static func convertUnit(_ query: String) -> CalcHit? {
        let input = Array(query.utf8)
        var out = [UInt8](repeating: 0, count: 2048)
        var written: Int = 0
        var value: Double = 0
        let matched = input.withUnsafeBufferPointer { inBuf in
            out.withUnsafeMutableBufferPointer { outBuf in
                zeus_utils_unit_convert(inBuf.baseAddress, inBuf.count, outBuf.baseAddress, outBuf.count, &written, &value)
            }
        }
        guard matched != 0, value.isFinite, written > 0, written <= out.count else { return nil }
        let str = String(decoding: out[0..<written], as: UTF8.self)
        let parts = str.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
        let formatted = parts.first.map(String.init) ?? str
        let detail = parts.count > 1 ? String(parts[1]) : query
        return CalcHit(value: value, formatted: formatted, detail: detail)
    }

    nonisolated static func searchEmoji(_ query: String, limit: Int = 12) -> [EmojiHit] {
        guard limit > 0 else { return [] }
        let input = Array(query.utf8)
        var out = [UInt8](repeating: 0, count: 4096)
        let written = input.withUnsafeBufferPointer { inBuf in
            out.withUnsafeMutableBufferPointer { outBuf in
                zeus_utils_emoji_search(inBuf.baseAddress, inBuf.count, limit, outBuf.baseAddress, outBuf.count)
            }
        }
        guard written > 0, written <= out.count else { return [] }
        let tsv = String(decoding: out[0..<written], as: UTF8.self)
        return tsv.split(separator: "\n").compactMap { line in
            let cols = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            guard cols.count >= 2 else { return nil }
            return EmojiHit(
                glyph: String(cols[0]),
                name: String(cols[1]),
                category: cols.count > 2 ? String(cols[2]) : "Emoji"
            )
        }
    }

    nonisolated static func cleanURL(_ raw: String) -> CleanURLHit? {
        let input = Array(raw.utf8)
        let cap = max(512, min(input.count + 256, 1 << 20))
        var out = [UInt8](repeating: 0, count: cap)
        var written: Int = 0
        var stripped: Int = 0
        let code = input.withUnsafeBufferPointer { inBuf in
            out.withUnsafeMutableBufferPointer { outBuf in
                zeus_utils_clean_url(inBuf.baseAddress, inBuf.count, outBuf.baseAddress, outBuf.count, &written, &stripped)
            }
        }
        guard let status = CleanURLHit.Status(rawValue: code), status != .notURL, written > 0, written <= out.count else { return nil }
        let cleaned = String(decoding: out[0..<written], as: UTF8.self)
        return CleanURLHit(status: status, cleaned: cleaned, strippedCount: stripped)
    }

    /// `providerKind`: 0 = OpenCode, 1 = Copilot, 2 = Cursor.
    nonisolated static func parseAgentLogs(providerKind: Int32, text: String) -> [ParsedAgentRecord] {
        let input = Array(text.utf8)
        let cap = max(4096, min(input.count * 2, 1 << 20))
        var out = [UInt8](repeating: 0, count: cap)
        let written = input.withUnsafeBufferPointer { inBuf in
            out.withUnsafeMutableBufferPointer { outBuf in
                zeus_utils_parse_agent_logs(providerKind, inBuf.baseAddress, inBuf.count, outBuf.baseAddress, outBuf.count)
            }
        }
        guard written > 0, written <= out.count else { return [] }
        let tsv = String(decoding: out[0..<written], as: UTF8.self)
        return tsv.split(separator: "\n").compactMap { line in
            let cols = line.split(separator: "\t", maxSplits: 6, omittingEmptySubsequences: false)
            guard cols.count == 7 else { return nil }
            return ParsedAgentRecord(
                timestamp: String(cols[0]),
                model: String(cols[1]),
                project: String(cols[2]),
                inputTokens: UInt64(cols[3]).map { Int(clamping: $0) } ?? 0,
                outputTokens: UInt64(cols[4]).map { Int(clamping: $0) } ?? 0,
                cacheWriteTokens: UInt64(cols[5]).map { Int(clamping: $0) } ?? 0,
                cacheReadTokens: UInt64(cols[6]).map { Int(clamping: $0) } ?? 0
            )
        }
    }
}
