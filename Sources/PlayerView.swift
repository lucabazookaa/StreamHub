import SwiftUI
import AVFoundation
import AVKit
import CoreMedia
import WebKit

struct PlayerContainerView: View {
    @EnvironmentObject private var store: StreamStore
    @Environment(\.dismiss) private var dismiss
    let item: StreamItem

    @State private var theaterMode = true
    @State private var reloadTrigger = false
    @State private var blockedCount = 0

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()

            if item.isPlayableNatively, let url = URL(string: item.url) {
                NativePlayerView(url: url, item: item) { seconds in
                    store.markWatched(item, resumeSeconds: seconds)
                }
            } else {
                CleanPlayerView(
                    urlString: item.url,
                    theaterMode: theaterMode,
                    reloadTrigger: reloadTrigger,
                    blockedCount: $blockedCount
                )
            }

            HStack(spacing: 10) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.white)
                        .background(.ultraThinMaterial, in: Circle())
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.subheadline.bold())
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(item.isPlayableNatively ? "Native player" : item.displayHost)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(1)
                }

                Spacer()

                if blockedCount > 0 {
                    Text("\(blockedCount) blocked")
                        .font(.caption2.bold())
                        .foregroundStyle(.green)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(.ultraThinMaterial, in: Capsule())
                }

                if !item.isPlayableNatively {
                    Button {
                        theaterMode.toggle()
                    } label: {
                        Image(systemName: theaterMode ? "rectangle.inset.filled" : "rectangle")
                            .font(.subheadline)
                            .foregroundStyle(.white)
                            .padding(9)
                            .background(.ultraThinMaterial, in: Circle())
                    }

                    Button {
                        reloadTrigger.toggle()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.subheadline)
                            .foregroundStyle(.white)
                            .padding(9)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                }
            }
            .padding(.horizontal)
            .padding(.top, 8)
        }
        .onAppear {
            store.markWatched(item)
        }
    }
}

struct NativePlayerView: UIViewControllerRepresentable {
    let url: URL
    let item: StreamItem
    let onProgress: (Double?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onProgress: onProgress)
    }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let player = AVPlayer(url: url)
        let controller = AVPlayerViewController()
        controller.player = player
        controller.allowsPictureInPicturePlayback = true
        controller.updatesNowPlayingInfoCenter = true
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        if item.kind == .onDemand, let resume = item.resumeSeconds, resume > 5 {
            player.seek(to: CMTime(seconds: resume, preferredTimescale: 600))
        }
        context.coordinator.observe(player: player, kind: item.kind)
        player.play()
        return controller
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {}

    static func dismantleUIViewController(_ uiViewController: AVPlayerViewController, coordinator: Coordinator) {
        coordinator.stop()
        uiViewController.player?.pause()
    }

    final class Coordinator: NSObject {
        private let onProgress: (Double?) -> Void
        private var observer: Any?
        private var player: AVPlayer?

        init(onProgress: @escaping (Double?) -> Void) {
            self.onProgress = onProgress
        }

        func observe(player: AVPlayer, kind: StreamKind) {
            self.player = player
            guard kind == .onDemand else { return }
            observer = player.addPeriodicTimeObserver(
                forInterval: CMTime(seconds: 5, preferredTimescale: 600),
                queue: .main
            ) { [weak self] time in
                self?.onProgress(time.seconds)
            }
        }

        func stop() {
            if let observer = observer { player?.removeTimeObserver(observer) }
            observer = nil
            player = nil
        }
    }
}

struct CleanPlayerView: UIViewRepresentable {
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

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var parent: CleanPlayerView
        var lastReload = false
        private var initialHost: String?

        init(_ parent: CleanPlayerView) {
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
                forIdentifier: "StreamHubPlayerBlocker",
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
                var style = document.getElementById('streamhub-clean');
                if (!style) {
                    style = document.createElement('style');
                    style.id = 'streamhub-clean';
                    style.innerHTML =
                        'header, footer, nav, aside, .sidebar, .chat, .comments,' +
                        '[class*="banner"], [class*="popup"], [class*="modal"],' +
                        '[class*="cookie"], [class*="advert"], [id*="ad-"],' +
                        'ins, iframe[src*="ads"] { display: none !important; }' +
                        'body { background: #000 !important; overflow-x: hidden !important; }';
                    document.head.appendChild(style);
                }
            })();
            """ : """
            (function() {
                var style = document.getElementById('streamhub-clean');
                if (style) style.remove();
            })();
            """
            webView.evaluateJavaScript(js, completionHandler: nil)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            applyTheaterCSS(to: webView, enabled: parent.theaterMode)
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            DispatchQueue.main.async { self.parent.blockedCount += 1 }
            return nil
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if navigationAction.navigationType == .linkActivated,
               let targetHost = navigationAction.request.url?.host,
               let baseHost = initialHost,
               !targetHost.contains(baseHost) && !baseHost.contains(targetHost) {
                DispatchQueue.main.async { self.parent.blockedCount += 1 }
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }
}
