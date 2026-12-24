import Contacts
import CoreLocation
import MapKit
import SwiftUI
import UIKit

struct DesignsView: View {
    @EnvironmentObject private var store: GameStore
    @State private var pendingDeletion: Bracelet?
    @State private var showRequests = false
    let open: (Bracelet) -> Void
    let play: () -> Void

    var body: some View {
        VStack(spacing: 13) {
            ScreenTitle(title: "My Designs", subtitle: "Your saved bracelets.")
            Button("Customization Requests") { showRequests = true }
                .buttonStyle(PrimaryStyle(secondary: true))
            if store.designs.isEmpty {
                VStack(spacing: 10) {
                    Art(name: "tab_icon_my_designs").frame(width: 119, height: 119)
                    Text("Your jewelry box is empty")
                        .font(.system(.title3, design: .rounded, weight: .heavy))
                        .foregroundStyle(Palette.ink)
                    Text("Finish a spin session and save your bracelet here.")
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Palette.muted)
                    Button("Start a Bracelet", action: play).buttonStyle(PrimaryStyle())
                }
                .padding(18)
                .modifier(Panel())
            } else {
                ForEach(store.designs) { design in
                    HStack(spacing: 4) {
                        Button { open(design) } label: {
                            HStack(spacing: 11) {
                                BraceletRendering(beads: design.arrangedBeads, cord: design.cord)
                                    .frame(width: 87, height: 66)
                                    .background(Palette.stage, in: RoundedRectangle(cornerRadius: 10))
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(design.name).font(.system(.subheadline, design: .rounded, weight: .heavy))
                                    if design.isSecretEdition {
                                        Label("Secret Edition", systemImage: "sparkles")
                                            .font(.caption.weight(.bold)).foregroundStyle(Palette.rose)
                                    }
                                    Text(design.themeNames)
                                        .font(.caption).lineLimit(2).foregroundStyle(Palette.muted)
                                    Text(design.date, format: .dateTime.month(.abbreviated).day().year())
                                        .font(.caption2).foregroundStyle(Palette.muted)
                                }
                                .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .foregroundStyle(Palette.ink)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityIdentifier("design-\(design.code)")

                        Menu {
                            Button("Delete Design", systemImage: "trash", role: .destructive) {
                                pendingDeletion = design
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.body.weight(.bold))
                                .foregroundStyle(Palette.ink)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("Options for \(design.name)")
                    }
                    .padding(9)
                    .modifier(Panel(radius: 17))
                }
            }
        }
        .sheet(isPresented: $showRequests) { CustomizationRequestsView() }
        .confirmationDialog("Delete this design?", isPresented: Binding(
            get: { pendingDeletion != nil },
            set: { if !$0 { pendingDeletion = nil } }
        ), titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let pendingDeletion { store.removeDesign(id: pendingDeletion.id) }
                pendingDeletion = nil
            }
        }
    }
}

