import Metal

// MARK: - Parameters

/// Mirrors `SubjectIsolationParams` in SubjectIsolation.metal byte-for-byte:
/// nine `Float` fields, natural 4-byte alignment, no padding → 36 bytes.
///
/// `invert` is a `Float` (not `Bool`) so the struct stays trivially
/// bitwise-copyable and the C side matches without padding tricks.
/// Treated as `≥ 0.5 == true` in the kernel.
struct SubjectIsolationParams: BitwiseCopyable, Sendable {
    /// `0...1` master wet/dry. Blends the graded output back toward the
    /// input — at 0 the effect is a no-op even when every per-region
    /// slider is set, so the UI can A/B without re-encoding the chain.
    var intensity: Float

    /// `-1...+1` additive saturation delta applied inside the matte
    /// (where `m == 1`). `0` is identity; `-1` desaturates the subject
    /// fully; `+1` boosts subject saturation toward 2× the input.
    var subjectSaturation: Float

    /// `-1...+1` additive saturation delta applied outside the matte
    /// (where `m == 0`). Default convention in `EditSnapshot` is `-0.5`
    /// so the "subject pop" preset reads naturally with a single
    /// intensity pull.
    var backgroundSaturation: Float

    /// `-2...+2` exposure delta in stops for the subject region. Applied
    /// as `rgb * 2^stops` in linear extended P3 — the working space is
    /// already linear so this is the physically correct operation.
    var subjectExposure: Float

    /// `-2...+2` exposure delta in stops for the background region.
    var backgroundExposure: Float

    /// `-180...+180` degree hue rotation for the subject, applied in HSV
    /// space. Hue rotations in HSL drift luminance for fully-saturated
    /// primaries; HSV is stable.
    var subjectHueShift: Float

    /// `-180...+180` degree hue rotation for the background.
    var backgroundHueShift: Float

    /// `0...0.5` half-width of a smoothstep edge band centred on the
    /// matte's `0.5` iso-line. `0` leaves Apple's PEM untouched (it is
    /// already anti-aliased); larger values soften hard person-
    /// segmentation fallbacks.
    var feather: Float

    /// `0` or `1`. When set, swaps subject and background classifications
    /// — useful for "blur the subject, keep the background sharp"
    /// crawls. `Float` (not `Bool`) so the struct stays
    /// trivially `BitwiseCopyable`.
    var invert: Float
}

// MARK: - Effect

/// Matte-driven channel modifier: applies saturation, exposure, and a
/// hue shift differently inside and outside the portrait-effects matte.
/// Canonical use case is "make the subject pop"; inverted, produces the
/// "stripped subject" look (mono subject on a coloured world).
///
/// Reads `EffectContext.depthData?.matte` — either a captured
/// portrait-effects matte or a Vision-synthesised fallback installed by
/// `EditorSession` when the app-wide AI depth fallback setting is on.
/// Both cases look identical to this effect; absent matte returns the
/// input unchanged.
///
/// Conforms to `SinglePassEffect` but overrides `apply()` to pull the
/// matte from `EffectContext.depthData` (the default implementation
/// can't route extra inputs).
nonisolated struct SubjectIsolationEffect: SinglePassEffect {
    let name = "Subject Isolation"
    let kernelName = "subject_isolation"

    typealias Parameters = SubjectIsolationParams

    func isActive(for snapshot: EditSnapshot) -> Bool {
        snapshot.subjectIsolationEnabled && snapshot.subjectIsolation > 0
    }

    func makeParameters(for snapshot: EditSnapshot) -> SubjectIsolationParams {
        SubjectIsolationParams(
            intensity: snapshot.subjectIsolation,
            subjectSaturation: snapshot.subjectIsolationSubjectSat,
            backgroundSaturation: snapshot.subjectIsolationBackgroundSat,
            subjectExposure: snapshot.subjectIsolationSubjectExp,
            backgroundExposure: snapshot.subjectIsolationBackgroundExp,
            subjectHueShift: snapshot.subjectIsolationSubjectHue,
            backgroundHueShift: snapshot.subjectIsolationBackgroundHue,
            feather: snapshot.subjectIsolationFeather,
            invert: snapshot.subjectIsolationInvert
        )
    }

    func apply(
        input: MTLTexture,
        snapshot: EditSnapshot,
        context: borrowing EffectContext
    ) throws -> MTLTexture {
        // `subjectIsolationUseDepth` is a kill-switch: when off, no-op
        // regardless of matte availability.
        guard snapshot.subjectIsolationUseDepth,
              let matte = context.depthData?.matte
        else {
            return input
        }

        let params = makeParameters(for: snapshot)
        let output = try context.makeTemp()
        try context.metal.dispatch(
            functionName: kernelName,
            inputs: [input, matte],
            output: output,
            params: params,
            commandBuffer: context.commandBuffer
        )
        return output
    }
}
