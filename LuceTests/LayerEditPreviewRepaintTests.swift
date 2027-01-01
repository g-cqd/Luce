// swift-format-ignore-file: NeverForceUnwrap
// Force-unwrap is idiomatic in tests (fixture setup: CGContext, baseAddress, CGColorSpace).

import AemiRuntime
import AemiTestKit
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
@preconcurrency import Metal
import Observation
import SwiftUI
import Testing

@testable import Luce

/// REPRO harness for "editing a layer does not necessarily update the preview".
///
/// Drives the **real** edit path — a `ProcessingCoordinator` fed exactly as
/// `EditorSession.enqueueCurrentSnapshot` feeds it (base snapshot + the
/// document-owned `layers` stack, post-`commitFocusedEdits`), with edits applied
/// through the real `AdjustmentPresenter` bindings (the same calls the UI makes) —
/// and asserts the coordinator's render OUTPUT (bytewise) changes and reflects the
/// edit. Before + after go through the SAME coordinator so the render-loop dedup
/// memory is exercised for real.
@Suite("Layer edit preview repaint")
@MainActor
struct LayerEditPreviewRepaintTests {
    // MARK: - Case (a): first edit right after focusing a higher layer

    @Test func firstEditAfterFocusingHigherLayerRepaints() async throws {
        let fixture = try Fixture()
        defer { fixture.tearDown() }

        // Add a higher layer (focuses it, neutral baseline snapshot).
        fixture.presenter.addLayer()
        let higherID = try #require(fixture.document.layers.last?.id)
        #expect(fixture.presenter.focusedLayerID == higherID)

        // Initial render establishes the dedup memory (the frame on screen).
        let before = try #require(await fixture.renderCurrent())

        // The FIRST edit right after focusing — the exact call the slider makes.
        fixture.presenter.renderedFloat(\.exposure).wrappedValue = 1.5
        // The real enqueue path must have folded the edit into the focused layer.
        #expect(fixture.document.layers.last?.snapshot.exposure == 1.5)

        let after = try #require(await fixture.renderCurrent())
        #expect(!Fixture.bitwiseEqual(before, after), "first edit after focus did not repaint")
    }

    // MARK: - Case (b): editing a higher layer that composites (opacity/blend)

