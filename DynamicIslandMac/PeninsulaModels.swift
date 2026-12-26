import Foundation
import SwiftUI

/// Géométries de la spec Peninsula (points). Sur Mac à encoche, les zones
/// leading/trailing compactes gardent 52,33 pt de chaque côté de l'encoche
/// physique : la largeur totale vaut alors encoche + 104,66 pt, car un total
/// de 230 pt ne laisserait que ~15 pt par côté autour d'une encoche MacBook.
enum PeninsulaGeometry {
    static let idlePill = CGSize(width: 125, height: 37)
    static let compact = CGSize(width: 230, height: 36.67)
    static let compactZoneWidth: CGFloat = 52.33
    static let minimalBubble = CGSize(width: 40, height: 36.67)
    static let minimalGap: CGFloat = 8
    static let expandedWidth: CGFloat = 371
    static let expandedMinHeight: CGFloat = 84
    static let expandedMaxHeight: CGFloat = 160
    static let expandedRadius: CGFloat = 44
    static let expandedMargin: CGFloat = 20
    static var expandedInnerRadius: CGFloat { expandedRadius - expandedMargin } // 24
    static let alertSize = CGSize(width: 371, height: 84)
    static let squareAlertSize = CGSize(width: 160, height: 160)
}

enum PeninsulaPresentation: Equatable, Sendable {
    case idle, compact, minimal, expanded, alert
}

enum ActivityKind: String, CaseIterable, Identifiable, Sendable {
    case music, call, timer, stopwatch, navigation, recording, voiceMemo
    case sportsScore, delivery, flight, fitness, download, calendar, shelf

    var id: String { rawValue }
    var label: String {
        switch self {
        case .music: return "Musique"
        case .call: return "Appel"
        case .timer: return "Minuteur"
        case .stopwatch: return "Chronomètre"
        case .navigation: return "Navigation GPS"
        case .recording: return "Enregistrement d'écran"
        case .voiceMemo: return "Dictaphone"
        case .sportsScore: return "Score sportif"
        case .delivery: return "Livraison / VTC"
        case .flight: return "Vol / transport"
        case .fitness: return "Sport / fitness"
        case .download: return "Téléchargement"
        case .calendar: return "Calendrier"
        case .shelf: return "File Shelf / AirDrop"
        }
    }
    var defaultSymbol: String {
        switch self {
        case .music: return "music.note"
        case .call: return "phone.fill"
        case .timer: return "timer"
        case .stopwatch: return "stopwatch.fill"
        case .navigation: return "arrow.triangle.turn.up.right.diamond.fill"
        case .recording: return "record.circle.fill"
        case .voiceMemo: return "waveform"
        case .sportsScore: return "sportscourt.fill"
        case .delivery: return "bag.fill"
        case .flight: return "airplane"
        case .fitness: return "figure.run"
        case .download: return "arrow.down.circle.fill"
        case .calendar: return "calendar"
        case .shelf: return "tray.and.arrow.down.fill"
        }
    }
}

/// Modèle unique et extensible : les moniteurs réels et les démos du menu
/// debug produisent le même type, le rendu ne connaît pas leur origine.
struct PeninsulaActivity: Identifiable, Equatable, Sendable {
    var id: String
    var kind: ActivityKind
    var title: String
    var subtitle: String = ""
    var leadingSymbol: String? = nil
    var trailingText: String = ""
    var centerText: String = ""
    var progress: Double? = nil
    var accent: ActivityAccent = .white
    var priority: Int = 0
    var isDemo: Bool = false
    var bundleID: String? = nil
    var expandedHeight: CGFloat = 132

    var symbol: String { leadingSymbol ?? kind.defaultSymbol }
}

enum ActivityAccent: String, Equatable, Sendable {
    case white, green, orange, red, blue, purple, yellow
    var color: Color {
        switch self {
        case .white: return .white
        case .green: return .green
        case .orange: return .orange
        case .red: return .red
        case .blue: return .blue
        case .purple: return .purple
        case .yellow: return .yellow
        }
    }
}

enum AlertKind: String, CaseIterable, Identifiable, Sendable {
    case charging, lowBattery, touchID, touchIDFailure, applePay
    case silent, ringer, bluetooth, focus, airDrop, lock, unlock, watchUnlock
    case volume, brightness, keyboardBrightness, shortcut
    case accessory, airplaneMode, noData, hotspot

