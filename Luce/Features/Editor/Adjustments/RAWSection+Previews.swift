import SwiftUI

#Preview("No RAW capabilities") {
    PreviewSurface(.plain) {
        ScrollView {
            RAWSection(adjustments: PresenterFixtures.adjustmentPresenter())
                .padding()
        }
    }
}

#Preview("Custom white balance") {
    PreviewSurface(.plain) {
        ScrollView {
            RAWSection(
                adjustments: {
                    let presenter = PresenterFixtures.adjustmentPresenter()
                    presenter.document.parameters.rawTemperatureEnabled = true
                    return presenter
                }()
            )
            .padding()
        }
    }
}
