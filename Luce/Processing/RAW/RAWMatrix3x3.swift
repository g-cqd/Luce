/// A compact row-major 3x3 matrix with deterministic Swift/Metal-friendly storage.
nonisolated struct RAWMatrix3x3: Equatable, Sendable {
    var m00: Float
    var m01: Float
    var m02: Float
    var m10: Float
    var m11: Float
    var m12: Float
    var m20: Float
    var m21: Float
    var m22: Float

    nonisolated init(
        m00: Float,
        m01: Float,
        m02: Float,
        m10: Float,
        m11: Float,
        m12: Float,
        m20: Float,
        m21: Float,
        m22: Float
    ) {
        self.m00 = m00
        self.m01 = m01
        self.m02 = m02
        self.m10 = m10
        self.m11 = m11
        self.m12 = m12
        self.m20 = m20
        self.m21 = m21
        self.m22 = m22
    }

    nonisolated static let identity = RAWMatrix3x3(
        m00: 1, m01: 0, m02: 0,
        m10: 0, m11: 1, m12: 0,
        m20: 0, m21: 0, m22: 1
    )

    nonisolated init(values: [Float]) throws {
        guard values.count == 9, values.allSatisfy(\.isFinite) else {
            throw DNGError.invalidDirectory("a color matrix must contain exactly 9 finite values")
        }
        self.init(
            m00: values[0], m01: values[1], m02: values[2],
            m10: values[3], m11: values[4], m12: values[5],
            m20: values[6], m21: values[7], m22: values[8]
        )
    }

    nonisolated var isFinite: Bool {
        [m00, m01, m02, m10, m11, m12, m20, m21, m22].allSatisfy(\.isFinite)
    }

    nonisolated func multiplied(by rhs: RAWMatrix3x3) -> RAWMatrix3x3 {
        RAWMatrix3x3(
            m00: m00 * rhs.m00 + m01 * rhs.m10 + m02 * rhs.m20,
            m01: m00 * rhs.m01 + m01 * rhs.m11 + m02 * rhs.m21,
            m02: m00 * rhs.m02 + m01 * rhs.m12 + m02 * rhs.m22,
            m10: m10 * rhs.m00 + m11 * rhs.m10 + m12 * rhs.m20,
            m11: m10 * rhs.m01 + m11 * rhs.m11 + m12 * rhs.m21,
            m12: m10 * rhs.m02 + m11 * rhs.m12 + m12 * rhs.m22,
            m20: m20 * rhs.m00 + m21 * rhs.m10 + m22 * rhs.m20,
            m21: m20 * rhs.m01 + m21 * rhs.m11 + m22 * rhs.m21,
            m22: m20 * rhs.m02 + m21 * rhs.m12 + m22 * rhs.m22
        )
    }

    nonisolated func scaled(by scale: Float) -> RAWMatrix3x3 {
        RAWMatrix3x3(
            m00: m00 * scale, m01: m01 * scale, m02: m02 * scale,
            m10: m10 * scale, m11: m11 * scale, m12: m12 * scale,
            m20: m20 * scale, m21: m21 * scale, m22: m22 * scale
        )
    }

    /// Reciprocal-temperature calibration uses `weight` for the first matrix
    /// and `1 - weight` for the second, matching the DNG reference pipeline.
    nonisolated static func interpolating(
        _ first: RAWMatrix3x3,
        _ second: RAWMatrix3x3,
        weight: Float
    ) -> RAWMatrix3x3 {
        let inverseWeight = 1 - weight
        return RAWMatrix3x3(
            m00: weight * first.m00 + inverseWeight * second.m00,
            m01: weight * first.m01 + inverseWeight * second.m01,
            m02: weight * first.m02 + inverseWeight * second.m02,
            m10: weight * first.m10 + inverseWeight * second.m10,
            m11: weight * first.m11 + inverseWeight * second.m11,
            m12: weight * first.m12 + inverseWeight * second.m12,
            m20: weight * first.m20 + inverseWeight * second.m20,
            m21: weight * first.m21 + inverseWeight * second.m21,
            m22: weight * first.m22 + inverseWeight * second.m22
        )
    }

    nonisolated func inverse() throws -> RAWMatrix3x3 {
        let c00 = m11 * m22 - m12 * m21
        let c01 = m12 * m20 - m10 * m22
        let c02 = m10 * m21 - m11 * m20
        let determinant = m00 * c00 + m01 * c01 + m02 * c02
        guard determinant.isFinite, abs(determinant) > 1e-8 else {
            throw DNGError.invalidDirectory("the selected color matrix is singular")
        }
        let scale = 1 / determinant
        return RAWMatrix3x3(
            m00: c00 * scale,
            m01: (m02 * m21 - m01 * m22) * scale,
            m02: (m01 * m12 - m02 * m11) * scale,
            m10: c01 * scale,
            m11: (m00 * m22 - m02 * m20) * scale,
            m12: (m02 * m10 - m00 * m12) * scale,
            m20: c02 * scale,
            m21: (m01 * m20 - m00 * m21) * scale,
            m22: (m00 * m11 - m01 * m10) * scale
        )
    }

    nonisolated func applying(to vector: (Float, Float, Float)) -> (Float, Float, Float) {
        (
            m00 * vector.0 + m01 * vector.1 + m02 * vector.2,
            m10 * vector.0 + m11 * vector.1 + m12 * vector.2,
            m20 * vector.0 + m21 * vector.1 + m22 * vector.2
        )
    }

    nonisolated static func diagonal(_ x: Float, _ y: Float, _ z: Float) -> RAWMatrix3x3 {
        RAWMatrix3x3(
            m00: x, m01: 0, m02: 0,
            m10: 0, m11: y, m12: 0,
            m20: 0, m21: 0, m22: z
        )
    }
}
