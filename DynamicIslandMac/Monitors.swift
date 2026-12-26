import AppKit
import Combine
import CoreAudio
import EventKit
import Foundation
import CoreMediaIO
import IOBluetooth
import IOKit.ps
import Network
import UserNotifications

// MARK: - Musique (Music / Spotify via AppleScript, pas d'API publique système)

@MainActor
final class MusicMonitor: ObservableObject {
    @Published var title = ""
    @Published var artist = ""
    @Published var isPlaying = false
    @Published var artwork: NSImage?
    @Published var sourceName = ""
    @Published var position: Double = 0
    @Published var duration: Double = 0
    var progress: Double? { duration > 0 ? min(max(position / duration, 0), 1) : nil }
    var bundleID: String { sourceName == "Spotify" ? "com.spotify.client" : "com.apple.Music" }
    private var pollTask: Task<Void, Never>?
    private var lastTrackKey = ""

    func start() {
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.poll()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    private func isRunning(_ bundleID: String) -> Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == bundleID }
    }

    private func runScript(_ source: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error == nil ? result : nil
    }

    private func poll() {
        if isRunning("com.apple.Music"), pollMusic() { return }
        if isRunning("com.spotify.client"), pollSpotify() { return }
        if isPlaying || !title.isEmpty {
            title = ""; artist = ""; isPlaying = false; artwork = nil; sourceName = ""
            position = 0; duration = 0
            lastTrackKey = ""
        }
    }

    private func pollMusic() -> Bool {
        let script = """
        tell application "Music"
            if player state is stopped then return "stopped"
            set t to current track
            return (player state as text) & "|" & (name of t) & "|" & (artist of t) & "|" & (player position as text) & "|" & (duration of t as text)
        end tell
        """
        guard let text = runScript(script)?.stringValue, text != "stopped" else { return false }
        let parts = text.split(separator: "|", maxSplits: 4).map(String.init)
        guard parts.count >= 3 else { return false }
        position = parts.count > 3 ? Double(parts[3].replacingOccurrences(of: ",", with: ".")) ?? 0 : 0
        duration = parts.count > 4 ? Double(parts[4].replacingOccurrences(of: ",", with: ".")) ?? 0 : 0
        sourceName = "Music"
        isPlaying = parts[0] == "playing"
        title = parts[1]; artist = parts[2]
        let key = "music|" + title + "|" + artist
        if key != lastTrackKey {
            lastTrackKey = key
            fetchMusicArtwork()
        }
        return true
    }

    private func fetchMusicArtwork() {
        let script = """
        tell application "Music"
            if (count of artworks of current track) > 0 then
                return data of artwork 1 of current track
            end if
        end tell
        """
        if let data = runScript(script)?.data, !data.isEmpty {
            artwork = NSImage(data: data)
        } else {
            artwork = nil
        }
    }

    private func pollSpotify() -> Bool {
        let script = """
        tell application "Spotify"
            if player state is stopped then return "stopped"
            return (player state as text) & "|" & (name of current track) & "|" & (artist of current track) & "|" & (artwork url of current track) & "|" & (player position as text) & "|" & ((duration of current track / 1000) as text)
        end tell
        """
        guard let text = runScript(script)?.stringValue, text != "stopped" else { return false }
        let parts = text.split(separator: "|", maxSplits: 5).map(String.init)
        guard parts.count >= 3 else { return false }
        sourceName = "Spotify"
        isPlaying = parts[0] == "playing"
        title = parts[1]; artist = parts[2]
        position = parts.count > 4 ? Double(parts[4].replacingOccurrences(of: ",", with: ".")) ?? 0 : 0
        duration = parts.count > 5 ? Double(parts[5].replacingOccurrences(of: ",", with: ".")) ?? 0 : 0
        let key = "spotify|" + title + "|" + artist
        if key != lastTrackKey {
            lastTrackKey = key
            artwork = nil
            if parts.count > 3, let url = URL(string: parts[3]) {
                Task { [weak self] in
                    if let (data, _) = try? await URLSession.shared.data(from: url) {
                        self?.artwork = NSImage(data: data)
                    }
                }
            }
        }
        return true
    }

    func togglePlayPause() { control("playpause") }
    func next() { control("next track") }
    func previous() { control("previous track") }

    private func control(_ command: String) {
        let app = sourceName == "Spotify" ? "Spotify" : "Music"
        _ = runScript("tell application \"\(app)\" to \(command)")
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            self?.poll()
        }
    }
}

