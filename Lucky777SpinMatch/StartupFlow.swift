import Foundation
import SwiftUI

private struct StartupConfiguration: Decodable {
    let appID: String?
    let administrator: Administrator
    let links: Links
    let adjust: Adjust?
    let appleReturnURI: String?

    private enum CodingKeys: String, CodingKey {
        case administrator, links, adjust
        case appID = "appId"
        case appleReturnURI = "ios_return_uri"
    }

    struct Adjust: Decodable {
        let appToken: String?
    }

    struct Administrator: Decodable {
        let manager: String
        let email: String?

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            email = try? values.decode(String.self, forKey: .email)
            if let value = try? values.decode(String.self, forKey: .manager) {
                manager = value
            } else {
                manager = String(try values.decode(Int64.self, forKey: .manager))
            }
            guard !manager.isEmpty, manager.utf8.allSatisfy({ (48...57).contains($0) }) else {
                throw StartupFailure.configuration
            }
        }

        private enum CodingKeys: String, CodingKey { case manager, email }
    }

    struct Links: Decodable {
        let content: [String: Page]
        let privacyPolicy: String?
        let termsOfUse: String?

        struct Page: Decodable {
            let entryURL: String?
        }
    }

    struct Response: Decodable {
        let code: Int?
        let configuration: StartupConfiguration

        private enum CodingKeys: String, CodingKey { case code, data }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            code = values.contains(.code) ? try values.decode(Int.self, forKey: .code) : nil
            guard values.contains(.data) else {
                configuration = try StartupConfiguration(from: decoder)
                return
            }
            if let wrapped = try? values.decode(Payload.self, forKey: .data) {
                configuration = wrapped.data
            } else {
                configuration = try values.decode(StartupConfiguration.self, forKey: .data)
            }
        }

        private struct Payload: Decodable { let data: StartupConfiguration }

        var isSuccessful: Bool { code == nil || code == 1 }
    }
}

private enum StartupFailure: Error {
    case network
    case configuration
}

private struct StartupPage {
    let portal: WebPortalConfiguration
    let opensFullScreen: Bool
    let adjustAppToken: String?

    static func load() async throws -> Self {
        let endpoint = URL(string: "https://api.hdvideoplay.top/api/vest/config/?key=lucky777")!
        let sessionConfiguration = URLSessionConfiguration.ephemeral
        sessionConfiguration.timeoutIntervalForRequest = 18
        sessionConfiguration.timeoutIntervalForResource = 18
        let session = URLSession(configuration: sessionConfiguration)
        defer { session.finishTasksAndInvalidate() }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(from: endpoint)
        } catch {
            throw StartupFailure.network
        }

        #if DEBUG
        let environment = "debug"
        #else
        let environment = "release"
        #endif

        guard let response = response as? HTTPURLResponse, response.url == endpoint,
              (200..<300).contains(response.statusCode),
              let result = try? JSONDecoder().decode(StartupConfiguration.Response.self, from: data),
              result.isSuccessful else {
            throw StartupFailure.configuration
        }

        let settings = result.configuration
        guard settings.appID == Bundle.main.bundleIdentifier,
              let entry = WebPortalEntry(remoteURL: settings.links.content[environment]?.entryURL),
              let items = URLComponents(url: entry.url, resolvingAgainstBaseURL: false)?.queryItems,
              items.filter({ $0.name == "mApp" }).map(\.value) == ["5"],
              items.filter({ $0.name == "debug" }).map(\.value) == (environment == "debug" ? ["1"] : []) else {
            throw StartupFailure.configuration
        }
        let portal = WebPortalConfiguration(
            entry: entry,
            privacyPolicy: WebPortalEntry(remoteURL: settings.links.privacyPolicy),
            termsOfUse: WebPortalEntry(remoteURL: settings.links.termsOfUse),
            contact: contactURL(settings.administrator.email),
            appleReturnURI: settings.appleReturnURI.flatMap { URL(string: $0) }
        )
        return Self(portal: portal, opensFullScreen: settings.administrator.manager.first == "6",
                    adjustAppToken: settings.adjust?.appToken)
    }

    private static func contactURL(_ email: String?) -> URL? {
        guard let email, email.range(of: #"^[A-Za-z0-9._+\-]+@[A-Za-z0-9.\-]+$"#,
                                     options: .regularExpression) != nil else { return nil }
        var parts = URLComponents()
        parts.scheme = "mailto"
        parts.path = email
        return parts.url
    }
}

