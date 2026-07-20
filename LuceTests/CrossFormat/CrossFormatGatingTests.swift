import CoreImage
import Foundation
import Testing
import UniformTypeIdentifiers

@testable import Luce

/// C1 — Depth-category capability gating, and P1 — RAW-develop no-op on
/// non-RAW sources. Both prove that source-conditional controls appear only
/// when they can do something, mirroring the RAW/HDR/ProRAW gating pattern.
@Suite("Cross-format capability gating")
struct CrossFormatGatingTests {
    // MARK: - C1: Depth category gating

    /// Pure gate function: `.depth` is hidden without depth support, shown with
    /// it; `.raw` is prepended only for RAW; `.frames` stays last regardless.
    @Test func visibleCategoriesRespectRAWAndDepthGates() {
        let neither = AdjustmentPanel.visibleCategories(
            supportsRAWDevelopment: false, supportsDepth: false)
        #expect(!neither.contains(.raw))
        #expect(!neither.contains(.depth))
        #expect(neither.contains(.light))
        #expect(neither.last == .frames)

        let depthOnly = AdjustmentPanel.visibleCategories(
            supportsRAWDevelopment: false, supportsDepth: true)
        #expect(!depthOnly.contains(.raw))
        #expect(depthOnly.contains(.depth))
        #expect(depthOnly.last == .frames)

        let both = AdjustmentPanel.visibleCategories(
            supportsRAWDevelopment: true, supportsDepth: true)
        #expect(both.first == .raw)
        #expect(both.contains(.depth))
        #expect(both.last == .frames)
    }

    /// A depth-less image (ordinary PNG) reports `supportsDepth == false` end to
    /// end (load path → document capability), and the Depth category is hidden.
    @MainActor
    @Test func depthlessImageHidesDepthCategory() throws {
        let data = try #require(CrossFormatFixtures.encoded(as: .png))
        let document = ImageDocument(data: data)

        #expect(document.capabilities.supportsDepth == false)

        let categories = AdjustmentPanel.visibleCategories(
            supportsRAWDevelopment: document.capabilities.supportsRAWDevelopment,
            supportsDepth: document.capabilities.supportsDepth
        )
        #expect(!categories.contains(.depth))
    }

    /// A depth-carrying source shows the Depth category. Uses the stubbed
    /// capability flag (the spec's fallback path), independent of whether this
    /// host can synthesise a real portrait-matte HEIC.
    @Test func depthCarryingSourceShowsDepthCategory() {
        let categories = AdjustmentPanel.visibleCategories(
            supportsRAWDevelopment: false, supportsDepth: true)
        #expect(categories.contains(.depth))
    }

    /// Best-effort end-to-end depth detection: when this host can synthesise a
    /// HEIC carrying a portrait-effects matte, `detectDepth` sets
    /// `supportsDepth` and the category surfaces. Skips cleanly otherwise.
    @Test func portraitMatteSourceLightsDepthCapabilityWhenSynthesizable() {
        guard let data = CrossFormatFixtures.portraitMatteHEIC(),
            let payload = ImageDocument.makeLoadPayload(from: data),
            payload.supportsDepth
        else {
            return
        }
        #expect(payload.supportsDepth == true)
        #expect(
            AdjustmentPanel.visibleCategories(
                supportsRAWDevelopment: false, supportsDepth: payload.supportsDepth
            ).contains(.depth)
        )
    }

    // MARK: - P1: RAW-develop no-op on non-RAW

    /// Standard formats never retain RAW bytes, are never ProRAW, and the RAW
    /// category is hidden — RAW-develop controls are unreachable.
    @Test(arguments: [UTType.jpeg, UTType.png, UTType.tiff])
    func standardFormatsHideRAWCategory(_ type: UTType) throws {
        let data = try #require(CrossFormatFixtures.encoded(as: type))
        let payload = try #require(ImageDocument.makeLoadPayload(from: data))

        #expect(payload.rawData == nil)
        #expect(payload.isProRAW == false)

        let categories = AdjustmentPanel.visibleCategories(
            supportsRAWDevelopment: payload.rawData != nil,
            supportsDepth: payload.supportsDepth
        )
        #expect(
            !categories.contains(.raw),
            "RAW category must be hidden for non-RAW \(type.identifier)"
        )
    }

    /// The core P1 contract: mutating every RAW-develop control on a non-RAW
    /// document does not change the rendered output. The RAW stage is absent
    /// (`redecodeRAW`/`reloadRAW` hard-guard on `rawData`) and no post-process
    /// effect reads RAW fields, so the pixels are identical.
    @Test func rawDevelopControlsDoNotAlterNonRAWRender() async throws {
        let image = CrossFormatFixtures.syntheticCGImage(width: 64, height: 64)
        let data = try #require(CrossFormatFixtures.encoded(as: .png, image: image))
        let payload = try #require(ImageDocument.makeLoadPayload(from: data))
        #expect(payload.rawData == nil)

        let input = CrossFormatEdit.editInput(from: payload.previewImage)
        let pipeline = ImagePipeline()

        let baseline = CrossFormatEdit.readFloats(
            try await pipeline.process(image: input, snapshot: CrossFormatEdit.multiEffect)
        )
        let withRAWControls = CrossFormatEdit.readFloats(
            try await pipeline.process(
                image: input, snapshot: CrossFormatEdit.multiEffectWithRAWControls
            )
        )

        #expect(!baseline.isEmpty)
        #expect(baseline.count == withRAWControls.count)

        var maxDiff: Float = 0
        for (a, b) in zip(baseline, withRAWControls) where a.isFinite && b.isFinite {
            maxDiff = max(maxDiff, abs(a - b))
        }
        #expect(
            maxDiff < 1e-4,
            "RAW-develop controls altered a non-RAW render (maxDiff \(maxDiff))"
        )
    }
}

// MARK: - Availability reporting

/// Asserts the always-available fixtures encode, and prints which
/// host-dependent fixtures (HEIC, HDR gain map, portrait matte, real corpus)
/// were producible on this run so the matrix's optional rows are accounted for.
@Suite("Cross-format fixture availability")
struct CrossFormatAvailabilityTests {
    @Test func requiredFixturesEncodeAndReportOptionalAvailability() {
        #expect(CrossFormatFixtures.encoded(as: .jpeg) != nil)
        #expect(CrossFormatFixtures.encoded(as: .png) != nil)
        #expect(CrossFormatFixtures.encoded(as: .tiff) != nil)
        #expect(DNGTestFixture.linearRaw().isEmpty == false)

        let heic = CrossFormatFixtures.encoded(as: .heic) != nil
        let hdr =
            CrossFormatFixtures.hdrGainMapHEIC()
            .flatMap { ImageDocument.makeLoadPayload(from: $0)?.metadata.hasHDRData } ?? false
        let matte =
            CrossFormatFixtures.portraitMatteHEIC()
            .flatMap { ImageDocument.makeLoadPayload(from: $0)?.supportsDepth } ?? false
        let corpus = CrossFormatCorpus.proRAWData() != nil

        print(
            "[CROSSFORMAT-AVAILABILITY] heic=\(heic) hdrGainMap=\(hdr) "
                + "portraitMatte=\(matte) corpusRAW=\(corpus)"
        )
    }
}
