import SwiftUI

#Preview("Default") {
    PreviewSurface(.plain) {
        ScrollView {
            OpticsSection(adjustments: PresenterFixtures.adjustmentPresenter())
                .padding()
        }
    }
}

#Preview("Vignette + CA active") {
    PreviewSurface(.plain) {
        ScrollView {
            OpticsSection(
                adjustments: {
                    let presenter = PresenterFixtures.adjustmentPresenter()
                    presenter.document.parameters.vignetteIntensity = 0.5
                    presenter.document.parameters.chromaticAberrationIntensity = 0.3
                    return presenter
                }()
            )
            .padding()
        }
    }
}