struct BraceletResultView: View {
    @EnvironmentObject private var store: GameStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.openURL) private var openURL
    @State private var angle: BraceletAngle = .top
    @State private var editedDraft: Bracelet?
    @State private var showName = false
    @State private var savingPhotos = false
    @State private var photoSaveResult: HTMLBridge.PhotoSaveResult?
    @State private var makeItReal = false
    @State private var savedConfirmation = false
    let bracelet: Bracelet
    let showSecretEdition: (Bracelet) -> Void
    let playAgain: (Machine) -> Void
    let goHome: () -> Void

    private var design: Bracelet { store.designs.first { $0.id == bracelet.id } ?? editedDraft ?? bracelet }
    private var compact: Bool { verticalSizeClass == .compact }

    var body: some View {
        VStack(spacing: compact ? 10 : 14) {
            VStack(spacing: compact ? 8 : 12) {
                ScreenTitle(title: "Your Bracelet")
                ZStack {
                    RoundedRectangle(cornerRadius: 23)
                        .fill(Palette.stage)
                    Art(name: "home_decor_sparkle")
                        .frame(width: 26, height: 26)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(19)
                    BraceletRendering(beads: design.arrangedBeads, cord: design.cord, angle: angle)
                        .padding(12)
                        .accessibilityValue("\(design.cord.title) cord, \(design.arrangedBeads.map(\.title).joined(separator: ", "))")
                        .accessibilityIdentifier("result-bracelet")
                }
                .frame(maxWidth: .infinity)
                .aspectRatio(compact ? 1.4 : 1.14, contentMode: .fit)

                if typeSize.isAccessibilitySize {
                    angles.pickerStyle(.menu)
                } else {
                    angles.pickerStyle(.segmented)
                }

                BraceletCordPicker(selection: Binding(get: { design.cord }, set: changeCord))

                Text(design.name)
                    .font(.system(.title, design: .rounded, weight: .heavy))
                    .accessibilityIdentifier("bracelet-name")
                Text("\(design.beads.count) beads · \(design.themeNames)")
                    .font(.subheadline).foregroundStyle(Palette.muted)
                Text(design.code)
                    .font(.system(.caption, design: .monospaced, weight: .semibold))
                    .foregroundStyle(Palette.muted)

                BraceletLayoutPicker(selection: Binding(get: { design.layout }, set: { layout in
                    var updated = design
                    updated.layout = layout
                    applyEdits(updated)
                }))
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(Palette.ink)
            .padding(compact ? 10 : 13)
            .padding(.bottom, 3)
            .modifier(Panel())

            VStack(spacing: compact ? 7 : 9) {
                if design.isSecretEdition {
                    Button("View Secret Edition") { showSecretEdition(design) }
                        .buttonStyle(PrimaryStyle(secondary: true))
                        .accessibilityIdentifier("reopen-secret-edition")
                }

                Button {
                    if design.isDraft {
                        var updated = design
                        updated.isDraft = false
                        store.updateDesign(updated)
                        savedConfirmation = true
                    } else {
                        showName = true
                    }
                } label: {
                    Label(design.isDraft ? "Save Design" : "Rename Design",
                          systemImage: design.isDraft ? "heart" : "pencil")
                }
                .buttonStyle(PrimaryStyle())
                .accessibilityIdentifier("save-design")

                if savedConfirmation {
                    Label("Saved to My Designs", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.ink)
                }

                photoExport

                Button("Make It Real") { makeItReal = true }
                    .buttonStyle(PrimaryStyle(secondary: true))
                Button("Make Another Bracelet") { playAgain(design.machine ?? .fruit) }
                    .buttonStyle(PrimaryStyle(secondary: true))
                Button(action: goHome) {
                    Text("Back to Home").font(.subheadline.weight(.bold))
                        .frame(minHeight: 44)
                }
                .foregroundStyle(Palette.ink)
            }
        }
        .frame(maxWidth: 490)
        .frame(maxWidth: .infinity)
        .sheet(isPresented: $showName) {
            DesignNameView(name: design.name) { name in
                var renamed = design
                renamed.name = name
                store.updateDesign(renamed)
            }
        }
        .sheet(isPresented: $makeItReal) {
            MakeItRealView(design: design)
        }
    }

    private func changeCord(_ cord: BraceletCord) {
        guard design.cord != cord else { return }
        var updated = design
        updated.cord = cord
        applyEdits(updated)
    }

    private func applyEdits(_ updated: Bracelet) {
        if updated.isDraft {
            editedDraft = updated
        } else {
            store.updateDesign(updated)
        }
    }

    private var angles: some View {
        Picker("Bracelet angle", selection: $angle) {
            ForEach(BraceletAngle.allCases) { value in
                Text(value.rawValue).tag(value)
            }
        }
        .accessibilityIdentifier("bracelet-angle")
    }

    private var photoExport: some View {
        VStack(spacing: 8) {
            Button(action: savePhotos) {
                if savingPhotos {
                    ProgressView("Saving to Photos…")
                } else {
                    Label("Save 3 Views to Photos", systemImage: "photo.on.rectangle.angled")
                }
            }
            .buttonStyle(PrimaryStyle(secondary: true))
            .disabled(savingPhotos)
            .accessibilityIdentifier("save-views-to-photos")

            switch photoSaveResult {
            case .saved:
                Label("3 images saved to Photos", systemImage: "checkmark.circle.fill")
                    .accessibilityIdentifier("photos-save-success")
            case .permissionDenied:
                Text("Allow Lucky 777 to add photos in Settings, then try again.")
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(PrimaryStyle(secondary: true))
            case .failed:
                Label("Couldn't save the images. Please try again.", systemImage: "exclamationmark.circle")
            case nil:
                EmptyView()
            }
        }
        .font(.subheadline)
        .foregroundStyle(Palette.ink)
    }

    private func savePhotos() {
        guard !savingPhotos else { return }
        savingPhotos = true
        photoSaveResult = nil
        let snapshot = design
        Task {
            defer { savingPhotos = false }
            do {
                let images = try BraceletAngle.allCases.map { angle in
                    (data: try BraceletImageExport.png(for: snapshot, angle: angle),
                     filename: "lucky-777-\(angle.filename).png")
                }
                photoSaveResult = await HTMLBridge.saveToPhotos(images)
            } catch {
                photoSaveResult = .failed
            }
        }
    }
}

