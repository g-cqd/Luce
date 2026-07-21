import SwiftUI

#Preview("Stack") {
    PreviewSurface(.plain) {
        LayerStackPanel(
            adjustments: {
                let presenter = PresenterFixtures.adjustmentPresenter()
                presenter.addLayer()
                presenter.addLayer()
                presenter.addLayer()
                return presenter
            }()
        )
    }
}

#Preview("Focused + disabled") {
    PreviewSurface(.plain) {
        LayerStackPanel(
            adjustments: {
                let presenter = PresenterFixtures.adjustmentPresenter()
                presenter.addLayer()
                presenter.addLayer()
                // Disable one layer and focus it to show both row states.
                if let top = presenter.layers.last {
                    presenter.setLayerEnabled(top.id, false)
                    presenter.focus(top.id)
                }
                return presenter
            }()
        )
    }
}

#Preview("Opacity + blend") {
    PreviewSurface(.plain) {
        LayerStackPanel(
            adjustments: {
                let presenter = PresenterFixtures.adjustmentPresenter()
                presenter.addLayer()
                presenter.addLayer()
                // Non-default compositing so the row's opacity slider + blend
                // picker show real, varied state.
                let higher = presenter.layers.dropFirst()
                if let first = higher.first {
                    presenter.setLayerBlendMode(first.id, .screen)
                    presenter.setLayerOpacity(first.id, 0.6)
                }
                if let second = higher.dropFirst().first {
                    presenter.setLayerOpacity(second.id, 0.35)
                }
                return presenter
            }()
        )
    }
}

#Preview("Base only") {
    PreviewSurface(.plain) {
        LayerStackPanel(adjustments: PresenterFixtures.adjustmentPresenter())
    }
}
