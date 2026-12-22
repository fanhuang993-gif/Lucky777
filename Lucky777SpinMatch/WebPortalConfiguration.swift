import CryptoKit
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
        guard let host = url.host?.lowercased() else { return false }
        let origin = "https://\(host):\(url.port ?? 443)"
        // Authorize the documented origin for this build without bundling a page address.
        #if DEBUG
        let approved = "a93d2f1b7823af90c347c758967882eb6f13bd50fa9f581a46d59a94dd750ef1"
        #else
        let approved = "945e4fdb6dace5340233ac4f607193202c32ea80df986d3613e06cb641f3cdcf"
        #endif
        return SHA256.hash(data: Data(origin.utf8)).map { String(format: "%02x", $0) }.joined() == approved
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
    let entry: WebPortalEntry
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
