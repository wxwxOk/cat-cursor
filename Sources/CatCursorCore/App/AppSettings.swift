import Foundation
import Combine

/// Persistent user preferences for the Cat Cursor desktop app.
@MainActor
public final class AppSettings: ObservableObject {
    private let defaults: UserDefaults

    /// Fires synchronously on MainActor immediately after any preference mutates.
    public let didChange = PassthroughSubject<Void, Never>()

    private enum Keys {
        static let language = "catcursor.language"
        static let isEnabled = "catcursor.isEnabled"
        static let coat = "catcursor.coat"
        static let sizeScale = "catcursor.sizeScale"
        static let followMode = "catcursor.followMode"
        static let lastCursorFollowMode = "catcursor.lastCursorFollowMode"
        static let pointerDotStyle = "catcursor.pointerDotStyle"
        static let showHotspotDot = "catcursor.showHotspotDot"
        static let soundEnabled = "catcursor.soundEnabled"
        static let soundVolume = "catcursor.soundVolume"
        static let clickSoundEnabled = "catcursor.sound.click"
        static let scrollSoundEnabled = "catcursor.sound.scroll"
        static let meowSoundEnabled = "catcursor.sound.meow"
        static let shakeSoundEnabled = "catcursor.sound.shake"
        static let sleepSoundEnabled = "catcursor.sound.sleep"
        static let reactToVolume = "catcursor.reactToVolume"
        static let reactToShake = "catcursor.reactToShake"
        static let reactToLaoWu = "catcursor.reactToLaoWu"
        static let reactToScroll = "catcursor.reactToScroll"
        static let idleSleepEnabled = "catcursor.idleSleepEnabled"
        static let avoidTypingInput = "catcursor.avoidTypingInput"
        static let cornerPlayEnabled = "catcursor.cornerPlayEnabled"
        static let showBones = "catcursor.showBones"
    }

    @Published public var language: AppLanguage {
        didSet {
            defaults.set(language.rawValue, forKey: Keys.language)
            didChange.send()
        }
    }

