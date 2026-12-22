import Foundation

enum Machine: String, CaseIterable, Codable, Identifiable {
    case fruit, reels, snake

    var id: Self { self }

    var title: String {
        switch self {
        case .fruit: "Fruit Spin"
        case .reels: "777 Spin"
        case .snake: "Snake Spin"
        }
    }

    var subtitle: String {
        switch self {
        case .fruit: "Light chase"
        case .reels: "Three reels"
        case .snake: "Glowing trail"
        }
    }

    var image: String {
        switch self {
        case .fruit: "home_machine_fruit_spin"
        case .reels: "home_machine_777_spin"
        case .snake: "home_machine_snake_spin"
        }
    }
}

enum Theme: String, CaseIterable, Codable, Identifiable {
    case crystal, sweet, candy, ocean, moon, pets, fruit, zodiac

    var id: Self { self }

    var title: String {
        switch self {
        case .crystal: "Crystal Dream"
        case .sweet: "Sweet Pink"
        case .candy: "Jelly Candy"
        case .ocean: "Ocean Magic"
        case .moon: "Moonlight"
        case .pets: "Cute Pets"
        case .fruit: "Classic Fruit"
        case .zodiac: "Zodiac Gold"
        }
    }

    var subtitle: String {
        switch self {
        case .crystal: "Gems & pearls"
        case .sweet: "Bows & hearts"
        case .candy: "Glossy gummies"
        case .ocean: "Shells & sea glass"
        case .moon: "Stars & magic"
        case .pets: "Tiny companions"
        case .fruit: "Bright fruit charms"
        case .zodiac: "Zodiac coins & charms"
        }
    }

    var folder: String {
        switch self {
        case .crystal: "crystal_dream"
        case .sweet: "sweet_pink"
        case .candy: "jelly_candy"
        case .ocean: "ocean_magic"
        case .moon: "moonlight"
        case .pets: "cute_pets"
        case .fruit: "fruits"
        case .zodiac: "zodiac_gold"
        }
    }

    var featureFiles: [String] {
        switch self {
        case .crystal: ["crystal_ice_blue_diamond", "crystal_pink_flower", "crystal_ivory_pearl"]
        case .sweet: ["sweet_pink_blush_bow", "sweet_pink_pink_pearl", "sweet_pink_rose_pink_heart"]
        case .candy: ["candy_rainbow_lollipop", "candy_gummy_bear", "candy_wrapped_candy"]
        case .ocean: ["ocean_dolphin", "ocean_blue_heart", "ocean_scallop"]
        case .moon: ["moonlight_gold_crescent", "moonlight_lavender_ringed_planet", "moonlight_gold_five_point_star"]
        case .pets: ["pet_fox", "pet_cream_dog", "pet_pink_paw"]
        case .fruit: ["fruit_cherry", "fruit_strawberry", "fruit_lemon"]
        case .zodiac: ["zodiac_dragon_coin", "zodiac_red_lantern", "zodiac_jade_ring"]
        }
    }

    var accent: UInt32 {
        switch self {
        case .crystal: 0xBBDDFB
        case .sweet: 0xF9C3E4
        case .candy: 0xFFCAA9
        case .ocean: 0xA9E6DE
        case .moon: 0xCDBCF6
        case .pets: 0xFFD9BE
        case .fruit: 0xFFC2CE
        case .zodiac: 0xFADC91
        }
    }
}

struct Bead: Codable, Hashable {
    fileprivate static let legacyZodiacCoin = Bead(theme: .zodiac, file: "home_charm_zodiac_dragon_coin")

    let theme: Theme
    let file: String

    var isLuckySeven: Bool { file.hasPrefix("bead_7_") }
    var artworkFolder: String {
        if isLuckySeven { return "7" }
        if self == Self.legacyZodiacCoin { return "" }
        return theme.folder
    }