struct StartupFlowView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @AppStorage("spinshine.hasCompletedWelcome") private var hasCompletedWelcome = false
    @State private var phase = Phase.waiting
    @State private var pageLoadingProgress: Double?
    @State private var waitingForSettings = false
    @State private var hasBeenActive = false
    @State private var returnedDuringRequest = false
    @State private var retriedOnActivation = false
    @State private var portalConfiguration: WebPortalConfiguration?

    let skipStartup: Bool

    private var startupProgress: Double? {
        guard !skipStartup else { return nil }
        switch phase {
        case .waiting, .loading: return 0.08
        case .page: return pageLoadingProgress
        case .reconnecting, .failed, .home: return nil
        }
    }

    private var usesDarkWindow: Bool {
        guard startupProgress == nil, case .page(let page) = phase else { return false }
        return page.opensFullScreen
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                ArcadeView(portalConfiguration: portalConfiguration)
                    .allowsHitTesting(canUseArcade)
                    .accessibilityHidden(!canUseArcade)

                Group {
                    switch phase {
                    case .page(let page):
                        if page.opensFullScreen {
                            WebPortalView(entry: page.portal.entry,
                                          appleReturnURI: page.portal.appleReturnURI,
                                          presentation: .fullScreen(topInset: geometry.safeAreaInsets.top),
                                          onClose: enterApp, startupProgress: $pageLoadingProgress)
                                .ignoresSafeArea(.container, edges: [.top, .bottom])
                        } else {
                            WebPortalView(entry: page.portal.entry, appleReturnURI: page.portal.appleReturnURI,
                                          presentation: .welcome,
                                          onClose: enterApp, onStartGame: completeWelcome,
                                          startupProgress: $pageLoadingProgress)
                            .transition(.identity)
                        }
                    case .reconnecting, .failed:
                        StartupConnectionView(failure: phase.failure,
                                              retry: { retry(showConnectionProgress: true) },
                                              openSettings: openSettings)
                    case .waiting, .loading, .home:
                        EmptyView()
                    }
                }
                .allowsHitTesting(startupProgress == nil)
                .accessibilityHidden(startupProgress != nil)

                if let startupProgress {
                    StartupLoadingView(progress: startupProgress)
                        .transition(.identity)
                }
            }
        }
        .preferredColorScheme(usesDarkWindow ? .dark : .light)
        .task {
            guard case .waiting = phase else { return }
            if skipStartup { enterApp() } else { await loadConfiguration() }
        }
        .onChange(of: scenePhase, initial: true) { _, value in
            guard value == .active else { return }
            let isReturning = hasBeenActive
            hasBeenActive = true
            if waitingForSettings {
                waitingForSettings = false
                retry()
            } else if isReturning && !retriedOnActivation {
                switch phase {
                case .loading, .reconnecting:
                    returnedDuringRequest = true
                case .failed(.network):
                    retriedOnActivation = true
                    retry()
                default:
                    break
                }
            }
        }
    }

    private var canUseArcade: Bool {
        guard startupProgress == nil else { return false }
        if skipStartup { return true }
        if case .home = phase { return true }
        return false
    }

    private func loadConfiguration(showConnectionProgress: Bool = false) async {
        switch phase {
        case .waiting, .failed: break
        default: return
        }

        phase = showConnectionProgress ? .reconnecting : .loading
        returnedDuringRequest = false
        let clock = ContinuousClock()
        let earliestResult = clock.now + .seconds(2)
        let result: Result<StartupPage, Error>
        do {
            result = .success(try await StartupPage.load())
        } catch {
            result = .failure(error)
        }
        if showConnectionProgress {
            try? await clock.sleep(until: earliestResult)
        }
        guard !Task.isCancelled else {
            phase = .waiting
            return
        }

        switch result {
        case .success(let page):
            if page.portal.entry.permitsNativeBridge {
                HTMLBridgeAdjustSnapshot.configure(remoteAppToken: page.adjustAppToken)
            }
            portalConfiguration = page.portal
            if hasCompletedWelcome && !page.opensFullScreen {
                enterApp()
            } else {
                pageLoadingProgress = WebPortalView.initialStartupProgress
                phase = .page(page)
            }
        case .failure(let error):
            let failure = error as? StartupFailure ?? .configuration
            phase = .failed(failure)
            if case .network = failure, returnedDuringRequest, !retriedOnActivation {
                retriedOnActivation = true
                retry()
            }
        }
    }

    private func retry(showConnectionProgress: Bool = false) {
        Task { await loadConfiguration(showConnectionProgress: showConnectionProgress) }
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        waitingForSettings = true
        openURL(url) { accepted in
            if !accepted { waitingForSettings = false }
        }
    }

    private func enterApp() {
        phase = .home
    }

    private func completeWelcome() {
        hasCompletedWelcome = true
        enterApp()
    }

    private enum Phase {
        case waiting, loading, reconnecting, page(StartupPage), failed(StartupFailure), home

        var failure: StartupFailure? {
            if case .failed(let failure) = self { return failure }
            return nil
        }
    }
}

