import Foundation
import Testing

@testable import Luce

/// Persistence + backward-compat for the **generic** edit-layer stack on
/// `PhotoEdit` (design `Docs/Design/EffectLayerSystem.md`, §6).
///
/// The generic `layers: [EditLayer]?` is a schema-versioned sibling of the flat
/// `snapshot`:
///   - a generic stack round-trips through `Codable` preserving order / name /
///     enabled / opacity / blend / snapshot / identity, and encode writes
///     `schemaVersion == 2`;
///   - a **legacy** flat blob (only a `snapshot` key, no `schemaVersion`) decodes
///     to `layers == nil` and migrates to a single base layer on load
///     (byte-identical to the flat chain — `EffectLayerExecutionTests`);
///   - a **v1 per-effect-kind** blob (the superseded shape: `layers` present but
///     no `schemaVersion`) is *dropped* to `nil` on decode and likewise migrates
///     to a base layer, so an old on-disk edit still loads and renders identically.
@Suite("EffectLayer Persistence")
struct EffectLayerPersistenceTests {
    // MARK: - Explicit generic stack round-trip

    @Test("A PhotoEdit with an explicit generic layer stack round-trips through Codable")
    func explicitStackRoundTrips() throws {
        let layers = [
            EditLayer(name: "Base", snapshot: EditSnapshot(exposure: 0.5)),
            EditLayer(name: "Glow", snapshot: EditSnapshot(halation: 0.4), opacity: 0.6, blendMode: .screen),
            EditLayer(name: "Grain", snapshot: EditSnapshot(grainIntensity: 0.3), isEnabled: false),
        ]
        let edit = PhotoEdit(snapshot: EditSnapshot(exposure: 0.5), layers: layers)

        let data = try JSONEncoder().encode(edit)
        let decoded = try JSONDecoder().decode(PhotoEdit.self, from: data)

        #expect(decoded == edit)
        #expect(decoded.layers?.map(\.name) == ["Base", "Glow", "Grain"])
        #expect(decoded.layers?.map(\.isEnabled) == [true, true, false])
        #expect(decoded.layers?.map(\.opacity) == [1, 0.6, 1])
        #expect(decoded.layers?.map(\.blendMode) == [.normal, .screen, .normal])
        #expect(decoded.layers?.map(\.id) == layers.map(\.id))
        #expect(decoded.layers?[1].snapshot.halation == 0.4)
    }

    @Test("Encoding a PhotoEdit writes schemaVersion == 2")
    func encodeWritesSchemaVersion() throws {
        let data = try JSONEncoder().encode(PhotoEdit(snapshot: EditSnapshot(exposure: 0.2)))
        let json = try #require(String(data: data, encoding: .utf8))
        #expect(json.contains("\"schemaVersion\":2"))
    }

    @Test("A generic stack round-trips inside a preset's transfer.edit")
    func presetStackRoundTrips() throws {
        let layers = [
            EditLayer(name: "Base", snapshot: EditSnapshot(exposure: 0.3)),
            EditLayer(name: "Punch", snapshot: EditSnapshot(contrast: 0.5), blendMode: .overlay),
        ]
        let preset = PhotoEditPreset(
            name: "Layered",
            transfer: PhotoEditTransfer(
                edit: PhotoEdit(snapshot: EditSnapshot(exposure: 0.3), layers: layers))
        )

        let data = try JSONEncoder().encode(preset)
        let decoded = try JSONDecoder().decode(PhotoEditPreset.self, from: data)

        #expect(decoded == preset)
        #expect(decoded.transfer.edit.layers?.map(\.name) == ["Base", "Punch"])
        #expect(decoded.transfer.edit.layers?.last?.blendMode == .overlay)
    }

    // MARK: - Legacy backward-compat