// MARK: - Batterie (IOKit)

@MainActor
final class BatteryMonitor: ObservableObject {
    @Published var level: Double = 1
    @Published var isCharging = false
    @Published var isPlugged = false
    @Published var justPlugged = false
    @Published var lowPowerMode = false
    private var announcedThresholds: Set<Int> = []
    var onLowBattery: ((Int) -> Void)?
    private var pollTask: Task<Void, Never>?
    private var onPlug: ((Bool) -> Void)?

    func start(onPlug: @escaping (Bool) -> Void) {
        self.onPlug = onPlug
        poll(first: true)
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                self?.poll(first: false)
            }
        }
    }

    private func poll(first: Bool) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sourcesCF = IOPSCopyPowerSourcesList(info)?.takeRetainedValue(),
              let firstSource = (sourcesCF as NSArray).firstObject,
              let desc = IOPSGetPowerSourceDescription(info, firstSource as CFTypeRef)?
                .takeUnretainedValue() as? [String: Any] else { return }
        let current = (desc[kIOPSCurrentCapacityKey] as? NSNumber)?.doubleValue ?? 100
        let maxCap = (desc[kIOPSMaxCapacityKey] as? NSNumber)?.doubleValue ?? 100
        level = maxCap > 0 ? current / maxCap : 1
        isCharging = (desc[kIOPSIsChargingKey] as? NSNumber)?.boolValue ?? false
        let plugged = (desc[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
        if plugged && !isPlugged && !first {
            justPlugged = true
            onPlug?(true)
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                self?.justPlugged = false
            }
        }
        lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        if !plugged {
            for threshold in [20, 10] where level * 100 <= Double(threshold) {
                if !announcedThresholds.contains(threshold) {
                    announcedThresholds.insert(threshold)
                    if !first { onLowBattery?(threshold) }
                }
            }
        } else {
            announcedThresholds.removeAll()
        }
        isPlugged = plugged
    }
}

// MARK: - Calendrier (EventKit)

@MainActor
final class CalendarMonitor: ObservableObject {
    @Published var nextTitle: String?
    @Published var nextStart: Date?
    @Published var accessDenied = false
    private let store = EKEventStore()
    private var pollTask: Task<Void, Never>?

    func start() {
        Task { [weak self] in
            guard let self else { return }
            let granted = (try? await store.requestFullAccessToEvents()) ?? false
            accessDenied = !granted
            if granted {
                refresh()
                pollTask = Task { [weak self] in
                    while !Task.isCancelled {
                        try? await Task.sleep(nanoseconds: 60_000_000_000)
                        self?.refresh()
                    }
                }
            }
        }
    }

    private func refresh() {
        let now = Date()
        let end = Calendar.current.date(byAdding: .day, value: 2, to: now) ?? now
        let predicate = store.predicateForEvents(withStart: now, end: end,
                                                 calendars: nil)
        let events = store.events(matching: predicate)
            .filter { !$0.isAllDay && $0.endDate > now }
            .sorted { $0.startDate < $1.startDate }
        nextTitle = events.first?.title
        nextStart = events.first?.startDate
    }
}

// MARK: - Minuteur interne

@MainActor
final class TimerEngine: ObservableObject {
    @Published var remaining: TimeInterval = 0
    @Published var total: TimeInterval = 0
    var isRunning: Bool { remaining > 0 }
    @Published var isPaused = false
    var progress: Double? { total > 0 ? 1 - remaining / total : nil }
    private var task: Task<Void, Never>?

    func start(minutes: Double) {
        total = minutes * 60
        remaining = total
        isPaused = false
        run()
    }

    func togglePause() {
        guard isRunning else { return }
        isPaused.toggle()
        if isPaused { task?.cancel() } else { run() }
    }

