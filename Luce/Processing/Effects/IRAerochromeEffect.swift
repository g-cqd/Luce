import Metal

// MARK: - Parameters

/// Mirrors `IRAerochromeParams` in IRAerochrome.metal byte-for-byte:
/// five `Float` fields, natural 4-byte alignment, no padding → 20 bytes.
struct IRAerochromeParams: BitwiseCopyable, Sendable {
    /// `0...1` master wet/dry. Blends the false-colour grade back
    /// toward the input — at 0 the effect is a no-op even when every
    /// per-region strength is set, so the UI can A/B without
    /// re-encoding the chain.
    var intensity: Float

    /// `0...2` weight on the foliage detector. 0 disables the
    /// pink-foliage anchor entirely; 1 is the canonical "Aerochrome
    /// summer" tint; > 1 over-drives the lerp toward the pink target
    /// (saturated by the kernel's `saturate()` clamp, so the per-pixel
    /// behaviour is well-defined past 1).
    var foliageStrength: Float

    /// `0...2` weight on the sky detector. Default 0.7 keeps deep
    /// blue skies leaning cyan-pastel rather than the harder turquoise
    /// a 1.0 weight produces — 0.7 reads as "EIR shot through a
    /// yellow #12 filter", the canonical Aerochrome treatment.
    var skyStrength: Float

    /// `0...2` weight on the skin / warm detector. Default 0.5 is
    /// deliberately gentler than foliage/sky because a fully-lifted
    /// skin anchor reads as sunburn rather than IR-warm; 0.5 keeps
    /// portrait subjects subtly flushed, matching reference scans.
    var skinStrength: Float

    /// `0...1` sensitivity knob for the NDVI-like foliage detector.
    /// Default 0.3 corresponds to the kernel's canonical activation
    /// band `[0.03, 0.09]` in green-excess ratio units (lo = 0.1·t,
    /// hi = 0.3·t). Lower values trigger on autumn-turn greens and
    /// yellow-greens; higher values demand peak-summer canopy. The
    /// threshold reshapes both endpoints linearly so the band stays
    /// 3× wide regardless of position — slider stays well-behaved
    /// across its range without trickling into a step function.
    var foliageDetectThreshold: Float
}

// MARK: - Effect

/// Simulates Kodak Aerochrome / EIR (1942-2009) false-colour infrared
/// film on a stock RGB capture.
///
/// Aerochrome's three emulsion layers were sensitised to green, red, and
/// near-IR (instead of blue/green/red) and shot through a yellow #12
/// filter that blocked blue. The resulting print swapped the spectrum
/// down one slot: near-IR → red, red → green, green → blue. Chlorophyll's
/// strong near-IR reflectance painted foliage pink/red, deep skies
/// printed pale cyan, skin took a warm flush from haemoglobin's IR response.
///
/// # Green as IR proxy (the "Wood effect" trick)
///
/// We don't have a near-IR channel on a stock RGB capture. Chlorophyll
/// reflects strongly in *both* green and near-IR, so a green-dominant
/// pixel reads "vegetative" on digital input. An NDVI-like detector
/// (`(G - 0.5·(R+B)) / (R+B)`) drives a lerp toward a pink-red anchor.
/// The appearance matches every chemical Aerochrome reference we've
/// audited, even though we paint pink onto green leaves rather than
/// capturing actual IR reflectance.
///
/// # Detection composition
///
/// Three masks run per pixel:
///   1. **Foliage** — NDVI-like, smoothstep on green-excess. Active on
///      greens; zero on neutrals, blues, warms.
///   2. **Sky** — smoothstep on `B - max(R, G)`. Mutually exclusive
///      with foliage by detector design.
///   3. **Skin / warm** — smoothstep on `R - 0.5·(G+B)`. Can co-occur
///      with sky/foliage at portrait edges.
///
/// Composite order `foliage → sky → skin`: foliage forms the base
/// (landscape-dominant), sky over-paints (rarely overlaps), skin wins
/// the tiebreaker at portrait edges.
///
/// # Working colour space
///
/// Linear extended-P3 throughout — anchors are authored in linear light
/// so the per-pixel lerp is physically correct. Extended-range highlights
/// above 1.0 from upstream HDR / halation survive the grade.
nonisolated struct IRAerochromeEffect: SinglePassEffect {
    let name = "IR Aerochrome"
    let kernelName = "ir_aerochrome"

    typealias Parameters = IRAerochromeParams

    func isActive(for snapshot: EditSnapshot) -> Bool {
        snapshot.irAerochromeEnabled && snapshot.irAerochrome > 0
    }

    func makeParameters(for snapshot: EditSnapshot) -> IRAerochromeParams {
        IRAerochromeParams(
            intensity: snapshot.irAerochrome,
            foliageStrength: snapshot.irAerochromeFoliageStrength,
            skyStrength: snapshot.irAerochromeSkyStrength,
            skinStrength: snapshot.irAerochromeSkinStrength,
            foliageDetectThreshold: snapshot.irAerochromeFoliageDetectThreshold
        )
    }
}
