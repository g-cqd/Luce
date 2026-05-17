import SwiftUI

extension EnvironmentValues {
    @Entry var metadataRowStyle: AnyMetadataRowStyle = AnyMetadataRowStyle(
        DefaultMetadataRowStyle())
}

extension View {
    /// Apply a `MetadataRowStyle` to every `MetadataRow` in this subtree.
    func metadataRowStyle(_ style: some MetadataRowStyle) -> some View {
        environment(\.metadataRowStyle, AnyMetadataRowStyle(style))
    }
}

extension MetadataRowStyle where Self == DefaultMetadataRowStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultMetadataRowStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Because `S` is concrete here (not
/// `any`), SwiftUI reflects through this view and installs every
/// `@Environment` / `@State` wrapper declared on the style.
private struct _MetadataRowStyleHost<S: MetadataRowStyle>: View {
    let style: S
    let configuration: MetadataRowStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `MetadataRowStyle` that preserves DynamicProperty installation.
///
/// for the underlying style. The environment and modifier both wrap
/// concrete styles in this automatically; call sites never construct
/// it directly.
struct AnyMetadataRowStyle: MetadataRowStyle {
    private let _body: @MainActor (MetadataRowStyleConfiguration) -> AnyView

    init<S: MetadataRowStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_MetadataRowStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
