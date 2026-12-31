import Foundation
import SwiftUI

enum StreamKind: String, Codable, CaseIterable, Identifiable {
    case live
    case event
    case onDemand

    var id: String { rawValue }

    var label: String {
        switch self {
        case .live: return "Live TV"
        case .event: return "Events"
        case .onDemand: return "On Demand"
        }
    }

    var sectionTitle: String {
        switch self {
        case .live: return "LIVE NOW"
        case .event: return "EVENTS"
        case .onDemand: return "ON DEMAND"
        }
    }
}

enum Sport: String, Codable, CaseIterable, Identifiable {
    case all
    case football
    case basketball
    case baseball
    case combat
    case tennis
    case motorsport
    case hockey
    case cricket
    case entertainment
    case other

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return "All"
        case .football: return "Football"
        case .basketball: return "Basketball"
        case .baseball: return "Baseball"
        case .combat: return "Combat"
        case .tennis: return "Tennis"
        case .motorsport: return "Motorsport"
        case .hockey: return "Hockey"
        case .cricket: return "Cricket"
        case .entertainment: return "Movies & TV"
        case .other: return "Other"
        }
    }

    var icon: String {
        switch self {
        case .all: return "sportscourt.fill"
        case .football: return "soccerball.inverse"
        case .basketball: return "basketball.fill"
        case .baseball: return "baseball.fill"
        case .combat: return "figure.boxing"
        case .tennis: return "tennisball.fill"
        case .motorsport: return "car.fill"
        case .hockey: return "hockey.puck.fill"
        case .cricket: return "cricket.ball.fill"
        case .entertainment: return "film.fill"
        case .other: return "tv.fill"
        }
    }

    var accent: Color {
        switch self {
        case .all: return .red
        case .football: return .green
        case .basketball: return .orange
        case .baseball: return .red
        case .combat: return .pink
        case .tennis: return .yellow
        case .motorsport: return .red
        case .hockey: return .cyan
        case .cricket: return .blue
        case .entertainment: return .purple
        case .other: return .indigo
        }
    }

    var gradient: LinearGradient {
        LinearGradient(
            colors: [accent.opacity(0.7), accent.opacity(0.25), Color.black.opacity(0.9)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

struct StreamItem: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var title: String
    var url: String
    var sourceName: String
    var sourceID: UUID?
    var kind: StreamKind
    var sport: Sport
    var category: String = ""
    var country: String = ""
    var startTime: Date?
    var thumbnailURL: String?
    var note: String = ""
    var isDirectMedia: Bool = false
    var isFavorite: Bool = false
    var lastWatched: Date?
    var resumeSeconds: Double?
    var addedAt: Date = Date()

    var displayHost: String {
        URL(string: url)?.host ?? url
    }

    var isPlayableNatively: Bool {
        guard isDirectMedia else { return false }
        let lower = url.lowercased()
        return lower.contains(".m3u8") || lower.contains(".mp4") || lower.contains(".webm") || lower.contains("/live/")
    }

    var subtitle: String {
        let parts = [country.isEmpty ? nil : country, category.isEmpty ? nil : category, note.isEmpty ? nil : note]
            .compactMap { $0 }
        return parts.isEmpty ? sourceName : parts.joined(separator: " • ")
    }
}

enum SourceKind: String, Codable, CaseIterable, Identifiable {
    case website
    case m3uPlaylist
    case directStream
    case textList
    case xtream
    case manual

    var id: String { rawValue }

    var label: String {
        switch self {
        case .website: return "Website"
        case .m3uPlaylist: return "M3U Playlist"
        case .directStream: return "Direct HLS"
        case .textList: return "Pasted Links"
        case .xtream: return "Xtream / IPTV"
        case .manual: return "Manual"
        }
    }

    var icon: String {
        switch self {
        case .website: return "globe"
        case .m3uPlaylist: return "list.bullet.rectangle"
        case .directStream: return "antenna.radiowaves.left.and.right"
        case .textList: return "doc.on.clipboard"
        case .xtream: return "tv.and.hifispeaker.fill"
        case .manual: return "plus.circle"
        }
    }
}

struct SourceSite: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var url: String
    var name: String
    var kind: SourceKind
    var xtreamUsername: String?
    var xtreamPassword: String?
    var lastScanned: Date?
    var lastError: String?
    var streamCount: Int = 0

    var displayHost: String {
        URL(string: url)?.host ?? url
    }
}

/// Countdown / relative label for scheduled events.
func countdownText(for date: Date) -> String {
    let seconds = Int(date.timeIntervalSinceNow)
    if seconds <= 0 { return "Live now" }
    let days = seconds / 86400
    let hours = (seconds % 86400) / 3600
    let minutes = (seconds % 3600) / 60
    if days > 0 { return "In \(days)d \(hours)h" }
    if hours > 0 { return "In \(hours)h \(minutes)m" }
    return "In \(max(minutes, 1))m"
}
