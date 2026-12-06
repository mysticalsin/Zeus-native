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
        #expect(VisualCapabilityMatrix.rows.allSatisfy { $0.status == "tested" })
        #expect(VisualCapabilityMatrix.rows.allSatisfy { VisualCapabilityMatrix.rowNamesKeepers($0) })
        #expect(VisualCapabilityMatrix.rows.contains {
            $0.id == "spec-F23" && $0.status == "tested"
                && $0.normalTest == "theMessageZeusOutlineHugsCallerBoundsAndDoesNotSend"
        })
        #expect(VisualCapabilityMatrix.protocolMergeNotes.joined(separator: " ").contains("947"))
        #expect(VisualCapabilityMatrix.protocolMergeNotes.joined(separator: " ").contains("No geometry kind was added"))
        #expect(PlaybackClockStub.note.contains("not run") || PlaybackClockStub.note.contains("not an") || PlaybackClockStub.note.contains("Live provider"))
    }

    @Test func ringAccessibleDescriptionNamesTheRing() throws {
        let frame = VisualPrimitiveRenderer.render(try VisualKindGallery.scene())
        let ring = try #require(frame.mark("spot"))
        #expect(ring.accessibleDescription == "Ring.")
        #expect(ring.clickThrough)
        #expect(ring.performsAction == false)
    }

    @Test func textRectStaysInsideTheControl() {
        let control = VisualRect(x: 100, y: 80, width: 200, height: 40)
        let hugged = VisualBoundHug.hug(bounds: control, offset: 8, cornerRadius: 18)
        #expect(VisualBoundHug.outlineCoversText(bounds: control, text: hugged.textRect) == false)
        #expect(control.contains(hugged.textRect))
    }

    @Test func aResizeLeavesTheNormalizedPathUnchanged() {
        let ramp = [ExplanationVector3(x: 280, y: 520, z: 0), .init(x: 460, y: 360, z: 0)]
        let before = VisualResize.normalized(ramp, canvas: .init(width: 1280, height: 720))
        let grown = ramp.map { ExplanationVector3(x: $0.x * 2, y: $0.y * 2, z: 0) }
        let after = VisualResize.normalized(grown, canvas: .init(width: 2560, height: 1440))
        #expect(before == after)
        #expect(before.isEmpty == false)
    }

    @Test func compactFallbackStaysLabeled() {
        let crowded = VisualRect(x: 0, y: 0, width: 40, height: 30)
        let tinyCanvas = VisualRect(x: 0, y: 0, width: 50, height: 40)
        let fallback = VisualPillPlacement.place(anchor: crowded, pillSize: .init(width: 80, height: 40),
                                                 obstacles: [tinyCanvas], canvas: tinyCanvas)
        #expect(fallback.compact)
        var scene = ExplanationScene(sessionID: VisualKindGallery.sessionID, sceneID: VisualKindGallery.sceneID,
                                     canvasSize: .init(width: 50, height: 40))
        scene.objects["note"] = ExplanationObject(
            id: "note", geometry: .init(kind: .badge, radius: 8),
            transform: .init(position: fallback.center), text: "note",
            accessibleDescription: "Compact pill.")
        let mark = VisualPrimitiveRenderer.render(scene).mark("note")
        #expect(mark?.text == "note")
        #expect(mark?.accessibleDescription == "Compact pill.")
    }

    @Test func headingRemainsWhenTheBodyIsStillHidden() {
        let partial = VisualCardText.visible("Heading\nThe body explains the diagram in words", reveal: 0.4)
        let full = VisualCardText.visible("Heading\nThe body explains the diagram in words", reveal: 1)
        #expect(partial == "Heading")
        #expect(full.hasPrefix("Heading\n"))
        #expect(full.contains("explains"))
    }

    @Test func accessibleSentenceIncludesProvenanceAndUnits() throws {
        let axis = ExplanationChartAxis(scale: .linear, units: "N", includeZero: true, source: .example)
        let summary = try #require(VisualChartReadout.summarize(kind: .chart, values: [2, 5], labels: ["alpha", "beta"],
                                                                axis: axis, accessible: "Example chart."))
        #expect(summary.provenance == "Example data, not measured")
        #expect(summary.accessible.contains("Units N."))
        #expect(summary.accessible.contains(summary.provenance))
    }

    @Test func missingBytesDrawImageUnavailable() throws {
        let mark = try #require(photo("licensed-car", .retrievedPhoto, bytesPresent: false, consent: false, spending: false))
        #expect(mark.flatFallback)
        #expect(mark.text?.contains("Image unavailable") == true)
    }

    @Test func captionIncludesTheAttribution() throws {
        let missing = try #require(photo("licensed-car", .retrievedPhoto, bytesPresent: false, consent: false, spending: false))
        #expect(missing.text?.contains("Fixture library, CC0") == true)
        let shown = try #require(photo("licensed-car", .retrievedPhoto, bytesPresent: true, consent: false, spending: false))
        #expect(shown.flatFallback == false)
        #expect(shown.text == "Fixture library, CC0")
    }

    @Test func blockedWithoutConsentOrSpendingApproval() throws {
        let mark = try #require(photo("made-up", .generatedImage, bytesPresent: true, consent: false, spending: false))
        #expect(mark.flatFallback)
        #expect(mark.text == "Generated image needs consent and spending approval")
    }

    @Test func captionSaysNotADocumentaryPhoto() throws {
        let mark = try #require(photo("made-up", .generatedImage, bytesPresent: true, consent: true, spending: true))
        #expect(mark.text?.hasPrefix("Generated image. Not a documentary photo.") == true)
    }

    @Test func galleryBackConeIsAFlatFallback() throws {
        let frame = VisualPrimitiveRenderer.render(try VisualKindGallery.scene())
        #expect(frame.mark("back-cone")?.flatFallback == true)
        #expect(frame.mark("back-cone")?.points.isEmpty == true)
        #expect(frame.mark("nozzle")?.flatFallback == false)
    }

    @Test func theMessageZeusOutlineHugsCallerBoundsAndDoesNotSend() throws {
        let localX = -1200.0 - (-1920.0)
        let grounding = try VisualComposerGrounding(targetId: "message-composer", x: localX, y: 40, width: 420, height: 52, cornerRadius: 16)
        let canvas = VisualRect(x: 0, y: 0, width: 1440, height: 900)
        let outline = try VisualComposerFixture.outline(grounding: grounding, canvas: canvas)
        #expect(outline.sendsMessage == false)
        #expect(outline.passiveClickThrough)
        #expect(outline.targetId == "message-composer")
        #expect(outline.offsetPt == 2)
        #expect(outline.cornerRadius == 16)
        #expect(outline.frame.geometry.kind == .highlight)
        #expect(outline.pill.geometry.kind == .badge)
        #expect(Set([outline.frame.geometry.kind.rawValue, outline.pill.geometry.kind.rawValue])
            .isSubset(of: Set(VisualCapabilityMatrix.geometryKindsOnMain)))
        var scene = ExplanationScene(sessionID: VisualKindGallery.sessionID, sceneID: VisualKindGallery.sceneID,
                                     canvasSize: .init(width: canvas.width, height: canvas.height))
        scene = try ExplanationSceneReducer.applyingOperations([.create(outline.frame), .create(outline.pill)],
                                                              to: scene, resultingRevision: 1)
        let drawn = VisualPrimitiveRenderer.render(scene)
        let frame = try #require(drawn.mark(VisualComposerFixture.frameID))
        let pill = try #require(drawn.mark(VisualComposerFixture.pillID))
        #expect(frame.kind == .highlight && frame.clickThrough && frame.performsAction == false)
        #expect(frame.lineWidth == VisualComposerFixture.offsetPt)
        let minX = frame.points.map(\.x).min() ?? 0
        let maxX = frame.points.map(\.x).max() ?? 0
        let minY = frame.points.map(\.y).min() ?? 0
        let maxY = frame.points.map(\.y).max() ?? 0
        #expect(abs(minX - (grounding.x - 2)) < 0.001)
        #expect(abs(maxX - (grounding.x + grounding.width + 2)) < 0.001)
        #expect(abs(minY - (grounding.y - 2)) < 0.001)
        #expect(abs(maxY - (grounding.y + grounding.height + 2)) < 0.001)
        let deviation = VisualComposerFixture.edgeDeviationPt(
            bounds: grounding.bounds,
            frame: .init(x: minX, y: minY, width: maxX - minX, height: maxY - minY))
        #expect(deviation.median <= 3)
        #expect(deviation.max <= 6)
        #expect(deviation.median == 2 && deviation.max == 2)
        let pillRect = VisualRect(x: (pill.points[0].x) - 14, y: pill.points[0].y - 14, width: 28, height: 28)
        #expect(pillRect.overlaps(grounding.bounds) == false)
        #expect(pill.text == "Message Zeus")
        #expect(pill.performsAction == false && pill.clickThrough)
        #expect(pill.guidance == nil)
    }

    @Test func aStoredScreenshotIsNotComposerGrounding() throws {
        #expect(VisualComposerFixture.storedScreenshot == nil)
        #expect(throws: VisualComposerRefusal.refused("grounding")) {
            _ = try VisualComposerGrounding(targetId: "message-composer", x: .nan, y: 40, width: 420, height: 52, cornerRadius: 16)
        }
        #expect(throws: VisualComposerRefusal.refused("grounding")) {
            _ = try VisualComposerGrounding(targetId: "", x: 10, y: 10, width: 80, height: 40, cornerRadius: 8)
        }
        #expect(throws: VisualComposerRefusal.refused("grounding")) {
            _ = try VisualComposerGrounding(targetId: "message-composer", x: 0, y: 0, width: 80, height: 40, cornerRadius: 0)
        }
        let grounding = try VisualComposerGrounding(targetId: "message-composer", x: 0, y: 0, width: 80, height: 40, cornerRadius: 8)
        #expect(throws: VisualComposerRefusal.refused("bounds")) {
            _ = try VisualComposerFixture.outline(grounding: grounding, canvas: VisualRect(x: 10, y: 10, width: 40, height: 20))
        }
        #expect(throws: VisualComposerRefusal.refused("pill")) {
            _ = try VisualComposerFixture.outline(grounding: grounding, canvas: VisualRect(x: 0, y: 0, width: 80, height: 40))
        }
    }

    @Test func theComposerPillNamesMessageZeus() throws {
        let grounding = try VisualComposerGrounding(targetId: "message-composer", x: 720, y: 40, width: 420, height: 52, cornerRadius: 16)
        let outline = try VisualComposerFixture.outline(grounding: grounding, canvas: .init(x: 0, y: 0, width: 1440, height: 900))
        #expect(outline.pill.text == "Message Zeus")
        #expect(outline.pill.accessibleDescription == "Message Zeus")
        #expect(outline.frame.accessibleDescription.contains("message-composer"))
        var scene = ExplanationScene(sessionID: VisualKindGallery.sessionID, sceneID: VisualKindGallery.sceneID,
                                     canvasSize: .init(width: 1440, height: 900))
        scene.objects[outline.pill.id] = outline.pill
        scene.objects[outline.frame.id] = outline.frame
        let pill = try #require(VisualPrimitiveRenderer.render(scene).mark(outline.pill.id))
        #expect(pill.text == "Message Zeus")
        #expect(pill.accessibleDescription == "Message Zeus")
    }

    @Test func aHiddenObjectStaysInTheSceneAndLeavesTheDrawList() throws {
        var scene = ExplanationScene(sessionID: VisualKindGallery.sessionID, sceneID: VisualKindGallery.sceneID,
                                     canvasSize: .init(width: 320, height: 200))
        let note = ExplanationObject(id: "note", geometry: .init(kind: .card, size: .init(x: 80, y: 32, z: 0)),
                                    text: "Note", accessibleDescription: "Editable note.")
        scene = try ExplanationSceneReducer.applyingOperations([.create(note)], to: scene, resultingRevision: 1)
        var hidden = try #require(scene.objects["note"]).style
        hidden.opacity = 0
        scene = try ExplanationSceneReducer.applyingOperations([.update(id: "note", patch: .init(style: hidden))],
                                                              to: scene, resultingRevision: 2)
        #expect(scene.objects["note"] != nil)
        #expect(scene.objects["note"]?.style.opacity == 0)
        #expect(VisualPrimitiveRenderer.render(scene).mark("note") == nil)
    }

    @Test func performsUserActionIsFalse() {
        #expect(VisualMarkPolicy.clickThrough)
        #expect(VisualGuidance.allCases.allSatisfy { VisualMarkPolicy.performsUserAction($0) == false })
    }

    @Test func theWordsNameTheGesture() {
        var scene = ExplanationScene(sessionID: VisualKindGallery.sessionID, sceneID: VisualKindGallery.sceneID,
                                     canvasSize: .init(width: 320, height: 200))
        for (index, word) in VisualGuidance.allCases.enumerated() {
            scene.objects[word.rawValue] = ExplanationObject(
                id: word.rawValue, geometry: .init(kind: .badge, radius: 10),
                transform: .init(position: .init(x: 40, y: Double(30 + index * 36), z: 0)),
                text: word.rawValue, accessibleDescription: "\(word.rawValue) guidance.")
        }
        let frame = VisualPrimitiveRenderer.render(scene)
        for word in VisualGuidance.allCases {
            #expect(frame.mark(word.rawValue)?.text == word.rawValue)
            #expect(frame.mark(word.rawValue)?.guidance == word.rawValue)
            #expect(frame.mark(word.rawValue)?.performsAction == false)
        }
    }

    private func photo(_ id: String, _ provenance: ExplanationProvenance, bytesPresent: Bool, consent: Bool, spending: Bool) -> VisualDrawMark? {
        var scene = ExplanationScene(sessionID: VisualKindGallery.sessionID, sceneID: VisualKindGallery.sceneID,
                                     canvasSize: .init(width: 320, height: 240))
        scene.objects["photo"] = ExplanationObject(
            id: "photo", geometry: .init(kind: .image, size: .init(x: 160, y: 120, z: 0)),
            accessibleDescription: "Picture.", assetID: id, provenance: provenance)
        let record = VisualAssetRecord(id: id, kind: provenance == .generatedImage ? .generated : .licensed,
                                      pixelWidth: 1600, pixelHeight: 900, attribution: "Fixture library, CC0",
                                      consent: consent, spendingApproved: spending, bytesPresent: bytesPresent)
        return VisualPrimitiveRenderer.render(scene, assets: [id: record]).mark("photo")
    }
}
