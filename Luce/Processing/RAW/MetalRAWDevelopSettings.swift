/// RAW-stage controls shared by the preview and full-resolution render paths.
nonisolated struct MetalRAWDevelopSettings: Equatable, Sendable {
    var exposureEV: Float = 0

    /// Target white-balance temperature in Kelvin. `nil` = as-shot (no WB recompute).
    var targetTemperatureK: Float? = nil

    /// Target green–magenta tint in UI units. `nil` = as-shot.
    var tint: Float? = nil

    nonisolated static let identity = MetalRAWDevelopSettings()
}
