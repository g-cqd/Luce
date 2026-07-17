import SwiftUI

extension EnvironmentValues {
    @Entry var statusChipStyle: AnyStatusChipStyle = AnyStatusChipStyle(DefaultStatusChipStyle())
}

extension View {
    /// Apply a `StatusChipStyle` to every `StatusChip` in this subtree.
    func statusChipStyle(_ style: some StatusChipStyle) -> some View {
        environment(\.statusChipStyle, AnyStatusChipStyle(style))
    }
}

extension StatusChipStyle where Self == DefaultStatusChipStyle {
    /// The system default — identical to not applying any
    /// `.statusChipStyle` modifier.
    static var automatic: DefaultStatusChipStyle { .init() }
}

// MARK: - Type erasure with DynamicProperty installation

/// Concrete generic host so SwiftUI's graph installer can reflect
/// through `S` and install the style's `@Environment` / `@State`
/// wrappers — `any StatusChipStyle` alone would hide them.
private struct _StatusChipStyleHost<S: StatusChipStyle>: View {
    let style: S
    let configuration: StatusChipStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `StatusChipStyle` that preserves DynamicProperty
/// installation for the underlying style. Constructed automatically by
/// the environment plumbing; not intended for direct use at call sites.
struct AnyStatusChipStyle: StatusChipStyle {
    private let _body: @MainActor (StatusChipStyleConfiguration) -> AnyView

    init<S: StatusChipStyle>(_ style: S) {
        self._body = { configuration in
            AnyView(_StatusChipStyleHost(style: style, configuration: configuration))
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        _body(configuration)
    }
}
