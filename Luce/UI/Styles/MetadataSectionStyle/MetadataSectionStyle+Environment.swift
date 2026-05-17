import SwiftUI

extension EnvironmentValues {
    @Entry var metadataSectionStyle: AnyMetadataSectionStyle = AnyMetadataSectionStyle(
        DefaultMetadataSectionStyle())
}

extension View {
    /// Apply a `MetadataSectionStyle` to every `MetadataSection` in this
    /// subtree.
    func metadataSectionStyle(_ style: some MetadataSectionStyle) -> some View {
        environment(\.metadataSectionStyle, AnyMetadataSectionStyle(style))
    }
}

extension MetadataSectionStyle where Self == DefaultMetadataSectionStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultMetadataSectionStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Because `S` is concrete here (not
/// `any`), SwiftUI reflects through this view and installs every
/// `@Environment` / `@State` wrapper declared on the style.
private struct _MetadataSectionStyleHost<S: MetadataSectionStyle>: View {
    let style: S
    let configuration: MetadataSectionStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `MetadataSectionStyle` that preserves DynamicProperty installation.
///
/// for the underlying style. The environment and modifier both wrap
/// concrete styles in this automatically; call sites never construct
/// it directly.
struct AnyMetadataSectionStyle: MetadataSectionStyle {
    private let _body: @MainActor (MetadataSectionStyleConfiguration) -> AnyView

    init<S: MetadataSectionStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_MetadataSectionStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
