import CoreTransferable
import Foundation
import UniformTypeIdentifiers

nonisolated struct PhotoEditTransfer: Sendable, Equatable, Codable, Transferable {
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
            parameters.rawColorNoiseReduction = EditParameters.defaultRawColorNoiseReduction
            parameters.rawSharpness = EditParameters.defaultRawSharpness
            parameters.rawDetail = EditParameters.defaultRawDetail
            parameters.rawLocalToneMap = EditParameters.defaultRawLocalToneMap
            parameters.rawBoostAmount = EditParameters.defaultRawBoostAmount
            parameters.rawBoostShadowAmount = EditParameters.defaultRawBoostShadowAmount
            parameters.rawShadowBias = EditParameters.defaultRawShadowBias
            parameters.rawContrast = EditParameters.defaultRawContrast
            parameters.rawEDRAmount = EditParameters.defaultRawEDRAmount
            parameters.rawMoireReduction = EditParameters.defaultRawMoireReduction
            parameters.rawLensCorrectionEnabled = true
            parameters.rawGamutMappingEnabled = true
            parameters.rawHighlightRecoveryEnabled = false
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

    nonisolated static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json)
    }
}

nonisolated struct PhotoEditPreset: Sendable, Equatable, Codable, Identifiable, Transferable {
    var id: String = UUID().uuidString
    var name: String
    var transfer: PhotoEditTransfer

    nonisolated static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json)
    }
}
