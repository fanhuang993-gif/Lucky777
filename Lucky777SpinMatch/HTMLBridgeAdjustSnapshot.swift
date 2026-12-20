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
    static let current: HTMLBridgeAdjustSnapshot? = {
        guard let configuration = WebPortalConfiguration.current else { return nil }
        return HTMLBridgeAdjustSnapshot(
            appToken: configuration.adjustAppToken, environment: configuration.adjustEnvironment
        )
    }()

    private let config: ADJConfig
    private let appToken: String
    private let cacheKey: String
    private var cache: [String: Any] = [:]
    private lazy var persistentID: UUID = {
        let defaults = UserDefaults.standard
        let key = "reportSdk.adjust.installID"
        if let value = defaults.string(forKey: key), let id = UUID(uuidString: value) { return id }
        let id = UUID()
        defaults.set(id.uuidString, forKey: key)
        return id
    }()
    private var started = false
    private var enabled = false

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

    func startSDK() {
        guard !started else { return }
        started = true
        enabled = ATTrackingManager.trackingAuthorizationStatus == .authorized
        // Set the prelaunch state so a previously enabled SDK respects current consent.
        setSDKEnabled(enabled)
        config.delegate = self
        config.logLevel = .error
        Adjust.initSdk(config)
        if enabled {
            readSDKValues()
        }
    }

    func updateAuthorization() {
        guard started else {
            startSDK()
            return
        }
        let authorized = ATTrackingManager.trackingAuthorizationStatus == .authorized
        guard authorized != enabled else { return }
        enabled = authorized
        setSDKEnabled(authorized)
        if authorized {
            readSDKValues()
        }
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    private func setSDKEnabled(_ enabled: Bool) {
        if enabled {
            Adjust.enable()
        } else {
            Adjust.disable()
        }
    }

    private func readSDKValues() {
        Adjust.adid { [weak self] value in
            guard let value, !value.isEmpty else { return }
            Task { @MainActor in self?.update(["ad_adid": value]) }
        }
        Adjust.attribution { [weak self] value in self?.adjustAttributionChanged(value) }
    }

    func fields() -> [String: Any] {
        let authorized = ATTrackingManager.trackingAuthorizationStatus == .authorized
        var fields = authorized ? cache : [:]
        fields["ad_app_token"] = appToken
        fields["pkg_name"] = Bundle.main.bundleIdentifier
        if authorized {
            fields["ios_id"] = persistentID.uuidString
        }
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
                values["ad_install_referer"] = String(decoding: encoded, as: UTF8.self)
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
        guard enabled, ATTrackingManager.trackingAuthorizationStatus == .authorized else { return }
        cache.merge(values) { _, latest in latest }
        if let data = try? JSONSerialization.data(withJSONObject: cache) {
            UserDefaults.standard.set(data, forKey: cacheKey)
        }
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }
}
