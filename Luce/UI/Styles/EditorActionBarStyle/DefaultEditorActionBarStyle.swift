import SwiftUI

/// Phase-2 baseline — reproduces the pre-refactor `EditorActionBar.body`.
///
/// chrome verbatim: compact-vs-regular inter-group spacing (12 vs 16 pt),
/// `iconOnly` + `borderless` labels at `.title3`, 16 pt horizontal / 6 pt
/// vertical padding. All literals route through `tokens.spacing.*` so the
/// variant participates in theme swaps.
struct DefaultEditorActionBarStyle: EditorActionBarStyle {
    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: configuration.isCompact ? tokens.spacing.m : tokens.spacing.l) {
            configuration.leading
            Spacer()
            configuration.trailing
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .font(.title3)
        .padding(.horizontal, tokens.spacing.l)
        .padding(.vertical, tokens.spacing.xxs)
    }
}

#Preview("EditorActionBar · compact") {
    PreviewSurface(.plain, padding: 0) {
        DefaultEditorActionBarStyle().makeBody(
            configuration: EditorActionBarStyleConfiguration(
                isCompact: true,
                hasImage: true,
                leading: AnyView(
                    HStack {
                        Button {
                        } label: {
                            Image(systemName: "photo.badge.plus")
                        }
                        Button {
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                        }
                        Button {
                        } label: {
                            Image(systemName: "arrow.uturn.forward")
                        }
                    }
                ),
                trailing: AnyView(
                    HStack {
                        Button {
                        } label: {
                            Image(systemName: "hare")
                        }
                        Button {
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                        }
                        Button {
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                )
            ))
    }
    .preferredColorScheme(.dark)
}

#Preview("EditorActionBar · regular") {
    PreviewSurface(.plain, padding: 0) {
        DefaultEditorActionBarStyle().makeBody(
            configuration: EditorActionBarStyleConfiguration(
                isCompact: false,
                hasImage: true,
                leading: AnyView(
                    HStack {
                        Button {
                        } label: {
                            Image(systemName: "photo.badge.plus")
                        }
                        Button {
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                        }
                        Button {
                        } label: {
                            Image(systemName: "arrow.uturn.forward")
                        }
                    }
                ),
                trailing: AnyView(
                    HStack {
                        Button {
                        } label: {
                            Image(systemName: "sidebar.trailing")
                        }
                        Button {
                        } label: {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                        }
                    }
                )
            ))
    }
    .preferredColorScheme(.dark)
}
