import SwiftUI

struct ReelsCabinet: View {
    let session: SpinSession
    let reels: [[Bead]]
    let motion: ReelSpin?
    let moving: Bool
    let settledReels: Int
    let spinning: Bool
    let spinLabel: String
    let back: () -> Void
    let settings: () -> Void
    let spin: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let artSize = CGSize(width: 576, height: 1248)
    private static let reelCenters: [CGFloat] = [146, 288, 430]
    private static let trayCenters: [CGFloat] = [190, 288, 386]
    private static let darkPlum = Color(rgb: 0x541D44)

    var body: some View {
        CabinetCanvas(artSize: Self.artSize) {
            backdrop
            marquee
            progress
            reelWindow
            rewardTray
            controls
        }
    }

    private var backdrop: some View {
        Group {
            if let image = Artwork.image("777bg", fileExtension: "jpg") {
                Image(uiImage: image).resizable()
            } else {
                LinearGradient(colors: [Palette.plum, Color(rgb: 0xC56DAB)], startPoint: .top, endPoint: .bottom)
            }
        }
        .accessibilityHidden(true)
    }

    private var marquee: some View {
        Group {
            HStack(spacing: 8) {
                Art(name: "home_logo_777")
                    .frame(width: 188, height: 87)
                Text("SPIN")
                    .font(.system(size: 52, weight: .black, design: .rounded))
                    .foregroundStyle(
                        LinearGradient(colors: [Palette.cream, Color(rgb: 0xFFD28F)], startPoint: .top, endPoint: .bottom)
                    )
                    .shadow(color: Self.darkPlum, radius: 1, y: 4)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("777 Spin")
            .accessibilityAddTraits(.isHeader)
            .cabinetPosition(CGRect(x: 118, y: 72, width: 340, height: 94))

            marqueeButton(label: "Back", action: back) {
                Art(name: "home_button_round_base").overlay {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 22, weight: .heavy))
                        .foregroundStyle(Palette.cream)
                        .shadow(color: Self.darkPlum.opacity(0.65), radius: 1, y: 1)
                        .accessibilityHidden(true)
                }
            }
            .cabinetPosition(CGRect(x: 9, y: 82, width: 80, height: 80))

            marqueeButton(label: "Settings", action: settings) {
                Art(name: "home_button_settings")
            }
            .cabinetPosition(CGRect(x: 487, y: 82, width: 80, height: 80))
        }
    }

    private func marqueeButton<Label: View>(label: String, action: @escaping () -> Void,
                                            @ViewBuilder artwork: () -> Label) -> some View {
        Button(action: action) {
            artwork()
                .frame(width: 60, height: 60)
                .frame(width: 80, height: 80)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }

    private var progress: some View {
        let round = min(session.round + 1, SpinSession.roundCount)
        let fraction = CGFloat(session.round) / CGFloat(SpinSession.roundCount)
        let railWidth: CGFloat = 398

        return Group {
            counter("Round \(round) of \(SpinSession.roundCount)")
                .cabinetPosition(CGRect(x: 88, y: 204, width: 189, height: 37))
            counter("\(session.collected.count) / \(SpinSession.goal) beads")
                .accessibilityIdentifier("bead-progress")
                .cabinetPosition(CGRect(x: 307, y: 204, width: 186, height: 37))

            Capsule()
                .fill(Self.darkPlum.opacity(0.9))
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(LinearGradient(colors: [Color(rgb: 0xFFD4E9), Color(rgb: 0xF568B0), Palette.rose],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(width: railWidth * fraction)
                }
                .overlay { Capsule().strokeBorder(Palette.gold.opacity(0.72), lineWidth: 1.4) }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: session.round)
                .accessibilityHidden(true)
                .cabinetPosition(CGRect(x: 89, y: 259, width: railWidth, height: 22))
        }
    }

    private func counter(_ title: String) -> some View {
        Text(title)
            .textCase(.uppercase)
            .font(.system(size: 21, weight: .heavy, design: .rounded).monospacedDigit())
            .foregroundStyle(Self.darkPlum)
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .padding(.horizontal, 5)
    }

    private var reelWindow: some View {
        ForEach(Self.reelCenters.indices, id: \.self) { column in
            let center = Self.reelCenters[column]
            let strip = motion?.strips[column] ?? reels[safe: column] ?? []
            let selected = column < settledReels || (!spinning && session.round > 0)

            if selected {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(rgb: 0xFFE3A1).opacity(0.18))
                    .strokeBorder(Color(rgb: 0xFFF0AC).opacity(0.92), lineWidth: 2)
                    .shadow(color: Color(rgb: 0xFFAA60).opacity(0.55), radius: 5)
                    .cabinetPosition(CGRect(x: center - 60, y: 517, width: 120, height: 126))
            }

            let rowHeight: CGFloat = 150
            let travel = max(0, strip.count - ReelSpin.visibleRows)
            let duration = Double(ReelSpin.stopTimes[column]) / 1000

            VStack(spacing: 0) {
                ForEach(strip.indices, id: \.self) { row in
                    reelRow(bead: strip[row], position: row % ReelSpin.visibleRows, rowHeight: rowHeight)
                }
            }
            .offset(y: moving ? 0 : -CGFloat(travel) * rowHeight)
            .animation(.timingCurve(0.18, 0.54, 0.40, 1, duration: duration), value: moving)
            .frame(width: 126, height: 3 * rowHeight, alignment: .top)
            .clipped()
            .position(x: center, y: 580)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func reelRow(bead: Bead, position: Int, rowHeight: CGFloat) -> some View {
        let isTop = position == 0
        let isBottom = position == 2
        let horizontalScale: CGFloat = isTop ? 0.76 : (isBottom ? 0.86 : 1.0)
        let verticalScale: CGFloat = isTop ? 0.78 : (isBottom ? 0.84 : 1.0)
        let tilt: Double = isTop ? 25 : (isBottom ? -18 : 0)
        let anchor: UnitPoint = isTop ? .bottom : (isBottom ? .top : .center)

        return ZStack {
            BeadArt(bead: bead)
                .frame(width: 120, height: 120)
                .scaleEffect(x: horizontalScale, y: verticalScale, anchor: anchor)
                .rotation3DEffect(.degrees(tilt), axis: (x: 1, y: 0, z: 0), anchor: anchor, perspective: 0.42)
                .shadow(color: Color(rgb: 0x6E302D).opacity(isTop ? 0.22 : 0.30),
                        radius: isTop ? 5 : 7, y: isTop ? 5 : 8)
                .shadow(color: Self.darkPlum.opacity(isTop || isBottom ? 0.16 : 0.08),
                        radius: isTop || isBottom ? 11 : 7, y: isTop ? 8 : 6)

            if isTop {
                LinearGradient(colors: [Self.darkPlum.opacity(0.25), .clear, .white.opacity(0.08)],
                               startPoint: .top, endPoint: .bottom)
                    .allowsHitTesting(false)
            } else if isBottom {
                LinearGradient(colors: [Self.darkPlum.opacity(0.13), .clear, Self.darkPlum.opacity(0.16)],
                               startPoint: .top, endPoint: .bottom)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: 126, height: rowHeight)
        .clipped()
    }

    private var rewardTray: some View {
        Group {
            Text("Last Pick")
                .textCase(.uppercase)
                .font(.system(size: 19, weight: .heavy, design: .rounded))
                .tracking(1.4)
                .foregroundStyle(Palette.cream)
                .shadow(color: Self.darkPlum, radius: 1, y: 2)
                .cabinetPosition(CGRect(x: 142, y: 852, width: 292, height: 32))

            ForEach(Self.trayCenters.indices, id: \.self) { column in
                Group {
                    if let bead = session.lastPick[safe: column] {
                        BeadArt(bead: bead)
                    } else {
                        Image(systemName: "sparkle")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(Self.darkPlum.opacity(0.51))
                    }
                }
                .cabinetPosition(CGRect(x: Self.trayCenters[column] - 31, y: 894, width: 62, height: 62))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Last Pick")
        .accessibilityValue(session.lastPick.isEmpty ? "No beads yet" : session.lastPick.map(\.title).joined(separator: ", "))
        .accessibilityIdentifier("reels-last-pick")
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
                    .shadow(color: Self.darkPlum.opacity(0.72), radius: 1, y: 2)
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
            .cabinetPosition(CGRect(x: 75, y: 998, width: 426, height: 82))

            Text("\(label) · \(names)")
                .textCase(.uppercase)
                .font(.system(size: 16, weight: .heavy, design: .rounded))
                .tracking(1.2)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.72)
                .foregroundStyle(Palette.cream)
                .shadow(color: Self.darkPlum, radius: 1, y: 1)
                .cabinetPosition(CGRect(x: 67, y: 1077, width: 442, height: 34))
        }
    }
}