    private func run() {
        task?.cancel()
        task = Task { [weak self] in
            while let self, self.remaining > 0, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                if !Task.isCancelled { self.remaining = max(0, self.remaining - 0.25) }
            }
            if self?.remaining == 0, !Task.isCancelled { self?.finished() }
        }
    }

    func cancel() {
        task?.cancel()
        remaining = 0; total = 0; isPaused = false
    }

    private func finished() {
        NSSound(named: NSSound.Name("Glass"))?.play()
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "Minuteur terminé"
            content.sound = .default
            center.add(UNNotificationRequest(identifier: UUID().uuidString,
                                             content: content, trigger: nil))
        }
    }

    var label: String {
        let s = Int(remaining.rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

// MARK: - Shelf AirDrop

@MainActor
final class ShelfStore: ObservableObject {
    @Published var files: [URL] = []

    func add(_ urls: [URL]) {
        for url in urls where !files.contains(url) { files.append(url) }
    }
    func clear() { files = [] }
    func airDrop() {
        guard !files.isEmpty else { return }
        NSSharingService(named: .sendViaAirDrop)?.perform(withItems: files)
    }
    func reveal() {
        guard !files.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(files)
    }
}

// MARK: - HUD volume (CoreAudio) + luminosité (DisplayServices privé, optionnel)

final class SystemHUDMonitor {
    private var onHUD: ((HUDState) -> Void)?
    private var lastVolume: Float = -1
    private var lastBrightness: Float = -1
    private var pollTask: Task<Void, Never>?

    func start(onHUD: @escaping (HUDState) -> Void) {
        self.onHUD = onHUD
        lastVolume = currentVolume().value
        lastBrightness = currentBrightness() ?? -1
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 400_000_000)
                self?.poll()
            }
        }
    }

    private func poll() {
        let volume = currentVolume()
        if lastVolume >= 0, abs(volume.value - lastVolume) > 0.001 {
            emit(HUDState(kind: .volume, value: Double(volume.value),
                          muted: volume.muted))
        }
        lastVolume = volume.value
        if let brightness = currentBrightness() {
            if lastBrightness >= 0, abs(brightness - lastBrightness) > 0.001 {
                emit(HUDState(kind: .brightness, value: Double(brightness)))
            }
            lastBrightness = brightness
        }
    }

    private func emit(_ hud: HUDState) {
        DispatchQueue.main.async { [weak self] in self?.onHUD?(hud) }
    }

    private func defaultOutputDevice() -> AudioDeviceID? {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID)
        return status == noErr ? deviceID : nil
    }

    private func currentVolume() -> (value: Float, muted: Bool) {
        guard let device = defaultOutputDevice() else { return (0, false) }
        var volume: Float = 0
        var size = UInt32(MemoryLayout<Float>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &volume)
        var muted: UInt32 = 0
        var muteSize = UInt32(MemoryLayout<UInt32>.size)
        var muteAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain)
        _ = AudioObjectGetPropertyData(device, &muteAddress, 0, nil, &muteSize, &muted)
        return (status == noErr ? volume : 0, muted != 0)
    }

    /// API privée DisplayServices : absente = pas de HUD luminosité, sans crash.
    private func currentBrightness() -> Float? {
        typealias GetBrightness = @convention(c) (CGDirectDisplayID,
                                                  UnsafeMutablePointer<Float>) -> Int32
        guard let handle = dlopen(
            "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices",
            RTLD_NOW),
              let symbol = dlsym(handle, "DisplayServicesGetBrightness") else { return nil }
        let function = unsafeBitCast(symbol, to: GetBrightness.self)
        var value: Float = 0
        return function(CGMainDisplayID(), &value) == 0 ? value : nil
    }
}

// MARK: - Chronomètre interne

@MainActor
final class StopwatchEngine: ObservableObject {
    @Published var elapsed: TimeInterval = 0
    @Published var isRunning = false
    private var task: Task<Void, Never>?
    private var startedAt: Date?
    private var accumulated: TimeInterval = 0

