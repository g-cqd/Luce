/// DNG OpcodeList GainMap (opcode ID 9), in row/column/plane sample order.
nonisolated struct DNGGainMapOpcode: Equatable, Sendable {
    let top: Int32
    let left: Int32
    let bottom: Int32
    let right: Int32
    let plane: UInt32
    let planes: UInt32
    let rowPitch: UInt32
    let columnPitch: UInt32
    let pointsV: Int
    let pointsH: Int
    let spacingV: Float
    let spacingH: Float
    let originV: Float
    let originH: Float
    let mapPlanes: Int
    let gains: [Float]
    let flags: UInt32

    nonisolated var skipsPreview: Bool {
        flags & 2 != 0
    }

    /// Bilinearly interpolates one map plane in ActiveArea-local Stage 2 coordinates.
    nonisolated func gain(
        atX x: Int,
        y: Int,
        plane imagePlane: UInt32,
        imageWidth: Int,
        imageHeight: Int
    ) -> Float {
        guard imageWidth > 0, imageHeight > 0, pointsH > 0, pointsV > 0,
            spacingH.isFinite, spacingH > 0, spacingV.isFinite, spacingV > 0
        else {
            return 1.0
        }
        let mapPlane = min(Int(imagePlane), mapPlanes - 1)
        let rawMapX = ((Float(x) + 0.5) / Float(imageWidth) - originH) / spacingH
        let rawMapY = ((Float(y) + 0.5) / Float(imageHeight) - originV) / spacingV
        let mapX = rawMapX.isFinite ? min(max(rawMapX, 0), Float(pointsH - 1)) : 0
        let mapY = rawMapY.isFinite ? min(max(rawMapY, 0), Float(pointsV - 1)) : 0
        let x0 = CheckedFloatCast.toInt(mapX, clampingTo: 0...(pointsH - 1))
        let y0 = CheckedFloatCast.toInt(mapY, clampingTo: 0...(pointsV - 1))
        let x1 = min(x0 + 1, pointsH - 1)
        let y1 = min(y0 + 1, pointsV - 1)
        let fractionX = mapX - Float(x0)
        let fractionY = mapY - Float(y0)
        let topGain = mix(
            entry(row: y0, column: x0, plane: mapPlane),
            entry(row: y0, column: x1, plane: mapPlane),
            fraction: fractionX
        )
        let bottomGain = mix(
            entry(row: y1, column: x0, plane: mapPlane),
            entry(row: y1, column: x1, plane: mapPlane),
            fraction: fractionX
        )
        return mix(topGain, bottomGain, fraction: fractionY)
    }

    nonisolated private func entry(row: Int, column: Int, plane: Int) -> Float {
        gains[(row * pointsH + column) * mapPlanes + plane]
    }

    nonisolated private func mix(_ a: Float, _ b: Float, fraction: Float) -> Float {
        a + (b - a) * fraction
    }
}
