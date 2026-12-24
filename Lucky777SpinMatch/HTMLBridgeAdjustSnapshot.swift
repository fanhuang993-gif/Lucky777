import AdjustSdk
import AppTrackingTransparency
import Foundation

/// Keep one instance at app scope. Read its fields synchronously on the main actor.
@MainActor
final class HTMLBridgeAdjustSnapshot: NSObject, AdjustDelegate {
    enum BuildEnvironment: String {
        case test, production

        var sdkEnvironment: String {
            self == .test ? ADJEnvironmentSandbox : ADJEnvironmentProduction
        }
    }

    static let didChange = Notification.Name("Lucky777.adjustSnapshotDidChange")
    private(set) static var current: HTMLBridgeAdjustSnapshot?

    static func configure(remoteAppToken: String?) {
        guard current == nil, let remoteAppToken else { return }
        #if DEBUG
        let environment = BuildEnvironment.test
        #else
        let environment = BuildEnvironment.production
        #endif
        let snapshot = HTMLBridgeAdjustSnapshot(appToken: remoteAppToken, environment: environment)
        current = snapshot
        snapshot?.updateAuthorization()
    }

    private let config: ADJConfig
    private let appToken: String
    private let cacheKey: String
    private var cache: [String: Any] = [:]
    private lazy var persistentID: String = {
        let defaults = UserDefaults.standard
        let key = "reportSdk.adjust.installID"
        if let value = defaults.string(forKey: key), let id = UUID(uuidString: value) { return id.uuidString }
        let id = WebPortalConfiguration.deviceID
        defaults.set(id, forKey: key)
        return id
    }()
    private var started = false
    private var trackingAuthorized = false

    private init?(appToken: String, environment: BuildEnvironment) {
        let token = appToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard token.utf16.count == 12, !token.contains(where: { $0.isWhitespace }),
              let config = ADJConfig(appToken: token, environment: environment.sdkEnvironment),
              config.isValid() else { return nil }
        self.config = config
        self.appToken = token
        cacheKey = "reportSdk.adjust.\(environment.sdkEnvironment).\(token)"
        super.init()
        if let data = UserDefaults.standard.data(forKey: cacheKey),
           let saved = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            cache = saved
        }
    }

    private func startSDKIfNeeded() {
        guard !started else { return }
        started = true
        config.delegate = self
        config.logLevel = .error
        // Older builds disabled Adjust when ATT was denied. Adjust persists that
        // state, so restore SDK tracking before initialization.
        Adjust.enable()
        Adjust.initSdk(config)
        readSDKValues()
    }

    func updateAuthorization() {
        // Adjust attribution and ADID do not depend on ATT permission. Start the SDK
        // immediately so the H5 bridge can receive attribution data on first launch.
        startSDKIfNeeded()

        let authorized = ATTrackingManager.trackingAuthorizationStatus == .authorized
        guard authorized != trackingAuthorized else {
            readSDKValues()
            return
        }
        trackingAuthorized = authorized
        readSDKValues()
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    private func readSDKValues() {
        Adjust.adid { [weak self] value in
            guard let value, !value.isEmpty else { return }
            Task { @MainActor in self?.update(["ad_adid": value]) }
        }
        Adjust.attribution { [weak self] value in self?.adjustAttributionChanged(value) }
    }

    func fields() -> [String: Any] {
        var fields = cache
        fields["ad_app_token"] = appToken
        fields["pkg_name"] = Bundle.main.bundleIdentifier
        fields["device_id"] = WebPortalConfiguration.deviceID
        fields["ios_id"] = persistentID
        fields["jsonResponse"] = fields["jsonResponse"] ?? NSNull()
        return fields
    }

    nonisolated func adjustAttributionChanged(_ attribution: ADJAttribution?) {
        guard let attribution else { return }
        let response = attribution.jsonResponse as Any? ?? NSNull()
        var values: [String: Any] = ["jsonResponse": response]
        if var fields = attribution.dictionary() {
            fields["json_response"] = response
            if let encoded = try? JSONSerialization.data(withJSONObject: fields) {
                let installReferer = String(decoding: encoded, as: UTF8.self)
                // H5 currently expects the legacy `referer` spelling.
                values["ad_install_referer"] = installReferer
                // Keep the standard spelling for compatibility with newer pages.
                values["ad_install_referrer"] = installReferer
            }
        }
        // Serialize on the SDK's callback thread before passing Foundation data to the main actor.
        guard let payload = try? JSONSerialization.data(withJSONObject: values) else { return }
        Task { @MainActor in
            if let decoded = (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any] { update(decoded) }
        }
    }

    nonisolated func adjustSessionTrackingSucceeded(_ response: ADJSessionSuccess?) {
        guard let adid = response?.adid, !adid.isEmpty else { return }
        Task { @MainActor in update(["ad_adid": adid]) }
    }

    nonisolated func adjustDeferredDeeplinkReceived(_ deeplink: URL?) -> Bool {
        if let url = deeplink?.absoluteString {
            Task { @MainActor in update(["ad_deeplink_referer": url]) }
        }
        return false
    }

    private func update(_ values: [String: Any]) {
        cache.merge(values) { _, latest in latest }
        if let data = try? JSONSerialization.data(withJSONObject: cache) {
            UserDefaults.standard.set(data, forKey: cacheKey)
        }
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }
}
