@preconcurrency import Metal

/// Explicit cross-task ownership promise for immutable source textures.
///
/// Metal resource objects are designed to be shared across command encoders and
/// queues. Luce only reads textures carried by this wrapper after publication;
/// the producing command buffer has completed before construction.
nonisolated struct SendableMetalTexture: @unchecked Sendable {
    let texture: MTLTexture

    nonisolated init(_ texture: MTLTexture) {
        self.texture = texture
    }
}
