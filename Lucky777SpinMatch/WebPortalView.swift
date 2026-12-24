import OSLog
import Security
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
    @State private var didRetryAutomatically = false
    @State private var usingFallback = false
    @State private var loadingIndicatorHidden = false
    @State private var needsSettings = false
    @State private var notice: String?
    @Environment(\.openURL) private var openURL

    let entry: WebPortalEntry
    var fallbackEntry: WebPortalEntry?
    var appleReturnURI: URL?
    var presentation = Presentation.settings
    var onClose: (() -> Void)?
    var onStartGame: (() -> Void)?
    var onEntryLoaded: ((WebPortalEntry) -> Void)?
    var startupProgress: Binding<Double?>?

    static let initialStartupProgress = 0.18

    var body: some View {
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
                        if phase.failure == nil {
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
                    Color.black.frame(height: max(0, topInset - 10))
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
        .task(id: phase) {
            guard phase == .waitingToRetry else { return }
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, phase == .waitingToRetry else { return }
            // Move to a new WebView with the same URL after giving the server time to recover.
            attempt += 1
            loadingIndicatorHidden = false
            phase = .loading
        }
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
        let currentEntry = usingFallback ? (fallbackEntry ?? entry) : entry
        return ZStack {
            PortalWebPage(entry: currentEntry, appleReturnURI: appleReturnURI, extendsToBottom: presentation.extendsToBottom,
                          waitsForStartupFrame: startupProgress != nil,
                          reloadsFromNetwork: currentAttempt > 0,
                          progressChanged: { progress in
                              guard currentAttempt == attempt, phase == .loading, let startupProgress else { return }
                              let total = Self.initialStartupProgress + 0.78 * progress
                              startupProgress.wrappedValue = max(startupProgress.wrappedValue ?? 0, total)
                          },
                          loaded: {
                              guard currentAttempt == attempt, phase == .loading else { return }
                              showPage()
                              onEntryLoaded?(currentEntry)
                          },
                          failed: { failure in
                              if currentAttempt == attempt { loadingFailed(failure) }
                          },
                          hideLoadingIndicator: { if currentAttempt == attempt { loadingIndicatorHidden = true } },
                          close: close, photoResult: showPhotoResult)
                .id(currentAttempt)
                .accessibilityHidden(phase != .ready)
                .allowsHitTesting(phase == .ready)

            switch phase {
            case .loading, .waitingToRetry:
                if presentation == .settings {
                    Palette.panel.overlay {
                        if !loadingIndicatorHidden { ProgressView("Loading page…").tint(Palette.rose) }
                    }
                }
            case .failed(let failure):
                if presentation.extendsToBottom {
                    Color.black.overlay {
                        failedPage(failure, foreground: .white, enterGameForeground: .white)
                    }
                } else {
                    Palette.panel.overlay {
                        failedPage(failure, foreground: Palette.ink, enterGameForeground: Palette.rose)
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
            Text("Website")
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

    private func failedPage(_ failure: PortalLoadFailure, foreground: Color, enterGameForeground: Color) -> some View {
        VStack(spacing: 12) {
            Text(failure.title)
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(foreground)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Button("Try Again", action: retry)
                .buttonStyle(PrimaryStyle())
            if failure == .offline {
                Button("Open Settings", action: openSettings)
                    .buttonStyle(PrimaryStyle(secondary: true))
            }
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
            startupProgress?.wrappedValue = nil
        }
    }

    private func loadingFailed(_ failure: PortalLoadFailure) {
        if phase == .loading, !usingFallback, fallbackEntry != nil {
            usingFallback = true
            restartPage()
        } else if phase == .loading && failure.canRetryAutomatically && !didRetryAutomatically {
            didRetryAutomatically = true
            phase = .waitingToRetry
        } else {
            phase = .failed(failure)
            startupProgress?.wrappedValue = nil
        }
    }

    private func retry() {
        guard phase.failure != nil else { return }
        usingFallback = false
        restartPage()
    }

    private func restartPage() {
        didRetryAutomatically = false
        loadingIndicatorHidden = false
        startupProgress?.wrappedValue = Self.initialStartupProgress
        phase = .loading
        attempt += 1
    }

    private enum LoadPhase: Equatable {
        case loading, waitingToRetry, ready, failed(PortalLoadFailure)

        var failure: PortalLoadFailure? {
            if case .failed(let failure) = self { return failure }
            return nil
        }
    }
}

private enum PortalLoadFailure: Equatable {
    case server(Int), timedOut, connectionLost, offline, other

    var title: LocalizedStringKey {
        switch self {
        case .server: "The website is temporarily unavailable"
        case .timedOut: "The webpage took too long to load"
        case .connectionLost: "The connection was interrupted"
        case .offline: "No internet connection"
        case .other: "Couldn't open the webpage"
        }
    }

    var canRetryAutomatically: Bool {
        switch self {
        case .server(500), .server(502), .server(503), .server(504), .timedOut, .connectionLost: true
        default: false
        }
    }
}

private struct PortalSession {
    private let account: String

    init(origin: URL) {
        account = "https://\(origin.host?.lowercased() ?? ""):\(origin.port ?? 443)"
    }

    private struct Credentials: Codable {
        let token: String
        let expiresAt: Date?
    }

    private var keychainQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "Lucky777.webPortal.session",
            kSecAttrAccount as String: account
        ]
    }

    func updateToken(_ token: String, expiresIn: Int) {
        let query = keychainQuery
        guard !token.isEmpty, expiresIn >= 0 else {
            SecItemDelete(query as CFDictionary)
            return
        }
        let expiresAt = expiresIn == 0 ? nil : Date().addingTimeInterval(TimeInterval(expiresIn))
        let credentials = Credentials(token: token, expiresAt: expiresAt)
        guard let data = try? JSONEncoder().encode(credentials) else { return }
        let attributes = [kSecValueData as String: data]
        if SecItemUpdate(query as CFDictionary, attributes as CFDictionary) == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            SecItemAdd(item as CFDictionary, nil)
        }
    }

    var activeCredentials: (expiresAt: Date?, isActive: Bool) {
        let query = keychainQuery
        var lookup = query
        lookup[kSecReturnData as String] = true
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(lookup as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let credentials = try? JSONDecoder().decode(Credentials.self, from: data),
              !credentials.token.isEmpty else { return (nil, false) }
        if let expiresAt = credentials.expiresAt, expiresAt <= Date() {
            SecItemDelete(query as CFDictionary)
            return (nil, false)
        }
        return (credentials.expiresAt, true)
    }
}

private struct PortalWebPage: UIViewRepresentable {
    let entry: WebPortalEntry
    let appleReturnURI: URL?
    let extendsToBottom: Bool
    let waitsForStartupFrame: Bool
    let reloadsFromNetwork: Bool
    let progressChanged: (Double) -> Void
    let loaded: () -> Void
    let failed: (PortalLoadFailure) -> Void
    let hideLoadingIndicator: () -> Void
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
        private static let logger = Logger(subsystem: "com.lucky777.shine", category: "WebPortal")
        var page: PortalWebPage
        private var bridge: HTMLBridge?
        private let appleWebAuth: HTMLBridgeAppleWebAuth?
        private let session: PortalSession
        private weak var webView: WKWebView?
        private var timeout: Task<Void, Never>?
        private var sessionExpiryRefresh: Task<Void, Never>?
        private var progressObservation: NSKeyValueObservation?
        private var initialNavigation: WKNavigation?
        private var waitingForInitialPage = true
        private var stopped = false

        init(page: PortalWebPage) {
            self.page = page
            session = PortalSession(origin: page.entry.url)
            appleWebAuth = page.appleReturnURI.flatMap { HTMLBridgeAppleWebAuth(returnURI: $0) }
        }

        func makeWebView() -> WKWebView {
            let webConfiguration = WKWebViewConfiguration()
            webConfiguration.websiteDataStore = .default()
            webConfiguration.defaultWebpagePreferences.preferredContentMode = .mobile
            if page.entry.permitsNativeBridge { installBridge(in: webConfiguration) }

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
                scheduleSessionExpiryRefresh()
                NotificationCenter.default.addObserver(self, selector: #selector(adjustChanged),
                                                       name: HTMLBridgeAdjustSnapshot.didChange, object: nil)
                NotificationCenter.default.addObserver(self, selector: #selector(didBecomeActive),
                                                       name: UIApplication.didBecomeActiveNotification, object: nil)
            }
            if page.waitsForStartupFrame {
                progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] _, change in
                    guard let progress = change.newValue else { return }
                    Task { @MainActor [weak self] in
                        guard let self, !stopped, waitingForInitialPage else { return }
                        page.progressChanged(progress)
                    }
                }
            }
            let cachePolicy: URLRequest.CachePolicy = page.reloadsFromNetwork
                ? .reloadIgnoringLocalCacheData : .useProtocolCachePolicy
            #if DEBUG && targetEnvironment(simulator)
            let initialURL: URL
            if ProcessInfo.processInfo.arguments.contains("-verify-lucky777-bridge"),
               var parts = URLComponents(url: page.entry.url, resolvingAgainstBaseURL: false) {
                parts.path = "/check-native-interface"
                parts.query = "locale=zh-CN&_s=60&_openCommand=true"
                parts.fragment = nil
                initialURL = parts.url ?? page.entry.url
            } else {
                initialURL = page.entry.url
            }
            #else
            let initialURL = page.entry.url
            #endif
            webView.load(URLRequest(url: initialURL, cachePolicy: cachePolicy, timeoutInterval: 25))
            timeout = Task { [weak self, weak webView] in
                try? await Task.sleep(for: .seconds(25))
                guard !Task.isCancelled, let self, let webView, waitingForInitialPage else { return }
                Self.logger.error("Timed out waiting for the initial webpage")
                fail(webView, reason: .timedOut)
            }
            return webView
        }

        private func installBridge(in configuration: WKWebViewConfiguration) {
            let bridge = HTMLBridge(
                trustedPageURL: page.entry.url,
                sdkSnapshot: { [session] in Self.reportSDKData(session: session) },
                hideSplashView: { [weak self] in self?.page.hideLoadingIndicator() },
                exitApp: { [weak self] in self?.page.close() },
                openAppBrowser: { HTMLBridge.openInSystemBrowser($0) },
                saveImage: { [weak self] data, fileName in
                    HTMLBridge.saveToPhotos(data, filename: fileName) { [weak self] result in
                        self?.page.photoResult(result)
                    }
                },
                saveImageFailed: { [weak self] in self?.page.photoResult(.failed) },
                updateLanguage: { value in
                    let language = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !language.isEmpty else { return }
                    UserDefaults.standard.set(language, forKey: "webPortal.language")
                },
                updateToken: { [weak self] token, expiresIn in
                    self?.session.updateToken(token, expiresIn: expiresIn)
                    self?.scheduleSessionExpiryRefresh()
                }
            )
            bridge?.enableGeolocation()
            if let appleWebAuth { bridge?.attachAdapter(appleWebAuth) }
            bridge?.install(in: configuration)
            self.bridge = bridge
        }

        func close(_ webView: WKWebView) {
            stopped = true
            timeout?.cancel()
            sessionExpiryRefresh?.cancel()
            progressObservation = nil
            initialNavigation = nil
            NotificationCenter.default.removeObserver(self)
            webView.navigationDelegate = nil
            webView.uiDelegate = nil
            webView.stopLoading()
            bridge?.uninstall()
            bridge = nil
        }

        private static func reportSDKData(session: PortalSession) -> [String: Any] {
            let bundle = Bundle.main
            let device = UIDevice.current
            var hardware = utsname()
            let hardwareModel = uname(&hardware) == 0 ? withUnsafeBytes(of: &hardware.machine) { bytes in
                String(decoding: bytes.prefix(while: { $0 != 0 }), as: UTF8.self)
            } : nil
            let model = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"]
                ?? hardwareModel ?? device.model
            var package: [String: Any] = [
                "package_name": bundle.bundleIdentifier ?? "",
                "brand": "Apple",
                "model": model,
                "device_name": device.localizedModel,
                "device_id": WebPortalConfiguration.deviceID,
                "store_name": "apple",
                "version": bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
                "build_number": bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
            ]
            var report: [String: Any] = [
                "app_first_open": WebPortalConfiguration.isFirstAppOpen ? 1 : 0,
                "sessionActive": session.activeCredentials.isActive
            ]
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
            scheduleSessionExpiryRefresh()
            let adjust = HTMLBridgeAdjustSnapshot.current
            adjust?.updateAuthorization()
            guard !waitingForInitialPage, let webView, let bridge else { return }
            bridge.refreshSDKData(in: webView)
            bridge.requestTrackingAuthorizationIfNeeded(in: webView) { [weak adjust] in
                adjust?.updateAuthorization()
            }
        }

        private func scheduleSessionExpiryRefresh() {
            sessionExpiryRefresh?.cancel()
            sessionExpiryRefresh = nil
            guard let expiry = session.activeCredentials.expiresAt else { return }
            let delay = min(max(0, expiry.timeIntervalSinceNow), 86_400)
            sessionExpiryRefresh = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                guard let self, !Task.isCancelled, let webView else { return }
                bridge?.refreshSDKData(in: webView)
                scheduleSessionExpiryRefresh()
            }
        }

        private func finishInitialLoad() {
            guard !stopped, waitingForInitialPage else { return }
            waitingForInitialPage = false
            timeout?.cancel()
            progressObservation = nil
            initialNavigation = nil
            page.loaded()
        }

        private func fail(_ webView: WKWebView, reason: PortalLoadFailure = .other) {
            guard !stopped else { return }
            close(webView)
            page.failed(reason)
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
            if page.entry.contains(url) {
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
                Self.logger.error("Startup navigation blocked: \(url.scheme ?? "none", privacy: .public) / \(url.host ?? "none", privacy: .public)")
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
            if page.entry.contains(response.response.url), response.canShowMIMEType,
               status.map({ (200..<300).contains($0) && $0 != 204 && $0 != 205 }) == true {
                decisionHandler(.allow)
            } else {
                Self.logger.error("Main document rejected: host=\(response.response.url?.host ?? "none", privacy: .public), status=\(status ?? 0, privacy: .public), mime=\(response.response.mimeType ?? "none", privacy: .public), canShow=\(response.canShowMIMEType, privacy: .public)")
                decisionHandler(.cancel)
                if let status, (500..<600).contains(status) {
                    fail(webView, reason: .server(status))
                } else {
                    fail(webView)
                }
            }
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            if waitingForInitialPage && page.waitsForStartupFrame { initialNavigation = navigation }
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            appleWebAuth?.invalidateDocument()
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if waitingForInitialPage && page.waitsForStartupFrame {
                guard let navigation, navigation === initialNavigation,
                      page.entry.contains(webView.url) else { return }
                webView.callAsyncJavaScript(
                    """
                    const hasVisibleContent = () => {
                        const body = document.body;
                        if (!body || getComputedStyle(body).visibility !== 'visible') return false;
                        if (body.innerText.trim().length > 0) return true;
                        return Array.from(body.querySelectorAll('img, svg, canvas, video, iframe')).some(element => {
                            const bounds = element.getBoundingClientRect();
                            const style = getComputedStyle(element);
                            return bounds.width > 0 && bounds.height > 0
                                && style.visibility === 'visible' && style.opacity !== '0';
                        });
                    };
                    const deadline = performance.now() + 25_000;
                    while (!hasVisibleContent()) {
                        if (performance.now() >= deadline) return false;
                        await new Promise(resolve => setTimeout(resolve, 100));
                    }
                    return new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(() => resolve(true))));
                    """,
                    arguments: [:], in: nil, in: .defaultClient
                ) { [weak self, weak webView] result in
                    guard let self, let webView, !stopped, navigation === initialNavigation else { return }
                    guard (try? result.get()) as? Bool == true else {
                        fail(webView)
                        return
                    }
                    finishInitialLoad()
                    if bridge != nil { didBecomeActive() }
                }
                return
            }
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
            Self.logger.error("Navigation failed: domain=\(error.domain, privacy: .public), code=\(error.code, privacy: .public)")
            guard error.domain == NSURLErrorDomain else {
                fail(webView)
                return
            }
            let reason: PortalLoadFailure = switch error.code {
            case NSURLErrorTimedOut: .timedOut
            case NSURLErrorNetworkConnectionLost: .connectionLost
            case NSURLErrorNotConnectedToInternet: .offline
            default: .other
            }
            fail(webView, reason: reason)
        }
    }
}
