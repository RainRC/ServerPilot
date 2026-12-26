import Foundation
import WebKit

/// Keeps a small number of panel web views alive so that panel logins
/// (cookies, localStorage and sessionStorage) survive closing and reopening a panel.
@MainActor
final class WebViewStore {
    static let shared = WebViewStore()

    private var views: [String: WKWebView] = [:]
    private var order: [String] = []
    private let limit = 8

    private init() {}

    func webView(for key: String) -> WKWebView {
        if let existing = views[key] {
            order.removeAll { $0 == key }
            order.append(key)
            return existing
        }

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsLinkPreview = true
        webView.isInspectable = true

        views[key] = webView
        order.append(key)
        evictIfNeeded()
        return webView
    }

    func remove(key: String) {
        views.removeValue(forKey: key)
        order.removeAll { $0 == key }
    }

    func removeAll(forHost hostID: UUID) {
        let prefix = hostID.uuidString + "-"
        for key in order where key.hasPrefix(prefix) {
            views.removeValue(forKey: key)
        }
        order.removeAll { $0.hasPrefix(prefix) }
    }

    private func evictIfNeeded() {
        while order.count > limit {
            let key = order.removeFirst()
            views.removeValue(forKey: key)
        }
    }
}
