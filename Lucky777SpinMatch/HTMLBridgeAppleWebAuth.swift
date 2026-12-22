import AuthenticationServices
import UIKit
import WebKit

@MainActor
final class HTMLBridgeAppleWebAuth: NSObject, HTMLBridgeAdapter, WKScriptMessageHandlerWithReply,
    ASWebAuthenticationPresentationContextProviding {
    private static let handlerName = "jsBridgeAppleWebAuth"
    private static let registeredCallbackSchemes: Set<String> = {
        let urlTypes = Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] ?? []
        return Set(urlTypes.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
            .map { $0.lowercased() })
    }()

    private let callbackScheme: String

    private weak var bridge: HTMLBridge?
    private weak var controller: WKUserContentController?
    private var pending: Request?

    private struct Request {
        let id: UUID
        let session: ASWebAuthenticationSession
        let window: UIWindow
        let reply: CheckedContinuation<String?, Never>
    }

    init?(returnURI: URL) {
        guard let parts = URLComponents(url: returnURI, resolvingAgainstBaseURL: false),
              let scheme = parts.scheme?.lowercased(),
              scheme.range(of: #"^[a-z][a-z0-9+.-]*$"#, options: .regularExpression) != nil,
              Self.registeredCallbackSchemes.contains(scheme),
              !["http", "https"].contains(scheme), parts.host == "auth", parts.percentEncodedPath == "/apple",
              parts.user == nil, parts.password == nil, parts.port == nil,
              parts.query == nil, parts.fragment == nil else { return nil }
        callbackScheme = scheme
        super.init()
    }

    let documentStartScript = """
        const authHandler = window.webkit?.messageHandlers?.\(HTMLBridgeAppleWebAuth.handlerName);
        if (authHandler) {
            window.jsbridge.appleWebAuth = async function(url) {
                if (typeof url !== 'string') return null;
                try { return await authHandler.postMessage(url); } catch { return null; }
            };
        }
        """

    func install(in controller: WKUserContentController, bridge: HTMLBridge) {
        self.bridge = bridge
        self.controller = controller
        controller.addScriptMessageHandler(self, contentWorld: .page, name: Self.handlerName)
    }

    func uninstall() {
        controller?.removeScriptMessageHandler(forName: Self.handlerName, contentWorld: .page)
        controller = nil
        bridge = nil
        invalidateDocument()
    }

    func invalidateDocument() {
        guard let request = pending else { return }
        finish(with: nil)
        request.session.cancel()
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        pending?.window ?? ASPresentationAnchor()
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) async -> (Any?, String?) {
        guard controller === self.controller, message.name == Self.handlerName,
              let bridge, bridge.isTrustedFrame(message.frameInfo),
              let webView = message.webView, bridge.isTrustedURL(webView.url),
              let window = webView.window, let rawURL = message.body as? String,
              let url = Self.authorizationURL(rawURL), pending == nil else { return (NSNull(), nil) }

        let result = await authenticate(at: url, in: window)
        return (result as Any? ?? NSNull(), nil)
    }

    private func authenticate(at url: URL, in window: UIWindow) async -> String? {
        await withCheckedContinuation { reply in
            let id = UUID()
            let completion: ASWebAuthenticationSession.CompletionHandler = { [weak self] callback, error in
                Task { @MainActor in
                    guard let self, self.pending?.id == id else { return }
                    if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin {
                        self.finish(with: "cancelled")
                    } else {
                        self.finish(with: error == nil ? callback.flatMap(self.callbackQuery) : nil)
                    }
                }
            }
            let session: ASWebAuthenticationSession
            if #available(iOS 17.4, *) {
                session = ASWebAuthenticationSession(url: url, callback: .customScheme(callbackScheme),
                                                     completionHandler: completion)
            } else {
                session = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme,
                                                     completionHandler: completion)
            }
            pending = Request(id: id, session: session, window: window, reply: reply)
            session.presentationContextProvider = self
            if !session.start() { finish(with: nil) }
        }
    }

    private func finish(with result: String?) {
        guard let request = pending else { return }
        pending = nil
        request.reply.resume(returning: result)
    }

    private static func authorizationURL(_ rawURL: String) -> URL? {
        guard let parts = URLComponents(string: rawURL), parts.scheme == "https",
              parts.host == "appleid.apple.com", parts.percentEncodedPath == "/auth/authorize",
              parts.user == nil, parts.password == nil, parts.port == nil, parts.fragment == nil else { return nil }
        return parts.url
    }

    private func callbackQuery(_ url: URL) -> String? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == callbackScheme, parts.host == "auth", parts.percentEncodedPath == "/apple",
              parts.user == nil, parts.password == nil, parts.port == nil, parts.fragment == nil,
              let items = parts.queryItems else { return nil }

        let state = items.filter { $0.name == "state" }
        let result = items.filter { $0.name == "ticket" || $0.name == "error" }
        guard state.count == 1, state[0].value?.isEmpty == false,
              result.count == 1, result[0].value?.isEmpty == false else { return nil }
        return parts.percentEncodedQuery
    }
}
