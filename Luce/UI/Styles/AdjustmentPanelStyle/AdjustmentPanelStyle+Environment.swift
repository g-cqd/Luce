import SwiftUI

extension EnvironmentValues {
    @Entry var adjustmentPanelStyle: AnyAdjustmentPanelStyle =
        AnyAdjustmentPanelStyle(DefaultAdjustmentPanelStyle())
}

extension View {
    /// Apply an `AdjustmentPanelStyle` to every `AdjustmentPanel`
    /// in this subtree.
    func adjustmentPanelStyle(_ style: some AdjustmentPanelStyle) -> some View {
        environment(\.adjustmentPanelStyle, AnyAdjustmentPanelStyle(style))
    }
}

extension AdjustmentPanelStyle where Self == DefaultAdjustmentPanelStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultAdjustmentPanelStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Because `S` is concrete here (not
/// `any`), SwiftUI reflects through this view and installs every
/// `@Environment` / `@State` wrapper declared on the style.
private struct _AdjustmentPanelStyleHost<S: AdjustmentPanelStyle>: View {
    let style: S
    let configuration: AdjustmentPanelStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `AdjustmentPanelStyle` that preserves DynamicProperty installation.
///
/// for the underlying style. The environment and modifier both wrap
/// concrete styles in this automatically; call sites never construct
/// it directly.
struct AnyAdjustmentPanelStyle: AdjustmentPanelStyle {
    private let _body: @MainActor (AdjustmentPanelStyleConfiguration) -> AnyView

    init<S: AdjustmentPanelStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_AdjustmentPanelStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
