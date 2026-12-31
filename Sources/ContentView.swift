import SwiftUI
import WebKit

struct StreamItem: Identifiable, Codable, Hashable {
    var id = UUID()
    var title: String
    var url: String
    var category: String
    var note: String
    var gameDate: Date?
}

struct ContentView: View {
    @State private var streams: [StreamItem] = []
    @State private var selectedTab = 0
    @State private var activeStream: StreamItem?
    @State private var showingAddSheet = false

    private let saveKey = "saved_sports_streams_v1"

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Section", selection: $selectedTab) {
                    Text("Live & Sites").tag(0)
                    Text("Upcoming").tag(1)
                    Text("Moments").tag(2)
                }
                .pickerStyle(.segmented)
                .padding()

                List {
                    ForEach(filteredStreams) { item in
                        Button {
                            activeStream = item
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: iconFor(item.category))
                                    .font(.title3)
                                    .foregroundStyle(.green)
                                    .frame(width: 32)

                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.title)
                                        .font(.headline)
                                        .foregroundStyle(.primary)

                                    if let date = item.gameDate, item.category == "Upcoming" {
                                        Text(date.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption)
                                            .foregroundStyle(.green)
                                    } else if !item.note.isEmpty {
                                        Text(item.note)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }

                                    Text(cleanHost(item.url))
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                                Spacer()
                                Image(systemName: "play.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .onDelete(perform: deleteItems)
                }
                .listStyle(.insetGrouped)
            }
            .navigationTitle("StreamHub")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingAddSheet = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                    }
                }
            }
            .sheet(isPresented: $showingAddSheet) {
                AddStreamSheet(defaultCategory: tabCategory) { newItem in
                    streams.append(newItem)
                    saveStreams()
                }
            }
            .fullScreenCover(item: $activeStream) { item in
                CleanPlayerView(item: item)
            }
            .onAppear(perform: loadStreams)
        }
    }

    private var tabCategory: String {
        switch selectedTab {
        case 1: return "Upcoming"
        case 2: return "Moments"
        default: return "Live"
        }
    }

    private var filteredStreams: [StreamItem] {
        streams.filter { $0.category == tabCategory }
    }

    private func iconFor(_ category: String) -> String {
        switch category {
        case "Upcoming": return "calendar.badge.clock"
        case "Moments": return "sparkles.tv"
        default: return "sportscourt.fill"
        }
    }

    private func cleanHost(_ raw: String) -> String {
        URL(string: raw)?.host ?? raw
    }

    private func deleteItems(at offsets: IndexSet) {
        let toDelete = offsets.map { filteredStreams[$0].id }
        streams.removeAll { toDelete.contains($0.id) }
        saveStreams()
    }

    private func saveStreams() {
        if let data = try? JSONEncoder().encode(streams) {
            UserDefaults.standard.set(data, forKey: saveKey)
        }
    }

    private func loadStreams() {
        if let data = UserDefaults.standard.data(forKey: saveKey),
           let decoded = try? JSONDecoder().decode([StreamItem].self, from: data) {
            streams = decoded
        }
    }
}

struct AddStreamSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var url = ""
    @State private var category: String
    @State private var note = ""
    @State private var gameDate = Date()

    let onSave: (StreamItem) -> Void

    init(defaultCategory: String, onSave: @escaping (StreamItem) -> Void) {
        _category = State(initialValue: defaultCategory)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Details") {
                    TextField("Title (e.g. Champions League, Goal Clip)", text: $title)
                    TextField("https://...", text: $url)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Picker("Section", selection: $category) {
                        Text("Live & Sites").tag("Live")
                        Text("Upcoming").tag("Upcoming")
                        Text("Moments").tag("Moments")
                    }
                }

                if category == "Upcoming" {
                    Section("Kickoff / Start Time") {
                        DatePicker("Game Time", selection: $gameDate)
                    }
                }

                Section("Notes / Timestamp") {
                    TextField("Optional note (e.g. 78' winning goal)", text: $note)
                }
            }
            .navigationTitle("Add Entry")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let formattedURL = url.hasPrefix("http") ? url : "https://\(url)"
                        let item = StreamItem(
                            title: title.isEmpty ? "Sports Stream" : title,
                            url: formattedURL,
                            category: category,
                            note: note,
                            gameDate: category == "Upcoming" ? gameDate : nil
                        )
                        onSave(item)
                        dismiss()
                    }
                    .disabled(url.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

struct CleanPlayerView: View {
    @Environment(\.dismiss) private var dismiss
    let item: StreamItem

    @State private var theaterMode = true
    @State private var reloadTrigger = false
    @State private var blockedCount = 0

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()

            AdBlockWebView(
                urlString: item.url,
                theaterMode: theaterMode,
                reloadTrigger: reloadTrigger,
                blockedCount: $blockedCount
            )
            .ignoresSafeArea(edges: .bottom)

            HStack(spacing: 12) {
                Button {
                    dismiss()
                } label: {
                    Label("Close", systemImage: "xmark.circle.fill")
                        .font(.subheadline.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                }

                Spacer()

                if blockedCount > 0 {
                    Text("\(blockedCount) blocked")
                        .font(.caption2.bold())
                        .foregroundStyle(.green)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule())
                }

                Button {
                    theaterMode.toggle()
                } label: {
                    Image(systemName: theaterMode ? "rectangle.inset.filled" : "rectangle")
                        .padding(8)
                        .background(.ultraThinMaterial, in: Circle())
                }

                Button {
                    reloadTrigger.toggle()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .padding(8)
                        .background(.ultraThinMaterial, in: Circle())
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal)
            .padding(.top, 8)
        }
    }
}

