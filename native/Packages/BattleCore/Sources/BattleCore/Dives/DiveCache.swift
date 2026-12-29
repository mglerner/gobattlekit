import Foundation

/// What to do with the local copies of the published files. Decides only; it touches no disk or network.
public struct DiveCachePlan: Hashable, Sendable {
    /// Wanted, and missing here or of the wrong size (a download that stopped part way).
    public let fetch: [DiveFile]
    /// Names of good local files. Files that are not wanted now but still published are kept.
    public let keep: [String]
    /// Names of .pgdx files that are no longer published. Delete them only once `fetch` has succeeded: until
    /// then they are the only data there is. Files of other kinds are never listed.
    public let evict: [String]

    /// `local` is the size in bytes of each file in the cache directory, by name.
    public init(manifest: DiveManifest, wanted: [DiveFile], local: [String: Int]) {
        let sizes = Dictionary(manifest.files.map { ($0.name, $0.byteCount) }, uniquingKeysWith: { $1 })
        var seen: Set<String> = []
        fetch = wanted.filter { local[$0.name] != $0.byteCount && seen.insert($0.name).inserted }
        keep = local.keys.filter { sizes[$0] == local[$0] }.sorted()
        evict = local.keys.filter { $0.hasSuffix(".pgdx") && sizes[$0] == nil }.sorted()
    }
}

public enum DiveUpdateError: Error, Hashable, Sendable {
    case noManifest
    /// Still missing after the manifest was fetched again.
    case missingFile(String)
}

/// Brings a directory of dives up to date. The caller supplies the network and the disk.
public struct DiveUpdate: Sendable {
    public let manifest: DiveManifest
    /// Every wanted file, downloaded or already there.
    public let files: [DiveFile]
    /// Safe to delete now.
    public let evict: [String]

    /// Downloads what is missing.
    ///
    /// A new bake replaces every file, so a manifest from before it names files that are gone. When one is
    /// missing, the manifest is fetched again, once, and `wanted` is asked again.
    ///
    /// - Parameters:
    ///   - manifest: the one in the cache, or nil to fetch it first.
    ///   - wanted: picks files from a manifest.
    ///   - get: fetches a file by its name beside the manifest; nil means HTTP 404. It must not answer
    ///     `manifest.json` from a cache.
    ///   - save: stores a file by name. A dive is decoded in full first, so a damaged one is never stored. A
    ///     new manifest comes last, so a stored manifest never names a wanted file that was not stored.
    @concurrent
    public static func run(
        manifest cached: DiveManifest?, local: [String: Int],
        wanted: @Sendable (DiveManifest) -> [DiveFile],
        get: @Sendable (String) async throws -> Data?,
        save: @Sendable (String, Data) async throws -> Void
    ) async throws -> DiveUpdate {
        var local = local
        var newManifest: Data?

        func fetchManifest() async throws -> DiveManifest {
            guard let json = try await get(DiveManifest.fileName) else { throw DiveUpdateError.noManifest }
            newManifest = json
            return try DiveManifest(json)
        }
        /// The name of the first file that is gone, or nil when all are stored.
        func download(_ files: [DiveFile]) async throws -> String? {
            for file in files {
                guard let data = try await get(file.name) else { return file.name }
                _ = try DiveCore(data, publishedAs: file)
                try await save(file.name, data)
                local[file.name] = data.count
            }
            return nil
        }

        var manifest: DiveManifest
        if let cached { manifest = cached } else { manifest = try await fetchManifest() }
        var files = wanted(manifest)
        var gone = try await download(DiveCachePlan(manifest: manifest, wanted: files, local: local).fetch)
        if gone != nil, newManifest == nil {
            manifest = try await fetchManifest()
            files = wanted(manifest)
            gone = try await download(DiveCachePlan(manifest: manifest, wanted: files, local: local).fetch)
        }
        if let gone { throw DiveUpdateError.missingFile(gone) }
        if let newManifest { try await save(DiveManifest.fileName, newManifest) }
        return DiveUpdate(manifest: manifest, files: files,
                          evict: DiveCachePlan(manifest: manifest, wanted: files, local: local).evict)
    }
}
