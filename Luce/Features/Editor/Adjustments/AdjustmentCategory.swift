import SwiftUI

// MARK: - Adjustment Category

enum AdjustmentCategory: String, CaseIterable, Identifiable {
    case raw, light, color, effects, optics, film

    var id: String { rawValue }

    var title: String {
        switch self {
            case .raw: "RAW"
            case .light: "Light"
            case .color: "Color"
            case .effects: "Effects"
            case .optics: "Optics"
            case .film: "Film"
        }
    }

    var icon: String {
        switch self {
            case .raw: "camera.aperture"
            case .light: "sun.max"
            case .color: "drop.fill"
            case .effects: "sparkles"
            case .optics: "camera.filters"
            case .film: "circle.grid.3x3"
        }
    }
}
