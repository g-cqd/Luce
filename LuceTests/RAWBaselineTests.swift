import CoreImage
import Testing

@testable import Luce

@Suite("RAW Baseline Tests")
struct RAWBaselineTests {
    @MainActor
    @Test func loadPayloadSeedsRAWNeutralsIntoParameters() {
        let document = ImageDocument(
            payload: makePayload(neutralTemperature: 5500, neutralTint: 12))

        // Document caches the decoder neutrals …
        #expect(document.rawNeutralTemperature == 5500)
        #expect(document.rawNeutralTint == 12)

        // … and pre-seeds the user-facing controls so that flipping
        // the toggle on later doesn't shift the image.
        #expect(document.parameters.rawTemperature == 5500)
        #expect(document.parameters.rawTint == 12)

        // Baseline snapshot encodes those seeds (so reset preserves them).
        #expect(document.baselineSnapshot.rawTemperature == 5500)
        #expect(document.baselineSnapshot.rawTint == 12)
    }

    @MainActor
    @Test func togglingCustomWBOnYieldsNeutralRAWDevelopSettings() {
        let viewModel = EditorPresenter()
        viewModel.document = ImageDocument(
            payload: makePayload(neutralTemperature: 5500, neutralTint: 12))

        // Toggle off (the default): build settings has temp/tint nil — the
        // decoder uses its own neutrals.
        viewModel.document.parameters.rawTemperatureEnabled = false
        let off = viewModel.session.buildRAWSettings()
        #expect(off.temperature == nil)
        #expect(off.tint == nil)

        // Flip on. The values sent to CIRAWFilter MUST equal the decoder's
        // own neutrals — that's what makes the toggle visually neutral.
        viewModel.adjustments.updateRAWTemperatureEnabled(true)
        let on = viewModel.session.buildRAWSettings()
        #expect(on.temperature == 5500)
        #expect(on.tint == 12)

        // All other fields must be unchanged — the only delta on toggling is
        // the explicit WB pair.
        #expect(on.exposure == off.exposure)
        #expect(on.boostAmount == off.boostAmount)
        #expect(on.noiseReduction == off.noiseReduction)
        #expect(on.sharpness == off.sharpness)
    }

    @MainActor
    @Test func proRAWProcessingOffStripsBoostAndGamutSoNativeRendersNeutral() {
        let viewModel = EditorPresenter()
        viewModel.document = ImageDocument(
            payload: makePayload(neutralTemperature: 5500, neutralTint: 12))

        // ProRAW on (the default): Apple's ProRAW look — boost + gamut mapping — is intact.
        let on = viewModel.session.buildRAWSettings()
        #expect(on.boostAmount > 0)
        #expect(on.gamutMappingEnabled)

        // ProRAW off: boost is zeroed and gamut mapping disabled, so the Luce RAW engine
        // renders a neutral develop natively instead of bailing to the compatibility decoder
        // (the toggle now works *with* the native engine, both directions).
        viewModel.document.parameters.proRAWEnabled = false
        let off = viewModel.session.buildRAWSettings()
        #expect(off.boostAmount == 0)
        #expect(!off.gamutMappingEnabled)
    }

    @MainActor
    @Test func togglingCustomWBFallsBackToSourceTemperatureIfNeutralMissing() {
        // When the decoder doesn't expose a neutral (rare), the toggle should
        // seed from the inferred sourceTemperature so behaviour degrades
        // sensibly rather than slamming to 6500K.
        let viewModel = EditorPresenter()
        var metadata = ImageMetadata()
        metadata.whiteBalanceKelvin = 5100
        let payload = makePayload(neutralTemperature: nil, neutralTint: nil, metadata: metadata)
        viewModel.document = ImageDocument(payload: payload)

        viewModel.adjustments.updateRAWTemperatureEnabled(true)

        #expect(viewModel.document.parameters.rawTemperature == 5100)
        #expect(viewModel.document.parameters.rawTint == 0)
    }

    // MARK: - Helpers

    private func makePayload(
        neutralTemperature: Float?,
        neutralTint: Float?,
        metadata: ImageMetadata = ImageMetadata()
    ) -> ImageDocument.LoadPayload {
        let ci = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5))
            .cropped(to: CGRect(x: 0, y: 0, width: 4, height: 4))

        // hasRAWData requires non-nil rawData; bytes never get re-decoded
        // synchronously in these tests, so a token Data is fine.
        return ImageDocument.LoadPayload(
            originalImage: ci,
            previewImage: ci,
            isProRAW: false,
            metadata: metadata,
            pixelWidth: 4,
            pixelHeight: 4,
            colorSpace: nil,
            sourceProperties: nil,
            sourceMetadata: nil,
            rawData: Data([0x00]),
            persistentID: "test:raw-baseline",
            assetData: nil,
            supportsLensCorrection: false,
            supportsMoireReduction: false,
            supportsRawContrast: false,
            supportsHighlightRecovery: false,
            rawNeutralTemperature: neutralTemperature,
            rawNeutralTint: neutralTint
        )
    }
}
