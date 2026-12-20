import SwiftUI

struct ArcadeHome: View {
    @EnvironmentObject private var store: GameStore
    @Environment(\.dynamicTypeSize) private var typeSize
    var compact: Bool
    let start: (Machine) -> Void
    let showThemes: () -> Void

    var body: some View {
        VStack(spacing: compact ? 7 : 9) {
            hero
            quickPlay
            if typeSize.isAccessibilitySize {
                VStack(spacing: 10) {
                    SectionTitle(title: "Choose a spin machine")
                    ForEach(Machine.allCases, content: machineCard)
                }
            } else {
                SectionTitle(title: "Choose a spin machine")
                HStack(alignment: .top, spacing: 9) {
                    ForEach(Machine.allCases, content: machineCard)
                }
            }
            featured
        }
    }

    private var hero: some View {
        VStack(spacing: 0) {
            VStack(spacing: -2) {
                Art(name: "home_logo_lucky").frame(height: compact ? 33 : 37)
                Art(name: "home_logo_777").frame(height: compact ? 49 : 57)
                Art(name: "home_logo_ribbon_blank")
                    .frame(height: compact ? 35 : 40)
                    .overlay(alignment: .top) {
                        Text("Spin & Shine")
                            .font(.system(size: compact ? 20 : 24, weight: .bold, design: .serif).italic())
                            .foregroundStyle(Palette.cream)
                            .shadow(color: Palette.rose, radius: 1, y: 1)
                            .padding(.top, 4)
                    }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Lucky 777 Spin & Shine")
            .accessibilityAddTraits(.isHeader)

            ZStack {
                Ellipse().fill(.white.opacity(0.33)).frame(width: 210, height: 70).blur(radius: 32)
                Art(name: "home_hero_display_stand").frame(width: compact ? 214 : 246)
                    .offset(y: compact ? 26 : 28)
                Art(name: "home_hero_bracelet").frame(width: compact ? 128 : 150)
                    .offset(y: compact ? 15 : 14)
                HStack {
                    Art(name: "home_decor_sparkle").frame(width: 19).rotationEffect(.degrees(10)).offset(y: -10)
                    Spacer()
                    Art(name: "home_decor_sparkle").frame(width: 22).rotationEffect(.degrees(-12)).offset(y: -30)
                }
                .padding(.horizontal, 26)
            }
            .frame(height: compact ? 143 : 175)
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity)
    }

    private var quickPlay: some View {
        VStack(spacing: 5) {
            Button { start(.fruit) } label: {
                Text("✦  QUICK PLAY  ✦").accessibilityLabel("Quick Play")
            }
            .buttonStyle(PrimaryStyle())
            .accessibilityIdentifier("quick-play")

            let names = store.settings.selected.map(\.title).joined(separator: " + ")
            Text("\(names) · 7 rounds")
                .font(.system(.caption, design: .rounded, weight: .bold))
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 18)
    }

    private func machineCard(_ machine: Machine) -> some View {
        Button { start(machine) } label: {
            VStack(spacing: 3) {
                Art(name: machine.image)
                    .frame(height: compact ? 69 : 80)
                    .frame(maxWidth: .infinity)
                Text(machine.title)
                    .font(.system(.subheadline, design: .rounded, weight: .heavy))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Palette.ink)
                Text(machine.subtitle)
                    .font(.system(.caption2, design: .rounded, weight: .semibold))
                    .foregroundStyle(Palette.muted)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 3)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .modifier(Panel(radius: 17))
        }
        .buttonStyle(PressStyle())
        .accessibilityIdentifier("machine-\(machine.rawValue)")
    }

    private var featured: some View {
        let theme = Theme.zodiac
        return Button(action: showThemes) {
            HStack(spacing: 11) {
                BeadArt(bead: Bead(theme: theme, file: theme.featureFiles[0]))
                    .frame(width: 45, height: 47)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(theme.title)
                        .font(.system(.subheadline, design: .rounded, weight: .heavy))
                        .foregroundStyle(Palette.ink)
                    Text(theme.subtitle)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Palette.muted)
                }
                Spacer(minLength: 3)
                Image(systemName: "chevron.right").font(.caption.weight(.heavy)).foregroundStyle(Palette.rose)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .modifier(Panel(radius: 17, tint: Color(rgb: 0xFCD9EC)))
        }
        .buttonStyle(PressStyle())
    }
}

