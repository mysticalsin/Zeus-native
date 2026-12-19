import Foundation

/// The voiceprint as it is stored: AES-GCM sealed through the face vault's sealing, under its own context so a face
/// vault never opens as a voiceprint. Pure: no file and no Keychain. A changed, foreign or unkeyed file does not
/// open, and the caller reads that as "unreadable", never as "nothing enrolled".
public enum VoicePrintSeal {
    static let context = Data("zeus.voice-id.vault.v1".utf8)

    public static func seal(_ print: VoicePrint, key: Data) throws -> Data {
        guard let plain = try? JSONEncoder().encode(print) else { throw FaceVaultError.sealFailed }
        return try FaceVault.sealBytes(plain, key: key, context: context)
    }

    public static func open(_ sealed: Data, key: Data) throws -> VoicePrint {
        let plain = try FaceVault.openBytes(sealed, key: key, context: context)
        guard let print = try? JSONDecoder().decode(VoicePrint.self, from: plain) else { throw FaceVaultError.unreadable }
        return print
    }
}
