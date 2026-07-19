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

    nonisolated static let identity = MetalRAWDevelopSettings()
}
