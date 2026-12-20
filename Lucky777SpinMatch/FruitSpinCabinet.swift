import SwiftUI

struct FruitSpinCabinet: View {
    let session: SpinSession
    let board: FruitBoard?
    let highlights: Set<Int>
    let movingLight: Int?
    let spinning: Bool
    let spinLabel: String
    let back: () -> Void
    let settings: () -> Void
    let spin: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let artSize = CGSize(width: 576, height: 1248)
    private static let window = CGRect(x: 89, y: 329, width: 398, height: 514)
    private static let slotGap = CGSize(width: 6, height: 8)
    private static let trayCenters: [CGFloat] = [189, 288, 387]
    private static let plum = Color(rgb: 0x63265F)
    private static let peach = Color(rgb: 0xFFB58B)
    private static let gold = Color(rgb: 0xFFCE7E)
    private static let exampleBeads: [Bead] = {
        let side = ["pink_pearl", "pink_spoke_wheel", "cherry_blossom", "pale_pink_heart", "rose", "ivory_button"]
        let ring = ["pink_pearl"] + side + ["blush_bow"] + Array(side.reversed())
        return ring.map { Bead(theme: .sweet, file: "sweet_pink_\($0)") }
    }()

    private static let backArt: UIImage? = {
        guard let image = Artwork.image("fruit_spin_button_back")?.cgImage,
              let cropped = image.cropping(to: CGRect(x: 37, y: 343, width: 505, height: 527)) else { return nil }
        return UIImage(cgImage: cropped)
    }()

    private var slotSize: CGSize {
        CGSize(width: (Self.window.width - CGFloat(FruitBoard.columnCount - 1) * Self.slotGap.width) / CGFloat(FruitBoard.columnCount),
               height: (Self.window.height - CGFloat(FruitBoard.rowCount - 1) * Self.slotGap.height) / CGFloat(FruitBoard.rowCount))
    }

    var body: some View {
        CabinetCanvas(artSize: Self.artSize) {
            backdrop
            navigation
            progress
            braceletStage
            slots
            rewardTray
            controls
        }
    }

