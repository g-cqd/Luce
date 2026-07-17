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

/// Concrete generic host so SwiftUI's graph installer can reflect
/// through `S` and install the style's `@Environment` / `@State`
/// wrappers — `any MetadataRowStyle` alone would hide them.
private struct _MetadataRowStyleHost<S: MetadataRowStyle>: View {
    let style: S
    let configuration: MetadataRowStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `MetadataRowStyle` that preserves DynamicProperty
/// installation for the underlying style. Constructed automatically by
/// the environment plumbing; not intended for direct use at call sites.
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
