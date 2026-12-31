import Foundation
import SwiftUI

@MainActor
final class StreamStore: ObservableObject {
    @Published private(set) var streams: [StreamItem] = []
    @Published private(set) var sources: [SourceSite] = []
    @Published var isScanning = false
    @Published var statusMessage: String?

    private let streamsKey = "streamhub_streams_v3"
    private let sourcesKey = "streamhub_sources_v3"
    private var activeScanner: SiteScanner?

    init() {
        load()
    }

    // MARK: - Queries

    func streams(for kind: StreamKind, country: String = "", category: String = "", favoritesOnly: Bool = false, search: String = "") -> [StreamItem] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = streams.filter { item in
            guard item.kind == kind else { return false }
            if favoritesOnly && !item.isFavorite { return false }
            if !country.isEmpty && country != "All" && item.country != country { return false }
            if !category.isEmpty && category != "All" && item.category != category { return false }
            if query.isEmpty { return true }
            return item.title.lowercased().contains(query)
                || item.sourceName.lowercased().contains(query)
                || item.category.lowercased().contains(query)
                || item.country.lowercased().contains(query)
                || item.sport.label.lowercased().contains(query)
        }
        return sort(filtered)
    }

    var continueWatching: [StreamItem] {
        streams
            .filter { $0.lastWatched != nil }
            .sorted { ($0.lastWatched ?? .distantPast) > ($1.lastWatched ?? .distantPast) }
    }

    var myList: [StreamItem] {
        sort(streams.filter { $0.isFavorite })
    }

    var liveNow: [StreamItem] {
        sort(streams.filter { $0.kind == .live })
    }

    var upcomingEvents: [StreamItem] {
        sort(streams.filter { $0.kind == .event })
    }

    var countries: [String] {
        let set = Set(streams.compactMap { $0.country.isEmpty ? nil : $0.country })
        return ["All"] + set.sorted()
    }

    var categories: [String] {
        let set = Set(streams.compactMap { $0.category.isEmpty ? nil : $0.category })
        return ["All"] + set.sorted()
    }

    func sort(_ items: [StreamItem]) -> [StreamItem] {
        items.sorted { lhs, rhs in
            if lhs.kind != rhs.kind { return kindRank(lhs.kind) < kindRank(rhs.kind) }
            switch lhs.kind {
            case .event:
                return (lhs.startTime ?? .distantFuture) < (rhs.startTime ?? .distantFuture)
            case .onDemand:
                return lhs.addedAt > rhs.addedAt
            case .live:
                if lhs.country != rhs.country { return lhs.country < rhs.country }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
        }
    }

    private func kindRank(_ kind: StreamKind) -> Int {
        switch kind {
        case .live: return 0
        case .event: return 1
        case .onDemand: return 2
        }
    }

    // MARK: - Mutations

    func add(source: SourceSite, streams newStreams: [StreamItem]) {
        var site = source
        let clean = deduplicate(newStreams)
        streams.append(contentsOf: clean)
        site.streamCount = clean.count
        site.lastScanned = Date()
        site.lastError = nil
        sources.removeAll { $0.id == site.id }
        sources.append(site)
        save()
    }

    func addManualStream(_ item: StreamItem) {
        let site = SourceSite(url: item.url, name: item.sourceName, kind: .manual, lastScanned: Date(), streamCount: 1)
        add(source: site, streams: [item])
    }

    func toggleFavorite(_ item: StreamItem) {
        guard let index = streams.firstIndex(where: { $0.id == item.id }) else { return }
        streams[index].isFavorite.toggle()
        save()
    }

    func markWatched(_ item: StreamItem, resumeSeconds: Double? = nil) {
        guard let index = streams.firstIndex(where: { $0.id == item.id }) else { return }
        streams[index].lastWatched = Date()
        if let resumeSeconds = resumeSeconds { streams[index].resumeSeconds = resumeSeconds }
        save()
    }

    func updateStream(_ item: StreamItem) {
        guard let index = streams.firstIndex(where: { $0.id == item.id }) else { return }
        streams[index] = item
        save()
    }

    func removeStreams(withIDs ids: Set<UUID>) {
        streams.removeAll { ids.contains($0.id) }
        recalculateCounts()
        save()
    }

    func removeSource(_ source: SourceSite) {
        sources.removeAll { $0.id == source.id }
        streams.removeAll { $0.sourceID == source.id }
        save()
    }

    func resolveDirectLink(for item: StreamItem) {
        guard !item.isPlayableNatively else { return }
        isScanning = true
        statusMessage = "Looking for a direct stream in \(item.displayHost)…"
        let source = SourceSite(url: item.url, name: item.sourceName, kind: .website)
        let scanner = SiteScanner()
        activeScanner = scanner
        scanner.scan(source: source) { [weak self] discovered, _, _ in
            Task { @MainActor in
                guard let self = self else { return }
                self.isScanning = false
                if let direct = discovered.first(where: { $0.isPlayableNatively }) {
                    var updated = item
                    updated.url = direct.url
                    updated.isDirectMedia = true
                    updated.note = "Direct link from \(item.displayHost)"
                    self.updateStream(updated)
                    self.statusMessage = "Direct stream found — playing natively."
                } else {
                    self.statusMessage = "No direct stream found; using the web player."
                }
                self.activeScanner = nil
            }
        }
    }

    func scanAllSources() {
        let refreshable = sources.filter { $0.kind != .manual }
        guard !refreshable.isEmpty else { return }
        isScanning = true
        statusMessage = "Refreshing \(refreshable.count) source\(refreshable.count == 1 ? "" : "s")…"
        scanNext(refreshable, index: 0)
    }

    private func scanNext(_ sites: [SourceSite], index: Int) {
        guard index < sites.count else {
            isScanning = false
            statusMessage = "Sources refreshed."
            activeScanner = nil
            return
        }
        let site = sites[index]
        let scanner = SiteScanner()
        activeScanner = scanner
        scanner.scan(source: site) { [weak self] discovered, updatedSource, error in
            Task { @MainActor in
                guard let self = self else { return }
                let oldIDs = Set(self.streams.filter { $0.sourceID == site.id }.map(\.id))
                var favorites: [String: StreamItem] = [:]
                for item in self.streams where item.sourceID == site.id && item.isFavorite {
                    favorites[item.url] = item
                }
                self.removeStreams(withIDs: oldIDs)
                var siteToSave = updatedSource
                if let error = error {
                    siteToSave.lastError = error
                } else {
                    let merged = discovered.map { item -> StreamItem in
                        var copy = item
                        if let previous = favorites[item.url] {
                            copy.isFavorite = previous.isFavorite
                            copy.lastWatched = previous.lastWatched
                            copy.resumeSeconds = previous.resumeSeconds
                        }
                        return copy
                    }
                    self.streams.append(contentsOf: self.deduplicate(merged))
                }
                siteToSave.lastScanned = Date()
                siteToSave.streamCount = self.streams.filter { $0.sourceID == site.id }.count
                self.sources.removeAll { $0.id == site.id }
                self.sources.append(siteToSave)
                self.save()
                self.statusMessage = "Refreshed \(index + 1) of \(sites.count)…"
                self.scanNext(sites, index: index + 1)
            }
        }
    }

    private func deduplicate(_ items: [StreamItem]) -> [StreamItem] {
        var seenURLs = Set<String>()
        var result: [StreamItem] = []
        for item in items {
            let key = canonical(item.url)
            if seenURLs.contains(key) { continue }
            seenURLs.insert(key)
            result.append(item)
        }
        return result
    }

    private func canonical(_ url: String) -> String {
        var trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.hasSuffix("/") { trimmed.removeLast() }
        return trimmed
    }

    private func recalculateCounts() {
        sources = sources.map { source in
            var copy = source
            copy.streamCount = streams.filter { $0.sourceID == source.id }.count
            return copy
        }
    }

    // MARK: - Persistence

    private func save() {
        if let streamData = try? JSONEncoder().encode(streams) {
            UserDefaults.standard.set(streamData, forKey: streamsKey)
        }
        if let sourceData = try? JSONEncoder().encode(sources) {
            UserDefaults.standard.set(sourceData, forKey: sourcesKey)
        }
    }

    private func load() {
        if let data = UserDefaults.standard.data(forKey: streamsKey),
           let decoded = try? JSONDecoder().decode([StreamItem].self, from: data) {
            streams = decoded
        }
        if let data = UserDefaults.standard.data(forKey: sourcesKey),
           let decoded = try? JSONDecoder().decode([SourceSite].self, from: data) {
            sources = decoded
        }
        recalculateCounts()
    }
}
