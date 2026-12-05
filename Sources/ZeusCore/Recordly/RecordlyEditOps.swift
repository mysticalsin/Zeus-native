import CoreGraphics
import Foundation

/// Pure editing operations for Wave 4 Recordly upgrades:
/// - Mid-clip cut / splice exclusion ranges
/// - Normalized CoreImage blur redaction regions
/// - Separate microphone + system audio mix settings
/// - Verified display-local region crop for area screen recording
public struct RecordlyCutRange: Equatable, Codable, Sendable, Identifiable {
    public var id: UUID
    public var start: Double
    public var end: Double

    public init(id: UUID = UUID(), start: Double, end: Double) {
        let lo = start.isFinite ? max(0, start) : 0
        let hi = end.isFinite ? max(lo, end) : lo
        self.id = id
        self.start = lo
        self.end = hi
    }

    public var duration: Double { max(0, end - start) }
}

public struct RecordlyBlurRegion: Equatable, Codable, Sendable, Identifiable {
    public var id: UUID
    /// Top-left normalized coordinates in `[0...1]`.
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    /// Optional start/end times on the source timeline (nil = active for the whole clip).
    public var start: Double?
    public var end: Double?
    public var radius: Double

    public init(
        id: UUID = UUID(),
        x: Double,
        y: Double,
        width: Double,
        height: Double,
        start: Double? = nil,
        end: Double? = nil,
        radius: Double = 18
    ) {
        self.id = id
        let sx = min(max(x.isFinite ? x : 0, 0), 1)
        let sy = min(max(y.isFinite ? y : 0, 0), 1)
        self.x = sx
        self.y = sy
        self.width = min(max(width.isFinite ? width : 0, 0), 1 - sx)
        self.height = min(max(height.isFinite ? height : 0, 0), 1 - sy)
        self.start = start.flatMap { $0.isFinite ? max(0, $0) : nil }
        self.end = end.flatMap { $0.isFinite ? max(0, $0) : nil }
        self.radius = min(max(radius.isFinite ? radius : 18, 4), 48)
    }

    public func isActive(at time: Double) -> Bool {
        guard width >= 0.004, height >= 0.004, time.isFinite else { return false }
        if let start, time < start { return false }
        if let end, time > end { return false }
        return true
    }

    /// Returns a CoreImage bottom-left pixel rect inside `extent`.
    public func ciRect(in extent: CGRect) -> CGRect {
        let px = extent.minX + x * extent.width
        let pyTop = y * extent.height
        let ph = height * extent.height
        let pw = width * extent.width
        let pyBottom = extent.minY + (extent.height - pyTop - ph)
        return CGRect(x: px, y: pyBottom, width: pw, height: ph).intersection(extent)
    }
}

public struct RecordlyAudioMixSettings: Equatable, Codable, Sendable {
    public static let `default` = RecordlyAudioMixSettings()

    public var micMuted: Bool
    public var systemAudioMuted: Bool
    public var micGain: Double
    public var systemAudioGain: Double

    public init(
        micMuted: Bool = false,
        systemAudioMuted: Bool = false,
        micGain: Double = 1.0,
        systemAudioGain: Double = 1.0
    ) {
        self.micMuted = micMuted
        self.systemAudioMuted = systemAudioMuted
        self.micGain = min(max(micGain.isFinite ? micGain : 1.0, 0.0), 2.0)
        self.systemAudioGain = min(max(systemAudioGain.isFinite ? systemAudioGain : 1.0, 0.0), 2.0)
    }

    public var effectiveMicVolume: Float {
        micMuted ? 0 : Float(micGain)
    }

    public var effectiveSystemVolume: Float {
        systemAudioMuted ? 0 : Float(systemAudioGain)
    }
}

