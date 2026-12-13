import SwiftUI
import WebKit

@MainActor @Observable final class ReaderState {
    let webView = WKWebView()
    var surface = ReaderSurface(background: .white)
    var error: String?
    var loading = true
    var url: URL?
    var canGoBack = false
}

struct ReaderSchemeKey: PreferenceKey {
    static let defaultValue: ColorScheme? = nil
    static func reduce(value: inout ColorScheme?, nextValue: () -> ColorScheme?) {
        value = nextValue() ?? value
    }
}

struct ReaderSurface {
    let background: Color
    let scheme: ColorScheme

    init(background: UIColor) {
        // WebKit supplies the composited document color. Pick contrasting system controls
        // without changing the website's own preferred color scheme.
        self.background = Color(uiColor: background)
        let rgb = self.background.resolve(in: EnvironmentValues())
        let luminance = 0.2126 * rgb.linearRed + 0.7152 * rgb.linearGreen + 0.0722 * rgb.linearBlue
        scheme = luminance > 0.179 ? .light : .dark
    }
}

struct ReaderView: View {
    let url: URL
    let title: String
    @State private var state = ReaderState()
    var body: some View {
        Browser(state: state, url: url)
            .ignoresSafeArea(.container, edges: .bottom)
            .preference(key: ReaderSchemeKey.self, value: state.surface.scheme)
            .background(state.surface.background.ignoresSafeArea())
            .overlay(alignment: .top) {
                if state.loading {
                    ProgressView().padding(12).glassSurface()
                        .environment(\.colorScheme, state.surface.scheme)
                }
            }
            .overlay {
                if let error = state.error {
                    ContentUnavailableView {
                        Label("页面暂时无法打开", systemImage: "wifi.exclamationmark")
                    } description: { Text(error) } actions: { Button("重试") { state.error = nil; state.webView.reload() } }
                    .environment(\.colorScheme, state.surface.scheme)
                }
            }
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .toolbarBackground(state.surface.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(state.surface.scheme, for: .navigationBar)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    ShareLink(item: state.url ?? url, subject: Text(title)) { Label("分享", systemImage: "square.and.arrow.up") }
                        .accessibilityIdentifier("reader-share")
                    Menu {
                        Button("网页后退", systemImage: "chevron.left") { state.webView.goBack() }.disabled(!state.canGoBack)
                        Button("刷新", systemImage: "arrow.clockwise") { state.webView.reload() }
                        Link("在 Safari 打开", destination: state.url ?? url)
                    } label: { Image(systemName: "ellipsis") }
                        .accessibilityLabel("网页选项").accessibilityIdentifier("reader-actions")
                }
            }
    }
}

struct Browser: UIViewRepresentable {
    let state: ReaderState
    let url: URL
    func makeUIView(context: Context) -> WKWebView {
        // Keep CSS prefers-color-scheme independent of subsequent reader chrome updates.
        state.webView.overrideUserInterfaceStyle = context.environment.colorScheme == .dark ? .dark : .light
        state.webView.navigationDelegate = context.coordinator
        state.webView.allowsBackForwardNavigationGestures = true
        state.webView.load(URLRequest(url: url))
        return state.webView
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(state: state) }
    class Coordinator: NSObject, WKNavigationDelegate {
        let state: ReaderState
        private var backgroundObservation: NSKeyValueObservation?

        init(state: ReaderState) {
            self.state = state
            super.init()
            backgroundObservation = state.webView.observe(\.underPageBackgroundColor, options: [.initial, .new]) { [weak state] _, _ in
                Task { @MainActor in
                    guard let state else { return }
                    let view = state.webView
                    state.surface = ReaderSurface(background: view.underPageBackgroundColor.resolvedColor(with: view.traitCollection))
                }
            }
        }
        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { state.loading = true; state.error = nil }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            state.loading = false; state.url = webView.url; state.canGoBack = webView.canGoBack
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { state.loading = false; state.error = error.localizedDescription }
        }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { state.loading = false; state.error = error.localizedDescription }
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url, webURL(url.absoluteString) != nil else { decisionHandler(.cancel); return }
            if navigationAction.targetFrame == nil { webView.load(navigationAction.request); decisionHandler(.cancel) }
            else { decisionHandler(.allow) }
        }
    }
}
