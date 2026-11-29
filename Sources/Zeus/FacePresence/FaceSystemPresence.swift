import ZeusCore

/// Asks macOS whether this console session is unlocked, then returns a proof for one vault operation.
/// The reply does not open the camera, post an event, or wait.
/// A test never calls this; it passes `FaceTemplateProof.synthetic`.
enum FaceSystemPresence {
    @MainActor
    static func proof(for operation: FaceTemplateProof.Operation) -> FaceTemplateProof {
        let present = FacePresenceController.systemSessionState() == .unlocked
        return FaceTemplateProof(operation: operation, userPresent: present)
    }
}
