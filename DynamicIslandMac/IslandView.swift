import SwiftUI
import UniformTypeIdentifiers

/// Rendu Peninsula : fond noir pur #000000, SF Rounded, keyline optionnel.
/// États idle / compact / minimal / expanded / alert selon la spec.
@MainActor
struct IslandView: View {
    @ObservedObject var state: AppState
    @State private var dropTargeted = false

    var body: some View {
        HStack(alignment: .top, spacing: PeninsulaGeometry.minimalGap) {
            mainIsland
            if state.presentation == .minimal,
               let secondary = state.secondaryActivities.first {
                minimalBubble(secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.45, dampingFraction: 0.76),
                   value: state.presentation)
        .animation(.spring(response: 0.45, dampingFraction: 0.76),
                   value: state.islandSize)
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: state.alert)
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: state.hud)
    }

    private var mainWidth: CGFloat {
        state.presentation == .minimal
            ? state.islandSize.width - PeninsulaGeometry.minimalGap
                - PeninsulaGeometry.minimalBubble.width
            : state.islandSize.width
    }

    private var isInvisibleIdleNotch: Bool {
        state.presentation == .idle && state.useNotch && !state.hasPrivacyDot
    }

    private var mainIsland: some View {
        Group {
            switch state.presentation {
            case .idle: idleContent
            case .compact, .minimal:
                if let activity = state.primaryActivity {
                    compactContent(activity)
                } else { idleContent }
            case .expanded:
                if let activity = state.primaryActivity {
                    expandedContent(activity)
                } else { idleContent }
            case .alert:
                if let hud = state.hud {
                    hudContent(hud)
                } else if let alert = state.alert {
                    alertContent(alert)
                } else { idleContent }
            }
        }
        .frame(width: mainWidth, height: state.islandSize.height)
        .background(isInvisibleIdleNotch ? Color.clear : Color.black)
        .clipShape(RoundedRectangle(cornerRadius: state.cornerRadius,
                                    style: .continuous))
        .overlay(alignment: .topTrailing) { privacyDots }
        .overlay(
            RoundedRectangle(cornerRadius: state.cornerRadius, style: .continuous)
                .stroke(dropTargeted ? Color.orange
                        : (state.keylineEnabled && !isInvisibleIdleNotch
                           ? Color.white.opacity(0.18) : Color.clear),
                        lineWidth: dropTargeted ? 2 : 1)
        )
        .shadow(color: isInvisibleIdleNotch ? .clear : .black.opacity(0.45),
                radius: 18, y: 6)
        .contentShape(RoundedRectangle(cornerRadius: state.cornerRadius,
                                       style: .continuous))
        .onHover { hovering in
            if hovering, state.primaryActivity != nil, state.alert == nil {
                state.expanded = true
            } else if !hovering, !state.pinned, !dropTargeted {
                state.expanded = false
            }
        }
        .onTapGesture { state.handleClick() }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.45)
                .onEnded { _ in
                    if state.primaryActivity != nil {
                        state.expanded = true
                        state.pinned = true
                    }
                }
        )
        .gesture(
            DragGesture(minimumDistance: 24)
                .onEnded { value in
                    // Balayage haut ou latéral : replier sans couper l'activité.
                    if value.translation.height < -20
                        || abs(value.translation.width) > 48 {
                        state.collapse()
                    }
                }
        )
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            state.expanded = true
            state.pinned = true
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url {
                        Task { @MainActor in state.shelf.add([url]) }
                    }
                }
            }
            return true
        }
    }

    /// Points de confidentialité prioritaires, toujours dans la zone noire.
    @ViewBuilder
    private var privacyDots: some View {
        if state.hasPrivacyDot, state.presentation != .alert {
            HStack(spacing: 5) {
                if state.microphoneDot {
                    Circle().fill(Color.orange).frame(width: 7, height: 7)
                }
                if state.cameraDot {
                    Circle().fill(Color.green).frame(width: 7, height: 7)
                }
            }
            .padding(.top, state.useNotch ? max(4, state.notchHeight - 14) : 7)
            .padding(.trailing, 12)
        }
    }

    // MARK: Idle

    private var idleContent: some View {
        // Encoche : invisible, épouse la zone matérielle.
        // Sans encoche : pilule noire pure 125 × 37.
        Color.clear
    }

    // MARK: Compact (leading 52,33 / centre / trailing 52,33)

    private func compactContent(_ activity: PeninsulaActivity) -> some View {
        HStack(spacing: 0) {
            leadingView(activity)
                .frame(width: PeninsulaGeometry.compactZoneWidth)
            Spacer(minLength: 0)
            trailingView(activity)
                .frame(width: PeninsulaGeometry.compactZoneWidth)
        }
        .frame(height: PeninsulaGeometry.compact.height)
    }

    @ViewBuilder
    private func leadingView(_ activity: PeninsulaActivity) -> some View {
        if activity.kind == .music {
            artworkView(size: 24)
        } else if activity.kind == .recording {
            PulsingDot(color: .red)
        } else {
            Image(systemName: activity.symbol)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundStyle(activity.accent.color)
        }
    }

    @ViewBuilder
    private func trailingView(_ activity: PeninsulaActivity) -> some View {
        if activity.kind == .music {
            EqualizerBars(active: activity.isDemo || state.music.isPlaying,
                          color: activity.accent.color)
        } else if activity.kind == .voiceMemo || activity.kind == .call {
            WaveformBars(color: activity.accent.color)
        } else {
            Text(activity.trailingText)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(activity.accent.color)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    private func minimalBubble(_ activity: PeninsulaActivity) -> some View {
        ZStack {
            Color.black
            if activity.kind == .music {
                artworkView(size: 24)
            } else {
                Image(systemName: activity.symbol)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(activity.accent.color)
            }
        }
        .frame(width: PeninsulaGeometry.minimalBubble.width,
               height: PeninsulaGeometry.minimalBubble.height)
        .clipShape(Capsule(style: .continuous))
        .overlay(
            Capsule(style: .continuous)
                .stroke(state.keylineEnabled ? Color.white.opacity(0.18) : .clear,
                        lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.45), radius: 14, y: 5)
        .onTapGesture { state.selectedActivityID = activity.id }
    }

    // MARK: Alertes éphémères

    @ViewBuilder
    private func alertContent(_ alert: PeninsulaAlert) -> some View {
        if alert.kind.isSquare {
            VStack(spacing: 12) {
                Image(systemName: alert.symbol)
                    .font(.system(size: 54, weight: .medium, design: .rounded))
                    .foregroundStyle(alert.accent.color)
                VStack(spacing: 2) {
                    Text(alert.title)
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                    if !alert.subtitle.isEmpty {
                        Text(alert.subtitle)
                            .font(.system(size: 13, design: .rounded))
                            .foregroundStyle(.white.opacity(0.65))
                    }
                }
            }
            .padding(.top, state.useNotch ? state.notchHeight : 0)
        } else if alert.kind == .charging || alert.kind == .lowBattery {
            batteryAlert(alert)
        } else if alert.kind == .bluetooth || alert.kind == .airDrop {
            ringAlert(alert)
        } else if alert.kind == .volume || alert.kind == .brightness
                    || alert.kind == .keyboardBrightness {
            levelAlert(alert)
        } else {
            HStack(spacing: 14) {
                Image(systemName: alert.symbol)
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .foregroundStyle(alert.accent.color)
                    .frame(width: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(alert.title)
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white).lineLimit(1)
                    if !alert.subtitle.isEmpty {
                        Text(alert.subtitle)
                            .font(.system(size: 13, design: .rounded))
                            .foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, PeninsulaGeometry.expandedMargin)
            .padding(.top, state.useNotch ? state.notchHeight / 2 : 0)
        }
    }

    /// Spec batterie : "En charge" à gauche, % + icône horizontale à droite,
    /// vert / jaune économie d'énergie / rouge faible.
    private func batteryAlert(_ alert: PeninsulaAlert) -> some View {
        let level = alert.value ?? state.battery.level
        return HStack {
            Text(alert.title)
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
            Spacer()
            HStack(spacing: 8) {
                Text("\(Int((level * 100).rounded())) %")
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(alert.accent.color)
                    .monospacedDigit()
                BatteryGlyph(level: level, color: alert.accent.color)
            }
        }
        .padding(.horizontal, PeninsulaGeometry.expandedMargin)
        .padding(.top, state.useNotch ? state.notchHeight / 2 : 0)
    }

    private func ringAlert(_ alert: PeninsulaAlert) -> some View {
        HStack(spacing: 14) {
            Image(systemName: alert.symbol)
                .font(.system(size: 34, weight: .medium, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(alert.title)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white).lineLimit(1)
                if !alert.subtitle.isEmpty {
                    Text(alert.subtitle)
                        .font(.system(size: 13, design: .rounded))
                        .foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if let value = alert.value {
                ProgressRing(value: value, color: alert.accent.color)
                    .frame(width: 40, height: 40)
            }
        }
        .padding(.horizontal, PeninsulaGeometry.expandedMargin)
        .padding(.top, state.useNotch ? state.notchHeight / 2 : 0)
    }

    private func levelAlert(_ alert: PeninsulaAlert) -> some View {
        HStack(spacing: 14) {
            Image(systemName: alert.symbol)
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundStyle(.white).frame(width: 32)
            LevelBar(value: alert.value ?? 0)
            Text("\(Int(((alert.value ?? 0) * 100).rounded())) %")
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(.white).monospacedDigit()
                .frame(width: 46, alignment: .trailing)
        }
        .padding(.horizontal, PeninsulaGeometry.expandedMargin)
        .padding(.top, state.useNotch ? state.notchHeight / 2 : 0)
    }

    private func hudContent(_ hud: HUDState) -> some View {
        let alert = PeninsulaAlert(
            kind: hud.kind == .volume ? .volume
                : hud.kind == .brightness ? .brightness
                : hud.kind == .keyboardBrightness ? .keyboardBrightness : .charging,
            title: hud.kind == .battery ? "En charge" : "",
            symbol: hudIcon(hud), value: hud.value,
            accent: hud.kind == .battery
                ? (state.battery.lowPowerMode ? .yellow : .green) : .white)
        return Group {
            if hud.kind == .battery {
                batteryAlert(alert)
            } else {
                levelAlert(alert)
            }
        }
    }

    private func hudIcon(_ hud: HUDState) -> String {
        switch hud.kind {
        case .volume:
            return hud.muted || hud.value == 0
                ? "speaker.slash.fill" : "speaker.wave.2.fill"
        case .brightness: return "sun.max.fill"
        case .keyboardBrightness: return "keyboard.fill"
        case .battery: return "bolt.fill"
        }
    }

    // MARK: Étendu 371 × 84...160, radius 44, marges concentriques
    // Zones : leading haut gauche, trailing haut droite, center, bottom.

    private func expandedContent(_ activity: PeninsulaActivity) -> some View {
        VStack(spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                expandedLeading(activity)
                VStack(alignment: .leading, spacing: 2) {
                    Text(activity.title)
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white).lineLimit(1)
                    if !activity.subtitle.isEmpty {
                        Text(activity.subtitle)
                            .font(.system(size: 13, design: .rounded))
                            .foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                expandedTrailing(activity)
            }
            if !activity.centerText.isEmpty {
                Text(activity.centerText)
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            expandedBottom(activity)
        }
        .padding(.horizontal, PeninsulaGeometry.expandedMargin)
        // Sur encoche, le haut épouse l'encoche et le bas se resserre pour
        // rester dans les 160 pt max de la spec.
        .padding(.top, state.useNotch
                 ? state.notchHeight
                 : PeninsulaGeometry.expandedMargin)
        .padding(.bottom, state.useNotch
                 ? 12 : PeninsulaGeometry.expandedMargin)
    }

    @ViewBuilder
    private func expandedLeading(_ activity: PeninsulaActivity) -> some View {
        if activity.kind == .music {
            artworkView(size: 44)
        } else if activity.kind == .recording {
            PulsingDot(color: .red, size: 18)
                .frame(width: 44, height: 44)
        } else {
            Image(systemName: activity.symbol)
                .font(.system(size: 30, weight: .semibold, design: .rounded))
                .foregroundStyle(activity.accent.color)
                .frame(width: 44, height: 44)
        }
    }

    @ViewBuilder
    private func expandedTrailing(_ activity: PeninsulaActivity) -> some View {
        if activity.kind == .music {
            EqualizerBars(active: activity.isDemo || state.music.isPlaying,
                          color: activity.accent.color)
        } else if activity.kind == .voiceMemo || activity.kind == .call {
            WaveformBars(color: activity.accent.color)
        } else if activity.kind == .download || activity.kind == .delivery
                    || activity.kind == .flight, let progress = activity.progress {
            ProgressRing(value: progress, color: activity.accent.color)
                .frame(width: 40, height: 40)
        } else {
            Text(activity.trailingText)
                .font(.system(size: activity.kind == .timer
                              || activity.kind == .stopwatch ? 26 : 17,
                              weight: .semibold, design: .rounded))
                .foregroundStyle(activity.accent.color)
                .monospacedDigit().lineLimit(1)
        }
    }

    @ViewBuilder
    private func expandedBottom(_ activity: PeninsulaActivity) -> some View {
        switch activity.kind {
        case .music where !activity.isDemo:
            VStack(spacing: 8) {
                if let progress = state.music.progress {
                    LevelBar(value: progress, height: 5)
                    HStack {
                        Text(timeLabel(state.music.position))
                        Spacer()
                        Text("-\(timeLabel(max(0, state.music.duration - state.music.position)))")
                    }
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(.white.opacity(0.55)).monospacedDigit()
                }
                HStack(spacing: 34) {
                    controlButton("backward.fill") { state.music.previous() }
                    controlButton(state.music.isPlaying ? "pause.fill" : "play.fill",
                                  size: 26) { state.music.togglePlayPause() }
                    controlButton("forward.fill") { state.music.next() }
                    Image(systemName: "airplayaudio")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
        case .timer where !activity.isDemo:
            HStack(spacing: 12) {
                pillButton(state.timer.isPaused ? "Reprendre" : "Pause",
                           color: .orange) { state.timer.togglePause() }
                pillButton("Annuler", color: .gray) {
                    state.timer.cancel()
                    state.collapse()
                }
                Spacer()
                ForEach([1.0, 5.0, 10.0, 25.0], id: \.self) { minutes in
                    Button("\(Int(minutes)) min") {
                        state.timer.start(minutes: minutes)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Color.white.opacity(0.14), in: Capsule())
                }
            }
        case .stopwatch where !activity.isDemo:
            HStack(spacing: 12) {
                pillButton(state.stopwatch.isRunning ? "Pause" : "Démarrer",
                           color: .orange) { state.stopwatch.toggle() }
                pillButton("Réinitialiser", color: .gray) { state.stopwatch.reset() }
                Spacer()
            }
        case .shelf where !activity.isDemo:
            HStack(spacing: 12) {
                Text(state.shelf.files.map(\.lastPathComponent)
                        .joined(separator: ", "))
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(.white).lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
                Button("AirDrop") { state.shelf.airDrop() }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.blue)
                Button("Finder") { state.shelf.reveal() }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, design: .rounded))
                    .foregroundStyle(.white.opacity(0.85))
                Button("Vider") { state.shelf.clear() }
                    .buttonStyle(.plain)
                    .font(.system(size: 13, design: .rounded))
                    .foregroundStyle(.white.opacity(0.6))
            }
        case .call:
            HStack(spacing: 18) {
                circleButton("phone.down.fill", color: .red) { state.collapse() }
                circleButton("mic.slash.fill", color: .gray) {}
                circleButton("speaker.wave.2.fill", color: .gray) {}
                Spacer()
                Text(activity.isDemo ? "Démo — pas d'API appel publique" : "")
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(.white.opacity(0.45))
            }
        case .recording, .voiceMemo:
            HStack(spacing: 12) {
                WaveformBars(color: .red, count: 18)
                Spacer()
                pillButton("Arrêter", color: .red) {
                    if activity.isDemo {
                        state.toggleDemoActivity(activity.kind)
                    }
                    state.collapse()
                }
            }
        default:
            if let progress = activity.progress {
                LevelBar(value: progress, height: 6, color: activity.accent.color)
            } else if activity.isDemo {
                Text("État de démonstration — menu Peninsula pour le retirer")
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(.white.opacity(0.45))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func controlButton(_ icon: String, size: CGFloat = 20,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
    }

    private func pillButton(_ title: String, color: Color,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, 16).padding(.vertical, 7)
                .background(color.opacity(0.85), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func circleButton(_ icon: String, color: Color,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(color, in: Circle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func artworkView(size: CGFloat) -> some View {
        if let artwork = state.music.artwork, state.primaryActivity?.isDemo != true {
            Image(nsImage: artwork)
                .resizable().aspectRatio(contentMode: .fill)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(
                    cornerRadius: max(6, PeninsulaGeometry.expandedInnerRadius
                                      * size / 44), style: .continuous))
        } else {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(LinearGradient(colors: [.purple, .pink, .orange],
                                     startPoint: .topLeading,
                                     endPoint: .bottomTrailing))
                .frame(width: size, height: size)
                .overlay(
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.42, weight: .semibold))
                        .foregroundStyle(.white)
                )
        }
    }

    private func timeLabel(_ seconds: Double) -> String {
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

// MARK: - Composants

struct BatteryGlyph: View {
    var level: Double
    var color: Color
    var body: some View {
        HStack(spacing: 1.5) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .stroke(Color.white.opacity(0.45), lineWidth: 1)
                    .frame(width: 30, height: 14)
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(color)
                    .frame(width: max(3, 26 * CGFloat(min(max(level, 0), 1))),
                           height: 10)
                    .padding(.leading, 2)
            }
            Capsule().fill(Color.white.opacity(0.45))
                .frame(width: 2.5, height: 6)
        }
    }
}

struct ProgressRing: View {
    var value: Double
    var color: Color
    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.2), lineWidth: 4)
            Circle()
                .trim(from: 0, to: CGFloat(min(max(value, 0), 1)))
                .stroke(color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(Int((value * 100).rounded()))")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white).monospacedDigit()
        }
    }
}

struct LevelBar: View {
    var value: Double
    var height: CGFloat = 7
    var color: Color = .white
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.25))
                Capsule().fill(color)
                    .frame(width: geo.size.width
                           * CGFloat(min(max(value, 0), 1)))
            }
        }
        .frame(height: height)
    }
}

