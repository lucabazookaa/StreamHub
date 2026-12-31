import Foundation

/// Turns raw titles, links, and M3U/Xtream metadata into LivePass-style categorized streams.
enum StreamClassifier {

    // MARK: - Keyword tables

    private static let sportTokens: [(Sport, Set<String>)] = [
        (.football, ["football", "soccer", "futbol", "fútbol", "nfl", "mls", "uefa", "champions", "liga", "premier", "serie", "bundesliga", "copa", "worldcup", "matchday", "fifa"]),
        (.basketball, ["basketball", "basquet", "básquet", "basquetbol", "nba", "wnba", "euroleague", "ncaab", "hoops"]),
        (.baseball, ["baseball", "beisbol", "béisbol", "mlb", "npb", "homerun"]),
        (.combat, ["ufc", "mma", "boxing", "boxeo", "wwe", "wrestling", "lucha", "fight", "pelea", "bjj", "kickboxing"]),
        (.tennis, ["tennis", "atp", "wta", "wimbledon", "usopen", "roland", "slam"]),
        (.motorsport, ["formula", "motogp", "nascar", "rally", "racing", "carrera", "motorsport", "grandprix", "speedway", "f1"]),
        (.hockey, ["hockey", "nhl", "puck", "stanley", "khl"]),
        (.cricket, ["cricket", "ipl", "t20", "wicket", "bcci", "testmatch"]),
        (.entertainment, ["movie", "movies", "pelicula", "película", "cinema", "series", "serie", "tvshow", "show", "documentary", "documental", "kids", "news", "noticias", "entertainment", "channel", "canal"])
    ]

    private static let onDemandMarkers: Set<String> = [
        "vod", "movie", "movies", "pelicula", "película", "cinema", "series", "tvshow",
        "replay", "highlight", "highlights", "clip", "clips", "moment", "moments",
        "goal", "goals", "gol", "goles", "fullmatch", "recap", "resumen", "grabacion",
        "grabación", "repetición", "ondemand", "catchup", "catch up", "episode", "episodio"
    ]

    private static let eventMarkers: Set<String> = [
        "event", "eventos", "upcoming", "next", "soon", "schedule", "calendar", "kickoff",
        "starts", "starting", "próximo", "proximo", "horario", "programación", "empieza",
        "comienza", "tonight", "today", "hoy", "mañana", "manana", "tomorrow", "fixture",
        "matchday", "live now", "en vivo"
    ]

    private static let countries: [(String, Set<String>)] = [
        ("United States", ["united states", "usa", "u.s.a", "america", "estados unidos"]),
        ("United Kingdom", ["united kingdom", "britain", "england", "reino unido", "uk tv"]),
        ("Canada", ["canada", "canadá"]),
        ("Mexico", ["mexico", "méxico", "mexicana"]),
        ("Spain", ["spain", "españa", "espanola"]),
        ("Argentina", ["argentina"]),
        ("Brazil", ["brazil", "brasil"]),
        ("Germany", ["germany", "deutschland", "alemania"]),
        ("Italy", ["italy", "italia"]),
        ("France", ["france", "francia"]),
        ("Netherlands", ["netherlands", "holanda", "paises bajos"]),
        ("Portugal", ["portugal"]),
        ("Chile", ["chile"]),
        ("Colombia", ["colombia"]),
        ("Japan", ["japan", "japón"]),
        ("Turkey", ["turkey", "türkiye", "turquia"]),
        ("India", ["india"]),
        ("Australia", ["australia"]),
        ("Poland", ["poland", "polonia"]),
        ("Sweden", ["sweden", "suecia"]),
        ("Russia", ["russia", "rusia"]),
        ("International", ["international", "world", "global", "worldwide"])
    ]

    private static let countryCodes: [String: String] = [
        "US": "United States", "GB": "United Kingdom", "UK": "United Kingdom",
        "CA": "Canada", "MX": "Mexico", "ES": "Spain", "AR": "Argentina",
        "BR": "Brazil", "DE": "Germany", "IT": "Italy", "FR": "France",
        "NL": "Netherlands", "PT": "Portugal", "CL": "Chile", "CO": "Colombia",
        "JP": "Japan", "TR": "Turkey", "IN": "India", "AU": "Australia",
        "PL": "Poland", "SE": "Sweden", "RU": "Russia"
    ]

