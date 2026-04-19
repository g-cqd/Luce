import SwiftUI

#Preview("Default") {
    PreviewSurface(.plain) {
        ScrollView {
            ColorSection(adjustments: PresenterFixtures.adjustmentPresenter())
                .padding()
        }
    }
}