    @Published public var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Keys.isEnabled)
            didChange.send()
        }
    }

    @Published public var coat: CatCoat {
        didSet {
            defaults.set(coat.rawValue, forKey: Keys.coat)
            didChange.send()
        }
    }

    /// Cat render scale multiplier (`0.6` to `1.6`, default `1.0`).
    @Published public var sizeScale: Double {
        didSet {
            defaults.set(sizeScale, forKey: Keys.sizeScale)
            didChange.send()
        }
    }

    /// Most recent cursor-following mode (`.onPointer` or `.companion`) restored when leaving `.cornerRest`.
    public private(set) var lastCursorFollowMode: CursorFollowMode

    @Published public var followMode: CursorFollowMode {
        didSet {
            if followMode.followsCursor {
                lastCursorFollowMode = followMode
                defaults.set(followMode.rawValue, forKey: Keys.lastCursorFollowMode)
            }
            defaults.set(followMode.rawValue, forKey: Keys.followMode)
            didChange.send()
        }
    }

    @Published public var pointerDotStyle: PointerDotStyle {
        didSet {
            defaults.set(pointerDotStyle.rawValue, forKey: Keys.pointerDotStyle)
            didChange.send()
        }
    }

    @Published public var soundEnabled: Bool {
        didSet {
            defaults.set(soundEnabled, forKey: Keys.soundEnabled)
            didChange.send()
        }
    }

    /// Audio output gain (`0.0` to `1.0`).
    @Published public var soundVolume: Double {
        didSet {
            defaults.set(soundVolume, forKey: Keys.soundVolume)
            didChange.send()
        }
    }

    @Published public var clickSoundEnabled: Bool {
        didSet {
            defaults.set(clickSoundEnabled, forKey: Keys.clickSoundEnabled)
            didChange.send()
        }
    }

    @Published public var scrollSoundEnabled: Bool {
        didSet {
            defaults.set(scrollSoundEnabled, forKey: Keys.scrollSoundEnabled)
            didChange.send()
        }
    }

    @Published public var meowSoundEnabled: Bool {
        didSet {
            defaults.set(meowSoundEnabled, forKey: Keys.meowSoundEnabled)
            didChange.send()
        }
    }

    @Published public var shakeSoundEnabled: Bool {
        didSet {
            defaults.set(shakeSoundEnabled, forKey: Keys.shakeSoundEnabled)
            didChange.send()
        }
    }

    @Published public var sleepSoundEnabled: Bool {
        didSet {
            defaults.set(sleepSoundEnabled, forKey: Keys.sleepSoundEnabled)
            didChange.send()
        }
    }

    @Published public var reactToVolume: Bool {
        didSet {
            defaults.set(reactToVolume, forKey: Keys.reactToVolume)
            didChange.send()
        }
    }

    @Published public var reactToShake: Bool {
        didSet {
            defaults.set(reactToShake, forKey: Keys.reactToShake)
            didChange.send()
        }
    }

    @Published public var reactToLaoWu: Bool {
        didSet {
            defaults.set(reactToLaoWu, forKey: Keys.reactToLaoWu)
            didChange.send()
        }
    }

    @Published public var reactToScroll: Bool {
        didSet {
            defaults.set(reactToScroll, forKey: Keys.reactToScroll)
            didChange.send()
        }
    }

    @Published public var idleSleepEnabled: Bool {
        didSet {
            defaults.set(idleSleepEnabled, forKey: Keys.idleSleepEnabled)
            didChange.send()
        }
    }

    @Published public var avoidTypingInput: Bool {
        didSet {
            defaults.set(avoidTypingInput, forKey: Keys.avoidTypingInput)
            didChange.send()
        }
    }

    @Published public var cornerPlayEnabled: Bool {
        didSet {
            defaults.set(cornerPlayEnabled, forKey: Keys.cornerPlayEnabled)
            didChange.send()
        }
    }

    @Published public var showBones: Bool {
        didSet {
            defaults.set(showBones, forKey: Keys.showBones)
            didChange.send()
        }
    }

    public var soundPolicy: CatSoundPolicy {
        CatSoundPolicy(
            masterEnabled: soundEnabled,
            clickEnabled: clickSoundEnabled,
            scrollEnabled: scrollSoundEnabled,
            meowEnabled: meowSoundEnabled,
            shakeEnabled: shakeSoundEnabled,
            sleepEnabled: sleepSoundEnabled
        )
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.language = (defaults.string(forKey: Keys.language).flatMap(AppLanguage.init)) ?? .zhHans
        self.isEnabled = defaults.object(forKey: Keys.isEnabled) as? Bool ?? true
        self.coat = (defaults.string(forKey: Keys.coat).flatMap(CatCoat.init)) ?? .black
        let savedScale = defaults.object(forKey: Keys.sizeScale) as? Double ?? 1.0
        self.sizeScale = min(max(savedScale, 0.6), 1.6)
        let savedFollowMode = (defaults.string(forKey: Keys.followMode).flatMap(CursorFollowMode.init)) ?? .onPointer
        let savedLastCursorMode = defaults.string(forKey: Keys.lastCursorFollowMode).flatMap(CursorFollowMode.init)
        if let savedLastCursorMode, savedLastCursorMode.followsCursor {
            self.lastCursorFollowMode = savedLastCursorMode
        } else {
            self.lastCursorFollowMode = savedFollowMode.followsCursor ? savedFollowMode : .onPointer
        }
        self.followMode = savedFollowMode
        if let savedDot = defaults.string(forKey: Keys.pointerDotStyle).flatMap(PointerDotStyle.init) {
            self.pointerDotStyle = savedDot
        } else {
            let legacyDot = defaults.object(forKey: Keys.showHotspotDot) as? Bool ?? true
            self.pointerDotStyle = legacyDot ? .classic : .off
        }
        self.soundEnabled = defaults.object(forKey: Keys.soundEnabled) as? Bool ?? true
        let savedVol = defaults.object(forKey: Keys.soundVolume) as? Double ?? 0.65
        self.soundVolume = min(max(savedVol, 0.0), 1.0)
        self.clickSoundEnabled = defaults.object(forKey: Keys.clickSoundEnabled) as? Bool ?? true
        self.scrollSoundEnabled = defaults.object(forKey: Keys.scrollSoundEnabled) as? Bool ?? true
        self.meowSoundEnabled = defaults.object(forKey: Keys.meowSoundEnabled) as? Bool ?? true
        self.shakeSoundEnabled = defaults.object(forKey: Keys.shakeSoundEnabled) as? Bool ?? true
        self.sleepSoundEnabled = defaults.object(forKey: Keys.sleepSoundEnabled) as? Bool ?? true
        self.reactToVolume = defaults.object(forKey: Keys.reactToVolume) as? Bool ?? true
        self.reactToShake = defaults.object(forKey: Keys.reactToShake) as? Bool ?? true
        self.reactToLaoWu = defaults.object(forKey: Keys.reactToLaoWu) as? Bool ?? true
        self.reactToScroll = defaults.object(forKey: Keys.reactToScroll) as? Bool ?? true
        self.idleSleepEnabled = defaults.object(forKey: Keys.idleSleepEnabled) as? Bool ?? true
        self.avoidTypingInput = defaults.object(forKey: Keys.avoidTypingInput) as? Bool ?? true
        self.cornerPlayEnabled = defaults.object(forKey: Keys.cornerPlayEnabled) as? Bool ?? true
        self.showBones = defaults.object(forKey: Keys.showBones) as? Bool ?? false
    }

    public func toggleCoatBlackOrange() {
        coat = (coat == .black) ? .orange : .black
    }

    public func toggleLanguage() {
        language = language.toggled
    }

    /// Restores the last active cursor-following mode (`.onPointer` or `.companion`) when leaving `.cornerRest`.
    public func activateCursorFollow() {
        let target = lastCursorFollowMode.followsCursor ? lastCursorFollowMode : .onPointer
        if followMode != target {
            followMode = target
        }
    }
}