struct PulsingDot: View {
    var color: Color
    var size: CGFloat = 12
    @State private var dimmed = false
    var body: some View {
        Circle().fill(color)
            .frame(width: size, height: size)
            .opacity(dimmed ? 0.3 : 1)
            .animation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true),
                       value: dimmed)
            .onAppear { dimmed = true }
    }
}

struct EqualizerBars: View {
    var active: Bool
    var color: Color = .green
    @State private var phase = false
    var body: some View {
        HStack(alignment: .bottom, spacing: 2.5) {
            ForEach(0..<4, id: \.self) { index in
                Capsule()
                    .fill(color)
                    .frame(width: 3,
                           height: active
                               ? (phase ? [14, 8, 16, 10][index]
                                  : [7, 15, 9, 14][index]) : 5)
            }
        }
        .frame(height: 16, alignment: .bottom)
        .animation(active
                   ? .easeInOut(duration: 0.45).repeatForever(autoreverses: true)
                   : .default, value: phase)
        .onAppear { phase = true }
    }
}

struct WaveformBars: View {
    var color: Color
    var count: Int = 7
    @State private var phase = false
    var body: some View {
        HStack(alignment: .center, spacing: 2.5) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(color)
                    .frame(width: 3,
                           height: phase
                               ? CGFloat(6 + (index * 5) % 14)
                               : CGFloat(16 - (index * 3) % 11))
            }
        }
        .frame(height: 18)
        .animation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true),
                   value: phase)
        .onAppear { phase = true }
    }
}
