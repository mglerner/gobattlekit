import BattleCore
import Foundation
import Synchronization

/// What there is to compare copies of a species by.
enum DiveAvailability: Sendable {
    /// It came with the app.
    case bundled(DiveCore)
    /// It is on this phone, from a download now or before.
    case cached(DiveCore)
    /// Not on this phone, and it could not be downloaded.
    case unavailable(DownloadProblem)
    /// pogodives.com has nothing about this species in this league.
    case notPublished

    var core: DiveCore? {
        switch self {
        case .bundled(let core), .cached(let core): core
        case .unavailable, .notPublished: nil
        }
    }
}

/// Which dive is wanted: always the plain league and its PvPoke default pool, never a cup.
struct DiveRequest: Hashable, Sendable {
    let species: SpeciesID
    let league: League
    var movesetIndex = 0
    var levelCap = DiveLevelCap.standard
}

/// The published dives that are on this phone. A species is downloaded when it is first asked for.
actor DiveLibrary {
    static let site = URL(string: "https://pogodives.com/meta/data/")!

    private let folder: URL
    /// Where the app's own files are, by the names they are published under. Their list has a name of its own.
    private let bundle: URL?
    static let bundledListName = "dives_manifest.json"
    private let transport: any Transport
    private let now: @Sendable () -> Date
    private let capacity: Int
    /// The list, so that its thousands of entries are decoded once.
    private var loaded: (manifest: DiveManifest, until: Date)?

    /// - Parameter capacity: Bytes. Past it, the files used longest ago go.
    init(folder: URL, bundle: URL?, transport: any Transport, now: @escaping @Sendable () -> Date, capacity: Int = 30_000_000) {
        (self.folder, self.bundle, self.transport, self.now, self.capacity) = (folder, bundle, transport, now, capacity)
    }

    private var manifestCache: FileCache { FileCache(url: folder.appending(path: "manifest.download")) }

    func dive(_ request: DiveRequest, in species: SpeciesTable) async -> DiveAvailability {
        let list = await manifest(force: false)
        guard let manifest = list.manifest else { return .unavailable(list.problem ?? .unreadable) }
        let wanted: @Sendable (DiveManifest) -> [DiveFile] = { Self.file(for: request, in: $0, species).map { [$0] } ?? [] }
        guard let file = wanted(manifest).first else {
            // The app's own list has only what comes with the app, so it cannot say that.
            return list.isPublished ? .notPublished : .unavailable(list.problem ?? .unreadable)
        }
        if let known = await stored(file) { return known }

        do {
            let update = try await update(manifest, wanted)
            loaded?.manifest = update.manifest
            for name in update.evict { try? FileManager.default.removeItem(at: folder.appending(path: name)) }
            guard let file = update.files.first else { return .notPublished }
            guard let new = await stored(file) else { return .unavailable(.unreadable) }
            makeRoom(keeping: file.name)
            return new
        } catch {
            return .unavailable(DownloadProblem(error))
        }
    }

    /// Asks for a newer list, if there is one here already: the first is only downloaded with the first dive.
    func refreshList() async -> DownloadProblem? {
        manifestCache.open() == nil ? nil : await manifest(force: true).problem
    }

    /// The dives on this phone.
    func usage() -> (files: Int, bytes: Int) {
        let sizes = localSizes()
        return (sizes.count, sizes.values.reduce(0, +))
    }

    // MARK: -

    /// The species' own file; if there is none, that of a variant which stands for it, such as "Minior (Core only)".
    private static func file(for request: DiveRequest, in manifest: DiveManifest, _ species: SpeciesTable) -> DiveFile? {
        manifest.files(for: request.species, in: species).first { $0.league == request.league && $0.cup == nil }.flatMap {
            manifest.file(league: request.league, species: $0.species, isShadow: $0.isShadow,
                          movesetIndex: request.movesetIndex, levelCap: request.levelCap)
        }
    }

    /// - Returns: `isPublished` is false for the list of the app's own files.
    private func manifest(force: Bool) async -> (manifest: DiveManifest?, isPublished: Bool, problem: DownloadProblem?) {
        if !force, let loaded, now() < loaded.until { return (loaded.manifest, true, nil) }
        let (data, problem) = await download(Self.site.appending(path: DiveManifest.fileName), into: manifestCache, force: force,
                                             by: transport, now: now, isReadable: { (try? DiveManifest($0)) != nil })
        let own = data ?? bundle.flatMap { try? Data(contentsOf: $0.appending(path: Self.bundledListName)) }
        guard let manifest = own.flatMap({ try? DiveManifest($0) }) else { return (nil, false, problem) }
        if problem == nil { loaded = (manifest, now() + CachedDownload.timeToLive) }
        return (manifest, data != nil, problem)
    }

    /// A good copy of the file from this phone. A damaged one is removed.
    private func stored(_ file: DiveFile) async -> DiveAvailability? {
        let url = folder.appending(path: file.name)
        if let data = try? Data(contentsOf: url) {
            if let core = try? await DiveCore.decode(data, publishedAs: file) {
                // When it was last used, for `makeRoom`.
                try? FileManager.default.setAttributes([.modificationDate: now()], ofItemAtPath: url.path)
                return .cached(core)
            }
            try? FileManager.default.removeItem(at: url)
        }
        guard let own = bundle?.appending(path: file.name), let data = try? Data(contentsOf: own),
              let core = try? await DiveCore.decode(data, publishedAs: file) else { return nil }
        return .bundled(core)
    }

    /// Downloads what `wanted` picks. If it is gone from the site, there has been a new bake: `DiveUpdate` then asks
    /// for the list again, here with the validators of the old one, and picks from the new.
    private func update(_ manifest: DiveManifest,
                        _ wanted: @escaping @Sendable (DiveManifest) -> [DiveFile]) async throws -> DiveUpdate {
        try FileCache.makeFolder(folder)
        let (folder, transport, now, cache) = (folder, transport, now, manifestCache)
        let validators = Mutex(CacheValidators())
        return try await DiveUpdate.run(manifest: manifest, local: localSizes(), wanted: wanted) { name in
            let old = name == DiveManifest.fileName ? cache.read() : nil
            let response = try await transport.get(Self.site.appending(path: name), old?.validators ?? .init())
            switch response.status {
            case 200..<300:
                if name == DiveManifest.fileName { validators.withLock { $0 = response.validators } }
                return response.data
            case 304:
                validators.withLock { $0 = old?.validators ?? .init() }
                return old?.data
            case 404, 410: return nil
            default: throw DownloadProblem.serverProblem
            }
        } save: { name, data in
            if name == DiveManifest.fileName {
                try cache.write(CachedFile(data: data, checkedAt: now(), validators: validators.withLock { $0 }))
            } else {
                try data.write(to: folder.appending(path: name), options: .atomic)
            }
        }
    }

    private func localFiles() -> [(url: URL, size: Int, used: Date)] {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        let all = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))
        return (all ?? []).filter { $0.pathExtension == "pgdx" }.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: keys), let size = values.fileSize else { return nil }
            return (url, size, values.contentModificationDate ?? .distantPast)
        }
    }

    private func localSizes() -> [String: Int] {
        Dictionary(localFiles().map { ($0.url.lastPathComponent, $0.size) }, uniquingKeysWith: { $1 })
    }

    private func makeRoom(keeping name: String) {
        let files = localFiles().sorted { $0.used < $1.used }
        var total = files.map(\.size).reduce(0, +)
        for file in files where total > capacity && file.url.lastPathComponent != name {
            try? FileManager.default.removeItem(at: file.url)
            total -= file.size
        }
    }
}
