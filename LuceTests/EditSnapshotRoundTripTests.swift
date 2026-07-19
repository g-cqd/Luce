import Foundation
import Testing

@testable import Luce

/// Drift guard for `EditSnapshot`'s giant positional paths.
///
/// The memberwise `init`, `masked()`, `EditSnapshot(from:)`, and the
/// hand-written `Codable` decoder each list every parameter by hand. A
/// field added to one but forgotten in another is a silent value-drift
/// bug with no compiler help. This suite round-trips a snapshot whose
/// every field carries a distinctive, non-default value and asserts it
/// survives — so a forgotten field surfaces as its default (`≠` the
/// distinctive value) and fails the test.
///
/// Covered here: the memberwise `init`, `masked()` (both its fast path
/// and its ~200-line explicit constructor), the keyed decoder, and the
/// `PhotoEdit.apply(to:)` / `PhotoEdit.rebased(from:to:)` positional
/// paths — both must copy every user-editable field (source metadata and
/// the app-wide `hslImplementation` excepted), or a preset / clipboard /
/// undo silently drops effects.
/// `EditSnapshot(from: EditParameters)` is exercised by `EditSnapshotTests`.
@Suite("EditSnapshot round-trip drift guard")
struct EditSnapshotRoundTripTests {
    @Test func everyFieldSurvivesInitCodableAndMaskedRoundTrips() throws {
        let original = Self.distinctive()

        // init → encode → decode. Guards the memberwise init and the
        // hand-written keyed decoder: a dropped field decodes to its
        // default, which differs from the distinctive value set here.
        let decoded = try JSONDecoder().decode(
            EditSnapshot.self, from: JSONEncoder().encode(original))
        #expect(decoded == original)

        // masked() fast path: with `enabledMask == .all` nothing is
        // bypassed, so it must return an equal snapshot.
        #expect(original.masked() == original)

        // masked() explicit path (mask ≠ .all forces the positional
        // constructor): clearing the exposure bit collapses exposure to
        // its neutral (0); every other field must pass through unchanged.
        // A field dropped from that constructor surfaces as its default.
        let clearedExposure = Self.distinctive(
            enabledMask: EditSnapshot.ParameterMask.all.subtracting(.exposure))
        #expect(clearedExposure.masked() == Self.distinctive(exposure: 0))
    }

    /// `PhotoEdit.apply(to:)` must copy *every* user-editable field into
    /// `EditParameters` — dropping one is the "silent effect drop" bug on
    /// preset / clipboard / undo. Round-trip a fully non-default snapshot
    /// through `apply` and back; any forgotten field resurfaces as its
    /// default and fails the compare.
    ///
    /// `apply` deliberately does not copy source metadata
    /// (`sourceTemperature` / `sourceHasHDRData` belong to the *target*
    /// photo) nor the app-wide `hslImplementation` (not an `EditParameters`
    /// field), so `expected` pins those to the fresh-parameters values that
    /// `EditSnapshot(from:)` reports back.
    @MainActor
    @Test func applyToParametersRestoresEveryUserEditableField() {
        let curve = ToneCurveData(
            composite: ToneCurveChannel(outputs: [0, 0.3, 0.55, 0.8, 1]),
            red: ToneCurveChannel(outputs: [0.05, 0.25, 0.5, 0.75, 0.95]),
            green: .identity,
            blue: .identity
        )
        var hsl = HSLAdjustments.identity
        hsl[.red] = HSLAdjustment(hue: 0.5, saturation: -0.3, luminance: 0.2)
        hsl[.blue] = HSLAdjustment(hue: -0.4, saturation: 0.6, luminance: -0.1)

        let original = Self.distinctive(toneCurve: curve, hslAdjustments: hsl)
        let parameters = EditParameters()
        PhotoEdit(snapshot: original).apply(to: parameters)
        let roundTrip = EditSnapshot(from: parameters)

        let expected = Self.distinctive(
            sourceTemperature: 6500,
            sourceHasHDRData: false,
            toneCurve: curve,
            hslAdjustments: hsl,
            hslImplementation: .colorCube
        )
        #expect(roundTrip == expected)
    }

