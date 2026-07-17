import SwiftUI

extension EnvironmentValues {
    @Entry var guideRowStyle: AnyGuideRowStyle = AnyGuideRowStyle(DefaultGuideRowStyle())
}

extension View {
    /// Apply a `GuideRowStyle` to every `GuideEntry` / `GlossaryRow`
    /// in this subtree.
    func guideRowStyle(_ style: some GuideRowStyle) -> some View {
        environment(\.guideRowStyle, AnyGuideRowStyle(style))
    }
}

extension GuideRowStyle where Self == DefaultGuideRowStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultGuideRowStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Concrete generic host so SwiftUI's graph installer can reflect
/// through `S` and install the style's `@Environment` / `@State`
/// wrappers — `any GuideRowStyle` alone would hide them.
private struct _GuideRowStyleHost<S: GuideRowStyle>: View {
    let style: S
    let configuration: GuideRowStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `GuideRowStyle` that preserves DynamicProperty
/// installation for the underlying style. Constructed automatically by
/// the environment plumbing; not intended for direct use at call sites.
struct AnyGuideRowStyle: GuideRowStyle {
    private let _body: @MainActor (GuideRowStyleConfiguration) -> AnyView

    init<S: GuideRowStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_GuideRowStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
