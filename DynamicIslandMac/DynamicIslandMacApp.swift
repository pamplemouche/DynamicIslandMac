import AppKit
import Combine
import SwiftUI

@main
struct DynamicIslandMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Settings { EmptyView() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let state = AppState()
    private var panel: NSPanel?
    private var statusItem: NSStatusItem?
    private var cancellables: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        state.refreshScreenGeometry()
        state.start()
        makePanel()
        makeStatusItem()
        // Le panneau suit la taille de l'île pour ne pas bloquer les clics autour.
        state.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.positionPanel() }
            }
            .store(in: &cancellables)
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.state.refreshScreenGeometry()
                self?.positionPanel()
            }
        }
    }

    private func makePanel() {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 220),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(
            rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary,
                                    .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        let hosting = NSHostingView(rootView: IslandView(state: state))
        hosting.frame = panel.contentRect(forFrameRect: panel.frame)
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
        self.panel = panel
        positionPanel()
        panel.orderFrontRegardless()
    }

    private func positionPanel() {
        guard let panel, let screen = NSScreen.main else { return }
        let width = state.islandSize.width + 48 // marge ombre
        let height = state.islandSize.height + 48
        let x = screen.frame.midX - width / 2
        // Encoche : collé au bord haut. Pilule : léger retrait sous la barre de menus.
        let topOffset: CGFloat = state.useNotch ? 0 : 6
        let y = screen.frame.maxY - height - topOffset
        panel.setFrame(NSRect(x: x, y: y, width: width, height: height),
                       display: true)
    }

    private func makeStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "capsule.fill",
                                     accessibilityDescription: "Peninsula")
        statusItem = item
        rebuildMenu()
    }

    /// Menu Peninsula + debug : tous les états de la spec sont testables,
    /// y compris ceux sans API publique macOS (démos étiquetées comme telles).
    private func rebuildMenu() {
        guard let item = statusItem else { return }
        let menu = NSMenu()
        for mode in IslandMode.allCases {
            let entry = NSMenuItem(title: mode.label,
                                   action: #selector(selectMode(_:)),
                                   keyEquivalent: "")
            entry.target = self
            entry.representedObject = mode.rawValue
            entry.state = state.mode == mode ? .on : .off
            menu.addItem(entry)
        }
        menu.addItem(.separator())
        menu.addItem(toggleItem("Contour keyline", state.keylineEnabled,
                                #selector(toggleKeyline)))
        menu.addItem(toggleItem("Point micro orange (démo)",
                                state.forceMicrophoneDot,
                                #selector(toggleMicrophoneDot)))
        menu.addItem(toggleItem("Point caméra vert (démo)",
                                state.forceCameraDot,
                                #selector(toggleCameraDot)))
        menu.addItem(.separator())

        let activitiesMenu = NSMenu()
        for kind in ActivityKind.allCases {
            let entry = NSMenuItem(title: kind.label,
                                   action: #selector(toggleDemoActivity(_:)),
                                   keyEquivalent: "")
            entry.target = self
            entry.representedObject = kind.rawValue
            entry.state = state.demoActivities.contains { $0.kind == kind }
                ? .on : .off
            activitiesMenu.addItem(entry)
        }
        let activitiesItem = NSMenuItem(title: "Activités démo", action: nil,
                                        keyEquivalent: "")
        activitiesItem.submenu = activitiesMenu
        menu.addItem(activitiesItem)

        let alertsMenu = NSMenu()
        for kind in AlertKind.allCases {
            let entry = NSMenuItem(title: kind.label,
                                   action: #selector(showDemoAlert(_:)),
                                   keyEquivalent: "")
            entry.target = self
            entry.representedObject = kind.rawValue
            alertsMenu.addItem(entry)
        }
        let alertsItem = NSMenuItem(title: "Alertes démo", action: nil,
                                    keyEquivalent: "")
        alertsItem.submenu = alertsMenu
        menu.addItem(alertsItem)

        menu.addItem(.separator())
        let timerItem = NSMenuItem(title: "Minuteur 5 min",
                                   action: #selector(startTimer), keyEquivalent: "")
        timerItem.target = self
        menu.addItem(timerItem)
        let stopwatchItem = NSMenuItem(
            title: state.stopwatch.isRunning ? "Chronomètre : pause"
                                             : "Chronomètre : démarrer",
            action: #selector(toggleStopwatch), keyEquivalent: "")
        stopwatchItem.target = self
        menu.addItem(stopwatchItem)
        let clearItem = NSMenuItem(title: "Effacer les démos",
                                   action: #selector(clearDemos), keyEquivalent: "")
        clearItem.target = self
        menu.addItem(clearItem)
        menu.addItem(.separator())
        let toggle = NSMenuItem(title: "Afficher / masquer",
                                action: #selector(togglePanel), keyEquivalent: "")
        toggle.target = self
        menu.addItem(toggle)
        let quit = NSMenuItem(title: "Quitter",
                              action: #selector(NSApplication.terminate(_:)),
                              keyEquivalent: "q")
        menu.addItem(quit)
        item.menu = menu
    }

    private func toggleItem(_ title: String, _ isOn: Bool,
                            _ action: Selector) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
        entry.target = self
        entry.state = isOn ? .on : .off
        return entry
    }

    @objc private func selectMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = IslandMode(rawValue: raw) else { return }
        state.mode = mode
        state.refreshScreenGeometry()
        positionPanel()
        rebuildMenu()
    }

    @objc private func toggleKeyline() {
        state.keylineEnabled.toggle()
        rebuildMenu()
    }

    @objc private func toggleMicrophoneDot() {
        state.forceMicrophoneDot.toggle()
        rebuildMenu()
    }

    @objc private func toggleCameraDot() {
        state.forceCameraDot.toggle()
        rebuildMenu()
    }

    @objc private func toggleDemoActivity(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let kind = ActivityKind(rawValue: raw) else { return }
        state.toggleDemoActivity(kind)
        rebuildMenu()
    }

    @objc private func showDemoAlert(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let kind = AlertKind(rawValue: raw) else { return }
        state.showDemoAlert(kind)
    }

    @objc private func startTimer() {
        state.timer.start(minutes: 5)
    }

    @objc private func toggleStopwatch() {
        state.stopwatch.toggle()
        rebuildMenu()
    }

    @objc private func clearDemos() {
        state.clearDemos()
        rebuildMenu()
    }

    @objc private func togglePanel() {
        guard let panel else { return }
        if panel.isVisible {
            panel.orderOut(nil)
        } else {
            positionPanel()
            panel.orderFrontRegardless()
        }
    }
}
