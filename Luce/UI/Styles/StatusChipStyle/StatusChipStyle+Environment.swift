import SwiftUI

/// Environment plumbing for `StatusChipStyle`.
///
/// Default resolves to `DefaultStatusChipStyle` so the Phase-0 pixels
/// ship unchanged. Call sites can override at any scope with
/// `.statusChipStyle(.automatic)` or `.statusChipStyle(MyStyle())`.
extension EnvironmentValues {
    @Entry var statusChipStyle: any StatusChipStyle = DefaultStatusChipStyle()
}

extension View {
    /// Apply a `StatusChipStyle` to every `StatusChip` in this subtree.
    /// Usage mirrors `.buttonStyle(.borderedProminent)`.
    func statusChipStyle(_ style: some StatusChipStyle) -> some View {
        environment(\.statusChipStyle, style)
    }
}

extension StatusChipStyle where Self == DefaultStatusChipStyle {
    /// The system default — identical to not applying any
    /// `.statusChipStyle` modifier.
    static var automatic: DefaultStatusChipStyle { .init() }
}
