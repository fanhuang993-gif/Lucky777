import Foundation

struct WebPortalEntry {
    let url: URL

    init?(remoteURL: String?) {
        guard let value = remoteURL, !value.contains("\\"),
              value.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil,
              let parts = URLComponents(string: value), parts.scheme?.lowercased() == "https",
              parts.user == nil, parts.password == nil, (1...65535).contains(parts.port ?? 443),
              let url = parts.url, let host = url.host, !host.isEmpty else { return nil }
        self.url = url
    }

    var permitsNativeBridge: Bool {
        // The remote configuration has already validated this as a HTTPS origin.
        // The bridge is bound to this exact host and port by HTMLBridge, so a
        // backend domain change takes effect on the next app launch.
        return true
    }

    func contains(_ candidate: URL?) -> Bool {
        guard let candidate, let host = candidate.host, candidate.user == nil, candidate.password == nil else {
            return false
        }
        return candidate.scheme?.lowercased() == "https" && host.lowercased() == url.host?.lowercased()
            && (candidate.port ?? 443) == (url.port ?? 443)
    }
}

struct WebPortalConfiguration {
    var entry: WebPortalEntry?
    var fallbackEntry: WebPortalEntry?
    let privacyPolicy: WebPortalEntry?
    let termsOfUse: WebPortalEntry?
    let contact: URL?
    let appleReturnURI: URL?

    func entry(for document: LegalDocument) -> WebPortalEntry? {
        switch document {
        case .privacy: privacyPolicy
        case .terms: termsOfUse
        }
    }

    static let isFirstAppOpen: Bool = {
        let defaults = UserDefaults.standard
        let key = "reportSdk.hasOpenedApp"
        let hasOpened = defaults.bool(forKey: key)
            || defaults.bool(forKey: "spinshine.hasCompletedWelcome")
            || defaults.bool(forKey: "spinshine.hasSeenHowToPlay")
            || defaults.data(forKey: "spinshine.settings") != nil
            || defaults.data(forKey: "spinshine.designs") != nil
            || defaults.string(forKey: "reportSdk.adjust.installID") != nil
        defaults.set(true, forKey: key)
        return !hasOpened
    }()

    static let deviceID: String = {
        let defaults = UserDefaults.standard
        let key = "reportSdk.appPackageInstallID"
        if let saved = defaults.string(forKey: key), let uuid = UUID(uuidString: saved) {
            return uuid.uuidString
        }
        let uuid = UUID().uuidString
        defaults.set(uuid, forKey: key)
        return uuid
    }()
}