    @Test("A legacy flat PhotoEdit blob (no layers, no schemaVersion) decodes to nil")
    func legacyFlatEditDecodesToNilLayers() throws {
        // A pre-rework on-disk shape: an object with ONLY a `snapshot` key, built
        // independently of the current encoder so the fixture can't silently
        // track a schema change.
        let snapshot = EditSnapshot(exposure: 0.7, vignetteIntensity: 0.6)
        let snapshotData = try JSONEncoder().encode(snapshot)
        let snapshotObject = try JSONSerialization.jsonObject(with: snapshotData)
        let legacyObject: [String: Any] = ["snapshot": snapshotObject]
        let legacyData = try JSONSerialization.data(withJSONObject: legacyObject)

        let decoded = try JSONDecoder().decode(PhotoEdit.self, from: legacyData)

        #expect(decoded.layers == nil)
        #expect(decoded.snapshot == snapshot)
        // Migrates to a single base layer carrying the flat snapshot.
        #expect(decoded.migratedBaseStack().count == 1)
        #expect(decoded.migratedBaseStack().first?.snapshot == snapshot)
    }

    @Test("A v1 per-effect-kind blob (layers present, no schemaVersion) drops to nil and migrates")
    func v1PerKindLayersDropToNilAndMigrate() throws {
        // The *superseded* per-kind on-disk shape: a `layers` array of
        // `{id, kind, isEnabled, opacity, blendMode}` and NO `schemaVersion`.
        // Built via JSONSerialization so it is independent of the current model.
        let snapshot = EditSnapshot(exposure: 0.4, vignetteIntensity: 0.5)
        let snapshotObject = try JSONSerialization.jsonObject(
            with: try JSONEncoder().encode(snapshot))
        let perKindLayers: [[String: Any]] = [
            ["id": UUID().uuidString, "kind": "tone", "isEnabled": true, "opacity": 1, "blendMode": "normal"],
            ["id": UUID().uuidString, "kind": "vignette", "isEnabled": true, "opacity": 1, "blendMode": "normal"],
        ]
        let v1Object: [String: Any] = ["snapshot": snapshotObject, "layers": perKindLayers]
        let v1Data = try JSONSerialization.data(withJSONObject: v1Object)

        let decoded = try JSONDecoder().decode(PhotoEdit.self, from: v1Data)

        // The per-kind payload is dropped (no v2 tag); the flat snapshot survives
        // and migrates to a single base layer that renders identically.
        #expect(decoded.layers == nil)
        #expect(decoded.snapshot == snapshot)
        #expect(decoded.migratedBaseStack().count == 1)
        #expect(decoded.migratedBaseStack().first?.snapshot == snapshot)
    }

    @Test("A base-only edit omits the layers key on encode")
    func nilLayersOmitsKeyOnEncode() throws {
        let data = try JSONEncoder().encode(PhotoEdit(snapshot: EditSnapshot(exposure: 1.0)))
        let json = try #require(String(data: data, encoding: .utf8))
        #expect(!json.contains("\"layers\""))
    }

    // MARK: - Store round-trip preserves the stack

    @Test("PhotoEditStore round-trips an edit carrying a generic stack")
    func storeRoundTripsStack() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("PhotoEdits.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let store = PhotoEditStore(url: url)
        let edit = PhotoEdit(
            snapshot: EditSnapshot(exposure: 0.5, vignetteIntensity: 0.6),
            layers: [
                EditLayer(name: "Base", snapshot: EditSnapshot(exposure: 0.5, vignetteIntensity: 0.6)),
                EditLayer(name: "Bloom", snapshot: EditSnapshot(halation: 0.5), opacity: 0.7, blendMode: .screen),
            ]
        )
        try await store.save(edit, for: "photo:layers")

        let reloaded = await PhotoEditStore(url: url).edit(for: "photo:layers")
        #expect(reloaded == edit)
        #expect(reloaded?.layers?.map(\.name) == ["Base", "Bloom"])
        #expect(reloaded?.layers?.last?.opacity == 0.7)
    }
}
