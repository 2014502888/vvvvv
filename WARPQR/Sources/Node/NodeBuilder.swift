import Foundation

/// 生成小火箭（Shadowrocket）可识别的 wireguard:// 分享链接。
/// 格式已在 Windows 工具上实测可用：
/// wireguard://<私钥>@<host>:<port>?publickey=<对端公钥>&address=<ipv4>/32&reserved=r,g,b&mtu=1280#<节点名>
enum NodeBuilder {
    private static let unreserved = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"

    static func quote(_ text: String, safe: String = "") -> String {
        var allowed = CharacterSet(charactersIn: unreserved)
        if !safe.isEmpty { allowed = allowed.union(CharacterSet(charactersIn: safe)) }
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }

    static func makeURI(identity: WARPIdentity, host: String, port: UInt16, name: String) -> String {
        var uri = "wireguard://" + quote(identity.privateKey) + "@" + host + ":" + String(port)
        uri += "?publickey=" + quote(identity.peerPublicKey, safe: "/")
        uri += "&address=" + identity.ipv4 + "/32"
        if identity.reserved.count == 3 {
            uri += "&reserved=" + identity.reserved.map(String.init).joined(separator: ",")
        }
        uri += "&mtu=1280#" + quote(name)
        return uri
    }

    static func makeNodes(identity: WARPIdentity, identityNumber: Int, probeResults: [ProbeResultItem], count: Int) -> [NodeResult] {
        let top = Array(probeResults.prefix(max(1, count)))
        var nodes: [NodeResult] = []
        for (i, item) in top.enumerated() {
            let host = item.endpoint.host
            let port = item.endpoint.port
            let seq = String(format: "%02d", i + 1)
            let name = "WARP-\(identityNumber)-\(seq) \(host):\(port)"
            let uri = makeURI(identity: identity, host: host, port: port, name: name)
            nodes.append(NodeResult(index: i + 1, host: host, port: port, rttMs: item.rttMs, name: name, uri: uri))
        }
        return nodes
    }
}