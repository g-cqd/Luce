import SwiftUI

// MARK: - Level

/// Explanation depth for the in-app settings knowledge base.
///
/// The user picks
/// one through a segmented control at the top of the sheet; every entry
/// body and glossary term is authored in four parallel variants so the
/// language matches the user's background.
///
/// The choice is persisted in `@AppStorage` so it carries across launches.
enum GuideLevel: String, CaseIterable, Identifiable, Codable, Sendable {
    /// No jargon. Describes what the user will see happening on screen.
    case simple
    /// Everyday photography vocabulary — exposure, highlights, shadows,
    /// white balance. Assumes the user has edited photos before.
    case photo
    /// Full photographer/colorist vocabulary — tone curves, gamut, toe /
    /// shoulder, Bayer, neutral, demosaic. Aimed at pro / enthusiast users.
    case expert
    /// Everything above plus implementation details — `CIRAWFilter`
    /// property names, pipeline stage, numeric ranges, gotchas.
    case full

    var id: String { rawValue }

    /// Short label used in the segmented picker.
    var shortLabel: String {
        switch self {
            case .simple: "Simple"
            case .photo: "Photo"
            case .expert: "Expert"
            case .full: "Full"
        }
    }
}

// MARK: - Sheet

/// In-app knowledge base.
///
/// Describes every setting in the editor and a short
/// glossary of technical terms the longer descriptions use. Content is
/// authored statically here and mirrors the current pipeline in
/// `RAWProcessor` / `ImagePipeline` — keep entries in sync when behaviour
/// changes.
struct SettingsGuideSheet: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("settingsGuideLevel") private var levelRaw: String = GuideLevel.photo.rawValue

    /// Optional level the host (deep link / App Intent) requests for the
    /// initial render. Honored once on appear by overwriting the persisted
    /// preference — the user's later picks then become the new default,
    /// matching the principle "the deep link is a launch hint, not a
    /// permanent override."
    private let initialLevel: GuideLevel?

    init(initialLevel: GuideLevel? = nil) {
        self.initialLevel = initialLevel
    }

    /// Resolved level driving every guide row's text variant.
    ///
    /// Internal
    /// (not `private`) because section bodies live in extension files
    /// under `SettingsGuide/` and read this directly.
    var level: GuideLevel {
        GuideLevel(rawValue: levelRaw) ?? .photo
    }

    var body: some View {
        NavigationStack {
            List {
                levelPickerSection
                previewPipelineSection
                rawSection
                lightSection
                colorSection
                effectsSection
                opticsSection
                filmSection
                glossarySection
            }
            .navigationTitle("Settings Guide")
            #if os(iOS)
                .toolbarTitleDisplayMode(.inline)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                if let initialLevel, initialLevel.rawValue != levelRaw {
                    levelRaw = initialLevel.rawValue
                }
            }
        }
    }

    // MARK: Level picker

    private var levelPickerSection: some View {
        Section {
            Picker(
                "Explanation level",
                selection: Binding(
                    get: { GuideLevel(rawValue: levelRaw) ?? .photo },
                    set: { levelRaw = $0.rawValue }
                )
            ) {
                ForEach(GuideLevel.allCases) { level in
                    Text(level.shortLabel).tag(level)
                }
            }
            .pickerStyle(.segmented)
        } footer: {
            Text(currentLevelBlurb)
        }
    }

    private var currentLevelBlurb: String {
        switch level {
            case .simple: "Plain language — no photography jargon."
            case .photo: "Assumes you're familiar with editing photos."
            case .expert: "Full photographer / colorist vocabulary."
            case .full: "Everything above plus implementation details."
        }
    }

    // Section bodies (previewPipelineSection, rawSection, lightSection,
    // colorSection, effectsSection, opticsSection, filmSection,
    // glossarySection) live in extension files under
    // `Luce/Features/Editor/SettingsGuide/`. Helper types `LeveledText`,
    // `GuideEntry`, `GlossaryTerm`, `GlossaryRow` live in
    // `SettingsGuideTypes.swift` in the same folder.
}
