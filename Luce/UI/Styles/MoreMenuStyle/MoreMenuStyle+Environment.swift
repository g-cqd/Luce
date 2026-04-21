import SwiftUI

extension EnvironmentValues {
    @Entry var moreMenuStyle: any MoreMenuStyle = DefaultMoreMenuStyle()
}

extension View {
    /// Apply a `MoreMenuStyle` to every `MoreMenu` in this subtree.
    func moreMenuStyle(_ style: some MoreMenuStyle) -> some View {
        environment(\.moreMenuStyle, style)
    }
}

extension MoreMenuStyle where Self == DefaultMoreMenuStyle {
    /// The system default — identical to not applying any modifier.
    static var automatic: DefaultMoreMenuStyle { .init() }
}
