import SwiftUI

#Preview("Layers · stack") {
    PreviewSurface(.plain) {
        LayerSheetContent(
            adjustments: {
                let presenter = PresenterFixtures.adjustmentPresenter()
                presenter.addLayer()
                presenter.addLayer()
                if let higher = presenter.layers.dropFirst().first {
                    presenter.setLayerBlendMode(higher.id, .screen)
                    presenter.setLayerOpacity(higher.id, 0.6)
                }
                return presenter
            }()
        )
    }
}

#Preview("Layers · focused disabled") {
    PreviewSurface(.plain) {
        LayerSheetContent(
            adjustments: {
                let presenter = PresenterFixtures.adjustmentPresenter()
                presenter.addLayer()
                // Disable + focus the top layer — the row shows its off state;
                // dismissing would land on the (locked) adjustment panel.
                if let top = presenter.layers.last {
                    presenter.setLayerEnabled(top.id, false)
                    presenter.focus(top.id)
                }
                return presenter
            }()
        )
    }
}
