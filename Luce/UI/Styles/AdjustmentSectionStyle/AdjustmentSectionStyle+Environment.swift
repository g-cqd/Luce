import SwiftUI

extension EnvironmentValues {
    @Entry var adjustmentSectionStyle: AnyAdjustmentSectionStyle =
        AnyAdjustmentSectionStyle(DefaultAdjustmentSectionStyle())
}

extension View {
    /// Apply an `AdjustmentSectionStyle` to every `AdjustmentSection` in this subtree.
    func adjustmentSectionStyle(_ style: some AdjustmentSectionStyle) -> some View {
        environment(\.adjustmentSectionStyle, AnyAdjustmentSectionStyle(style))
    }
}

extension AdjustmentSectionStyle where Self == DefaultAdjustmentSectionStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultAdjustmentSectionStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Concrete generic host so SwiftUI's graph installer can reflect
/// through `S` and install the style's `@Environment` / `@State`
/// wrappers — `any AdjustmentSectionStyle` alone would hide them.
private struct _AdjustmentSectionStyleHost<S: AdjustmentSectionStyle>: View {
    let style: S
    let configuration: AdjustmentSectionStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `AdjustmentSectionStyle` that preserves DynamicProperty
/// installation for the underlying style. Constructed automatically by
/// the environment plumbing; not intended for direct use at call sites.
struct AnyAdjustmentSectionStyle: AdjustmentSectionStyle {
    private let _body: @MainActor (AdjustmentSectionStyleConfiguration) -> AnyView

    init<S: AdjustmentSectionStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_AdjustmentSectionStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
