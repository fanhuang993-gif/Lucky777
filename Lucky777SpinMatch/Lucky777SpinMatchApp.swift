import OSLog
import SwiftUI
import UserNotifications

@main
struct Lucky777SpinMatchApp: App {
    @UIApplicationDelegateAdaptor(PushNotificationDelegate.self) private var pushDelegate
    @AppStorage("webPortal.language", store: .standard) private var portalLanguage = ""
    @StateObject private var store = GameStore(
        defaults: Self.defaults,
        customizationDirectoryName: Self.testSuite ?? "CustomizationRequests"
    )

    init() {
        _ = WebPortalConfiguration.isFirstAppOpen
    }

    private static var testSuite: String? {
        #if DEBUG
        if let suite = ProcessInfo.processInfo.environment["LUCKY777_UI_TEST_SUITE"],
           suite.hasPrefix("com.lucky777.uitest."), !suite.contains("/") {
            return suite
        }
        #endif
        return nil
    }

    private static var defaults: UserDefaults {
        testSuite.flatMap { UserDefaults(suiteName: $0) } ?? .standard
    }

    var body: some Scene {
        WindowGroup {
            StartupFlowView(skipStartup: Self.testSuite != nil)
                .environmentObject(store)
                .defaultAppStorage(store.defaults)
                .environment(\.locale, portalLanguage.isEmpty ? .autoupdatingCurrent : Locale(identifier: portalLanguage))
                .tint(Palette.rose)
                .task {
                    guard Self.testSuite == nil else { return }
                    let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
                    PushNotificationDelegate.registerIfAllowed(status)
                }
        }
    }
}

@MainActor
final class PushNotificationDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    private let logger = Logger(subsystem: "com.lucky777.shine", category: "Push")

    static func registerIfAllowed(_ status: UNAuthorizationStatus) {
        if [.authorized, .provisional, .ephemeral].contains(status) {
            UIApplication.shared.registerForRemoteNotifications()
        }
    }

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
        logger.info("Registered for remote notifications")
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        logger.error("Remote notification registration failed: \(error.localizedDescription, privacy: .public)")
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification)
        async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}

private enum ArcadeTab: String, CaseIterable, Identifiable {
    case home = "Home"
    case themes = "Themes"
    case mix = "Mix & Match"
    case designs = "My Designs"

    var id: Self { self }

    var asset: String {
        switch self {
        case .home: "tab_icon_home"
        case .themes: "tab_icon_themes"
        case .mix: "tab_icon_mix_and_match"
        case .designs: "tab_icon_my_designs"
        }
    }
}

private enum ArcadeRoute: Equatable {
    case game
    case result(Bracelet)
}

struct ArcadeView: View {
    var portalConfiguration: WebPortalConfiguration?
    @EnvironmentObject private var store: GameStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @AppStorage("spinshine.hasSeenHowToPlay") private var hasSeenHowToPlay = false
    @State private var tab: ArcadeTab = .home
    @State private var route: ArcadeRoute?
    @State private var settingsVisible = false
    @State private var legalDocument: LegalDocument?
    @State private var webPortalVisible = false
    @State private var secretEdition: Bracelet?
    @State private var showHowToPlay = false

