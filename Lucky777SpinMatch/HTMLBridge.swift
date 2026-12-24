import AdSupport
import AppTrackingTransparency
import Foundation
import CoreFoundation
import ImageIO
import Photos
import UIKit
import UniformTypeIdentifiers
import UserNotifications
import WebKit

@MainActor
protocol HTMLBridgeAdapter: AnyObject {
    var documentStartScript: String { get }
    func install(in controller: WKUserContentController, bridge: HTMLBridge)
    func uninstall()
}

@MainActor
protocol HTMLBridgeLocationAdapter: HTMLBridgeAdapter {
    var permissionRequestPending: Bool { get }
    var sitePermission: WKPermissionDecision { get }
}

/// Install one instance per WKWebView, before starting navigation.
@MainActor
final class HTMLBridge: NSObject, WKScriptMessageHandler, WKScriptMessageHandlerWithReply, WKUIDelegate {
    private static let handlerName = "jsBridge"
    private static let notificationHandler = "jsBridgeNotification"
    private static let notificationCommand = "request_notification_permission"
    private static let maxImageBytes = 16 * 1024 * 1024
    private static let preflightCommand = "bridge_preflight"
    private static let maxPreflightLength = 65_536
    private(set) static var photoPermissionRequests = 0

    private enum Action {
        case hideSplash, refreshSDK, exit
        case requestNotification(String)
        case openBrowser(URL)
        case saveImage(Data, String)
        case saveImageCandidates(data: String?, url: URL?, fileName: String?)
        case updateLanguage(String)
        case updateToken(String, Int)
    }

    private enum NativeEvent: String {
        case close

        func accepts(_ value: Any?) -> Bool {
            value == nil || (value as? [String: Any])?.isEmpty == true
        }
    }

    private let host: String
    private let port: Int
    private let origin: String
    private let sdkSnapshot: () -> [String: Any]
    private let hideSplashView: () -> Void
    private let exitApp: () -> Void
    private let openAppBrowser: (URL) -> Void
    private let saveImage: (Data, String) -> Void
    private let saveImageFailed: () -> Void
    private var adapters: [any HTMLBridgeAdapter] = []
    private var locationAdapter: (any HTMLBridgeLocationAdapter)?
    private let updateLanguage: ((String) -> Void)?
    private let updateToken: ((String, Int) -> Void)?
    private weak var controller: WKUserContentController?
    private var documentScript: WKUserScript?
    private(set) var trackingRequest: Task<Void, Never>?
    private var notificationRequest: Task<String, Never>?
    var readNotificationStatus: () async -> UNAuthorizationStatus = {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }
    var authorizeNotifications: () async throws -> Bool = {
        try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
    }

    init?(
        trustedPageURL: URL,
        sdkSnapshot: @escaping () -> [String: Any],
        hideSplashView: @escaping () -> Void,
        exitApp: @escaping () -> Void,
        openAppBrowser: @escaping (URL) -> Void,
        saveImage: @escaping (Data, String) -> Void,
        saveImageFailed: @escaping () -> Void = {},
        updateLanguage: ((String) -> Void)? = nil,
        updateToken: ((String, Int) -> Void)? = nil
    ) {
        guard trustedPageURL.scheme?.lowercased() == "https",
              let hostname = trustedPageURL.host, !hostname.isEmpty,
              trustedPageURL.user == nil, trustedPageURL.password == nil else { return nil }
        let host = Self.normalizedHost(hostname)
        let port = trustedPageURL.port ?? 443
        guard (1...65535).contains(port) else { return nil }
        self.host = host
        self.port = port
        let urlHost = host.contains(":") ? "[\(host)]" : host
        self.origin = port == 443 ? "https://\(urlHost)" : "https://\(urlHost):\(port)"
        self.sdkSnapshot = sdkSnapshot
        self.hideSplashView = hideSplashView
        self.exitApp = exitApp
        self.openAppBrowser = openAppBrowser
        self.saveImage = saveImage
        self.saveImageFailed = saveImageFailed
        self.updateLanguage = updateLanguage
        self.updateToken = updateToken
    }

    func attachLocationAdapter(_ adapter: any HTMLBridgeLocationAdapter) {
        guard locationAdapter == nil else { return }
        locationAdapter = adapter
        attachAdapter(adapter)
    }