@MainActor
private enum BraceletImageExport {
    static func png(for design: Bracelet, angle: BraceletAngle) throws -> Data {
        let renderer = ImageRenderer(content: ZStack {
            Palette.stage
            BraceletRendering(beads: design.arrangedBeads, cord: design.cord, angle: angle)
                .padding(.bottom, 16)
            VStack {
                Spacer()
                Text("LUCKY 777  ·  \(design.code)  ·  \(angle.rawValue)")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(Palette.ink)
                    .padding(.bottom, 15)
            }
        }.frame(width: 600, height: 450))
        renderer.scale = 2
        guard let data = renderer.uiImage?.pngData() else { throw CocoaError(.fileWriteUnknown) }
        return data
    }
}

struct SecretEditionOverlay: View {
    let bracelet: Bracelet
    let close: () -> Void

    private let shape = RoundedRectangle(cornerRadius: 27)

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black.opacity(0.56)
                    .ignoresSafeArea()
                    .accessibilityHidden(true)

                ViewThatFits(in: .vertical) {
                    content.fixedSize(horizontal: false, vertical: true)
                    ScrollView { content }
                }
                .frame(maxWidth: min(390, max(0, proxy.size.width - 32)))
                .background {
                    GeometryReader { art in
                        if let image = Artwork.image("5863b53f9ca5443abf3333e0724c529b-a30599c656c7b555", fileExtension: "jpg") {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(width: art.size.width, height: art.size.height)
                        } else {
                            LinearGradient(colors: [Palette.plum, Palette.rose], startPoint: .top, endPoint: .bottom)
                        }
                    }
                    .accessibilityHidden(true)
                }
                .clipShape(shape)
                .overlay { shape.strokeBorder(Palette.frame, lineWidth: 2).allowsHitTesting(false) }
                .shadow(color: .black.opacity(0.4), radius: 22, y: 10)
                .accessibilityAction(.escape, close)
                .padding(.vertical, 16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Palette.cream)
                    .frame(width: 30, height: 30)
                    .background(Color.black.opacity(0.24), in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("Close")
            .accessibilityIdentifier("close-secret-edition")
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 6)

