/// The two DNG sensor-sample layouts the native engine can develop.
nonisolated enum DNGPixelLayout: UInt32, Sendable {
    case colorFilterArray = 0
    case linearRaw = 1
}