    var title: String {
        if isLuckySeven {
            let style = file.dropFirst("bead_7_".count).replacingOccurrences(of: "_", with: " ")
            return "\(style.capitalized) 7"
        }
        if self == Self.legacyZodiacCoin { return "Golden dragon coin" }
        let prefix = theme == .sweet ? "sweet_pink_" : String(file.prefix(while: { $0 != "_" })) + "_"
        return String(file.dropFirst(prefix.count)).replacingOccurrences(of: "_", with: " ").capitalized
    }
}

struct BeadCatalog {
    let pools: [Theme: [Bead]]
    private let luckySevenFiles: [String]
    private static let luckySevenChanceDenominator = 7

    init(images: URL) {
        pools = Dictionary(uniqueKeysWithValues: Theme.allCases.map { theme in
            let directory = images.appendingPathComponent(theme.folder)
            let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
            let beads = files
                .filter { $0.pathExtension.lowercased() == "png" }
                .map { $0.deletingPathExtension().lastPathComponent }
                .sorted()
                .map { Bead(theme: theme, file: $0) }
            return (theme, beads)
        })
        let sevenDirectory = images.appendingPathComponent("7")
        let files = (try? FileManager.default.contentsOfDirectory(at: sevenDirectory, includingPropertiesForKeys: nil)) ?? []
        luckySevenFiles = files.filter { $0.pathExtension.lowercased() == "png" }
            .map { $0.deletingPathExtension().lastPathComponent }
            .filter { $0.hasPrefix("bead_7_") }
    }

    func draw(_ count: Int, settings: GameSettings) -> [Bead] {
        let available = settings.selected.filter { !(pools[$0] ?? []).isEmpty }
        let fallback = pools[.crystal].flatMap { $0.isEmpty ? nil : $0 }
            ?? Theme.allCases.compactMap { pools[$0] }.first { !$0.isEmpty } ?? []
        let weights = settings.drawWeights(for: available)
        let total = weights.reduce(0, +)
        let beads: [Bead] = (0..<count).compactMap { _ in
            if total > 0 {
                var ticket = Int.random(in: 0..<total)
                for (theme, weight) in zip(available, weights) {
                    if ticket < weight { return pools[theme]?.randomElement() }
                    ticket -= weight
                }
            }
            return fallback.randomElement()
        }
        return beads.map { bead in
            guard Int.random(in: 0..<Self.luckySevenChanceDenominator) == 0,
                  let file = luckySevenFiles.randomElement() else { return bead }
            return Bead(theme: bead.theme, file: file)
        }
    }

    func bonusChoices(replacing original: Bead, settings: GameSettings) -> [Bead] {
        var seen: Set<Bead> = [original]
        var choices = Array(draw(8, settings: settings).filter { seen.insert($0).inserted }.prefix(3))
        guard choices.count < 3 else { return choices }

        let weights = settings.drawWeights(for: settings.selected)
        let remaining = zip(settings.selected, weights).flatMap { theme, weight -> [Bead] in
            guard weight > 0 else { return [] }
            return (pools[theme] ?? []) + luckySevenFiles.map { Bead(theme: theme, file: $0) }
        }
        choices += remaining.shuffled().filter { seen.insert($0).inserted }.prefix(3 - choices.count)
        return choices
    }
}

enum BraceletCord: String, CaseIterable, Codable, Identifiable {
    case gold, rosePink, silver, lavender, mint, black

    var id: Self { self }

    var title: String {
        switch self {
        case .gold: "Gold"
        case .rosePink: "Rose Pink"
        case .silver: "Silver"
        case .lavender: "Lavender"
        case .mint: "Mint"
        case .black: "Black"
        }
    }
}

enum BraceletLayout: String, CaseIterable, Codable, Identifiable {
    case drawOrder, symmetry, rainbow, centerCharm, repeating

    var id: Self { self }