            VStack(spacing: 6) {
                Text("Congratulations!")
                    .font(.system(.largeTitle, design: .serif, weight: .heavy).italic())
                    .foregroundStyle(Palette.gold)
                    .shadow(color: Palette.ink, radius: 2, y: 2)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("secret-edition-title")
                Text("You collected \(bracelet.luckySevenCount) “7” beads!")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.cream)
            }
            .padding(.horizontal, 16)

            Color.clear
                .aspectRatio(1.55, contentMode: .fit)
                .overlay {
                    GeometryReader { stage in
                        BraceletRendering(beads: bracelet.arrangedBeads, cord: bracelet.cord)
                            .padding(.horizontal, 25)
                            .offset(y: stage.size.height * 0.18)
                    }
                }
                .accessibilityLabel("Your completed bracelet, \(bracelet.beads.count) beads")

            Text("Secret Edition Bracelet")
                .font(.system(.title3, design: .rounded, weight: .heavy))
                .foregroundStyle(Palette.gold)
                .shadow(color: Palette.ink, radius: 2, y: 1)
                .padding(.horizontal, 14)
                .padding(.bottom, 10)

            VStack(spacing: 9) {
                Text("You unlocked a digital collectible. Save it to keep it in My Designs.")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                Button("View My Bracelet", action: close)
                    .buttonStyle(PrimaryStyle())
            }
            .padding(12)
            .modifier(Panel(radius: 19, tint: Color(rgb: 0xFAD3E8)))
            .padding(.horizontal, 14)
            .padding(.bottom, 14)
        }
        .multilineTextAlignment(.center)
        .padding(.top, 3)
    }

}

private struct DesignNameView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State var name: String
    let onSave: (String) -> Void

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ArcadeSheet(title: "Rename Design") {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    SectionTitle(title: "Bracelet Name")
                        .accessibilityHidden(true)
                    TextField("Bracelet name", text: $name)
                        .modifier(ArcadeField())
                        .submitLabel(.done)
                        .onSubmit(save)
                        .accessibilityIdentifier("design-name-field")
                }

                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    cancelButton
                    saveButton
                }
            }
            .padding(14)
            .modifier(Panel(radius: 19))
        }
        .presentationDetents([.height(245), .large])
        .presentationContentInteraction(.scrolls)
    }

    private var cancelButton: some View {
        Button("Cancel", role: .cancel) { dismiss() }
            .buttonStyle(PrimaryStyle(secondary: true))
    }

    private var saveButton: some View {
        Button("Save", action: save)
            .buttonStyle(PrimaryStyle())
            .disabled(trimmed.isEmpty)
    }

    private func save() {
        guard !trimmed.isEmpty else { return }
        onSave(String(trimmed.prefix(60)))
        dismiss()
    }
}

@MainActor
private final class ShippingAddressLookup: NSObject, ObservableObject, CLLocationManagerDelegate {
    enum Status {
        case idle, authorizing, locating, resolving, filled, denied, servicesDisabled, locationUnavailable, addressUnavailable

        var progressTitle: LocalizedStringKey? {
            switch self {
            case .authorizing: "Waiting for permission…"
            case .locating: "Finding your location…"
            case .resolving: "Finding your address…"
            default: nil
            }
        }
    }

    @Published private(set) var status: Status = .idle
    private var manager: CLLocationManager?
    private var bestLocation: CLLocation?
    private var timeout: Task<Void, Never>?
    private var cancelGeocoding: (() -> Void)?
    private var fillAddress: ((String) -> Void)?
    private var resumeAfterSettings = false

    var isPending: Bool {
        status.progressTitle != nil
    }

    func request(fillAddress: @escaping (String) -> Void) {
        guard !isPending else { return }
        let manager = CLLocationManager()
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        self.manager = manager
        self.fillAddress = fillAddress
        status = .authorizing
        manager.delegate = self
        guard CLLocationManager.locationServicesEnabled() else {
            finish(.servicesDisabled)
            return
        }
        checkAuthorization(manager)
    }

    func openSettingsAndResume(fillAddress: @escaping (String) -> Void) {
        self.fillAddress = fillAddress
        resumeAfterSettings = true
        guard let settingsURL = URL(string: UIApplication.openSettingsURLString) else {
            resumeAfterSettings = false
            self.fillAddress = nil
            return
        }
        UIApplication.shared.open(settingsURL) { opened in
            guard !opened else { return }
            Task { @MainActor in
                self.resumeAfterSettings = false
                self.fillAddress = nil
            }
        }
    }

