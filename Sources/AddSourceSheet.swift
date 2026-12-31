import SwiftUI

struct AddSourceSheet: View {
    @EnvironmentObject private var store: StreamStore
    @Environment(\.dismiss) private var dismiss

    enum Mode: String, CaseIterable, Identifiable {
        case auto = "Site / Playlist"
        case xtream = "Xtream / IPTV"
        case manual = "Manual"

        var id: String { rawValue }
    }

    @State private var mode: Mode = .auto
    @State private var input = ""
    @State private var sourceName = ""
    @State private var xtreamUser = ""
    @State private var xtreamPass = ""
    @State private var isScanning = false
    @State private var statusText = ""
    @State private var resultText: String?
    @State private var errorText: String?

    @State private var manualTitle = ""
    @State private var manualURL = ""
    @State private var manualKind: StreamKind = .live
    @State private var manualSport: Sport = .football

    private var scanner = SiteScanner()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Picker("Source type", selection: $mode) {
                        ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    if mode == .auto {
                        autoSection
                    } else if mode == .xtream {
                        xtreamSection
                    } else {
                        manualSection
                    }

                    if isScanning {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text(statusText.isEmpty ? "Scanning…" : statusText)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                    }

                    if let resultText = resultText {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("Imported", systemImage: "checkmark.circle.fill")
                                .font(.headline)
                                .foregroundStyle(.green)
                            Text(resultText)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                    }

                    if let errorText = errorText {
                        Text(errorText)
                            .font(.subheadline)
                            .foregroundStyle(.red)
                            .padding()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                    }

                    Text("StreamHub scans the page for HLS links, video players, embeds, and stream listings, then sorts them into Live TV, Events, and On Demand. Sites that need a login or hide streams behind JavaScript may only import as a web shortcut.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .padding()
            }
            .navigationTitle("Add Source")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if mode != .manual {
                        Button(isScanning ? "Scanning…" : "Import") { startScan() }
                            .disabled(isScanning || !canScan)
                    }
                }
            }
        }
    }

    private var canScan: Bool {
        if mode == .xtream {
            return !input.trimmingCharacters(in: .whitespaces).isEmpty
                && !xtreamUser.trimmingCharacters(in: .whitespaces).isEmpty
                && !xtreamPass.isEmpty
        }
        return !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var autoSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Paste a livestreaming site, an .m3u8 / .m3u playlist URL, or a list of links")
                .font(.headline)

            ZStack(alignment: .topLeading) {
                TextEditor(text: $input)
                    .font(.subheadline)
                    .frame(minHeight: 120)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if input.isEmpty {
                    Text("https://example-live.com\nhttps://example.com/stream.m3u8\nor paste multiple links, one per line")
                        .font(.subheadline)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 14)
                        .allowsHitTesting(false)
                }
            }
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))

            HStack {
                Button {
                    if let pasted = UIPasteboard.general.string { input = pasted }
                } label: {
                    Label("Paste", systemImage: "doc.on.clipboard")
                        .font(.subheadline)
                }
                .buttonStyle(.bordered)

                Spacer()

                TextField("Optional name", text: $sourceName)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 170)
            }

            Button {
                startScan()
            } label: {
                Label("Scan & Import Streams", systemImage: "sparkles.rectangle.stack")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .disabled(isScanning || !canScan)
        }
    }

    private var xtreamSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Connect an Xtream Codes / IPTV provider")
                .font(.headline)

            TextField("Server URL (https://provider.com:8080)", text: $input)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)

            TextField("Username", text: $xtreamUser)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)

            SecureField("Password", text: $xtreamPass)
                .textFieldStyle(.roundedBorder)

            TextField("Optional name", text: $sourceName)
                .textFieldStyle(.roundedBorder)

            Button {
                startScan()
            } label: {
                Label("Import Channels & VOD", systemImage: "tv.and.hifispeaker.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .disabled(isScanning || !canScan)
        }
    }

    private var manualSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add a single stream or link")
                .font(.headline)

            TextField("Title", text: $manualTitle)
                .textFieldStyle(.roundedBorder)

            TextField("https://... or .m3u8 link", text: $manualURL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)

            HStack {
                Picker("Section", selection: $manualKind) {
                    ForEach(StreamKind.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            Picker("Sport / Genre", selection: $manualSport) {
                ForEach(Sport.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.menu)

            Button("Save Stream") { saveManual() }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .frame(maxWidth: .infinity)
                .disabled(manualURL.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private func startScan() {
        resultText = nil
        errorText = nil
        isScanning = true
        statusText = "Reading your source…"
        let name = sourceName.isEmpty ? nil : sourceName
        scanner.scan(
            input: input,
            name: name,
            xtreamUsername: mode == .xtream ? xtreamUser : nil,
            xtreamPassword: mode == .xtream ? xtreamPass : nil
        ) { [weak self] items, site, error in
            guard let self = self else { return }
            self.isScanning = false
            if let error = error, items.isEmpty {
                self.errorText = error
                return
            }
            store.add(source: site, streams: items)
            let live = items.filter { $0.kind == .live }.count
            let events = items.filter { $0.kind == .event }.count
            let onDemand = items.filter { $0.kind == .onDemand }.count
            var summary = "\(items.count) stream\(items.count == 1 ? "" : "s") sorted into \(site.kind.label)."
            if live > 0 { summary += " \(live) Live TV" }
            if events > 0 { summary += ", \(events) Events" }
            if onDemand > 0 { summary += ", \(onDemand) On Demand" }
            if let error = error { summary += "\nNote: \(error)" }
            self.resultText = summary
            self.statusText = ""
        }
    }

    private func saveManual() {
        let trimmed = manualURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.hasPrefix("http") ? trimmed : "https://\(trimmed)"
        let isDirect = normalized.lowercased().contains(".m3u8") || normalized.lowercased().contains(".mp4")
        let item = StreamItem(
            title: manualTitle.isEmpty ? StreamClassifier.titleFromURL(normalized) : manualTitle,
            url: normalized,
            sourceName: "Manual",
            kind: manualKind,
            sport: manualSport,
            isDirectMedia: isDirect
        )
        store.addManualStream(item)
        dismiss()
    }
}
