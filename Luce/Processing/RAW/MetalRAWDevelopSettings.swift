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

    nonisolated static let identity = MetalRAWDevelopSettings()
}
