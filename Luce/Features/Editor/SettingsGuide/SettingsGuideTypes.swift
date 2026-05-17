import SwiftUI

// MARK: - Leveled text

/// Four parallel texts keyed by `GuideLevel`.
struct LeveledText {
    let simple: String
    let photo: String
    let expert: String
    let full: String

    func text(for level: GuideLevel) -> String {
        switch level {
            case .simple: simple
            case .photo: photo
            case .expert: expert
            case .full: full
        }
    }
}

// MARK: - Guide entry row

/// A single settings-guide row.
///
/// Shell resolves the level-selected
/// description and optional note against the current `GuideLevel` and
/// delegates all chrome to the ambient `GuideRowStyle`.
struct GuideEntry: View {
    let level: GuideLevel
    let title: String
    let description: LeveledText
    var range: String? = nil
    var note: LeveledText? = nil

    @Environment(\.guideRowStyle) private var style

    var body: some View {
        let configuration = GuideRowStyleConfiguration(
            kind: .entry,
            title: title,
            body: description.text(for: level),
            range: range,
            note: note?.text(for: level)
        )
        return AnyView(style.makeBody(configuration: configuration))
    }
}

// MARK: - Glossary

struct GlossaryTerm: Identifiable {
    let id: String
    let term: String
    let definition: LeveledText