    // MARK: - Classification

    struct Result {
        var kind: StreamKind
        var sport: Sport
        var title: String
        var startTime: Date?
        var country: String
        var category: String
    }

    static func classify(
        title: String,
        url: String,
        group: String? = nil,
        fallbackKind: StreamKind? = nil
    ) -> Result {
        let cleanTitle = clean(title)
        let context = "\(cleanTitle) \(group ?? "") \(url)"
        let tokens = tokenize(context)
        let lower = context.lowercased()
        let sport = detectSport(in: tokens, text: lower)
        let startTime = detectDate(in: context)
        let country = detectCountry(in: context, tokens: tokens)
        let category = clean(group ?? "")

        var kind: StreamKind
        let onDemandContext = "\(cleanTitle) \(group ?? "")"
        if containsMarker(onDemandMarkers, in: tokenize(onDemandContext), text: onDemandContext.lowercased()) {
            kind = .onDemand
        } else if containsMarker(eventMarkers, in: tokens, text: lower) || startTime != nil {
            kind = .event
        } else if let fallbackKind = fallbackKind {
            kind = fallbackKind
        } else {
            kind = .live
        }

        // A dated sports listing is an event, even when its title mentions "highlights".
        if startTime != nil && kind == .onDemand && !containsMarker(onDemandMarkers, in: tokenize(onDemandContext), text: onDemandContext.lowercased()) {
            kind = .event
        }

        let resolvedSport: Sport
        if kind == .onDemand && sport == .other {
            resolvedSport = .entertainment
        } else {
            resolvedSport = sport
        }

        return Result(
            kind: kind,
            sport: resolvedSport,
            title: cleanTitle,
            startTime: startTime,
            country: country,
            category: category
        )
    }

    private static func tokenize(_ text: String) -> Set<String> {
        Set(text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
    }

    private static func containsMarker(_ markers: Set<String>, in tokens: Set<String>, text: String) -> Bool {
        for marker in markers {
            if marker.contains(" ") {
                if text.contains(marker) { return true }
            } else if tokens.contains(marker) {
                return true
            }
        }
        return false
    }

    private static func detectSport(in tokens: Set<String>, text: String) -> Sport {
        for (sport, keywords) in sportTokens {
            for keyword in keywords {
                if keyword.contains(" ") {
                    if text.contains(keyword) { return sport }
                } else if tokens.contains(keyword) {
                    return sport
                }
            }
        }
        for (sport, keywords) in sportTokens {
            for keyword in keywords where keyword.count >= 5 {
                if text.contains(keyword) { return sport }
            }
        }
        return .other
    }

    private static func detectCountry(in text: String, tokens: Set<String>) -> String {
        let lower = text.lowercased()
        for (name, keywords) in countries {
            for keyword in keywords {
                if keyword.count <= 4 {
                    if tokens.contains(keyword) { return name }
                } else if lower.contains(keyword) {
                    return name
                }
            }
        }
        let pattern = #"(?:^|[\s|\[(/-])([A-Z]{2})(?:$|[\s|)\]/-])"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return "" }
        let nsText = text as NSString
        for match in regex.matches(in: text, range: NSRange(location: 0, length: nsText.length)) {
            let code = nsText.substring(with: match.range(at: 1))
            if let name = countryCodes[code] { return name }
        }
        return ""
    }

    private static func clean(_ raw: String) -> String {
        var text = raw
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "%20", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if text.count > 95 { text = String(text.prefix(95)) + "…" }
        return text
    }

    // MARK: - Date parsing

    private static func detectDate(in text: String) -> Date? {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: text) { return date }

        let formats = [
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd HH:mm",
            "yyyy-MM-dd'T'HH:mm",
            "MMM d, yyyy h:mm a",
            "MMM d, yyyy HH:mm",
            "MMM d h:mm a",
            "MM/dd/yyyy h:mm a",
            "h:mm a",
            "HH:mm"
        ]
        let calendar = Calendar.current
        let now = Date()
        for format in formats {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = format
            if let date = formatter.date(from: text) {
                let isTimeOnly = format == "h:mm a" || format == "HH:mm"
                if isTimeOnly {
                    var components = calendar.dateComponents([.year, .month, .day], from: now)
                    let parsed = calendar.dateComponents([.hour, .minute], from: date)
                    components.hour = parsed.hour
                    components.minute = parsed.minute
                    var result = calendar.date(from: components) ?? date
                    if result <= now {
                        result = calendar.date(byAdding: .day, value: 1, to: result) ?? result
                    }
                    return result
                }
                return date
            }
        }
        return nil
    }