    private func checkAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            status = .locating
            startTimeout(failure: .locationUnavailable)
            manager.startUpdatingLocation()
        case .denied, .restricted:
            finish(.denied)
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        @unknown default:
            finish(.locationUnavailable)
        }
    }

    private func startTimeout(failure: Status) {
        timeout?.cancel()
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(8)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            if case .locating = status, let manager, let bestLocation {
                resolve(bestLocation, using: manager)
            } else {
                finish(failure)
            }
        }
    }

    func cancel() {
        if isPending { finish(.idle) }
    }

    func refreshAuthorization() {
        guard resumeAfterSettings, !isPending else { return }
        guard CLLocationManager.locationServicesEnabled() else {
            status = .servicesDisabled
            return
        }
        switch CLLocationManager().authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            let fillAddress = self.fillAddress
            resumeAfterSettings = false
            self.fillAddress = nil
            guard let fillAddress else {
                status = .idle
                return
            }
            request(fillAddress: fillAddress)
        case .denied, .restricted:
            resumeAfterSettings = false
            fillAddress = nil
            status = .denied
        default:
            resumeAfterSettings = false
            fillAddress = nil
            status = .idle
        }
    }

    private func finish(_ status: Status) {
        timeout?.cancel()
        timeout = nil
        manager?.delegate = nil
        manager?.stopUpdatingLocation()
        manager = nil
        bestLocation = nil
        let cancelGeocoding = self.cancelGeocoding
        self.cancelGeocoding = nil
        fillAddress = nil
        self.status = status
        cancelGeocoding?()
    }

    private func resolve(_ location: CLLocation, using manager: CLLocationManager) {
        manager.stopUpdatingLocation()
        status = .resolving
        startTimeout(failure: .addressUnavailable)
        let receiveAddress: (String?) -> Void = { [weak self] address in
            guard let self, self.manager === manager else { return }
            self.cancelGeocoding = nil
            guard let address = address?.trimmingCharacters(in: .whitespacesAndNewlines), !address.isEmpty else {
                self.finish(.addressUnavailable)
                return
            }
            self.fillAddress?(address)
            self.finish(.filled)
        }

        if #available(iOS 26.0, *) {
            guard let request = MKReverseGeocodingRequest(location: location) else {
                finish(.addressUnavailable)
                return
            }
            cancelGeocoding = { request.cancel() }
            request.getMapItems { items, _ in
                let item = items?.first
                receiveAddress(item?.addressRepresentations?.fullAddress(includingRegion: true, singleLine: false)
                               ?? item?.address?.fullAddress)
            }
        } else {
            let geocoder = CLGeocoder()
            cancelGeocoding = { geocoder.cancelGeocode() }
            geocoder.reverseGeocodeLocation(location) { placemarks, _ in
                let address = placemarks?.first?.postalAddress.map {
                    CNPostalAddressFormatter.string(from: $0, style: .mailingAddress)
                }
                Task { @MainActor in receiveAddress(address) }
            }
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            guard manager === self.manager, case .authorizing = status,
                  manager.authorizationStatus != .notDetermined else { return }
            checkAuthorization(manager)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in
            guard manager === self.manager, case .locating = status else { return }
            guard let location = locations.last(where: {
                CLLocationCoordinate2DIsValid($0.coordinate)
                    && abs($0.timestamp.timeIntervalSinceNow) <= 30
                    && $0.horizontalAccuracy >= 0
            }) else { return }
            if manager.accuracyAuthorization == .reducedAccuracy || location.horizontalAccuracy <= 100 {
                resolve(location, using: manager)
            } else if location.horizontalAccuracy < (bestLocation?.horizontalAccuracy ?? .infinity) {
                bestLocation = location
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let code = (error as? CLError)?.code
        Task { @MainActor in
            guard manager === self.manager, case .locating = status, code != .locationUnknown else { return }
            finish(code == .denied ? .denied : .locationUnavailable)
        }
    }
}

private struct MakeItRealView: View {
    private enum Field: Hashable {
        case name, email, wristSize, notes, shippingAddress
    }

