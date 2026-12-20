import Foundation
import CryptoKit

enum WARPERegistrationError: LocalizedError {
    case rateLimited
    case server(Int, String)
    case badResponse
    case invalidIdentity(String)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .rateLimited:
            return "Cloudflare 暂时限制注册频率，请稍后重试"
        case .server(let code, let detail):
            return "Cloudflare 注册失败（HTTP \(code)）\(detail.isEmpty ? "" : "：" + detail)"
        case .badResponse:
            return "Cloudflare 注册响应无法解析"
        case .invalidIdentity(let why):
            return "注册结果不完整：\(why)"
        case .network(let why):
            return "网络请求失败：\(why)"
        }
    }
}

/// 调 Cloudflare WARP 官方注册接口创建一台虚拟设备（与官方 1.1.1.1 App、TrashVPN 同一套流程）。
struct WARPRegistrationService {
    static let apiBase = "https://api.cloudflareclient.com/v0a4005"
    static let defaultPeerPublicKey = "bmXOC+F1FxEMF9dyiK2H5/1SUtzH0JuVo51h2wPfgyo="

    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 60
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration)
    }

    /// 注册一条全新的身份：生成 X25519 密钥对 → POST /reg → PATCH warp_enabled。
    func registerIdentity() async throws -> WARPIdentity {
        let privateKey = Curve25519.KeyAgreement.PrivateKey()
        var identity = WARPIdentity(
            id: UUID(),
            deviceID: "",
            token: "",
            privateKey: privateKey.rawRepresentation.base64EncodedString(),
            publicKey: privateKey.publicKey.rawRepresentation.base64EncodedString(),
            peerPublicKey: Self.defaultPeerPublicKey,
            reserved: [],
            ipv4: "",
            ipv6: "",
            createdAt: Date()
        )

        guard let regURL = URL(string: Self.apiBase + "/reg") else { throw WARPERegistrationError.badResponse }
        let first = try await request(url: regURL, method: "POST", token: nil, payload: ["key": identity.publicKey])
        try Self.apply(first, to: &identity, requireIdentity: true)
        guard !identity.deviceID.isEmpty, !identity.token.isEmpty else {
            throw WARPERegistrationError.invalidIdentity("缺少 id/token")
        }

        guard let patchURL = URL(string: Self.apiBase + "/reg/" + identity.deviceID) else { throw WARPERegistrationError.badResponse }
        let second = try await request(url: patchURL, method: "PATCH", token: identity.token, payload: ["warp_enabled": true])
        try Self.apply(second, to: &identity, requireIdentity: false)

        if identity.peerPublicKey.isEmpty { identity.peerPublicKey = Self.defaultPeerPublicKey }
        guard !identity.ipv4.isEmpty else { throw WARPERegistrationError.invalidIdentity("缺少 ipv4 地址") }
        guard Data(base64Encoded: identity.peerPublicKey)?.count == 32 else {
            throw WARPERegistrationError.invalidIdentity("对端公钥无效")
        }
        return identity
    }

    private func request(url: URL, method: String, token: String?, payload: [String: Any]) async throws -> Data {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("okhttp/3.12.1", forHTTPHeaderField: "User-Agent")
        req.setValue("a-6.11-2223", forHTTPHeaderField: "CF-Client-Version")
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }

        do {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse else { throw WARPERegistrationError.badResponse }
            guard (200..<300).contains(http.statusCode) else {
                if http.statusCode == 429 { throw WARPERegistrationError.rateLimited }
                let detail = String(data: data.prefix(200), encoding: .utf8) ?? ""
                throw WARPERegistrationError.server(http.statusCode, detail)
            }
            return data
        } catch let error as WARPERegistrationError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw WARPERegistrationError.network(error.localizedDescription)
        }
    }

    static func apply(_ data: Data, to identity: inout WARPIdentity, requireIdentity: Bool) throws {
        guard let parsed = try? JSONSerialization.jsonObject(with: data),
              let root = parsed as? [String: Any] else {
            throw WARPERegistrationError.badResponse
        }
        let object = (root["result"] as? [String: Any]) ?? root

        if let id = object["id"] as? String, !id.isEmpty { identity.deviceID = id }
        if let token = object["token"] as? String, !token.isEmpty { identity.token = token }
        if requireIdentity && (identity.deviceID.isEmpty || identity.token.isEmpty) {
            throw WARPERegistrationError.invalidIdentity("缺少 id/token")
        }

        let config = object["config"] as? [String: Any]
        if let clientID = (config?["client_id"] as? String) ?? (object["client_id"] as? String),
           let raw = Data(base64Encoded: clientID), raw.count == 3 {
            identity.reserved = raw.map { Int($0) }
        }
        if let config = config {
            if let interface = config["interface"] as? [String: Any],
               let addresses = interface["addresses"] as? [String: Any] {
                if let v4 = addresses["v4"] as? String {
                    identity.ipv4 = v4.components(separatedBy: "/").first ?? v4
                }
                if let v6 = addresses["v6"] as? String {
                    identity.ipv6 = v6.components(separatedBy: "/").first ?? v6
                }
            }
            if let peers = config["peers"] as? [[String: Any]], let peer = peers.first,
               let key = peer["public_key"] as? String, !key.isEmpty {
                identity.peerPublicKey = key
            }
        }
    }
}