struct AdBlockWebView: UIViewRepresentable {
    let urlString: String
    let theaterMode: Bool
    let reloadTrigger: Bool
    @Binding var blockedCount: Int

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        let prefs = WKWebpagePreferences()
        prefs.allowsContentJavaScript = true
        config.defaultWebpagePreferences = prefs

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.backgroundColor = .black
        webView.isOpaque = false
        webView.allowsBackForwardNavigationGestures = true

        context.coordinator.installRulesAndLoad(webView: webView, urlString: urlString)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        if context.coordinator.lastReload != reloadTrigger {
            context.coordinator.lastReload = reloadTrigger
            webView.reload()
        }
        context.coordinator.applyTheaterCSS(to: webView, enabled: theaterMode)
    }

    class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var parent: AdBlockWebView
        var lastReload = false
        private var initialHost: String?

        init(_ parent: AdBlockWebView) {
            self.parent = parent
        }

        func installRulesAndLoad(webView: WKWebView, urlString: String) {
            let blockRules = """
            [
              {"trigger": {"url-filter": ".*(doubleclick|googlesyndication|adnxs|popads|popcash|exoclick|propellerads|taboola|outbrain|adsterra|mgid|juicyads|trafficjunky|hilltopads|onclickalgo).*"}, "action": {"type": "block"}},
              {"trigger": {"url-filter": ".*", "resource-type": ["popup"]}, "action": {"type": "block"}}
            ]
            """

            WKContentRuleListStore.default().compileContentRuleList(
                forIdentifier: "SportsAdBlocker",
                encodedContentRuleList: blockRules
            ) { [weak self] ruleList, _ in
                if let ruleList = ruleList {
                    webView.configuration.userContentController.add(ruleList)
                }
                if let url = URL(string: urlString) {
                    self?.initialHost = url.host
                    webView.load(URLRequest(url: url))
                }
            }
        }

        func applyTheaterCSS(to webView: WKWebView, enabled: Bool) {
            let js = enabled ? """
            (function() {
                let style = document.getElementById('streamhub-clean');
                if (!style) {
                    style = document.createElement('style');
                    style.id = 'streamhub-clean';
                    style.innerHTML = `
                        header, footer, nav, aside, .sidebar, .chat, .comments,
                        [class*="banner"], [class*="popup"], [class*="modal"],
                        [class*="cookie"], [class*="advert"], [id*="ad-"],
                        ins, iframe[src*="ads"] {
                            display: none !important;
                        }
                        body {
                            background: #000 !important;
                            overflow-x: hidden !important;
                        }
                    `;
                    document.head.appendChild(style);
                }
            })();
            """ : """
            (function() {
                let style = document.getElementById('streamhub-clean');
                if (style) style.remove();
            })();
            """
            webView.evaluateJavaScript(js, completionHandler: nil)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            applyTheaterCSS(to: webView, enabled: parent.theaterMode)
        }

        // Block target="_blank" popup windows and hijack redirects
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            DispatchQueue.main.async {
                self.parent.blockedCount += 1
            }
            return nil
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if navigationAction.navigationType == .linkActivated,
               let targetHost = navigationAction.request.url?.host,
               let baseHost = initialHost,
               !targetHost.contains(baseHost) && !baseHost.contains(targetHost) {
                DispatchQueue.main.async {
                    self.parent.blockedCount += 1
                }
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }
}
