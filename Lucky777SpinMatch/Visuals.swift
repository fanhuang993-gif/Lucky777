import SwiftUI

extension Color {
    init(rgb: UInt32) {
        self.init(red: Double((rgb >> 16) & 255) / 255,
                  green: Double((rgb >> 8) & 255) / 255,
                  blue: Double(rgb & 255) / 255)
    }
}

enum Palette {
    static let ink = Color(rgb: 0x492454)
    static let plum = Color(rgb: 0x683574)
    static let muted = Color(rgb: 0x704978)
    static let gold = Color(rgb: 0xF9DC9F)
    static let cream = Color(rgb: 0xFFF7EB)
    static let rose = Color(rgb: 0xA3265E)
    static let frame = LinearGradient(colors: [.white, gold, Color(rgb: 0xBB7773)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing)
    static let panel = LinearGradient(colors: [cream, Color(rgb: 0xF5DFF4)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing)
    static let stage = RadialGradient(colors: [Color(rgb: 0xFFF5FB), Color(rgb: 0xE7C6EE), Color(rgb: 0xCBA4D8)],
                                     center: .init(x: 0.42, y: 0.35), startRadius: 12, endRadius: 225)
}

struct Art: View {
    let name: String
    var folder = ""
    var label: String?

    var body: some View {
        Group {
            if let image = Artwork.image(name, folder: folder) {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Image(systemName: "sparkle").resizable().scaledToFit().foregroundStyle(Palette.plum)
            }
        }
        .accessibilityLabel(label ?? "")
        .accessibilityHidden(label == nil)
    }
}

struct BeadArt: View {
    let bead: Bead

    var body: some View {
        Art(name: bead.file, folder: bead.artworkFolder, label: bead.title)
    }
}

struct ArcadeBackground: View {
    var body: some View {
        GeometryReader { proxy in
            if let image = Artwork.image("home_background") {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
            } else {
                LinearGradient(colors: [Palette.plum, Palette.cream], startPoint: .top, endPoint: .bottom)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

struct CabinetCanvas<Content: View>: View {
    let artSize: CGSize
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { proxy in
            let scale = min(proxy.size.width / artSize.width, proxy.size.height / artSize.height)
            ZStack(alignment: .topLeading) {
                content
            }
            .frame(width: artSize.width, height: artSize.height)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: artSize.width * scale, height: artSize.height * scale, alignment: .topLeading)
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
    }
}

extension View {
    func cabinetPosition(_ region: CGRect) -> some View {
        frame(width: region.width, height: region.height)
            .position(x: region.midX, y: region.midY)
    }
}

struct CabinetSpinButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                let asset = configuration.isPressed ? "home_button_quick_play_pressed" : "home_button_quick_play_normal"
                if let image = Artwork.image(asset) {
                    Image(uiImage: image)
                        .resizable(capInsets: EdgeInsets(top: 29, leading: 32, bottom: 29, trailing: 32))
                } else {
                    Capsule().fill(Palette.rose).strokeBorder(Palette.gold, lineWidth: 2)
                }
            }
            .brightness(enabled ? 0 : -0.10)
    }
}

struct Panel: ViewModifier {
    var radius: CGFloat = 23
    var tint: Color?

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        content
            .background {
                shape.fill(tint.map { LinearGradient(colors: [Palette.cream, $0], startPoint: .topLeading, endPoint: .bottomTrailing) } ?? Palette.panel)
                    .shadow(color: Palette.ink.opacity(0.20), radius: 9, x: 0, y: 5)
            }
            .overlay { shape.strokeBorder(Palette.frame, lineWidth: 1.5).allowsHitTesting(false) }
    }
}

struct ArcadeSheet<Content: View>: View {
    let title: String
    var done: (() -> Void)?
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(title)
                    .font(.system(.title2, design: .rounded, weight: .heavy))
                    .foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if let done {
                    Button("Done", action: done)
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(Palette.rose)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(Palette.cream, in: Capsule())
                        .overlay { Capsule().strokeBorder(Palette.frame, lineWidth: 1.5) }
                        .buttonStyle(PressStyle())
                }
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: 490)
            .padding(.top, 25)
            .padding(.bottom, 8)

