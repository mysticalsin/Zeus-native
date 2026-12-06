import Foundation
import Testing
@testable import ZeusCore

@Suite struct VisualPrimitiveRendererTests {
    @Test func galleryRendersPathsArrowsCardsChartsHighlightsCalloutsAndPrimitives() throws {
        let event = VisualKindGallery.event()
        #expect(try ExplanationWire.decode(try ExplanationWire.encode(event)) == event)
        let frame = VisualPrimitiveRenderer.render(try VisualKindGallery.scene())
        #expect(frame.mark("dot")?.kind == .point)
        #expect(frame.mark("spot")?.kind == .ring)
        #expect(frame.mark("frame")?.kind == .frame)
        #expect(frame.mark("hi")?.kind == .highlight)
        #expect(frame.mark("stroke")?.kind == .path)
        #expect(frame.mark("stroke")?.points.count == 3)
        #expect(frame.mark("pointer")?.kind == .arrow)
        #expect(frame.mark("rule")?.kind == .underline)
        #expect(frame.mark("card-a")?.text == "From")
        #expect(frame.mark("card-b")?.text == "To")
        let link = try #require(frame.mark("link"))
        #expect(link.kind == .connector && link.points.count == 2 && link.flatFallback == false)
        #expect(frame.mark("pill")?.kind == .pill && frame.mark("pill")?.text == "note")
        let chart = try #require(frame.mark("bars"))
        #expect(chart.chartValues == [2, 5])
        #expect(chart.text == "Example data, not measured")
        #expect(chart.chartRejected == nil)
        #expect(frame.mark("ball")?.text == "sphere")
        #expect(frame.mark("tube")?.text == "cylinder")
        #expect(frame.mark("block")?.text == "box")
        #expect(frame.mark("nozzle")?.text == "cone")
        #expect(frame.mark("nozzle")?.flatFallback == false)
        #expect(frame.mark("back-cone")?.flatFallback == true)
        #expect(frame.mark("back-cone")?.points.isEmpty == true)
        let note = try #require(frame.mark("block-note"))
        #expect(note.kind == .callout && note.text == "box" && note.flatFallback == false)
        #expect(frame.marks.contains { $0.accessibleDescription.contains("Example") })
    }

    @Test func aNonFiniteChartIsRefusedAndDrawsNoInventedBars() throws {
        var scene = ExplanationScene(sessionID: VisualKindGallery.sessionID, sceneID: VisualKindGallery.sceneID,
                                     canvasSize: .init(width: 320, height: 240))
        scene.objects["bad"] = ExplanationObject(
            id: "bad",
            geometry: .init(kind: .chart, size: .init(x: 120, y: 80, z: 0), values: [.nan, 1], labels: ["x", "y"]),
            accessibleDescription: "Refused chart.")
        let frame = VisualPrimitiveRenderer.render(scene)
        let chart = try #require(frame.mark("bad"))
        #expect(chart.chartValues == nil)
        #expect(chart.points.isEmpty)
        #expect(chart.chartRejected?.isEmpty == false)
        let event = ExplanationEvent(
            sessionID: scene.sessionID, turnID: VisualKindGallery.turnID, sceneID: scene.sceneID,
            sequence: 0, baseRevision: 0, revision: 1, beatID: "bad-chart",
            speech: .init(chunkID: "bad-chart-speech", text: "A chart cannot invent a bar for a value that is not finite."),
            cues: [.init(id: "bad", operations: [.create(scene.objects["bad"]!)])], isFinal: true)
        var failure: ExplanationFailure?
        do { _ = try ExplanationSceneReducer.validate(event) }
        catch let error as ExplanationFailure { failure = error }
        guard case .invalid = failure else {
            Issue.record("expected the chart to be rejected")
            return
        }
    }

    @Test func aMissingConnectorAnchorFallsBackWithoutAPoint() {
        var scene = ExplanationScene(sessionID: VisualKindGallery.sessionID, sceneID: VisualKindGallery.sceneID)
        scene.objects["link"] = ExplanationObject(
            id: "link", geometry: .init(kind: .connector, fromID: "gone", toID: "also-gone"),
            accessibleDescription: "Connector with no endpoints.")
        let mark = VisualPrimitiveRenderer.render(scene).mark("link")
        #expect(mark?.flatFallback == true)
        #expect(mark?.points.isEmpty == true)
        #expect(mark?.chartRejected == "Missing anchor")
    }

