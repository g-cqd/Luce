import SwiftUI

#Preview("Default") {
    PreviewSurface(.plain) {
        ScrollView {
            LightSection(adjustments: PresenterFixtures.adjustmentPresenter())
                .padding()
        }
    }
}
