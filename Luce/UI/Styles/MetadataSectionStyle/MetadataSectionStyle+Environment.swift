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

/// Concrete generic host so SwiftUI's graph installer can reflect
/// through `S` and install the style's `@Environment` / `@State`
/// wrappers — `any MetadataSectionStyle` alone would hide them.
private struct _MetadataSectionStyleHost<S: MetadataSectionStyle>: View {
    let style: S
    let configuration: MetadataSectionStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `MetadataSectionStyle` that preserves DynamicProperty
/// installation for the underlying style. Constructed automatically by
/// the environment plumbing; not intended for direct use at call sites.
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
