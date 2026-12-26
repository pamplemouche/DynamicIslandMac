import AppKit
import Combine
import Foundation

enum IslandMode: String, CaseIterable {
    case auto, notch, pill
    var label: String {
        switch self {
        case .auto: return "Automatique"
        case .notch: return "Encoche"
        case .pill: return "Pilule (défaut)"
        }
    }
}

enum HUDKind: Sendable { case volume, brightness, battery, keyboardBrightness }

struct HUDState: Equatable, Sendable {
    var kind: HUDKind
    var value: Double // 0...1
    var muted: Bool = false
}

@MainActor
final class AppState: ObservableObject {
    @Published var mode: IslandMode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: "mode") }
    }
    @Published var keylineEnabled: Bool {
        didSet { UserDefaults.standard.set(keylineEnabled, forKey: "keyline") }
    }
    @Published var expanded = false
    /// Alias historique du build #1 (NotchView/isExpanded).
    var isExpanded: Bool {
        get { expanded }
        set { expanded = newValue }
    }
    @Published var pinned = false
    @Published var hud: HUDState?
    @Published var alert: PeninsulaAlert?
    @Published var demoActivities: [PeninsulaActivity] = []
    @Published var selectedActivityID: String?
    @Published var forceMicrophoneDot = false
    @Published var forceCameraDot = false
    @Published var hasNotch = false
    @Published var notchWidth: CGFloat = 200
    @Published var notchHeight: CGFloat = 32

    let music = MusicMonitor()
    let battery = BatteryMonitor()
    let calendar = CalendarMonitor()
    let timer = TimerEngine()
    let stopwatch = StopwatchEngine()
    let shelf = ShelfStore()
    let privacy = PrivacyMonitor()
    private let systemHUD = SystemHUDMonitor()
    private let bluetooth = BluetoothMonitor()
    private let network = NetworkMonitor()
    private var hudTask: Task<Void, Never>?
    private var alertTask: Task<Void, Never>?
    private var cancellables: Set<AnyCancellable> = []
    private var lockObservers: [NSObjectProtocol] = []

    init() {
        // Pilule par défaut pour Noam, même sur un Mac à encoche détectée.
        // Un choix explicite Auto/Encoche/Pilule reste ensuite persisté.
        mode = IslandMode(rawValue: UserDefaults.standard.string(forKey: "mode") ?? IslandMode.pill.rawValue) ?? .pill
        keylineEnabled = UserDefaults.standard.object(forKey: "keyline") as? Bool ?? true
    }

    var useNotch: Bool {
        switch mode {
        case .auto: return hasNotch
        case .notch: return true
        case .pill: return false
        }
    }

    var microphoneDot: Bool { privacy.microphoneActive || forceMicrophoneDot }
    var cameraDot: Bool { privacy.cameraActive || forceCameraDot }
    var hasPrivacyDot: Bool { microphoneDot || cameraDot }

    // MARK: Activités (réelles + démos, même modèle)

    var liveActivities: [PeninsulaActivity] {
        var result: [PeninsulaActivity] = []
        if music.isPlaying || !music.title.isEmpty {
            result.append(PeninsulaActivity(
                id: "live-music", kind: .music,
                title: music.title.isEmpty ? "Musique" : music.title,
                subtitle: music.artist, trailingText: "♪",
                progress: music.progress, accent: .green, priority: 50,
                bundleID: music.bundleID, expandedHeight: 160))
        }
        if timer.isRunning {
            result.append(PeninsulaActivity(
                id: "live-timer", kind: .timer, title: "Minuteur",
                subtitle: timer.isPaused ? "En pause" : "En cours",
                trailingText: timer.label, progress: timer.progress,
                accent: .orange, priority: 80, expandedHeight: 132))
        }
        if stopwatch.isRunning || stopwatch.elapsed > 0 {
            result.append(PeninsulaActivity(
                id: "live-stopwatch", kind: .stopwatch, title: "Chronomètre",
                subtitle: stopwatch.isRunning ? "En cours" : "En pause",
                trailingText: stopwatch.label, accent: .orange,
                priority: 70, expandedHeight: 132))
        }
        if let title = calendar.nextTitle, let start = calendar.nextStart,
           start.timeIntervalSinceNow < 3600, start.timeIntervalSinceNow > -300 {
            let minutes = max(0, Int(start.timeIntervalSinceNow / 60))
            result.append(PeninsulaActivity(
                id: "live-calendar", kind: .calendar, title: title,
                subtitle: "Dans \(minutes) min", trailingText: "\(minutes) min",
                accent: .red, priority: 30, bundleID: "com.apple.iCal",
                expandedHeight: 120))
        }
        if !shelf.files.isEmpty {
            result.append(PeninsulaActivity(
                id: "live-shelf", kind: .shelf, title: "File Shelf",
                subtitle: "\(shelf.files.count) fichier(s) prêt(s) pour AirDrop",
                trailingText: "\(shelf.files.count)", accent: .blue,
                priority: 20, expandedHeight: 132))
        }
        return result
    }

    /// Jusqu'à 3 activités affichées (spec minimal multi-activités).
    var activities: [PeninsulaActivity] {
        Array((liveActivities + demoActivities)
            .sorted { $0.priority > $1.priority }.prefix(3))
    }

    var primaryActivity: PeninsulaActivity? {
        if let selectedActivityID,
           let selected = activities.first(where: { $0.id == selectedActivityID }) {
            return selected
        }
        return activities.first
    }

    var secondaryActivities: [PeninsulaActivity] {
        activities.filter { $0.id != primaryActivity?.id }
    }

    var presentation: PeninsulaPresentation {
        if alert != nil || hud != nil { return .alert }
        if expanded && primaryActivity != nil { return .expanded }
        if activities.count >= 2 { return .minimal }
        if primaryActivity != nil { return .compact }
        return .idle
    }

    var hasActivity: Bool { primaryActivity != nil }

    // MARK: Géométrie affichée

    var islandSize: CGSize {
        switch presentation {
        case .alert:
            if let alert, alert.kind.isSquare {
                return PeninsulaGeometry.squareAlertSize
            }
            return PeninsulaGeometry.alertSize
        case .expanded:
            let height = min(max(primaryActivity?.expandedHeight ?? 132,
                                 PeninsulaGeometry.expandedMinHeight),
                             PeninsulaGeometry.expandedMaxHeight)
            return CGSize(width: PeninsulaGeometry.expandedWidth, height: height)
        case .compact, .minimal:
            let baseWidth = useNotch
                ? notchWidth + PeninsulaGeometry.compactZoneWidth * 2
                : PeninsulaGeometry.compact.width
            let extra = presentation == .minimal
                ? PeninsulaGeometry.minimalGap + PeninsulaGeometry.minimalBubble.width
                : 0
            return CGSize(width: baseWidth + extra,
                          height: PeninsulaGeometry.compact.height)
        case .idle:
            return useNotch
                ? CGSize(width: notchWidth, height: notchHeight)
                : PeninsulaGeometry.idlePill
        }
    }

    var cornerRadius: CGFloat {
        switch presentation {
        case .expanded: return PeninsulaGeometry.expandedRadius
        case .alert: return alert?.kind.isSquare == true ? 44 : 42
        case .compact, .minimal, .idle:
            return islandSize.height / 2
        }
    }

    // MARK: Démarrage et déclencheurs réels

    func start() {
        music.start()
        battery.onLowBattery = { [weak self] threshold in
            guard let self else { return }
            var low = PeninsulaDemoCatalog.alert(.lowBattery)
            low.isDemo = false
            low.value = Double(threshold) / 100
            low.subtitle = "\(threshold) % restants"
            self.showAlert(low)
        }
        battery.start { [weak self] plugged in
            guard let self, plugged else { return }
            self.showAlert(PeninsulaAlert(
                kind: .charging, title: "En charge", symbol: "bolt.fill",
                value: self.battery.level,
                accent: self.battery.lowPowerMode ? .yellow : .green))
        }
        calendar.start()
        privacy.start()
        bluetooth.onConnect = { [weak self] name in
            self?.showAlert(PeninsulaAlert(
                kind: .bluetooth, title: name, subtitle: "Connecté",
                symbol: "airpodspro", accent: .green))
        }
        bluetooth.start()
        network.onChange = { [weak self] online in
            self?.showAlert(online
                ? PeninsulaAlert(kind: .accessory, title: "Connexion rétablie",
                                 symbol: "wifi", accent: .green)
                : PeninsulaAlert(kind: .noData, title: "Aucune donnée",
                                 symbol: "wifi.slash", accent: .red))
        }
        network.start()
        systemHUD.start { [weak self] hud in self?.showHUD(hud) }
        observeLockState()
        for publisher in [music.objectWillChange, battery.objectWillChange,
                          calendar.objectWillChange, timer.objectWillChange,
                          stopwatch.objectWillChange, shelf.objectWillChange,
                          privacy.objectWillChange] {
            publisher.sink { [weak self] _ in self?.objectWillChange.send() }
                .store(in: &cancellables)
        }
    }

    private func observeLockState() {
        guard lockObservers.isEmpty else { return }
        let center = DistributedNotificationCenter.default()
        lockObservers.append(center.addObserver(forName: Notification.Name("com.apple.screenIsLocked"),
                           object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.showAlert(PeninsulaAlert(kind: .lock, title: "Verrouillé",
                                               symbol: "lock.fill"))
            }
        })
        lockObservers.append(center.addObserver(forName: Notification.Name("com.apple.screenIsUnlocked"),
                           object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.showAlert(PeninsulaAlert(kind: .unlock, title: "Déverrouillé",
                                               symbol: "lock.open.fill",
                                               accent: .green))
            }
        })
    }

    func showHUD(_ newHUD: HUDState) {
        hud = newHUD
        hudTask?.cancel()
        hudTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            guard !Task.isCancelled else { return }
            self?.hud = nil
        }
    }

    func showAlert(_ newAlert: PeninsulaAlert, duration: Double = 3) {
        alert = newAlert
        alertTask?.cancel()
        alertTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.alert = nil
        }
    }

    // MARK: Démos (menu debug)

    func toggleDemoActivity(_ kind: ActivityKind) {
        if let index = demoActivities.firstIndex(where: { $0.kind == kind }) {
            demoActivities.remove(at: index)
        } else {
            demoActivities.append(PeninsulaDemoCatalog.activity(kind))
        }
        expanded = false
        pinned = false
    }

    func showDemoAlert(_ kind: AlertKind) {
        showAlert(PeninsulaDemoCatalog.alert(
            kind, batteryLevel: battery.level, lowPower: battery.lowPowerMode))
    }

    func clearDemos() {
        demoActivities = []
        selectedActivityID = nil
        forceMicrophoneDot = false
        forceCameraDot = false
        alert = nil
        expanded = false
        pinned = false
    }

    // MARK: Interactions

    func handleClick() {
        guard alert == nil, hud == nil else { return }
        if presentation == .minimal, let next = secondaryActivities.first {
            selectedActivityID = next.id
            return
        }
        if expanded {
            if let bundleID = primaryActivity?.bundleID,
               let url = NSWorkspace.shared.urlForApplication(
                   withBundleIdentifier: bundleID) {
                NSWorkspace.shared.openApplication(
                    at: url, configuration: NSWorkspace.OpenConfiguration())
            } else {
                pinned.toggle()
            }
        } else if primaryActivity != nil {
            expanded = true
            pinned = true
        }
    }

    func collapse() {
        expanded = false
        pinned = false
        alert = nil
        hud = nil
    }

    func refreshScreenGeometry() {
        guard let screen = NSScreen.main else { return }
        let topInset = screen.safeAreaInsets.top
        if topInset > 0,
           let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea {
            hasNotch = true
            notchWidth = screen.frame.width - left.width - right.width
            notchHeight = topInset
        } else {
            hasNotch = false
            notchHeight = 32
        }
    }
}
