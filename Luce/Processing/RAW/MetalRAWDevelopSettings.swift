/// RAW-stage controls shared by the preview and full-resolution render paths.
nonisolated struct MetalRAWDevelopSettings: Equatable, Sendable {
    var exposureEV: Float = 0

    nonisolated static let identity = MetalRAWDevelopSettings()
}