    var id: String { rawValue }
    var label: String {
        switch self {
        case .charging: return "Batterie en charge"
        case .lowBattery: return "Batterie faible"
        case .touchID: return "Touch ID"
        case .touchIDFailure: return "Touch ID refusé"
        case .applePay: return "Apple Pay"
        case .silent: return "Silence"
        case .ringer: return "Sonnerie"
        case .bluetooth: return "Accessoire Bluetooth"
        case .focus: return "Concentration"
        case .airDrop: return "AirDrop"
        case .lock: return "Verrouillage"
        case .unlock: return "Déverrouillage"
        case .watchUnlock: return "Apple Watch"
        case .volume: return "Volume"
        case .brightness: return "Luminosité"
        case .keyboardBrightness: return "Rétroéclairage clavier"
        case .shortcut: return "Raccourci"
        case .accessory: return "Accessoire connecté"
        case .airplaneMode: return "Mode avion"
        case .noData: return "Aucune donnée"
        case .hotspot: return "Partage de connexion"
        }
    }
    var isSquare: Bool {
        self == .touchID || self == .touchIDFailure || self == .applePay
    }
}

struct PeninsulaAlert: Identifiable, Equatable, Sendable {
    var id = UUID()
    var kind: AlertKind
    var title: String
    var subtitle: String = ""
    var symbol: String
    var value: Double? = nil // niveau 0...1 (batterie, HUD, anneau AirDrop)
    var accent: ActivityAccent = .white
    var isDemo: Bool = false
}

/// Catalogue de démo : chaque état sans API publique macOS reste visible et
/// testable depuis le menu debug, sans prétendre être une donnée réelle.
enum PeninsulaDemoCatalog {
    static func activity(_ kind: ActivityKind) -> PeninsulaActivity {
        switch kind {
        case .music:
            return .init(id: "demo-music", kind: kind, title: "Midnight City",
                         subtitle: "M83", trailingText: "♪", progress: 0.42,
                         accent: .green, priority: 50, isDemo: true,
                         bundleID: "com.apple.Music", expandedHeight: 160)
        case .call:
            return .init(id: "demo-call", kind: kind, title: "Maman",
                         subtitle: "FaceTime audio", trailingText: "04:12",
                         centerText: "Appel en cours", accent: .green,
                         priority: 90, isDemo: true, bundleID: "com.apple.FaceTime",
                         expandedHeight: 148)
        case .timer:
            return .init(id: "demo-timer", kind: kind, title: "Minuteur",
                         subtitle: "Pâtes", trailingText: "04:59", progress: 0.66,
                         accent: .orange, priority: 80, isDemo: true, expandedHeight: 132)
        case .stopwatch:
            return .init(id: "demo-stopwatch", kind: kind, title: "Chronomètre",
                         subtitle: "Tour 3", trailingText: "01:24,6",
                         accent: .orange, priority: 70, isDemo: true, expandedHeight: 132)
        case .navigation:
            return .init(id: "demo-navigation", kind: kind, title: "Rue Nationale",
                         subtitle: "Arrivée 19:42 · 12 min", trailingText: "200 m",
                         centerText: "Tournez à droite", accent: .green,
                         priority: 85, isDemo: true, bundleID: "com.apple.Maps",
                         expandedHeight: 148)
        case .recording:
            return .init(id: "demo-recording", kind: kind, title: "Enregistrement",
                         subtitle: "Écran entier", trailingText: "00:37",
                         accent: .red, priority: 95, isDemo: true, expandedHeight: 132)
        case .voiceMemo:
            return .init(id: "demo-voicememo", kind: kind, title: "Dictaphone",
                         subtitle: "Nouvel enregistrement", trailingText: "00:12",
                         accent: .red, priority: 75, isDemo: true,
                         bundleID: "com.apple.VoiceMemos", expandedHeight: 132)
        case .sportsScore:
            return .init(id: "demo-score", kind: kind, title: "LOSC — PSG",
                         subtitle: "2e mi-temps · 67'", trailingText: "2 - 1",
                         centerText: "But de David, 64'", accent: .blue,
                         priority: 40, isDemo: true, expandedHeight: 132)
        case .delivery:
            return .init(id: "demo-delivery", kind: kind, title: "Uber Eats",
                         subtitle: "Le livreur est en route", trailingText: "8 min",
                         progress: 0.62, accent: .green, priority: 45,
                         isDemo: true, expandedHeight: 132)
        case .flight:
            return .init(id: "demo-flight", kind: kind, title: "AF1234 · Porte B12",
                         subtitle: "Embarquement 18:20", trailingText: "42 min",
                         progress: 0.3, accent: .blue, priority: 45,
                         isDemo: true, expandedHeight: 132)
        case .fitness:
            return .init(id: "demo-fitness", kind: kind, title: "Course à pied",
                         subtitle: "5,2 km · 5'12\"/km · 152 bpm",
                         trailingText: "27:04", centerText: "Dénivelé +84 m",
                         accent: .green, priority: 40, isDemo: true, expandedHeight: 132)
        case .download:
            return .init(id: "demo-download", kind: kind, title: "macOS_27.dmg",
                         subtitle: "3,1 Go sur 5,0 Go", trailingText: "62 %",
                         progress: 0.62, accent: .blue, priority: 35,
                         isDemo: true, expandedHeight: 120)
        case .calendar:
            return .init(id: "demo-calendar", kind: kind, title: "Cours de maths",
                         subtitle: "Dans 25 min · Salle 204", trailingText: "25 min",
                         accent: .red, priority: 30, isDemo: true,
                         bundleID: "com.apple.iCal", expandedHeight: 120)
        case .shelf:
            return .init(id: "demo-shelf", kind: kind, title: "File Shelf",
                         subtitle: "3 fichiers prêts pour AirDrop", trailingText: "3",
                         accent: .blue, priority: 20, isDemo: true, expandedHeight: 120)
        }
    }

