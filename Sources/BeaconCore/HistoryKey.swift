import CommonCrypto
import CryptoKit
import Foundation

/// The key pair of the dictation history, as it is kept on disk. The public half saves dictations and is
/// readable, so saving never asks for anything. The private half reads them and is locked with the password.
public struct HistoryKey: Codable, Equatable, Sendable {
    public enum Failure: LocalizedError {
        case wrongPassword, unsupported
        public var errorDescription: String? {
            switch self {
            case .wrongPassword: "That isn't the password."
            case .unsupported: "The key of the dictation history is damaged or from a newer Beacon."
            }
        }
    }

    public static let standardRounds = 600_000

    private var version = 1
    private var salt: Data
    private var rounds: Int
    private var publicKey: Data
    private var lockedKey: Data

    /// Takes a moment, on purpose: so does every guess at the password.
    public static func make(password: String, rounds: Int = standardRounds) throws -> (key: HistoryKey, privateKey: Curve25519.KeyAgreement.PrivateKey) {
        let privateKey = Curve25519.KeyAgreement.PrivateKey()
        return (try HistoryKey(locking: privateKey, with: password, rounds: rounds), privateKey)
    }

    /// As slow as making one. Throws `wrongPassword` when it doesn't fit.
    public func unlock(with password: String) throws -> Curve25519.KeyAgreement.PrivateKey {
        guard version == 1, (1...100_000_000).contains(rounds) else { throw Failure.unsupported }
        let key = try Self.derive(from: password, salt: salt, rounds: rounds)
        guard let box = try? ChaChaPoly.SealedBox(combined: lockedKey),
              let raw = try? ChaChaPoly.open(box, using: key, authenticating: publicKey) else { throw Failure.wrongPassword }
        return try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: raw)
    }

    /// The same key pair under another password, so that everything saved stays readable.
    public func changingPassword(from old: String, to new: String) throws -> (key: HistoryKey, privateKey: Curve25519.KeyAgreement.PrivateKey) {
        let privateKey = try unlock(with: old)
        return (try HistoryKey(locking: privateKey, with: new, rounds: rounds), privateKey)
    }

    private init(locking privateKey: Curve25519.KeyAgreement.PrivateKey, with password: String, rounds: Int) throws {
        salt = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        self.rounds = rounds
        publicKey = privateKey.publicKey.rawRepresentation
        let key = try Self.derive(from: password, salt: salt, rounds: rounds)
        lockedKey = try ChaChaPoly.seal(privateKey.rawRepresentation, using: key, authenticating: publicKey).combined
    }

    private static func derive(from password: String, salt: Data, rounds: Int) throws -> SymmetricKey {
        // "ü" can be typed as one character or as two; both are the same password.
        let password = Array(password.precomposedStringWithCanonicalMapping.utf8)
        var key = [UInt8](repeating: 0, count: 32)
        let status = salt.withUnsafeBytes { salt in
            password.withUnsafeBytes { password in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password.baseAddress?.assumingMemoryBound(to: CChar.self), password.count,
                                     salt.baseAddress?.assumingMemoryBound(to: UInt8.self), salt.count,
                                     CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(rounds), &key, key.count)
            }
        }
        guard status == kCCSuccess else { throw Failure.unsupported }
        return SymmetricKey(data: key)
    }

    // MARK: Entries

    private static let suite = HPKE.Ciphersuite.Curve25519_SHA256_ChachaPoly
    private static let purpose = Data("Beacon dictation history 1".utf8)

    /// One entry as it is in the file. The id can be read but not exchanged for another one.
    struct Sealed: Codable {
        var id: UUID
        var key: Data
        var data: Data
    }

    func seal(_ entry: DictationEntry) throws -> Sealed {
        guard version == 1 else { throw Failure.unsupported }
        var sender = try HPKE.Sender(recipientKey: Curve25519.KeyAgreement.PublicKey(rawRepresentation: publicKey),
                                     ciphersuite: Self.suite, info: Self.purpose)
        let data = try sender.seal(try JSONEncoder().encode(entry), authenticating: Data(entry.id.uuidString.utf8))
        return Sealed(id: entry.id, key: sender.encapsulatedKey, data: data)
    }

    static func open(_ sealed: Sealed, with privateKey: Curve25519.KeyAgreement.PrivateKey) throws -> DictationEntry {
        var recipient = try HPKE.Recipient(privateKey: privateKey, ciphersuite: suite, info: purpose, encapsulatedKey: sealed.key)
        return try JSONDecoder().decode(DictationEntry.self, from: recipient.open(sealed.data, authenticating: Data(sealed.id.uuidString.utf8)))
    }
}