/// Verified display-local top-left crop for Area screen recording.
/// Built only when the caller has both the display's bounds and backing scale factor.
public struct RecordlyVerifiedRegionCrop: Equatable, Codable, Sendable {
    public let displayID: UInt32
    /// Display-local top-left origin rect in points (ready for `SCStreamConfiguration.sourceRect`).
    public let sourceRect: CGRect
    public let outputPixelWidth: Int
    public let outputPixelHeight: Int

    public init?(
        displayID: UInt32,
        localTopLeftRect: CGRect,
        displayWidthPoints: Double,
        displayHeightPoints: Double,
        backingScale: Double
    ) {
        guard displayID != 0,
              displayWidthPoints.isFinite, displayHeightPoints.isFinite,
              displayWidthPoints >= 16, displayHeightPoints >= 16,
              backingScale.isFinite, backingScale >= 1, backingScale <= 4,
              localTopLeftRect.minX.isFinite, localTopLeftRect.minY.isFinite,
              localTopLeftRect.width.isFinite, localTopLeftRect.height.isFinite
        else { return nil }
        let displayBounds = CGRect(x: 0, y: 0, width: displayWidthPoints, height: displayHeightPoints)
        let clamped = localTopLeftRect.intersection(displayBounds)
        guard !clamped.isNull, clamped.width >= 16, clamped.height >= 16 else { return nil }
        let pxW = max(2, Int((clamped.width * backingScale / 2.0).rounded()) * 2)
        let pxH = max(2, Int((clamped.height * backingScale / 2.0).rounded()) * 2)
        self.displayID = displayID
        self.sourceRect = clamped
        self.outputPixelWidth = pxW
        self.outputPixelHeight = pxH
    }
}

public enum RecordlyEditPlanner {
    public static let minimumSegmentSeconds: Double = 0.05

    /// Computes ordered non-overlapping kept timeline segments inside `trim` after excising `cuts`.
    public static func keptSegments(
        within trim: RecordlyExportPlan.TimeRange,
        excluding cuts: [RecordlyCutRange]
    ) -> [RecordlyExportPlan.TimeRange] {
        let clipped = cuts
            .compactMap { cut -> (Double, Double)? in
                let s = max(trim.start, cut.start)
                let e = min(trim.end, cut.end)
                return e - s >= 0.01 ? (s, e) : nil
            }
            .sorted { $0.0 < $1.0 }

        // Merge overlapping cut intervals.
        var merged: [(Double, Double)] = []
        for interval in clipped {
            if let last = merged.last, interval.0 <= last.1 + 1e-6 {
                merged[merged.count - 1].1 = max(last.1, interval.1)
            } else {
                merged.append(interval)
            }
        }

        var kept: [RecordlyExportPlan.TimeRange] = []
        var cursor = trim.start
        for (cutStart, cutEnd) in merged {
            if cutStart - cursor >= minimumSegmentSeconds {
                kept.append(RecordlyExportPlan.TimeRange(start: cursor, end: cutStart))
            }
            cursor = max(cursor, cutEnd)
        }
        if trim.end - cursor >= minimumSegmentSeconds {
            kept.append(RecordlyExportPlan.TimeRange(start: cursor, end: trim.end))
        }
        return kept
    }

    /// Maps an output composition timestamp back to its original source recording timestamp.
    public static func sourceTime(forOutputTime outputTime: Double, segments: [RecordlyExportPlan.TimeRange]) -> Double? {
        guard outputTime.isFinite, outputTime >= 0, !segments.isEmpty else { return nil }
        var elapsed = 0.0
        for segment in segments {
            let next = elapsed + segment.duration
            if outputTime <= next + 1e-6 {
                return segment.start + min(max(outputTime - elapsed, 0), segment.duration)
            }
            elapsed = next
        }
        return segments.last?.end
    }

    public static func activeBlurs(at sourceTime: Double, in regions: [RecordlyBlurRegion]) -> [RecordlyBlurRegion] {
        regions.filter { $0.isActive(at: sourceTime) }
    }
}
