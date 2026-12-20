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

    var fileURL: URL? {
        Bundle.main.url(forResource: rawValue, withExtension: "html", subdirectory: "Legal")
    }
}

struct LegalDocumentView: View {
    @Environment(\.dismiss) private var dismiss
    let document: LegalDocument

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

            if let url = document.fileURL {
                LegalWebPage(url: url)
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
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator(openURL: openURL) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let openURL: OpenURLAction

        init(openURL: OpenURLAction) { self.openURL = openURL }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url else {
                decisionHandler(.cancel)
                return
            }
            if url.isFileURL {
                decisionHandler(.allow)
            } else {
                decisionHandler(.cancel)
                if action.navigationType == .linkActivated,
                   ["https", "mailto"].contains(url.scheme?.lowercased() ?? "") {
                    openURL(url)
                }
            }
        }
    }
}