    @Test func editingCompositingHigherLayerRepaints() async throws {
        let fixture = try Fixture()
        defer { fixture.tearDown() }

        fixture.presenter.addLayer()
        let higherID = try #require(fixture.document.layers.last?.id)
        // Give the higher layer real compositing (opacity < 1 + multiply blend).
        fixture.presenter.setLayerBlendMode(higherID, .multiply)
        fixture.presenter.setLayerOpacity(higherID, 0.5)
        #expect(fixture.document.layers.last?.requiresCompositing == true)

        let before = try #require(await fixture.renderCurrent())

        // Edit a rendered param on the compositing higher layer.
        fixture.presenter.renderedFloat(\.exposure).wrappedValue = 1.2
        #expect(fixture.document.layers.last?.snapshot.exposure == 1.2)

        let after = try #require(await fixture.renderCurrent())
        #expect(
            !Fixture.bitwiseEqual(before, after),
            "editing a compositing higher layer did not repaint")
    }

    // MARK: - Case (c): editing the base while a higher layer exists

    @Test func editingBaseWithHigherLayerRepaints() async throws {
        let fixture = try Fixture()
        defer { fixture.tearDown() }

        fixture.presenter.addLayer()
        let baseID = try #require(fixture.document.layers.first?.id)
        fixture.presenter.focus(baseID)
        #expect(fixture.presenter.isBaseFocused)

        let before = try #require(await fixture.renderCurrent())

        fixture.presenter.renderedFloat(\.exposure).wrappedValue = 1.3
        #expect(fixture.document.layers.first?.snapshot.exposure == 1.3)

        let after = try #require(await fixture.renderCurrent())
        #expect(
            !Fixture.bitwiseEqual(before, after),
            "editing the base with a higher layer present did not repaint")
    }

    // MARK: - Case (d): an edit that changes only a higher layer (base unchanged)

    @Test func editingOnlyHigherLayerRepaintsWithBaseUnchanged() async throws {
        let fixture = try Fixture()
        defer { fixture.tearDown() }

        fixture.presenter.addLayer()
        let higherID = try #require(fixture.document.layers.last?.id)
        #expect(fixture.presenter.focusedLayerID == higherID)
        let baseBefore = try #require(fixture.document.layers.first?.snapshot)

        let before = try #require(await fixture.renderCurrent())

        fixture.presenter.renderedFloat(\.contrast).wrappedValue = 0.6
        #expect(fixture.document.layers.last?.snapshot.contrast == 0.6)
        // Base snapshot must be untouched by a higher-layer-only edit.
        #expect(fixture.document.layers.first?.snapshot == baseBefore)

        let after = try #require(await fixture.renderCurrent())
        #expect(
            !Fixture.bitwiseEqual(before, after),
            "an edit that changes only a higher layer did not repaint")
    }

    // MARK: - Case (e): editing a higher layer over an AUTHORITATIVE source texture

    /// Native-RAW previews start the coordinator with an authoritative input
    /// texture (`textureIsAuthoritative == true`), whose identity fast path
    /// returns the cached texture rather than the source CIImage. A higher-layer
    /// edit must still leave that fast path and repaint.
    @Test func editingHigherLayerOverAuthoritativeTextureRepaints() async throws {
        let metal = try MetalContext()
        // A content-bearing authoritative texture (a black texture would make a
        // multiplicative exposure edit a no-op — physically correct, not a bug).
        let source = Fixture.makeGradient()
        let texture = try await metal.makeTexture(from: source)
        let coordinator = ProcessingCoordinator(
            effects: ImagePipeline.defaultEffects(), metal: metal)
        let startTask = Task {
            await coordinator.start(with: source, inputTexture: SendableMetalTexture(texture))
        }
        defer {
            coordinator.stop()
            startTask.cancel()
        }

        let base = EditLayer(name: EditLayer.baseName, snapshot: .identity)
        let higherNeutral = EditLayer(name: "Layer 2", snapshot: .identity)

        // Neutral stack over the authoritative texture → identity fast path.
        coordinator.enqueue(base.snapshot, layers: [base, higherNeutral])
        let beforeFrame = try #require(await Fixture.nextFramePublic(coordinator))
        let before = Fixture.readbackFloats(beforeFrame)

        // Edit the higher layer.
        var higherEdited = higherNeutral
        higherEdited.snapshot = EditSnapshot(exposure: 1.4).masked()
        coordinator.enqueue(base.snapshot, layers: [base, higherEdited])
        let afterFrame = try #require(await Fixture.nextFramePublic(coordinator))
        let after = Fixture.readbackFloats(afterFrame)

        #expect(
            !Fixture.bitwiseEqual(before, after),
            "higher-layer edit over authoritative texture did not repaint")
    }

    // MARK: - Case (f): end-to-end through EditorSession.processedImage

    /// The most faithful path: drives `EditorSession`'s real pipeline
    /// (`startProcessingPipeline` → coordinator → renderStream → conversion →
    /// `processedImage`) and asserts the on-canvas CGImage actually changes when a
    /// higher layer is edited through the presenter.
    @Test func higherLayerEditUpdatesSessionProcessedImage() async throws {
        let fixture = try Fixture()
        defer { fixture.tearDown() }

        // Stage the neutral layer before the baseline so its frame cannot satisfy the edit wait.
        fixture.presenter.addLayer()
        fixture.session.startProcessingPipeline()
        let initial = try #require(try await fixture.waitForProcessedImage(changedFrom: nil))

        // Edit the higher layer through the real presenter binding.
        fixture.presenter.renderedFloat(\.exposure).wrappedValue = 1.5
        #expect(fixture.document.layers.last?.snapshot.exposure == 1.5)

        let updated = try #require(try await fixture.waitForProcessedImage(changedFrom: initial))
        #expect(updated !== initial, "session.processedImage did not update after a higher-layer edit")
        // Airtight: the on-canvas pixels actually changed, not just the object.
        let initialBytes = try #require(Fixture.cgImageBytes(initial))
        let updatedBytes = try #require(Fixture.cgImageBytes(updated))
        #expect(
            initialBytes != updatedBytes,
            "session.processedImage pixels did not change after a higher-layer edit")
    }

    // MARK: - Sequential distinct edits (the "touch twice" class)

    /// Consecutive distinct edits on a focused higher layer must each repaint —
    /// the dedup memory must not latch after the first edit.
    @Test func consecutiveHigherLayerEditsEachRepaint() async throws {
        let fixture = try Fixture()
        defer { fixture.tearDown() }

        fixture.presenter.addLayer()
        var previous = try #require(await fixture.renderCurrent())
        for value: Float in [0.5, 1.0, 1.5] {
            fixture.presenter.renderedFloat(\.exposure).wrappedValue = value
            let frame = try #require(await fixture.renderCurrent())
            #expect(
                !Fixture.bitwiseEqual(previous, frame),
                "edit exposure=\(value) on a higher layer did not repaint")
            previous = frame
        }
    }

    // MARK: - Layer-panel mutations repaint (opacity / enable)

    @Test func layerPanelOpacityAndEnableEditsRepaint() async throws {
        let fixture = try Fixture()
        defer { fixture.tearDown() }

        // A higher layer with a real effect so its presence is visible.
        fixture.presenter.addLayer()
        let higherID = try #require(fixture.document.layers.last?.id)
        fixture.presenter.renderedFloat(\.exposure).wrappedValue = 1.5

        let enabledFull = try #require(await fixture.renderCurrent())

        // Dropping opacity composites the layer partially → different pixels.
        fixture.presenter.setLayerOpacity(higherID, 0.4)
        #expect(fixture.document.layers.last?.opacity == 0.4)
        let partialOpacity = try #require(await fixture.renderCurrent())
        #expect(
            !Fixture.bitwiseEqual(enabledFull, partialOpacity),
            "changing a layer's opacity did not repaint")

        // Toggling the layer off removes its contribution → different pixels.
        fixture.presenter.setLayerEnabled(higherID, false)
        #expect(fixture.document.layers.last?.isEnabled == false)
        let disabled = try #require(await fixture.renderCurrent())
        #expect(
            !Fixture.bitwiseEqual(partialOpacity, disabled),
            "disabling a layer did not repaint")
    }

    // MARK: - The "necessarily": a disabled focused layer edit yields no change

    /// Characterizes the one condition under which "editing the layer" legitimately
    /// does NOT change the preview: the focused layer is **disabled**. The panel
    /// still edits a focused layer while it is toggled off, so its snapshot changes,
    /// but the executor skips disabled layers — so the render is byte-identical.
    /// This is correct (a bypassed layer contributes nothing) and is the most
    /// likely explanation for the user's "does not necessarily update" report.
    @Test func editingADisabledFocusedLayerYieldsNoVisibleChange() async throws {
        let fixture = try Fixture()
        defer { fixture.tearDown() }

        fixture.presenter.addLayer()
        let higherID = try #require(fixture.document.layers.last?.id)
        // Toggle the (still-focused) higher layer off.
        fixture.presenter.setLayerEnabled(higherID, false)
        #expect(fixture.presenter.focusedLayerID == higherID)
        #expect(fixture.document.layers.last?.isEnabled == false)

        let before = try #require(await fixture.renderCurrent())

        // The edit DOES reach the (disabled) focused layer's snapshot…
        fixture.presenter.renderedFloat(\.exposure).wrappedValue = 1.5
        #expect(fixture.document.layers.last?.snapshot.exposure == 1.5)

        // …yet the render is unchanged: a disabled layer is skipped by the executor.
        let after = try #require(await fixture.renderCurrent())
        #expect(
            Fixture.bitwiseEqual(before, after),
            "a disabled layer unexpectedly contributed to the render")
    }

    // MARK: - Fixture

    @MainActor
    private final class Fixture {
        let clock: TestClock
        let spy: TaskProviderSpy
        let session: EditorSession
        let presenter: AdjustmentPresenter
        let metal: MetalContext
        let coordinator: ProcessingCoordinator
        private let startTask: Task<Void, Never>

        var document: ImageDocument { session.document }

        init() throws {
            let clock = TestClock()
            let spy = TaskProviderSpy(defaultTimeout: .seconds(5))
            let storeURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("LayerEditRepaint-\(UUID().uuidString)", isDirectory: true)
                .appendingPathComponent("PhotoEdits.json")
            let session = EditorSession(
                photoEditStore: PhotoEditStore(url: storeURL), clock: clock, taskProvider: spy)
            session.document = ImageDocument(payload: Self.makePayload())
            let undo = UndoController(clock: clock)
            self.clock = clock
            self.spy = spy
            self.session = session
            self.presenter = AdjustmentPresenter(session: session, undoController: undo)

            let metal = try MetalContext()
            self.metal = metal
            let coordinator = ProcessingCoordinator(
                effects: ImagePipeline.defaultEffects(), metal: metal)
            self.coordinator = coordinator
            let source = session.document.previewImage ?? session.document.originalImage!
            self.startTask = Task { await coordinator.start(with: source) }
        }

        func tearDown() {
            session.stopProcessingPipeline()
            spy.cancelPendingWork()
            spy.cancelObservations()
            coordinator.stop()
            startTask.cancel()
        }

        /// Enqueue the current document stack exactly as
        /// `EditorSession.enqueueCurrentSnapshot` does, then read back the next
        /// rendered frame's floats. Returns nil if no frame arrives (a dropped /
        /// deduped repaint) so the caller's `#require` fails cleanly.
        func renderCurrent() async -> [Float]? {
            // Mirror the session choke point: fold in-flight buffer edits, then
            // enqueue base snapshot + the whole owned stack.
            document.commitFocusedEdits()
            let stack = document.layers
            let base = stack.first?.snapshot ?? EditSnapshot(from: document.parameters)
            coordinator.enqueue(base, layers: stack)
            guard let frame = await Self.nextFrame(coordinator) else { return nil }
            return Self.readbackFloats(frame)
        }

        /// Waits for a newly assigned processed image, failing if the pipeline stalls.
        func waitForProcessedImage(
            changedFrom old: CGImage?, timeout: Duration = .seconds(5)
        ) async throws -> CGImage? {
            let images = Observations { self.session.processedImage }
            let rendered = AsyncEventProbe<CGImage>(label: "processed image")
            let observer = Task {
                for await image in images {
                    guard let image, image !== old else { continue }
                    rendered.record(image)
                    return
                }
            }
            defer { observer.cancel() }
            try await rendered.wait(forAtLeast: 1, timeout: timeout)
            await observer.value
            return rendered.events.first
        }

        // MARK: Helpers

        static func nextFramePublic(
            _ coordinator: ProcessingCoordinator
        ) async -> CIImage? {
            await nextFrame(coordinator)
        }

        private static func nextFrame(
            _ coordinator: ProcessingCoordinator, timeout: Duration = .seconds(5)
        ) async -> CIImage? {
            await withTaskGroup(of: CIImage?.self) { group in
                group.addTask {
                    for await image in coordinator.renderStream { return image }
                    return nil
                }
                group.addTask {
                    try? await Task.sleep(for: timeout)
                    return nil
                }
                let first = await group.next() ?? nil
                group.cancelAll()
                return first
            }
        }

        /// A 24×18 diagonal gradient — enough spatial + tonal content for
        /// exposure / contrast / vignette edits to move pixels.
        static func makeGradient() -> CIImage {
            let extent = CGRect(x: 0, y: 0, width: 24, height: 18)
            let fallback = CIImage(color: CIColor(red: 0.4, green: 0.5, blue: 0.6)).cropped(to: extent)
            guard let gradient = CIFilter(name: "CILinearGradient") else { return fallback }
            gradient.setValue(CIVector(x: 0, y: 0), forKey: "inputPoint0")
            gradient.setValue(CIVector(x: 24, y: 18), forKey: "inputPoint1")
            gradient.setValue(CIColor(red: 0.1, green: 0.2, blue: 0.6), forKey: "inputColor0")
            gradient.setValue(CIColor(red: 0.9, green: 0.7, blue: 0.3), forKey: "inputColor1")
            return gradient.outputImage?.cropped(to: extent) ?? fallback
        }

        static func makePayload() -> ImageDocument.LoadPayload {
            let ci = makeGradient()
            return ImageDocument.LoadPayload(
                originalImage: ci,
                previewImage: ci,
                isProRAW: false,
                metadata: ImageMetadata(),
                pixelWidth: 24,
                pixelHeight: 18,
                colorSpace: nil,
                sourceProperties: nil,
                sourceMetadata: nil,
                rawData: nil,
                persistentID: "test:layer-edit-repaint",
                assetData: nil,
                supportsLensCorrection: false,
                supportsMoireReduction: false,
                supportsRawContrast: false,
                supportsHighlightRecovery: false,
                rawNeutralTemperature: nil,
                rawNeutralTint: nil
            )
        }

        static func readbackFloats(_ image: CIImage) -> [Float] {
            let extent = image.extent
            let width = Int(extent.width)
            let height = Int(extent.height)
            guard width > 0, height > 0 else { return [] }
            let rowBytes = width * 4 * MemoryLayout<Float>.stride
            var floats = [Float](repeating: 0, count: width * height * 4)
            let ciContext = CIContext(options: [.workingColorSpace: MetalContext.workingColorSpace])
            floats.withUnsafeMutableBytes { raw in
                ciContext.render(
                    image, toBitmap: raw.baseAddress!, rowBytes: rowBytes, bounds: extent,
                    format: .RGBAf, colorSpace: MetalContext.workingColorSpace)
            }
            return floats
        }

        static func bitwiseEqual(_ a: [Float], _ b: [Float]) -> Bool {
            guard a.count == b.count else { return false }
            return a.withUnsafeBytes { pa in b.withUnsafeBytes { pb in pa.elementsEqual(pb) } }
        }

        /// Raw pixel bytes of a rendered CGImage, for an end-to-end pixel diff.
        static func cgImageBytes(_ image: CGImage) -> Data? {
            image.dataProvider?.data as Data?
        }
    }
}