    /// Registration affects the next trusted document. Keep one handler per adapter type.
    func attachAdapter(_ adapter: any HTMLBridgeAdapter) {
        guard !adapters.contains(where: { type(of: $0) == type(of: adapter) }) else { return }
        adapters.append(adapter)
        if let controller {
            adapter.install(in: controller, bridge: self)
            updateDocumentScript(with: snapshotJSON() ?? #"{"cmd":"getReportSdkData"}"#)
        }
    }

    func install(in configuration: WKWebViewConfiguration) {
        let controller = configuration.userContentController
        guard self.controller !== controller else { return }
        uninstall()
        self.controller = controller
        controller.add(self, name: Self.handlerName)
        controller.addScriptMessageHandler(self, contentWorld: .page, name: Self.notificationHandler)
        for adapter in adapters { adapter.install(in: controller, bridge: self) }
        updateDocumentScript(with: snapshotJSON() ?? #"{"cmd":"getReportSdkData"}"#)
    }

    func uninstall() {
        controller?.removeScriptMessageHandler(forName: Self.handlerName)
        controller?.removeScriptMessageHandler(forName: Self.notificationHandler, contentWorld: .page)
        notificationRequest?.cancel()
        notificationRequest = nil
        for adapter in adapters { adapter.uninstall() }
        replaceDocumentScript(with: nil)
        controller = nil
    }

    /// Updates the current trusted main frame and the snapshot for subsequent documents.
    func refreshSDKData(in webView: WKWebView) {
        guard let controller, webView.configuration.userContentController === controller,
              let snapshot = snapshotJSON() else { return }
        updateDocumentScript(with: snapshot)
        guard isTrustedURL(webView.url) else { return }

        webView.callAsyncJavaScript(
            """
            if (window === window.top && location.protocol === 'https:' && location.origin === trustedOrigin) {
                window.__getReportSdkDataCache = JSON.parse(snapshot);
            }
            """,
            arguments: ["trustedOrigin": origin, "snapshot": snapshot],
            in: nil,
            in: .page,
            completionHandler: nil
        )
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        let frame = message.frameInfo
        guard controller === self.controller, message.name == Self.handlerName,
              isTrustedFrame(frame), let webView = message.webView,
              let pageURL = webView.url, isTrustedURL(pageURL),
              let command = Self.envelope(from: message.body),
              let name = command["cmd"] as? String else { return }

        let params = command["params"]
        if name == Self.preflightCommand {
            if let reply = preflightReply(body: message.body, params: params, pageURL: pageURL) {
                deliverPreflight(reply, in: webView, frame: frame)
            }
            return
        }

        guard let action = action(name, params, pageURL: pageURL) else {
            if name == "saveImageBase64" { saveImageFailed() }
            return
        }
        switch action {
        case let .requestNotification(id):
            // The legacy WebKit entry uses the same document-owned reply as the public H5 entry.
            webView.callAsyncJavaScript("""
                if (window === window.top && location.origin === origin) {
                    window.ReactNativeWebView?.postMessage(JSON.stringify({cmd, params: {requestId}}));
                }
                """, arguments: ["origin": origin, "cmd": name, "requestId": id],
                in: frame, in: .page, completionHandler: nil)
        case .hideSplash:
            hideSplashView()
        case let .openBrowser(url):
            openAppBrowser(url)
        case .refreshSDK:
            refreshSDKData(in: webView)
        case let .saveImage(data, fileName):
            saveValidatedImage(data, fileName: fileName)
        case let .saveImageCandidates(data, url, fileName):
            saveImageCandidates(data: data, url: url, fileName: fileName)
        case .exit:
            exitApp()
        case let .updateLanguage(language):
            updateLanguage?(language)
        case let .updateToken(token, expiresIn):
            updateToken?(token, expiresIn)
            refreshSDKData(in: webView)
        }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) async -> (Any?, String?) {
        guard controller === self.controller, message.name == Self.notificationHandler,
              isTrustedFrame(message.frameInfo), let url = message.webView?.url, isTrustedURL(url),
              let command = Self.envelope(from: message.body) else { return (nil, nil) }
        if command["cmd"] as? String == Self.preflightCommand {
            return (preflightReply(body: message.body, params: command["params"], pageURL: url), nil)
        }
        guard command["cmd"] as? String == Self.notificationCommand,
              case let .requestNotification(id) = action(Self.notificationCommand, command["params"], pageURL: url)
        else { return (nil, nil) }
        let status = await notificationPermission()
        guard controller === self.controller else { return (nil, nil) }
        return (["cmd": "notification_permission_result", "requestId": id, "status": status], nil)
    }

    private func preflightReply(body: Any, params: Any?, pageURL: URL) -> [String: Any]? {
        guard let raw = body as? String, raw.utf16.count <= Self.maxPreflightLength,
              let request = Self.preflightRequest(params) else { return nil }
        let results: [[String: Any]] = request.checks.map { check in
            let valid: Bool? = switch check.direction {
            case "message":
                messageValidator(check.command, pageURL: pageURL).map { $0(check.params) }
            default:
                NativeEvent(rawValue: check.command).map { $0.accepts(check.params) }
            }
            return [
                "direction": check.direction,
                "cmd": check.command,
                "implemented": valid != nil,
                "inputValid": valid.map { $0 as Any } ?? NSNull()
            ]
        }
        return ["cmd": "bridge_preflight_result", "requestId": request.id, "results": results]
    }

    private func notificationPermission() async -> String {
        if let notificationRequest { return await notificationRequest.value }
        let task = Task { @MainActor in
            defer { if !Task.isCancelled { notificationRequest = nil } }
            var status = await readNotificationStatus()
            if status == .notDetermined {
                if let trackingRequest { await trackingRequest.value }
                guard !Task.isCancelled else { return "error" }
                do {
                    _ = try await authorizeNotifications()
                    status = await readNotificationStatus()
                } catch { return "error" }
            }
            guard !Task.isCancelled else { return "error" }
            PushNotificationDelegate.registerIfAllowed(status)
            switch status {
            case .authorized: return "granted"
            case .denied: return "denied"
            case .notDetermined: return "not_determined"
            case .provisional: return "provisional"
            case .ephemeral: return "ephemeral"
            @unknown default: return "error"
            }
        }
        notificationRequest = task
        return await task.value
    }

    @available(iOS 27.0, *)
    func webView(
        _ webView: WKWebView,
        requestGeolocationPermissionFor origin: WKSecurityOrigin,
        initiatedBy frame: WKFrameInfo
    ) async -> WKPermissionDecision {
        guard let locationAdapter, let controller, webView.configuration.userContentController === controller,
              isTrustedFrame(frame), isTrustedOrigin(origin) else { return .deny }
        return locationAdapter.sitePermission
    }

    /// Call on the host's active transition after refreshing its latest SDK snapshot.
    func requestTrackingAuthorizationIfNeeded(in webView: WKWebView, completion: @escaping () -> Void = {}) {
        guard let controller, webView.configuration.userContentController === controller,
              trackingRequest == nil, notificationRequest == nil,
              locationAdapter?.permissionRequestPending != true, Self.photoPermissionRequests == 0,
              UIApplication.shared.applicationState == .active, isTrustedURL(webView.url),
              ATTrackingManager.trackingAuthorizationStatus == .notDetermined,
              sdkSnapshot()["adjust"] is [String: Any],
              Bundle.main.object(forInfoDictionaryKey: "NSUserTrackingUsageDescription") != nil else { return }

        trackingRequest = Task { [weak self, weak webView] in
            _ = await ATTrackingManager.requestTrackingAuthorization()
            guard let self else { return }
            trackingRequest = nil
            if let webView { refreshSDKData(in: webView) }
            completion()
        }
    }

    /// Returns false when the current page has no close handler, allowing the host to close directly.
    func requestClose(in webView: WKWebView, completion: @escaping (Bool) -> Void) {
        guard let controller, webView.configuration.userContentController === controller,
              isTrustedURL(webView.url) else {
            completion(false)
            return
        }
        let event = NativeEvent.close
        guard event.accepts(nil),
              let payload = Self.jsonString(["cmd": event.rawValue], options: []) else {
            completion(false)
            return
        }
        webView.callAsyncJavaScript(
            """
            if (window !== window.top || location.origin !== origin ||
                typeof window.onReactNativeMessage !== 'function') return false;
            window.onReactNativeMessage(payload);
            return true;
            """,
            arguments: ["origin": origin, "payload": payload],
            in: nil,
            in: .page
        ) { result in
            completion((try? result.get()) as? Bool == true)
        }
    }

    private func deliverPreflight(_ response: [String: Any], in webView: WKWebView, frame: WKFrameInfo) {
        guard let payload = Self.jsonString(response, options: []) else { return }
        webView.callAsyncJavaScript(
            """
            if (window === window.top && location.origin === origin) {
                window.ReactNativeWebView?.dispatchEvent(new MessageEvent('message', { data: payload }));
            }
            """,
            arguments: ["origin": origin, "payload": payload],
            in: frame,
            in: .page,
            completionHandler: nil
        )
    }

    func isTrustedURL(_ url: URL?) -> Bool {
        guard let url, let hostname = url.host, url.user == nil, url.password == nil else { return false }
        return url.scheme?.lowercased() == "https" && Self.normalizedHost(hostname) == host && (url.port ?? 443) == port
    }

    private func isTrustedOrigin(_ securityOrigin: WKSecurityOrigin) -> Bool {
        securityOrigin.protocol == "https" && Self.normalizedHost(securityOrigin.host) == host
            && (securityOrigin.port == 0 ? 443 : securityOrigin.port) == port
    }

    func isTrustedFrame(_ frame: WKFrameInfo) -> Bool {
        frame.isMainFrame && isTrustedOrigin(frame.securityOrigin) && isTrustedURL(frame.request.url)
    }

    private static func normalizedHost(_ host: String) -> String {
        host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
    }

    private func snapshotJSON() -> String? {
        var snapshot = sdkSnapshot()
        snapshot["cmd"] = "getReportSdkData"
        if var adjust = snapshot["adjust"] as? [String: Any] {
            let status = ATTrackingManager.trackingAuthorizationStatus
            adjust["ios_adjust_att_status"] = Int(status.rawValue)
            adjust["ad_idfv"] = nil
            adjust["ad_idfa"] = nil
            if status == .authorized {
                adjust["ad_idfv"] = UIDevice.current.identifierForVendor?.uuidString
                let identifier = ASIdentifierManager.shared().advertisingIdentifier.uuidString
                if identifier != "00000000-0000-0000-0000-000000000000" {
                    adjust["ad_idfa"] = identifier
                }
            }
            snapshot["adjust"] = adjust
        }
        return Self.jsonString(snapshot, options: [.sortedKeys])
    }

    private func updateDocumentScript(with snapshot: String) {
        guard let originLiteral = Self.jsonString(origin, options: [.fragmentsAllowed]),
              let snapshotLiteral = Self.jsonString(snapshot, options: [.fragmentsAllowed]) else { return }

        let script = """
        (() => {
            if (window !== window.top || location.protocol !== 'https:' || location.origin !== \(originLiteral)) return;

            const handler = window.webkit?.messageHandlers?.jsBridge;
            if (!handler) return;
            const send = handler.postMessage.bind(handler);
            const post = (cmd, params) => { send(JSON.stringify({ cmd, params })); };

            window.__getReportSdkDataCache = JSON.parse(\(snapshotLiteral));
            const bridge = new EventTarget();
            bridge.postMessage = (message) => {
                if (typeof message !== 'string') return;
                let cmd;
                try { cmd = JSON.parse(message)?.cmd; } catch {}
                if (cmd !== '\(Self.notificationCommand)' && cmd !== '\(Self.preflightCommand)') {
                    send(message);
                    return;
                }
                window.webkit.messageHandlers.\(Self.notificationHandler).postMessage(message).then(reply => {
                    if (reply) bridge.dispatchEvent(new MessageEvent('message', {data: JSON.stringify(reply)}));
                }).catch(() => {});
            };
            window.ReactNativeWebView = bridge;

            \(Self.imageDownloadScript)

            window.jsbridge = {
                hideSplashView() { post('hideSplashView'); },
                openAppBrowser(url) {
                    if (typeof url === 'string') post('openAppBrowser', { url });
                },
                getReportSdkData() {
                    return JSON.stringify(window.__getReportSdkDataCache);
                },
                saveImageBase64(dataUrl, fileName) {
                    if (typeof dataUrl === 'string' && typeof fileName === 'string') {
                        post('saveImageBase64', { dataUrl, fileName });
                    }
                },
                exitApp() { post('exitApp'); }
            };
            \(adapters.map(\.documentStartScript).joined(separator: "\n"))
            // The webpage uses the legacy capability key. The app also exposes its own key.
            const capabilityKey = ['Lucky', 'FizzCapabilities'].join('');
            const capabilities = Object.assign(window[capabilityKey] || window.Lucky777Capabilities || {}, {
                platform: 'ios_majia_app',
                webViewGeolocation: typeof bridge.getGeoRegion === 'function'
            });
            window[capabilityKey] = capabilities;
            window.Lucky777Capabilities = capabilities;
            window.RegionCapabilities = Object.assign(window.RegionCapabilities || {}, capabilities);
            window.WordParlourCapabilities = Object.assign(window.WordParlourCapabilities || {}, {
                ...capabilities,
                platform: 'ios'
            });
        })();
        """
        guard documentScript?.source != script else { return }
        replaceDocumentScript(with: WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    }

    private static let imageDownloadScript = """
        const images = new Map();
        const pendingDownloads = new WeakMap();
        const createObjectURL = URL.createObjectURL;
        const revokeObjectURL = URL.revokeObjectURL;
        URL.createObjectURL = function (blob) {
            const url = createObjectURL.call(this, blob);
            if (blob instanceof Blob && blob.type.startsWith('image/')) images.set(url, blob);
            return url;
        };
        URL.revokeObjectURL = function (url) {
            images.delete(url);
            return revokeObjectURL.call(this, url);
        };

        function saveImageDownload(anchor) {
            const url = anchor.href;
            const blob = images.get(url);
            const filename = anchor.getAttribute('download');
            if (!blob || !filename) return false;
            if (pendingDownloads.get(anchor) === url) return true;
            pendingDownloads.set(anchor, url);
            const reader = new FileReader();
            reader.onload = () => post('saveImage', { data: reader.result, filename, mimeType: blob.type });
            reader.onloadend = () => {
                if (pendingDownloads.get(anchor) === url) pendingDownloads.delete(anchor);
            };
            reader.readAsDataURL(blob);
            return true;
        }

        document.addEventListener('click', event => {
            const anchor = event.target instanceof Element && event.target.closest('a[download]');
            if (anchor && !event.defaultPrevented && saveImageDownload(anchor)) event.preventDefault();
        }, true);
        const click = HTMLAnchorElement.prototype.click;
        HTMLAnchorElement.prototype.click = function () {
            if (!saveImageDownload(this)) return click.call(this);
        };
        const dispatchEvent = HTMLAnchorElement.prototype.dispatchEvent;
        HTMLAnchorElement.prototype.dispatchEvent = function (event) {
            if (!this.isConnected && event.type === 'click' && saveImageDownload(this)) return false;
            return dispatchEvent.call(this, event);
        };
        """

    private func replaceDocumentScript(with replacement: WKUserScript?) {
        defer { documentScript = replacement }
        guard let controller else { return }

        var scripts = controller.userScripts
        if let documentScript, let index = scripts.firstIndex(where: { $0 === documentScript }) {
            // WebKit only removes user scripts as a group; keep the host's script order.
            scripts.remove(at: index)
            if let replacement { scripts.insert(replacement, at: index) }
            controller.removeAllUserScripts()
            for script in scripts { controller.addUserScript(script) }
        } else if let replacement {
            controller.addUserScript(replacement)
        }
    }

    private static func jsonString(_ value: Any, options: JSONSerialization.WritingOptions) -> String? {
        guard options.contains(.fragmentsAllowed) || JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value, options: options) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func envelope(from body: Any) -> [String: Any]? {
        guard let string = body as? String else { return body as? [String: Any] }
        guard string.utf16.count <= 24 * 1024 * 1024 else { return nil }
        let message = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if message == "hideSplashView" || message == "getReportSdkData" {
            return ["cmd": message]
        }
        return (try? JSONSerialization.jsonObject(with: Data(message.utf8))) as? [String: Any]
    }

    private func actionParser(_ command: String, pageURL: URL) -> (([String: Any]) -> Action?)? {
        switch command {
        case Self.notificationCommand:
            return {
                guard let id = $0["requestId"] as? String, (1...128).contains(id.utf16.count) else { return nil }
                return .requestNotification(id)
            }
        case "hideSplashView":
            return { _ in .hideSplash }
        case "getReportSdkData":
            return { _ in .refreshSDK }
        case "exitApp", "close_h5":
            return { _ in .exit }
        case "openAppBrowser", "open_link":
            return {
                guard let value = $0["url"] as? String, let url = Self.browserURL(value) else { return nil }
                return .openBrowser(url)
            }
        case "saveImageBase64":
            return {
                guard let dataURL = $0["dataUrl"] as? String, let fileName = $0["fileName"] as? String,
                      let data = Self.imageData(from: dataURL, requiresDataURL: true),
                      let image = Self.image(from: data, fileName: fileName) else { return nil }
                return .saveImage(image.data, image.fileName)
            }
        case "saveImage", "save_image", "saveImageToAlbum", "save_image_to_album":
            return { Self.imageAction($0, pageURL: pageURL) }
        case "update_lang" where updateLanguage != nil:
            return {
                guard let value = $0["lang"] as? String else { return nil }
                return .updateLanguage(value)
            }
        case "update_token" where updateToken != nil:
            return {
                guard let token = $0["token"] as? String else { return nil }
                guard let value = $0["expire_time"] else { return .updateToken(token, 0) }
                guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                      let seconds = Int(exactly: number.doubleValue) else { return nil }
                return .updateToken(token, seconds)
            }
        default:
            return nil
        }
    }

    private func action(_ command: String, _ value: Any?, pageURL: URL) -> Action? {
        guard let params = (value ?? [:]) as? [String: Any] else { return nil }
        return actionParser(command, pageURL: pageURL)?(params)
    }

    private func messageValidator(_ command: String, pageURL: URL) -> ((Any?) -> Bool)? {
        if command == Self.preflightCommand {
            return { Self.preflightRequest($0) != nil }
        }
        guard let parse = actionParser(command, pageURL: pageURL) else { return nil }
        return {
            guard let params = ($0 ?? [:]) as? [String: Any], let action = parse(params) else { return false }
            if case let .saveImageCandidates(data, nil, fileName) = action {
                guard let data, let decoded = Self.imageData(from: data) else { return false }
                return Self.image(from: decoded, fileName: fileName ?? "image") != nil
            }
            return true
        }
    }

    private struct PreflightCheck {
        let direction: String
        let command: String
        let params: Any?
    }

    private static func preflightRequest(_ value: Any?) -> (id: String, checks: [PreflightCheck])? {
        guard let params = value as? [String: Any],
              let id = params["requestId"] as? String, (1...128).contains(id.utf16.count),
              let entries = params["checks"] as? [[String: Any]], (1...32).contains(entries.count) else { return nil }

        var checks: [PreflightCheck] = []
        for entry in entries {
            guard let direction = entry["direction"] as? String,
                  direction == "message" || direction == "native_event",
                  let command = entry["cmd"] as? String, (1...128).contains(command.utf16.count) else { return nil }
            checks.append(PreflightCheck(direction: direction, command: command, params: entry["params"]))
        }
        return (id, checks)
    }

    private static func browserURL(_ value: String, relativeTo baseURL: URL? = nil) -> URL? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil,
              !trimmed.isEmpty, !trimmed.contains("\\"),
              let absoluteURL = URL(string: trimmed, relativeTo: baseURL)?.absoluteURL,
              let parts = URLComponents(url: absoluteURL, resolvingAgainstBaseURL: true),
              let scheme = parts.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil else { return nil }
        return parts.url
    }

    private static func imageAction(_ params: [String: Any], pageURL: URL) -> Action? {
        let dataKeys = ["data", "dataUrl", "base64", "image", "imageData", "image_data"]
        let urlKeys = ["url", "src", "imageUrl", "image_url"]
        let fileKeys = ["filename", "fileName", "name"]
        guard (dataKeys + urlKeys + fileKeys + ["mimeType"]).allSatisfy({
            params[$0] == nil || params[$0] is String
        }) else { return nil }

        func firstValue(_ keys: [String]) -> String? {
            keys.lazy.compactMap { params[$0] as? String }
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
        }

        let data = firstValue(dataKeys)
        let url = firstValue(urlKeys).flatMap { browserURL($0, relativeTo: pageURL) }
        guard data != nil || url != nil else { return nil }
        return .saveImageCandidates(data: data, url: url, fileName: firstValue(fileKeys))
    }

    private static func imageData(from encoded: String, requiresDataURL: Bool = false) -> Data? {
        let payload: Substring
        if let comma = encoded.firstIndex(of: ",") {
            let header = encoded[..<comma]
            guard header.hasPrefix("data:image/"), header.hasSuffix(";base64"),
                  header.utf8.count > "data:image/;base64".utf8.count else { return nil }
            payload = encoded[encoded.index(after: comma)...]
        } else {
            guard !requiresDataURL else { return nil }
            payload = encoded[...]
        }
        guard !payload.isEmpty, payload.utf8.count <= ((maxImageBytes + 2) / 3) * 4,
              let data = Data(base64Encoded: String(payload)), data.count <= maxImageBytes else { return nil }
        return data
    }

    private static func image(from data: Data, fileName: String) -> (data: Data, fileName: String)? {
        guard data.count <= maxImageBytes,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source), let imageType = UTType(type as String),
              imageType.conforms(to: .image),
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
              CGImageSourceCreateImageAtIndex(source, 0, nil) != nil else { return nil }

        let illegal = CharacterSet(charactersIn: "/\\?%*|\"<>:").union(.controlCharacters)
        let name = fileName.components(separatedBy: illegal).joined(separator: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let stem = (name as NSString).deletingPathExtension
        let base = stem.isEmpty || stem == "." || stem == ".." ? "image" : String(stem.prefix(70))
        let originalFilename = imageType.preferredFilenameExtension.map { "\(base).\($0)" } ?? base
        return (data, originalFilename)
    }

    private func saveValidatedImage(_ data: Data, fileName: String) {
        if let trackingRequest {
            Task { [weak self] in
                await trackingRequest.value
                self?.saveValidatedImage(data, fileName: fileName)
            }
        } else {
            saveImage(data, fileName)
        }
    }

    private func saveImageCandidates(data: String?, url: URL?, fileName: String?) {
        if let data, let decoded = Self.imageData(from: data),
           let image = Self.image(from: decoded, fileName: fileName ?? "image.png") {
            saveValidatedImage(image.data, fileName: image.fileName)
        } else if let url {
            let pathName = url.lastPathComponent
            downloadImage(at: url, fileName: fileName ?? (pathName.isEmpty ? "image.png" : pathName))
        } else {
            saveImageFailed()
        }
    }

    private func downloadImage(at url: URL, fileName: String) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 30
        let session = URLSession(configuration: configuration)
        Task { [weak self] in
            defer { session.finishTasksAndInvalidate() }
            guard let self else { return }
            do {
                let (file, response) = try await session.download(from: url)
                defer { try? FileManager.default.removeItem(at: file) }
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                      let finalURL = response.url, Self.browserURL(finalURL.absoluteString) != nil,
                      let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                      size <= Self.maxImageBytes, let data = try? Data(contentsOf: file),
                      let image = Self.image(from: data, fileName: fileName) else {
                    saveImageFailed()
                    return
                }
                saveValidatedImage(image.data, fileName: image.fileName)
            } catch {
                saveImageFailed()
            }
        }
    }

    static func openInSystemBrowser(_ url: URL) {
        UIApplication.shared.open(url)
    }

    enum PhotoSaveResult: Sendable {
        case saved
        case permissionDenied
        case failed
    }

    static func saveToPhotos(
        _ data: Data,
        filename: String,
        completion: @escaping @MainActor @Sendable (PhotoSaveResult) -> Void
    ) {
        Task { completion(await saveToPhotos([(data: data, filename: filename)])) }
    }

    static func saveToPhotos(_ images: [(data: Data, filename: String)]) async -> PhotoSaveResult {
        let requestsPermission = PHPhotoLibrary.authorizationStatus(for: .addOnly) == .notDetermined
        if requestsPermission { photoPermissionRequests += 1 }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        if requestsPermission { photoPermissionRequests -= 1 }
        guard status == .authorized || status == .limited else { return .permissionDenied }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                for image in images {
                    let asset = PHAssetCreationRequest.forAsset()
                    let options = PHAssetResourceCreationOptions()
                    options.originalFilename = image.filename
                    asset.addResource(with: .photo, data: image.data, options: options)
                }
            }
            return .saved
        } catch {
            return .failed
        }
    }
}
