import Foundation

// Presentation mapping between the processing-layer ``EffectKind`` and the
// UI's ``AdjustmentCategory``. Lives in the UI layer (not on `EffectKind`) so
// the processing model stays free of adjustment-taxonomy knowledge — the two
// axes are deliberately orthogonal (design §2.7): a kind's *execution* position
// is independent of which adjustment *section* edits it.

extension AdjustmentCategory {
    /// The category whose adjustment section edits `kind`'s parameters — the map
    /// the focused-layer editor uses to surface the right controls (§5.1).
    ///
    /// The mapping is intentionally lossy for ``EffectKind/tone``: the batched
    /// Tone composite spans Light (exposure/contrast), Color (temperature/HSL),
    /// and Film (cross-process/shoulder-rolloff) sections. Its *primary* surface
    /// is Light, so a focused Tone layer opens there; the other Tone controls
    /// remain reachable through the normal tabs. Every other kind maps 1:1 onto
    /// the section that owns its controls.
    init(effectKind kind: EffectKind) {
        self =
            switch kind {
                case .tone:
                    .light
                case .subjectIsolation, .quickBokeh, .aperture, .tiltShift, .depthAtmosphere:
                    .depth
                case .petzvalSwirl, .chromaticAberration, .vignette:
                    .optics
                case .veilingGlare, .halation, .reticulation, .anamorphicFlare, .localContrast,
                    .hdr, .lightLeaks, .blackAndWhite, .sabattier, .dustHairScratches, .newtonRings:
                    .effects
                case .irAerochrome, .grain:
                    .film
                case .polaroidBorder, .sprocketHole:
                    .frames
            }
    }
}

extension EffectKind {
    /// Human-readable name for the layer row and the add picker.
    var displayName: String {
        switch self {
            case .tone: "Tone"
            case .subjectIsolation: "Subject Isolation"
            case .petzvalSwirl: "Petzval Swirl"
            case .veilingGlare: "Veiling Glare"
            case .halation: "Halation"
            case .reticulation: "Reticulation"
            case .anamorphicFlare: "Anamorphic Flare"
            case .localContrast: "Local Contrast"
            case .irAerochrome: "IR Aerochrome"
            case .quickBokeh: "Quick Bokeh"
            case .hdr: "HDR"
            case .chromaticAberration: "Chromatic Aberration"
            case .aperture: "Aperture"
            case .tiltShift: "Tilt-Shift"
            case .depthAtmosphere: "Depth Atmosphere"
            case .lightLeaks: "Light Leaks"
            case .vignette: "Vignette"
            case .grain: "Grain"
            case .blackAndWhite: "Black & White"
            case .sabattier: "Sabattier"
            case .dustHairScratches: "Dust & Scratches"
            case .newtonRings: "Newton Rings"
            case .polaroidBorder: "Polaroid Border"
            case .sprocketHole: "Sprocket Holes"
        }
    }

    /// SF Symbol for the layer row — reuses the ``AdjustmentCategory/icon``
    /// family keyed by the kind's editing category (spec §5.2), so a row's glyph
    /// matches the section it opens.
    var iconName: String {
        AdjustmentCategory(effectKind: self).icon
    }
}
