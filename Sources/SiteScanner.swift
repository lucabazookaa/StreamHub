import Foundation
import WebKit

/// Automatically discovers streams from a website, M3U playlist, pasted links, or Xtream server.
final class SiteScanner: NSObject, WKNavigationDelegate, WKScriptMessageHandler {

    private var webView: WKWebView?
    private var source: SourceSite?
    private var completion: (([StreamItem], SourceSite, String?) -> Void)?
    private var timeoutWork: DispatchWorkItem?
    private var collectWork: DispatchWorkItem?
    private var finished = false
    private var didComplete = false
    private var collectedMedia: [String] = []
    private var collectedEmbeds: [String] = []
    private var startURL: URL?

    // MARK: - Entry points

    func scan(
        input: String,
        name: String? = nil,
        xtreamUsername: String? = nil,
        xtreamPassword: String? = nil,
        completion: @escaping ([StreamItem], SourceSite, String?) -> Void
    ) {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            completion([], SourceSite(url: "", name: name ?? "", kind: .website), "Enter a site URL, playlist, or links first.")
            return
        }
        if let user = xtreamUsername, !user.isEmpty, let pass = xtreamPassword, !pass.isEmpty {
            let displayName = name.flatMap { $0.isEmpty ? nil : $0 } ?? (URL(string: trimmed)?.host ?? "Xtream IPTV")
            let site = SourceSite(url: trimmed, name: displayName, kind: .xtream, xtreamUsername: user, xtreamPassword: pass)
            fetchXtream(source: site, completion: completion)
            return
        }
        scan(source: makeSource(input: trimmed, name: name), completion: completion)
    }

    func scan(source: SourceSite, completion: @escaping ([StreamItem], SourceSite, String?) -> Void) {
        switch source.kind {
        case .xtream:
            fetchXtream(source: source, completion: completion)
        case .textList:
            parseTextList(source: source, completion: completion)
        case .m3uPlaylist, .directStream:
            fetchPlaylist(source: source, completion: completion)
        case .manual:
            if isMediaURL(URL(string: source.url)) {
                fetchPlaylist(source: source, completion: completion)
            } else {
                scanWebsite(source: source, completion: completion)
            }
        case .website:
            scanWebsite(source: source, completion: completion)
        }
    }

    // MARK: - Input detection

    private func makeSource(input: String, name: String?) -> SourceSite {
        let lines = input
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let displayName = name.flatMap { $0.isEmpty ? nil : $0 }

        if lines.count > 1 || (lines.count == 1 && input.contains(", http")) {
            return SourceSite(url: input, name: displayName ?? "Pasted Links", kind: .textList)
        }
        let single = lines.first ?? input
        let url = URL(string: single)
        let ext = url?.pathExtension.lowercased() ?? ""
        let host = url?.host ?? "Stream"
        let defaultName = ext == "m3u8" ? "\(host) HLS" : host
        let kind: SourceKind
        switch ext {
        case "m3u", "m3u8", "txt": kind = ext == "m3u8" ? .directStream : .m3uPlaylist
        default: kind = .website
        }
        return SourceSite(url: single, name: displayName ?? defaultName, kind: kind)
    }

    private func isMediaURL(_ url: URL?) -> Bool {
        guard let url = url else { return false }
        let ext = url.pathExtension.lowercased()
        if ["m3u8", "mp4", "webm", "ts"].contains(ext) { return true }
        return url.absoluteString.lowercased().contains(".m3u8")
    }

    private func resolve(_ raw: String, base: URL?) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
            return url.absoluteString
        }
        guard let base = base, let url = URL(string: trimmed, relativeTo: base)?.absoluteURL else { return nil }
        return url.absoluteString
    }

    // MARK: - Pasted links / text

    private func parseTextList(source: SourceSite, completion: @escaping ([StreamItem], SourceSite, String?) -> Void) {
        var rawURLs: [String] = []
        for line in source.url.split(whereSeparator: \.isNewline) {
            let parts = line.contains(", http") ? line.components(separatedBy: ", http") : [String(line)]
            for (index, part) in parts.enumerated() {
                var candidate = part.trimmingCharacters(in: .whitespacesAndNewlines)
                if index > 0 && !candidate.hasPrefix("http") { candidate = "http" + candidate }
                if candidate.hasPrefix("http://") || candidate.hasPrefix("https://") {
                    rawURLs.append(candidate)
                }
            }
        }
        let items = itemsFromCandidates(rawURLs, titleMap: [:], imageMap: [:], source: source)
        if items.isEmpty {
            finish([], source, "No http links found in the pasted text.", completion)
        } else {
            finish(items, source, nil, completion)
        }
    }

    // MARK: - M3U / direct HLS

    private func fetchPlaylist(source: SourceSite, completion: @escaping ([StreamItem], SourceSite, String?) -> Void) {
        guard let url = URL(string: source.url) else {
            finish([], source, "Invalid playlist URL.", completion)
            return
        }
        URLSession.shared.dataTask(with: URLRequest(url: url)) { [weak self] data, response, error in
            guard let self = self else { return }
            if let error = error {
                self.finish([], source, error.localizedDescription, completion)
                return
            }
            guard let data = data,
                  let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
                  !text.isEmpty else {
                self.finish([], source, "No playlist data returned.", completion)
                return
            }
            var site = source
            let items: [StreamItem]
            if text.contains("#EXTM3U") || text.contains("#EXTINF") {
                items = StreamClassifier.parseM3U(text, source: site)
                site.kind = .m3uPlaylist
            } else if text.localizedCaseInsensitiveContains("<html") || text.localizedCaseInsensitiveContains("<!doctype") {
                self.finish([], source, "This link is a webpage, not a playlist.", completion)
                return
            } else {
                let urlLines = text
                    .split(whereSeparator: \.isNewline)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { $0.hasPrefix("http://") || $0.hasPrefix("https://") }
                if urlLines.isEmpty {
                    items = self.itemsFromCandidates([source.url], titleMap: [:], imageMap: [:], source: site)
                } else {
                    items = self.itemsFromCandidates(urlLines, titleMap: [:], imageMap: [:], source: site)
                    site.kind = .textList
                }
            }
            self.finish(items, site, items.isEmpty ? "No streams found in this playlist." : nil, completion)
        }.resume()
    }

    // MARK: - Xtream Codes / IPTV API

    private func fetchXtream(source: SourceSite, completion: @escaping ([StreamItem], SourceSite, String?) -> Void) {
        guard let user = source.xtreamUsername, let pass = source.xtreamPassword,
              let base = URL(string: source.url.trimmingCharacters(in: CharacterSet(charactersIn: "/"))),
              let api = URL(string: "player_api.php", relativeTo: base) else {
            finish([], source, "Invalid Xtream server URL.", completion)
            return
        }

        var liveItems: [StreamItem] = []
        var vodItems: [StreamItem] = []
        var categories: [String: String] = [:]
        let group = DispatchGroup()

        func request(action: String, handler: @escaping (Any?) -> Void) {
            guard let url = URL(string: "?username=\(encoded(user))&password=\(encoded(pass))&action=\(action)", relativeTo: api) else {
                handler(nil)
                return
            }
            group.enter()
            URLSession.shared.dataTask(with: url) { data, _, _ in
                defer { group.leave() }
                guard let data = data, let json = try? JSONSerialization.jsonObject(with: data) else {
                    handler(nil)
                    return
                }
                handler(json)
            }.resume()
        }

        request(action: "get_live_categories") { json in
            guard let list = json as? [[String: Any]] else { return }
            for entry in list {
                if let id = entry["category_id"].map({ String(describing: $0) }), let name = entry["category_name"] as? String {
                    categories[id] = name
                }
            }
        }

        request(action: "get_live_streams") { json in
            guard let list = json as? [[String: Any]] else { return }
            for entry in list {
                guard let streamID = entry["stream_id"].map({ String(describing: $0) }), !streamID.isEmpty else { continue }
                let name = entry["name"] as? String ?? "Channel \(streamID)"
                let groupName = categories[entry["category_id"].map({ String(describing: $0) }) ?? ""] ?? (entry["category_name"] as? String ?? "")
                let icon = entry["stream_icon"] as? String ?? ""
                let direct = "\(base.absoluteString)/live/\(self.encoded(user))/\(self.encoded(pass))/\(streamID).m3u8"
                let c = StreamClassifier.classify(title: name, url: direct, group: groupName, fallbackKind: .live)
                liveItems.append(StreamItem(
                    title: c.title,
                    url: direct,
                    sourceName: source.name,
                    sourceID: source.id,
                    kind: .live,
                    sport: c.sport,
                    category: c.category,
                    country: c.country,
                    thumbnailURL: icon.isEmpty ? nil : icon,
                    isDirectMedia: true,
                    addedAt: Date()
                ))
            }
        }

        request(action: "get_vod_streams") { json in
            guard let list = json as? [[String: Any]] else { return }
            for entry in list {
                guard let streamID = entry["stream_id"].map({ String(describing: $0) }), !streamID.isEmpty else { continue }
                let name = entry["name"] as? String ?? "Movie \(streamID)"
                let container = (entry["container"] as? String ?? "mp4").lowercased()
                let groupName = entry["category_name"] as? String ?? "Movies"
                let icon = entry["stream_icon"] as? String ?? ""
                let direct = "\(base.absoluteString)/movie/\(self.encoded(user))/\(self.encoded(pass))/\(streamID).\(container)"
                let c = StreamClassifier.classify(title: name, url: direct, group: groupName, fallbackKind: .onDemand)
                vodItems.append(StreamItem(
                    title: c.title,
                    url: direct,
                    sourceName: source.name,
                    sourceID: source.id,
                    kind: .onDemand,
                    sport: .entertainment,
                    category: c.category,
                    country: c.country,
                    thumbnailURL: icon.isEmpty ? nil : icon,
                    isDirectMedia: true,
                    addedAt: Date()
                ))
            }
        }

        group.notify(queue: .main) { [weak self] in
            guard let self = self else { return }
            let all = liveItems + vodItems
            self.finish(all, source, all.isEmpty ? "Could not read streams from this Xtream server. Check the URL and credentials." : nil, completion)
        }
    }

    private func encoded(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? value
    }

    // MARK: - Website scanning (WKWebView + JS sniffing)

    private func scanWebsite(source: SourceSite, completion: @escaping ([StreamItem], SourceSite, String?) -> Void) {
        guard let url = URL(string: source.url) else {
            finish([], source, "Invalid website URL.", completion)
            return
        }
        self.source = source
        self.completion = completion
        self.startURL = url
        self.finished = false
        self.didComplete = false
        self.collectedMedia = []
        self.collectedEmbeds = []

        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(self, name: "streamhub")
        config.userContentController.addUserScript(WKUserScript(source: Self.startScript, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        config.userContentController.addUserScript(WKUserScript(source: Self.endScript, injectionTime: .atDocumentEnd, forMainFrameOnly: false))
        installBlockRules(on: config)

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.isHidden = true
        self.webView = webView
        webView.load(URLRequest(url: url))

        let timeout = DispatchWorkItem { [weak self] in
            self?.collectAndFinish()
        }
        timeoutWork = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 14, execute: timeout)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // Give client-side players a moment to request their HLS manifest.
        let work = DispatchWorkItem { [weak self] in
            self?.collectAndFinish()
        }
        collectWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: work)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        collectAndFinish()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        collectAndFinish()
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let url = body["url"] as? String else { return }
        if body["type"] as? String == "embed" {
            if !collectedEmbeds.contains(url) { collectedEmbeds.append(url) }
        } else if !collectedMedia.contains(url) {
            collectedMedia.append(url)
        }
    }

    private func collectAndFinish() {
        guard !finished, let webView = webView, let source = source, let completion = completion else { return }
        finished = true
        timeoutWork?.cancel()
        collectWork?.cancel()
        webView.evaluateJavaScript(Self.resultScript) { [weak self] result, _ in
            guard let self = self else { return }
            let items = self.buildItems(from: result as? String, source: source, base: self.startURL)
            self.finish(items, source, items.isEmpty ? "No streams were detected on this site. It was added as a web shortcut." : nil, completion)
            webView.configuration.userContentController.removeScriptMessageHandler(forName: "streamhub")
            self.webView = nil
        }
    }

    private func buildItems(from json: String?, source: SourceSite, base: URL?) -> [StreamItem] {
        var payload: [String: Any] = [:]
        if let json = json, let data = json.data(using: .utf8),
           let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            payload = parsed
        }
        let pageTitle = payload["title"] as? String ?? ""
        let pageImage = payload["image"] as? String ?? ""
        let bodyText = payload["text"] as? String ?? ""

        if bodyText.contains("#EXTM3U") {
            return StreamClassifier.parseM3U(bodyText, source: source)
        }

        var titleMap: [String: String] = [:]
        var imageMap: [String: String] = [:]
        var linkURLs: [String] = []

        if let links = payload["links"] as? [[String: Any]] {
            for link in links {
                guard let raw = link["url"] as? String, let abs = resolve(raw, base: base) else { continue }
                let text = (link["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { titleMap[abs] = text }
                if !pageImage.isEmpty { imageMap[abs] = pageImage }
                if !linkURLs.contains(abs) { linkURLs.append(abs) }
            }
        }

        var mediaURLs: [String] = []
        func addMedia(_ raw: String) {
            guard let abs = resolve(raw, base: base) else { return }
            if !mediaURLs.contains(abs) { mediaURLs.append(abs) }
            if !pageImage.isEmpty { imageMap[abs] = pageImage }
        }
        (payload["media"] as? [String] ?? []).forEach(addMedia)
        collectedMedia.forEach(addMedia)
        if let base = base {
            StreamClassifier.extractMediaURLs(from: bodyText, base: base).forEach(addMedia)
        }

        var embedURLs: [String] = []
        func addEmbed(_ raw: String) {
            guard let abs = resolve(raw, base: base) else { return }
            if !embedURLs.contains(abs) { embedURLs.append(abs) }
            if !pageImage.isEmpty { imageMap[abs] = pageImage }
        }
        (payload["embeds"] as? [String] ?? []).forEach(addEmbed)
        collectedEmbeds.forEach(addEmbed)

        var items = itemsFromCandidates(mediaURLs + embedURLs + linkURLs, titleMap: titleMap, imageMap: imageMap, source: source)
        if items.isEmpty {
            let c = StreamClassifier.classify(title: pageTitle.isEmpty ? source.name : pageTitle, url: source.url)
            items.append(StreamItem(
                title: c.title,
                url: source.url,
                sourceName: source.name,
                sourceID: source.id,
                kind: .live,
                sport: c.sport,
                category: c.category,
                country: c.country,
                thumbnailURL: pageImage.isEmpty ? nil : pageImage,
                isDirectMedia: false,
                addedAt: Date()
            ))
        }
        return Array(items.prefix(80))
    }

    private func itemsFromCandidates(
        _ candidates: [String],
        titleMap: [String: String],
        imageMap: [String: String],
        source: SourceSite
    ) -> [StreamItem] {
        var items: [StreamItem] = []
        var seen = Set<String>()
        for raw in candidates {
            guard let abs = resolve(raw, base: nil), let url = URL(string: abs) else { continue }
            if seen.contains(abs) { continue }
            seen.insert(abs)
            let isMedia = isMediaURL(url)
            let rawTitle = titleMap[abs] ?? (isMedia ? StreamClassifier.titleFromURL(abs) : "")
            let c = StreamClassifier.classify(title: rawTitle, url: abs, fallbackKind: .live)
            let title = c.title.isEmpty ? source.name : c.title
            items.append(StreamItem(
                title: title,
                url: abs,
                sourceName: source.name,
                sourceID: source.id,
                kind: c.kind,
                sport: c.sport,
                category: c.category,
                country: c.country,
                startTime: c.startTime,
                thumbnailURL: imageMap[abs],
                note: "",
                isDirectMedia: isMedia,
                addedAt: Date()
            ))
        }
        return items
    }

    private func finish(_ items: [StreamItem], _ source: SourceSite, _ error: String?,
                        _ completion: @escaping ([StreamItem], SourceSite, String?) -> Void) {
        guard !didComplete else { return }
        didComplete = true
        timeoutWork?.cancel()
        collectWork?.cancel()
        if Thread.isMainThread {
            completion(items, source, error)
        } else {
            DispatchQueue.main.async { completion(items, source, error) }
        }
    }

    private func installBlockRules(on config: WKWebViewConfiguration) {
        let rules = """
        [
          {"trigger": {"url-filter": ".*(doubleclick|googlesyndication|adnxs|popads|popcash|exoclick|propellerads|taboola|outbrain|adsterra|mgid|juicyads|trafficjunky|hilltopads|onclickalgo).*"}, "action": {"type": "block"}},
          {"trigger": {"url-filter": ".*", "resource-type": ["popup"]}, "action": {"type": "block"}}
        ]
        """
        WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "StreamHubBlocker", encodedContentRuleList: rules) { list, _ in
            if let list = list { config.userContentController.add(list) }
        }
    }

    // MARK: - Injected JavaScript

    private static let startScript = """
    (function() {
      window.__streamhub = { media: [], embeds: [], links: [] };
      function push(arr, value) {
        var u = String(value || '');
        if (u && arr.indexOf(u) < 0 && arr.length < 100) arr.push(u);
      }
      function report(type, u) {
        try { window.webkit.messageHandlers.streamhub.postMessage({ type: type, url: String(u) }); } catch (e) {}
      }
      function isMedia(u) { return /\\.(m3u8|mp4|webm)(\\?|$)/i.test(String(u)); }
      var origOpen = XMLHttpRequest.prototype.open;
      XMLHttpRequest.prototype.open = function(method, url) {
        var u = String(url || '');
        if (isMedia(u)) { push(window.__streamhub.media, u); report('media', u); }
        return origOpen.apply(this, arguments);
      };
      var origFetch = window.fetch;
      if (origFetch) {
        window.fetch = function(input, init) {
          var u = typeof input === 'string' ? input : (input && input.url) || '';
          if (isMedia(u)) { push(window.__streamhub.media, u); report('media', u); }
          return origFetch.apply(this, arguments);
        };
      }
      var srcDesc = Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype, 'src');
      if (srcDesc && srcDesc.set) {
        Object.defineProperty(HTMLMediaElement.prototype, 'src', {
          get: srcDesc.get,
          set: function(value) {
            push(window.__streamhub.media, value);
            if (isMedia(value)) report('media', value);
            srcDesc.set.call(this, value);
          },
          configurable: true
        });
      }
      var origSetAttribute = Element.prototype.setAttribute;
      Element.prototype.setAttribute = function(name, value) {
        var n = String(name || '').toLowerCase();
        if ((n === 'src' || n === 'data-src' || n === 'data-stream' || n === 'data-url') && value) {
          push(isMedia(value) ? window.__streamhub.media : window.__streamhub.embeds, value);
          if (isMedia(value)) report('media', value);
        }
        return origSetAttribute.apply(this, arguments);
      };
      window.open = function(url) {
        var u = String(url || '');
        push(window.__streamhub.embeds, u);
        report('embed', u);
        return null;
      };
    })();
    """

    private static let endScript = """
    (function() {
      var s = window.__streamhub;
      if (!s) return;
      function abs(u) { try { return new URL(String(u), location.href).href; } catch (e) { return String(u || ''); } }
      function pushMedia(u) { if (s.media.indexOf(u) < 0 && s.media.length < 100) s.media.push(u); }
      function pushEmbed(u) { if (s.embeds.indexOf(u) < 0 && s.embeds.length < 100) s.embeds.push(u); }
      document.querySelectorAll('video, source, iframe').forEach(function(el) {
        var u = el.getAttribute('src') || el.getAttribute('data-src') || el.currentSrc || '';
        if (!u) return;
        var a = abs(u);
        if (el.tagName === 'IFRAME') pushEmbed(a); else pushMedia(a);
      });
      document.querySelectorAll('a[href]').forEach(function(a) {
        var href = abs(a.getAttribute('href'));
        var text = (a.innerText || a.getAttribute('title') || '').trim().slice(0, 120);
        if (/\\.m3u8|\\.mp4|live|watch|stream|channel|match|game|event|play|ver|en-vivo|pelicula|movie/i.test(href + ' ' + text)) {
          if (s.links.length < 150) s.links.push({ url: href, title: text });
        }
      });
      var html = document.documentElement ? document.documentElement.outerHTML : '';
      var rx = /https?:[^"'\\s<>\\\\]+?\\.m3u8/gi;
      var m;
      while ((m = rx.exec(html)) && s.media.length < 100) { pushMedia(m[0]); }
    })();
    """

    private static let resultScript = """
    (function() {
      var meta = document.querySelector('meta[property="og:image"]');
      return JSON.stringify({
        title: document.title || '',
        image: (meta && meta.content) || '',
        media: window.__streamhub ? window.__streamhub.media : [],
        embeds: window.__streamhub ? window.__streamhub.embeds : [],
        links: window.__streamhub ? window.__streamhub.links : [],
        text: (document.body ? document.body.innerText : '').slice(0, 30000)
      });
    })();
    """
}