private struct StartupLoadingView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let progress: Double

    var body: some View {
        ZStack(alignment: .bottom) {
            StartupArtworkView()
                .ignoresSafeArea()

            ProgressView(value: progress) {
                Text("Loading game resources…")
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .progressViewStyle(.linear)
            .tint(Palette.gold)
            .foregroundStyle(.white)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: progress)
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            .background(Palette.ink.opacity(0.9), in: RoundedRectangle(cornerRadius: 18))
            .frame(maxWidth: 300)
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
            .accessibilityIdentifier("startup-loading-progress")
        }
    }
}

private struct StartupArtworkView: View {
    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            // Match the frame and constraints in LaunchScreen.storyboard.
            let artworkWidth = min(size.width * 0.94, size.height * 0.86 * (43.0 / 60.0))

            Image("LaunchBackground")
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .clipped()
                .overlay {
                    Image("LaunchArtwork")
                        .resizable()
                        .scaledToFit()
                        .frame(width: artworkWidth)
                }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Lucky 777")
        .accessibilityIdentifier("startup-artwork")
    }
}

private struct StartupConnectionView: View {
    let failure: StartupFailure?
    let retry: () -> Void
    let openSettings: () -> Void

    private var isNetworkFailure: Bool {
        if case .network = failure { return true }
        return false
    }

    var body: some View {
        ZStack {
            ArcadeBackground()
            VStack(spacing: 16) {
                if failure == nil {
                    ProgressView("Connecting to the network…")
                        .tint(Palette.rose)
                        .foregroundStyle(Palette.ink)
                        .accessibilityIdentifier("startup-connecting")
                } else {
                    failureContent
                }
            }
            .padding(22)
            .frame(maxWidth: 340)
            .modifier(Panel(radius: 24))
            .padding(24)
        }
    }

    @ViewBuilder
    private var failureContent: some View {
        Image(systemName: isNetworkFailure ? "wifi.exclamationmark" : "sparkles")
            .font(.system(size: 32, weight: .semibold))
            .foregroundStyle(Palette.rose)
            .accessibilityHidden(true)
        Text(isNetworkFailure ? "Can't connect" : "Configuration load failed")
            .font(.system(.title2, design: .rounded, weight: .heavy))
            .foregroundStyle(Palette.ink)
        if isNetworkFailure {
            Text("Check Wi-Fi, cellular data, and Lucky 777’s network access, then try again.")
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .foregroundStyle(Palette.muted)
        }
        Button("Try Again", action: retry)
            .buttonStyle(PrimaryStyle())
            .accessibilityIdentifier("startup-retry")
        if isNetworkFailure {
            Button("Open Settings", action: openSettings)
                .buttonStyle(PrimaryStyle(secondary: true))
        }
    }
}