            ScrollView {
                content()
                    .frame(maxWidth: 490)
                    .padding(.horizontal, 18)
                    .padding(.top, 4)
                    .padding(.bottom, 16)
                    .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .presentationBackground {
            LinearGradient(colors: [Palette.cream, Color(rgb: 0xFBD7EC), Color(rgb: 0xEACDF3)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .presentationCornerRadius(30)
        .presentationDragIndicator(.visible)
    }
}

struct ArcadeField: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 13)
        content
            .font(.body)
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(minHeight: 46, alignment: .leading)
            .background(.white.opacity(0.72), in: shape)
            .overlay { shape.strokeBorder(Palette.frame, lineWidth: 1).allowsHitTesting(false) }
    }
}

struct PressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .brightness(configuration.isPressed ? -0.04 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct PrimaryStyle: ButtonStyle {
    var secondary = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 21)
        configuration.label
            .font(.system(.headline, design: .rounded, weight: .bold))
            .multilineTextAlignment(.center)
            .foregroundStyle(secondary ? Palette.ink : .white)
            .shadow(color: secondary ? .clear : Palette.rose, radius: 1, y: 1)
            .frame(maxWidth: .infinity, minHeight: 47)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background {
                if secondary {
                    shape.fill(Palette.panel)
                } else if let image = Artwork.image(configuration.isPressed ? "home_button_quick_play_pressed" : "home_button_quick_play_normal") {
                    Image(uiImage: image)
                        .resizable(capInsets: EdgeInsets(top: 29, leading: 32, bottom: 29, trailing: 32))
                } else {
                    shape.fill(LinearGradient(colors: [Color(rgb: 0xE85D99), Palette.rose], startPoint: .top, endPoint: .bottom))
                }
            }
            .overlay {
                if secondary { shape.strokeBorder(Palette.frame, lineWidth: 1.5).allowsHitTesting(false) }
            }
            .contentShape(shape)
            .opacity(enabled ? 1 : 0.65)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct RoundArtButton: View {
    let asset: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Art(name: asset).frame(width: 41, height: 41).frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
        .buttonStyle(PressStyle())
    }
}

struct ScreenTitle: View {
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.system(.largeTitle, design: .rounded, weight: .heavy))
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle).font(.subheadline.weight(.medium)).foregroundStyle(Palette.muted)
            }
        }
        .foregroundStyle(Palette.ink)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 9)
    }
}

struct SectionTitle: View {
    let title: String

