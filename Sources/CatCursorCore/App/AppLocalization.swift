import Foundation

/// Supported UI display languages for the Cat Cursor desktop app.
public enum AppLanguage: String, CaseIterable, Codable, Sendable, Identifiable {
    case zhHans = "zh-Hans"
    case en = "en"

    public var id: String { rawValue }

    /// Compact pill label shown on the language switch button.
    public var shortBadge: String {
        switch self {
        case .zhHans: return "中"
        case .en: return "EN"
        }
    }

    public var displayName: String {
        switch self {
        case .zhHans: return "简体中文"
        case .en: return "English"
        }
    }

    public var toggled: AppLanguage {
        switch self {
        case .zhHans: return .en
        case .en: return .zhHans
        }
    }
}

/// Type-safe bilingual UI string table supporting instant runtime switching without relaunch.
public struct AppStrings: Sendable {
    public let language: AppLanguage

    public init(language: AppLanguage) {
        self.language = language
    }

    private func pick(_ zh: String, _ en: String) -> String {
        language == .zhHans ? zh : en
    }

    // MARK: - General & Header

    public var appName: String { pick("猫咪光标", "Cat cursor") }
    public var statusActive: String { pick("桌面运行中", "Active on desktop") }
    public var statusCornerRest: String { pick("右下角呆着中", "Resting in corner") }
    public var statusPaused: String { pick("已暂停 (⌘⌥P)", "Paused (Cmd+Opt+P)") }
    public var pause: String { pick("暂停", "Pause") }
    public var resume: String { pick("继续", "Resume") }
    public var switchLanguageTooltip: String { pick("切换到英文", "Switch to Chinese") }

    // MARK: - Appearance & Pointer

    public var coatTitle: String { pick("毛色", "Coat") }
    public var sizeLabel: String { pick("尺寸", "Size") }
    public var reset: String { pick("重置", "Reset") }
    public var targetDot: String { pick("目标点", "Target dot") }
    public var cornerPlayTitle: String { pick("角落玩耍", "Corner play") }
    public var cornerPlayAuto: String { pick("Dock 漫游", "Dock play") }
    public var cornerPlayDockHop: String { pick("跳 Dock", "Hop Dock") }

    // MARK: - Sound Effects & Reactions

    public var soundEffectsTitle: String { pick("音效", "Sound effects") }
    public var soundStatusMuted: String { pick("已静音", "Muted") }
    public var soundStatusAllOff: String { pick("全部关闭", "All off") }
    public var soundStatusAllOn: String { pick("全部开启", "All on") }

    public func soundStatusPartial(enabled: Int, total: Int) -> String {
        pick("\(enabled)/\(total) 开启", "\(enabled)/\(total) on")
    }

    public var muteAllTooltip: String { pick("静音全部音效", "Mute all sounds") }
    public var unmuteTooltip: String { pick("取消静音", "Unmute sounds") }

    public var reactionsTitle: String { pick("互动", "Reactions") }
    public var reactionsSubtitle: String { pick("动画", "Animations") }
    public var reactionVolumeMeow: String { pick("音量喵叫", "Volume meow") }
    public var reactionShakeTricks: String { pick("晃动卖萌", "Shake tricks") }
    public var reactionScrollRoll: String { pick("滚轮翻滚", "Scroll roll") }
    public var reactionIdleNap: String { pick("闲置打盹", "Idle nap") }
    public var reactionLaoWu: String { pick("老吴状态", "Lao Wu") }
    public var reactionAvoidTyping: String { pick("打字避让", "Avoid typing") }

    // MARK: - Quick Triggers & Footer

    public var tryPersonalityTitle: String { pick("互动演示", "Try personality") }
    public var quickMeow: String { pick("喵叫", "Meow") }
    public var quickPurr: String { pick("呼噜", "Purr") }
    public var quickSpin: String { pick("转晕", "Spin") }
    public var quickStretch: String { pick("伸懒腰", "Stretch") }
    public var quickRoll: String { pick("翻滚", "Roll") }
    public var quickSleep: String { pick("睡觉", "Sleep") }

    public var grantAccessibility: String {
        pick("授予辅助功能权限以支持全局点击与打字避让", "Grant Accessibility for global clicks & typing avoidance")
    }
    public var mechanismAndSprites: String { pick("机制与精灵表", "Mechanism & Sprites") }
    public var quit: String { pick("退出", "Quit") }

    // MARK: - Mechanism & Sprites Inspector

    public var switchToOrangeCat: String { pick("切换橘猫", "Orange cat") }
    public var switchToBlackCat: String { pick("切换黑猫", "Black cat") }
    public var tabPlayground: String { pick("沙盒", "Playground") }
    public var tabSpriteSheet: String { pick("精灵表", "Sprite sheet") }
    public var tabMechanism: String { pick("骨骼机制", "Mechanism") }

    public func frameProgress(current: Int, total: Int) -> String {
        pick("第 \(current) / \(total) 帧", "Frame \(current) of \(total)")
    }

    public var showBones: String { pick("显示骨骼", "Show bones") }
    public var allAnimations: String { pick("全部动画", "All animations") }

    public func frameCountBadge(_ count: Int) -> String {
        pick("\(count)帧", "\(count)f")
    }

    public var playgroundHint: String {
        pick(
            "移动、点击、滚动、晃动、拨动毛线球，或滑动左侧音量条听猫咪喵叫",
            "Move, click, scroll, shake, bat the yarn ball, or slide volume to hear a meow"
        )
    }
}

// MARK: - Localized Enum Display Names

extension CatClip {
    public func localizedName(in language: AppLanguage) -> String {
        guard language == .zhHans else { return displayName }
        switch self {
        case .idle: return "待机"
        case .walk: return "行走"
        case .run: return "奔跑"
        case .jump: return "跳跃"
        case .sit: return "坐下"
        case .loading: return "加载"
        case .lieDown: return "趴下"
        case .loaf: return "揣手手"
        case .sleep: return "睡觉"
        case .wakeUp: return "醒来"
        case .leftPaw: return "左爪"
        case .rightPaw: return "右爪"
        case .bothPaws: return "双爪"
        case .drag: return "拖拽"
        case .spinAndFall: return "转晕倒地"
        case .purrAndTurn: return "呼噜转身"
        case .stretch: return "伸懒腰"
        case .meow: return "喵叫"
        case .roll: return "翻滚"
        case .laoWu: return "老吴状态"
        }
    }
}

extension CatCoat {
    public func localizedName(in language: AppLanguage) -> String {
        guard language == .zhHans else { return displayName }
        switch self {
        case .black: return "黑猫"
        case .orange: return "橘猫"
        case .tuxedo: return "奶牛"
        case .white: return "白猫"
        case .gray: return "狸花"
        }
    }
}

extension CursorFollowMode {
    public func localizedName(in language: AppLanguage) -> String {
        guard language == .zhHans else { return displayName }
        switch self {
        case .onPointer: return "跟随光标"
        case .companion: return "伴随模式"
        case .cornerRest: return "角落呆着"
        }
    }
}

extension PointerDotStyle {
    public func localizedName(in language: AppLanguage) -> String {
        guard language == .zhHans else { return displayName }
        switch self {
        case .off: return "关闭"
        case .classic: return "圆点"
        case .laser: return "激光"
        }
    }
}

extension CatSoundCategory {
    public func localizedName(in language: AppLanguage) -> String {
        guard language == .zhHans else { return displayName }
        switch self {
        case .click: return "点击"
        case .scroll: return "滚动"
        case .meow: return "喵叫"
        case .shake: return "晃动"
        case .sleep: return "睡眠"
        }
    }
}
