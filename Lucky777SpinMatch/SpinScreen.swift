import SwiftUI

struct SpinView: View {
    @EnvironmentObject private var store: GameStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var board: [Bead] = []
    @State private var reels: [[Bead]] = []
    @State private var lit: Int?
    @State private var landed: Set<Int> = []
    @State private var reelSpin: ReelSpin?
    @State private var reelsMoving = false
    @State private var settledReels = 0
    @State private var spinTask: Task<Void, Never>?
    @State private var pendingFruitBoard: FruitBoard?
    @State private var drawUnavailable = false

    let session: SpinSession
    let back: () -> Void
    let settings: () -> Void
    let showResult: (Bracelet) -> Void

    private var spinning: Bool { spinTask != nil }

    var body: some View {
        Group {
            switch session.machine {
            case .fruit:
                FruitSpinCabinet(
                    session: session,
                    board: pendingFruitBoard ?? session.fruitBoard,
                    highlights: pendingFruitBoard == nil ? Set(session.fruitBoard?.highlighted ?? []) : landed,
                    movingLight: lit,
                    spinning: spinning,
                    spinLabel: spinLabel,
                    back: back,
                    settings: settings,
                    spin: startSpin
                )
            case .reels:
                ReelsCabinet(
                    session: session,
                    reels: reels,
                    motion: reelSpin,
                    moving: reelsMoving,
                    settledReels: settledReels,
                    spinning: spinning,
                    spinLabel: spinLabel,
                    back: back,
                    settings: settings,
                    spin: startSpin
                )
            case .snake:
                snakeMachine
            }
        }
        .onAppear(perform: prepareMachine)
        .onDisappear {
            spinTask?.cancel()
        }
        .sheet(isPresented: Binding(get: { session.bonusChoices != nil }, set: { _ in })) {
            if let choices = session.bonusChoices {
                ArcadeSheet(title: "Choose a Bonus Bead") {
                    VStack(spacing: 10) {
                        Text("Swap the middle bead from this round, or keep your original pick.")
                            .foregroundStyle(Palette.muted)
                        ForEach(choices.indices, id: \.self) { index in
                            Button {
                                store.chooseBonusBead(sessionID: session.id, index: index)
                                if reels.indices.contains(1), reels[1].indices.contains(1) {
                                    reels[1][1] = choices[index]
                                }
                            } label: {
                                Label {
                                    Text(choices[index].title)
                                } icon: {
                                    BeadArt(bead: choices[index])
                                        .frame(width: 32, height: 32)
                                        .accessibilityHidden(true)
                                }
                            }
                            .buttonStyle(PrimaryStyle(secondary: true))
                            .accessibilityIdentifier("bonus-bead-\(index)")
                        }
                        Button("Keep Original Bead") {
                            store.chooseBonusBead(sessionID: session.id, index: nil)
                        }
                        .buttonStyle(PrimaryStyle())
                    }
                }
                .presentationDetents([.medium, .large])
                .interactiveDismissDisabled()
            }
        }
        .alert("Couldn't Start This Spin", isPresented: $drawUnavailable) {
            Button("Try Again") {
                prepareMachine()
                startSpin()
            }
            Button("Back to Home", role: .cancel, action: back)
        } message: {
            Text("This machine couldn't load its beads. Tap Try Again to continue this game.")
        }
    }

    private var spinLabel: String {
        if session.isComplete { return "View Bracelet" }
        if spinning { return session.machine == .reels ? "Spinning…" : "Picking Beads…" }
        if session.round == SpinSession.roundCount - 1 { return "Final Spin" }
        return "Spin to Pick"
    }