    static func alert(_ kind: AlertKind, batteryLevel: Double = 0.28,
                      lowPower: Bool = false) -> PeninsulaAlert {
        switch kind {
        case .charging:
            return .init(kind: kind, title: "En charge", symbol: "bolt.fill",
                         value: batteryLevel,
                         accent: lowPower ? .yellow : .green, isDemo: true)
        case .lowBattery:
            return .init(kind: kind, title: "Batterie faible", symbol: "battery.25",
                         value: 0.2, accent: .red, isDemo: true)
        case .touchID:
            return .init(kind: kind, title: "Touch ID", subtitle: "Déverrouillé",
                         symbol: "touchid", accent: .green, isDemo: true)
        case .touchIDFailure:
            return .init(kind: kind, title: "Touch ID", subtitle: "Réessayez",
                         symbol: "touchid", accent: .red, isDemo: true)
        case .applePay:
            return .init(kind: kind, title: "Apple Pay", subtitle: "Terminé",
                         symbol: "checkmark.circle.fill", accent: .green, isDemo: true)
        case .silent:
            return .init(kind: kind, title: "Silence", symbol: "bell.slash.fill",
                         accent: .red, isDemo: true)
        case .ringer:
            return .init(kind: kind, title: "Sonnerie", symbol: "bell.fill",
                         accent: .white, isDemo: true)
        case .bluetooth:
            return .init(kind: kind, title: "AirPods Pro", subtitle: "Connectés",
                         symbol: "airpodspro", value: 0.82, accent: .green, isDemo: true)
        case .focus:
            return .init(kind: kind, title: "Ne pas déranger", subtitle: "Concentration",
                         symbol: "moon.fill", accent: .purple, isDemo: true)
        case .airDrop:
            return .init(kind: kind, title: "AirDrop", subtitle: "Réception de IMG_2041.HEIC",
                         symbol: "person.crop.circle.fill", value: 0.64,
                         accent: .blue, isDemo: true)
        case .lock:
            return .init(kind: kind, title: "Verrouillé", symbol: "lock.fill",
                         accent: .white, isDemo: true)
        case .unlock:
            return .init(kind: kind, title: "Déverrouillé", symbol: "lock.open.fill",
                         accent: .green, isDemo: true)
        case .watchUnlock:
            return .init(kind: kind, title: "Apple Watch", subtitle: "Déverrouillé",
                         symbol: "applewatch", accent: .green, isDemo: true)
        case .volume:
            return .init(kind: kind, title: "Volume", symbol: "speaker.wave.2.fill",
                         value: 0.65, accent: .white, isDemo: true)
        case .brightness:
            return .init(kind: kind, title: "Luminosité", symbol: "sun.max.fill",
                         value: 0.8, accent: .white, isDemo: true)
        case .keyboardBrightness:
            return .init(kind: kind, title: "Clavier", symbol: "keyboard.fill",
                         value: 0.5, accent: .white, isDemo: true)
        case .shortcut:
            return .init(kind: kind, title: "Raccourci exécuté", subtitle: "Mode Travail",
                         symbol: "shortcuts", accent: .blue, isDemo: true)
        case .accessory:
            return .init(kind: kind, title: "Accessoire connecté", subtitle: "Disque USB-C",
                         symbol: "cable.connector", accent: .white, isDemo: true)
        case .airplaneMode:
            return .init(kind: kind, title: "Mode avion", symbol: "airplane",
                         accent: .orange, isDemo: true)
        case .noData:
            return .init(kind: kind, title: "Aucune donnée", symbol: "wifi.slash",
                         accent: .red, isDemo: true)
        case .hotspot:
            return .init(kind: kind, title: "Partage de connexion", subtitle: "1 appareil",
                         symbol: "personalhotspot", accent: .green, isDemo: true)
        }
    }
}
