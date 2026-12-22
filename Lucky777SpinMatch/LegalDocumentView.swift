import SwiftUI
import WebKit

enum LegalDocument: String, Identifiable {
    case privacy = "privacy-policy"
    case terms = "terms-of-use"

    var id: Self { self }

    var title: String {
        switch self {
        case .privacy: "Privacy Policy"
        case .terms: "Terms of Use"
        }
    }
}

struct LegalDocumentView: View {
    @Environment(\.dismiss) private var dismiss
    let document: LegalDocument
    let entry: WebPortalEntry?
    @State private var failed = false

    var body: some View {
        VStack(spacing: 0) {
            Button { dismiss() } label: {
                Label("Back to Settings", systemImage: "chevron.left")
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .foregroundStyle(Palette.rose)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(Palette.cream, in: Capsule())
                    .overlay { Capsule().strokeBorder(Palette.frame, lineWidth: 1.5) }
            }
            .buttonStyle(PressStyle())
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.top, 20)
            .padding(.bottom, 8)

            if let entry, !failed {
                LegalWebPage(entry: entry, failed: { failed = true })
                    .ignoresSafeArea(edges: .bottom)
            } else {
                ContentUnavailableView(document.title, systemImage: "doc.text", description: Text("This page is unavailable."))
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .presentationBackground(Palette.panel)
        .presentationDetents([.large])
        .presentationCornerRadius(30)
        .presentationDragIndicator(.visible)
    }
}

private struct LegalWebPage: UIViewRepresentable {
    @Environment(\.openURL) private var openURL
    let entry: WebPortalEntry
    let failed: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(page: self) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.accessibilityIdentifier = "legal-web-page"
        webView.navigationDelegate = context.coordinator
        webView.load(URLRequest(url: entry.url, timeoutInterval: 25))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let page: LegalWebPage

        init(page: LegalWebPage) { self.page = page }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if action.targetFrame?.isMainFrame == true && page.entry.contains(action.request.url) {
                decisionHandler(.allow)
            } else {
                decisionHandler(.cancel)
                if action.navigationType == .linkActivated, action.sourceFrame.isMainFrame,
                   let url = action.request.url,
                   ["https", "mailto"].contains(url.scheme?.lowercased() ?? "") {
                    page.openURL(url)
                } else if action.targetFrame?.isMainFrame == true {
                    page.failed()
                }
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                     decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            if response.isForMainFrame, page.entry.contains(response.response.url), response.canShowMIMEType,
               let http = response.response as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
                decisionHandler(.allow)
            } else {
                decisionHandler(.cancel)
                if response.isForMainFrame { page.failed() }
            }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            page.failed()
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            page.failed()
        }
    }
}
