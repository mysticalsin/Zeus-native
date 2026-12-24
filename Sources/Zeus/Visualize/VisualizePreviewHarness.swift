import AppKit
import Foundation
import Metal
import SceneKit
import ZeusCore

/// Offscreen preview and metrics harness for Live Lessons (`Zeus --visualize-preview <fixtures> <out>`).
///
/// For each fixture it feeds the real `VisualizeStreamParser`, mounts the scene in the same host view
/// the hologram uses, renders offscreen with `SCNRenderer`, and writes `<slug>-light.png` and
/// `<slug>-dark.png` (the clear-background object composited on a light and a dark desktop),
/// `<slug>-motion-a.png` / `-b.png` (0.35 s apart) and `<slug>.json` (metrics and a frame-time series).
/// Everything is labelled "offscreen render": it is evidence of the drawing, not of the app on a device.
@MainActor
enum VisualizePreviewHarness {
    struct Fixture: Equatable {
        var slug: String
        var ndjson: String
    }

    struct Options {
        var imageSize = CGSize(width: 1200, height: 750)
        /// Length of the frame-time series.
        var motionSeconds: Double = 3.0
        var framesPerSecond: Double = 20
        /// Gap between the two motion images.
        var motionPairGapSeconds: Double = 0.35
    }

    struct Result {
        var slug: String
        var files: [URL]
        var metrics: VisualizeSceneMetrics.Report
        var medianFrameMilliseconds: Double
    }

    enum HarnessError: Error, CustomStringConvertible {
        case noMetalDevice
        case noRenderableScene(String)
        case renderFailed(String)
        case noFixtures(String)

        var description: String {
            switch self {
            case .noMetalDevice: "no Metal device: the offscreen render needs a GPU"
            case .noRenderableScene(let slug): "fixture \(slug) produced no renderable scene"
            case .renderFailed(let reason): "offscreen render failed: \(reason)"
            case .noFixtures(let place): "no .ndjson fixtures in \(place)"
            }
        }
    }

    static let evidenceLabel = "offscreen render"
    private static let lightDesktop = NSColor(srgbRed: 0.93, green: 0.93, blue: 0.95, alpha: 1)
    private static let darkDesktop = NSColor(srgbRed: 0.10, green: 0.11, blue: 0.13, alpha: 1)

    // MARK: Fixtures

