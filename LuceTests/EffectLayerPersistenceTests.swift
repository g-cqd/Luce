import Foundation
import Testing

@testable import Luce

/// Persistence + backward-compat for the effect-layer axis added to
/// `PhotoEdit` in Slice 2 (design `Docs/Design/EffectLayerSystem.md`, §6).
///
/// `layers` is an **optional sibling** to the flat `snapshot`, so:
///   - a stack round-trips through `Codable` preserving order / kind / enabled /
///     opacity / blend (and identity);
///   - a **legacy** blob written before the axis existed (only a `snapshot`
///     key) decodes to `layers == nil` with no decoder change and no schema
///     bump — the additive forward-compat contract the codebase already relies
///     on — and the load path migrates that `nil` to `defaultStack(for:)`
///     (proven byte-identical to the flat chain in `EffectLayerExecutionTests`).
@Suite("EffectLayer Persistence")
struct EffectLayerPersistenceTests {
    // MARK: - Explicit stack round-trip

    @Test("A PhotoEdit with an explicit layer stack round-trips through Codable")
    func explicitStackRoundTrips() throws {
        let layers = [
            EffectLayer(kind: .tone, isEnabled: true, opacity: 1, blendMode: .normal),
            EffectLayer(kind: .vignette, isEnabled: false, opacity: 1, blendMode: .normal),
            EffectLayer(kind: .grain, isEnabled: true, opacity: 1, blendMode: .normal),
        ]
        let edit = PhotoEdit(snapshot: EditSnapshot(exposure: 0.5), layers: layers)

        let data = try JSONEncoder().encode(edit)
        let decoded = try JSONDecoder().decode(PhotoEdit.self, from: data)

        // Whole-value equality (snapshot + layers) round-trips.
        #expect(decoded == edit)
        // And each layer field is preserved explicitly: order, kind, enabled,
        // opacity, blend — plus the stable identity.
        #expect(decoded.layers?.map(\.kind) == [.tone, .vignette, .grain])
        #expect(decoded.layers?.map(\.isEnabled) == [true, false, true])
        #expect(decoded.layers?.map(\.opacity) == [1, 1, 1])
        #expect(decoded.layers?.map(\.blendMode) == [.normal, .normal, .normal])
        #expect(decoded.layers?.map(\.id) == layers.map(\.id))
    }

    @Test("A layer stack round-trips inside a preset's transfer.edit")
    func presetStackRoundTrips() throws {
        let layers = [EffectLayer(kind: .tone), EffectLayer(kind: .halation)]
        let preset = PhotoEditPreset(
            name: "Layered",
            transfer: PhotoEditTransfer(
                edit: PhotoEdit(snapshot: EditSnapshot(exposure: 0.3), layers: layers))
        )

        let data = try JSONEncoder().encode(preset)
        let decoded = try JSONDecoder().decode(PhotoEditPreset.self, from: data)

        #expect(decoded == preset)
        #expect(decoded.transfer.edit.layers?.map(\.kind) == [.tone, .halation])
    }

    // MARK: - Legacy backward-compat (no `layers` key on disk)

    @Test("A legacy PhotoEdit blob with no layers key decodes to nil")
    func legacyEditDecodesToNilLayers() throws {
        // Reconstruct a pre-slice on-disk shape: an object with ONLY a
        // `snapshot` key (the layer axis did not exist), built independently of
        // the current encoder so the fixture cannot silently track a schema
        // change.
        let snapshot = EditSnapshot(exposure: 0.7, vignetteIntensity: 0.6)
        let snapshotData = try JSONEncoder().encode(snapshot)
        let snapshotObject = try JSONSerialization.jsonObject(with: snapshotData)
        let legacyObject: [String: Any] = ["snapshot": snapshotObject]
        let legacyData = try JSONSerialization.data(withJSONObject: legacyObject)

        let decoded = try JSONDecoder().decode(PhotoEdit.self, from: legacyData)

        #expect(decoded.layers == nil)
        #expect(decoded.snapshot == snapshot)
    }

    @Test("A legacy preset blob with no layers key in transfer.edit decodes to nil")
    func legacyPresetDecodesToNilLayers() throws {
        // A preset whose edit was written before the axis: its `transfer.edit`
        // has no `layers` key.
        let preset = PhotoEditPreset(
            name: "Legacy",
            transfer: PhotoEditTransfer(edit: PhotoEdit(snapshot: EditSnapshot(exposure: 0.4)))
        )
        let data = try JSONEncoder().encode(preset)
        // The encoder omits the nil optional (encodeIfPresent), so the wire
        // bytes carry no `layers` key — exactly the legacy shape.
        let json = try #require(String(data: data, encoding: .utf8))
        #expect(!json.contains("\"layers\""))

        let decoded = try JSONDecoder().decode(PhotoEditPreset.self, from: data)
        #expect(decoded.transfer.edit.layers == nil)
        #expect(decoded == preset)
    }

    @Test("A default PhotoEdit encodes without a layers key (byte-stable legacy shape)")
    func nilLayersOmitsKeyOnEncode() throws {
        let data = try JSONEncoder().encode(PhotoEdit(snapshot: EditSnapshot(exposure: 1.0)))
        let json = try #require(String(data: data, encoding: .utf8))
        #expect(!json.contains("\"layers\""))
    }

    // MARK: - Store round-trip preserves the stack

    @Test("PhotoEditStore round-trips an edit carrying an explicit stack")
    func storeRoundTripsStack() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("PhotoEdits.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let store = PhotoEditStore(url: url)
        let edit = PhotoEdit(
            snapshot: EditSnapshot(exposure: 0.5, vignetteIntensity: 0.6),
            layers: [EffectLayer(kind: .tone), EffectLayer(kind: .vignette)]
        )
        try await store.save(edit, for: "photo:layers")

        let reloaded = await PhotoEditStore(url: url).edit(for: "photo:layers")
        #expect(reloaded == edit)
        #expect(reloaded?.layers?.map(\.kind) == [.tone, .vignette])
    }
}