    var title: String {
        switch self {
        case .drawOrder: "Draw Order"
        case .symmetry: "Symmetry"
        case .rainbow: "Rainbow"
        case .centerCharm: "Center Charm"
        case .repeating: "Repeat"
        }
    }

    private static let hues: [String: Double] = {
        guard let url = Bundle.main.url(forResource: "BeadColors", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: Double].self, from: data)) ?? [:]
    }()

    func arrange(_ beads: [Bead]) -> [Bead] {
        guard beads.count > 1 else { return beads }
        switch self {
        case .drawOrder:
            return beads
        case .rainbow:
            return beads.sorted {
                let left = Self.hues[$0.file] ?? 1
                let right = Self.hues[$1.file] ?? 1
                return left == right ? $0.file < $1.file : left < right
            }
        case .centerCharm, .symmetry:
            var remaining = beads
            let center = remaining.remove(at: beads.firstIndex(where: \.isLuckySeven)
                                          ?? beads.firstIndex { $0.theme.featureFiles.first == $0.file }
                                          ?? 0)
            guard self == .symmetry else { return [center] + remaining }
            var left = [Bead]()
            var right = [Bead]()
            while let first = remaining.first {
                remaining.removeFirst()
                left.append(first)
                if let match = remaining.firstIndex(of: first)
                    ?? remaining.firstIndex(where: { $0.theme == first.theme })
                    ?? remaining.indices.first {
                    right.append(remaining.remove(at: match))
                }
            }
            return [center] + left + right.reversed()
        case .repeating:
            let byTheme = Dictionary(grouping: beads, by: \.theme)
            let groups = byTheme.count == 1
                ? Dictionary(grouping: beads, by: \.file).sorted { $0.key < $1.key }.map(\.value)
                : Theme.allCases.compactMap { byTheme[$0] }
            return (0..<(groups.map(\.count).max() ?? 0)).flatMap { index in
                groups.compactMap { $0.indices.contains(index) ? $0[index] : nil }
            }
        }
    }
}

struct GameSettings: Codable, Equatable {
    var selected: [Theme] = [.crystal, .fruit]
    var weights: [Theme: Int] = [:]
    var sound = true
    var music = false
    var haptics = true
    var cord: BraceletCord = .gold
    var layout: BraceletLayout = .drawOrder

    func weight(for theme: Theme) -> Int {
        min(100, max(0, weights[theme] ?? 50))
    }

    func drawWeights(for themes: [Theme]) -> [Int] {
        let weights = themes.map { weight(for: $0) }
        return weights.contains { $0 > 0 } ? weights : Array(repeating: 1, count: themes.count)
    }

    var shares: [Theme: Int] {
        let weights = drawWeights(for: selected)
        let total = weights.reduce(0, +)
        guard total > 0 else { return [:] }
        var percentages = weights.map { $0 * 100 / total }
        let byRemainder = weights.indices.sorted {
            weights[$0] * 100 % total > weights[$1] * 100 % total
        }
        for index in byRemainder.prefix(100 - percentages.reduce(0, +)) {
            percentages[index] += 1
        }
        return Dictionary(zip(selected, percentages), uniquingKeysWith: { first, _ in first })
    }
}

extension GameSettings {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        selected = try values.decode([Theme].self, forKey: .selected)
        weights = try values.decode([Theme: Int].self, forKey: .weights)
        sound = try values.decode(Bool.self, forKey: .sound)
        music = try values.decode(Bool.self, forKey: .music)
        haptics = try values.decode(Bool.self, forKey: .haptics)
        cord = try values.decodeIfPresent(BraceletCord.self, forKey: .cord) ?? .gold
        layout = (try? values.decode(BraceletLayout.self, forKey: .layout)) ?? .drawOrder
    }
}

struct Bracelet: Identifiable, Codable, Equatable {
    static let secretEditionMinimum = 8