    private var backdrop: some View {
        Group {
            if let image = Artwork.image("fruit_spin_machine_background", fileExtension: "jpg") {
                Image(uiImage: image).resizable()
            } else {
                LinearGradient(colors: [Self.plum, Color(rgb: 0xD779B3)], startPoint: .top, endPoint: .bottom)
                    .overlay(alignment: .top) {
                        Text("FRUIT SPIN")
                            .font(.system(size: 52, weight: .black, design: .rounded))
                            .foregroundStyle(Palette.cream)
                            .cabinetPosition(CGRect(x: 113, y: 76, width: 350, height: 88))
                    }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Fruit Spin")
        .accessibilityAddTraits(.isHeader)
        .allowsHitTesting(false)
    }

    private var navigation: some View {
        Group {
            Button(action: back) {
                Group {
                    if let image = Self.backArt {
                        Image(uiImage: image).resizable().scaledToFit()
                    } else {
                        Image(systemName: "arrow.left.circle.fill")
                            .resizable()
                            .scaledToFit()
                            .foregroundStyle(Palette.cream, Self.plum)
                    }
                }
                .frame(width: 60, height: 60)
                .frame(width: 80, height: 80)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("Back")
            .cabinetPosition(CGRect(x: 9, y: 90, width: 80, height: 80))

            Button(action: settings) {
                Art(name: "fruit_spin_button_settings")
                    .frame(width: 60, height: 60)
                    .frame(width: 80, height: 80)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("Settings")
            .cabinetPosition(CGRect(x: 487, y: 90, width: 80, height: 80))
        }
    }

    private var progress: some View {
        let round = min(session.round + 1, SpinSession.roundCount)
        let fraction = CGFloat(session.round) / CGFloat(SpinSession.roundCount)
        let railWidth: CGFloat = 412

        return Group {
            counter("Round \(round) of \(SpinSession.roundCount)")
                .cabinetPosition(CGRect(x: 82, y: 201, width: 197, height: 44))

            counter("\(session.collected.count) / \(SpinSession.goal) beads")
                .accessibilityIdentifier("bead-progress")
                .cabinetPosition(CGRect(x: 297, y: 201, width: 197, height: 44))

            Capsule()
                .fill(Self.plum)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(LinearGradient(colors: [Palette.cream, Self.gold, Color(rgb: 0xF58949)],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(width: (railWidth - 4) * fraction)
                        .padding(2)
                }
                .overlay { Capsule().strokeBorder(Self.gold, lineWidth: 1.5) }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.24), value: session.round)
                .accessibilityHidden(true)
                .cabinetPosition(CGRect(x: 82, y: 257, width: railWidth, height: 22))
        }
    }

    private func counter(_ title: String) -> some View {
        Text(title)
            .textCase(.uppercase)
            .font(.system(size: 21, weight: .heavy, design: .rounded).monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .foregroundStyle(Palette.cream)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                RoundedRectangle(cornerRadius: 15)
                    .fill(LinearGradient(colors: [Self.plum, Color(rgb: 0x924A91)], startPoint: .top, endPoint: .bottom))
                    .strokeBorder(Self.peach, lineWidth: 2)
            }
    }

    private var braceletStage: some View {
        let stage = Self.window.insetBy(dx: slotSize.width + Self.slotGap.width,
                                       dy: slotSize.height + Self.slotGap.height)
        let shape = RoundedRectangle(cornerRadius: 14)
        let centerX = stage.width / 2
        let showingExample = session.collected.isEmpty

        return ZStack(alignment: .topLeading) {
            shape.fill(
                RadialGradient(colors: [Color(rgb: 0xFFC2A7).opacity(0.54), Color(rgb: 0x792A62).opacity(0.36)],
                               center: .init(x: 0.5, y: 0.6), startRadius: 5, endRadius: stage.width * 0.7)
            )
            Art(name: "home_decor_sparkle")
                .frame(width: 14, height: 14)
                .position(x: stage.width * 0.18, y: stage.height * 0.22)
            Art(name: "home_decor_sparkle")
                .frame(width: 10, height: 10)
                .position(x: stage.width * 0.82, y: stage.height * 0.29)
            Art(name: "home_hero_display_stand")
                .frame(width: stage.width * 1.16)
                .opacity(0.59)
                .position(x: centerX, y: stage.height * 0.94)
            BraceletRendering(beads: showingExample ? Self.exampleBeads : session.collected,
                              cord: session.settings.cord, angle: .top,
                              socketCount: showingExample ? nil : SpinSession.goal,
                              mutedSockets: !showingExample, spreadBeads: true)
                .frame(width: stage.width * 1.07, height: stage.height * 0.84)
                .compositingGroup()
                .shadow(color: Self.plum.opacity(0.44), radius: 7, x: 0, y: 5)
                .position(x: centerX, y: stage.height * 0.50)
            shape.strokeBorder(Palette.frame, lineWidth: 3)
        }
        .clipShape(shape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(showingExample ? "Bracelet example" : "Bracelet preview")
        .accessibilityValue(showingExample ? "\(session.settings.cord.title) cord" :
                            "\(session.collected.count) beads collected, \(session.settings.cord.title) cord")
        .allowsHitTesting(false)
        .cabinetPosition(stage)
    }

    private var slots: some View {
        let size = slotSize
        return ForEach(FruitBoard.slots.indices, id: \.self) { index in
            let slot = FruitBoard.slots[index]
            let active = movingLight == index || highlights.contains(index)
            FruitCabinetSlot(bead: board?.beads[safe: index], selected: active)
                .cabinetPosition(CGRect(x: Self.window.minX + CGFloat(slot.column) * (size.width + Self.slotGap.width),
                                        y: Self.window.minY + CGFloat(slot.row) * (size.height + Self.slotGap.height),
                                        width: size.width, height: size.height))
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private var rewardTray: some View {
        Group {
            Text("LAST PICK")
                .font(.system(size: 19, weight: .heavy, design: .rounded))
                .tracking(1.3)
                .foregroundStyle(Palette.cream)
                .shadow(color: Self.plum, radius: 1, y: 2)
                .cabinetPosition(CGRect(x: 142, y: 895, width: 292, height: 32))

            ForEach(Self.trayCenters.indices, id: \.self) { column in
                Group {
                    if let bead = session.lastPick[safe: column] {
                        BeadArt(bead: bead)
                    } else {
                        Image(systemName: "sparkle")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(Self.plum.opacity(0.55))
                    }
                }
                .cabinetPosition(CGRect(x: Self.trayCenters[column] - 30, y: 936, width: 60, height: 60))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Last pick")
        .accessibilityValue(session.lastPick.isEmpty ? "No beads yet" : session.lastPick.map(\.title).joined(separator: ", "))
        .accessibilityIdentifier("fruit-last-pick")
        .allowsHitTesting(false)
    }

    private var controls: some View {
        let names = session.settings.selected.map(\.title).joined(separator: " · ")
        let label = session.settings.selected.count == 1 ? "Active theme" : "Active themes"

        return Group {
            Button(action: spin) {
                Text("✦  \(spinLabel)  ✦")
                    .textCase(.uppercase)
                    .font(.system(size: 31, weight: .heavy, design: .rounded))
                    .foregroundStyle(Palette.cream)
                    .shadow(color: Self.plum.opacity(0.72), radius: 1, y: 2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .padding(.horizontal, 18)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(CabinetSpinButtonStyle())
            .accessibilityLabel(spinLabel)
            .accessibilityIdentifier("spin")
            .disabled(spinning)
            .cabinetPosition(CGRect(x: 83, y: 1045, width: 410, height: 82))

            Text("\(label) · \(names)")
                .textCase(.uppercase)
                .font(.system(size: 16, weight: .heavy, design: .rounded))
                .tracking(1.2)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.72)
                .foregroundStyle(Palette.cream)
                .shadow(color: Self.plum, radius: 1, y: 1)
                .cabinetPosition(CGRect(x: 66, y: 1125, width: 444, height: 35))
        }
    }
}

private struct FruitCabinetSlot: View {
    let bead: Bead?
    let selected: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 11)
        ZStack {
            shape
                .fill(LinearGradient(colors: [Color(rgb: 0xA64C41), Color(rgb: 0xFFE5A9), Color(rgb: 0xD98D52)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            shape.inset(by: 4)
                .fill(LinearGradient(colors: selected ? [Color(rgb: 0xFFFBE1), Color(rgb: 0xFFD263)]
                                     : [Color(rgb: 0xFFEFDA), Color(rgb: 0xF0B8AC)],
                                     startPoint: .top, endPoint: .bottom))
                .strokeBorder(Color(rgb: 0xB67455), lineWidth: 1.3)
            if let bead {
                BeadArt(bead: bead)
                    .padding(5)
                    .shadow(color: Color(rgb: 0x703227).opacity(0.28), radius: 2, y: 3)
            }
            shape.strokeBorder(selected ? Color(rgb: 0xFFF4AE) : Color(rgb: 0xFFE3A2), lineWidth: selected ? 4 : 2)
        }
        .shadow(color: selected ? Color(rgb: 0xFFCC61).opacity(0.94) : Color(rgb: 0x54163D).opacity(0.62),
                radius: selected ? 8 : 2, y: selected ? 0 : 2)
    }
}
