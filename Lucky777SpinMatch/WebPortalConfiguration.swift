import Foundation

struct WebPortalConfiguration {
    let entryURLs: [URL]
    let adjustAppToken: String
    let adjustEnvironment: HTMLBridgeAdjustSnapshot.BuildEnvironment
    private let trustedOrigins: Set<Origin>

    static let current: Self? = {
        #if DEBUG
        let environment = "Debug"
        let adjustEnvironment = HTMLBridgeAdjustSnapshot.BuildEnvironment.test
        #else
        let environment = "Release"
        let adjustEnvironment = HTMLBridgeAdjustSnapshot.BuildEnvironment.production
        #endif

        guard let file = Bundle.main.url(forResource: "WebPortalConfiguration", withExtension: "plist"),
              let data = try? Data(contentsOf: file),
              let environments = try? PropertyListDecoder().decode([String: Environment].self, from: data),
              let settings = environments[environment] else { return nil }

        return Self(
            entryURL: settings.entryURL,
            fallbackURL: settings.fallbackURL,
            allowedOrigins: settings.allowedOrigins,
            adjustAppToken: settings.adjustAppToken,
            adjustEnvironment: adjustEnvironment
        )
    }()

    func permitsBridge(at url: URL) -> Bool {
        guard let origin = Origin(url.absoluteString) else { return false }
        return trustedOrigins.contains(origin)
    }

    func startupURLs(remoteEntry: String?) -> [URL] {
        guard let remoteEntry, let url = Self.trustedURL(remoteEntry, in: trustedOrigins),
              let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              query.filter({ $0.name == "mApp" }).map(\.value) == ["5"],
              adjustEnvironment != .test || query.filter({ $0.name == "debug" }).map(\.value) == ["1"],
              adjustEnvironment != .production || !query.contains(where: { $0.name == "debug" })
        else { return entryURLs }
        return [url] + entryURLs.filter { $0 != url }
    }

    private init?(entryURL: String, fallbackURL: String, allowedOrigins: [String],
                  adjustAppToken: String, adjustEnvironment: HTMLBridgeAdjustSnapshot.BuildEnvironment) {
        let trusted = Set(allowedOrigins.compactMap { Origin($0, authorityOnly: true) })
        guard let primary = Self.trustedURL(entryURL, in: trusted) else { return nil }
        trustedOrigins = trusted
        if let fallback = Self.trustedURL(fallbackURL, in: trusted), fallback != primary {
            entryURLs = [primary, fallback]
        } else {
            entryURLs = [primary]
        }
        self.adjustAppToken = adjustAppToken
        self.adjustEnvironment = adjustEnvironment
    }

    private static func trustedURL(_ value: String, in trusted: Set<Origin>) -> URL? {
        guard let origin = Origin(value), trusted.contains(origin) else { return nil }
        return URL(string: value)
    }

    private struct Environment: Decodable {
        let entryURL: String
        let fallbackURL: String
        let allowedOrigins: [String]
        let adjustAppToken: String
    }

    private struct Origin: Hashable {
        let host: String
        let port: Int

        init?(_ value: String, authorityOnly: Bool = false) {
            guard !value.contains("\\"),
                  value.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil,
                  let parts = URLComponents(string: value),
                  parts.scheme?.lowercased() == "https",
                  parts.user == nil, parts.password == nil,
                  let host = parts.url?.host, !host.isEmpty,
                  (1...65535).contains(parts.port ?? 443) else { return nil }

            if authorityOnly {
                guard parts.path.isEmpty || parts.path == "/",
                      parts.query == nil, parts.fragment == nil else { return nil }
            }

            self.host = host.lowercased()
            port = parts.port ?? 443
        }
    }
}