    let id: UUID
    let date: Date
    var name: String
    let beads: [Bead]
    var cord: BraceletCord = .gold
    var layout: BraceletLayout = .drawOrder
    var isDraft = false
    var machine: Machine?

    var code: String { "SS-" + id.uuidString.prefix(8) }
    var arrangedBeads: [Bead] { layout.arrange(beads) }
    var luckySevenCount: Int { beads.filter(\.isLuckySeven).count }
    var isSecretEdition: Bool { beads.count == SpinSession.goal && luckySevenCount >= Self.secretEditionMinimum }
    var themeNames: String {
        let present = Set(beads.map(\.theme))
        return Theme.allCases.filter { present.contains($0) }.map(\.title).joined(separator: " · ")
    }
}

extension Bracelet {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        date = try values.decode(Date.self, forKey: .date)
        name = try values.decode(String.self, forKey: .name)
        beads = try values.decode([Bead].self, forKey: .beads)
        cord = (try? values.decode(BraceletCord.self, forKey: .cord)) ?? .gold
        layout = (try? values.decode(BraceletLayout.self, forKey: .layout)) ?? .drawOrder
        isDraft = try values.decodeIfPresent(Bool.self, forKey: .isDraft) ?? false
        machine = try? values.decode(Machine.self, forKey: .machine)
    }
}

struct CustomizationLocation: Codable {
    let latitude: Double
    let longitude: Double

    var displayCoordinates: String {
        String(format: "%.4f, %.4f", latitude, longitude)
    }
}

struct CustomizationRequest: Identifiable, Codable {
    enum ValidationError: LocalizedError {
        case emailRequired
        case invalidEmail
        case shippingAddressRequired

        var errorDescription: String? {
            switch self {
            case .emailRequired: "Enter your email address."
            case .invalidEmail: "Enter a valid email address, such as name@example.com."
            case .shippingAddressRequired: "Enter a shipping address."
            }
        }
    }

    let id: UUID
    let submittedAt: Date
    let design: Bracelet
    let name: String
    let email: String
    let wristSize: String
    let notes: String
    let shippingAddress: String?
    let location: CustomizationLocation?
    let imagePNG: Data?

    var reference: String {
        "MR-" + id.uuidString.replacingOccurrences(of: "-", with: "").prefix(12)
    }

    init(design: Bracelet, name: String, email: String, wristSize: String, notes: String, shippingAddress: String, imagePNG: () throws -> Data) throws {
        let email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let shippingAddress = shippingAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !email.isEmpty else { throw ValidationError.emailRequired }
        guard Self.isValidEmail(email) else { throw ValidationError.invalidEmail }
        guard !shippingAddress.isEmpty else { throw ValidationError.shippingAddressRequired }

        id = UUID()
        submittedAt = Date()
        self.design = design
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.email = email
        self.wristSize = wristSize.trimmingCharacters(in: .whitespacesAndNewlines)
        self.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        self.shippingAddress = shippingAddress
        self.location = nil
        self.imagePNG = try imagePNG()
    }

    private static func isValidEmail(_ address: String) -> Bool {
        guard address.utf8.count <= 254 else { return false }
        let parts = address.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].utf8.count <= 64 else { return false }

        let atom = #"[A-Za-z0-9!#$%&'*+/=?^_`{|}~\-]+"#
        let local = "\\A\(atom)(?:\\.\(atom))*\\z"
        let label = #"[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?"#
        let topLevel = #"(?:[A-Za-z]{2,63}|[Xx][Nn]--[A-Za-z0-9-]{0,58}[A-Za-z0-9])"#
        let domain = "\\A(?:\(label)\\.)+\(topLevel)\\z"
        return parts[0].range(of: local, options: .regularExpression) != nil
            && parts[1].range(of: domain, options: .regularExpression) != nil
    }
}

struct FruitBoard: Codable {
    static let columnCount = 6
    static let rowCount = 6