    @Test func section13CapabilitiesAreGeneralSceneRules() throws {
        let canvas = VisualRect(x: 0, y: 0, width: 1280, height: 720)
        let control = VisualRect(x: 100, y: 80, width: 200, height: 40)
        let hugged = VisualBoundHug.hug(bounds: control, offset: 8, cornerRadius: 18)
        #expect(hugged.frame.x == 92 && hugged.frame.width == 216)
        #expect(hugged.cornerRadius == 18)
        #expect(VisualBoundHug.outlineCoversText(bounds: control, text: hugged.textRect) == false)
        let huge = VisualBoundHug.hug(bounds: control, offset: 4, cornerRadius: 500)
        #expect(huge.cornerRadius == min(huge.frame.width, huge.frame.height) / 2)

        let ramp = [ExplanationVector3(x: 280, y: 520, z: 0), .init(x: 460, y: 360, z: 0)]
        let before = VisualResize.normalized(ramp, canvas: .init(width: 1280, height: 720))
        let grown = ramp.map { ExplanationVector3(x: $0.x * 2, y: $0.y * 2, z: 0) }
        let after = VisualResize.normalized(grown, canvas: .init(width: 2560, height: 1440))
        #expect(before == after)

        let blockedRight = VisualRect(x: 300, y: 70, width: 80, height: 60)
        let placed = VisualPillPlacement.place(anchor: control, pillSize: .init(width: 64, height: 28),
                                               obstacles: [blockedRight], canvas: canvas)
        let pillRect = VisualRect(x: placed.center.x - 32, y: placed.center.y - 14, width: 64, height: 28)
        #expect(placed.compact == false)
        #expect(pillRect.overlaps(control) == false)
        #expect(pillRect.overlaps(blockedRight) == false)
        #expect(placed.center.x < control.x)
        let crowded = VisualRect(x: 0, y: 0, width: 40, height: 30)
        let tinyCanvas = VisualRect(x: 0, y: 0, width: 50, height: 40)
        let fallback = VisualPillPlacement.place(anchor: crowded, pillSize: .init(width: 80, height: 40),
                                                 obstacles: [tinyCanvas], canvas: tinyCanvas)
        #expect(fallback.compact)

        let curve = ExplanationObject(id: "curve", geometry: .init(kind: .path, points: [
            .init(x: 10, y: 10, z: 0), .init(x: 40, y: 30, z: 0), .init(x: 80, y: 12, z: 0),
        ]), text: "along", accessibleDescription: "Curved arrow.")
        let straight = ExplanationObject(id: "straight", geometry: .init(kind: .arrow, points: [
            .init(x: 0, y: 0, z: 0), .init(x: 30, y: 40, z: 0),
        ]), accessibleDescription: "Straight arrow.")
        var scene = ExplanationScene(sessionID: VisualKindGallery.sessionID, sceneID: VisualKindGallery.sceneID,
                                     canvasSize: .init(width: 1280, height: 720))
        scene.objects[curve.id] = curve
        scene.objects[straight.id] = straight
        let drawn = VisualPrimitiveRenderer.render(scene)
        let curved = try #require(drawn.mark("curve"))
        let line = try #require(drawn.mark("straight"))
        #expect(curved.arrowhead.count == 3 && curved.arrowhead.first == curved.points.last)
        #expect(line.arrowhead.count == 3 && line.arrowhead.first == line.points.last)
        #expect(curved.text == "along")
        #expect(curved.clickThrough && curved.performsAction == false)
        for guidance in VisualGuidance.allCases {
            #expect(VisualMarkPolicy.performsUserAction(guidance) == false)
        }

        let partial = ExplanationObject(id: "diagram", geometry: .init(kind: .card, size: .init(x: 180, y: 80, z: 0)),
                                       text: "Heading\nThe body explains the diagram in words",
                                       accessibleDescription: "Diagram card.", reveal: 0.4)
        let full = ExplanationObject(id: "diagram", geometry: partial.geometry, text: partial.text,
                                    accessibleDescription: partial.accessibleDescription, reveal: 1)
        scene.objects["diagram"] = partial
        #expect(VisualPrimitiveRenderer.render(scene).mark("diagram")?.text == "Heading")
        scene.objects["diagram"] = full
        let body = try #require(VisualPrimitiveRenderer.render(scene).mark("diagram")?.text)
        #expect(body.hasPrefix("Heading\n"))
        #expect(body.contains("explains"))

        let axis = ExplanationChartAxis(scale: .linear, units: "N", includeZero: true, source: .example)
        let summary = try #require(VisualChartReadout.summarize(kind: .chart, values: [2, 5], labels: ["alpha", "beta"],
                                                                axis: axis, accessible: "Example chart."))
        #expect(summary.values == [2, 5])
        #expect(summary.units == "N")
        #expect(summary.includesBaseline)
        #expect(summary.provenance == "Example data, not measured")
        #expect(summary.accessible.contains("Units N."))
        #expect(VisualChartReadout.summarize(kind: .chart, values: [.nan], labels: ["x"], axis: nil, accessible: "Bad.") == nil)

        let registry = ExplanationRegistry(assetIDs: ["licensed-car", "made-up"])
        let photo = ExplanationObject(id: "photo", geometry: .init(kind: .image, size: .init(x: 160, y: 120, z: 0)),
                                     text: "library", accessibleDescription: "Licensed car shape.",
                                     assetID: "licensed-car", provenance: .retrievedPhoto)
        let generated = ExplanationObject(id: "made", geometry: .init(kind: .image, size: .init(x: 80, y: 80, z: 0)),
                                         accessibleDescription: "Generated picture.",
                                         assetID: "made-up", provenance: .generatedImage)
        let start = ExplanationScene(sessionID: VisualKindGallery.sessionID, sceneID: VisualKindGallery.sceneID,
                                    canvasSize: .init(width: 640, height: 480))
        let event = ExplanationEvent(sessionID: start.sessionID, turnID: VisualKindGallery.turnID, sceneID: start.sceneID,
                                    sequence: 0, baseRevision: 0, revision: 1, beatID: "assets",
                                    speech: .init(chunkID: "assets-speech", text: "A licensed picture and a generated picture stay labeled."),
                                    cues: [.init(id: "assets-show", operations: [.create(photo), .create(generated)])], isFinal: true)
        let admitted = try ExplanationSceneReducer.applying(event, to: start, activeTurn: event.turnID, registry: registry)
        let licensed = VisualAssetRecord(id: "licensed-car", kind: .licensed, pixelWidth: 1600, pixelHeight: 900,
                                        attribution: "Fixture library, CC0")
        let blocked = VisualAssetRecord(id: "made-up", kind: .generated, pixelWidth: 64, pixelHeight: 64,
                                       attribution: "synthetic", consent: false, spendingApproved: false)
        let shown = VisualPrimitiveRenderer.render(admitted, assets: ["licensed-car": licensed, "made-up": blocked])
        let picture = try #require(shown.mark("photo"))
        #expect(picture.kind == .photo && picture.flatFallback == false)
        #expect(picture.text == "Fixture library, CC0")
        let fittedWidth = (picture.points[1].x - picture.points[0].x)
        let fittedHeight = (picture.points[3].y - picture.points[0].y)
        #expect(abs(fittedWidth / fittedHeight - licensed.aspect) < 0.001)
        let missing = VisualAssetRecord(id: "licensed-car", kind: .licensed, pixelWidth: 1600, pixelHeight: 900,
                                       attribution: "Fixture library, CC0", bytesPresent: false)
        let failed = VisualPrimitiveRenderer.render(admitted, assets: ["licensed-car": missing])
        #expect(failed.mark("photo")?.flatFallback == true)
        #expect(failed.mark("photo")?.text?.contains("Image unavailable") == true)
        #expect(failed.mark("photo")?.text?.contains("Fixture library, CC0") == true)
        let generatedMark = try #require(shown.mark("made"))
        #expect(generatedMark.flatFallback)
        #expect(generatedMark.text == "Generated image needs consent and spending approval")
        #expect(generatedMark.text?.contains("documentary photo") == false)
        let allowed = VisualAssetRecord(id: "made-up", kind: .generated, pixelWidth: 64, pixelHeight: 64,
                                       attribution: "synthetic", consent: true, spendingApproved: true)
        let labeled = VisualPrimitiveRenderer.render(admitted, assets: ["made-up": allowed]).mark("made")
        #expect(labeled?.text?.hasPrefix("Generated image. Not a documentary photo.") == true)

        let straightPart = ExplanationPart(id: "shell", kind: .recipe, recipe: .carShell,
                                          accessibleDescription: "Straight shell.")
        var turnedPart = straightPart
        turnedPart.transform.rotation.y = 0.8
        func bumperX(_ part: ExplanationPart) -> Double {
            var sample = ExplanationScene(sessionID: start.sessionID, sceneID: start.sceneID, canvasSize: .init(width: 1280, height: 720))
            sample.model = ExplanationModel3D(parts: [part.id: part])
            return VisualPrimitiveRenderer.render(sample).mark("shell.bumper-front")?.points.first?.x ?? -1
        }
        #expect(bumperX(straightPart) != bumperX(turnedPart))
        let shaded = VisualPrimitiveRenderer.render({
            var sample = ExplanationScene(sessionID: start.sessionID, sceneID: start.sceneID, canvasSize: .init(width: 1280, height: 720))
            sample.model = ExplanationModel3D(parts: ["shell": straightPart])
            return sample
        }()).mark("shell.lower-body")
        #expect(shaded?.shade == VisualShade.factor(metalness: nil))
        #expect(shaded?.flatFallback == false)

        var editable = start
        let box = ExplanationObject(id: "note", geometry: .init(kind: .card, size: .init(x: 80, y: 32, z: 0)),
                                   text: "Note", accessibleDescription: "Editable note.")
        let ring = ExplanationObject(id: "spot", geometry: .init(kind: .ring, radius: 12),
                                    transform: .init(position: .init(x: 20, y: 20, z: 0)),
                                    accessibleDescription: "Ring to clear.")
        editable = try ExplanationSceneReducer.applyingOperations([.create(box), .create(ring)], to: editable, resultingRevision: 1)
        editable = try ExplanationSceneReducer.applyingOperations([
            .move(id: "note", position: .init(x: 40, y: 50, z: 0)),
            .recolor(id: "note", color: .green),
            .label(id: "note", text: "Moved"),
        ], to: editable, resultingRevision: 2)
        #expect(editable.objects["note"]?.transform.position.x == 40)
        #expect(editable.objects["note"]?.style.fill == .green)
        #expect(editable.objects["note"]?.text == "Moved")
        #expect(editable.objects["spot"] != nil)
        var hidden = editable.objects["note"]!.style
        hidden.opacity = 0
        editable = try ExplanationSceneReducer.applyingOperations([
            .update(id: "note", patch: .init(style: hidden)),
            .remove(id: "spot"),
            .create(ExplanationObject(id: "extra", geometry: .init(kind: .point, radius: 4),
                                     accessibleDescription: "Added point.")),
        ], to: editable, resultingRevision: 3)
        let edited = VisualPrimitiveRenderer.render(editable)
        #expect(edited.mark("note") == nil)
        #expect(editable.objects["note"] != nil)
        #expect(edited.mark("spot") == nil)
        #expect(editable.objects["spot"] == nil)
        #expect(edited.mark("extra")?.kind == .point)
        #expect(edited.mark("extra")?.clickThrough == true)

        let path = [
            ExplanationVector3(x: 0, y: 0, z: 0), .init(x: 30, y: 0, z: 0), .init(x: 30, y: 40, z: 0),
        ]
        let atVertex = VisualPathMath.prefix(path, fraction: 30 / 70)
        #expect(atVertex.count == 2)
        #expect(atVertex.last == path[1])
        #expect(VisualPathMath.prefix(path, fraction: 1) == path)

        let grounded = VisualRect(x: 40, y: 40, width: 80, height: 40)
        let ringCenter = VisualAnchor.center(grounded)
        #expect(ringCenter.x == 80 && ringCenter.y == 60)
        let kept = VisualScopeClear.idsToRemove(["spot", "note"], persistent: ["note"])
        #expect(kept == ["spot"])

        var chartScene = ExplanationScene(sessionID: VisualKindGallery.sessionID, sceneID: VisualKindGallery.sceneID,
                                         canvasSize: .init(width: 640, height: 480))
        chartScene.objects["force"] = ExplanationObject(
            id: "force",
            geometry: .init(kind: .chart, size: .init(x: 180, y: 100, z: 0), values: [2, 5], labels: ["alpha", "beta"],
                            axis: ExplanationChartAxis(scale: .linear, units: "N", includeZero: true, source: .example)),
            accessibleDescription: "Example chart.")
        chartScene.objects["body"] = ExplanationObject(
            id: "body", geometry: .init(kind: .roundedRectangle, size: .init(x: 120, y: 48, z: 0)),
            transform: .init(position: .init(x: 20, y: 20, z: 0)), accessibleDescription: "Diagram body.")
        chartScene.objects["icon"] = ExplanationObject(
            id: "icon", geometry: .init(kind: .point, radius: 5),
            transform: .init(position: .init(x: 30, y: 30, z: 0)), accessibleDescription: "Diagram icon.")
        chartScene.objects["join"] = ExplanationObject(
            id: "join", geometry: .init(kind: .connector, fromID: "body", toID: "force"),
            accessibleDescription: "Connector inside the diagram.")
        chartScene.objects["where"] = ExplanationObject(
            id: "where", geometry: .init(kind: .badge, radius: 10), text: "scroll",
            accessibleDescription: "Scroll guidance.")
        for word in ["hover", "click"] {
            chartScene.objects[word] = ExplanationObject(
                id: word, geometry: .init(kind: .badge, radius: 10),
                transform: .init(position: .init(x: 200, y: word == "hover" ? 40 : 80, z: 0)),
                text: word, accessibleDescription: "\(word) guidance.")
        }
        let chartFrame = VisualPrimitiveRenderer.render(chartScene)
        let bars = try #require(chartFrame.mark("force"))
        #expect(bars.chartValues == [2, 5])
        #expect(bars.units == "N")
        #expect(bars.includesBaseline)
        #expect(bars.provenance == "Example data, not measured")
        #expect(bars.accessibleDescription.contains("Units N."))
        #expect(chartFrame.mark("join")?.points.count == 2)
        #expect(chartFrame.mark("icon")?.kind == .point)
        let scroll = try #require(chartFrame.mark("where"))
        #expect(scroll.guidance == "scroll" && scroll.performsAction == false && scroll.clickThrough)
        #expect(scroll.points[0] != .zero)
        let again = VisualPrimitiveRenderer.render(chartScene).mark("where")?.points[0]
        #expect(again == scroll.points[0])
        #expect(chartFrame.mark("hover")?.guidance == "hover")
        #expect(chartFrame.mark("click")?.guidance == "click")
        #expect(VisualGuidance.allCases.allSatisfy { VisualMarkPolicy.performsUserAction($0) == false })

        var scaled = straightPart
        scaled.transform.scale = .init(x: 2, y: 1, z: 1)
        #expect(bumperX(scaled) != bumperX(straightPart))
    }

    @Test func flatFallbackParksAnOffCameraPrimitiveAndKeepsItsShade() throws {
        let scene = try VisualKindGallery.scene()
        let drawn = VisualPrimitiveRenderer.render(scene)
        let failed = try #require(drawn.mark("back-cone"))
        #expect(failed.flatFallback && failed.points.isEmpty)
        #expect(failed.shade == VisualShade.factor(metalness: nil))

        let glyphs = SceneKitOverlayFallback.glyphs(for: scene)
        #expect(glyphs == SceneKitOverlayFallback.glyphs(for: scene))
        #expect(glyphs.contains { $0.id == "dot" } == false)
        #expect(glyphs.contains { $0.id == "card-a" } == false)
        let block = try #require(glyphs.first { $0.id == "block" })
        #expect(block.shape == "box" && block.silhouette == .box && block.parked == false)
        let note = try #require(glyphs.first { $0.id == "block-note" })
        #expect(note.parked == false && note.shade == nil && note.silhouette == .mark)
        let nozzle = try #require(glyphs.first { $0.id == "nozzle" })
        let projected = try #require(drawn.mark("nozzle"))
        #expect(nozzle.parked == false && nozzle.silhouette == .cone && nozzle.shape == "cone")
        #expect(nozzle.point == projected.points.first)
        #expect(nozzle.shade == VisualShade.factor(metalness: nil))
        let parked = try #require(glyphs.first { $0.id == "back-cone" })
        #expect(parked.parked && parked.silhouette == .cone)
        #expect(parked.shade == VisualShade.factor(metalness: nil))
        #expect(parked.accessibleDescription.contains("Cone behind the camera"))
        #expect(parked.point.x >= 1 && parked.point.x <= scene.canvasSize.width - 1)
        #expect(parked.point.y >= 1 && parked.point.y <= scene.canvasSize.height - 1)
        let summary = SceneKitOverlayFallback.spokenSummary(glyphs)
        #expect(summary.contains("flat fallback"))
        #expect(summary.contains("Cone behind the camera"))
        #expect(summary.contains("cone, projected"))

        let edge = ExplanationVector3(x: 190, y: 60, z: 0)
        let viewport = ExplanationSize2(width: 200, height: 120)
        let fitted = SceneKitOverlayFallback.centerKeepingTheLabelInside(edge, shape: "cone", viewport: viewport)
        #expect(fitted.x < edge.x)
        let labelRight = fitted.x + SceneKitOverlayFallback.glyphRadius + SceneKitOverlayFallback.labelGap
            + SceneKitOverlayFallback.labelWidth(shape: "cone")
        #expect(labelRight <= viewport.width - SceneKitOverlayFallback.labelInset + 0.001)

        let thin = ExplanationObject(id: "plane", space: .world,
                                    geometry: .init(kind: .box, size: .init(x: 4, y: 0.02, z: 2)),
                                    transform: .init(position: .init(x: 0, y: 0, z: 0)),
                                    accessibleDescription: "Thin box standing in for a plane.")
        var withPlane = scene
        withPlane.objects["plane"] = thin
        let plane = try #require(SceneKitOverlayFallback.glyphs(for: withPlane).first { $0.id == "plane" })
        #expect(plane.shape == "box" && plane.silhouette == .box && plane.parked == false)

        var far = ExplanationScene(sessionID: scene.sessionID, sceneID: scene.sceneID,
                                   canvasSize: scene.canvasSize, camera: scene.camera)
        far.objects["left-behind"] = ExplanationObject(
            id: "left-behind", space: .world, geometry: .init(kind: .cone, radius: 0.2, depth: 0.4),
            transform: .init(position: .init(x: 0, y: 0.5, z: 30)),
            accessibleDescription: "First cone behind the camera.")
        far.objects["wide"] = ExplanationObject(
            id: "wide", space: .world, geometry: .init(kind: .box, size: .init(x: 0.4, y: 0.4, z: 0.4)),
            transform: .init(position: .init(x: 80, y: 0, z: 0)),
            accessibleDescription: "Box outside the viewport.")
        let outside = SceneKitOverlayFallback.glyphs(for: far)
        let first = try #require(outside.first { $0.id == "left-behind" })
        let second = try #require(outside.first { $0.id == "wide" })
        #expect(first.parked && second.parked && first.point != second.point)
        #expect(first.silhouette == .cone && second.silhouette == .box)

        var hidden = ExplanationScene(sessionID: scene.sessionID, sceneID: scene.sceneID, canvasSize: scene.canvasSize)
        hidden.objects["asleep"] = ExplanationObject(
            id: "asleep", space: .world, geometry: .init(kind: .sphere, radius: 0.2),
            accessibleDescription: "Hidden sphere.", reveal: 0)
        #expect(SceneKitOverlayFallback.glyphs(for: hidden).isEmpty)
        var degenerate = scene
        degenerate.canvasSize = .init(width: 0, height: 720)
        #expect(SceneKitOverlayFallback.glyphs(for: degenerate).isEmpty)

        let covered = ExplanationPart(id: "cover", kind: .box, accessibleDescription: "Covered box.")
        let open = ExplanationPart(id: "open", kind: .sphere, accessibleDescription: "Open sphere.")
        var cut = ExplanationScene(sessionID: scene.sessionID, sceneID: scene.sceneID, canvasSize: scene.canvasSize)
        cut.model = ExplanationModel3D(parts: ["cover": covered, "open": open],
                                      cutaway: .init(style: .hide, partIDs: ["cover"]))
        let cutGlyphs = SceneKitOverlayFallback.glyphs(for: cut)
        #expect(cutGlyphs.contains { $0.id == "cover" } == false)
        #expect(cutGlyphs.contains { $0.id == "open" && $0.silhouette == .sphere })

        var shell = ExplanationPart(id: "shell", kind: .recipe, recipe: .carShell, accessibleDescription: "Shaded shell.")
        shell.material.metalness = 1
        var shaded = ExplanationScene(sessionID: scene.sessionID, sceneID: scene.sceneID, canvasSize: scene.canvasSize)
        shaded.model = ExplanationModel3D(parts: ["shell": shell])
        let bumper = try #require(SceneKitOverlayFallback.glyphs(for: shaded).first { $0.id == "shell.bumper-front" })
        #expect(bumper.parked == false && bumper.silhouette == .box)
        #expect(bumper.shade == VisualShade.factor(metalness: 1))
        var turned = shell
        turned.transform.rotation.y = 0.8
        var yawed = shaded
        yawed.model = ExplanationModel3D(parts: ["shell": turned])
        let turnedBumper = try #require(SceneKitOverlayFallback.glyphs(for: yawed).first { $0.id == "shell.bumper-front" })
        #expect(turnedBumper.point.x != bumper.point.x)

        #expect(SceneKitOverlayFallback.useFlatOverlay(metalAvailable: false))
        #expect(SceneKitOverlayFallback.useFlatOverlay(metalAvailable: true) == false)
        #expect(SceneKitOverlayFallback.useFlatOverlay(metalAvailable: true, forced: true))
    }

    @Test func theCapabilityMatrixMatchesTheProtocolKinds() {
        #expect(Set(ExplanationGeometry.Kind.allCases.map(\.rawValue)) == Set(VisualCapabilityMatrix.geometryKindsOnMain))
        #expect(!VisualCapabilityMatrix.geometryKindsOnMain.contains("pill"))
        #expect(!VisualCapabilityMatrix.geometryKindsOnMain.contains("plane"))
        #expect(!VisualCapabilityMatrix.geometryKindsOnMain.contains("callout"))
        let ids = VisualCapabilityMatrix.rows.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(VisualCapabilityMatrix.rows.allSatisfy { $0.evidence == "proposed" })
        #expect(VisualCapabilityMatrix.rows.allSatisfy { ["tested", "unsupported", "notStarted"].contains($0.status) })
        #expect(VisualCapabilityMatrix.rows.contains { $0.id == "spec-F22" && $0.status == "tested" })
        #expect(VisualCapabilityMatrix.rows.contains { $0.id == "spec-F19" && $0.status == "tested" })
        #expect(VisualCapabilityMatrix.rows.contains { $0.id == "spec-F20" && $0.status == "tested" })
        #expect(VisualCapabilityMatrix.rows.contains { $0.id == "spec-guidance" && $0.status == "tested" })
        #expect(VisualCapabilityMatrix.rows.contains { $0.id == "spec-F23" && $0.status == "notStarted" })
        #expect(VisualCapabilityMatrix.protocolMergeNotes.joined(separator: " ").contains("947"))
        #expect(VisualCapabilityMatrix.protocolMergeNotes.joined(separator: " ").contains("No geometry kind was added"))
        #expect(PlaybackClockStub.note.contains("not run") || PlaybackClockStub.note.contains("not an") || PlaybackClockStub.note.contains("Live provider"))
    }
}