    var body: some View {
        Group {
            if route == .game, let session = store.session, session.machine != .snake {
                ZStack {
                    ArcadeBackground()
                    spinPage(session)
                        .ignoresSafeArea(.container)
                }
            } else {
                GeometryReader { proxy in
                    let compact = proxy.size.height < 740
                    ZStack {
                        ArcadeBackground()
                        VStack(spacing: compact ? 1 : 4) {
                            header
                            ScrollView {
                                page(compact: compact)
                                    .frame(maxWidth: 490)
                                    .padding(.horizontal, 17)
                                    .padding(.top, 4)
                                    .padding(.bottom, 15)
                                    .frame(maxWidth: .infinity)
                            }
                            .id(scrollID)
                            .scrollIndicators(.hidden)
                            if route == nil { tabBar.frame(maxWidth: 490) }
                        }
                        .padding(.horizontal, 7)
                    }
                }
            }
        }
        .allowsHitTesting(secretEdition == nil)
        .accessibilityHidden(secretEdition != nil)
        .overlay {
            if let secretEdition {
                SecretEditionOverlay(bracelet: secretEdition) { self.secretEdition = nil }
            }
        }
        .sheet(isPresented: $settingsVisible) { settingsSheet }
        .sheet(isPresented: $showHowToPlay, onDismiss: { hasSeenHowToPlay = true }) {
            ArcadeSheet(title: "How to Play", done: { showHowToPlay = false }) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Tap Spin seven times. Each round adds three beads to your bracelet.")
                    Text("In 777 Spin, round three lets you swap the middle bead for one of three choices.")
                    Text("After round seven, try different cords and layouts. Tap Save Design to keep your bracelet in My Designs.")
                    Button("Ready to Spin") { showHowToPlay = false }
                        .buttonStyle(PrimaryStyle())
                }
                .padding(15)
                .modifier(Panel(radius: 17))
            }
            .presentationDetents([.medium, .large])
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            store.updateAudio(active: phase == .active)
            if phase == .active { HTMLBridgeAdjustSnapshot.current?.updateAuthorization() }
        }
        .onChange(of: store.settings.music) {
            store.updateAudio(active: scenePhase == .active)
        }
    }

    private var scrollID: String {
        switch route {
        case .game: "game"
        case .result(let design): design.id.uuidString
        case nil: tab.rawValue
        }
    }

    private var header: some View {
        HStack {
            if route == nil && tab == .home {
                RoundArtButton(asset: store.settings.sound ? "home_button_sound_on" : "home_button_sound_off",
                               label: store.settings.sound ? "Mute sound effects" : "Unmute sound effects") {
                    store.settings.sound.toggle()
                }
            } else {
                Button {
                    if route != nil { closeRoute() } else { tab = .home }
                } label: {
                    Image(systemName: "chevron.left").font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(.white.opacity(0.17), in: Circle())
                        .overlay { Circle().strokeBorder(Palette.gold, lineWidth: 1) }
                        .frame(width: 48, height: 48)
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("Back")
            }

            Spacer(minLength: 5)
            Text(route == nil && tab == .home ? "YOUR CHARM ARCADE" : "LUCKY 777")
                .font(.system(.caption, design: .rounded, weight: .heavy))
                .tracking(2)
                .foregroundStyle(Palette.cream)
                .multilineTextAlignment(.center)
                .shadow(color: Palette.ink.opacity(0.7), radius: 2, y: 1)
                .accessibilityHidden(true)
            Spacer(minLength: 5)
            RoundArtButton(asset: "home_button_settings", label: "Settings") { settingsVisible = true }
        }
        .padding(.horizontal, 7)
        .frame(maxWidth: 500)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func page(compact: Bool) -> some View {
        switch route {
        case .game:
            if let session = store.session {
                spinPage(session)
            }
        case .result(let design):
            BraceletResultView(bracelet: design, showSecretEdition: { secretEdition = $0 },
                               playAgain: { start($0) }) {
                closeRoute()
                tab = .home
            }
        case nil:
            switch tab {
            case .home:
                ArcadeHome(compact: compact, start: start) {
                    if !store.settings.selected.contains(.zodiac) {
                        store.toggleTheme(.zodiac)
                    }
                    tab = .themes
                }
            case .themes:
                ThemeView { tab = .home }
            case .mix:
                MixView { tab = .home }
            case .designs:
                DesignsView(open: { route = .result($0) }, play: { start(.fruit) })
            }
        }
    }

    private func spinPage(_ session: SpinSession) -> some View {
        SpinView(session: session, back: closeRoute, settings: { settingsVisible = true }, showResult: showResult)
        .id(session.id)
    }

    private var tabBar: some View {
        HStack(spacing: 2) {
            ForEach(ArcadeTab.allCases) { item in
                let isSelected = tab == item
                Button {
                    route = nil
                    tab = item
                } label: {
                    VStack(spacing: 1) {
                        Art(name: item.asset)
                            .frame(width: 37, height: 34)
                        Text(item.rawValue)
                            .font(.system(.caption2, design: .rounded,
                                          weight: isSelected ? .heavy : .semibold))
                            .lineLimit(2)
                            .minimumScaleFactor(0.7)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(Palette.ink)
                    }
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 14)
                                .fill(LinearGradient(colors: [.white, Color(rgb: 0xFFC2E2)],
                                                     startPoint: .top, endPoint: .bottom))
                                .strokeBorder(.white.opacity(0.90), lineWidth: 1.5)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("tab-\(item.asset)")
            }
        }
        .padding(5)
        .modifier(Panel(radius: 21, tint: Color(rgb: 0xFAD3E8)))
        .padding(.horizontal, 8)
        .padding(.bottom, 3)
    }

    private var settingsSheet: some View {
        ArcadeSheet(title: "Settings", done: { settingsVisible = false }) {
            VStack(spacing: 16) {
                settingsGroup("Audio & Feedback") {
                    settingsToggle("Sound effects", isOn: $store.settings.sound)
                    settingsDivider
                    settingsToggle("Background music", isOn: $store.settings.music)
                    settingsDivider
                    settingsToggle("Haptics", isOn: $store.settings.haptics)
                }

                settingsGroup("Privacy & Legal") {
                    legalRow(.privacy, icon: "hand.raised")
                    settingsDivider
                    legalRow(.terms, icon: "doc.text")
                }

                settingsGroup("About Lucky 777") {
                    Text("Lucky 777 is a free charm-bracelet game. Play a spin machine, collect beads, and save your favorite designs.")
                        .font(.subheadline)
                        .foregroundStyle(Palette.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 10)
                    if let contact = portalConfiguration?.contact {
                        settingsDivider
                        settingsRow("Contact Lucky 777", icon: "envelope") { openURL(contact) }
                    }
                }

                if portalConfiguration?.entry != nil {
                    settingsGroup("Online") {
                        settingsRow("Website", icon: "globe") { webPortalVisible = true }
                            .accessibilityIdentifier("settings-web-portal")
                    }
                }

                settingsGroup("How to Play") {
                    LabeledContent("Spin rounds", value: "7 rounds · 3 beads each")
                        .padding(.vertical, 9)
                    settingsDivider
                    LabeledContent("Gameplay", value: "Free collection")
                        .padding(.vertical, 9)
                    settingsDivider
                    Text("Choose your bead themes in Themes and adjust their mix in Mix & Match.")
                        .font(.subheadline)
                        .foregroundStyle(Palette.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 10)
                    settingsDivider
                    Text("In 777 Spin, round three offers a bead swap. Collect eight or more Lucky 7 beads in one bracelet to unlock a digital Secret Edition.")
                        .font(.subheadline)
                        .foregroundStyle(Palette.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 10)
                }
            }
        }
        .presentationDetents([.height(465), .large])
        .presentationContentInteraction(.scrolls)
        .sheet(item: $legalDocument) { document in
            LegalDocumentView(document: document, entry: portalConfiguration?.entry(for: document))
        }
        .sheet(isPresented: $webPortalVisible) {
            if let entry = portalConfiguration?.entry {
                WebPortalView(entry: entry, fallbackEntry: portalConfiguration?.fallbackEntry,
                              appleReturnURI: portalConfiguration?.appleReturnURI)
            }
        }
    }

    private func legalRow(_ document: LegalDocument, icon: String) -> some View {
        settingsRow(document.title, icon: icon) { legalDocument = document }
            .accessibilityIdentifier("settings-\(document.rawValue)")
    }

    private func settingsRow(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .foregroundStyle(Palette.rose)
                    .frame(width: 22)
                    .accessibilityHidden(true)
                Text(title)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Palette.muted)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }

    private func settingsGroup<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            SectionTitle(title: title)
                .padding(.leading, 4)
            VStack(spacing: 0, content: content)
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
                .modifier(Panel(radius: 17))
        }
        .font(.system(.subheadline, design: .rounded, weight: .semibold))
        .foregroundStyle(Palette.ink)
    }

    private func settingsToggle(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn)
            .tint(Palette.rose)
            .frame(minHeight: 45)
    }

    private var settingsDivider: some View {
        Rectangle()
            .fill(Palette.rose.opacity(0.14))
            .frame(height: 1)
            .accessibilityHidden(true)
    }

    private func start(_ machine: Machine) {
        store.start(machine)
        tab = .home
        route = .game
        showHowToPlay = !hasSeenHowToPlay
    }

    private func closeRoute() {
        route = nil
        store.session = nil
    }

    private func showResult(_ bracelet: Bracelet) {
        guard store.session?.id == bracelet.id else { return }
        route = .result(bracelet)
        store.session = nil
        if bracelet.isSecretEdition {
            secretEdition = bracelet
        }
    }
}