    var body: some View {
        Text(title).font(.system(.subheadline, design: .rounded, weight: .heavy))
            .foregroundStyle(Palette.ink)
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

enum BraceletAngle: String, CaseIterable, Identifiable {
    case top = "Top View"
    case tilt = "45° View"
    case side = "Side View"

    var id: Self { self }

    var filename: String {
        switch self {
        case .top: "top"
        case .tilt: "45-degree"
        case .side: "side"
        }
    }

    var flattening: CGFloat {
        switch self {
        case .top: 1
        case .tilt: 0.70
        case .side: 0.28
        }
    }
}

private extension BraceletCord {
    var colors: [Color] {
        switch self {
        case .gold: [Palette.cream, Palette.gold, Color(rgb: 0xB97C77)]
        case .rosePink: [Color(rgb: 0xFFDDEB), Color(rgb: 0xEA83B0), Color(rgb: 0xA63D77)]
        case .silver: [Color(rgb: 0xFAFCFF), Color(rgb: 0xB8C9DB), Color(rgb: 0x74839B)]
        case .lavender: [Color(rgb: 0xF0E6FF), Color(rgb: 0xB491E8), Color(rgb: 0x7049A6)]
        case .mint: [Color(rgb: 0xE0FFF6), Color(rgb: 0x79D6BA), Color(rgb: 0x328671)]
        case .black: [Color(rgb: 0x797382), Color(rgb: 0x3A3443), Color(rgb: 0x1B1722)]
        }
    }
}

struct BraceletCordPicker: View {
    @ScaledMetric(relativeTo: .caption) private var minimumOptionWidth: CGFloat = 112
    @Binding var selection: BraceletCord

    var body: some View {
        VStack(spacing: 6) {
            SectionTitle(title: "Bracelet Cord")
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(BraceletCord.allCases) { option in
                            cordButton(option)
                                .id(option)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .accessibilityIdentifier("bracelet-cord-options")
                .onChange(of: selection, initial: true) {
                    proxy.scrollTo(selection)
                }
            }
        }
    }

    private func cordButton(_ option: BraceletCord) -> some View {
        let selected = selection == option
        let shape = RoundedRectangle(cornerRadius: 12)

        return Button {
            selection = option
        } label: {
            HStack(spacing: 4) {
                Capsule()
                    .fill(LinearGradient(colors: option.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .strokeBorder(Palette.ink.opacity(0.30), lineWidth: 1)
                    .frame(width: 16, height: 8)
                    .accessibilityHidden(true)
                Text(option.title)
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .fixedSize()
                Spacer(minLength: 0)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(selected ? Palette.rose : Palette.muted)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(minWidth: minimumOptionWidth, minHeight: 44)
            .background(selected ? Palette.cream : .white.opacity(0.42), in: shape)
            .overlay { shape.strokeBorder(selected ? Palette.rose.opacity(0.68) : Palette.plum.opacity(0.19)) }
            .contentShape(shape)
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("cord-\(option.rawValue)")
    }
}

struct BraceletRendering: View {
    let beads: [Bead]
    let cord: BraceletCord
    var angle: BraceletAngle = .tilt
    var socketCount: Int?
    var mutedSockets = false
    var spreadBeads = false

    var body: some View {
        Canvas { context, size in
            let count = max(beads.count, socketCount ?? 0)
            guard count > 0 else { return }

            let diameter = min(size.width * 0.73, size.height * 0.77 / angle.flattening)
            let height = diameter * angle.flattening
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let ring = CGRect(x: center.x - diameter / 2, y: center.y - height / 2, width: diameter, height: height)
            let ringPath = Path(ellipseIn: ring)
            let cordWidth = max(diameter * 0.019, 1)
            context.stroke(ringPath, with: .color(Color(rgb: 0x945E76).opacity(0.38)), lineWidth: cordWidth * 2)
            context.stroke(ringPath, with: .linearGradient(Gradient(colors: cord.colors),
                                                           startPoint: .init(x: ring.minX, y: ring.minY),
                                                           endPoint: .init(x: ring.maxX, y: ring.maxY)), lineWidth: cordWidth)

            let positions = (0..<count).map { index in
                let theta = Double(index) / Double(count) * 2 * .pi - .pi / 2
                return (index: index, x: center.x + cos(theta) * diameter / 2,
                        y: center.y + sin(theta) * height / 2, depth: sin(theta))
            }.sorted { $0.depth < $1.depth }

            let beadSize = max(4, diameter * min(0.22, 3.65 / CGFloat(count)))
            let beadBySlot = Dictionary(uniqueKeysWithValues: beads.enumerated().map { index, bead in
                let slot = spreadBeads ? index * count / beads.count : index
                return (slot, bead)
            })
            for point in positions {
                let width = beadSize * (angle == .top ? 1 : 0.94 + 0.13 * point.depth)
                let rect = CGRect(x: point.x - width / 2, y: point.y - width / 2, width: width, height: width)
                if let bead = beadBySlot[point.index],
                   let image = Artwork.image(bead.file, folder: bead.artworkFolder) {
                    context.draw(Image(uiImage: image), in: rect)
                } else if mutedSockets {
                    let dot = rect.insetBy(dx: width * 0.31, dy: width * 0.31)
                    context.fill(Path(ellipseIn: dot), with: .color(.white.opacity(0.6)))
                }
            }
        }
        .accessibilityLabel("\(angle.rawValue), \(beads.count) beads")
    }
}

extension Collection {
    subscript(safe index: Index) -> Element? { indices.contains(index) ? self[index] : nil }
}
