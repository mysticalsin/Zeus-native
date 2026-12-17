import Foundation

/// What the owner's voice sounds like, as one unit-length vector: the mean of a few enrolment clips. Numbers only.
/// There is no audio, transcript, name or date in it, and nothing here reads or writes a file.
public struct VoicePrint: Equatable, Sendable, Codable {
    /// WeSpeaker ResNet34 gives 256 values per clip.
    public static let dimension = 256

    /// Unit length. Only `init(embedding:)` and `enrolled(from:)` build one.
    public let vector: [Float]

    /// The embedding scaled to unit length, or nil when it is the wrong size, holds a non-finite value or is all zeros.
    public init?(embedding: [Float]) {
        guard let unit = Self.unit(embedding) else { return nil }
        vector = unit
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let stored = try container.decode([Float].self, forKey: .vector)
        // A stored file is trusted for nothing: it is re-checked and re-normalised like a fresh embedding.
        guard let unit = Self.unit(stored) else {
            throw DecodingError.dataCorruptedError(forKey: .vector, in: container, debugDescription: "not a voiceprint")
        }
        vector = unit
    }

    private enum CodingKeys: String, CodingKey { case vector }

    /// The unit-length mean of the clips' own unit-length embeddings, so a loud clip counts no more than a quiet one.
    /// Nil for no clips, or when any clip is unusable, or when the clips cancel out.
    public static func enrolled(from clips: [[Float]]) -> VoicePrint? {
        guard !clips.isEmpty else { return nil }
        var sum = [Float](repeating: 0, count: dimension)
        for clip in clips {
            guard let unit = unit(clip) else { return nil }
            for index in sum.indices { sum[index] += unit[index] }
        }
        return VoicePrint(embedding: sum)
    }

    /// Cosine of this print and an embedding of any length, about -1 to 1. Nil when the embedding cannot be used.
    public func cosine(to embedding: [Float]) -> Float? {
        guard let other = Self.unit(embedding) else { return nil }
        var dot: Float = 0
        for index in vector.indices { dot += vector[index] * other[index] }
        return dot.isFinite ? dot : nil
    }

    private static func unit(_ values: [Float]) -> [Float]? {
        guard values.count == dimension, values.allSatisfy(\.isFinite) else { return nil }
        var squares: Double = 0
        for value in values { squares += Double(value) * Double(value) }
        let length = squares.squareRoot()
        guard length.isFinite, length > 1e-6 else { return nil }
        return values.map { Float(Double($0) / length) }
    }
}