    // Clockwise perimeter coordinates. Each corner belongs to the top or bottom row.
    static let slots: [(column: Int, row: Int)] =
        (0..<columnCount).map { ($0, 0) }
        + (1..<(rowCount - 1)).map { (columnCount - 1, $0) }
        + (0..<columnCount).reversed().map { ($0, rowCount - 1) }
        + (1..<(rowCount - 1)).reversed().map { (0, $0) }

    var beads: [Bead]
    var highlighted: [Int] = []

    var isValid: Bool {
        beads.count == Self.slots.count && Set(highlighted).count == highlighted.count
            && highlighted.allSatisfy { beads.indices.contains($0) }
    }

    func nextRound(using catalog: BeadCatalog, settings: GameSettings) -> FruitBoard {
        let replacements = catalog.draw(highlighted.count, settings: settings)
        var next = self
        for (index, bead) in zip(highlighted, replacements) where next.beads.indices.contains(index) {
            next.beads[index] = bead
        }
        next.highlighted = Array(beads.indices.shuffled().prefix(SpinSession.beadsPerRound)).sorted()
        return next
    }

    var picks: [Bead] {
        highlighted.compactMap { beads.indices.contains($0) ? beads[$0] : nil }
    }
}

struct ReelSpin {
    static let stopTimes = [850, 1120, 1400]
    static let reelCount = stopTimes.count
    static let visibleRows = 3

    // Each strip starts at the landing position and ends at the previous display.
    let strips: [[Bead]]

    init?(reels: [[Bead]], picks: [Bead], catalog: BeadCatalog, settings: GameSettings) {
        guard reels.count == Self.reelCount, picks.count == Self.reelCount,
              reels.allSatisfy({ $0.count == Self.visibleRows }) else { return nil }

        var strips: [[Bead]] = []
        for (column, reel) in reels.enumerated() {
            let travel = 9 + 3 * column
            var strip = catalog.draw(travel - 1, settings: settings)
            guard strip.count == travel - 1 else { return nil }
            strip.insert(picks[column], at: 1)
            strips.append(strip + reel)
        }
        self.strips = strips
    }
}

struct SpinSession {
    static let roundCount = 7
    static let beadsPerRound = 3
    static let goal = roundCount * beadsPerRound
    static let reelBonusRound = 3

    var id = UUID()
    var started = Date()
    let machine: Machine
    let settings: GameSettings
    var collected: [Bead] = []
    var fruitBoard: FruitBoard?
    var bonusChoices: [Bead]?

    var round: Int { collected.count / Self.beadsPerRound }
    var isComplete: Bool { collected.count == Self.goal }
    var lastPick: [Bead] { Array(collected.suffix(Self.beadsPerRound)) }

    mutating func prepareFruitBoard(using catalog: BeadCatalog) {
        guard machine == .fruit, fruitBoard?.isValid != true else { return }
        var beads = catalog.draw(FruitBoard.slots.count, settings: settings)
        guard beads.count == FruitBoard.slots.count else { return }
        let highlights = Array(beads.indices.shuffled().prefix(lastPick.count)).sorted()
        for (index, bead) in zip(highlights, lastPick) { beads[index] = bead }
        fruitBoard = FruitBoard(beads: beads, highlighted: highlights)
    }

    mutating func record(_ picks: [Bead]) {
        guard !isComplete, picks.count == Self.beadsPerRound else { return }
        collected.append(contentsOf: picks)
    }

    mutating func chooseBonusBead(at index: Int?) {
        guard machine == .reels, round == Self.reelBonusRound,
              let choices = bonusChoices else { return }
        if let index, choices.indices.contains(index) {
            collected[collected.count - 2] = choices[index]
        }
        bonusChoices = nil
    }

    func bracelet() -> Bracelet {
        Bracelet(id: id, date: started, name: "My Lucky Charm", beads: collected,
                 cord: settings.cord, layout: settings.layout, isDraft: true, machine: machine)
    }
}
