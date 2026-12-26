import SwiftUI
import WebKit
import Observation

@Observable
final class WebController {
    @ObservationIgnored weak var webView: WKWebView?
    var isLoading = false
    var title = ""
    var errorMessage: String?
    var canGoBack = false
    var canGoForward = false

    func goBack() {
        webView?.goBack()
    }

    func goForward() {
        webView?.goForward()
    }

    func reload() {
        webView?.reload()
    }
}

@MainActor
struct PanelWebView: UIViewRepresentable {
    let url: URL
    let cacheKey: String
    let controller: WebController

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller)
    }

    func makeUIView(context: Context) -> WKWebView {
        let webView = WebViewStore.shared.webView(for: cacheKey)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator

        controller.webView = webView
        sync(webView)
        context.coordinator.load(url, in: webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        controller.webView = webView
        context.coordinator.load(url, in: webView)
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.navigationDelegate = nil
        uiView.uiDelegate = nil
        coordinator.controller.webView = nil
    }

    private func sync(_ webView: WKWebView) {
        controller.isLoading = webView.isLoading
        controller.title = webView.title ?? ""
        controller.canGoBack = webView.canGoBack
        controller.canGoForward = webView.canGoForward
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let controller: WebController
        private var lastRequestedURL: URL?
        init(controller: WebController) {
            self.controller = controller
        }

        func load(_ url: URL, in webView: WKWebView) {
            if webView.url == url {
                lastRequestedURL = url
                return
            }
            guard lastRequestedURL != url else { return }
            lastRequestedURL = url
            controller.errorMessage = nil
            controller.isLoading = true
            webView.load(URLRequest(url: url))
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            controller.isLoading = true
            controller.errorMessage = nil
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            updateNavigationState(webView)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            controller.isLoading = false
            controller.title = webView.title ?? ""
            updateNavigationState(webView)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handle(error)
        }

        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: Error
        ) {
            handle(error)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            webView.reload()
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if navigationAction.targetFrame == nil {
                webView.load(navigationAction.request)
            }
            return nil
        }

        private func handle(_ error: Error) {
            let nsError = error as NSError
            if nsError.code == NSURLErrorCancelled {
                return
            }
            controller.isLoading = false
            controller.errorMessage = error.localizedDescription
        }

        private func updateNavigationState(_ webView: WKWebView) {
            controller.canGoBack = webView.canGoBack
            controller.canGoForward = webView.canGoForward
        }
    }
}
