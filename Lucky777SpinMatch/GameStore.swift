import AVFoundation
import SwiftUI

@MainActor
enum Artwork {
    static let directory = Bundle.main.resourceURL!.appendingPathComponent("images", isDirectory: true)
    private static let cache = NSCache<NSString, UIImage>()

    static func image(_ name: String, folder: String = "", fileExtension: String = "png") -> UIImage? {
        let filename = "\(name).\(fileExtension)"
        let key = folder.isEmpty ? filename : "\(folder)/\(filename)"
        if let image = cache.object(forKey: key as NSString) { return image }
        let url = directory.appendingPathComponent(key)
        guard let image = UIImage(contentsOfFile: url.path) else { return nil }
        cache.setObject(image, forKey: key as NSString)
        return image
    }
}

enum GameSound: String {
    case spinStart = "spin_start"
    case lightTick = "light_tick"
    case reelRoll = "reel_roll"
    case spinStop = "spin_stop"
    case pick
    case finish
}

@MainActor
final class GameStore: ObservableObject {
    @Published var settings: GameSettings {
        didSet {
            if oldValue.sound && !settings.sound { stopSounds() }
            save(settings, key: "settings")
        }
    }
    @Published private(set) var designs: [Bracelet] {
        didSet { save(DesignArchive(designs: designs), key: "designs") }
    }
    @Published var session: SpinSession?

    let catalog: BeadCatalog
    let defaults: UserDefaults
    private let customizationDirectory: URL
    private var musicPlayer: AVAudioPlayer?
    private var soundPlayers: [GameSound: AVAudioPlayer] = [:]
    private var audioActive = false

    init(defaults: UserDefaults = .standard, customizationDirectoryName: String = "CustomizationRequests") {
        self.defaults = defaults
        customizationDirectory = URL.applicationSupportDirectory
            .appendingPathComponent(customizationDirectoryName, isDirectory: true)
        let loadedCatalog = BeadCatalog(images: Artwork.directory)
        var loadedSettings = Self.read(GameSettings.self, key: "settings", defaults: defaults) ?? GameSettings()
        var seen = Set<Theme>()
        let available = loadedSettings.selected.filter {
            !(loadedCatalog.pools[$0] ?? []).isEmpty && seen.insert($0).inserted
        }
        let fallback = Theme.allCases.first { !(loadedCatalog.pools[$0] ?? []).isEmpty } ?? .crystal
        loadedSettings.selected = available.isEmpty ? [fallback] : available
        catalog = loadedCatalog
        settings = loadedSettings
        designs = Self.loadDesigns(defaults: defaults)
        defaults.removeObject(forKey: "spinshine.session")
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
    }

    func toggleTheme(_ theme: Theme) {
        if settings.selected.contains(theme) {
            guard settings.selected.count > 1 else { return }
            settings.selected.removeAll { $0 == theme }
        } else {
            settings.selected.append(theme)
        }
    }

    func start(_ machine: Machine) {
        var next = SpinSession(machine: machine, settings: settings)
        next.prepareFruitBoard(using: catalog)
        session = next
    }

    func restoreFruitBoardIfNeeded(sessionID: UUID) {
        guard var current = session, current.id == sessionID,
              current.machine == .fruit, current.fruitBoard?.isValid != true else { return }
        current.prepareFruitBoard(using: catalog)
        session = current
    }

    func updateDesign(_ bracelet: Bracelet) {
        if let index = designs.firstIndex(where: { $0.id == bracelet.id }) {
            designs[index] = bracelet
        } else {
            designs.insert(bracelet, at: 0)
        }
    }

    func removeDesign(id: UUID) {
        designs.removeAll { $0.id == id }
    }

    private var customizationFile: URL {
        customizationDirectory.appendingPathComponent("requests.json")
    }

    func loadCustomizationRequests() throws -> [CustomizationRequest] {
        do {
            let data = try Data(contentsOf: customizationFile)
            return try JSONDecoder().decode([CustomizationRequest].self, from: data)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        }
    }

    func saveCustomization(_ request: CustomizationRequest) throws {
        var requests = try loadCustomizationRequests()
        requests.insert(request, at: 0)

        var directory = customizationDirectory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)

        let data = try JSONEncoder().encode(requests)
        try data.write(to: customizationFile, options: [.atomic, .completeFileProtection])
    }

    func chooseBonusBead(sessionID: UUID, index: Int?) {
        guard var current = session, current.id == sessionID else { return }
        current.chooseBonusBead(at: index)
        session = current
    }

    func playPick(completed: Bool) {
        if settings.haptics {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        playSound(completed ? .finish : .pick)
    }

    func playSound(_ sound: GameSound) {
        guard audioActive, settings.sound,
              let effect = soundPlayers[sound] ?? player(named: sound.rawValue) else { return }
        soundPlayers[sound] = effect
        effect.currentTime = 0
        effect.play()
    }

    func stopSound(_ sound: GameSound) {
        soundPlayers[sound]?.stop()
    }

    private func stopSounds() {
        for effect in soundPlayers.values { effect.stop() }
    }

    func updateAudio(active: Bool) {
        audioActive = active
        if !active { stopSounds() }
        guard active, settings.music else {
            musicPlayer?.pause()
            return
        }
        if musicPlayer == nil {
            musicPlayer = player(named: "music")
            musicPlayer?.numberOfLoops = -1
            musicPlayer?.volume = 0.5
        }
        musicPlayer?.play()
    }

    private func player(named name: String) -> AVAudioPlayer? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "wav", subdirectory: "Audio") else { return nil }
        return try? AVAudioPlayer(contentsOf: url)
    }

    private static func read<T: Decodable>(_ type: T.Type, key: String, defaults: UserDefaults) -> T? {
        guard let data = defaults.data(forKey: "spinshine." + key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private struct DesignArchive: Encodable {
        let version = 1
        let designs: [Bracelet]
    }

    private static func loadDesigns(defaults: UserDefaults) -> [Bracelet] {
        let key = "spinshine.designs"
        guard let data = defaults.data(forKey: key) else { return [] }

        let decoder = JSONDecoder()
        let json = try? JSONSerialization.jsonObject(with: data)
        let archive = json as? [String: Any]
        let records = (json as? [Any]) ?? (archive?["designs"] as? [Any]) ?? []
        var seen = Set<UUID>()
        let decodedDesigns = records.compactMap { record -> Bracelet? in
            guard JSONSerialization.isValidJSONObject(record),
                  let entry = try? JSONSerialization.data(withJSONObject: record),
                  let design = try? decoder.decode(Bracelet.self, from: entry),
                  seen.insert(design.id).inserted else { return nil }
            return design
        }
        let isCurrentArchive = archive?["version"] as? Int == 1 && archive?["designs"] is [Any]
        let needsRecovery = records.count != decodedDesigns.count || (!isCurrentArchive && !(json is [Any]))
        if needsRecovery {
            if defaults.data(forKey: "spinshine.designs.recovery") == nil {
                defaults.set(data, forKey: "spinshine.designs.recovery")
            }
        }
        let designs = decodedDesigns.filter { !$0.isDraft }
        if (needsRecovery || !isCurrentArchive || designs.count != decodedDesigns.count),
           let updated = try? JSONEncoder().encode(DesignArchive(designs: designs)) {
            defaults.set(updated, forKey: key)
        }
        return designs
    }

    private func save<T: Encodable>(_ value: T, key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: "spinshine." + key)
    }
}
