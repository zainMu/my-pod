import Foundation
import Observation
import SwiftUI

enum IslandChoice: String, CaseIterable {
    case playing, sleepOnly, off
    var name: String {
        switch self {
        case .playing: "أثناء التشغيل"
        case .sleepOnly: "مع مؤقت النوم فقط"
        case .off: "إيقاف"
        }
    }
}

enum Appearance: String, CaseIterable {
    case system, light, dark
    var name: String {
        switch self {
        case .system: "حسب النظام"
        case .light: "فاتح"
        case .dark: "داكن"
        }
    }
    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

@MainActor @Observable
final class AppSettings {
    static let skipChoices = [5, 10, 15, 20, 30, 45, 60]

    var skipBack: Int { didSet { store.set(skipBack, forKey: "skipBack") } }
    var skipForward: Int { didSet { store.set(skipForward, forKey: "skipForward") } }
    var defaultSpeed: Double { didSet { store.set(defaultSpeed, forKey: "defaultSpeed") } }
    /// Goes back a little after a pause, further after a long one.
    var smartRewind: Bool { didSet { store.set(smartRewind, forKey: "smartRewind") } }
    var playsNext: Bool { didSet { store.set(playsNext, forKey: "playsNext") } }
    var voiceBoost: Bool { didSet { store.set(voiceBoost, forKey: "voiceBoost") } }
    var sleepMinutes: Int { didSet { store.set(sleepMinutes, forKey: "sleepMinutes") } }
    var sleepFade: Bool { didSet { store.set(sleepFade, forKey: "sleepFade") } }
    var shakeToExtend: Bool { didSet { store.set(shakeToExtend, forKey: "shakeToExtend") } }
    var island: IslandChoice { didSet { store.set(island.rawValue, forKey: "island") } }
    var appearance: Appearance { didSet { store.set(appearance.rawValue, forKey: "appearance") } }

    @ObservationIgnored private let store: UserDefaults

    init(store: UserDefaults = .standard) {
        self.store = store
        store.register(defaults: [
            "skipBack": 15, "skipForward": 30, "defaultSpeed": 1.0, "smartRewind": true, "playsNext": true,
            "voiceBoost": false, "sleepMinutes": 30, "sleepFade": true, "shakeToExtend": true,
        ])
        skipBack = store.integer(forKey: "skipBack")
        skipForward = store.integer(forKey: "skipForward")
        defaultSpeed = store.double(forKey: "defaultSpeed")
        smartRewind = store.bool(forKey: "smartRewind")
        playsNext = store.bool(forKey: "playsNext")
        voiceBoost = store.bool(forKey: "voiceBoost")
        sleepMinutes = store.integer(forKey: "sleepMinutes")
        sleepFade = store.bool(forKey: "sleepFade")
        shakeToExtend = store.bool(forKey: "shakeToExtend")
        island = IslandChoice(rawValue: store.string(forKey: "island") ?? "") ?? .playing
        appearance = Appearance(rawValue: store.string(forKey: "appearance") ?? "") ?? .system
    }
}