    /// `PhotoEdit.rebased(from:to:)` (diff-mode preset apply) must preserve
    /// every field. Rebasing a snapshot against *its own* baseline on both
    /// sides is exactly the identity transform: `to + (cur - from)` with
    /// `from == to == cur` is `cur + 0 == cur` bit-for-bit (no Float drift,
    /// unlike rebasing against a different baseline). So a field dropped from
    /// the ~180-argument constructor call resurfaces as its default and fails
    /// the exact compare — which is what this guards.
    @Test func rebasedAcrossIdenticalBaselinesIsIdentity() {
        var hsl = HSLAdjustments.identity
        hsl[.green] = HSLAdjustment(hue: 0.2, saturation: -0.5, luminance: 0.3)
        let original = Self.distinctive(
            toneCurve: ToneCurveData(
                composite: ToneCurveChannel(outputs: [0.1, 0.3, 0.5, 0.7, 0.9]),
                red: .identity, green: .identity, blue: .identity),
            hslAdjustments: hsl
        )

        let rebased = PhotoEdit(snapshot: original)
            .rebased(from: original, to: original)
            .snapshot

        #expect(rebased == original)
    }

    /// Every field a distinctive, non-default, in-range value.
    /// `toneCurve` / `hslAdjustments` stay identity — their codecs have
    /// dedicated suites (`EditSnapshotCurveCodecTests`, `HSLAdjustmentsTests`).
    /// Parameterized on `exposure` / `enabledMask` so the masked-path check
    /// can vary just those two.
    private static func distinctive(
        exposure: Float = -3.5,
        sourceTemperature: Float = 5200,
        sourceHasHDRData: Bool = true,
        toneCurve: ToneCurveData = .identity,
        hslAdjustments: HSLAdjustments = .identity,
        hslImplementation: HSLImplementation = .metalKernel,
        enabledMask: EditSnapshot.ParameterMask = .all
    ) -> EditSnapshot {
        EditSnapshot(
            sourceTemperature: sourceTemperature,
            sourceHasHDRData: sourceHasHDRData,
            rawExposure: 1.25,
            rawTemperatureEnabled: true,
            rawTemperature: 4800,
            rawTint: 42,
            rawNoiseReduction: 0.2,
            rawColorNoiseReduction: 0.7,
            rawSharpness: 0.8,
            rawDetail: 0.4,
            rawLocalToneMap: 0.9,
            rawBoostAmount: 0.6,
            rawBoostShadowAmount: 0.4,
            rawShadowBias: 0.3,
            rawContrast: 0.2,
            rawEDRAmount: 1.1,
            rawMoireReduction: 0.35,
            rawLensCorrectionEnabled: false,
            rawGamutMappingEnabled: false,
            rawHighlightRecoveryEnabled: true,
            proRAWEnabled: false,
            exposure: exposure,
            brightness: 0.22,
            highlights: -0.33,
            shadows: 0.44,
            temperature: 7100,
            tint: -55,
            whites: 0.15,
            blacks: -0.25,
            contrast: 0.66,
            saturation: -0.4,
            vibrance: 0.5,
            halationEnabled: true,
            halation: 0.85,
            clarity: -0.6,
            texture: 0.7,
            hdrEnabled: true,
            hdrIntensity: 0.15,
            blackAndWhiteEnabled: true,
            vignetteIntensity: 0.5,
            vignetteMidpoint: 0.3,
            vignetteRoundness: -0.5,
            vignetteFeather: 0.9,
            vignetteHighlightPriority: 0.6,
            grainNoiseMode: .gaussian,
            grainIntensity: 1.5,
            grainSize: 0.7,
            grainRoughness: 0.65,
            grainColorAmount: 0.55,
            grainLuminanceBias: 0.85,
            chromaticAberrationIntensity: 0.4,
            chromaticAberrationRedShift: -0.3,
            chromaticAberrationBlueShift: 0.35,
            anamorphicEnabled: true,
            anamorphic: 0.6,
            anamorphicStreakRatio: 0.4,
            anamorphicTint: SIMD3<Float>(0.11, 0.22, 0.33),
            lightLeaksEnabled: true,
            lightLeaksIntensity: 0.7,
            lightLeaksEdge: .bottom,
            lightLeaksColor: SIMD3<Float>(0.2, 0.5, 0.9),
            lightLeaksFalloff: 0.2,
            lightLeaksNoiseScale: 2.5,
            lightLeaksSeed: 4321,
            petzvalSwirlEnabled: true,
            petzvalSwirl: 0.5,
            petzvalSwirlStrength: 0.9,
            petzvalFocusRadius: 0.7,
            petzvalBokehSize: 48,
            dustHairScratchesEnabled: true,
            dustHairScratches: 0.5,
            dustDensity: 0.8,
            hairCount: 0.6,
            scratchCount: 0.4,
            artifactPolarity: 0.5,
            dustHairScratchesSeed: 8765,
            crossProcessEnabled: true,
            crossProcess: 0.6,
            crossProcessShadowBias: SIMD3<Float>(0.11, 0.22, 0.33),
            crossProcessHighlightBias: SIMD3<Float>(0.33, 0.22, 0.11),
            crossProcessSaturationBoost: 2.0,
            crossProcessContrastBoost: 2.2,
            shoulderRolloffEnabled: true,
            shoulderRolloff: 0.5,
            shoulderKneePoint: 0.3,
            shoulderStrength: 0.9,
            shoulderWarmth: 0.7,
            veilingGlareEnabled: true,
            veilingGlare: 0.5,
            veilingGlareBlurRatio: 0.15,
            veilingGlareTint: SIMD3<Float>(0.5, 0.6, 0.7),
            veilingGlareContrastReduction: 0.2,
            quickBokehEnabled: true,
            quickBokeh: 0.6,
            quickBokehAperture: 0.8,
            quickBokehFocusPoint: SIMD2<Float>(0.2, 0.8),
            quickBokehUseDepth: false,
            apertureEnabled: true,
            aperture: 0.7,
            apertureValue: 0.2,
            apertureFocusDisparity: 0.8,
            apertureTransitionRange: 0.4,
            apertureShape: .swirly,
            apertureHighlightBoost: 4.0,
            apertureSwirlAmount: 0.9,
            apertureUseDepth: false,
            subjectIsolationEnabled: true,
            subjectIsolation: 0.6,
            subjectIsolationSubjectSat: 0.5,
            subjectIsolationBackgroundSat: 0.3,
            subjectIsolationSubjectExp: 1.5,
            subjectIsolationBackgroundExp: -1.5,
            subjectIsolationSubjectHue: 0.4,
            subjectIsolationBackgroundHue: -0.4,
            subjectIsolationFeather: 0.6,
            subjectIsolationInvert: 1,
            subjectIsolationUseDepth: false,
            depthAtmosphereEnabled: true,
            depthAtmosphere: 0.6,
            depthAtmosphereDensity: 5.0,
            depthAtmosphereHazeColor: SIMD3<Float>(0.3, 0.4, 0.5),
            depthAtmosphereNearDisparity: 0.4,
            depthAtmosphereFarDisparity: 0.5,
            depthAtmosphereUseDepth: false,
            tiltShiftEnabled: true,
            tiltShift: 0.6,
            tiltShiftFocusBandY: 0.3,
            tiltShiftBandWidth: 0.5,
            tiltShiftTransitionWidth: 0.4,
            tiltShiftTiltAngle: 45,
            tiltShiftMaxBlurRadius: 48,
            tiltShiftUseDepth: true,
            tiltShiftDepthBlendStrength: 0.2,
            tiltShiftFocusDisparity: 0.8,
            tiltShiftDepthTransitionRange: 0.4,
            halationUseDepth: true,
            halationDepthGateMin: 0.2,
            halationDepthGateMax: 0.7,
            halationDepthFeather: 0.5,
            grainUseDepth: true,
            grainFocusDisparity: 0.3,
            grainFocusGrainScale: 2.0,
            grainDefocusGrainScale: 2.5,
            chromaticAberrationUseDepth: true,
            chromaticAberrationFocusDisparity: 0.3,
            chromaticAberrationOutOfFocusBoost: 4.0,
            sabattierEnabled: true,
            sabattier: 0.6,
            sabattierReverseThreshold: 0.3,
            sabattierReverseStrength: 0.4,
            sabattierEdgeThreshold: 0.3,
            sabattierEdgeBoost: 0.9,
            reticulationEnabled: true,
            reticulation: 0.6,
            reticulationCellSize: 0.08,
            reticulationEdgeWidth: 0.3,
            reticulationBumpStrength: 0.5,
            reticulationDarkAmount: 0.8,
            reticulationSeed: 2109,
            newtonRingsEnabled: true,
            newtonRings: 0.6,
            newtonRingsCenterX: 0.3,
            newtonRingsCenterY: 0.7,
            newtonRingsSpacing: 0.2,
            newtonRingsStrength: 0.9,
            newtonRingsFlatRegionSensitivity: 0.3,
            irAerochromeEnabled: true,
            irAerochrome: 0.6,
            irAerochromeFoliageStrength: 0.5,
            irAerochromeSkyStrength: 0.3,
            irAerochromeSkinStrength: 0.9,
            irAerochromeFoliageDetectThreshold: 0.7,
            polaroidBorderEnabled: true,
            polaroidBorderAgedness: 0.7,
            sprocketHoleEnabled: true,
            sprocketHoleIntensity: 0.2,
            toneCurve: toneCurve,
            hslAdjustments: hslAdjustments,
            hslImplementation: hslImplementation,
            enabledMask: enabledMask
        )
    }
}
