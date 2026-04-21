import SwiftUI

/// Draws an `AdjustmentSection` given its semantic `Configuration`.
///
/// Governs the container chrome (row spacing, alignment, optional
/// card / separator treatment) shared across every adjustment
/// section. Individual row chrome lives in `ValueSliderStyle` and the
/// caller's own child views.
@MainActor @preconcurrency
protocol AdjustmentSectionStyle: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = AdjustmentSectionStyleConfiguration

    @ViewBuilder @MainActor @preconcurrency
    func makeBody(configuration: Configuration) -> Body
}
