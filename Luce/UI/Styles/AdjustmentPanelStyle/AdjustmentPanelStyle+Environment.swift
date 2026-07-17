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

/// Concrete generic host so SwiftUI's graph installer can reflect
/// through `S` and install the style's `@Environment` / `@State`
/// wrappers — `any AdjustmentPanelStyle` alone would hide them.
private struct _AdjustmentPanelStyleHost<S: AdjustmentPanelStyle>: View {
    let style: S
    let configuration: AdjustmentPanelStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `AdjustmentPanelStyle` that preserves DynamicProperty
/// installation for the underlying style. Constructed automatically by
/// the environment plumbing; not intended for direct use at call sites.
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
