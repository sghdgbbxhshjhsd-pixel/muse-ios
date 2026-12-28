import SwiftUI
import WebKit
import UIKit

/// Holds the web view and shell state so the SwiftUI layer can drive it.
final class WebViewModel: NSObject, ObservableObject {
    let homeURL = URL(string: "https://muse.ai")!

    @Published var showMenu = false
    @Published var showSplash = true
    @Published var progress: Double = 0
    @Published var isLoading = false
    @Published var backdropColor: Color = Color(red: 0.07, green: 0.07, blue: 0.09)
    @Published var backdropIsDark = true

    /// 0 = follow system, 1 = dark （黑）, 2 = light （白）.
    @Published var themeMode: Int =
        UserDefaults.standard.integer(forKey: "themeMode") {
        didSet {
            UserDefaults.standard.set(themeMode, forKey: "themeMode")
            applyTheme()
        }
    }

    var themeLabel: String {
        switch themeMode {
        case 1: return "主题：黑（点按切换）"
        case 2: return "主题：白（点按切换）"
        default: return "主题：跟随系统（点按切换）"
        }
    }

    func cycleTheme() { themeMode = (themeMode + 1) % 3 }

    func applyTheme() {
        let style: UIUserInterfaceStyle =
            themeMode == 1 ? .dark : (themeMode == 2 ? .light : .unspecified)
        webView?.overrideUserInterfaceStyle = style
        // Also tell the page, for sites keying off color-scheme.
        let scheme = themeMode == 1 ? "dark"
            : (themeMode == 2 ? "light" : "")
        webView?.evaluateJavaScript(
            "document.documentElement.style.colorScheme = '\(scheme)';",
            completionHandler: nil)
    }

    weak var webView: WKWebView?
    private var splashTimeout: DispatchWorkItem?

    func loadHome() {
        showSplashScreen()
        var request = URLRequest(url: homeURL)
        request.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
        webView?.load(request)
    }

    func reload() {
        showSplashScreen()
        webView?.reload()
    }

    func openInSafari() {
        let url = webView?.url ?? homeURL
        UIApplication.shared.open(url)
    }

    /// Clear cache but keep cookies / local storage so login survives.
    func clearCache() {
        let types: Set<String> = [
            WKWebsiteDataTypeDiskCache,
            WKWebsiteDataTypeMemoryCache,
            WKWebsiteDataTypeOfflineWebApplicationCache,
            WKWebsiteDataTypeFetchCache,
            WKWebsiteDataTypeServiceWorkerRegistrations
        ]
        WKWebsiteDataStore.default().removeData(
            ofTypes: types,
            modifiedSince: .distantPast
        ) { [weak self] in
            DispatchQueue.main.async { self?.reload() }
        }
    }

    func goBackOrHome() {
        guard let webView else { return }
        if webView.canGoBack {
            webView.goBack()
        } else {
            loadHome()
        }
    }

    func showSplashScreen() {
        showSplash = true
        splashTimeout?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.showSplash = false
        }
        splashTimeout = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: work)
    }

    func hideSplash() {
        splashTimeout?.cancel()
        showSplash = false
    }

    func applyBackdrop(rgb: [Double]) {
        guard rgb.count >= 3 else { return }
        let r = rgb[0] / 255, g = rgb[1] / 255, b = rgb[2] / 255
        backdropColor = Color(red: r, green: g, blue: b)
        backdropIsDark = (0.299 * r + 0.587 * g + 0.114 * b) < 0.55
    }
}

struct WebView: UIViewRepresentable {
    let model: WebViewModel

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        // Persistent store: login cookies survive app restarts.
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        // Let the page use mic/camera for voice after system prompt.
        config.preferences.isElementFullscreenEnabled = true

        // Sample the page header color so the status-bar strip blends in.
        let bgScript = WKUserScript(
            source: """
            (function() {
              function sample() {
                try {
                  var el = document.elementFromPoint(
                    window.innerWidth / 2, 8);
                  var node = el;
                  while (node) {
                    var bg = getComputedStyle(node).backgroundColor;
                    var m = bg && bg.match(/rgba?\\((\\d+),\\s*(\\d+),\\s*(\\d+)(?:,\\s*([\\d.]+))?\\)/);
                    if (m && (m[4] === undefined || parseFloat(m[4]) > 0.5)) {
                      window.webkit.messageHandlers.bgcolor.postMessage(
                        [parseInt(m[1]), parseInt(m[2]), parseInt(m[3])]);
                      return;
                    }
                    node = node.parentElement;
                  }
                } catch (e) {}
              }
              sample();
              setInterval(sample, 1500);
            })();
            """,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        )
        config.userContentController.addUserScript(bgScript)

        // Report when real content is present so the splash can fade.
        let readyScript = WKUserScript(
            source: """
            (function() {
              var sent = false;
              function check() {
                if (sent) return;
                var text = (document.body && document.body.innerText) || '';
                if (text.trim().length > 40) {
                  sent = true;
                  window.webkit.messageHandlers.ready.postMessage(true);
                }
              }
              check();
              var iv = setInterval(function() {
                check();
                if (sent) clearInterval(iv);
              }, 150);
              setTimeout(function() { clearInterval(iv); }, 10000);
            })();
            """,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        )
        config.userContentController.addUserScript(readyScript)

