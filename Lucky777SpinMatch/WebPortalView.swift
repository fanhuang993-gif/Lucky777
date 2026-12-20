import SwiftUI
import WebKit

struct WebPortalView: View {
    enum Presentation: Equatable {
        case welcome
        case fullScreen(topInset: CGFloat)
        case settings

        var extendsToBottom: Bool {
            if case .fullScreen = self { return true }
            return false
        }
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var attempt = 0
    @State private var phase = LoadPhase.loading
    @State private var needsSettings = false
    @State private var notice: String?
    @Environment(\.openURL) private var openURL

    let entryURLs: [URL]
    var presentation = Presentation.settings
    var onClose: (() -> Void)?
    var onStartGame: (() -> Void)?

    private var currentURL: URL { entryURLs[attempt % entryURLs.count] }

    var body: some View {
        let hidesWhileLoading = presentation == .welcome && phase == .loading
        Group {
            switch presentation {
            case .welcome:
                ZStack {
                    Color.black.opacity(0.28).ignoresSafeArea()
                    VStack(spacing: 12) {
                        welcomeHeader
                        pageContent
                            .clipShape(RoundedRectangle(cornerRadius: 19))
                            .overlay {
                                RoundedRectangle(cornerRadius: 19)
                                    .strokeBorder(Palette.frame, lineWidth: 1.5)
                                    .allowsHitTesting(false)
                            }
                        if phase != .failed {
                            Button("Start Game", action: onStartGame ?? close)
                                .buttonStyle(PrimaryStyle())
                                .accessibilityIdentifier("startup-start-game")
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: 540, maxHeight: 650)
                    .modifier(Panel(radius: 30, tint: Color(rgb: 0xFAD3E8)))
                    .padding(.horizontal, 22)
                    .padding(.vertical, 36)
                }
            case .fullScreen(let topInset):
                VStack(spacing: 0) {
                    Color.black.frame(height: topInset)
                    pageContent
                }
                .background(Color.black.ignoresSafeArea())
                .statusBarHidden(false)
            case .settings:
                VStack(spacing: 0) {
                    browserHeader
                    pageContent
                }
                .background(Palette.panel)
                .presentationDetents([.large])
                .presentationBackground(Palette.panel)
                .presentationCornerRadius(30)
            }
        }
        .opacity(hidesWhileLoading ? 0 : 1)
        .allowsHitTesting(!hidesWhileLoading)
        .accessibilityHidden(hidesWhileLoading)
        .onChange(of: scenePhase) { _, value in
            if value == .active && needsSettings {
                needsSettings = false
                retry()
            }
        }
        .alert(notice ?? "", isPresented: Binding(
            get: { notice != nil },
            set: { if !$0 { notice = nil } }
        )) {
            Button("OK", role: .cancel) {}
        }
    }

    private var pageContent: some View {
        let currentAttempt = attempt
        return ZStack {
            PortalWebPage(url: currentURL, extendsToBottom: presentation.extendsToBottom,
                          loaded: { if currentAttempt == attempt { showPage() } },
                          failed: { if currentAttempt == attempt { loadingFailed() } },
                          close: close, photoResult: showPhotoResult)
                .id(currentAttempt)
                .accessibilityHidden(phase != .ready)
                .allowsHitTesting(phase == .ready)

            switch phase {
            case .loading:
                if presentation.extendsToBottom {
                    Color.black.overlay {
                        ProgressView("Loading page…")
                            .tint(.white)
                            .foregroundStyle(.white)
                    }
                } else if presentation == .settings {
                    Palette.panel.overlay { ProgressView("Loading page…").tint(Palette.rose) }
                }
            case .failed:
                if presentation.extendsToBottom {
                    Color.black.overlay {
                        failedPage(foreground: .white, enterGameForeground: .white)
                    }
                } else {
                    Palette.panel.overlay {
                        failedPage(foreground: Palette.ink, enterGameForeground: Palette.rose)
                    }
                }
            case .ready:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func close() {
        if let onClose { onClose() } else { dismiss() }
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        needsSettings = true
        openURL(url) { accepted in
            if !accepted { needsSettings = false }
        }
    }

    private var welcomeHeader: some View {
        HStack(spacing: 9) {
            Image(systemName: "sparkle")
                .foregroundStyle(Palette.rose)
                .accessibilityHidden(true)
            Text("Lucky 777")
                .font(.system(.title2, design: .rounded, weight: .heavy))
                .foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)
            Image(systemName: "sparkle")
                .foregroundStyle(Palette.rose)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 4)
    }

    private var browserHeader: some View {
        HStack {
            Text("Lucky Fizz")
                .font(.system(.title2, design: .rounded, weight: .heavy))
                .foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button("Done") { dismiss() }
                .buttonStyle(PrimaryStyle(secondary: true))
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityIdentifier("web-portal-done")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private func showPhotoResult(_ result: HTMLBridge.PhotoSaveResult) {
        notice = switch result {
        case .saved: "Image saved to Photos"
        case .permissionDenied: "Allow photo access in Settings to save images"
        case .failed: "Couldn't save the image"
        }
    }

    private func failedPage(foreground: Color, enterGameForeground: Color) -> some View {
        VStack(spacing: 12) {
            Text("Webpage load failed")
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(foreground)
                .accessibilityAddTraits(.isHeader)
            Button("Try Again", action: retry)
                .buttonStyle(PrimaryStyle())
            Button("Open Settings", action: openSettings)
                .buttonStyle(PrimaryStyle(secondary: true))
            if presentation != .settings {
                Button("Enter Game", action: close)
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .foregroundStyle(enterGameForeground)
                    .frame(minHeight: 44)
            }
        }
        .frame(maxWidth: 320)
        .padding(16)
        .foregroundStyle(foreground)
    }

    private func showPage() {
        guard phase == .loading else { return }
        if presentation == .settings {
            withAnimation(.easeOut(duration: 0.2)) { phase = .ready }
        } else {
            phase = .ready
        }
    }

    private func loadingFailed() {
        if phase == .loading && attempt % entryURLs.count == 0 && entryURLs.count > 1 {
            attempt += 1
        } else {
            phase = .failed
        }
    }

    private func retry() {
        guard phase == .failed else { return }
        phase = .loading
        attempt += entryURLs.count - attempt % entryURLs.count
    }

    private enum LoadPhase {
        case loading, ready, failed
    }
}

private struct PortalWebPage: UIViewRepresentable {
    let url: URL
    let extendsToBottom: Bool
    let loaded: () -> Void
    let failed: () -> Void
    let close: () -> Void
    let photoResult: (HTMLBridge.PhotoSaveResult) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(page: self) }

    func makeUIView(context: Context) -> WKWebView {
        context.coordinator.makeWebView()
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.page = self
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        coordinator.close(webView)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var page: PortalWebPage
        private var bridge: HTMLBridge?
        private weak var webView: WKWebView?
        private var timeout: Task<Void, Never>?
        private var waitingForInitialPage = true
        private var stopped = false

        init(page: PortalWebPage) {
            self.page = page
        }

        func makeWebView() -> WKWebView {
            let webConfiguration = WKWebViewConfiguration()
            webConfiguration.websiteDataStore = .default()
            webConfiguration.defaultWebpagePreferences.preferredContentMode = .mobile
            installBridge(in: webConfiguration)

            let webView = WKWebView(frame: .zero, configuration: webConfiguration)
            #if DEBUG
            webView.isInspectable = true
            #endif
            let backgroundColor: UIColor = page.extendsToBottom ? .black : UIColor(Palette.cream)
            webView.isOpaque = false
            webView.backgroundColor = backgroundColor
            webView.underPageBackgroundColor = backgroundColor
            if page.extendsToBottom {
                webView.scrollView.contentInsetAdjustmentBehavior = .never
            }
            webView.navigationDelegate = self
            webView.uiDelegate = bridge
            webView.accessibilityIdentifier = "web-portal-page"
            self.webView = webView
            if bridge != nil {
                NotificationCenter.default.addObserver(self, selector: #selector(adjustChanged),
                                                       name: HTMLBridgeAdjustSnapshot.didChange, object: nil)
                NotificationCenter.default.addObserver(self, selector: #selector(didBecomeActive),
                                                       name: UIApplication.didBecomeActiveNotification, object: nil)
            }
            guard bridge != nil else {
                Task { [weak self, weak webView] in
                    if let webView { self?.fail(webView) }
                }
                return webView
            }
            webView.load(URLRequest(url: page.url, timeoutInterval: 25))
            timeout = Task { [weak self, weak webView] in
                try? await Task.sleep(for: .seconds(25))
                guard !Task.isCancelled, let self, let webView, waitingForInitialPage else { return }
                fail(webView)
            }
            return webView
        }

        private func installBridge(in configuration: WKWebViewConfiguration) {
            guard WebPortalConfiguration.current?.permitsBridge(at: page.url) == true else { return }
            let bridge = HTMLBridge(
                trustedPageURL: page.url,
                sdkSnapshot: Self.reportSDKData,
                hideSplashView: { [weak self] in self?.finishInitialLoad() },
                exitApp: { [weak self] in self?.page.close() },
                openAppBrowser: { HTMLBridge.openInSystemBrowser($0) },
                saveImage: { [weak self] data, fileName in
                    HTMLBridge.saveToPhotos(data, filename: fileName) { [weak self] result in
                        self?.page.photoResult(result)
                    }
                },
                saveImageFailed: { [weak self] in self?.page.photoResult(.failed) }
            )
            bridge?.enableGeolocation()
            bridge?.install(in: configuration)
            self.bridge = bridge
        }

        private func allowsNavigation(to url: URL) -> Bool {
            bridge?.isTrustedURL(url) == true
        }

        func close(_ webView: WKWebView) {
            stopped = true
            timeout?.cancel()
            NotificationCenter.default.removeObserver(self)
            webView.navigationDelegate = nil
            webView.uiDelegate = nil
            webView.stopLoading()
            bridge?.uninstall()
            bridge = nil
        }

        private static func reportSDKData() -> [String: Any] {
            let bundle = Bundle.main
            var package: [String: Any] = [
                "package_name": bundle.bundleIdentifier ?? "",
                "store_name": "apple",
                "version": bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
                "build_number": bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
            ]
            var report: [String: Any] = [:]
            if let fields = HTMLBridgeAdjustSnapshot.current?.fields() {
                report["adjust"] = fields
                if let token = fields["ad_app_token"] as? String {
                    package["sdks"] = [["platform": 5, "token": token]]
                }
            }
            report["app_package_info"] = package
            return report
        }

        @objc private func adjustChanged() {
            if let webView { bridge?.refreshSDKData(in: webView) }
        }

        @objc private func didBecomeActive() {
            let adjust = HTMLBridgeAdjustSnapshot.current
            adjust?.updateAuthorization()
            guard !waitingForInitialPage, let webView, let bridge else { return }
            bridge.refreshSDKData(in: webView)
            bridge.requestTrackingAuthorizationIfNeeded(in: webView) { [weak adjust] in
                adjust?.updateAuthorization()
            }
        }

        private func finishInitialLoad() {
            guard !stopped, waitingForInitialPage else { return }
            waitingForInitialPage = false
            timeout?.cancel()
            page.loaded()
        }

        private func fail(_ webView: WKWebView) {
            guard !stopped else { return }
            close(webView)
            page.failed()
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard action.targetFrame?.isMainFrame != false else {
                decisionHandler(.allow)
                return
            }
            guard let url = action.request.url else {
                decisionHandler(.cancel)
                return
            }
            if allowsNavigation(to: url) {
                if action.targetFrame == nil {
                    decisionHandler(.cancel)
                    webView.load(action.request)
                } else {
                    decisionHandler(.allow)
                }
                return
            }

            decisionHandler(.cancel)
            if action.navigationType == .linkActivated, action.sourceFrame.isMainFrame,
               url.scheme?.lowercased() == "https", url.host != nil, url.user == nil, url.password == nil {
                HTMLBridge.openInSystemBrowser(url)
            } else if waitingForInitialPage {
                fail(webView)
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                     decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            guard response.isForMainFrame else {
                decisionHandler(.allow)
                return
            }
            let status = (response.response as? HTTPURLResponse)?.statusCode
            if let url = response.response.url, allowsNavigation(to: url), response.canShowMIMEType,
               status.map({ (200..<400).contains($0) }) == true {
                decisionHandler(.allow)
            } else {
                decisionHandler(.cancel)
                fail(webView)
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            finishInitialLoad()
            if bridge != nil { didBecomeActive() }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handleNavigationError(error, in: webView)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            handleNavigationError(error, in: webView)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            fail(webView)
        }

        private func handleNavigationError(_ error: Error, in webView: WKWebView) {
            let error = error as NSError
            guard error.domain != NSURLErrorDomain || error.code != NSURLErrorCancelled else { return }
            fail(webView)
        }
    }
}
