import Foundation

/// 纯 Swift 的 BLAKE2s（RFC 7693）。
/// CryptoKit 没有 BLAKE2s，而 WireGuard 的 Noise 握手必须用它：
/// 哈希、HMAC-BLAKE2s 派生 KDF、MAC1 的 keyed BLAKE2s-128。
enum Blake2s {
    private static let iv: [UInt32] = [
        0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A,
        0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19
    ]

    private static let sigma: [[Int]] = [
        [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15],
        [14, 10, 4, 8, 9, 15, 13, 6, 1, 12, 0, 2, 11, 7, 5, 3],
        [11, 8, 12, 0, 5, 2, 15, 13, 10, 14, 3, 6, 7, 1, 9, 4],
        [7, 9, 3, 1, 13, 12, 11, 14, 2, 6, 5, 10, 4, 0, 15, 8],
        [9, 0, 5, 7, 2, 4, 10, 15, 14, 1, 11, 12, 6, 8, 3, 13],
        [2, 12, 6, 10, 0, 11, 8, 3, 4, 13, 7, 5, 15, 14, 1, 9],
        [12, 5, 1, 15, 14, 13, 4, 10, 0, 7, 6, 3, 9, 2, 8, 11],
        [13, 11, 7, 14, 12, 1, 3, 9, 5, 0, 15, 4, 8, 6, 2, 10],
        [6, 15, 14, 9, 11, 3, 0, 8, 12, 2, 13, 7, 1, 4, 10, 5],
        [10, 2, 8, 4, 7, 6, 1, 5, 15, 11, 9, 14, 3, 12, 13, 0]
    ]

    static func hash(_ input: Data, outLen: Int = 32, key: Data = Data()) -> Data {
        Data(hash([UInt8](input), outLen: outLen, key: [UInt8](key)))
    }

    static func hash(_ input: [UInt8], outLen: Int = 32, key: [UInt8] = []) -> [UInt8] {
        var h = iv
        h[0] ^= 0x01010000 ^ (UInt32(key.count) << 8) ^ UInt32(outLen)

        var blocks: [UInt8] = []
        blocks.reserveCapacity(input.count + 64)
        if !key.isEmpty {
            blocks.append(contentsOf: key.prefix(64))
            blocks.append(contentsOf: [UInt8](repeating: 0, count: max(0, 64 - key.count)))
        }
        blocks.append(contentsOf: input)

        var counter: UInt64 = 0
        if blocks.isEmpty {
            compress(&h, block: [UInt8](repeating: 0, count: 64), counter: 0, last: true)
        } else {
            var offset = 0
            while offset < blocks.count {
                let remaining = blocks.count - offset
                let n = min(64, remaining)
                let isLast = remaining <= 64
                var block = [UInt8](repeating: 0, count: 64)
                block.replaceSubrange(0..<n, with: blocks[offset..<(offset + n)])
                counter += UInt64(n)
                compress(&h, block: block, counter: counter, last: isLast)
                offset += n
            }
        }

        var out: [UInt8] = []
        out.reserveCapacity(32)
        for word in h {
            out.append(UInt8(truncatingIfNeeded: word))
            out.append(UInt8(truncatingIfNeeded: word >> 8))
            out.append(UInt8(truncatingIfNeeded: word >> 16))
            out.append(UInt8(truncatingIfNeeded: word >> 24))
        }
        return Array(out.prefix(outLen))
    }

    private static func compress(_ h: inout [UInt32], block: [UInt8], counter: UInt64, last: Bool) {
        var m = [UInt32](repeating: 0, count: 16)
        for i in 0..<16 {
            m[i] = UInt32(block[i * 4])
                | (UInt32(block[i * 4 + 1]) << 8)
                | (UInt32(block[i * 4 + 2]) << 16)
                | (UInt32(block[i * 4 + 3]) << 24)
        }
        var v = [UInt32](repeating: 0, count: 16)
        for i in 0..<8 {
            v[i] = h[i]
            v[i + 8] = iv[i]
        }
        v[12] ^= UInt32(truncatingIfNeeded: counter)
        v[13] ^= UInt32(truncatingIfNeeded: counter >> 32)
        if last { v[14] = ~v[14] }

        for r in 0..<10 {
            let s = sigma[r]
            g(&v, 0, 4, 8, 12, m[s[0]], m[s[1]])
            g(&v, 1, 5, 9, 13, m[s[2]], m[s[3]])
            g(&v, 2, 6, 10, 14, m[s[4]], m[s[5]])
            g(&v, 3, 7, 11, 15, m[s[6]], m[s[7]])
            g(&v, 0, 5, 10, 15, m[s[8]], m[s[9]])
            g(&v, 1, 6, 11, 12, m[s[10]], m[s[11]])
            g(&v, 2, 7, 8, 13, m[s[12]], m[s[13]])
            g(&v, 3, 4, 9, 14, m[s[14]], m[s[15]])
        }

        for i in 0..<8 {
            h[i] ^= v[i] ^ v[i + 8]
        }
    }

    @inline(__always)
    private static func g(_ v: inout [UInt32], _ a: Int, _ b: Int, _ c: Int, _ d: Int, _ x: UInt32, _ y: UInt32) {
        v[a] = v[a] &+ v[b] &+ x
        v[d] = rotr(v[d] ^ v[a], 16)
        v[c] = v[c] &+ v[d]
        v[b] = rotr(v[b] ^ v[c], 12)
        v[a] = v[a] &+ v[b] &+ y
        v[d] = rotr(v[d] ^ v[a], 8)
        v[c] = v[c] &+ v[d]
        v[b] = rotr(v[b] ^ v[c], 7)
    }

    @inline(__always)
    private static func rotr(_ x: UInt32, _ n: UInt32) -> UInt32 {
        (x >> n) | (x << (32 - n))
    }
}