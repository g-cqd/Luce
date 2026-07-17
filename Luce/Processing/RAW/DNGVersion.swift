/// The four-byte DNGVersion tag, ordered for legacy-behavior comparisons.
nonisolated struct DNGVersion: Equatable, Comparable, Sendable {
    let major: UInt8
    let minor: UInt8
    let bugfix: UInt8
    let build: UInt8

    nonisolated static func < (lhs: DNGVersion, rhs: DNGVersion) -> Bool {
        (lhs.major, lhs.minor, lhs.bugfix, lhs.build)
            < (rhs.major, rhs.minor, rhs.bugfix, rhs.build)
    }
}
