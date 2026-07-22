import SwiftUI

extension SettingsGuideSheet {
    var previewPipelineSection: some View {
        Section {
            GuideEntry(
                level: level,
                title: "Initial preview",
                description: LeveledText(
                    simple:
                        "When you open a RAW photo, the first thing you see is the small picture your phone saved alongside the real photo data. It's like a quick snapshot preview — fast, but not the actual raw photo yet.",
                    photo:
                        "For RAW and ProRAW files the first image shown is the camera-supplied embedded JPEG. It's already been processed by the camera, but it loads instantly and looks nearly identical at fit-to-view zoom.",
                    expert:
                        "For RAW and ProRAW files Luce initially shows the embedded JPEG thumbnail stored in the DNG (a camera-ISP-rendered preview) while the native DNG source is prepared once for Metal.",
                    full:
                        "The initial `previewImage` for RAW documents is the JPEG thumbnail extracted via `CGImageSourceCreateThumbnailAtIndex` with orientation baked in. Supported DNG sensor samples are parsed and uploaded once; the CPU sample array is then released. Unsupported metadata remains on the compatibility decoder."
                ),
                note: LeveledText(
                    simple: "So yes, that first preview is the camera's version, not the raw one.",
                    photo:
                        "So yes — the preview is \"already processed\" until you touch a RAW slider, or tap the Fast Preview toolbar button to switch to the real RAW decode.",
                    expert:
                        "So the first preview is not the raw sensor decode. The Fast Preview toggle or a RAW adjustment asks `RAWRenderRouter` for a native render and falls back explicitly when the file or setting is not supported yet.",
                    full:
                        "`ImageDocument.loadEmbeddedPreview` restores the thumbnail. The developed path stores a completed `SendableMetalTexture` and feeds it directly to `ProcessingCoordinator`; the lazy CI recipe remains only for migration rollback and the current HQ-ROI path. Supported full-resolution exports start from `MetalRAWEngine.renderFullResolution`."
                )
            )
            GuideEntry(
                level: level,
                title: "After a RAW slider moves",
                description: LeveledText(
                    simple:
                        "As soon as you drag any slider in the RAW section, the app switches to showing the real raw photo, updated live.",
                    photo:
                        "When you move a RAW slider, the preview is demosaiced and developed directly in Metal at the canvas's physical pixel size. Every develop control renders natively; only a custom white balance on a file that carries no white-balance model (e.g. a linearized DNG) uses the compatibility decoder.",
                    expert:
                        "`RAWRenderRouter.plan(for:supportsNativeWhiteBalance:)` routes DNG metadata and every develop control — exposure, boost and shadow boost, contrast, local tone map, luminance and color noise reduction, moiré, sharpness/detail, lens vignette, gamut mapping, highlight recovery, shadow bias, EDR, and white balance — to `MetalRAWEngine.renderPreview`. The only remaining compatibility fallback is a custom white balance on a source without a `RAWWhiteBalanceModel`.",
                    full:
                        "`AdjustmentPresenter.setRawAdjustmentEditing(true|false)` still drives latest-wins debounce. `EditorSession` passes the measured canvas pixel bounds to the native engine, restarts the Metal effect graph from the resulting texture, and re-renders after rotations/fullscreen changes. Export independently renders the prepared asset at full cropped resolution."
                )
            )
            GuideEntry(
                level: level,
                title: "After zoom",
                description: LeveledText(
                    simple:
                        "When you pinch to zoom in closely, the app re-renders just that area at full quality so you can inspect fine detail.",
                    photo:
                        "Above about 1.2× zoom a high-quality full-resolution crop is rendered through the same pipeline used for export and overlaid on the preview.",
                    expert:
                        "`HQPreviewRenderer` runs the full Metal effect chain on a viewport-sized ROI of the full-resolution source, then cross-fades the result on top of the low-res preview.",
                    full:
                        "`EditorPresenter.updateHQViewport(normalizedRect:pixelSize:)` drives the HQ overlay. It renders a crop of `document.originalImage` (the full-res recipe) through `ImagePipeline.defaultEffects()` at the on-screen pixel size, matching what `Export` would produce."
                )
            )
            GuideEntry(
                level: level,
                title: "AI Depth Fallback",
                description: LeveledText(
                    simple:
                        "Lets the app figure out where the subject is on photos without real depth data, so depth effects can still work.",
                    photo:
                        "Portrait-mode photos carry captured depth that powers the depth-aware effects. Other photos normally leave those effects inactive. Turning this setting on runs an on-device subject detector when a photo opens and produces a fallback mask, so effects like **Subject Isolation** and **Quick Bokeh** apply on any photo.",
                    expert:
                        "Toggles `AppSettings.allowDepthAIFallback`. When on and the asset lacks both captured disparity and the portrait-effects matte, `EditorSession.loadDepthDataForCurrentDocument` runs `VNGenerateForegroundInstanceMaskRequest` once at install and exposes the synthesised matte via `EffectContext.depthData?.matte`.",
                    full:
                        "Default off. Synthesis is one-shot per photo (cached); subsequent slider ticks consume the cached matte. Effects needing a true disparity *gradient* (`ApertureEffect` variable-radius CoC, `DepthAtmosphereEffect` Beer-Lambert extinction) cannot use the binary matte and stay inactive. Effects that consume a matte directly (`SubjectIsolationEffect`, `QuickBokehEffect`) work fully."
                ),
                note: LeveledText(
                    simple:
                        "First time you use a depth effect on a normal photo, there's a small delay while the app inspects it.",
                    photo:
                        "First use on a non-Portrait photo adds ~100–300 ms of latency while Vision detects the subject. After that, toggling effects on and off is instant.",
                    expert:
                        "Vision request cost is paid once per `EditorSession.install`. The synthesised matte stays in `currentDepthData` for the life of the document. Off by default to avoid implicit on-device ML behaviour surprising the user.",
                    full:
                        "Setting is reachable via `UserDefaults` key `settings.depth.allowAIFallback` until a dedicated Settings screen ships. The synthesised matte is binary by construction — there is no synthetic disparity gradient and no path to recover one from a single RGB image without depth estimation, which Luce does not bundle."
                )
            )
        } header: {
            Text("Preview Pipeline")
        } footer: {
            Text(
                "Non-RAW formats (HEIC / JPEG / PNG) always use the codec's native thumbnail scaler — there is no embedded-vs-raw distinction for them."
            )
        }
    }
}
