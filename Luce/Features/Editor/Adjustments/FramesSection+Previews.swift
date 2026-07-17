import SwiftUI

#Preview("All disabled") {
    PreviewSurface(.plain) {
        ScrollView {
            FramesSection(adjustments: PresenterFixtures.adjustmentPresenter())
                .padding()
        }
    }
}

#Preview("Polaroid border on") {
    PreviewSurface(.plain) {
        ScrollView {
            FramesSection(
                adjustments: {
                    let presenter = PresenterFixtures.adjustmentPresenter()
                    presenter.document.parameters.polaroidBorderEnabled = true
                    presenter.document.parameters.polaroidBorderAgedness = 0.4
                    return presenter
                }()
            )
            .padding()
        }
    }
}

#Preview("Sprocket holes on") {
    PreviewSurface(.plain) {
        ScrollView {
            FramesSection(
                adjustments: {
                    let presenter = PresenterFixtures.adjustmentPresenter()
                    presenter.document.parameters.sprocketHoleEnabled = true
                    presenter.document.parameters.sprocketHoleIntensity = 0.7
                    return presenter
                }()
            )
            .padding()
        }
    }
}
