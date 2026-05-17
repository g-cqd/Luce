import SwiftUI

extension EnvironmentValues {
    @Entry var adjustmentSectionStyle: AnyAdjustmentSectionStyle =
        AnyAdjustmentSectionStyle(DefaultAdjustmentSectionStyle())
}

extension View {
    /// Apply an `AdjustmentSectionStyle` to every `AdjustmentSection`.
    ///
    /// in this subtree. Usage mirrors `.buttonStyle(.borderedProminent)`.
    func adjustmentSectionStyle(_ style: some AdjustmentSectionStyle) -> some View {
        environment(\.adjustmentSectionStyle, AnyAdjustmentSectionStyle(style))
    }
}

extension AdjustmentSectionStyle where Self == DefaultAdjustmentSectionStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultAdjustmentSectionStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Because `S` is concrete here (not
/// `any`), SwiftUI reflects through this view and installs every
/// `@Environment` / `@State` wrapper declared on the style.
private struct _AdjustmentSectionStyleHost<S: AdjustmentSectionStyle>: View {
    let style: S
    let configuration: AdjustmentSectionStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `AdjustmentSectionStyle` that preserves DynamicProperty installation.
///
/// for the underlying style. The environment and modifier both wrap
/// concrete styles in this automatically; call sites never construct
/// it directly.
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
