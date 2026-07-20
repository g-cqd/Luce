/// RAW-stage controls shared by the preview and full-resolution render paths.
nonisolated struct MetalRAWDevelopSettings: Equatable, Sendable {
    var exposureEV: Float = 0

    /// Semantic ProRAW tone-curve strength, mirroring `CIRAWFilter.boostAmount`:
    /// `1` applies the full DNG ProfileToneCurve (identical to the pre-boost render),
    /// `0` bypasses it for linear scene RIMM, and interior values blend between them.
    /// The default tracks `RAWDevelopSettings.boostAmount` so the identity anchor
    /// cannot drift if the model baseline changes.
    var boostAmount: Float = RAWDevelopSettings().boostAmount

    /// Shadow-only gain lifted from Apple's extracted `_raw_boost_lut` kernel: a
    /// per-channel `mix(boostShadowAmount, 1, smoothstep(0, 0.1, colorIn))` applied to
    /// the tone-curve output, so it lifts (>1) or crushes (<1) the shadow leg while
    /// leaving anything above the knee untouched. `1` is the identity anchor — the
    /// shader's `!= 1` guard skips the block, keeping the default render byte-identical.
    /// The default tracks `RAWDevelopSettings.boostShadowAmount` so that anchor cannot
    /// drift if the model baseline changes.
    var boostShadowAmount: Float = RAWDevelopSettings().boostShadowAmount

    /// Target white-balance temperature in Kelvin. `nil` = as-shot (no WB recompute).
    var targetTemperatureK: Float? = nil

    /// Target green–magenta tint in UI units. `nil` = as-shot.
    var tint: Float? = nil

    /// Multi-scale local-contrast strength (0…1). This drives Luce's own
    /// operator built on the reversed structure of Apple's `_raw_v9lnr_contrast`
    /// kernel: it amplifies luminance detail bands `(Y0-Y1)`, `(Y1-Y2)`,
    /// `(Y2-Y4)` from a 3-scale blur pyramid, ratio-preservingly (chroma is
    /// untouched). `contrastBaseline` (0) is the identity anchor: the per-scale
    /// gains k1=k2=k4=0, so `MetalRAWEngine` skips the entire local-contrast
    /// multi-pass at the CPU level and the render is byte-identical to the plain
    /// develop. Tracks `RAWDevelopSettings.rawContrast` (nil → baseline).
    var contrastAmount: Float = MetalRAWDevelopSettings.contrastBaseline

    /// The identity value of `contrastAmount`. When `contrastAmount` equals this,
    /// the engine performs zero extra work and the output is byte-exact.
    nonisolated static let contrastBaseline: Float = 0

    /// Local-tone-map strength (0…1). This drives Luce's own operator built on the
    /// reversed structure of Apple's RAW `_raw_localHighlightAndShadow` /
    /// `_raw_processControl` kernels (`CIRAWFilter.localToneMapAmount`): a
    /// large-radius blurred working-RGB luminance (the local *surround*) modulates a
    /// per-pixel luminance gain that lifts shadow regions (dark surround) and
    /// compresses highlight regions (bright surround), applied ratio-preservingly so
    /// chroma is untouched. `localToneMapBaseline` (0) is the identity anchor: the
    /// per-pixel gain is 1 everywhere, so `MetalRAWEngine` skips the entire
    /// local-tone-map multi-pass at the CPU level and the render is byte-identical to
    /// the plain develop. Tracks `RAWDevelopSettings.localToneMap` (nil → baseline).
    var localToneMapAmount: Float = MetalRAWDevelopSettings.localToneMapBaseline

    /// The identity value of `localToneMapAmount`. When `localToneMapAmount` equals
    /// this, the engine performs zero extra work and the output is byte-exact.
    nonisolated static let localToneMapBaseline: Float = 0

    /// Sharpness strength (0…1). This drives Luce's own operator built on Apple's
    /// extracted `_raw_v9lnr_rawSharpen` kernel: a single-scale luminance-ratio
    /// unsharp at a small (acutance) radius, `rgb *= mix(1, Y0/max(Yb,1e-4),
    /// sharpenAmount)`, applied ratio-preservingly (chroma is untouched). It is
    /// directional — it overshoots the bright side and undershoots the dark side
    /// of an edge (acutance rises) and is exactly the identity in flat regions
    /// (`Y0 == Yb`). `sharpenBaseline` (0) is the identity anchor: with both this
    /// and `detailAmount` at baseline, `MetalRAWEngine` skips the entire sharpen
    /// multi-pass at the CPU level and the render is byte-identical to the plain
    /// develop. The router maps `RAWDevelopSettings.sharpness` (default 0.5, the
    /// anchor) so the as-shot recipe stays byte-identical.
    var sharpenAmount: Float = MetalRAWDevelopSettings.sharpenBaseline

    /// The identity value of `sharpenAmount`. When both `sharpenAmount` and
    /// `detailAmount` equal their baselines, the engine performs zero extra work
    /// and the output is byte-exact.
    nonisolated static let sharpenBaseline: Float = 0

    /// Detail strength (0…1) — the finer, higher-frequency companion of
    /// `sharpenAmount`. It applies a SECOND `_raw_v9lnr_rawSharpen` band at an even
    /// smaller radius than the sharpen band, composited multiplicatively in the
    /// same ratio-preserving pass. Apple ships no distinct `detail` kernel (its
    /// `detailAmount` feeds the same NR/sharpen machinery at a higher frequency),
    /// so the finer radius is Luce's own choice, documented in `MetalRAWEngine`.
    /// `detailBaseline` (0) is the identity anchor (see `sharpenAmount`). The
    /// router maps `RAWDevelopSettings.detail` (default 0, the anchor) so the
    /// as-shot recipe stays byte-identical.
    var detailAmount: Float = MetalRAWDevelopSettings.detailBaseline

    /// The identity value of `detailAmount`. When both `detailAmount` and
    /// `sharpenAmount` equal their baselines, the engine performs zero extra work
    /// and the output is byte-exact.
    nonisolated static let detailBaseline: Float = 0

    /// Whether the DNG's built-in lens-vignette correction (FixVignetteRadial,
    /// opcode 3) is applied. The camera ships this as part of a correct render, so the
    /// default is `true` and the pass runs whenever the image actually carries the
    /// opcode; the router maps `RAWDevelopSettings.lensCorrectionEnabled == false` to
    /// `false` (the uncorrected sensor geometry). Files without the opcode never encode
    /// the pass, so this flag cannot perturb the default render of an un-vignetted file.
    var lensVignetteEnabled: Bool = true

    /// Whether the final hue-preserving gamut-map pass runs. It ports Apple's extracted
    /// `_raw_gm_huePreserveGamutMap` CoreImage kernel: out-of-[0,1] working-RGB colors are
    /// compressed along the line toward an achromatic pivot, landing on the Display-P3
    /// boundary with their HSV hue angle preserved (a soft desaturation, not a per-channel
    /// hard clip). `false` is the identity anchor: the engine skips the pass so the render
    /// is byte-identical, and iPhone ProRAW keeps its native scene-linear (wide) output.
    /// When `true` the pass still early-returns for every already-in-gamut pixel, so only
    /// genuinely out-of-gamut colors move. The router maps `RAWDevelopSettings`'
    /// `gamutMappingEnabled` straight through (its default, `true`, enables the pass —
    /// matching `CIRAWFilter.isGamutMappingEnabled`; disabling it now renders natively too
    /// instead of forcing the compatibility decoder).
    var gamutMappingEnabled: Bool = false

    /// Whether the native highlight-recovery pass runs. It ports Apple's extracted
    /// `_raw_RecoverHighlightsV2` CoreImage kernel: on the demosaiced linear camera RGB
    /// (pre-tone-curve, where the sensor white level is 1.0), a channel that clipped at
    /// white is reconstructed from the unclipped channels in a white-balance-neutral space,
    /// so a blown highlight resolves to a bright neutral instead of a magenta/cyan cast. The
    /// kernel is a bit-for-bit identity for every pixel below 80% of the white level, so only
    /// near-clip highlights move. `false` is the identity anchor: the develop kernel gates the
    /// pass off so the render is byte-identical, and iPhone ProRAW keeps rendering natively.
    /// The router maps `RAWDevelopSettings.highlightRecoveryEnabled == true` to `true`; the
    /// as-shot default (`nil`) and an explicit `false` both leave the pass off (and now render
    /// natively rather than forcing the compatibility decoder).
    var highlightRecoveryEnabled: Bool = false

    /// Black-point bias at the RAW stage, mirroring `CIRAWFilter.shadowBias` (-1…1). The
    /// develop kernel relocates the DNG black-level/range move post-demosaic (so the
    /// Malvar-He-Cutler stencils stay linear) as an affine remap of the linear camera RGB
    /// pivoting at the sensor white (1.0): `out = (c - k) / (1 - k)`, with the black point
    /// `k = -clamp(shadowBias,-1,1) * shadowBiasBlackPointScale`. Positive lifts the shadow
    /// floor (a near-black value brightens while white is fixed exactly); negative crushes it.
    /// `shadowBiasBaseline` (0) is the identity anchor: `k == 0` makes the remap `(c - 0)/1`,
    /// and the develop kernel additionally gates the whole block behind `shadowBias != 0`, so
    /// the default render is byte-identical. The router clamps `RAWDevelopSettings.shadowBias`
    /// into -1…1. The black-point scale is Luce's own (Apple's exact coefficient was not
    /// extracted).
    var shadowBias: Float = MetalRAWDevelopSettings.shadowBiasBaseline

    /// The identity value of `shadowBias`. When `shadowBias` equals this, the engine performs
    /// zero extra work and the output is byte-exact.
    nonisolated static let shadowBiasBaseline: Float = 0

    /// The black-point offset (as a fraction of the normalized sensor range) applied at
    /// `|shadowBias| == 1`. Luce's own tuning, documented rather than extracted.
    nonisolated static let shadowBiasBlackPointScale: Float = 0.2

    /// Extended-dynamic-range highlight rolloff, mirroring
    /// `CIRAWFilter.extendedDynamicRangeAmount` (0…2, 0 = SDR). The develop kernel applies a
    /// ratio-preserving soft-knee compression to the working RGB: above `edrKnee` the
    /// Display-P3 luminance rolls off toward a bounded ceiling,
    /// `Yc = knee + x / (1 + amount * edrStrengthScale * x)`, pulling highlights back from the
    /// clip ceiling so they gain headroom while chroma is untouched. `edrBaseline` (0) is the
    /// identity anchor: the kernel gates the whole block behind `edrAmount != 0`, so the
    /// default render is byte-identical, and pixels below the knee are always left untouched.
    /// The router clamps `RAWDevelopSettings.edrAmount` into 0…2. The knee and strength are
    /// Luce's own documented constants (Apple's exact EDR shoulder was not extracted).
    var edrAmount: Float = MetalRAWDevelopSettings.edrBaseline

    /// The identity value of `edrAmount`. When `edrAmount` equals this, the engine performs
    /// zero extra work and the output is byte-exact.
    nonisolated static let edrBaseline: Float = 0

    /// The working-luminance knee above which EDR rolls highlights off. Below it every pixel
    /// is returned untouched, so shadows and midtones never move.
    nonisolated static let edrKnee: Float = 0.75

    /// The soft-knee rolloff strength per unit `edrAmount`.
    nonisolated static let edrStrengthScale: Float = 2.0

    /// Luminance noise-reduction strength (0…1). This drives Luce's own operator built
    /// on the reversed STRUCTURE of Apple's `_raw_nr_powerBlur` kernel: a HARD-RANGE
    /// BILATERAL on the P3 luminance Y (spatial Gaussian × a hard `|Yn − Yc|` range gate
    /// — Apple's `dot(v.rgb − c.rgb, w)` test), recombined ratio-preservingly so chroma
    /// is untouched. Flat regions collapse toward their mean (noise variance drops) while
    /// a step edge is preserved (its far side fails the range gate). `amount` maps to the
    /// range threshold + the blend (Luce's own documented mapping, computed in
    /// `MetalRAWEngine`). `luminanceNoiseReductionBaseline` (0) is the identity anchor:
    /// `MetalRAWEngine` skips the entire pass at the CPU level, so the default render is
    /// byte-identical. The router rebases `RAWDevelopSettings.noiseReduction` (default
    /// 0.5) around its default so the as-shot recipe lands on the anchor.
    var luminanceNoiseReductionAmount: Float = MetalRAWDevelopSettings.luminanceNoiseReductionBaseline

    /// The identity value of `luminanceNoiseReductionAmount`. When it equals this, the
    /// engine performs zero extra work and the output is byte-exact.
    nonisolated static let luminanceNoiseReductionBaseline: Float = 0

    /// Color noise-reduction strength (0…1). This drives Luce's own operator built on the
    /// same reversed `_raw_nr_powerBlur` structure, but the hard-range bilateral averages
    /// the OPPONENT CHROMA residual `c = rgb − Y` (which satisfies `dot(c, w) == 0`, so a
    /// weighted mean of it keeps the luminance Y EXACT) gated on chroma distance, then
    /// reconstructs `rgb = Y + c'`. Chroma speckle is smoothed while every luma edge /
    /// detail survives untouched. `amount` maps to the range threshold + the blend
    /// (Luce's own documented mapping). `colorNoiseReductionBaseline` (0) is the identity
    /// anchor: the pass is skipped at the CPU level, so the default render is
    /// byte-identical. The router rebases `RAWDevelopSettings.colorNoiseReduction`
    /// (default 0.5) around its default so the as-shot recipe lands on the anchor.
    var colorNoiseReductionAmount: Float = MetalRAWDevelopSettings.colorNoiseReductionBaseline

    /// The identity value of `colorNoiseReductionAmount`. When it equals this, the engine
    /// performs zero extra work and the output is byte-exact.
    nonisolated static let colorNoiseReductionBaseline: Float = 0

    /// Moiré-reduction strength (0…1). The NR assessment says moiré rides the same
    /// machinery as color NR (there is no standalone moiré kernel), so this drives Luce's
    /// own DOCUMENTED CHROMA APPROXIMATION — an intensified, HF-chroma-targeted opponent
    /// smoothing (NOT the full Gabor directional-coherence field, which is deferred as too
    /// large to ship safely here): it low-passes the chroma toward the local mean, but
    /// only where the local high-frequency chroma energy is high (a smoothstep gate on
    /// `|c − meanChroma|`), so smooth color and single chroma edges are left alone while
    /// the pixel-to-pixel chroma aliasing moiré rides is suppressed. Luma is preserved
    /// exactly, as in color NR. `amount` maps to the blend (Luce's own documented
    /// mapping). `moireReductionBaseline` (0) is the identity anchor: the pass is skipped
    /// at the CPU level, so the default render is byte-identical. The router clamps
    /// `RAWDevelopSettings.moireReduction` (default 0) straight through — its 0 default is
    /// already the anchor.
    var moireReductionAmount: Float = MetalRAWDevelopSettings.moireReductionBaseline

    /// The identity value of `moireReductionAmount`. When it equals this, the engine
    /// performs zero extra work and the output is byte-exact.
    nonisolated static let moireReductionBaseline: Float = 0

    nonisolated static let identity = MetalRAWDevelopSettings()
}
