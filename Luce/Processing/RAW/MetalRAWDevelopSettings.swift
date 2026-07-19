/// RAW-stage controls shared by the preview and full-resolution render paths.
nonisolated struct MetalRAWDevelopSettings: Equatable, Sendable {
    var exposureEV: Float = 0

    /// Semantic ProRAW tone-curve strength, mirroring `CIRAWFilter.boostAmount`:
    /// `1` applies the full DNG ProfileToneCurve (identical to the pre-boost render),
    /// `0` bypasses it for linear scene RIMM, and interior values blend between them.
    /// The default tracks `RAWDevelopSettings.boostAmount` so the identity anchor
    /// cannot drift if the model baseline changes.
    var boostAmount: Float = RAWDevelopSettings().boostAmount

    /// Target white-balance temperature in Kelvin. `nil` = as-shot (no WB recompute).
    var targetTemperatureK: Float? = nil

    /// Target green–magenta tint in UI units. `nil` = as-shot.
    var tint: Float? = nil

    nonisolated static let identity = MetalRAWDevelopSettings()
}
