import Foundation

/// 一条 WARP 身份 = 一台独立的 Cloudflare 虚拟设备（私钥 + 设备 id/token + 分配地址）。
struct WARPIdentity: Codable, Identifiable, Equatable {
    let id: UUID
    var deviceID: String
    var token: String
    /// X25519 私钥（32 字节，base64）
    var privateKey: String
    /// X25519 公钥（32 字节，base64）
    var publicKey: String
    /// Cloudflare WARP 对端公钥（base64）
    var peerPublicKey: String
    /// client_id 解码后的 3 个字节
    var reserved: [Int]
    var ipv4: String
    var ipv6: String
    var createdAt: Date

    var reservedText: String {
        reserved.count == 3 ? reserved.map(String.init).joined(separator: ",") : "—"
    }
}

/// 一个候选入口地址 IP:端口。
struct Endpoint: Hashable, Identifiable, Codable {
    let host: String
    let port: UInt16

    var id: String { "\(host):\(port)" }
    var address: String { "\(host):\(port)" }

    static func parse(_ text: String) -> Endpoint? {
        let parts = text.split(separator: ":")
        guard parts.count == 2, let port = UInt16(parts[1]) else { return nil }
        return Endpoint(host: String(parts[0]), port: port)
    }
}

/// 一次成功握手测速的结果。
struct ProbeResultItem: Equatable {
    let endpoint: Endpoint
    let rttMs: Double
}

/// 最终可以生成二维码的节点。
struct NodeResult: Identifiable, Equatable {
    let id = UUID()
    let index: Int
    let host: String
    let port: UInt16
    let rttMs: Double
    let name: String
    let uri: String

    var address: String { "\(host):\(port)" }
    var rttText: String { "\(Int(rttMs.rounded())) ms" }
}