    // MARK: - M3U playlists

    static func parseM3U(_ text: String, source: SourceSite) -> [StreamItem] {
        var items: [StreamItem] = []
        var pending: (name: String?, logo: String?, group: String?)? = nil

        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("#EXTINF:") {
                let attrs = attributes(in: line)
                let afterComma = line.split(separator: ",", maxSplits: 1).last.map(String.init)?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                pending = (attrs["tvg-name"] ?? afterComma, attrs["tvg-logo"], attrs["group-title"])
            } else if !line.isEmpty && !line.hasPrefix("#") {
                guard let url = URL(string: line), url.scheme != nil else {
                    pending = nil
                    continue
                }
                let fallback = url.lastPathComponent
                    .replacingOccurrences(of: ".m3u8", with: "")
                    .replacingOccurrences(of: ".ts", with: "")
                let rawTitle = pending?.name.flatMap({ $0.isEmpty ? nil : $0 }) ?? fallback
                let group = pending?.group ?? ""
                let classification = classify(title: rawTitle, url: line, group: group, fallbackKind: .live)
                items.append(StreamItem(
                    title: classification.title.isEmpty ? source.name : classification.title,
                    url: line,
                    sourceName: source.name,
                    sourceID: source.id,
                    kind: classification.kind,
                    sport: classification.sport,
                    category: classification.category,
                    country: classification.country,
                    startTime: classification.startTime,
                    thumbnailURL: pending?.logo,
                    note: "",
                    isDirectMedia: true,
                    addedAt: Date()
                ))
                pending = nil
            }
        }
        return items
    }

    private static func attributes(in line: String) -> [String: String] {
        var result: [String: String] = [:]
        let pattern = #"([a-zA-Z0-9_-]+)="([^"]*)""#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return result }
        let nsLine = line as NSString
        for match in regex.matches(in: line, range: NSRange(location: 0, length: nsLine.length)) {
            result[nsLine.substring(with: match.range(at: 1))] = nsLine.substring(with: match.range(at: 2))
        }
        return result
    }

    // MARK: - Media URL extraction from HTML / JS

    static func extractMediaURLs(from text: String, base: URL) -> [String] {
        let unescaped = text
            .replacingOccurrences(of: #"\/"#, with: "/")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&#x2F;", with: "/")
            .replacingOccurrences(of: #"\u0026"#, with: "&")

        let pattern = #"[A-Za-z0-9+./:_~?=&%#-]+\.(?:m3u8|mp4|webm)(?:\?[A-Za-z0-9+./:_~?=&%#-]*)?"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return [] }

        var found: [String] = []
        let nsText = unescaped as NSString
        for match in regex.matches(in: unescaped, range: NSRange(location: 0, length: nsText.length)) {
            var candidate = nsText.substring(with: match.range)
            while candidate.hasPrefix("\\") || (candidate.hasPrefix("/") && !candidate.hasPrefix("//")) {
                candidate.removeFirst()
            }
            let resolved: URL?
            if candidate.hasPrefix("http://") || candidate.hasPrefix("https://") {
                resolved = URL(string: candidate)
            } else {
                resolved = URL(string: candidate, relativeTo: base)?.absoluteURL
            }
            if let url = resolved, let scheme = url.scheme, scheme == "http" || scheme == "https" {
                let absolute = url.absoluteString
                if !found.contains(absolute) { found.append(absolute) }
            }
        }
        return found
    }

    static func titleFromURL(_ urlString: String) -> String {
        guard let url = URL(string: urlString) else { return urlString }
        let last = url.lastPathComponent
            .replacingOccurrences(of: ".m3u8", with: "")
            .replacingOccurrences(of: ".mp4", with: "")
            .replacingOccurrences(of: ".webm", with: "")
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .trimmingCharacters(in: .whitespaces)
        if !last.isEmpty { return last.capitalized }
        return url.host ?? urlString
    }
}
