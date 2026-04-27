import SwiftUI

#Preview("Intensity 0") {
    PreviewSurface(.plain) {
        ScrollView {
            FilmSection(adjustments: PresenterFixtures.adjustmentPresenter())
                .padding()
        }
    }
}

#Preview("Grain active") {
    PreviewSurface(.plain) {
        ScrollView {
            FilmSection(
                adjustments: {
                    let presenter = PresenterFixtures.adjustmentPresenter()
                    presenter.document.parameters.grainIntensity = 0.4
                    return presenter
                }()
            )
            .padding()
        }
    }
}
