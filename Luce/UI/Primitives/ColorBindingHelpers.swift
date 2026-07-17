import SwiftUI

#if canImport(UIKit)
    import UIKit
#endif

/// Two-way bridge between `SIMD3<Float>` tint storage and SwiftUI's `Color`.
///
/// Effect parameters such as `anamorphicTint`, `lightLeaksColor`,
/// `veilingGlareTint`, and `depthAtmosphereHazeColor` are stored as
/// `SIMD3<Float>` triples for direct GPU consumption. SwiftUI's
/// `ColorPicker` speaks `Color`, so we need a lossless round-trip.
///
/// Colour space contract
/// ---------------------
/// SwiftUI's `Color(.sRGB, …)` initialiser tags components in standard
/// sRGB. The pipeline treats the stored triple as a linear extended-P3
/// triple at render time, but for UI purposes we expose it as sRGB
/// display values — these are creative controls, not colorimetric
/// references, so the mismatch is acceptable. The intent is "what the
/// user sees in the picker is what the pipeline blends with".
///
/// Channels are clamped to `[0, 1]` on the way in (defensive — stored
/// tints aren't range-validated) and rebuilt unclamped on the way out
/// (the picker emits values already in `[0, 1]`).

// MARK: - Color <- SIMD3<Float>

extension Color {
    /// Builds an sRGB opaque `Color` from a tint triple. Each channel is
    /// clamped to `[0, 1]` so out-of-gamut storage values still produce a
    /// renderable swatch instead of a black box.
    init(_ simd3: SIMD3<Float>) {
        let r = Double(min(max(simd3.x, 0), 1))
        let g = Double(min(max(simd3.y, 0), 1))
        let b = Double(min(max(simd3.z, 0), 1))
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }
}

// MARK: - SIMD3<Float> <- Color

extension SIMD3 where Scalar == Float {
    /// Extracts an sRGB triple from a SwiftUI `Color`. Alpha is dropped —
    /// the stored tint is opaque-only by contract.
    ///
    /// Implementation routes through `UIColor` so the system performs the
    /// colour-space conversion. If extraction fails (e.g. a pattern colour
    /// with no RGB components) the result is opaque black rather than a
    /// trap — preserving the contract that the binding is total.
    init(_ color: Color) {
        #if canImport(UIKit)
            var r: CGFloat = 0
            var g: CGFloat = 0
            var b: CGFloat = 0
            var a: CGFloat = 0
            let resolved = UIColor(color)
            if resolved.getRed(&r, green: &g, blue: &b, alpha: &a) {
                self.init(Float(r), Float(g), Float(b))
            } else {
                self.init(0, 0, 0)
            }
        #else
            self.init(0, 0, 0)
        #endif
    }
}

// MARK: - Binding bridge

extension Binding where Value == SIMD3<Float> {
    /// Projects a SIMD3 tint binding into a `Color` binding suitable for
    /// `ColorPicker`. Reads convert SIMD3 → `Color`; writes convert
    /// `Color` → SIMD3 and forward through the underlying binding so all
    /// existing side effects (snapshot enqueue, history commit) fire.
    var asColor: Binding<Color> {
        Binding<Color>(
            get: { Color(wrappedValue) },
            set: { wrappedValue = SIMD3<Float>($0) }
        )
    }
}
