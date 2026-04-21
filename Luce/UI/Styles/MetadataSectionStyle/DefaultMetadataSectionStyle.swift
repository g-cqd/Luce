import SwiftUI

/// Phase-3 baseline — reproduces the pre-refactor `inspectorSection`
/// helper verbatim: a left-aligned `VStack` with the headline title on
/// top and the caller's content below, separated by `tokens.spacing.m`
/// (12pt).
struct DefaultMetadataSectionStyle: MetadataSectionStyle {

    @Environment(\.designTokens) private var tokens

    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: tokens.spacing.m) {
            Text(configuration.title)
                .font(.headline)
            configuration.content
        }
    }
}
