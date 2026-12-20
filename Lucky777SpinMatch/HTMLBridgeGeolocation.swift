import CoreLocation
import UIKit
import WebKit

@MainActor
private final class HTMLBridgeGeolocation: NSObject, HTMLBridgeLocationAdapter, WKScriptMessageHandlerWithReply, CLLocationManagerDelegate {
    private static let locationHandlerName = "jsBridgeLocation"
    private weak var bridge: HTMLBridge?
    private weak var controller: WKUserContentController?
    private lazy var locationManager: CLLocationManager = {
        let manager = CLLocationManager()
        manager.delegate = self
        return manager
    }()
    private var locationReplies: [CheckedContinuation<String, Never>] = []
    private var locationTimeout: Task<Void, Never>?

    var permissionRequestPending: Bool { locationTimeout != nil }
    var sitePermission: WKPermissionDecision { appLocationStatus == "granted" ? .prompt : .deny }

    func install(in controller: WKUserContentController, bridge: HTMLBridge) {
        self.bridge = bridge
        self.controller = controller
        controller.addScriptMessageHandler(self, contentWorld: .page, name: Self.locationHandlerName)
    }

    func uninstall() {
        controller?.removeScriptMessageHandler(forName: Self.locationHandlerName, contentWorld: .page)
        completeLocationRequests(with: "unavailable")
        controller = nil
        bridge = nil
    }

    func userContentController(
        _ controller: WKUserContentController,
        didReceive message: WKScriptMessage
    ) async -> (Any?, String?) {
        guard controller === self.controller, message.name == Self.locationHandlerName,
              let bridge, bridge.isTrustedFrame(message.frameInfo), bridge.isTrustedURL(message.webView?.url),
              (message.body as? String) == "getGeoRegion" else {
            return (nil, "Location bridge unavailable")
        }
        return (await requestAppPermission(), nil)
    }

    private func requestAppPermission() async -> String {
        guard Bundle.main.object(forInfoDictionaryKey: "NSLocationWhenInUseUsageDescription") != nil else {
            return "unavailable"
        }

        let available = await Task.detached { CLLocationManager.locationServicesEnabled() }.value
        if let trackingRequest = bridge?.trackingRequest { await trackingRequest.value }
        guard available, controller != nil else { return "unavailable" }
        if let status = appLocationStatus { return status }

        return await withCheckedContinuation { continuation in
            if locationTimeout != nil {
                locationReplies.append(continuation)
                return
            }
            guard UIApplication.shared.applicationState == .active, HTMLBridge.photoPermissionRequests == 0 else {
                continuation.resume(returning: "unavailable")
                return
            }
            locationReplies.append(continuation)
            locationTimeout = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(20)) } catch { return }
                self?.completeLocationRequests(with: "unavailable")
            }
            locationManager.requestWhenInUseAuthorization()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            guard !locationReplies.isEmpty, let status = appLocationStatus else { return }
            completeLocationRequests(with: status)
        }
    }

    private var appLocationStatus: String? {
        switch locationManager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: "granted"
        case .denied, .restricted: "denied"
        case .notDetermined: nil
        @unknown default: "unavailable"
        }
    }

    private func completeLocationRequests(with result: String) {
        locationTimeout?.cancel()
        locationTimeout = nil
        let replies = locationReplies
        locationReplies.removeAll()
        for reply in replies { reply.resume(returning: result) }
    }

    let documentStartScript = """
        const locationHandler = window.webkit?.messageHandlers?.jsBridgeLocation;
        if (locationHandler && typeof navigator.geolocation?.getCurrentPosition === 'function') {
            bridge.getGeoRegion = () => new Promise(resolve => {
                let finished = false;
                const finish = result => {
                    if (finished) return;
                    finished = true;
                    clearTimeout(timer);
                    window.removeEventListener('pagehide', onExit);
                    resolve(result);
                };
                const onExit = () => finish('unavailable');
                const timer = setTimeout(onExit, 25000);
                window.addEventListener('pagehide', onExit, { once: true });
                if (!navigator.geolocation) {
                    onExit();
                    return;
                }
                Promise.resolve().then(() => locationHandler.postMessage('getGeoRegion')).then(status => {
                    if (finished) return;
                    if (status !== 'granted') {
                        finish(status === 'denied' ? 'denied' : 'unavailable');
                        return;
                    }
                    navigator.geolocation.getCurrentPosition(
                        () => finish('granted'),
                        error => finish(error.code === 1 ? 'denied' : 'unavailable'),
                        { timeout: 10000 }
                    );
                }).catch(onExit);
            });
        }
        """
}

extension HTMLBridge {
    /// Attach before the first navigation that should see this capability.
    func enableGeolocation() {
        guard let description = Bundle.main.object(forInfoDictionaryKey: "NSLocationWhenInUseUsageDescription") as? String,
              !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        attachLocationAdapter(HTMLBridgeGeolocation())
    }

    // Retains the original initializer for hosts already providing the optional module.
    convenience init?(
        trustedPageURL: URL,
        sdkSnapshot: @escaping () -> [String: Any],
        hideSplashView: @escaping () -> Void,
        exitApp: @escaping () -> Void,
        openAppBrowser: @escaping (URL) -> Void,
        saveImage: @escaping (Data, String) -> Void,
        saveImageFailed: @escaping () -> Void = {},
        enableGeoRegion: Bool,
        updateLanguage: ((String) -> Void)? = nil,
        updateToken: ((String, Int) -> Void)? = nil
    ) {
        self.init(trustedPageURL: trustedPageURL, sdkSnapshot: sdkSnapshot,
                  hideSplashView: hideSplashView, exitApp: exitApp, openAppBrowser: openAppBrowser,
                  saveImage: saveImage, saveImageFailed: saveImageFailed,
                  updateLanguage: updateLanguage, updateToken: updateToken)
        if enableGeoRegion { enableGeolocation() }
    }
}
