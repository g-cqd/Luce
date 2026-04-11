import Metal

/// Applies exposure, contrast, brightness, highlights, shadows, whites, and blacks.
///
/// Always active — identity pass when all values are at defaults.
/// Single kernel dispatch with `AdjustmentParams`.
nonisolated struct AdjustmentsEffect: SinglePassEffect {
    let name = "Adjustments"
    let kernelName = "adjustments_kernel"

    func isActive(for snapshot: EditSnapshot) -> Bool {
        true // Always run — the kernel handles identity internally
    }

    func makeParameters(for snapshot: EditSnapshot) -> AdjustmentParams {
        AdjustmentParams(
            exposure: snapshot.exposure,
            brightness: snapshot.brightness,
            highlights: snapshot.highlights,
            shadows: snapshot.shadows,
            whites: snapshot.whites,
            blacks: snapshot.blacks,
            contrast: snapshot.contrast,
            saturation: snapshot.saturation,
            vibrance: snapshot.vibrance
        )
    }
}