    func toggle() { isRunning ? pause() : start() }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        startedAt = Date()
        task?.cancel()
        task = Task { [weak self] in
            while let self, self.isRunning, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 100_000_000)
                if let startedAt = self.startedAt {
                    self.elapsed = self.accumulated + Date().timeIntervalSince(startedAt)
                }
            }
        }
    }

    func pause() {
        accumulated = elapsed
        isRunning = false
        startedAt = nil
        task?.cancel()
    }

    func reset() {
        pause()
        accumulated = 0
        elapsed = 0
    }

    var label: String {
        let total = Int(elapsed)
        let tenths = Int((elapsed - Double(total)) * 10)
        return String(format: "%02d:%02d,%d", total / 60, total % 60, tenths)
    }
}

// MARK: - Confidentialité (micro orange / caméra verte)
//
// Détection best effort par API publiques : CoreAudio pour le micro
// (kAudioDevicePropertyDeviceIsRunningSomewhere sur l'entrée par défaut),
// CoreMediaIO pour la caméra (kCMIODevicePropertyDeviceIsRunningSomewhere).
// Aucune capture audio/vidéo, donc aucune autorisation à demander. Les
// toggles du menu debug forcent l'affichage pour tester le rendu.

@MainActor
final class PrivacyMonitor: ObservableObject {
    @Published var microphoneActive = false
    @Published var cameraActive = false
    private var pollTask: Task<Void, Never>?

    func start() {
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.poll()
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    private func poll() {
        microphoneActive = Self.microphoneInUse()
        cameraActive = Self.cameraInUse()
    }

    private static func microphoneInUse() -> Bool {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
            &size, &deviceID) == noErr, deviceID != 0 else { return false }
        var running: UInt32 = 0
        var runningSize = UInt32(MemoryLayout<UInt32>.size)
        var runningAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(deviceID, &runningAddress, 0, nil,
                                         &runningSize, &running) == noErr
        else { return false }
        return running != 0
    }

    private static func cameraInUse() -> Bool {
        var address = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        var dataSize: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(
            CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil,
            &dataSize) == noErr, dataSize > 0 else { return false }
        let count = Int(dataSize) / MemoryLayout<CMIOObjectID>.size
        var devices = [CMIOObjectID](repeating: 0, count: count)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(
            CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil, dataSize,
            &used, &devices) == noErr else { return false }
        for device in devices {
            var runningAddress = CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(
                    kCMIODevicePropertyDeviceIsRunningSomewhere),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
            var running: UInt32 = 0
            var runningSize = UInt32(MemoryLayout<UInt32>.size)
            if CMIOObjectGetPropertyData(device, &runningAddress, 0, nil,
                                         runningSize, &runningSize,
                                         &running) == noErr, running != 0 {
                return true
            }
        }
        return false
    }
}

// MARK: - Bluetooth (connexion d'accessoire)
//
// IOBluetooth donne les appareils appairés/connectés et leur nom. Le niveau
// de batterie des AirPods n'a pas d'API publique : l'anneau n'affiche un
// pourcentage que pour les démos, jamais une valeur inventée en réel.

@MainActor
final class BluetoothMonitor: ObservableObject {
    var onConnect: ((String) -> Void)?
    private var knownConnected: Set<String> = []
    private var pollTask: Task<Void, Never>?
    private var firstPoll = true

    func start() {
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.poll()
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }

    private func poll() {
        let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
        let connected = paired.filter { $0.isConnected() }
        let names = Set(connected.compactMap { $0.name })
        if !firstPoll {
            for name in names.subtracting(knownConnected) {
                onConnect?(name)
            }
        }
        knownConnected = names
        firstPoll = false
    }
}

// MARK: - Réseau (perte / retour de connexion)

final class NetworkMonitor {
    var onChange: ((Bool) -> Void)?
    private let monitor = NWPathMonitor()
    private var lastSatisfied: Bool?

    func start() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let satisfied = path.status == .satisfied
            if let last = self.lastSatisfied, last != satisfied {
                DispatchQueue.main.async { self.onChange?(satisfied) }
            }
            self.lastSatisfied = satisfied
        }
        monitor.start(queue: DispatchQueue(label: "peninsula.network"))
    }
}