struct ThemeView: View {
    @EnvironmentObject private var store: GameStore
    @Environment(\.dynamicTypeSize) private var typeSize
    let done: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            ScreenTitle(title: "Themes", subtitle: "Choose bead collections for your next bracelet.")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top),
                                     count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 11) {
                ForEach(Theme.allCases.filter { !(store.catalog.pools[$0] ?? []).isEmpty }) { theme in
                    themeCard(theme)
                }
            }
            BraceletCordPicker(selection: $store.settings.cord)
                .padding(12)
                .modifier(Panel(radius: 17))
            Button("Use Selected Themes", action: done).buttonStyle(PrimaryStyle())
        }
    }

    private func themeCard(_ theme: Theme) -> some View {
        let selected = store.settings.selected.contains(theme)
        let assets = theme.featureFiles.map { Bead(theme: theme, file: $0) }
        return Button { store.toggleTheme(theme) } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: -3) {
                    ForEach(Array(assets.enumerated()), id: \.offset) { index, bead in
                        BeadArt(bead: bead)
                            .frame(width: index == 0 ? 41 : 33, height: 45)
                            .rotationEffect(.degrees(index == 0 ? -9 : 7))
                    }
                }
                .accessibilityHidden(true)
                Text(theme.title).font(.system(.subheadline, design: .rounded, weight: .heavy))
                Text(theme.subtitle).font(.caption.weight(.medium)).foregroundStyle(Palette.muted)
            }
            .foregroundStyle(Palette.ink)
            .padding(11)
            .frame(maxWidth: .infinity, minHeight: 111, alignment: .topLeading)
            .modifier(Panel(radius: 17, tint: Color(rgb: theme.accent)))
            .overlay(alignment: .topTrailing) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(selected ? Palette.rose : Palette.plum.opacity(0.47))
                    .padding(9)
                    .accessibilityHidden(true)
            }
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: 17)
                        .strokeBorder(Palette.rose.opacity(0.68), lineWidth: 2)
                        .allowsHitTesting(false)
                }
            }
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("theme-\(theme.rawValue)")
    }
}

struct MixView: View {
    @EnvironmentObject private var store: GameStore
    @State private var weights: [Theme: Int]?
    @State private var layout: BraceletLayout?
    let done: () -> Void

    private var draft: GameSettings {
        var settings = store.settings
        settings.weights = weights ?? settings.weights
        settings.layout = layout ?? settings.layout
        return settings
    }

    var body: some View {
        VStack(spacing: 15) {
            ScreenTitle(title: "Mix & Match", subtitle: "Set the draw chances and bead order for your next bracelet.")
            VStack(spacing: 8) {
                SectionTitle(title: "Bead Mix")
                Text("The sliders set relative weights. With all weights at zero, the selected themes have equal chances.")
                    .font(.caption)
                    .foregroundStyle(Palette.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ForEach(draft.selected) { theme in
                    mixRow(theme)
                }
            }
            BraceletLayoutPicker(selection: Binding(get: { draft.layout }, set: { layout = $0 }))
                .padding(12)
                .modifier(Panel(radius: 17))
            Button("Save Mix & Layout") {
                store.settings = draft
                done()
            }
            .buttonStyle(PrimaryStyle())
        }
    }

    private func mixRow(_ theme: Theme) -> some View {
        let share = draft.shares[theme, default: 0]
        let weight = Binding<Double>(
            get: { Double(draft.weight(for: theme)) },
            set: {
                var updated = draft.weights
                updated[theme] = Int($0)
                weights = updated
            }
        )
        return HStack(spacing: 12) {
            BeadArt(bead: Bead(theme: theme, file: theme.featureFiles[0]))
                .frame(width: 41, height: 43)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                HStack {
                    Text(theme.title).font(.subheadline.weight(.bold))
                    Spacer()
                    Text("\(share)% chance")
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(Palette.rose)
                }
                Slider(value: weight, in: 0...100, step: 1)
                    .accessibilityLabel("\(theme.title) weight")
                    .accessibilityValue("\(share) percent draw chance")
                    .disabled(store.settings.selected.count == 1)
            }
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .modifier(Panel(radius: 16))
    }
}

struct BraceletLayoutPicker: View {
    @Binding var selection: BraceletLayout

    var body: some View {
        VStack(spacing: 4) {
            SectionTitle(title: "Bracelet Order")
            Picker("Bracelet Order", selection: $selection) {
                ForEach(BraceletLayout.allCases) { layout in
                    Text(layout.title).tag(layout)
                }
            }
            .pickerStyle(.menu)
            .tint(Palette.rose)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .accessibilityIdentifier("bracelet-layout")
        }
    }
}
