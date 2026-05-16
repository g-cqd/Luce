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
                        "For RAW and ProRAW files Luce initially shows the embedded JPEG thumbnail stored in the DNG (a camera-ISP-rendered preview) instead of a CIRAWFilter decode of the raw sensor data.",
                    full:
                        "The initial `previewImage` for RAW documents is the JPEG thumbnail extracted via `CGImageSourceCreateThumbnailAtIndex` with `kCGImageSourceCreateThumbnailWithTransform`. This avoids the ~1 GB working-set of a full-resolution CIRAWFilter demosaic on a 48 MP ProRAW, which would otherwise push the process to jetsam on iPhone 15 Pro Max cold-load."
                ),
                note: LeveledText(
                    simple: "So yes, that first preview is the camera's version, not the raw one.",
                    photo:
                        "So yes — the preview is \"already processed\" until you touch a RAW slider, or tap the Fast Preview toolbar button to switch to the real RAW decode.",
                    expert:
                        "So the first preview is not the raw sensor decode. You can force a CIRAWFilter decode through the Fast Preview toolbar toggle, or by adjusting any RAW slider (triggers `redecodeRAW`).",
                    full:
                        "The Fast Preview toolbar toggle swaps `previewImage` between the embedded thumbnail (via `ImageDocument.loadEmbeddedPreview`) and a real `CIRAWFilter` decode (via `redecodeRAW`). `originalImage` is never swapped — export always uses the CIRAWFilter recipe."
                )
            )
            GuideEntry(
                level: level,
                title: "After a RAW slider moves",
                description: LeveledText(
                    simple:
                        "As soon as you drag any slider in the RAW section, the app switches to showing the real raw photo, updated live.",
                    photo:
                        "When you move any RAW slider, the preview is replaced by an actual CIRAWFilter decode using your current settings. Dragging uses a fast draft mode; on release it re-runs at full quality.",
                    expert:
                        "Touching a RAW parameter triggers `redecodeRAW(draft:)`. Draft mode uses `CIRAWFilter.isDraftModeEnabled = true` plus `scaleFactor` to pre-downscale the demosaic, skipping the heavy NR / lens-correction passes for ~3–5× speedup. Release runs non-draft at preview scale.",
                    full:
                        "`AdjustmentPresenter.setRawAdjustmentEditing(true|false)` enters/exits draft mode. While `true`, every RAW parameter mutation debounces a draft `redecodeRAW`; on `false` the session schedules a non-draft redecode. The full-res `originalImage` is a separate lazy CIImage recipe held for export."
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
        } header: {
            Text("Preview Pipeline")
        } footer: {
            Text(
                "Non-RAW formats (HEIC / JPEG / PNG) always use the codec's native thumbnail scaler — there is no embedded-vs-raw distinction for them."
            )
        }
    }
}