    static let all: [GlossaryTerm] = [
        GlossaryTerm(
            id: "raw",
            term: "RAW / DNG",
            definition: LeveledText(
                simple:
                    "The untouched data straight from the camera sensor, before the camera turns it into a regular photo. It takes more space but gives you more flexibility for editing.",
                photo:
                    "Unprocessed sensor data in Adobe's DNG container. Retains the full sensor range for editing.",
                expert:
                    "Linear Bayer-pattern sensor readings packaged in the DNG format, with metadata describing color science, white balance, and dynamic range.",
                full:
                    "DNG wraps raw Bayer data with tags like BaselineExposure, AsShotNeutral, DNGBackwardVersion, and an embedded JPEG preview. Apple ProRAW additionally stores Smart-HDR metadata in a MakerApple dictionary."
            )
        ),
        GlossaryTerm(
            id: "demosaic",
            term: "Demosaicing",
            definition: LeveledText(
                simple:
                    "The step that turns the raw sensor data (which has a mosaic pattern of red, green, and blue) into a normal-looking color picture.",
                photo:
                    "Reconstructing full-color pixels from a Bayer-pattern sensor, where each physical pixel only records one color.",
                expert:
                    "Interpolating missing R/G/B values at each site of a Bayer grid. Different algorithms trade off detail, color accuracy, and artifacts.",
                full:
                    "Every Bayer sensel records one of R/G/B. Demosaicing reconstructs the missing channels via interpolation — CIRAWFilter does this internally with Apple's proprietary decoder, tuned per camera profile."
            )
        ),
        GlossaryTerm(
            id: "bayer",
            term: "Bayer pattern",
            definition: LeveledText(
                simple:
                    "The red/green/blue grid pattern on the camera sensor — each pixel only sees one of the three colors.",
                photo: "The RGGB (or variant) color filter mosaic over sensor photosites.",
                expert:
                    "2×2 repeating CFA with two greens, one red, one blue. Leads to the need for demosaicing to recover full-color pixels.",
                full:
                    "Bayer CFA: RGGB / GRBG / GBRG / BGGR depending on sensor. Green dominance mirrors luminance sensitivity of the human eye; demosaicing algorithms exploit this."
            )
        ),
        GlossaryTerm(
            id: "moire",
            term: "Moiré",
            definition: LeveledText(
                simple:
                    "Weird rainbow-like or zebra-like patterns that appear when the photo captures something with very fine repeating detail — like woven fabric, distant window blinds, or a TV screen.",
                photo:
                    "False color or striped patterns produced when fine repeating scene detail beats against the sensor's color filter grid. Common on fabrics, fences, and pixel screens.",
                expert:
                    "Aliasing artifact from the interaction of high-frequency scene content with the Bayer CFA's sampling grid. Appears as colored bands or swirled patterns in areas near the Nyquist limit.",
                full:
                    "Sensors without a strong optical low-pass filter (most modern phone and mirrorless cameras) are prone to moiré. Luce's Moire Reduction slider routes to `CIRAWFilter.moireReductionAmount`, which targets the chroma-pattern signature of the artifact during demosaicing."
            )
        ),
        GlossaryTerm(
            id: "tone-curve",
            term: "Tone curve",
            definition: LeveledText(
                simple:
                    "A rule that maps every possible brightness level to another. It's how \"contrast\" is added or removed from a photo.",
                photo:
                    "A function mapping input brightness to output brightness, usually drawn as a curve on an XY graph with shadows on the left and highlights on the right.",
                expert:
                    "1D monotonic mapping from input tone to output tone. S-curves compress extremes and expand mid-tones; linear curves preserve the source response.",
                full:
                    "In Luce, the global tone curve is applied by CIRAWFilter's `boostAmount`. Shadow Boost modulates the curve's shadow leg; Shadow Bias moves the black anchor."
            )
        ),
        GlossaryTerm(
            id: "s-curve",
            term: "S-curve",
            definition: LeveledText(
                simple:
                    "A special tone curve shaped like the letter \"S\" — makes pictures look more punchy by darkening shadows a little and brightening highlights a little.",
                photo:
                    "A tone curve with lowered shadows and raised highlights, producing a punchy, contrasty look.",
                expert:
                    "Sigmoid-like tone curve that compresses the toe and shoulder while expanding mid-tones, increasing perceived contrast without clipping.",
                full:
                    "Apple's semantic ProRAW curve is an S-curve tuned per camera; `CIRAWFilter.boostAmount = 1.0` applies the full S-curve, 0 bypasses it entirely."
            )
        ),
        GlossaryTerm(
            id: "black-point",
            term: "Black point",
            definition: LeveledText(
                simple:
                    "The brightness level that the app treats as pure black in the photo. Everything below it becomes solid black.",
                photo:
                    "The input brightness that maps to output 0 (pure black). Moving it affects shadow depth and apparent contrast.",
                expert:
                    "The lower input anchor of the tone curve. Lowering it crushes more shadows to black; raising it lifts the toe off zero.",
                full:
                    "`CIRAWFilter.shadowBias` moves the black point at the RAW stage; the post-process Blacks slider moves it on the decoded image."
            )
        ),
        GlossaryTerm(
            id: "toe-shoulder",
            term: "Toe and shoulder",
            definition: LeveledText(
                simple:
                    "Photography words for the very-dark and very-bright ends of a tone curve. The toe is the dark part, the shoulder is the bright part.",
                photo:
                    "The two bending regions of an S-curve: the toe is the dark end, the shoulder is the bright end.",
                expert:
                    "Non-linear endpoints of a sigmoid tone curve where the slope drops off — the toe compresses shadows, the shoulder compresses highlights.",
                full:
                    "Shadow Boost affects the toe's steepness; Shadow Bias translates the toe anchor; Highlights and Whites affect the shoulder post-demosaic."
            )
        ),
        GlossaryTerm(
            id: "shadow-leg",
            term: "Shadow leg",
            definition: LeveledText(
                simple:
                    "The dark part of the tone curve — the side controlling how the dark areas of your photo look.",
                photo: "The lower half of the tone curve (below mid-gray).",
                expert:
                    "The curve segment from black to mid-tone. Lifting the shadow leg brightens shadows without affecting highlights.",
                full:
                    "Shadow Boost scales the weight of the shadow leg of CIRAWFilter's internal S-curve, only relevant when `boostAmount > 0`."
            )
        ),
        GlossaryTerm(
            id: "local-tone-map",
            term: "Local tone mapping",
            definition: LeveledText(
                simple:
                    "Smart brightness — the app looks at each part of the photo separately and brightens or darkens it. Like what your phone does automatically.",
                photo:
                    "Tone mapping that varies across the image based on local content, as opposed to a single global curve.",
                expert:
                    "Spatially adaptive tone operator that evaluates local statistics (mean, contrast) to decide how much to compress each region. The principle behind Smart HDR.",
                full:
                    "CIRAWFilter exposes `localToneMapAmount` as the strength of Apple's local tone operator. It's separate from the global `boostAmount` and both can run simultaneously."
            )
        ),
        GlossaryTerm(
            id: "gamut",
            term: "Gamut",
            definition: LeveledText(
                simple:
                    "The range of colors a screen (or photo format) can display. Something \"out of gamut\" is a color too vivid for the target to show.",
                photo:
                    "The set of colors representable in a given color space (sRGB, P3, Rec.2020…). Saturated reds and greens are often outside smaller spaces.",
                expert:
                    "The bounded volume of representable colors in a color space. Gamut mapping smoothly re-maps out-of-gamut values inward.",
                full:
                    "`CIRAWFilter.isGamutMappingEnabled` enables Apple's perceptual gamut mapping into the working space; the toggle is forced off when ProRAW Processing is off."
            )
        ),
        GlossaryTerm(
            id: "ev",
            term: "EV (stop)",
            definition: LeveledText(
                simple:
                    "A standard unit for brightness. Each EV change means doubling or halving the light. +1 EV is twice as bright.",
                photo:
                    "Exposure Value — one unit of exposure. +1 EV doubles light; −1 EV halves it.",
                expert:
                    "Base-2 logarithmic unit for scene luminance or exposure. One stop = one doubling in photon count.",
                full:
                    "Both Exposure (−5…+5 EV) and RAW Exposure (−3…+3 EV) are expressed as additive EV — applied as multiplicative gain in linear light."
            )
        ),
        GlossaryTerm(
            id: "kelvin",
            term: "Kelvin (K)",
            definition: LeveledText(
                simple:
                    "A temperature scale used for the color of light. Lower numbers are warmer (orange candle light), higher numbers are cooler (blue sky).",
                photo:
                    "Color-temperature unit. Tungsten ≈ 3200K, daylight ≈ 5500–6500K, shade ≈ 8000K+.",
                expert:
                    "Correlated color temperature. Represents the blackbody temperature whose chromaticity matches the light source (on the Planckian locus).",
                full:
                    "CIRAWFilter's `neutralTemperature` uses the Planckian locus. Luce's RAW Temperature slider is 2000K–12000K."
            )
        ),
        GlossaryTerm(
            id: "white-balance",
            term: "White balance",
            definition: LeveledText(
                simple:
                    "Making sure whites look white under any kind of light. Warm lights get corrected cooler, cool lights warmer.",
                photo:
                    "Neutralizing the color cast of the ambient illuminant so whites look white.",
                expert:
                    "Chromatic adaptation — applying a matrix (often Bradford) to remap a known illuminant's chromaticity to D65 or D50.",
                full:
                    "RAW WB multiplies Bayer R/G/B gains pre-demosaic. Post-process WB uses a Bradford chromatic-adaptation matrix in `TemperatureEffect`."
            )
        ),
        GlossaryTerm(
            id: "clipping-crushing",
            term: "Clipping / crushing",
            definition: LeveledText(
                simple:
                    "Clipping = bright areas going pure white with no detail. Crushing = dark areas going pure black with no detail.",
                photo:
                    "Clipping: highlights exceed max output and flatten to pure white. Crushing: shadows fall below min and flatten to pure black.",
                expert:
                    "Loss of signal when values fall outside the representable range — typically 0 and 1 in normalized linear RGB or at the sensor's full-well and noise-floor.",
                full:
                    "Watch for clipping in Highlights/Whites and crushing in Shadows/Blacks. RAW Exposure and RAW-stage tone tools can recover more than post-process ones because they operate before range quantization."
            )
        ),
        GlossaryTerm(
            id: "chroma-luma",
            term: "Chroma and luma",
            definition: LeveledText(
                simple:
                    "Luma is how bright something is; chroma is how colorful it is. Separating them lets the app treat color and brightness differently.",
                photo:
                    "Luma = brightness channel; chroma = color-difference channels. Noise reduction often splits luminance vs chrominance because they behave differently.",
                expert:
                    "Separation of image signal into intensity (Y) and color-difference components (Cb, Cr) — basis for color noise reduction, chroma subsampling, and HSL editing.",
                full:
                    "Noise Reduction targets luma (Y) using the DNG noise profile; Color Noise Reduction targets chroma (Cb/Cr). Clarity and Texture also work on luma-biased bands."
            )
        ),
        GlossaryTerm(
            id: "headroom",
            term: "Headroom",
            definition: LeveledText(
                simple:
                    "Extra brightness the camera captured but isn't showing yet — you can pull it back when editing.",
                photo:
                    "The amount of over-range highlight data recorded beyond the rendered output's max value.",
                expert:
                    "Available over-range signal in linear light beyond the display ceiling. Allows highlight recovery and HDR rendering.",
                full:
                    "Apple ProRAW stores significant headroom above SDR white (`sourceHasHDRData == true`). RAW HDR (`CIRAWFilter.extendedDynamicRangeAmount`) exposes more of it; HDR Intensity blends it into the final render."
            )
        ),
        GlossaryTerm(
            id: "draft",
            term: "Draft mode",
            definition: LeveledText(
                simple:
                    "A fast, slightly lower-quality preview used while you're dragging a slider so it feels responsive.",
                photo:
                    "A fast RAW decode path that skips heavy passes while you're interacting with the editor; the full pass runs when you let go.",
                expert:
                    "`CIRAWFilter.isDraftModeEnabled = true` — skips noise reduction, lens correction, and other costly stages for interactive preview.",
                full:
                    "`RAWProcessor.decode(..., draft: true)` sets `filter.isDraftModeEnabled = true` and pre-downscales via `scaleFactor`. The editor session enters draft mode on `onEditingChanged(true)` and commits a full decode on `false`."
            )
        ),
    ]
}

struct GlossaryRow: View {
    let level: GuideLevel
    let term: GlossaryTerm

    @Environment(\.guideRowStyle) private var style

    var body: some View {
        let configuration = GuideRowStyleConfiguration(
            kind: .glossary,
            title: term.term,
            body: term.definition.text(for: level),
            range: nil,
            note: nil
        )
        return AnyView(style.makeBody(configuration: configuration))
    }
}
