import Foundation
import Crypto
import NIOSSH

enum AppKey {
    static let account = "appkey.ed25519"

    static func loadOrCreate() throws -> Curve25519.Signing.PrivateKey {
        if let data = KeychainStore.get(account: account),
           let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: data) {
            return key
        }
        let key = Curve25519.Signing.PrivateKey()
        try KeychainStore.set(key.rawRepresentation, account: account)
        return key
    }

    static func publicKeyString() throws -> String {
        let key = try loadOrCreate()
        let publicKey = NIOSSHPrivateKey(ed25519Key: key).publicKey
        return String(openSSHPublicKey: publicKey) + " serverpilot"
    }

    static func credential() throws -> SSHCredential {
        let key = try loadOrCreate()
        return .privateKey(NIOSSHPrivateKey(ed25519Key: key))
    }
}
