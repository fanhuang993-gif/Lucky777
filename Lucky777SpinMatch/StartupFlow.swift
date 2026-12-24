import Foundation
import Network
import SwiftUI

private struct StartupConfiguration: Decodable {
    let appID: String?
    let administrator: Administrator
    let links: Links
    let adjust: Adjust?
    let version: String?
    let schemaVersion: Int?
    let appleReturnURI: String?

    private enum CodingKeys: String, CodingKey {
        case administrator, links, adjust, version, schemaVersion
        case appID = "appId"
        case appleReturnURI = "ios_return_uri"
    }

    struct Adjust: Decodable {
        let appToken: String?
    }

    struct Administrator: Decodable {
        let name: String?
        let manager: String
        let email: String?

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            name = try values.decodeIfPresent(String.self, forKey: .name)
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

        private enum CodingKeys: String, CodingKey { case name, manager, email }
    }

    struct Links: Decodable {
        let content: Content
        let gallery: String?
        let networkCheck: String?
        let privacyPolicy: String?
        let termsOfUse: String?

        struct Content: Decodable {
            let debug: Page?
            let release: Page?

            init(from decoder: Decoder) throws {
                let values = try decoder.container(keyedBy: CodingKeys.self)
                debug = try? values.decode(Page.self, forKey: .debug)
                release = try? values.decode(Page.self, forKey: .release)
            }

            private enum CodingKeys: String, CodingKey { case debug, release }
        }

        struct Page: Decodable {
            let destination: Destination?
            let entryURL: String?

            enum Destination: String, Decodable {
                case native, web
            }
        }
    }

    struct Response: Decodable {
        let message: String?
        let configuration: StartupConfiguration

        private enum CodingKeys: String, CodingKey { case code, msg, data }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            if values.contains(.code), try values.decode(Int.self, forKey: .code) != 1 {
                throw StartupFailure.configuration
            }
            message = try values.decodeIfPresent(String.self, forKey: .msg)
            guard values.contains(.data) else {
                configuration = try StartupConfiguration(from: decoder)
                return
            }

            let payload = try values.superDecoder(forKey: .data)
            let payloadKeys = try payload.container(keyedBy: CodingKeys.self)
            if payloadKeys.contains(.data) {
                // Older responses placed the configuration under data.data.
                configuration = try payloadKeys.decode(StartupConfiguration.self, forKey: .data)
            } else {
                configuration = try StartupConfiguration(from: payload)
            }
        }
    }
}

private enum StartupFailure: Error {
    case configuration
}

private struct StartupPage {
    private static let maxConfigurationBytes = 65_536

    let portal: WebPortalConfiguration
    let startsInNativeGame: Bool
    let opensFullScreen: Bool
    let adjustAppToken: String?

    static func load() async throws -> (page: Self, data: Data) {
        let endpoint = URL(string: "https://api.hdvideoplay.top/api/vest/config/?key=lucky777")!
        let sessionConfiguration = URLSessionConfiguration.ephemeral
        sessionConfiguration.timeoutIntervalForRequest = 18
        sessionConfiguration.timeoutIntervalForResource = 18
        sessionConfiguration.requestCachePolicy = .reloadIgnoringLocalCacheData
        sessionConfiguration.urlCache = nil
        let session = URLSession(configuration: sessionConfiguration)
        defer { session.finishTasksAndInvalidate() }

        for attempt in 0...2 {
            do {
                let (data, response) = try await session.data(from: endpoint)
                guard let response = response as? HTTPURLResponse, response.url == endpoint else {
                    throw StartupFailure.configuration
                }
                if [502, 503, 504].contains(response.statusCode) { throw URLError(.badServerResponse) }
                guard (200..<300).contains(response.statusCode) else { throw StartupFailure.configuration }
                return (try decode(data, appID: Bundle.main.bundleIdentifier), data)
            } catch let error as URLError where attempt < 2 && retryable(error.code) {
                try await Task.sleep(for: .seconds(2))
            }
        }
        throw StartupFailure.configuration
    }

    private static func retryable(_ code: URLError.Code) -> Bool {
        switch code {
        case .timedOut, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed,
             .badServerResponse: true
        default: false
        }
    }

    static func cached(at url: URL) -> Self? {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= maxConfigurationBytes,
              let data = try? Data(contentsOf: url) else { return nil }
        return try? decode(data, appID: Bundle.main.bundleIdentifier)
    }

