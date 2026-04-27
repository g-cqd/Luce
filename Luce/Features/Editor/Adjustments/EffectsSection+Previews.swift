import SwiftUI

#Preview("Halation off") {
    PreviewSurface(.plain) {
        ScrollView {
            EffectsSection(adjustments: PresenterFixtures.adjustmentPresenter())
                .padding()
        }
    }
}

#Preview("Halation on") {
    PreviewSurface(.plain) {
        ScrollView {
            EffectsSection(
                adjustments: {
                    let presenter = PresenterFixtures.adjustmentPresenter()
                    presenter.document.parameters.halationEnabled = true
                    presenter.document.parameters.halation = 0.5
                    return presenter
                }()
            )
            .padding()
        }
    }
}
