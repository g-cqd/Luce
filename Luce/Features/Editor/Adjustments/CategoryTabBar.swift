import SwiftUI

/// Horizontal pill strip that selects the active adjustment category.
/// Tap triggers a light haptic impact. Pure presentation — selection
/// state is owned by the caller.
struct CategoryTabBar: View {

    let categories: [AdjustmentCategory]
    @Binding var selection: AdjustmentCategory

    @Environment(\.haptics) private var haptics

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(categories) { category in
                    Button {
                        selection = category
                        haptics.lightImpact()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: category.icon)
                                .font(.caption2)
                            Text(category.title)
                                .font(.subheadline)
                        }
                        .fontWeight(selection == category ? .semibold : .regular)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(.primary.opacity(selection == category ? 0.12 : 0))
                        )
                        .foregroundStyle(selection == category ? .primary : .secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selection == category ? .isSelected : [])
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 4)
        }
    }
}
