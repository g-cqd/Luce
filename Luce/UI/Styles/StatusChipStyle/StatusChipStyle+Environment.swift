import SwiftUI

/// Environment plumbing for `StatusChipStyle`.
///
/// Default resolves to `DefaultStatusChipStyle` so the Phase-0 pixels
/// ship unchanged. Call sites can override at any scope with
/// `.statusChipStyle(.automatic)` or `.statusChipStyle(MyStyle())`.
extension EnvironmentValues {
    @Entry var statusChipStyle: AnyStatusChipStyle = AnyStatusChipStyle(DefaultStatusChipStyle())
}

extension View {
    /// Apply a `StatusChipStyle` to every `StatusChip` in this subtree.
    ///
    /// Usage mirrors `.buttonStyle(.borderedProminent)`.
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

/// Generic host that keeps the style's concrete type visible to.
///
/// SwiftUI's graph installer. Because `S` is concrete here (not
/// `any`), SwiftUI reflects through this view and installs every
/// `@Environment` / `@State` wrapper declared on the style.
private struct _StatusChipStyleHost<S: StatusChipStyle>: View {
    let style: S
    let configuration: StatusChipStyleConfiguration

    var body: some View {
        style.makeBody(configuration: configuration)
    }
}

/// Type-erased `StatusChipStyle` that preserves DynamicProperty installation.
///
/// for the underlying style. The environment and modifier both wrap
/// concrete styles in this automatically; call sites never construct
/// it directly.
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