    private var snakeMachine: some View {
        VStack(spacing: 13) {
            ScreenTitle(title: session.machine.title, subtitle: "Follow the glow along the trail.")
            progress
            lightBoard
                .padding(8)
                .aspectRatio(1.40, contentMode: .fit)
                .modifier(Panel(radius: 24, tint: Color(rgb: 0xACABF0)))
                .accessibilityHidden(true)
            rewards
            Button(action: startSpin) {
                Text("✦  \(spinLabel)  ✦")
            }
            .buttonStyle(PrimaryStyle())
            .disabled(spinning || session.bonusChoices != nil)
            .accessibilityIdentifier("spin")
            Text(session.settings.selected.map(\.title).joined(separator: " · "))
                .font(.system(.caption, design: .rounded, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
        }
    }

    private func prepareMachine() {
        switch session.machine {
        case .fruit:
            store.restoreFruitBoardIfNeeded(sessionID: session.id)
        case .snake:
            if board.isEmpty { board = store.catalog.draw(20, settings: session.settings) }
        case .reels:
            if reels.isEmpty {
                let count = ReelSpin.reelCount
                let beadCount = count * ReelSpin.visibleRows
                let beads = store.catalog.draw(beadCount, settings: session.settings)
                guard beads.count == beadCount else { return }
                reels = (0..<count).map { column in
                    [beads[column], session.lastPick[safe: column] ?? beads[count + column], beads[2 * count + column]]
                }
            }
        }
    }

    private var progress: some View {
        VStack(spacing: 6) {
            HStack {
                Text(session.isComplete ? "All rounds complete" : "Round \(session.round + 1) of \(SpinSession.roundCount)")
                Spacer(minLength: 8)
                Text("\(session.collected.count) / \(SpinSession.goal) beads").monospacedDigit()
                    .accessibilityIdentifier("bead-progress")
            }
            .font(.system(.caption, design: .rounded, weight: .heavy))
            .foregroundStyle(Palette.ink)

            GeometryReader { proxy in
                Capsule().fill(.white.opacity(0.62))
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(LinearGradient(colors: [Color(rgb: 0xF084BC), Palette.rose],
                                                 startPoint: .leading, endPoint: .trailing))
                            .frame(width: proxy.size.width * CGFloat(session.round) / CGFloat(SpinSession.roundCount))
                    }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
        }
        .padding(11)
        .modifier(Panel(radius: 16))
    }

    private func positions(in size: CGSize) -> [CGPoint] {
        let minX = size.width * 0.10
        let maxX = size.width * 0.90
        let minY = size.height * 0.12
        let maxY = size.height * 0.88

        return (0..<20).map { index in
            let row = index / 5
            let column = row.isMultiple(of: 2) ? index % 5 : 4 - index % 5
            return CGPoint(x: minX + (maxX - minX) * CGFloat(column) / 4,
                           y: minY + (maxY - minY) * CGFloat(row) / 3)
        }
    }

    private var lightBoard: some View {
        GeometryReader { proxy in
            let points = positions(in: proxy.size)
            let size = min(proxy.size.width * 0.102, proxy.size.height * 0.154)
            ZStack {
                RoundedRectangle(cornerRadius: 18).fill(Palette.stage)
                trace(points)
                    .stroke(Color(rgb: 0x8766C0).opacity(0.46),
                            style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
                trace(points)
                    .stroke(.white.opacity(0.75), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

                ForEach(points.indices, id: \.self) { index in
                    gemSlot(board[safe: index], active: lit == index || landed.contains(index))
                        .frame(width: size, height: size)
                        .position(points[index])
                }
            }
        }
    }

    private func trace(_ points: [CGPoint]) -> Path {
        var path = Path()
        path.addLines(points)
        return path
    }

    private var rewards: some View {
        VStack(alignment: .leading, spacing: 7) {
            SectionTitle(title: "Latest picks")
            HStack(spacing: 8) {
                ForEach(0..<SpinSession.beadsPerRound, id: \.self) { index in
                    gemSlot(session.lastPick[safe: index], active: false)
                        .frame(height: 48)
                }
            }
        }
        .padding(10)
        .modifier(Panel(radius: 17))
    }

    private func gemSlot(_ bead: Bead?, active: Bool) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9)
                .fill(active ? Color(rgb: 0xFFF2BB) : Color(rgb: 0xFFEEF9))
                .shadow(color: active ? Color(rgb: 0xE59056).opacity(0.85) : .clear, radius: 5)
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(active ? Palette.rose : Palette.gold, lineWidth: active ? 2 : 1)
            if let bead { BeadArt(bead: bead).padding(3) }
            else { Image(systemName: "sparkle").font(.caption).foregroundStyle(Palette.plum.opacity(0.48)).accessibilityHidden(true) }
        }
    }

    private func startSpin() {
        guard spinTask == nil, session.bonusChoices == nil else { return }
        if session.isComplete {
            showResult(session.bracelet())
            return
        }
        guard let current = store.session, current.id == session.id else { return }
        let fruitRound = current.fruitBoard?.nextRound(using: store.catalog, settings: current.settings)
        if current.machine == .fruit, fruitRound == nil {
            drawUnavailable = true
            return
        }
        let picks = fruitRound?.picks ?? store.catalog.draw(SpinSession.beadsPerRound, settings: current.settings)
        guard picks.count == SpinSession.beadsPerRound else {
            drawUnavailable = true
            return
        }
        var nextReelSpin: ReelSpin?
        if current.machine == .reels {
            guard let motion = ReelSpin(reels: reels, picks: picks, catalog: store.catalog,
                                        settings: current.settings) else {
                drawUnavailable = true
                return
            }
            nextReelSpin = motion
        }

        spinTask = Task { @MainActor in
            defer {
                pendingFruitBoard = nil
                reelSpin = nil
                reelsMoving = false
                settledReels = 0
                spinTask = nil
            }
            do {
                try Task.checkCancellation()
                store.playSound(.spinStart)
                switch current.machine {
                case .fruit:
                    if let fruitRound { try await spinFruit(fruitRound) }
                case .reels:
                    if let nextReelSpin { try await spinReels(nextReelSpin) }
                case .snake:
                    try await chaseLights(picks)
                }
                try Task.checkCancellation()
                guard var latest = store.session, latest.id == current.id, latest.round == current.round else { return }
                latest.record(picks)
                latest.fruitBoard = fruitRound
                if latest.machine == .reels, latest.round == SpinSession.reelBonusRound {
                    let choices = store.catalog.bonusChoices(replacing: picks[1], settings: latest.settings)
                    latest.bonusChoices = choices.isEmpty ? nil : choices
                }
                store.session = latest
                pendingFruitBoard = nil
                store.playPick(completed: latest.isComplete)
                if voiceOver {
                    UIAccessibility.post(notification: .announcement,
                                         argument: picks.map(\.title).joined(separator: ", ") + ". \(latest.collected.count) beads collected.")
                }
                if latest.isComplete {
                    try await Task.sleep(for: .milliseconds(reduceMotion ? 180 : 480))
                    showResult(latest.bracelet())
                }
            } catch {
                lit = nil
                landed = []
            }
        }
    }

    private func spinFruit(_ next: FruitBoard) async throws {
        pendingFruitBoard = next
        landed = []
        let stops = next.highlighted
        guard let first = stops.first, let last = stops.last else { return }
        if reduceMotion {
            try await Task.sleep(for: .milliseconds(180))
            landed = Set(stops)
            return
        }

        let slotCount = FruitBoard.slots.count
        let start = ((session.fruitBoard?.highlighted.last ?? slotCount - 1) + 1) % slotCount
        let distanceToFirst = (first - start + slotCount) % slotCount
        let firstStop = slotCount + distanceToFirst
        for step in 0...(firstStop + last - first) {
            let index = (start + step) % slotCount
            lit = index
            let hit = step >= firstStop && stops.contains(index)
            if hit {
                landed.insert(index)
                store.playSound(.spinStop)
            } else if step.isMultiple(of: 3) {
                store.playSound(.lightTick)
            }
            let delay = hit ? 160 : step < slotCount - 5 ? 23 : 42
            try await Task.sleep(for: .milliseconds(delay))
        }
        lit = nil
    }

    private func chaseLights(_ picks: [Bead]) async throws {
        board = store.catalog.draw(20, settings: session.settings)
        guard board.count == 20 else { return }
        landed = []
        let stops = Array((0..<20).shuffled().prefix(picks.count)).sorted()
        for (index, bead) in zip(stops, picks) { board[index] = bead }

        if reduceMotion {
            try await Task.sleep(for: .milliseconds(180))
            landed = Set(stops)
            return
        }

        let first = stops[0]
        for step in 0...(20 + stops[stops.count - 1] - first) {
            let index = (first + step) % 20
            lit = index
            if step >= 20, stops.contains(index) {
                landed.insert(index)
                store.playSound(.spinStop)
            } else if step.isMultiple(of: 3) {
                store.playSound(.lightTick)
            }
            try await Task.sleep(for: .milliseconds(step < 20 ? 25 : 43))
        }
        lit = nil
    }

    private func spinReels(_ motion: ReelSpin) async throws {
        if reduceMotion {
            try await Task.sleep(for: .milliseconds(180))
        } else {
            reelSpin = motion
            // Lay out the full strips at their starting positions before moving them.
            try await Task.sleep(for: .milliseconds(45))
            reelsMoving = true
            store.playSound(.reelRoll)
            defer { store.stopSound(.reelRoll) }
            var previousStop = 0
            for stop in ReelSpin.stopTimes {
                try await Task.sleep(for: .milliseconds(stop - previousStop))
                settledReels += 1
                store.playSound(.spinStop)
                previousStop = stop
            }
        }
        try Task.checkCancellation()
        reels = motion.strips.map { Array($0.prefix(ReelSpin.visibleRows)) }
    }
}