    static func loadFixtures(directory: URL, slugs: Set<String>? = nil) throws -> [Fixture] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        var fixtures: [Fixture] = []
        for url in urls.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where url.pathExtension == "ndjson" {
            let slug = url.deletingPathExtension().lastPathComponent
            if let slugs, !slugs.contains(slug) { continue }
            fixtures.append(Fixture(slug: slug, ndjson: try String(contentsOf: url, encoding: .utf8)))
        }
        guard !fixtures.isEmpty else { throw HarnessError.noFixtures(directory.path) }
        return fixtures
    }

    // MARK: Run

    @discardableResult
    static func run(fixtures: [Fixture], outputDirectory: URL, options: Options = Options()) throws -> [Result] {
        guard let device = MTLCreateSystemDefaultDevice() else { throw HarnessError.noMetalDevice }
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        return try fixtures.map { try render(fixture: $0, device: device, outputDirectory: outputDirectory, options: options) }
    }

    private static func render(fixture: Fixture, device: MTLDevice, outputDirectory: URL, options: Options) throws -> Result {
        // The real parser, in stream-sized chunks.
        var parser = VisualizeStreamParser()
        _ = VisualizeFixtureStream(ndjson: fixture.ndjson).replay(into: &parser)
        let skippedLines = parser.skippedObjectCount
        guard let scene = parser.finish(), scene.isRenderable else { throw HarnessError.noRenderableScene(fixture.slug) }
        let metrics = VisualizeSceneMetrics.measure(scene, skippedLines: skippedLines)

        let size = options.imageSize
        let host = VisualizeSCNHostView(frame: NSRect(origin: .zero, size: size))
        defer { host.dispose() }
        host.presentation = .hologram
        let director = VisualizeDirectorState(scene: scene, reducedMotion: false)
        var simulatedTime = 0.0

        func advance(by seconds: Double, stepSeconds: Double = 1.0 / 60.0) {
            var remaining = seconds
            while remaining > 1e-9 {
                let step = min(stepSeconds, remaining)
                simulatedTime += step
                host.sync(
                    scene: scene, frame: director.evaluate(at: simulatedTime), theme: scene.header.theme, sceneEpoch: 1,
                    cameraRevision: 1, isPlaying: true, dt: step
                )
                remaining -= step
            }
        }
        // Mount, finish the grow-in and let the camera settle on the framed object.
        advance(by: 1.6)

        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = host.scene
        renderer.pointOfView = host.pointOfView
        renderer.autoenablesDefaultLighting = false

        func snapshot() throws -> CGImage {
            let image = renderer.snapshot(atTime: simulatedTime, with: size, antialiasingMode: .multisampling4X)
            guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                throw HarnessError.renderFailed("snapshot produced no bitmap for \(fixture.slug)")
            }
            return cgImage
        }

        let stillImage = try snapshot()
        let motionA = stillImage
        advance(by: options.motionPairGapSeconds)
        let motionB = try snapshot()

        // Frame-time series: sync (scene update) and render, per frame, over `motionSeconds`.
        let frameCount = max(1, Int((options.motionSeconds * options.framesPerSecond).rounded()))
        let frameStep = 1.0 / options.framesPerSecond
        var frameTimes: [[String: Any]] = []
        var totals: [Double] = []
        var slowSync: [Double] = []
        var slowRender: [Double] = []
        for index in 0..<frameCount {
            let syncStart = DispatchTime.now().uptimeNanoseconds
            advance(by: frameStep, stepSeconds: frameStep)
            let syncMilliseconds = Double(DispatchTime.now().uptimeNanoseconds - syncStart) / 1e6
            let renderStart = DispatchTime.now().uptimeNanoseconds
            _ = try snapshot()
            let renderMilliseconds = Double(DispatchTime.now().uptimeNanoseconds - renderStart) / 1e6
            let total = syncMilliseconds + renderMilliseconds
            totals.append(total)
            frameTimes.append(["frame": index, "syncMs": round2(syncMilliseconds), "renderMs": round2(renderMilliseconds), "totalMs": round2(total)])
            if total > 1000.0 / 60.0 {
                slowSync.append(syncMilliseconds)
                slowRender.append(renderMilliseconds)
            }
        }
        let sortedTotals = totals.sorted()
        let median = sortedTotals[sortedTotals.count / 2]

        // Files.
        let slug = fixture.slug
        let files = [
            outputDirectory.appendingPathComponent("\(slug)-light.png"),
            outputDirectory.appendingPathComponent("\(slug)-dark.png"),
            outputDirectory.appendingPathComponent("\(slug)-motion-a.png"),
            outputDirectory.appendingPathComponent("\(slug)-motion-b.png"),
            outputDirectory.appendingPathComponent("\(slug).json"),
        ]
        try write(composite(stillImage, over: lightDesktop, size: size), to: files[0])
        try write(composite(stillImage, over: darkDesktop, size: size), to: files[1])
        try write(composite(motionA, over: lightDesktop, size: size), to: files[2])
        try write(composite(motionB, over: lightDesktop, size: size), to: files[3])

        let breakdown: [String: Any] = [
            "slowFrameThresholdMs": round2(1000.0 / 60.0),
            "slowFrames": slowSync.count,
            "meanSyncMsInSlowFrames": slowSync.isEmpty ? 0 : round2(slowSync.reduce(0, +) / Double(slowSync.count)),
            "meanRenderMsInSlowFrames": slowRender.isEmpty ? 0 : round2(slowRender.reduce(0, +) / Double(slowRender.count)),
        ]
        let report: [String: Any] = [
            "slug": slug,
            "evidence": evidenceLabel,
            "imageSize": ["width": Int(size.width), "height": Int(size.height)],
            "hostBackgroundAlpha": Double(host.backgroundAlpha),
            "metrics": [
                "partCount": metrics.partCount,
                "estimatedTriangles": metrics.estimatedTriangles,
                "withinTriangleBudget": metrics.isWithinTriangleBudget,
                "floatingParts": metrics.floatingParts,
                "escapingParts": metrics.escapingParts,
                "glassEnclosures": metrics.glassEnclosures,
                "motionParts": metrics.motionParts,
                "framingFit": metrics.framingFit,
                "skippedLines": metrics.skippedLines,
                "partsPerBeat": metrics.partsPerBeat,
            ] as [String: Any],
            "frameTimes": frameTimes,
            "medianFrameMs": round2(median),
            "slowFrameBreakdown": breakdown,
        ]
        let json = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        try json.write(to: files[4])

        return Result(slug: slug, files: files, metrics: metrics, medianFrameMilliseconds: median)
    }

    // MARK: Image helpers

    private static func round2(_ value: Double) -> Double { (value * 100).rounded() / 100 }

    /// The clear-background render over a desktop colour, so legibility on light and dark can be judged.
    private static func composite(_ image: CGImage, over desktop: NSColor, size: CGSize) -> CGImage {
        let colourSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let width = image.width
        let height = image.height
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: colourSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return image }
        context.setFillColor(desktop.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? image
    }

    private static func write(_ image: CGImage, to url: URL) throws {
        let representation = NSBitmapImageRep(cgImage: image)
        guard let data = representation.representation(using: .png, properties: [:]) else {
            throw HarnessError.renderFailed("could not encode \(url.lastPathComponent)")
        }
        try data.write(to: url)
    }

    // MARK: Command line

    /// `Zeus --visualize-preview <fixtures-dir> <out-dir> [--slugs a,b]`. Runs and returns true when the
    /// flag is present; the caller exits. Installs nothing and starts no app.
    static func runIfRequested() -> Bool {
        let arguments = CommandLine.arguments
        guard let flag = arguments.firstIndex(of: "--visualize-preview") else { return false }
        guard flag + 2 < arguments.count else {
            FileHandle.standardError.write(Data("usage: Zeus --visualize-preview <fixtures-dir> <out-dir> [--slugs a,b]\n".utf8))
            exit(2)
        }
        let fixturesDirectory = URL(fileURLWithPath: arguments[flag + 1], isDirectory: true)
        let outputDirectory = URL(fileURLWithPath: arguments[flag + 2], isDirectory: true)
        var slugs: Set<String>?
        if let slugFlag = arguments.firstIndex(of: "--slugs"), slugFlag + 1 < arguments.count {
            slugs = Set(arguments[slugFlag + 1].split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) })
        }
        do {
            let fixtures = try loadFixtures(directory: fixturesDirectory, slugs: slugs)
            let results = try run(fixtures: fixtures, outputDirectory: outputDirectory)
            print("slug         parts  tris     floating escaping glass motion fit   skipped median-ms")
            for result in results {
                let m = result.metrics
                let columns: [String] = [
                    result.slug.padding(toLength: 12, withPad: " ", startingAt: 0),
                    String(m.partCount).padding(toLength: 6, withPad: " ", startingAt: 0),
                    String(m.estimatedTriangles).padding(toLength: 8, withPad: " ", startingAt: 0),
                    String(m.floatingParts.count).padding(toLength: 8, withPad: " ", startingAt: 0),
                    String(m.escapingParts.count).padding(toLength: 8, withPad: " ", startingAt: 0),
                    String(m.glassEnclosures.count).padding(toLength: 5, withPad: " ", startingAt: 0),
                    String(m.motionParts.count).padding(toLength: 6, withPad: " ", startingAt: 0),
                    String(format: "%.2f", m.framingFit).padding(toLength: 5, withPad: " ", startingAt: 0),
                    String(m.skippedLines).padding(toLength: 7, withPad: " ", startingAt: 0),
                    String(format: "%.1f", result.medianFrameMilliseconds),
                ]
                print(columns.joined(separator: " "))
            }
            print("evidence: \(evidenceLabel) (not device proof). Output: \(outputDirectory.path)")
            return true
        } catch {
            FileHandle.standardError.write(Data("visualize-preview failed: \(error)\n".utf8))
            exit(1)
        }
    }
}
