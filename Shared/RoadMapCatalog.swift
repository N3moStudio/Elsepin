import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// The bundled index contains occupied 0.05° tiles, never individual speeds.
/// It suggests downloads locally, even before the phone has a network connection.
struct RoadMapCatalog: Sendable {
    struct Region: Decodable, Equatable, Sendable {
        let code: String
        let name: String
        let file: String
        let bytes: Int
        let sha256: String

        var url: URL {
            URL(string: "https://raw.githubusercontent.com/N3moStudio/Elsepin/97c3a370eade9a9db05f90f4bf356b1def053283/")!
                .appendingPathComponent(file)
        }

        #if canImport(CryptoKit)
        func verify(_ url: URL) throws {
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true, values.fileSize == bytes else {
                throw Problem.badDownload
            }
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard digest == sha256 else { throw Problem.badDownload }
        }
        #endif
    }

    enum Problem: LocalizedError {
        case missingIndex, badDownload
        var errorDescription: String? {
            switch self {
            case .missingIndex: return "The map list is unavailable. You can still import a map from Files."
            case .badDownload: return "The map didn’t pass its download check. Try downloading it again."
            }
        }
    }

    private struct Entry: Decodable, Sendable {
        let region: Region
        let keys: Set<UInt32>

        enum CodingKeys: String, CodingKey { case tiles }

        init(from decoder: Decoder) throws {
            region = try Region(from: decoder)
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let tiles = try container.decode(Data.self, forKey: .tiles)
            guard !tiles.isEmpty, tiles.count.isMultiple(of: 4),
                  region.code.count == 2, region.sha256.count == 64,
                  region.file.hasPrefix("us-"), region.file.hasSuffix(".elspeeds"),
                  !region.file.contains("/"), (36...RoadLimitMap.maximumBytes).contains(region.bytes)
            else { throw Problem.missingIndex }
            keys = tiles.withUnsafeBytes { raw in
                Set(stride(from: 0, to: raw.count, by: 4).map { index in
                    UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: index, as: UInt32.self))
                })
            }
        }
    }

    private let entries: [Entry]

    init(data: Data) throws {
        entries = try JSONDecoder().decode([Entry].self, from: data)
        guard !entries.isEmpty, Set(entries.map { $0.region.code }).count == entries.count else {
            throw Problem.missingIndex
        }
    }

    static let bundled: RoadMapCatalog? = {
        guard let url = Bundle.main.url(forResource: "RoadMaps", withExtension: "json") else { return nil }
        return try? RoadMapCatalog(data: Data(contentsOf: url))
    }()

    func regions(for track: RouteTrack) throws -> [Region] {
        guard track.length <= RoadLimitMap.maximumRouteMetres else { throw RoadLimitMap.Problem.tooLong }
        var touched = Set<UInt32>()
        // Include interior points of long GPX legs. Pad the sample by more
        // than half a step at US latitudes so a short tile crossing counts.
        let steps = max(1, Int(ceil(track.length / 200)))
        for step in 0...steps {
            if step.isMultiple(of: 256) { try Task.checkCancellation() }
            let p = track.point(at: track.length * Double(step) / Double(steps))
            let x = (p.longitude + 180) * 20, y = (p.latitude + 90) * 20
            for row in Int(floor(y - 0.03))...Int(floor(y + 0.03)) where (0..<3600).contains(row) {
                for column in Int(floor(x - 0.08))...Int(floor(x + 0.08)) where (0..<7200).contains(column) {
                    touched.insert(UInt32(row * 7200 + column))
                }
            }
        }
        return entries.compactMap { $0.keys.isDisjoint(with: touched) ? nil : $0.region }
    }
}
