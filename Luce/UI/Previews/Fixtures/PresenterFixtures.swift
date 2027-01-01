#if DEBUG
    import Foundation

    /// Presenter-level fixtures — deterministic, in-memory presenter instances
    /// wired to fake services so screens and feature components can be previewed
    /// without Metal, Photos, or disk I/O.
    ///
    /// Each fixture returns a fully-constructed presenter that is safe to pass
    /// into a `#Preview` block. The underlying fake services are retained
    /// internally; callers do not need to manage them.
    @MainActor
    enum PresenterFixtures {}

    // MARK: - Export

    @MainActor
    extension PresenterFixtures {
        /// Typical export state — JPEG at default quality, no RAW source, no
        /// in-flight work.
        static func exportPresenter(
            settings: ExportSettings = ExportSettings(),
            capabilities: ExportCapabilities = .empty,
            service: ExportServicing = FakeServices.FakeExportService()
        ) -> ExportPresenter {
            ExportPresenter(
                settings: settings,
                capabilities: capabilities,
                service: service,
                requestProvider: { currentSettings in
                    ExportRequest(
                        image: nil,
                        rawData: nil,
                        snapshot: EditSnapshot.identity,
                        metadata: nil,
                        settings: currentSettings,
                        baseName: "Preview"
                    )
                }
            )
        }

        /// Export presenter whose `onTapExport` will produce an alert (service
        /// throws). Useful for previewing the alert state.
        static func exportPresenterFailing(
            error: any Error = ExportServiceError.missingImage
        ) -> ExportPresenter {
            exportPresenter(service: FakeServices.FakeExportService(error: error))
        }
    }

    // MARK: - Presets

    @MainActor
    extension PresenterFixtures {
        /// In-memory preset presenter. `transferProvider` returns a default
        /// transfer so "Save Preset" is always exercisable in previews;
        /// `onApply` is a no-op.
        static func presetsPresenter(
            service: PresetServicing = FakeServices.FakePresetService()
        ) -> PresetsPresenter {
            PresetsPresenter(
                service: service,
                transferProvider: { PhotoEditTransfer(edit: PhotoEdit()) },
                onApply: { _ in }
            )
        }
    }

    // MARK: - Adjustments

    @MainActor
    extension PresenterFixtures {
        /// Adjustment presenter backed by a fresh EditorSession + UndoController —
        /// identity document, no RAW data. Previews of individual sections should
        /// write starting values onto `presenter.document.parameters` directly
        /// before passing into a section.
        static func adjustmentPresenter() -> AdjustmentPresenter {
            AdjustmentPresenter(
                session: EditorSession(),
                undoController: UndoController()
            )
        }
    }

    // MARK: - Library

    @MainActor
    extension PresenterFixtures {
        /// Library presenter bound to a fresh `PhotoLibraryProvider` for previews.
        /// `onSelect` is a no-op — previews don't exercise the load pipeline.
        ///
        /// Note: `PhotoLibraryProvider` will report `notDetermined` authorization
        /// in previews and the carousel will render empty, which is the correct
        /// preview state (and avoids prompting from a preview host).
        static func libraryPresenter(
            library: PhotoLibraryProvider = PhotoLibraryProvider()
        ) -> LibraryPresenter {
            LibraryPresenter(
                library: library,
                onSelect: { _ in }
            )
        }
    }
#endif
