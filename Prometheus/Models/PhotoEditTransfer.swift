import Foundation

nonisolated struct PhotoEditTransfer: Sendable, Equatable, Codable {
    var edit: PhotoEdit

    init(edit: PhotoEdit) {
        self.edit = edit
    }

    @MainActor
    func filtered(for capabilities: PhotoCapabilities) -> PhotoEdit {
        let parameters = EditParameters()
        edit.apply(to: parameters)
        parameters.configureSourceTemperature(edit.snapshot.sourceTemperature)
        parameters.configureSourceHDR(edit.snapshot.sourceHasHDRData)

        if !capabilities.supportsRAWDevelopment {
            parameters.rawExposure = EditParameters.defaultRawExposure
            parameters.rawTemperatureEnabled = false
            parameters.rawTemperature = EditParameters.defaultRawTemperature
            parameters.rawTint = EditParameters.defaultRawTint
            parameters.rawNoiseReduction = EditParameters.defaultRawNoiseReduction
            parameters.rawSharpness = EditParameters.defaultRawSharpness
            parameters.rawLocalToneMap = EditParameters.defaultRawLocalToneMap
        }

        if !capabilities.supportsProRAWProcessing {
            parameters.proRAWEnabled = false
        }

        if !capabilities.supportsHDRAdjustments {
            parameters.hdrEnabled = false
            parameters.hdrIntensity = EditParameters.defaultHDRIntensity
        }

        return PhotoEdit(parameters: parameters)
    }
}

nonisolated struct PhotoEditPreset: Sendable, Equatable, Codable, Identifiable {
    var id: String = UUID().uuidString
    var name: String
    var transfer: PhotoEditTransfer
}