    static func cache(_ data: Data, at url: URL) {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        } catch {
            // The live response remains usable if saving the offline copy fails.
        }
    }

    static func decode(_ data: Data, appID: String?) throws -> Self {
        guard data.count <= maxConfigurationBytes,
              let result = try? JSONDecoder().decode(StartupConfiguration.Response.self, from: data),
              let appID, result.configuration.appID == appID else {
            throw StartupFailure.configuration
        }
        let settings = result.configuration
        let release = settings.links.content.release
        let releaseEntry = WebPortalEntry(remoteURL: release?.entryURL)
        let page: StartupConfiguration.Links.Page?
        let fallbackEntry: WebPortalEntry?
        #if DEBUG
        let debug = settings.links.content.debug
        if debug?.destination == .native || WebPortalEntry(remoteURL: debug?.entryURL) != nil {
            page = debug
            fallbackEntry = release?.destination == .native ? nil : releaseEntry
        } else {
            page = release
            fallbackEntry = nil
        }
        #else
        page = release
        fallbackEntry = nil
        #endif

        let entry = WebPortalEntry(remoteURL: page?.entryURL)
        let startsInNativeGame = page?.destination == .native
        guard startsInNativeGame || entry != nil else { throw StartupFailure.configuration }
        let portal = WebPortalConfiguration(
            entry: entry,
            fallbackEntry: !startsInNativeGame && fallbackEntry?.url != entry?.url ? fallbackEntry : nil,
            privacyPolicy: WebPortalEntry(remoteURL: settings.links.privacyPolicy),
            termsOfUse: WebPortalEntry(remoteURL: settings.links.termsOfUse),
            contact: contactURL(settings.administrator.email),
            appleReturnURI: settings.appleReturnURI.flatMap { URL(string: $0) }
        )
        return Self(portal: portal, startsInNativeGame: startsInNativeGame,
                    opensFullScreen: settings.administrator.manager.first == "6",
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
    @State private var phase = Phase.searching
    @State private var pageLoadingProgress: Double?
    @State private var portalConfiguration: WebPortalConfiguration?
    @State private var networkMonitor: NWPathMonitor?
    @State private var networkAvailable: Bool?
    @State private var connectionDeadline: ContinuousClock.Instant?
    @State private var configurationAttempt: UUID?

    let skipStartup: Bool

    private var startupProgress: Double? {
        guard !skipStartup else { return nil }
        switch phase {
        case .searching, .loadingConfiguration: return 0.08
        case .page: return pageLoadingProgress
        case .connectionFailed, .configurationFailed, .home: return nil
        }
    }

    private var usesDarkWindow: Bool {
        guard startupProgress == nil, case .page(_, _, let fullScreen) = phase else { return false }
        return fullScreen
    }

    private var needsStartupNetwork: Bool {
        guard !skipStartup else { return false }
        switch phase {
        case .searching, .loadingConfiguration, .connectionFailed, .configurationFailed: return true
        case .page, .home: return false
        }
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                ArcadeView(portalConfiguration: portalConfiguration)
                    .allowsHitTesting(canUseArcade)
                    .accessibilityHidden(!canUseArcade)

                Group {
                    switch phase {
                    case .page(let entry, let fallbackEntry, let fullScreen):
                        if fullScreen {
                            WebPortalView(entry: entry, fallbackEntry: fallbackEntry,
                                          appleReturnURI: portalConfiguration?.appleReturnURI,
                                          presentation: .fullScreen(topInset: geometry.safeAreaInsets.top),
                                          onClose: enterApp, onEntryLoaded: rememberEntry,
                                          startupProgress: $pageLoadingProgress)
                                .ignoresSafeArea(.container, edges: [.top, .bottom])
                        } else {
                            WebPortalView(entry: entry, fallbackEntry: fallbackEntry,
                                          appleReturnURI: portalConfiguration?.appleReturnURI,
                                          presentation: .welcome,
                                          onClose: enterApp, onStartGame: completeWelcome,
                                          onEntryLoaded: rememberEntry,
                                          startupProgress: $pageLoadingProgress)
                            .transition(.identity)
                        }
                    case .connectionFailed:
                        StartupFailureView(isNetworkFailure: true, retry: retry, openSettings: openSettings)
                    case .configurationFailed:
                        StartupFailureView(isNetworkFailure: false, retry: retry, openSettings: openSettings)
                    case .searching, .loadingConfiguration, .home:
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
        .task(id: needsStartupNetwork) {
            if skipStartup {
                enterApp()
                return
            }
            guard needsStartupNetwork else { return }
            beginConnectionSearch()
            await monitorNetwork()
        }
        .task(id: connectionDeadline) { [connectionDeadline] in
            guard let connectionDeadline else { return }
            try? await Task.sleep(until: connectionDeadline, clock: .continuous)
            guard !Task.isCancelled, self.connectionDeadline == connectionDeadline,
                  case .searching = phase else { return }
            self.connectionDeadline = nil
            configurationAttempt = nil
            if !useCachedConfiguration() { phase = .connectionFailed }
        }
        .task(id: configurationAttempt) { [configurationAttempt] in
            guard let configurationAttempt else { return }
            await loadConfiguration(attempt: configurationAttempt)
        }
        .onChange(of: scenePhase) { _, value in
            guard value == .active, networkAvailable != nil, let networkMonitor else { return }
            updateNetworkAvailability(networkMonitor.currentPath.status == .satisfied)
        }
    }

    private var canUseArcade: Bool {
        guard startupProgress == nil else { return false }
        if skipStartup { return true }
        if case .home = phase { return true }
        return false
    }

    private func monitorNetwork() async {
        #if DEBUG && targetEnvironment(simulator)
        if let scenario = StartupUITestScenario.current {
            if scenario == .offline {
                updateNetworkAvailability(false)
                return
            }
            if scenario == .recovery {
                updateNetworkAvailability(false)
                try? await Task.sleep(for: .seconds(66))
                guard !Task.isCancelled else { return }
            }
            updateNetworkAvailability(true)
            return
        }
        #endif
        let monitor = NWPathMonitor()
        let updates = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        networkMonitor = monitor
        monitor.pathUpdateHandler = { _ in updates.continuation.yield(()) }
        monitor.start(queue: DispatchQueue(label: "Lucky777.StartupNetwork"))
        defer {
            monitor.cancel()
            updates.continuation.finish()
            networkMonitor = nil
        }
        for await _ in updates.stream {
            guard !Task.isCancelled else { return }
            updateNetworkAvailability(monitor.currentPath.status == .satisfied)
        }
    }

    private func updateNetworkAvailability(_ available: Bool) {
        let firstUpdate = networkAvailable == nil
        networkAvailable = available
        switch phase {
        case .searching, .connectionFailed:
            if available {
                startConfigurationRequest()
            } else if firstUpdate {
                configurationAttempt = UUID()
            }
        case .loadingConfiguration where !available:
            if !useCachedConfiguration() { beginConnectionSearch() }
        default:
            break
        }
    }

    private func beginConnectionSearch() {
        configurationAttempt = nil
        phase = .searching
        connectionDeadline = ContinuousClock.now + .seconds(60)
    }

    private func startConfigurationRequest() {
        connectionDeadline = nil
        phase = .loadingConfiguration
        configurationAttempt = UUID()
    }

    private func loadConfiguration(attempt: UUID) async {
        do {
            let (page, data) = try await fetchConfiguration()
            guard !Task.isCancelled, configurationAttempt == attempt else { return }
            if let url = configurationCacheURL { StartupPage.cache(data, at: url) }
            show(page)
        } catch {
            guard !Task.isCancelled, configurationAttempt == attempt else { return }
            configurationAttempt = nil
            if useCachedConfiguration() { return }
            let code = (error as? URLError)?.code
            if code == .notConnectedToInternet || code == .dataNotAllowed
                || networkMonitor?.currentPath.status == .unsatisfied || networkAvailable == false {
                if case .loadingConfiguration = phase { beginConnectionSearch() }
                return
            }
            connectionDeadline = nil
            phase = .configurationFailed
        }
    }

    private var configurationCacheURL: URL? {
        #if DEBUG && targetEnvironment(simulator)
        if let scenario = StartupUITestScenario.current { return scenario.cacheURL }
        #endif
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("startup-configuration.json")
    }

    private func useCachedConfiguration() -> Bool {
        guard let url = configurationCacheURL, let page = StartupPage.cached(at: url) else { return false }
        show(page)
        return true
    }

    private func fetchConfiguration() async throws -> (StartupPage, Data) {
        #if DEBUG && targetEnvironment(simulator)
        if let scenario = StartupUITestScenario.current {
            return try await scenario.loadConfiguration(networkAvailable: networkAvailable == true)
        }
        #endif
        return try await StartupPage.load()
    }

    private func show(_ page: StartupPage) {
        connectionDeadline = nil
        configurationAttempt = nil
        if page.portal.entry?.permitsNativeBridge == true {
            HTMLBridgeAdjustSnapshot.configure(remoteAppToken: page.adjustAppToken)
        }
        portalConfiguration = page.portal
        if let entry = page.portal.entry, !page.startsInNativeGame,
           page.opensFullScreen || !hasCompletedWelcome {
            pageLoadingProgress = WebPortalView.initialStartupProgress
            phase = .page(entry, fallback: page.portal.fallbackEntry, fullScreen: page.opensFullScreen)
        } else {
            enterApp()
        }
    }

    private func rememberEntry(_ entry: WebPortalEntry) {
        if portalConfiguration?.fallbackEntry?.url == entry.url {
            portalConfiguration?.entry = entry
            portalConfiguration?.fallbackEntry = nil
        }
    }

    private func retry() {
        beginConnectionSearch()
        if let networkMonitor {
            updateNetworkAvailability(networkMonitor.currentPath.status == .satisfied)
        } else if let networkAvailable {
            updateNetworkAvailability(networkAvailable)
        }
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }

    private func enterApp() {
        phase = .home
    }

    private func completeWelcome() {
        hasCompletedWelcome = true
        enterApp()
    }

    private enum Phase {
        case searching, loadingConfiguration, connectionFailed, configurationFailed
        case page(WebPortalEntry, fallback: WebPortalEntry?, fullScreen: Bool)
        case home
    }
}

#if DEBUG && targetEnvironment(simulator)
private enum StartupUITestScenario: String {
    case recovery, configurationFailure, offline, native, releaseFallback

    static var current: Self? {
        ProcessInfo.processInfo.environment["LUCKY777_UI_TEST_STARTUP"].flatMap(Self.init(rawValue:))
    }

    var cacheURL: URL? {
        guard let value = ProcessInfo.processInfo.environment["LUCKY777_UI_TEST_CACHE"],
              let id = UUID(uuidString: value) else { return nil }
        return FileManager.default.temporaryDirectory.appendingPathComponent("startup-\(id.uuidString).json")
    }

    func loadConfiguration(networkAvailable: Bool) async throws -> (StartupPage, Data) {
        guard networkAvailable else { throw URLError(.notConnectedToInternet) }
        if self == .recovery { try await Task.sleep(for: .seconds(8)) }
        let bundleID = Bundle.main.bundleIdentifier
        let response = switch self {
        case .configurationFailure, .offline:
            """
            {"code": 0}
            """
        case .native:
            """
            {"data":{"appId":"\(bundleID ?? "")","administrator":{"manager":"6"},
            "links":{"content":{"debug":{"destination":"native"}}}}}
            """
        case .releaseFallback:
            """
            {"code":1,"data":{"appId":"\(bundleID ?? "")","administrator":{"manager":"6"},
            "links":{"content":{"debug":{"entryURL":"http://invalid.example"},"release":{"destination":"native"}}}}}
            """
        case .recovery:
            """
            {"data":{"appId":"\(bundleID ?? "")","administrator":{"manager":"6"},
            "links":{"content":{"debug":{"entryURL":"https://api.pplayer.cc/Lucky777web/bracelet-gallery.html"}}}}}
            """
        }
        let data = Data(response.utf8)
        return (try StartupPage.decode(data, appID: bundleID), data)
    }
}
#endif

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

private struct StartupFailureView: View {
    let isNetworkFailure: Bool
    let retry: () -> Void
    let openSettings: () -> Void

    var body: some View {
        ZStack {
            StartupArtworkView()
                .ignoresSafeArea()
                .accessibilityHidden(true)
            Color.black.opacity(0.4).ignoresSafeArea()
            VStack(spacing: 16) {
                failureContent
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
        Text(isNetworkFailure ? "Connection Failed" : "Configuration Load Failed")
            .font(.system(.title2, design: .rounded, weight: .heavy))
            .foregroundStyle(Palette.ink)
        if isNetworkFailure {
            Text("Check Wi-Fi, cellular data, and Lucky 777’s network access, then try again.")
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .foregroundStyle(Palette.muted)
        }
        Button("Retry", action: retry)
            .buttonStyle(PrimaryStyle())
            .accessibilityIdentifier("startup-retry")
        if isNetworkFailure {
            Button("Open Settings", action: openSettings)
                .buttonStyle(PrimaryStyle(secondary: true))
        }
    }
}
