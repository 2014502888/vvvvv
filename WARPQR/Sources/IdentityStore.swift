import Foundation

/// 身份持久化：Application Support/WARPQR/identities.json
final class IdentityStore {
    static let shared = IdentityStore()
    private let fileURL: URL

    private init() {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("WARPQR", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("identities.json")
    }

    func load() -> [WARPIdentity] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([WARPIdentity].self, from: data)) ?? []
    }

    func save(_ identities: [WARPIdentity]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(identities) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}