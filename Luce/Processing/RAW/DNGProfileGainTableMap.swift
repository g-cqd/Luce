import Foundation

/// DNG ProfileGainTableMap/Map2, decoded to float32 row/column/table order.
///
/// The table is sampled in normalized ActiveArea coordinates. Its scalar result is applied
/// to linear RIMM RGB after BaselineExposure and before the profile tone curve.
nonisolated struct DNGProfileGainTableMap: Equatable, Sendable {
    let pointsV: Int
    let pointsH: Int
    let spacingV: Float
    let spacingH: Float
    let originV: Float
    let originH: Float
    let tablePoints: Int
    let inputWeights: [Float]
    let gamma: Float
    let gains: [Float]

    nonisolated func gain(
        normalizedX: Float,
        normalizedY: Float,
        rimmRGB: (Float, Float, Float)
    ) -> Float {
        let r = rimmRGB.0
        let g = rimmRGB.1
        let b = rimmRGB.2
        let weightedInput =
            inputWeights[0] * r
            + inputWeights[1] * g
            + inputWeights[2] * b
            + inputWeights[3] * min(r, min(g, b))
            + inputWeights[4] * max(r, max(g, b))
        var input = weightedInput.isFinite ? min(max(weightedInput, 0), 1) : 0
        if gamma != 1 {
            input = pow(input, gamma)
        }
        let tablePosition = input * Float(tablePoints)
        let table0 = min(Int(tablePosition), tablePoints - 1)
        let table1 = min(table0 + 1, tablePoints - 1)
        let tableFraction = tablePosition - Float(table0)

        let x = mapPosition(
            normalizedPosition: normalizedX,
            origin: originH,
            spacing: spacingH,
            lastPoint: pointsH - 1
        )
        let y = mapPosition(
            normalizedPosition: normalizedY,
            origin: originV,
            spacing: spacingV,
            lastPoint: pointsV - 1
        )
        let x0 = Int(x)
        let x1 = min(x0 + 1, pointsH - 1)
        let y0 = Int(y)
        let y1 = min(y0 + 1, pointsV - 1)
        let xFraction = x - Float(x0)
        let yFraction = y - Float(y0)

        let gain00 = interpolateTable(
            row: y0, column: x0, table0: table0, table1: table1, fraction: tableFraction
        )
        let gain01 = interpolateTable(
            row: y0, column: x1, table0: table0, table1: table1, fraction: tableFraction
        )
        let gain10 = interpolateTable(
            row: y1, column: x0, table0: table0, table1: table1, fraction: tableFraction
        )
        let gain11 = interpolateTable(
            row: y1, column: x1, table0: table0, table1: table1, fraction: tableFraction
        )
        let top = gain00 + (gain01 - gain00) * xFraction
        let bottom = gain10 + (gain11 - gain10) * xFraction
        return top + (bottom - top) * yFraction
    }

    nonisolated private func mapPosition(
        normalizedPosition: Float,
        origin: Float,
        spacing: Float,
        lastPoint: Int
    ) -> Float {
        let position = (normalizedPosition - origin) / spacing
        guard position.isFinite else { return 0 }
        return min(max(position, 0), Float(lastPoint))
    }

    nonisolated private func interpolateTable(
        row: Int,
        column: Int,
        table0: Int,
        table1: Int,
        fraction: Float
    ) -> Float {
        let base = (row * pointsH + column) * tablePoints
        let lower = gains[base + table0]
        return lower + (gains[base + table1] - lower) * fraction
    }
}
