import SwiftUI

#Preview("Stack") {
    PreviewSurface(.plain) {
        LayerStackPanel(
            adjustments: {
                let presenter = PresenterFixtures.adjustmentPresenter()
                presenter.addLayer(kind: .tone)
                presenter.addLayer(kind: .halation)
                presenter.addLayer(kind: .vignette)
                presenter.addLayer(kind: .grain)
                presenter.clearFocus()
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
                presenter.addLayer(kind: .tone)
                presenter.addLayer(kind: .vignette)
                presenter.addLayer(kind: .grain)
                // Disable one layer and focus it to show both row states.
                if let vignette = presenter.layers.first(where: { $0.kind == .vignette }) {
                    presenter.setLayerEnabled(vignette.id, false)
                    presenter.focus(vignette.id)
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
                presenter.addLayer(kind: .tone)
                presenter.addLayer(kind: .halation)
                presenter.addLayer(kind: .grain)
                // Non-default compositing so the row's opacity slider + blend
                // picker show real, varied state.
                if let halation = presenter.layers.first(where: { $0.kind == .halation }) {
                    presenter.setLayerBlendMode(halation.id, .screen)
                    presenter.setLayerOpacity(halation.id, 0.6)
                }
                if let grain = presenter.layers.first(where: { $0.kind == .grain }) {
                    presenter.setLayerOpacity(grain.id, 0.35)
                }
                presenter.clearFocus()
                return presenter
            }()
        )
    }
}

#Preview("Empty") {
    PreviewSurface(.plain) {
        LayerStackPanel(adjustments: PresenterFixtures.adjustmentPresenter())
    }
}
