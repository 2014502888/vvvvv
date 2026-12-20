import Foundation

/// 候选入口池（来自 TrashVPN 的 EndpointCatalog，并按社区实测补充了 987 / 878 端口）。
enum EndpointCatalog {
    static let networks = [
        "8.6.112", "8.34.70", "8.34.146", "8.35.211", "8.39.125", "8.39.204", "8.39.214",
        "8.47.69", "162.159.192", "162.159.193", "162.159.195",
        "188.114.96", "188.114.97", "188.114.98", "188.114.99"
    ]
    static let ports: [UInt16] = [987, 878, 2408, 854, 880, 500, 1701, 859, 4500, 864]

    static let seeds: [String] = [
        // TrashVPN 内置样例
        "8.39.125.159:2408", "8.6.112.85:2408", "8.6.112.7:500",
        "8.39.214.93:854", "8.39.214.182:854", "8.39.214.178:859", "8.39.125.29:854",
        "162.159.192.1:2408", "162.159.193.1:2408",
        // 国内探针常选的非 2408 端口
        "162.159.192.19:987", "162.159.195.165:987", "162.159.192.83:878", "162.159.195.83:878",
        "162.159.192.163:878", "162.159.195.179:987", "162.159.192.44:987", "162.159.195.208:878",
        "162.159.192.5:2408", "162.159.192.5:987", "162.159.193.10:2408", "162.159.192.36:2408",
        "162.159.195.246:987", "162.159.192.82:2408", "162.159.192.53:987"
    ]

    static let deepIPsPerNetwork = 14

    /// 标准测速：固定种子 + 每个网段随机 2 个 IP:端口，共约 55 个候选。
    static func candidates() -> [Endpoint] { candidates(deep: false) }

    /// deep = true 为深度测速：每个网段随机 14 个不重复 IP（端口按端口表轮换，覆盖更多端口组合），
    /// 加上固定种子共约 235 个候选，更容易碰到路由更近、延迟更低的入口。
    static func candidates(deep: Bool) -> [Endpoint] {
        var result: [Endpoint] = []
        var seen = Set<String>()
        func add(_ host: String, _ port: UInt16) {
            let key = "\(host):\(port)"
            guard seen.insert(key).inserted else { return }
            result.append(Endpoint(host: host, port: port))
        }
        for seed in seeds {
            if let ep = Endpoint.parse(seed) { add(ep.host, ep.port) }
        }
        for (netIndex, net) in networks.enumerated() {
            if deep {
                var hosts = Set<String>()
                var attempts = 0
                while hosts.count < deepIPsPerNetwork && attempts < deepIPsPerNetwork * 4 {
                    attempts += 1
                    hosts.insert("\(net).\(Int.random(in: 1...254))")
                }
                let offset = Int.random(in: 0..<ports.count)
                for (i, host) in hosts.sorted().enumerated() {
                    let port = ports[(netIndex * deepIPsPerNetwork + i + offset) % ports.count]
                    add(host, port)
                }
            } else {
                for _ in 0..<2 {
                    let ip = "\(net).\(Int.random(in: 1...254))"
                    if let port = ports.randomElement() { add(ip, port) }
                }
            }
        }
        return result
    }
}

/// 协作式取消标记（探针在工作线程里轮询它）。
final class CancelFlag {
    private let lock = NSLock()
    private var cancelled = false

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }
}