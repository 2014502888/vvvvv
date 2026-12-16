import Foundation
import CryptoKit

/// 用 BSD UDP socket 发真实 WireGuard 握手包测速。
/// 收到 type=2 响应即视为该端点可用，返回最小 RTT（毫秒）。
enum EndpointProbe {
    static func probe(endpoint: Endpoint, identity: WARPIdentity, timeout: Double, attempts: Int = 2, cancel: CancelFlag? = nil) -> Double? {
        guard let privData = Data(base64Encoded: identity.privateKey),
              let priv = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: privData),
              let pubRaw = Data(base64Encoded: identity.publicKey),
              let serverRaw = Data(base64Encoded: identity.peerPublicKey) else { return nil }

        var best: Double?
        for _ in 0..<max(1, attempts) {
            if cancel?.isCancelled == true { break }
            if let rtt = single(endpoint: endpoint, privateKey: priv, publicRaw: pubRaw, serverRaw: serverRaw, timeout: timeout, cancel: cancel) {
                if best == nil || rtt < best! { best = rtt }
                break
            }
        }
        return best
    }

    static func single(
        endpoint: Endpoint,
        privateKey: Curve25519.KeyAgreement.PrivateKey,
        publicRaw: Data,
        serverRaw: Data,
        timeout: Double,
        cancel: CancelFlag? = nil
    ) -> Double? {
        guard let message = try? WireGuardHandshake.buildInitiation(
            staticPrivate: privateKey,
            staticPublicRaw: publicRaw,
            serverPublicRaw: serverRaw
        ) else { return nil }
        guard let hostCString = endpoint.host.cString(using: .utf8) else { return nil }

        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return nil }
        defer { close(fd) }

        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = endpoint.port.bigEndian
        guard inet_pton(AF_INET, hostCString, &address.sin_addr) == 1 else { return nil }

        let start = DispatchTime.now().uptimeNanoseconds
        let sent: Int = message.withUnsafeBytes { rawBuf in
            withUnsafePointer(to: &address) { addrPtr in
                addrPtr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    sendto(fd, rawBuf.baseAddress, message.count, 0, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        guard sent == message.count else { return nil }

        let deadline = start + UInt64(timeout * 1_000_000_000)
        var buffer = [UInt8](repeating: 0, count: 2048)
        while true {
            if cancel?.isCancelled == true { return nil }
            let now = DispatchTime.now().uptimeNanoseconds
            if now >= deadline { return nil }
            let remainMs = Int32(max(1, min(200, (deadline - now) / 1_000_000)))
            var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ready = poll(&pfd, 1, remainMs)
            if ready < 0 { return nil }
            if ready == 0 { continue }

            let n = recvfrom(fd, &buffer, buffer.count, 0, nil, nil)
            if n >= 4 {
                let type = UInt32(buffer[0])
                    | (UInt32(buffer[1]) << 8)
                    | (UInt32(buffer[2]) << 16)
                    | (UInt32(buffer[3]) << 24)
                if type == 2 {
                    let elapsed = DispatchTime.now().uptimeNanoseconds - start
                    return Double(elapsed) / 1_000_000.0
                }
                // type 3（cookie reply）等情况继续等
            }
        }
    }
}

/// 分批并发跑握手探测（每批 concurrency 个），返回按 RTT 升序排列的可用节点。
final class ProbeEngine {
    static func run(
        candidates: [Endpoint],
        identity: WARPIdentity,
        timeout: Double,
        concurrency: Int,
        cancel: CancelFlag,
        progress: @escaping (_ done: Int, _ found: ProbeResultItem?) -> Void
    ) -> [ProbeResultItem] {
        let lock = NSLock()
        var doneCount = 0
        var found: [ProbeResultItem] = []
        let worker = DispatchQueue(label: "warpqr.probe", qos: .userInitiated, attributes: .concurrent)
        let batchSize = max(1, concurrency)

        var index = 0
        while index < candidates.count {
            if cancel.isCancelled { break }
            let end = min(index + batchSize, candidates.count)
            let batch = Array(candidates[index..<end])
            index = end
            let group = DispatchGroup()
            for ep in batch {
                group.enter()
                worker.async {
                    let rtt = EndpointProbe.probe(endpoint: ep, identity: identity, timeout: timeout, cancel: cancel)
                    lock.lock()
                    doneCount += 1
                    var item: ProbeResultItem?
                    if let rtt = rtt {
                        item = ProbeResultItem(endpoint: ep, rttMs: rtt)
                        found.append(item!)
                    }
                    let done = doneCount
                    lock.unlock()
                    progress(done, item)
                    group.leave()
                }
            }
            group.wait()
        }

        lock.lock()
        let sorted = found.sorted { $0.rttMs < $1.rttMs }
        lock.unlock()
        return sorted
    }
}