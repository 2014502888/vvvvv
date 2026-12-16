import Foundation
import CryptoKit
import Darwin
import Vision

// WARPQR 自检：用 Python（hashlib / cryptography，和 Windows 工具同一套实现）生成的固定向量，
// 校验纯 Swift 的 BLAKE2s、HMAC-BLAKE2s、KDF 和完整 WireGuard 握手包。
// 在 GitHub Actions 的 macOS runner 上用 swiftc 编译运行：Tests/selftest/main.swift

func hexString(_ data: Data) -> String {
    data.map { String(format: "%02x", $0) }.joined()
}

func dataFromHex(_ hex: String) -> Data {
    var out = Data()
    var idx = hex.startIndex
    while idx < hex.endIndex {
        let next = hex.index(idx, offsetBy: 2)
        guard let byte = UInt8(hex[idx..<next], radix: 16) else { return Data() }
        out.append(byte)
        idx = next
    }
    return out
}

var failures = 0
func check(_ name: String, actual: String, expected: String) {
    if actual == expected {
        print("PASS \(name)")
    } else {
        print("FAIL \(name)")
        print("  expected: \(expected)")
        print("  actual:   \(actual)")
        failures += 1
    }
}

check("blake2s_empty", actual: hexString(Blake2s.hash(Data())),
      expected: "69217a3079908094e11121d042354a7c1f55b6482ca1a51e1b250dfd1ed0eef9")
check("blake2s_abc", actual: hexString(Blake2s.hash(Data("abc".utf8))),
      expected: "508c5e8c327c14e2e1a72ba34eeb452f37458b209ed63a294d999b4c86675982")

let key = Data((0..<32).map { UInt8($0) })
check("blake2s_keyed_16", actual: hexString(Blake2s.hash(Data("wireguard-mac1-test".utf8), outLen: 16, key: key)),
      expected: "009f7f52f4275b6ddab716d5e0e1c2c2")

check("hmac_blake2s", actual: hexString(WireGuardHandshake.hmac(Data("test-key".utf8), Data("hello".utf8))),
      expected: "7323bd9dde3b6094232884978c914f7aaff5d9aebec1dd0805a2fd33b83b8e07")

let c0 = WireGuardHandshake.blake2s(WireGuardHandshake.construction)
let (t1, t2) = WireGuardHandshake.kdf2(c0, Data([UInt8](repeating: 1, count: 32)))
check("kdf2_t1", actual: hexString(t1),
      expected: "4b21d7f972b51623fdf0bfeed6eeb61ab0b8252199b115c3aa5a81ecbc775608")
check("kdf2_t2", actual: hexString(t2),
      expected: "9e489750c38cdfedbafaf689b9d2af886dd0d1b923443ae1ab461e5370c6259c")
check("kdf1", actual: hexString(WireGuardHandshake.kdf1(c0, Data("abc".utf8))),
      expected: "c25935f5ae2c033bd2731a7e9eb36e8465130ab5c7efaed99c9b0a8e9952adaf")

// 完整握手包向量（固定密钥 + 固定时间戳 + 固定 sender）
let staticPrivB64 = "AQIDBAUGBwgJCgsMDQ4PEBESExQVFhcYGRobHB0eHyA="
let ephPrivB64 = "ZWZnaGlqa2xtbm9wcXJzdHV2d3h5ent8fX5/gIGCg4Q="
let serverPubB64 = "bmXOC+F1FxEMF9dyiK2H5/1SUtzH0JuVo51h2wPfgyo="
let tsHex = "400000006553f100075bcd15"
let expectedInitiation = "01000000785634125714769d116bf76436ae74bc793d2c30ad1903c59ac5273805c7e2698b410c3605ca794661f4bb829147c1b3737d24693811fda29ff891593a0ec6bbb258bbdc4b2483a5d3a574eb20406ec2e38ac33e0f7abf4325d15b8f36c8bd30bc49b1bd73edca6cc735b1b576c0b342eb8bbcf4e1ec84b81fd3aaf04e41d4f800000000000000000000000000000000"

