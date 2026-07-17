import SwiftUI

#Preview("All disabled") {
    PreviewSurface(.plain) {
        ScrollView {
            DepthSection(adjustments: PresenterFixtures.adjustmentPresenter())
                .padding()
        }
    }
}

#Preview("Aperture active") {
    PreviewSurface(.plain) {
        ScrollView {
            DepthSection(
                adjustments: {
                    let presenter = PresenterFixtures.adjustmentPresenter()
                    presenter.document.parameters.apertureEnabled = true
                    presenter.document.parameters.aperture = 0.5
                    presenter.document.parameters.apertureShape = .hexagonal
                    return presenter
                }()
            )
            .padding()
        }
    }
}

#Preview("SubjectIsolation active") {
    PreviewSurface(.plain) {
        ScrollView {
            DepthSection(
                adjustments: {
                    let presenter = PresenterFixtures.adjustmentPresenter()
                    presenter.document.parameters.subjectIsolationEnabled = true
                    presenter.document.parameters.subjectIsolation = 0.6
                    return presenter
                }()
            )
            .padding()
        }
    }
}

#Preview("TiltShift with depth") {
    PreviewSurface(.plain) {
        ScrollView {
            DepthSection(
                adjustments: {
                    let presenter = PresenterFixtures.adjustmentPresenter()
                    presenter.document.parameters.tiltShiftEnabled = true
                    presenter.document.parameters.tiltShift = 0.4
                    presenter.document.parameters.tiltShiftUseDepth = true
                    return presenter
                }()
            )
            .padding()
        }
    }
}
