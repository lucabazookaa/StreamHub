import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: StreamStore
    @State private var selectedTab: Tab = .home
    @State private var searchText = ""
    @State private var showingAddSource = false
    @State private var activePlayerItem: StreamItem?

    enum Tab: String, Hashable {
        case home, liveTV, events, onDemand, sources
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            homeTab
                .tabItem { Label("Home", systemImage: "house.fill") }
                .tag(Tab.home)

            liveTVTab
                .tabItem { Label("Live TV", systemImage: "tv.fill") }
                .tag(Tab.liveTV)

            eventsTab
                .tabItem { Label("Events", systemImage: "sportscourt.fill") }
                .tag(Tab.events)

            onDemandTab
                .tabItem { Label("On Demand", systemImage: "film.fill") }
                .tag(Tab.onDemand)

            sourcesTab
                .tabItem { Label("Sources", systemImage: "antenna.radiowaves.left.and.right") }
                .tag(Tab.sources)
        }
        .tint(.red)
        .sheet(isPresented: $showingAddSource) {
            AddSourceSheet()
                .environmentObject(store)
        }
        .fullScreenCover(item: $activePlayerItem) { item in
            PlayerContainerView(item: item)
                .environmentObject(store)
        }
    }

    // MARK: - Home

    private var homeTab: some View {
        NavigationStack {
            Group {
                if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    searchResultsView
                } else if store.streams.isEmpty {
                    emptyStateView
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 24) {
                            if !store.continueWatching.isEmpty {
                                horizontalShelf(title: "Continue Watching", items: store.continueWatching)
                            }
                            if !store.myList.isEmpty {
                                horizontalShelf(title: "My List", items: store.myList)
                            }
                            if !store.liveNow.isEmpty {
                                horizontalShelf(title: "Live Now", items: Array(store.liveNow.prefix(20)))
                            }
                            if !store.upcomingEvents.isEmpty {
                                horizontalShelf(title: "Upcoming Events", items: Array(store.upcomingEvents.prefix(20)))
                            }
                            let vod = store.streams(for: .onDemand)
                            if !vod.isEmpty {
                                horizontalShelf(title: "On Demand", items: Array(vod.prefix(20)))
                            }
                        }
                        .padding(.vertical)
                    }
                }
            }
            .navigationTitle("StreamHub")
            .searchable(text: $searchText, prompt: "Search channels, events, movies…")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingAddSource = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                    }
                }
            }
        }
    }

    // MARK: - Live TV

    @State private var selectedCountry = "All"
    @State private var liveFavoritesOnly = false

    private var liveTVTab: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Toggle(isOn: $liveFavoritesOnly) {
                            Label("Favorites", systemImage: liveFavoritesOnly ? "star.fill" : "star")
                                .font(.caption.bold())
                        }
                        .toggleStyle(.button)
                        .tint(.yellow)

                        ForEach(store.countries, id: \.self) { country in
                            filterChip(title: country, isSelected: selectedCountry == country) {
                                selectedCountry = country
                            }
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                }

                let items = store.streams(
                    for: .live,
                    country: selectedCountry,
                    favoritesOnly: liveFavoritesOnly,
                    search: searchText
                )

                if items.isEmpty {
                    ContentUnavailableView(
                        "No Live Channels",
                        systemImage: "tv.slash",
                        description: Text("Add a livestreaming site, M3U playlist, or Xtream server to populate Live TV.")
                    )
                } else {
                    List {
                        ForEach(items) { item in
                            streamRow(item)
                        }
                        .onDelete { offsets in
                            let ids = Set(offsets.map { items[$0].id })
                            store.removeStreams(withIDs: ids)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Live TV")
            .searchable(text: $searchText, prompt: "Filter channels…")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingAddSource = true } label: {
                        Image(systemName: "plus")
                    }
                }
            }
        }
    }

    // MARK: - Events

    @State private var selectedSport: Sport = .all

    private var eventsTab: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Sport.allCases) { sport in
                            filterChip(title: sport.label, isSelected: selectedSport == sport) {
                                selectedSport = sport
                            }
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                }

                let items = store.streams(for: .event, search: searchText).filter {
                    selectedSport == .all || $0.sport == selectedSport
                }

                if items.isEmpty {
                    ContentUnavailableView(
                        "No Events",
                        systemImage: "sportscourt",
                        description: Text("Upcoming matches and live sports events from your sources will appear here.")
                    )
                } else {
                    List {
                        ForEach(items) { item in
                            streamRow(item)
                        }
                        .onDelete { offsets in
                            let ids = Set(offsets.map { items[$0].id })
                            store.removeStreams(withIDs: ids)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Events")
            .searchable(text: $searchText, prompt: "Filter events…")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingAddSource = true } label: {
                        Image(systemName: "plus")
                    }
                }
            }
        }
    }

    // MARK: - On Demand

    @State private var selectedCategory = "All"

    private var onDemandTab: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if store.categories.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(store.categories, id: \.self) { category in
                                filterChip(title: category, isSelected: selectedCategory == category) {
                                    selectedCategory = category
                                }
                            }
                        }
                        .padding(.horizontal)
                        .padding(.vertical, 8)
                    }
                }

                let items = store.streams(for: .onDemand, category: selectedCategory, search: searchText)

                if items.isEmpty {
                    ContentUnavailableView(
                        "No On Demand",
                        systemImage: "film",
                        description: Text("Movies, shows, and replays from your sources will appear here.")
                    )
                } else {
                    List {
                        ForEach(items) { item in
                            streamRow(item)
                        }
                        .onDelete { offsets in
                            let ids = Set(offsets.map { items[$0].id })
                            store.removeStreams(withIDs: ids)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("On Demand")
            .searchable(text: $searchText, prompt: "Filter movies & shows…")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingAddSource = true } label: {
                        Image(systemName: "plus")
                    }
                }
            }
        }
    }

    // MARK: - Sources

    private var sourcesTab: some View {
        NavigationStack {
            List {
                if let status = store.statusMessage {
                    Section {
                        HStack(spacing: 10) {
                            if store.isScanning { ProgressView() }
                            Text(status)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if store.sources.isEmpty {
                    Section {
                        VStack(spacing: 12) {
                            Text("No sources added yet")
                                .font(.headline)
                            Text("Add a livestreaming website, M3U playlist, direct HLS link, or Xtream IPTV server.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                            Button("Add Source") { showingAddSource = true }
                                .buttonStyle(.borderedProminent)
                                .tint(.red)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                    }
                } else {
                    Section("Connected Sources") {
                        ForEach(store.sources) { source in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(source.name)
                                        .font(.headline)
                                    Spacer()
                                    Text("\(source.streamCount)")
                                        .font(.caption.bold())
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(.secondary.opacity(0.2), in: Capsule())
                                }
                                Text("\(source.kind.label) • \(source.url)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                if let err = source.lastError {
                                    Text(err)
                                        .font(.caption2)
                                        .foregroundStyle(.red)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .onDelete { offsets in
                            for index in offsets {
                                store.removeSource(store.sources[index])
                            }
                        }
                    }
                }
            }
            .navigationTitle("Sources")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        store.scanAllSources()
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .disabled(store.isScanning || store.sources.isEmpty)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingAddSource = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
        }
    }

    // MARK: - Components

    private var emptyStateView: some View {
        VStack(spacing: 18) {
            Image(systemName: "play.tv.fill")
                .font(.system(size: 56))
                .foregroundStyle(.red)
            Text("Welcome to StreamHub")
                .font(.title2.bold())
            Text("Paste any livestreaming site, M3U playlist, or Xtream server and StreamHub will automatically sort channels, events, and on-demand streams.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button {
                showingAddSource = true
            } label: {
                Label("Add Your First Source", systemImage: "plus.circle.fill")
                    .font(.headline)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var searchResultsView: some View {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let matches = store.sort(store.streams.filter {
            $0.title.lowercased().contains(query)
            || $0.sourceName.lowercased().contains(query)
            || $0.category.lowercased().contains(query)
            || $0.country.lowercased().contains(query)
            || $0.sport.label.lowercased().contains(query)
        })

        return Group {
            if matches.isEmpty {
                ContentUnavailableView.search(text: searchText)
            } else {
                List(matches) { item in
                    streamRow(item)
                }
                .listStyle(.plain)
            }
        }
    }

    private func horizontalShelf(title: String, items: [StreamItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.title3.bold())
                .padding(.horizontal)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(items) { item in
                        Button {
                            activePlayerItem = item
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                ZStack(alignment: .topTrailing) {
                                    RoundedRectangle(cornerRadius: 12)
                                        .fill(Color(.secondarySystemBackground))
                                        .frame(width: 170, height: 100)
                                        .overlay {
                                            Image(systemName: item.sport.icon)
                                                .font(.title)
                                                .foregroundStyle(.red.opacity(0.85))
                                        }
                                    if item.isFavorite {
                                        Image(systemName: "star.fill")
                                            .font(.caption)
                                            .foregroundStyle(.yellow)
                                            .padding(8)
                                    }
                                }
                                Text(item.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(item.startTime.map { countdownText(for: $0) } ?? item.displayHost)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .frame(width: 170)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                store.toggleFavorite(item)
                            } label: {
                                Label(item.isFavorite ? "Remove from My List" : "Add to My List",
                                      systemImage: item.isFavorite ? "star.slash" : "star")
                            }
                            if !item.isPlayableNatively {
                                Button {
                                    store.resolveDirectLink(for: item)
                                } label: {
                                    Label("Find Direct Stream", systemImage: "wand.and.stars")
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    private func streamRow(_ item: StreamItem) -> some View {
        Button {
            activePlayerItem = item
        } label: {
            HStack(spacing: 12) {
                Image(systemName: item.sport.icon)
                    .font(.title3)
                    .foregroundStyle(.red)
                    .frame(width: 36, height: 36)
                    .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))

                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        if !item.country.isEmpty {
                            Text(item.country)
                        }
                        if let countdown = item.startTime.map({ countdownText(for: $0) }) {
                            Text(countdown)
                                .foregroundStyle(.orange)
                        } else {
                            Text(item.sourceName)
                        }
                        if item.isPlayableNatively {
                            Text("HD")
                                .font(.caption2.bold())
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.green.opacity(0.2), in: Capsule())
                                .foregroundStyle(.green)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }

                Spacer()

                Button {
                    store.toggleFavorite(item)
                } label: {
                    Image(systemName: item.isFavorite ? "star.fill" : "star")
                        .foregroundStyle(item.isFavorite ? .yellow : .secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.vertical, 2)
        }
        .buttonStyle(.plain)
    }

    private func filterChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(isSelected ? Color.red : Color(.secondarySystemBackground), in: Capsule())
                .foregroundStyle(isSelected ? .white : .primary)
        }
        .buttonStyle(.plain)
    }
}