    let design: Bracelet
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: GameStore
    @FocusState private var focusedField: Field?
    @StateObject private var addressLookup = ShippingAddressLookup()
    @State private var name = ""
    @State private var email = ""
    @State private var wristSize = ""
    @State private var notes = ""
    @State private var shippingAddress = ""
    @State private var emailError: String?
    @State private var shippingAddressError: String?
    @State private var saveFailed = false
    @State private var receipt: CustomizationRequest?

    var body: some View {
        ArcadeSheet(title: "Make It Real", done: { dismiss() }) {
            VStack(spacing: 14) {
                if let receipt {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Request Saved", systemImage: "checkmark.circle.fill")
                            .font(.system(.title3, design: .rounded, weight: .heavy))
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("customization-success")
                        Text("Saved on this device. Find it in My Designs under Customization Requests.")
                            .font(.subheadline)
                            .foregroundStyle(Palette.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(Palette.ink)
                    .padding(14)
                    .modifier(Panel(radius: 19))
                    CustomizationReceipt(request: receipt)
                } else {
                    designCard
                    requestForm
                }
            }
            .id(receipt?.id)
        }
        .presentationDetents([.height(665), .large])
        .presentationContentInteraction(.scrolls)
        .onDisappear { addressLookup.cancel() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            addressLookup.refreshAuthorization()
        }
    }

    private var designCard: some View {
        VStack(spacing: 8) {
            Text("Design ID · \(design.code)")
                .font(.system(.caption, design: .monospaced, weight: .semibold))
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)

            BraceletRendering(beads: design.arrangedBeads, cord: design.cord)
                .frame(height: 155)
                .background(Palette.stage, in: RoundedRectangle(cornerRadius: 15))

            Text(design.name)
                .font(.system(.title3, design: .rounded, weight: .heavy))
            Text(design.themeNames)
                .font(.subheadline)
                .foregroundStyle(Palette.muted)
        }
        .foregroundStyle(Palette.ink)
        .multilineTextAlignment(.center)
        .padding(12)
        .modifier(Panel(radius: 19))
    }

