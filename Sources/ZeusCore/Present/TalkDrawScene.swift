import CoreGraphics
import Foundation

/// Turns a talk draw into capture-space Explanation objects, grouped by the sentence they appear with.
/// Pure: no screen, no window. The app supplies the display identity when it builds the geometry.
public enum TalkDrawScene {
    /// The geometry of the delivered shot (full display or Show-Me crop). Pixel (x, y) maps to the same
    /// point `PresentPointMapping.screenPoint` gives.
    public static func geometry(shot: ScreenShot, displayID: UInt32, backingScale: Double,
                                captureID: UUID, displayFrame: CGRect? = nil) throws -> ExplanationCaptureGeometry {
        let shotFrame = shot.displayFrame
        let hostFrame = displayFrame ?? shotFrame
        let display = try ExplanationDisplayContext(
            displayID: displayID,
            frame: ExplanationRect(x: hostFrame.minX, y: hostFrame.minY, width: hostFrame.width, height: hostFrame.height),
            backingScale: backingScale)
        let imageSize = ExplanationSize2(width: Double(shot.pixelWidth), height: Double(shot.pixelHeight))
        let isCropped = abs(hostFrame.minX - shotFrame.minX) >= 1
            || abs(hostFrame.minY - shotFrame.minY) >= 1
            || abs(hostFrame.width - shotFrame.width) >= 1
            || abs(hostFrame.height - shotFrame.height) >= 1
        guard isCropped else {
            return try ExplanationCaptureGeometry(captureID: captureID, display: display, fullImageSize: imageSize,
                                                  crop: ExplanationRect(x: 0, y: 0, width: imageSize.width, height: imageSize.height),
                                                  imageSize: imageSize)
        }
        // Express fullImageSize and crop in display points so globalPoint(fromImage:) maps
        // shot pixels [0..pixelWidth, 0..pixelHeight] onto shotFrame inside hostFrame.
        let fullSize = ExplanationSize2(width: Double(hostFrame.width), height: Double(hostFrame.height))
        let cropX = max(0, min(fullSize.width, Double(shotFrame.minX - hostFrame.minX)))
        let cropY = max(0, min(fullSize.height, Double(hostFrame.maxY - shotFrame.maxY)))
        let cropW = max(1e-6, min(fullSize.width - cropX, Double(shotFrame.width)))
        let cropH = max(1e-6, min(fullSize.height - cropY, Double(shotFrame.height)))
        return try ExplanationCaptureGeometry(captureID: captureID, display: display, fullImageSize: fullSize,
                                              crop: ExplanationRect(x: cropX, y: cropY, width: cropW, height: cropH),
                                              imageSize: imageSize)
    }

    /// A talk-draw caption plate: dark fill, light stroke. Diagram cards keep the default blue fill.
    public static func isCaptionPlate(_ style: ExplanationStyle) -> Bool {
        style.fill == .ink && style.stroke == .white
    }

    public static func captionPlateStyle() -> ExplanationStyle {
        ExplanationStyle(fill: .ink, stroke: .white, lineWidth: 1, opacity: 1)
    }

    public static func objects(_ draw: TalkDraw, shot: ScreenShot, captureID: UUID) -> [Int: [ExplanationObject]] {
        let width = Double(shot.pixelWidth), height = Double(shot.pixelHeight)
        func inside(_ p: TalkDraw.Point) -> Bool { p.x >= 0 && p.y >= 0 && p.x <= width && p.y <= height }
        func vector(_ p: TalkDraw.Point) -> ExplanationVector3 { .init(x: p.x, y: p.y) }
        func relative(_ p: TalkDraw.Point, to origin: TalkDraw.Point) -> ExplanationVector3 { .init(x: p.x - origin.x, y: p.y - origin.y) }
        var result: [Int: [ExplanationObject]] = [:]
        for (index, mark) in draw.marks.enumerated() {
            let id = "td\(index)"
            var object: ExplanationObject
            switch mark.shape {
            case .ring(let center, let radius):
                guard inside(center) else { continue }
                object = ExplanationObject(id: id, space: .capture, captureID: captureID,
                    geometry: ExplanationGeometry(kind: .ring, radius: radius),
                    transform: ExplanationTransform(position: vector(center)),
                    style: ExplanationStyle(fill: .clear, stroke: .orange, lineWidth: 4),
                    accessibleDescription: "A ring around a spot on the screen")
            case .arrow(let from, let to):
                guard inside(from), inside(to), from != to else { continue }
                object = ExplanationObject(id: id, space: .capture, captureID: captureID,
                    geometry: ExplanationGeometry(kind: .arrow, points: [.zero, relative(to, to: from)]),
                    transform: ExplanationTransform(position: vector(from)),
                    style: ExplanationStyle(fill: .clear, stroke: .orange, lineWidth: 4),
                    accessibleDescription: "An arrow pointing at a spot on the screen")
            case .ink(let points):
                guard points.allSatisfy(inside), let first = points.first else { continue }
                let relativePoints = points.map { relative($0, to: first) }
                guard zip(relativePoints, relativePoints.dropFirst()).contains(where: { $0 != $1 }) else { continue }
                object = ExplanationObject(id: id, space: .capture, captureID: captureID,
                    geometry: ExplanationGeometry(kind: .path, points: relativePoints),
                    transform: ExplanationTransform(position: vector(first)),
                    style: ExplanationStyle(fill: .clear, stroke: .cyan, lineWidth: 3),
                    accessibleDescription: "A line drawn on the screen")
            case .card(let origin, let text):
                // A card, not a label beside an anchor. The plate's top-left stays inside the image.
                let plate = TalkDrawCardPlateBuilder.plate(origin: origin, text: text, imageWidth: width, imageHeight: height)
                object = ExplanationObject(id: id, space: .capture, captureID: captureID,
                    geometry: ExplanationGeometry(kind: .card, size: .init(x: plate.width, y: plate.height), radius: 12),
                    transform: ExplanationTransform(position: .init(x: plate.x, y: plate.y)),
                    style: captionPlateStyle(),
                    text: plate.text, accessibleDescription: "A card on the screen")
            }
            result[mark.at, default: []].append(object)
        }
        return result
    }
}

/// When a talk turn may carry a screenshot for drawing, and whose answer may draw on it.
public enum TalkDrawPolicy {
    /// Engines whose request carries the attached screenshots as multimodal image blocks: the app's own Claude
    /// provider, the direct Anthropic Messages API, and OpenAI Chat Completions. Plain stdin CLI engines and
    /// local text-only Ollama never see pixels, so their coordinates mean nothing.
    private static let sighted: Set<String> = ["claude", "anthropic-api", "openai"]

    public static func accepts(winner: String?) -> Bool {
        winner.map(sighted.contains) ?? false
    }

    /// The screenshots a talk turn sends. Drawing off: every capture, as before. Drawing on: only the
    /// first (the cursor display), which is the one the marks are placed on and costs the fewest image tokens.
    public static func requestShots(consent: Bool, shots: [ScreenShot]) -> [ScreenShot] {
        consent ? Array(shots.prefix(1)) : shots
    }

    /// Images are sent for drawing only with the setting on and a capture in hand.
    public static func wantsImages(consent: Bool, shots: Int) -> Bool {
        consent && shots > 0
    }
}
