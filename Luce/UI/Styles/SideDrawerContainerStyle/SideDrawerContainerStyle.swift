import SwiftUI

/// Paints the landscape-compact side drawer container — the canvas +.
///
/// drawer composition that hosts the editor's action bar and adjustment
/// panel along the trailing edge. The shell owns drag physics, detent
/// math, library-open behavior, and the `.offset(x:)` translation that
/// keeps the drawer's glass shape out of the per-frame compositor pass.
/// Styles decide how the outer HStack + overlay is composed and chromed
/// (inset, corner radius, glass backdrop, slot arrangement).
@MainActor @preconcurrency
protocol SideDrawerContainerStyle: DynamicProperty {
    associatedtype Body: View
    typealias Configuration = SideDrawerContainerStyleConfiguration

    @ViewBuilder @MainActor @preconcurrency
    func makeBody(configuration: Configuration) -> Body
}