    private var requestForm: some View {
        VStack(alignment: .leading, spacing: 11) {
            VStack(alignment: .leading, spacing: 5) {
                SectionTitle(title: "Customization Request")
                Text("Your email, bracelet image, and shipping address are saved on this device for this request.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.muted)
            }

            requestField("Your Name (Optional)") {
                TextField("Your Name", text: $name, prompt: Text("Name"))
                    .textContentType(.name)
                    .focused($focusedField, equals: .name)
                    .accessibilityIdentifier("customization-name")
            }
            requestField("Email (Required)") {
                TextField("Email", text: $email, prompt: Text("name@example.com"))
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .focused($focusedField, equals: .email)
                    .onSubmit { focusedField = nil }
                    .onChange(of: email) { emailError = nil }
                    .accessibilityIdentifier("customization-email")
            }
            if let emailError {
                Label(emailError, systemImage: "exclamationmark.circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.rose)
                    .accessibilityIdentifier("customization-email-error")
            }
            requestField("Wrist Size (Optional)") {
                TextField("Wrist Size (Optional)", text: $wristSize, prompt: Text("e.g. 16 cm"))
                    .textInputAutocapitalization(.never)
                    .focused($focusedField, equals: .wristSize)
            }
            requestField("Notes (Optional)") {
                TextField("Notes (Optional)", text: $notes,
                          prompt: Text("Color or material preferences"), axis: .vertical)
                    .lineLimit(2...5)
                    .focused($focusedField, equals: .notes)
            }

            shippingAddressField

            if saveFailed {
                Label("Couldn't save your request. Please try submitting again.", systemImage: "exclamationmark.circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.rose)
            }

            Button("Submit Request", action: submit)
                .buttonStyle(PrimaryStyle())
                .accessibilityIdentifier("customization-submit")
        }
        .foregroundStyle(Palette.ink)
        .padding(14)
        .modifier(Panel(radius: 19))
    }

    private var shippingAddressField: some View {
        VStack(alignment: .leading, spacing: 5) {
            requestField("Shipping Address (Required)") {
                TextField("Shipping Address", text: Binding(
                    get: { shippingAddress },
                    set: {
                        guard $0 != shippingAddress else { return }
                        addressLookup.cancel()
                        shippingAddress = $0
                        shippingAddressError = nil
                    }
                ), prompt: Text("Street, apt or unit, city, postal code, country"), axis: .vertical)
                .textContentType(.fullStreetAddress)
                .lineLimit(2...5)
                .focused($focusedField, equals: .shippingAddress)
                .accessibilityIdentifier("customization-shipping-address")
            }
            if let shippingAddressError {
                Label(shippingAddressError, systemImage: "exclamationmark.circle")
                    .foregroundStyle(Palette.rose)
                    .accessibilityIdentifier("customization-shipping-address-error")
            }

            if let title = addressLookup.status.progressTitle {
                locationProgress(title)
            } else {
                locationButton
            }

            switch addressLookup.status {
            case .filled:
                Label("Check the suggested address and add your apartment or unit number if needed.",
                      systemImage: "checkmark.circle")
                    .accessibilityIdentifier("customization-address-filled")
            case .denied:
                Text("Location access is off. Turn it on in Settings, then try again.")
                    .accessibilityIdentifier("customization-location-denied")
            case .servicesDisabled:
                Text("Location Services is off. Turn it on in Settings, then try again.")
                    .accessibilityIdentifier("customization-location-services-disabled")
            case .locationUnavailable:
                Text("Couldn't get your location. Try again or enter your address manually.")
            case .addressUnavailable:
                Text("Couldn't find an address for this location. Try again or enter it manually.")
            case .idle, .authorizing, .locating, .resolving:
                EmptyView()
            }
        }
        .font(.subheadline)
        .foregroundStyle(Palette.muted)
    }

    private var locationButton: some View {
        let settingsNeeded = addressLookup.status == .denied || addressLookup.status == .servicesDisabled
        let retry: Bool = switch addressLookup.status {
        case .locationUnavailable, .addressUnavailable: true
        default: false
        }
        return Button {
            focusedField = nil
            shippingAddressError = nil
            if settingsNeeded {
                let address = $shippingAddress
                let error = $shippingAddressError
                addressLookup.openSettingsAndResume { result in
                    address.wrappedValue = result
                    error.wrappedValue = nil
                }
                return
            }
            let address = $shippingAddress
            let error = $shippingAddressError
            addressLookup.request { result in
                address.wrappedValue = result
                error.wrappedValue = nil
            }
        } label: {
            Label(settingsNeeded ? "Open Settings" : (retry ? "Try Again" : "Use My Location"),
                  systemImage: settingsNeeded ? "gear" : (retry ? "arrow.clockwise" : "location"))
        }
        .buttonStyle(PrimaryStyle(secondary: true))
        .accessibilityIdentifier(settingsNeeded ? "customization-open-location-settings" : "customization-use-location")
    }

    private func locationProgress(_ title: LocalizedStringKey) -> some View {
        let progress = HStack(spacing: 9) {
            ProgressView()
                .tint(Palette.rose)
                .accessibilityHidden(true)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Palette.ink)
                .accessibilityIdentifier("customization-location-progress")
        }
        let cancel = Button("Cancel", action: addressLookup.cancel)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Palette.rose)
            .padding(.horizontal, 4)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .buttonStyle(.plain)
            .accessibilityIdentifier("customization-cancel-location")

        let shape = RoundedRectangle(cornerRadius: 21)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                progress.fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                cancel.fixedSize()
            }
            VStack(alignment: .leading, spacing: 0) {
                progress
                cancel
            }
        }
        .frame(maxWidth: .infinity, minHeight: 55, alignment: .leading)
        .padding(.horizontal, 14)
        .background(Palette.panel, in: shape)
        .overlay { shape.strokeBorder(Palette.frame, lineWidth: 1.5).allowsHitTesting(false) }
    }

    private func requestField<Field: View>(_ title: String, @ViewBuilder field: () -> Field) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                .accessibilityHidden(true)
            field()
                .modifier(ArcadeField())
                .accessibilityLabel(Text(title))
        }
    }

    private func submit() {
        guard receipt == nil else { return }
        emailError = nil
        shippingAddressError = nil
        saveFailed = false
        do {
            let request = try CustomizationRequest(
                design: design, name: name, email: email, wristSize: wristSize, notes: notes,
                shippingAddress: shippingAddress
            ) {
                try BraceletImageExport.png(for: design, angle: .top)
            }
            try store.saveCustomization(request)
            addressLookup.cancel()
            receipt = request
        } catch let error as CustomizationRequest.ValidationError {
            switch error {
            case .emailRequired, .invalidEmail:
                emailError = error.localizedDescription
                focusedField = .email
            case .shippingAddressRequired:
                shippingAddressError = error.localizedDescription
            }
        } catch {
            saveFailed = true
        }
    }
}

