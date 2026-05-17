#if DEBUG_STYLE_TEMPLATE
    import SwiftUI

    /// Environment key, modifier, and automatic accessor for `_TemplateStyle`.
    ///
    /// The shell reads `@Environment(\.templateStyle)` at render time, so a
    /// parent `.templateStyle(...)` call propagates the chosen style down the
    /// tree exactly like `.buttonStyle(...)` does.
    ///
    /// `any _TemplateStyle` is used as the erased environment value; the shell
    /// dispatches to `makeBody(configuration:)` via a light `AnyView` wrapper
    /// so call sites don't have to name the concrete style type.
    extension EnvironmentValues {
        @Entry var templateStyle: AnyTemplateStyle = AnyTemplateStyle(Default_TemplateStyle())
    }

    extension View {
        /// Apply a `_TemplateStyle` to this subtree.
        ///
        /// Usage mirrors
        /// `.buttonStyle(.borderedProminent)`.
        func templateStyle(_ style: some _TemplateStyle) -> some View {
            environment(\.templateStyle, AnyTemplateStyle(style))
        }
    }

    extension _TemplateStyle where Self == Default_TemplateStyle {
        /// The default system-styled variant.
        ///
        /// Equivalent to not applying any
        /// `.templateStyle` modifier.
        static var automatic: Default_TemplateStyle { Default_TemplateStyle() }
    }

    // MARK: - Type erasure with DynamicProperty installation

    /// Generic host that keeps the style's concrete type visible to.
    ///
    /// SwiftUI's graph installer. Because `S` is concrete here (not
    /// `any`), SwiftUI reflects through this view and installs every
    /// `@Environment` / `@State` wrapper declared on the style.
    private struct _TemplateStyleHost<S: _TemplateStyle>: View {
        let style: S
        let configuration: _TemplateStyleConfiguration

        var body: some View {
            style.makeBody(configuration: configuration)
        }
    }

    /// Type-erased `_TemplateStyle` that preserves DynamicProperty installation.
    ///
    /// for the underlying style. The environment and modifier both wrap
    /// concrete styles in this automatically; call sites never construct
    /// it directly.
    struct AnyTemplateStyle: _TemplateStyle {
        private let _body: @MainActor (_TemplateStyleConfiguration) -> AnyView

        init<S: _TemplateStyle>(_ style: S) {
            self._body = { configuration in
                AnyView(_TemplateStyleHost(style: style, configuration: configuration))
            }
        }

        func makeBody(configuration: Configuration) -> some View {
            _body(configuration)
        }
    }
#endif
