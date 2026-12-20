import Foundation
import SwiftUI

private struct StartupConfiguration: Decodable {
    let administrator: Administrator
    let links: Links

    struct Administrator: Decodable {
        let manager: String

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            if let value = try? values.decode(String.self, forKey: .manager) {
                manager = value
            } else {
                manager = String(try values.decode(Int64.self, forKey: .manager))
            }
            guard !manager.isEmpty, manager.utf8.allSatisfy({ (48...57).contains($0) }) else {
                throw StartupFailure.configuration
            }
        }

        private enum CodingKeys: String, CodingKey { case manager }
    }

    struct Links: Decodable {
        let content: [String: Page]

        struct Page: Decodable {
            let entryURL: String?
        }
    }

    struct Response: Decodable {
        let code: Int
        let data: Payload

        struct Payload: Decodable {
            let data: StartupConfiguration
        }
    }
}

private enum StartupFailure: Error {
    case network
    case configuration
}

private struct StartupPage {
    let urls: [URL]
    let opensFullScreen: Bool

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

        guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode),
              let result = try? JSONDecoder().decode(StartupConfiguration.Response.self, from: data),
              result.code == 1,
              let configuration = WebPortalConfiguration.current else {
            throw StartupFailure.configuration
        }

        let settings = result.data.data
        let urls = configuration.startupURLs(remoteEntry: settings.links.content[environment]?.entryURL)
        return Self(urls: urls, opensFullScreen: settings.administrator.manager.first == "6")
    }
}

struct StartupFlowView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @AppStorage("spinshine.hasCompletedWelcome") private var hasCompletedWelcome = false
    @State private var phase = Phase.waiting
    @State private var launchArtworkFinished = false
    @State private var waitingForSettings = false
    @State private var hasBeenActive = false
    @State private var returnedDuringRequest = false
    @State private var retriedOnActivation = false

    let skipStartup: Bool

    private var showsLaunchArtwork: Bool { !skipStartup && !launchArtworkFinished }

    private var usesDarkWindow: Bool {
        guard !showsLaunchArtwork, case .page(let page) = phase else { return false }
        return page.opensFullScreen
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                ArcadeView()
                    .allowsHitTesting(canUseArcade)
                    .accessibilityHidden(!canUseArcade)

                Group {
                    switch phase {
                    case .page(let page):
                        if page.opensFullScreen {
                            WebPortalView(entryURLs: page.urls,
                                          presentation: .fullScreen(topInset: geometry.safeAreaInsets.top),
                                          onClose: enterApp)
                                .ignoresSafeArea(.container, edges: [.top, .bottom])
                        } else {
                            WebPortalView(entryURLs: page.urls, presentation: .welcome,
                                          onClose: enterApp, onStartGame: completeWelcome)
                            .transition(.identity)
                        }
                    case .failed(let failure):
                        StartupFailureView(failure: failure, retry: retry, openSettings: openSettings,
                                           enterApp: enterApp)
                    case .waiting, .loading, .home:
                        EmptyView()
                    }
                }
                .allowsHitTesting(!showsLaunchArtwork)
                .accessibilityHidden(showsLaunchArtwork)

                if showsLaunchArtwork {
                    StartupArtworkView()
                        .ignoresSafeArea()
                        .transition(.identity)
                        .task {
                            do {
                                try await Task.sleep(for: .seconds(1))
                                launchArtworkFinished = true
                            } catch {
                                // A cancelled presentation can restart the countdown when it reappears.
                            }
                        }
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
                case .loading:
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
        guard !showsLaunchArtwork else { return false }
        if skipStartup { return true }
        if case .home = phase { return true }
        return false
    }

    private func loadConfiguration() async {
        switch phase {
        case .waiting, .failed: break
        default: return
        }

        phase = .loading
        returnedDuringRequest = false
        do {
            let page = try await StartupPage.load()
            if hasCompletedWelcome && !page.opensFullScreen {
                enterApp()
            } else {
                phase = .page(page)
            }
        } catch {
            guard !Task.isCancelled else {
                phase = .waiting
                return
            }
            let failure = error as? StartupFailure ?? .configuration
            phase = .failed(failure)
            if case .network = failure, returnedDuringRequest, !retriedOnActivation {
                retriedOnActivation = true
                retry()
            }
        }
    }

    private func retry() {
        Task { await loadConfiguration() }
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
        case waiting, loading, page(StartupPage), failed(StartupFailure), home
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
    let failure: StartupFailure
    let retry: () -> Void
    let openSettings: () -> Void
    let enterApp: () -> Void

    private var isNetworkFailure: Bool {
        if case .network = failure { return true }
        return false
    }

    var body: some View {
        ZStack {
            ArcadeBackground()
            VStack(spacing: 16) {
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
                Button("Enter App", action: enterApp)
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .foregroundStyle(Palette.rose)
                    .padding(.vertical, 8)
            }
            .padding(22)
            .frame(maxWidth: 340)
            .modifier(Panel(radius: 24))
            .padding(24)
        }
    }
}
