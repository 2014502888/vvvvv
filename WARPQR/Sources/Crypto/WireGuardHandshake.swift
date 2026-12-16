import Foundation
import CryptoKit

/// WireGuard 握手发起包（Noise_IKpsk2_25519_ChaChaPoly_BLAKE2s）。
/// 只用来做延迟探测：发一个合法的 type=1 握手包，收到 type=2 响应即说明该入口可用。
enum WireGuardHandshake {
    static let construction = Data("Noise_IKpsk2_25519_ChaChaPoly_BLAKE2s".utf8)
    static let identifier = Data("WireGuard v1 zx2c4 Jason@zx2c4.com".utf8)

    static func blake2s(_ data: Data, outLen: Int = 32, key: Data = Data()) -> Data {
        Blake2s.hash(data, outLen: outLen, key: key)
    }

    /// HMAC-BLAKE2s（block size 64）
    static func hmac(_ key: Data, _ message: Data) -> Data {
        var k = [UInt8](key)
        if k.count > 64 { k = [UInt8](Blake2s.hash(k)) }
        if k.count < 64 { k.append(contentsOf: [UInt8](repeating: 0, count: 64 - k.count)) }
        let ipad = Data(k.map { $0 ^ 0x36 })
        let opad = Data(k.map { $0 ^ 0x5C })
        let inner = blake2s(ipad + message)
        return blake2s(opad + inner)
    }

    static func kdf1(_ c: Data, _ data: Data) -> Data {
        let t0 = hmac(c, data)
        return hmac(t0, Data([0x01]))
    }

    static func kdf2(_ c: Data, _ data: Data) -> (Data, Data) {
        let t0 = hmac(c, data)
        let t1 = hmac(t0, Data([0x01]))
        let t2 = hmac(t0, t1 + Data([0x02]))
        return (t1, t2)
    }

    static func tai64n(_ date: Date = Date()) -> Data {
        let now = date.timeIntervalSince1970
        let secs = UInt64(max(0, now))
        let nsec = UInt32((now - Double(secs)) * 1_000_000_000)
        var out = Data()
        var tai = ((UInt64(1) << 62) + secs).bigEndian
        var ns = nsec.bigEndian
        withUnsafeBytes(of: &tai) { out.append(contentsOf: $0) }
        withUnsafeBytes(of: &ns) { out.append(contentsOf: $0) }
        return out
    }

    private static func aeadSeal(key: Data, nonce: Data, plaintext: Data, aad: Data) throws -> Data {
        let symmetricKey = SymmetricKey(data: key)
        let n = try ChaChaPoly.Nonce(data: nonce)
        let box = try ChaChaPoly.seal(plaintext, using: symmetricKey, nonce: n, authenticating: aad)
        return box.ciphertext + box.tag
    }

    private static func sharedSecret(_ priv: Curve25519.KeyAgreement.PrivateKey, _ pub: Curve25519.KeyAgreement.PublicKey) throws -> Data {
        let secret = try priv.sharedSecretFromKeyAgreement(with: pub)
        return secret.withUnsafeBytes { Data($0) }
    }

    /// 生成 148 字节的 WireGuard 握手发起包。
    /// ephemeralPrivate / timestamp / senderID 可注入，仅用于确定性自检。
    static func buildInitiation(
        staticPrivate: Curve25519.KeyAgreement.PrivateKey,
        staticPublicRaw: Data,
        serverPublicRaw: Data,
        ephemeralPrivate: Curve25519.KeyAgreement.PrivateKey? = nil,
        timestamp: Data? = nil,
        senderID: UInt32 = UInt32.random(in: 0...UInt32.max)
    ) throws -> Data {
        let eph = ephemeralPrivate ?? Curve25519.KeyAgreement.PrivateKey()
        let serverPublic = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: serverPublicRaw)

        var h = blake2s(construction)
        h = blake2s(h + identifier)
        h = blake2s(h + serverPublicRaw)
        var c = blake2s(construction)

        let ephPub = eph.publicKey.rawRepresentation
        h = blake2s(h + ephPub)
        c = kdf1(c, ephPub)

        let es = try sharedSecret(eph, serverPublic)
        var k: Data
        (c, k) = kdf2(c, es)
        let nonce = Data(count: 12)
        let encStatic = try aeadSeal(key: k, nonce: nonce, plaintext: staticPublicRaw, aad: h)
        h = blake2s(h + encStatic)

        let ss = try sharedSecret(staticPrivate, serverPublic)
        (c, k) = kdf2(c, ss)
        let ts = timestamp ?? tai64n()
        let encTimestamp = try aeadSeal(key: k, nonce: nonce, plaintext: ts, aad: h)
        h = blake2s(h + encTimestamp)

        var body = Data()
        var type = UInt32(1).littleEndian
        var sender = senderID.littleEndian
        withUnsafeBytes(of: &type) { body.append(contentsOf: $0) }
        withUnsafeBytes(of: &sender) { body.append(contentsOf: $0) }
        body.append(ephPub)
        body.append(encStatic)
        body.append(encTimestamp)

        let mac1Key = blake2s(Data("mac1----".utf8) + serverPublicRaw)
        let mac1 = blake2s(body, outLen: 16, key: mac1Key)
        body.append(mac1)
        body.append(Data(count: 16))
        return body
    }
}