private struct CustomizationRequestsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: GameStore
    @State private var requests: [CustomizationRequest] = []
    @State private var loadFailed = false

    var body: some View {
        ArcadeSheet(title: "Customization Requests", done: { dismiss() }) {
            VStack(spacing: 12) {
                if loadFailed {
                    Text("Couldn't load your saved requests.")
                    Button("Try Again", action: load)
                        .buttonStyle(PrimaryStyle(secondary: true))
                } else if requests.isEmpty {
                    Text("You haven't submitted a request yet.")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .modifier(Panel(radius: 19))
                        .accessibilityIdentifier("customization-empty")
                } else {
                    ForEach(requests) { request in
                        CustomizationReceipt(request: request)
                    }
                }
            }
            .foregroundStyle(Palette.ink)
        }
        .presentationDetents([.large])
        .onAppear(perform: load)
    }

    private func load() {
        do {
            requests = try store.loadCustomizationRequests()
            loadFailed = false
        } catch {
            loadFailed = true
        }
    }
}

private struct CustomizationReceipt: View {
    let request: CustomizationRequest

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(request.reference)
                .font(.system(.headline, design: .monospaced, weight: .semibold))
                .textSelection(.enabled)
                .accessibilityIdentifier("customization-reference")
            Text(request.submittedAt, format: .dateTime.year().month(.abbreviated).day().hour().minute())
                .font(.caption)
                .foregroundStyle(Palette.muted)
            Group {
                if let data = request.imagePNG, let image = UIImage(data: data) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .accessibilityLabel("Saved bracelet image")
                        .accessibilityIdentifier("customization-image")
                } else {
                    BraceletRendering(beads: request.design.arrangedBeads, cord: request.design.cord)
                        .background(Palette.stage, in: RoundedRectangle(cornerRadius: 12))
                        .accessibilityHidden(true)
                }
            }
            .frame(height: 115)
            Text(request.design.name)
                .font(.system(.headline, design: .rounded, weight: .heavy))
            Text("\(request.design.code) · \(request.design.cord.title) cord · \(request.design.beads.count) beads")
                .font(.caption)
                .foregroundStyle(Palette.muted)
                .accessibilityIdentifier("customization-design")
            Divider()
            if !request.name.isEmpty {
                LabeledContent("Name", value: request.name)
                    .accessibilityIdentifier("customization-saved-name")
            }
            LabeledContent("Email", value: request.email)
                .accessibilityIdentifier("customization-saved-email")
            if let shippingAddress = request.shippingAddress {
                Text("Shipping Address").font(.subheadline.weight(.semibold))
                Text(shippingAddress)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("customization-saved-shipping-address")
            } else if let location = request.location {
                LabeledContent("Saved Location", value: location.displayCoordinates)
                    .accessibilityIdentifier("customization-saved-location")
            }
            if !request.wristSize.isEmpty { LabeledContent("Wrist Size", value: request.wristSize) }
            if !request.notes.isEmpty {
                Text("Notes").font(.subheadline.weight(.semibold))
                Text(request.notes)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(Palette.ink)
        .padding(14)
        .modifier(Panel(radius: 19))
    }
}