if let privData = Data(base64Encoded: staticPrivB64),
   let ephData = Data(base64Encoded: ephPrivB64),
   let serverPub = Data(base64Encoded: serverPubB64),
   let staticPriv = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: privData),
   let ephPriv = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: ephData) {
    check("static_public_key", actual: staticPriv.publicKey.rawRepresentation.base64EncodedString(),
          expected: "B6N8vBQgk8i3VdwbEOhstCY3StFqqFPtC9/AsrhtHHw=")
    do {
        let msg = try WireGuardHandshake.buildInitiation(
            staticPrivate: staticPriv,
            staticPublicRaw: staticPriv.publicKey.rawRepresentation,
            serverPublicRaw: serverPub,
            ephemeralPrivate: ephPriv,
            timestamp: dataFromHex(tsHex),
            senderID: 0x12345678
        )
        check("initiation_len", actual: "\(msg.count)", expected: "148")
        check("initiation_bytes", actual: hexString(msg), expected: expectedInitiation)
    } catch {
        print("FAIL initiation threw \(error)")
        failures += 1
    }
} else {
    print("FAIL could not build test keys")
    failures += 1
}

// 分享链接格式抽查（和 Windows 工具已验证的链接逐字段对照，输入固定所以输出确定）
var identity = WARPIdentity(
    id: UUID(),
    deviceID: "device",
    token: "token",
    privateKey: "GJ1YZm9uYUJsYXN0ZXJwcml2YXRla2V5MTIzNDU2Nzg=",
    publicKey: "cHVibGlj",
    peerPublicKey: serverPubB64,
    reserved: [210, 218, 211],
    ipv4: "172.16.0.2",
    ipv6: "2606:4700:110:8a36:df92:102a:9602:fa18",
    createdAt: Date(timeIntervalSince1970: 0)
)
let uri = NodeBuilder.makeURI(identity: identity, host: "8.39.204.39", port: 880, name: "WARP-1-01 8.39.204.39:880")
check("uri", actual: uri,
      expected: "wireguard://GJ1YZm9uYUJsYXN0ZXJwcml2YXRla2V5MTIzNDU2Nzg%3D@8.39.204.39:880?publickey=bmXOC%2BF1FxEMF9dyiK2H5/1SUtzH0JuVo51h2wPfgyo%3D&address=172.16.0.2/32&reserved=210,218,211&mtu=1280#WARP-1-01%208.39.204.39%3A880")

// 候选入口池：标准 / 深度两种模式，数量与去重检查
let stdCandidates = EndpointCatalog.candidates(deep: false)
let deepCandidates = EndpointCatalog.candidates(deep: true)
print("standard candidates: \(stdCandidates.count), deep candidates: \(deepCandidates.count)")
check("catalog_standard_count", actual: (stdCandidates.count >= 50 && stdCandidates.count <= 60) ? "ok" : "bad(\(stdCandidates.count))", expected: "ok")
check("catalog_deep_count", actual: (deepCandidates.count >= 220 && deepCandidates.count <= 240) ? "ok" : "bad(\(deepCandidates.count))", expected: "ok")
check("catalog_standard_unique", actual: "\(Set(stdCandidates.map { $0.id }).count)", expected: "\(stdCandidates.count)")
check("catalog_deep_unique", actual: "\(Set(deepCandidates.map { $0.id }).count)", expected: "\(deepCandidates.count)")

// 二维码渲染 + Vision 解码校验
if let cg = QRCodeRenderer.makeCGImage(from: uri) {
    let request = VNDetectBarcodesRequest()
    request.symbologies = [.qr]
    let handler = VNImageRequestHandler(cgImage: cg, options: [:])
    do {
        try handler.perform([request])
        let decoded = request.results?.first?.payloadStringValue ?? "<nil>"
        check("qr_decode", actual: decoded, expected: uri)
    } catch {
        print("FAIL qr_decode threw \(error)")
        failures += 1
    }
} else {
    print("FAIL qr generate returned nil")
    failures += 1
}

if failures > 0 {
    print("SELFTEST FAILED: \(failures)")
    exit(1)
} else {
    print("SELFTEST OK")
}