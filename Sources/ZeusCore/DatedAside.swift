import Foundation

/// Moves a file Zeus cannot read to `<name>.bad-<time>`, so a later save never overwrites it.
public enum DatedAside {
    @discardableResult
    public static func move(_ url: URL, now: Date = Date()) throws -> URL {
        let stamp = ISO8601DateFormatter().string(from: now).replacingOccurrences(of: ":", with: "-")
        let name = "\(url.lastPathComponent).bad-\(stamp)"
        var target = url.deletingLastPathComponent().appendingPathComponent(name)
        var counter = 2
        while FileManager.default.fileExists(atPath: target.path) {
            target = url.deletingLastPathComponent().appendingPathComponent("\(name)-\(counter)")
            counter += 1
        }
        try FileManager.default.moveItem(at: url, to: target)
        return target
    }
}