        // Force Simplified Chinese UI language for the page.
        let langScript = WKUserScript(
            source: """
            (function() {
              try {
                Object.defineProperty(navigator, 'language',
                  { get: function() { return 'zh-CN'; } });
                Object.defineProperty(navigator, 'languages',
                  { get: function() { return ['zh-CN', 'zh']; } });
              } catch (e) {}
              try {
                document.documentElement.lang = 'zh-Hans';
              } catch (e) {}
            })();
            """,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        config.userContentController.addUserScript(langScript)

        config.userContentController.add(context.coordinator, name: "bgcolor")
        config.userContentController.add(context.coordinator, name: "ready")

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        // Safari UA: some identity providers reject obvious webviews.
        webView.customUserAgent =
            "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) " +
            "AppleWebKit/605.1.15 (KHTML, like Gecko) " +
            "Version/18.0 Mobile/15E148 Safari/604.1"
        webView.allowsBackForwardNavigationGestures = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        model.webView = webView
        context.coordinator.observe(webView)
        context.coordinator.installEdgeGestures(on: webView)
        model.showSplashScreen()
        model.applyTheme()
        var request = URLRequest(url: model.homeURL)
        request.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
        webView.load(request)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate,
                             WKScriptMessageHandler {
        let model: WebViewModel
        private var progressObservation: NSKeyValueObservation?
        private var loadingObservation: NSKeyValueObservation?

        init(model: WebViewModel) { self.model = model }

        func observe(_ webView: WKWebView) {
            progressObservation = webView.observe(
                \.estimatedProgress, options: [.new]
            ) { [weak self] view, _ in
                DispatchQueue.main.async {
                    self?.model.progress = view.estimatedProgress
                }
            }
            loadingObservation = webView.observe(
                \.isLoading, options: [.new]
            ) { [weak self] view, _ in
                DispatchQueue.main.async {
                    self?.model.isLoading = view.isLoading
                }
            }
        }

        // Edge swipe from either side goes back (home if no history).
        func installEdgeGestures(on webView: WKWebView) {
            let left = UIScreenEdgePanGestureRecognizer(
                target: self, action: #selector(handleLeftEdge(_:)))
            left.edges = .left
            webView.addGestureRecognizer(left)
            let right = UIScreenEdgePanGestureRecognizer(
                target: self, action: #selector(handleRightEdge(_:)))
            right.edges = .right
            webView.addGestureRecognizer(right)
        }

        @objc func handleLeftEdge(_ gesture: UIScreenEdgePanGestureRecognizer) {
            guard gesture.state == .ended else { return }
            if gesture.translation(in: gesture.view).x > 60 {
                model.goBackOrHome()
            }
        }

        @objc func handleRightEdge(_ gesture: UIScreenEdgePanGestureRecognizer) {
            guard gesture.state == .ended else { return }
            if gesture.translation(in: gesture.view).x < -60 {
                model.goBackOrHome()
            }
        }

        // Popups (login flows, target=_blank) load in place so auth
        // redirects and cookies stay inside the app.
        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if let url = navigationAction.request.url {
                webView.load(URLRequest(url: url))
            }
            return nil
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url,
                  let scheme = url.scheme?.lowercased() else {
                decisionHandler(.allow)
                return
            }
            if scheme != "http" && scheme != "https" && scheme != "about"
                && scheme != "blob" && scheme != "data" {
                // tel:, mailto:, app links etc. go to the system.
                UIApplication.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            // Meta account pages ignore Accept-Language; force Simplified
            // Chinese via the locale parameter they honor.
            if let host = url.host?.lowercased(),
               host.contains("accountscenter") || host.hasSuffix("meta.com")
                || host.hasSuffix("facebook.com") || host.hasSuffix("instagram.com"),
               var comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
               !(comps.queryItems?.contains(where: { $0.name == "locale" }) ?? false) {
                var items = comps.queryItems ?? []
                items.append(URLQueryItem(name: "locale", value: "zh_CN"))
                comps.queryItems = items
                if let localized = comps.url {
                    var request = URLRequest(url: localized)
                    request.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
                    decisionHandler(.cancel)
                    webView.load(request)
                    return
                }
            }
            decisionHandler(.allow)
        }

        // Grant mic/camera capture after the system permission prompt
        // (usage descriptions are in Info.plist).
        func webView(
            _ webView: WKWebView,
            requestMediaCapturePermissionFor origin: WKSecurityOrigin,
            initiatedByFrame frame: WKFrameInfo,
            type: WKMediaCaptureType,
            decisionHandler: @escaping (WKPermissionDecision) -> Void
        ) {
            decisionHandler(.grant)
        }

        func webView(_ webView: WKWebView,
                     didFinish navigation: WKNavigation!) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                self.model.hideSplash()
            }
        }

        func webView(_ webView: WKWebView,
                     didFailProvisionalNavigation navigation: WKNavigation!,
                     withError error: Error) {
            model.hideSplash()
        }

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            switch message.name {
            case "bgcolor":
                if let rgb = message.body as? [Double] {
                    model.applyBackdrop(rgb: rgb)
                } else if let rgb = message.body as? [Int] {
                    model.applyBackdrop(rgb: rgb.map(Double.init))
                }
            case "ready":
                model.hideSplash()
            default:
                break
            }
        }
    }
}
