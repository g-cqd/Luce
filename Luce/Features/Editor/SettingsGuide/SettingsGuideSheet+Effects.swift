import SwiftUI

extension SettingsGuideSheet {
    var effectsSection: some View {
        Section {
            GuideEntry(
                level: level,
                title: "Clarity",
                description: LeveledText(
                    simple: "Adds a crisp \"punch\" to mid-sized details in the picture.",
                    photo: "Mid-tone local contrast (unsharp-mask on a large radius).",
                    expert:
                        "Large-radius unsharp mask biased toward mid-tones. Boosts the mid-frequency band of the image.",
                    full:
                        "Implemented as a large-radius Gaussian blur subtracted from the source and re-added with a midtone weight. Range −1 to +1."
                ),
                range: "−1 to +1"
            )
            GuideEntry(
                level: level,
                title: "Texture",
                description: LeveledText(
                    simple: "Enhances very fine details like skin texture, fabric weave, or bark.",
                    photo: "Fine-detail local contrast (unsharp-mask on a small radius).",
                    expert: "Small-radius unsharp mask. Operates on high-frequency detail.",
                    full:
                        "Small-radius Gaussian-based unsharp mask implementation. Complementary to Clarity's larger radius. Range −1 to +1."
                ),
                range: "−1 to +1"
            )
            GuideEntry(
                level: level,
                title: "Halation",
                description: LeveledText(
                    simple: "Adds a warm glow around bright areas, like old film had.",
                    photo:
                        "Enables a warm bloom around bright highlights, mimicking red-sensitive film layers.",
                    expert:
                        "Simulates the halation artifact of analog film — red-channel bloom around highlights caused by light bouncing back through the emulsion.",
                    full:
                        "Toggled by `halationEnabled`. When on, a red-biased Gaussian bloom is composited around highlight regions. Toggle gates the intensity slider."
                )
            )
            GuideEntry(
                level: level,
                title: "Halation Intensity",
                description: LeveledText(
                    simple: "How strong the warm glow is.",
                    photo: "Strength of the halation bloom when Halation is enabled.",
                    expert: "Bloom gain multiplier. Only rendered when `halationEnabled` is true.",
                    full:
                        "Drives the halation effect's amount input. Range 0...1, default 0.3. Hidden in UI when `halationEnabled == false`."
                ),
                range: "0 to 1 — default 0.3"
            )
            GuideEntry(
                level: level,
                title: "Halation Use Depth",
                description: LeveledText(
                    simple:
                        "Limits the warm glow to a chosen distance band — only objects near or far away get the bloom.",
                    photo:
                        "Gates the halation bloom on the disparity channel so the halo only fires inside a chosen depth window.",
                    expert:
                        "Disparity-gated mask multiplies the bloom contribution at composite time. Falls back to legacy ungated behavior when no disparity channel is available.",
                    full:
                        "When on and `EffectContext.depthData?.disparity` is non-nil, the composite kernel multiplies the bloom by `smoothstep(min ± feather, max ± feather, disparity)`. Min/max/feather sliders below are hidden when this is off; values are still preserved."
                ),
                note: LeveledText(
                    simple:
                        "Needs a Portrait-mode photo (or similar) so the app knows what's near or far.",
                    photo:
                        "Requires a depth-bearing asset (Portrait mode, LiDAR capture). Without disparity the gate is a no-op and Halation reverts to its global bloom.",
                    expert:
                        "No AI matte fallback — atmospheric/disparity gating needs a real disparity gradient, not a binary mask.",
                    full:
                        "Resolves disparity via `EffectContext.depthData?.disparity`. When nil, `params.useDepth` stays 0 and the kernel runs the legacy code path bit-for-bit."
                )
            )
            GuideEntry(
                level: level,
                title: "HDR",
                description: LeveledText(
                    simple:
                        "For pictures with extra bright range info, uses it to render a brighter, punchier image on supported screens.",
                    photo:
                        "Enables tone-mapped HDR rendering for source images that carry HDR data. Hidden when the image has no HDR data.",
                    expert:
                        "Engages EDR rendering for images whose gain map or HDR profile extends beyond the SDR ceiling.",
                    full:
                        "Gated by `sourceHasHDRData` at load. When on, the pipeline outputs extended-range values to the Metal compositor."
                )
            )
            GuideEntry(
                level: level,
                title: "HDR Intensity",
                description: LeveledText(
                    simple: "How much of the extra brightness range to use.",
                    photo: "Strength of the HDR render when HDR is enabled.",
                    expert: "Scales the HDR gain map's contribution.",
                    full:
                        "Drives the HDR effect's mix amount. Range 0...1, default 0.5. Hidden when `hdrEnabled == false`."
                ),
                range: "0 to 1 — default 0.5"
            )
            GuideEntry(
                level: level,
                title: "Black & White",
                description: LeveledText(
                    simple:
                        "Turns the picture into black and white while keeping natural-looking brightness.",
                    photo:
                        "Desaturates through a luminance-preserving conversion — not equivalent to dragging Saturation to −1.",
                    expert:
                        "Luminance-preserving monochrome conversion (weighted R/G/B → Y), as opposed to a naive chroma zero.",
                    full:
                        "Drives a dedicated monochrome path in the pipeline that preserves perceived luminance via ITU-R BT.709 weights."
                )
            )

            // MARK: - Cross-Process

            GuideEntry(
                level: level,
                title: "Cross Process",
                description: LeveledText(
                    simple:
                        "The bleached, hyper-saturated 1990s look from putting slide film through the wrong chemistry.",
                    photo:
                        "Simulates E-6 slide film developed in C-41 negative chemistry — bleached highlights, crushed cyan-green shadows, magenta skin, lifted saturation.",
                    expert:
                        "Per-channel `CIColorPolynomial` toe/shoulder shifts plus saturation and contrast boosts. Models the editorial Juergen Teller / Lomography LC-A look in linear extended Display-P3.",
                    full:
                        "Three-stage pipeline merged into the upstream Tone composite pass: per-channel polynomial (`shadowBias` + `highlightBias`), `CIColorControls` saturation/contrast lift, gentle global S-curve. Wet/dry blended by `crossProcess`."
                )
            )
            GuideEntry(
                level: level,
                title: "Cross-Process Intensity",
                description: LeveledText(
                    simple: "How strong the cross-process look is.",
                    photo: "Wet/dry blend between the original and the full cross-process grade.",
                    expert:
                        "`mix(original, processed, intensity)` via `CIFilter.sourceOverCompositing` on an alpha-modulated copy.",
                    full: "Drives `CrossProcessEffect`'s blend. Range 0...1."
                ),
                range: "0 to 1"
            )
            GuideEntry(
                level: level,
                title: "Cross-Process Saturation Boost",
                description: LeveledText(
                    simple: "How much extra punch the colors get on top of the chemical-shift look.",
                    photo: "Multiplier on saturation applied after the polynomial shift.",
                    expert: "Final `CIColorControls.saturation = 1 + 0.5 · saturationBoost · intensity`.",
                    full:
                        "Modulates the second stage of the cross-process chain. Range 0...1, default ≈ 0.5."
                ),
                range: "0 to 1"
            )

            // MARK: - Shoulder Rolloff

            GuideEntry(
                level: level,
                title: "Shoulder Rolloff",
                description: LeveledText(
                    simple:
                        "Smooths how bright areas reach white — instead of suddenly clipping, they fade gracefully like film.",
                    photo:
                        "Compresses highlights with a long gentle shoulder, the signature behavior of color negative film (Portra, Fuji 400H) versus digital's hard clip.",
                    expert:
                        "Five-point `CIToneCurve` shoulder anchored by `kneePoint` and `shoulderStrength`. Adds an optional warm tint near the ceiling via a luma-masked `CIColorMatrix`. Single biggest contributor to the filmic-vs-video distinction.",
                    full:
                        "Pure Core Image, lives inside the upstream Tone composite pass so it shares one `ciContext.render`. Identity below the knee; above it bends smoothly toward a sub-1.0 ceiling with strength scaled by intensity."
                )
            )
            GuideEntry(
                level: level,
                title: "Shoulder Intensity",
                description: LeveledText(
                    simple: "How aggressively bright tones get the film-style rolloff.",
                    photo: "Master strength of the shoulder compression and warm tint.",
                    expert:
                        "Folds into the spline's strength term and the warm-tint mask coverage — single slider drives the whole effect.",
                    full: "Drives `ShoulderRolloffEffect.intensity`. Range 0...1."
                ),
                range: "0 to 1"
            )
            GuideEntry(
                level: level,
                title: "Shoulder Knee Point",
                description: LeveledText(
                    simple: "Where on the brightness scale the soft fade begins.",
                    photo:
                        "Linear-light luma where the curve breaks from identity into the rolloff shoulder.",
                    expert:
                        "Anchor x-coordinate for the shoulder spline. 0.60 linear ≈ 0.78 sRGB-gamma, where negative film historically begins compressing.",
                    full: "Clipped 0.3...0.8, default 0.6."
                ),
                range: "0.3 to 0.8 — default 0.6"
            )
            GuideEntry(
                level: level,
                title: "Shoulder Warmth",
                description: LeveledText(
                    simple: "How much warm color creeps into the brightest areas (like Portra's amber highlights).",
                    photo:
                        "Strength of the amber tint applied to the shoulder region only — shadows and midtones are untouched.",
                    expert:
                        "Coverage of the luma-masked `CIColorMatrix` warm tint multiplier `(1.05, 0.97, 0.92)` ≈ +300 K Kelvin shift at full strength.",
                    full: "Range 0...1, default 0.3. Mask is a smoothstep around the knee."
                ),
                range: "0 to 1 — default 0.3"
            )

            // MARK: - Quick Bokeh

            GuideEntry(
                level: level,
                title: "Quick Bokeh",
                description: LeveledText(
                    simple:
                        "A fast portrait-style background blur powered by your photo's depth data.",
                    photo:
                        "Apple's `CIDepthBlurEffect` wrapper — fast SDOF for assets that carry captured depth.",
                    expert:
                        "Wraps Apple's `CIDepthBlurEffect` via the `CIFilter(name:)` constructor; binds `disparity`, `matte`/`hair`/`glasses` mattes, `inputAperture`, and a `focusRect` derived from the tap focus point.",
                    full:
                        "Standalone `ImageEffect` (not joined to the Tone composite) so the depth-blur cost only fires when active. Cost shape mirrors Apple's filter; intensity alpha-blends back over the input."
                ),
                note: LeveledText(
                    simple:
                        "Needs a Portrait-mode photo, or enable the app-wide AI Depth Fallback setting to synthesise a subject mask.",
                    photo:
                        "Requires a captured depth/matte channel. When the asset has neither, the app-wide AI Depth Fallback setting lets Vision synthesise a single-subject mask at install time so QuickBokeh can run on any photo.",
                    expert:
                        "Snapshot-only `isActive` — the runtime depth check (`context.depthData?.disparity != nil` OR `context.depthData?.matte != nil`) is enforced in `apply`.",
                    full:
                        "Without any usable depth channel `apply` returns the input unchanged. The Vision matte is resolved upstream by `EditorSession` and arrives on `context.depthData.matte`; this effect does not call `DepthFallback` itself."
                )
            )
            GuideEntry(
                level: level,
                title: "Quick Bokeh Aperture",
                description: LeveledText(
                    simple: "How wide open the virtual lens is — wider means more blurred background.",
                    photo:
                        "Slider position in 0...1 UI space. Mapped to `inputAperture = 22 × (1 − slider)` so 0 ≈ f/22 (deep DoF) and 1 ≈ f/0 (maximum blur).",
                    expert:
                        "Inverted remap of the underlying filter's f-stop axis so the UI reads as 'more aperture = more bokeh'.",
                    full: "Range 0...1. Drives `QuickBokehParams.aperture` post-remap."
                ),
                range: "0 to 1"
            )
            GuideEntry(
                level: level,
                title: "Quick Bokeh Use Depth",
                description: LeveledText(
                    simple: "Turns the background blur on or off.",
                    photo:
                        "Master toggle gating the depth-blur dispatch. When off the effect is fully inert.",
                    expert:
                        "Drives both `isActive` and `params.useDepth`. The pipeline pays nothing when this is off.",
                    full:
                        "`isActive` requires `quickBokehEnabled && quickBokeh > 0 && quickBokehUseDepth`."
                )
            )

            // MARK: - Aperture

            GuideEntry(
                level: level,
                title: "Aperture",
                description: LeveledText(
                    simple:
                        "A detailed background blur where you can pick the shape of the out-of-focus highlights — circles, hexagons, even swirly vintage looks.",
                    photo:
                        "HDR-correct, depth-aware variable-radius defocus with six selectable bokeh shapes.",
                    expert:
                        "Per-pixel CoC from disparity (`coc = aperture · |disparity − focus| / range`, capped). Gather kernel weights samples by `BokehShape` mask in linear-light P3 with a highlight-boost gain that sculpts specular pinpoints.",
                    full:
                        "Five-stage Metal chain (CoC → premultiply → gather → composite → wet/dry). Up to 64 px radius per pixel; gather budget bounded by `maxRadius`. Six `BokehShape` cases — see below."
                ),
                note: LeveledText(
                    simple: "Needs a Portrait-mode photo (or similar) so the app knows what's in focus.",
                    photo: "Requires a depth-bearing asset. No graceful gradient fallback — depth is mandatory.",
                    expert: "`apply` early-exits if `context.depthData?.disparity` is nil.",
                    full:
                        "Vision AI matte is insufficient (binary mask gives posterised bokeh); only true disparity is used."
                )
            )
            GuideEntry(
                level: level,
                title: "Aperture Intensity",
                description: LeveledText(
                    simple: "Master strength of the depth-based blur.",
                    photo: "Wet/dry composite — blurred result mixed in by `intensity × cocMask`.",
                    expert: "Composite gain on the gather output relative to the sharp input.",
                    full: "Range 0...1. Drives `ApertureParams.intensity`."
                ),
                range: "0 to 1"
            )
            GuideEntry(
                level: level,
                title: "Aperture Value",
                description: LeveledText(
                    simple: "How wide the lens opens — bigger value, more blur on the background.",
                    photo:
                        "Scales the per-pixel CoC radius from the focus plane outward. Larger ≈ wider aperture ≈ shallower DoF.",
                    expert: "Slope coefficient in the CoC equation; capped per pixel by `maxRadius`.",
                    full: "Range 0...1. Final radius is also bounded by `imageDiagonal`-relative scaling."
                ),
                range: "0 to 1"
            )
            GuideEntry(
                level: level,
                title: "Aperture Shape",
                description: LeveledText(
                    simple:
                        "Picks the bokeh \"signature\" — clean circles, classic vintage hexagons, the dreamy donut of mirror lenses, or a swirly Petzval vortex.",
                    photo:
                        "Selects the aperture mask shape: Circular (modern STF), Hexagonal (6-blade SLR iris), Octagonal (8-blade modern prime), Cat-Eye (mechanical vignetting), Annular (mirror reflex donut), or Swirly (Petzval/Helios vortex).",
                    expert:
                        "Drives the `BokehShape` mask used to weight gather taps. Swirly additionally rotates the tap directions around the image centre by `swirlAmount`.",
                    full:
                        "Raw value of `BokehShape` enum: `.circular = 0`, `.hexagonal = 1`, `.octagonal = 2`, `.catEye = 3`, `.annular = 4`, `.swirly = 5`. Kernel switches on the raw value."
                )
            )
            GuideEntry(
                level: level,
                title: "Aperture Highlight Boost",
                description: LeveledText(
                    simple: "Makes bright lights in the blur look like glowing dots — the classic bokeh \"sparkle\".",
                    photo:
                        "Multiplier on clipped-luma samples before the gather sum — pushes specular highlights into bright pinpoint bokeh discs.",
                    expert:
                        "Linear-light HDR multiplier in the premultiply pass. The look that distinguishes 'bokeh' from mere 'blur'.",
                    full: "Range 0...4. Clipping happens implicitly on the rgba16Float composite."
                ),
                range: "0 to 4"
            )

            // MARK: - Subject Isolation

            GuideEntry(
                level: level,
                title: "Subject Isolation",
                description: LeveledText(
                    simple:
                        "Treats the person (or main subject) differently from the background — for example, make them pop with extra color while muting the rest.",
                    photo:
                        "Matte-driven grading: applies saturation, exposure, and hue rotations independently to the subject and the background regions of the frame.",
                    expert:
                        "Reads the portrait-effects matte from `EffectContext.depthData?.matte` (or Vision-synthesised fallback) and applies per-region HSV grade. Hue rotations are HSV-space, not HSL, to keep saturation-1.0 primaries stable.",
                    full:
                        "Single Metal pass. `intensity` wet/dry-blends back to the input. `invert` (Float ≥ 0.5) swaps subject vs background classification."
                ),
                note: LeveledText(
                    simple:
                        "Works best with a Portrait-mode photo. Enable the app-wide AI Depth Fallback setting to detect the subject automatically on photos without captured depth.",
                    photo:
                        "Uses the captured portrait-effects matte when present; otherwise the app-wide AI Depth Fallback setting lets Vision synthesise a single-subject matte at install time.",
                    expert:
                        "`apply` reads `context.depthData?.matte` directly; matte resolution (captured vs Vision-synthesised) happens upstream in `EditorSession`. Without any matte, `apply` returns input unchanged.",
                    full:
                        "The app-wide `AppSettings.allowDepthAIFallback` toggle controls whether `EditorSession` runs `DepthFallback.synthesizeMatte` at install time. Synthesis is one-shot per photo; subsequent slider ticks consume the cached matte."
                )
            )
            GuideEntry(
                level: level,
                title: "Subject Saturation",
                description: LeveledText(
                    simple: "How vivid the subject's colors are.",
                    photo:
                        "Additive saturation delta applied inside the matte. 0 is identity; +1 doubles, −1 desaturates fully.",
                    expert: "Applied as an HSV S-channel offset over the matte region.",
                    full: "Range −1 to +1."
                ),
                range: "−1 to +1"
            )
            GuideEntry(
                level: level,
                title: "Background Saturation",
                description: LeveledText(
                    simple: "How vivid the background's colors are. Pull left to mute the surroundings.",
                    photo:
                        "Additive saturation delta applied outside the matte. Default ≈ −0.5 for a natural 'subject pop' preset.",
                    expert: "Mirrors `subjectSaturation` but inverted by the matte.",
                    full: "Range −1 to +1."
                ),
                range: "−1 to +1"
            )
            GuideEntry(
                level: level,
                title: "Subject Isolation Invert",
                description: LeveledText(
                    simple: "Swaps which side is subject and which is background.",
                    photo:
                        "Inverts the matte so the 'subject' settings apply to what was the background and vice versa.",
                    expert:
                        "Stored as `Float ≥ 0.5 == true` to keep the param struct trivially `BitwiseCopyable`.",
                    full: "0 or 1. Threshold in the kernel at 0.5."
                )
            )

            // MARK: - Depth Atmosphere

            GuideEntry(
                level: level,
                title: "Depth Atmosphere",
                description: LeveledText(
                    simple:
                        "Adds a soft fog or haze that grows in the distance — closer things stay clear, far things fade.",
                    photo:
                        "Beer-Lambert atmospheric extinction driven by disparity — distant pixels lerp toward a haze color with exponential falloff.",
                    expert:
                        "Per-pixel `mix(rgb, hazeColor, 1 − exp(−density · t))` where `t` is a smoothstep over the `nearDisparity`/`farDisparity` window. Models a homogeneous participating medium.",
                    full:
                        "Single Metal kernel that binds the disparity texture as a second input. Requires a real disparity channel — Vision AI matte degenerates to a binary tint and isn't honoured."
                ),
                note: LeveledText(
                    simple: "Needs a Portrait-mode (or LiDAR) photo. Doesn't fall back to AI detection.",
                    photo: "Requires captured disparity. No AI fallback by design.",
                    expert: "Binary mattes produce posterised halos, not the depth-graded wash the effect promises.",
                    full:
                        "`isActive` requires `depthAtmosphereEnabled && depthAtmosphere > 0 && depthAtmosphereUseDepth`; `apply` early-exits without disparity."
                )
            )
            GuideEntry(
                level: level,
                title: "Depth Atmosphere Density",
                description: LeveledText(
                    simple: "How thick the fog is. Higher numbers make everything misty faster.",
                    photo:
                        "Beer-Lambert extinction coefficient. Higher values let haze accumulate faster, so even mid-distance objects look milky.",
                    expert: "The `density` in `1 − exp(−density · t)`. Larger means earlier saturation.",
                    full: "Range 0...10."
                ),
                range: "0 to 10"
            )
            GuideEntry(
                level: level,
                title: "Depth Atmosphere Haze Color",
                description: LeveledText(
                    simple: "What color the haze fades toward — cool morning fog or warm afternoon dust.",
                    photo:
                        "Linear-light extended P3 RGB the distance lerps toward. Default ≈ cool morning white; warm haze pushes toward amber.",
                    expert:
                        "Target colour of the lerp. Linear-light means physically correct extinction even at high densities.",
                    full: "SIMD3<Float> RGB. Pre-multiplied with intensity inside the kernel."
                )
            )

            // MARK: - Tilt-Shift

            GuideEntry(
                level: level,
                title: "Tilt-Shift",
                description: LeveledText(
                    simple:
                        "The miniature \"toy diorama\" look — a horizontal stripe stays sharp while everything above and below blurs.",
                    photo:
                        "Gradient-band defocus simulating a tilted view-camera focus plane. Optionally blends with real depth for scene-aware diorama looks.",
                    expert:
                        "Variable-radius Gaussian gated by a smoothstep gradient mask defined by `focusBandY`, `bandWidth`, `transitionWidth`, `tiltAngle`. With `useDepth` and disparity present, the mask is blended with a depth-DoF mask centred on `focusDisparity`.",
                    full:
                        "Four-kernel pipeline: compute mask (R16F) → blur H → blur V → composite. 16 jittered taps per pixel; `MAX_RADIUS = 64`. Pure gradient when depth is absent."
                )
            )
            GuideEntry(
                level: level,
                title: "Tilt-Shift Intensity",
                description: LeveledText(
                    simple: "How strong the diorama blur is overall.",
                    photo: "Master wet/dry blend on the composite.",
                    expert: "Scales the final mix; pipeline short-circuits via `isActive` long before it matters.",
                    full: "Range 0...1."
                ),
                range: "0 to 1"
            )
            GuideEntry(
                level: level,
                title: "Tilt-Shift Focus Band Y",
                description: LeveledText(
                    simple: "Where the sharp stripe sits, top to bottom.",
                    photo:
                        "Normalised Y coordinate of the focus band centre. 0 = top, 1 = bottom; default 0.5 places it across the horizon.",
                    expert: "Centre of the gradient mask in image UV space.",
                    full: "Range 0...1, default 0.5."
                ),
                range: "0 to 1 — default 0.5"
            )
            GuideEntry(
                level: level,
                title: "Tilt-Shift Tilt Angle",
                description: LeveledText(
                    simple: "Lets you rotate the sharp stripe diagonally.",
                    photo:
                        "Band rotation in degrees. Positive values tilt counter-clockwise, mimicking a swung view-camera front standard.",
                    expert: "Stored in degrees so persisted snapshots stay readable; converted to radians in-kernel.",
                    full: "Range −90 to +90."
                ),
                range: "−90 to +90 degrees"
            )
            GuideEntry(
                level: level,
                title: "Tilt-Shift Max Blur Radius",
                description: LeveledText(
                    simple: "How blurry the out-of-focus parts can get.",
                    photo: "Maximum Gaussian blur radius applied in fully defocused regions.",
                    expert: "Per-pixel kernel size cap; clamped by `MAX_RADIUS = 64` in-shader.",
                    full: "In pixels. Pick relative to working resolution."
                )
            )

            // MARK: - Sabattier

            GuideEntry(
                level: level,
                title: "Sabattier",
                description: LeveledText(
                    simple:
                        "Partly inverts the bright areas of the picture and adds thin glowing outlines — Man Ray's darkroom trick.",
                    photo:
                        "Pseudo-solarisation: tone reversal above a luminance threshold, with bright Mackie lines along developer-boundary edges.",
                    expert:
                        "Models partial re-exposure of a developing silver print. Tones past `reverseThreshold` lerp toward their inverse by `reverseStrength`; edges past `edgeThreshold` get an additive bright contour from a central-difference luminance gradient.",
                    full:
                        "Two-kernel Metal pipeline: `sabattier_edges` writes an R16Float gradient mask, `sabattier_composite` applies the reversal and Mackie lines before wet/dry blending by `intensity`."
                )
            )
            GuideEntry(
                level: level,
                title: "Sabattier Intensity",
                description: LeveledText(
                    simple: "How strong the solarised look is.",
                    photo: "Wet/dry blend between input and the Sabattier-processed output.",
                    expert: "`mix(input, processed, intensity)` deterministic dissolve.",
                    full: "Range 0...1."
                ),
                range: "0 to 1"
            )
            GuideEntry(
                level: level,
                title: "Sabattier Reverse Threshold",
                description: LeveledText(
                    simple: "Which brightness level starts getting inverted. Lower means more of the picture flips.",
                    photo:
                        "Luminance where tone reversal begins ramping in. Shadows below this stay untouched.",
                    expert:
                        "Smoothstep band of width +0.1 starts here; soft transition avoids posterisation.",
                    full: "Range 0.4...0.9, default 0.6 — mirrors Man Ray's typical re-fog point."
                ),
                range: "0.4 to 0.9 — default 0.6"
            )
            GuideEntry(
                level: level,
                title: "Sabattier Edge Boost",
                description: LeveledText(
                    simple: "How bright the thin outlines around shapes are.",
                    photo: "Multiplier on the Mackie-line contour added at developer-boundary gradients.",
                    expert:
                        "Scales the additive luminance contribution from the edge mask. 0 disables outlines; 2 is a heavy chalk-stroke look.",
                    full: "Range 0...2."
                ),
                range: "0 to 2"
            )

            // MARK: - Reticulation

            GuideEntry(
                level: level,
                title: "Reticulation",
                description: LeveledText(
                    simple:
                        "Adds a dried-mud-flat texture across the picture, like cracked old film emulsion.",
                    photo:
                        "Voronoi crackle pattern simulating the network of cracks that opens across film emulsion under abrupt development temperature shifts.",
                    expert:
                        "3×3-neighbourhood Voronoi distance evaluation per pixel. Boundary band `d_second − d_min` drives both a darkening factor and a finite-difference bump-emboss displacement of the input sample.",
                    full:
                        "Single compute pass with hashed feature points. Characteristic of older Tri-X / Plus-X / Foma stocks and alt-process workflows."
                )
            )
            GuideEntry(
                level: level,
                title: "Reticulation Intensity",
                description: LeveledText(
                    simple: "How visible the cracks are.",
                    photo: "Master opacity of the crackle composite.",
                    expert: "Wet/dry gain on both the dark ridges and the emboss displacement.",
                    full: "Range 0...1."
                ),
                range: "0 to 1"
            )
            GuideEntry(
                level: level,
                title: "Reticulation Cell Size",
                description: LeveledText(
                    simple: "How big the cracked-mud pieces are.",
                    photo:
                        "Voronoi cell size relative to the image diagonal. Smaller = denser fine crackle; larger = wider river-bed cells.",
                    expert: "Scales the hashed feature-point grid; resolution-independent via `imageDiagonal`.",
                    full: "Range 0.005...0.1, default 0.02."
                ),
                range: "0.005 to 0.1 — default 0.02"
            )
            GuideEntry(
                level: level,
                title: "Reticulation Dark Amount",
                description: LeveledText(
                    simple: "How dark the cracks themselves are.",
                    photo: "How much the ridge band darkens the pixel — mimics absorption by the cracked emulsion.",
                    expert: "Multiplier on the edge mask before subtractive composite.",
                    full: "Range 0...1, default 0.4."
                ),
                range: "0 to 1 — default 0.4"
            )

            // MARK: - Newton Rings

            GuideEntry(
                level: level,
                title: "Newton Rings",
                description: LeveledText(
                    simple:
                        "Adds the oil-slick rainbow circles that appear when film touches the scanner glass.",
                    photo:
                        "Thin-film interference simulation — concentric oil-slick rainbow rings restricted to flat scan regions (skies, paper, walls).",
                    expert:
                        "Radial distance → cycle phase via `ringSpacing` → HSV hue → RGB, desaturated by `1 − ringStrength`. A cheap 4-tap variance estimate gates the rings to flat regions.",
                    full:
                        "Single Metal kernel. Ring spacing is cycles per image diagonal, so frequency stays consistent across preview and export."
                )
            )
            GuideEntry(
                level: level,
                title: "Newton Rings Intensity",
                description: LeveledText(
                    simple: "How strong the rainbow ring effect is.",
                    photo: "Master opacity multiplier applied to the ring composite.",
                    expert: "Wet/dry gain over the flat-region masked composite.",
                    full: "Range 0...1."
                ),
                range: "0 to 1"
            )
            GuideEntry(
                level: level,
                title: "Newton Rings Spacing",
                description: LeveledText(
                    simple: "How tightly packed the rings are.",
                    photo:
                        "Cycles per image diagonal. 0.08 gives about a dozen visible rings on a typical frame; higher values pack them tighter.",
                    expert: "Frequency input to the phase computation; resolution-independent.",
                    full: "Range 0.01...0.5, default 0.08."
                ),
                range: "0.01 to 0.5 — default 0.08"
            )
            GuideEntry(
                level: level,
                title: "Newton Rings Flat Region Sensitivity",
                description: LeveledText(
                    simple:
                        "How easily the rings appear over textured areas. Lower keeps them in skies and walls only.",
                    photo:
                        "Higher values let rings appear on more textured regions; lower restricts them to nearly uniform tones.",
                    expert: "Shifts the local-variance threshold used as a flat-region mask.",
                    full: "Range 0...1."
                ),
                range: "0 to 1"
            )

            // MARK: - IR Aerochrome

            GuideEntry(
                level: level,
                title: "IR Aerochrome",
                description: LeveledText(
                    simple:
                        "The dreamy false-color infrared look — green leaves turn glowing pink, blue skies go pale cyan.",
                    photo:
                        "Simulates Kodak Aerochrome / EIR (1942-2009) false-colour infrared film: pink foliage, pastel cyan skies, warm-pink skin from the IR-spectrum swap.",
                    expert:
                        "Three masks per pixel — NDVI-like foliage detector (green-excess ratio), sky detector (`B − max(R, G)`), warm/skin detector (`R − 0.5·(G+B)`). Each drives a lerp toward a fixed anchor in linear extended Display-P3.",
                    full:
                        "Single Metal kernel. The 'green is IR' substitution exploits chlorophyll's reflectance in both green and near-IR — physically a different photon path but visually indistinguishable from chemical Aerochrome."
                )
            )
            GuideEntry(
                level: level,
                title: "IR Aerochrome Intensity",
                description: LeveledText(
                    simple: "Master strength of the infrared-film look.",
                    photo: "Wet/dry blend between original and false-colour grade.",
                    expert: "Final `mix` weight after all three anchors have contributed.",
                    full: "Range 0...1."
                ),
                range: "0 to 1"
            )
            GuideEntry(
                level: level,
                title: "IR Aerochrome Foliage Strength",
                description: LeveledText(
                    simple: "How vividly pink the trees and grass turn.",
                    photo:
                        "Weight on the foliage detector. 0 disables the pink-foliage anchor; 1 is the canonical Aerochrome summer; >1 over-drives toward saturated pink.",
                    expert: "Lerp multiplier toward the pink-red anchor inside the NDVI mask.",
                    full: "Range 0...2."
                ),
                range: "0 to 2"
            )
            GuideEntry(
                level: level,
                title: "IR Aerochrome Sky Strength",
                description: LeveledText(
                    simple: "How pastel-cyan the sky becomes.",
                    photo:
                        "Weight on the sky detector. Default 0.7 keeps deep blue skies leaning cyan-pastel — the 'yellow #12 filter' canonical look.",
                    expert: "Lerp multiplier toward the cyan anchor inside the `B − max(R,G)` mask.",
                    full: "Range 0...2, default 0.7."
                ),
                range: "0 to 2 — default 0.7"
            )

            // MARK: - Frames

            GuideEntry(
                level: level,
                title: "Polaroid Border",
                description: LeveledText(
                    simple:
                        "Wraps the photo in the classic Polaroid frame — slim top, thick \"write here\" bottom.",
                    photo:
                        "SX-70 asymmetric paper border. Geometry per the Polaroid SX-70 production data sheet: 2.5 % top, 26.0 % bottom, 5.4 % sides.",
                    expert:
                        "Two-pass Frame: `polaroid_fill_border` paints the canvas with the paper colour, then `polaroid_blit_image` overwrites the image-area rectangle. Aspect multiplier `(1.122, 1.412)`.",
                    full:
                        "Border colour interpolates between unaged `(0.95, 0.94, 0.91)` and aged sepia `(0.86, 0.78, 0.62)` by `agedness`. Linear-light P3."
                )
            )
            GuideEntry(
                level: level,
                title: "Polaroid Border Agedness",
                description: LeveledText(
                    simple: "How yellowed and aged the border paper looks.",
                    photo: "Blends the border from fresh-paper white toward warm aged-sepia.",
                    expert: "Lerp `mix(baseColor, agedColor, agedness)` in linear P3.",
                    full: "Range 0...1. Clamped in `makeParameters`."
                ),
                range: "0 to 1"
            )
            GuideEntry(
                level: level,
                title: "Sprocket Holes",
                description: LeveledText(
                    simple:
                        "Extends the photo above and below with rows of film sprocket holes — the lomography \"raw 35mm\" look.",
                    photo:
                        "Extended 35 mm-in-medium-format frame revealing the film perforations on top and bottom bands.",
                    expert:
                        "Single-kernel Frame. Procedural rounded-rectangle SDF for each hole; central image band samples the input with vertical offset. Aspect multiplier `(1.0, 1.083)`.",
                    full:
                        "Hole geometry in normalised output-space: band height 4.16 %, hole height 80 % of band, hole width 1.32 %, spacing 2.4 %. Real-35mm KS-1870 proportions."
                )
            )
            GuideEntry(
                level: level,
                title: "Sprocket Holes Intensity",
                description: LeveledText(
                    simple: "How dark and visible the sprocket holes are.",
                    photo: "Overall darkness of the holes (1 = pure black, 0 = same as film base).",
                    expert: "Master opacity multiplier on the hole SDF inside the sprocket bands.",
                    full: "Range 0...1."
                ),
                range: "0 to 1"
            )
        } header: {
            Text("Effects")
        }
    }
}
