import Foundation
import CoreGraphics

/// Animation clips available to the state machine and inspector.
public enum CatClip: String, CaseIterable, Codable, Sendable, Identifiable {
    case idle
    case walk
    case run
    case jump
    case sit
    case loading
    case lieDown
    case loaf
    case sleep
    case wakeUp
    case leftPaw
    case rightPaw
    case bothPaws
    case drag
    case spinAndFall
    case purrAndTurn
    case stretch
    case meow
    case roll
    case laoWu

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .idle: return "Idle"
        case .walk: return "Walk"
        case .run: return "Run"
        case .jump: return "Jump"
        case .sit: return "Sit"
        case .loading: return "Loading"
        case .lieDown: return "Lie down"
        case .loaf: return "Loaf"
        case .sleep: return "Sleep"
        case .wakeUp: return "Wake up"
        case .leftPaw: return "Left paw"
        case .rightPaw: return "Right paw"
        case .bothPaws: return "Both paws"
        case .drag: return "Drag"
        case .spinAndFall: return "Spin and fall"
        case .purrAndTurn: return "Purr and turn"
        case .stretch: return "Stretch"
        case .meow: return "Meow"
        case .roll: return "Roll"
        case .laoWu: return "Lao Wu"
        }
    }

    /// Number of frames in the inspector and sprite sheet.
    public var frameCount: Int {
        switch self {
        case .idle: return 32
        case .walk: return 16
        case .run: return 12
        case .jump: return 24
        case .sit: return 32
        case .loading: return 32
        case .lieDown: return 32
        case .loaf: return 56
        case .sleep: return 32
        case .wakeUp: return 42
        case .leftPaw: return 16
        case .rightPaw: return 16
        case .bothPaws: return 20
        case .drag: return 16
        case .spinAndFall: return 48
        case .purrAndTurn: return 40
        case .stretch: return 24
        case .meow: return 28
        case .roll: return 24
        case .laoWu: return 58
        }
    }

    /// Playback duration in seconds.
    public var duration: Double {
        switch self {
        case .idle: return 4.0
        case .walk: return 0.72
        case .run: return 0.44
        case .jump: return 0.74
        case .sit: return 4.0
        case .loading: return 3.2
        case .lieDown: return 1.35
        case .loaf: return 2.8
        case .sleep: return 3.6
        case .wakeUp: return 2.8
        case .leftPaw: return 0.42
        case .rightPaw: return 0.42
        case .bothPaws: return 0.52
        case .drag: return 0.72
        case .spinAndFall: return 3.6
        case .purrAndTurn: return 2.6
        case .stretch: return 2.8
        case .meow: return 1.1
        case .roll: return 0.64
        case .laoWu: return 2.90
        }
    }

    /// Whether this clip loops continuously rather than finishing as a one-shot action.
    public var loops: Bool {
        switch self {
        case .idle, .walk, .run, .sit, .loading, .sleep, .stretch, .roll, .drag:
            return true
        case .jump, .lieDown, .loaf, .laoWu, .wakeUp, .leftPaw, .rightPaw, .bothPaws, .spinAndFall, .purrAndTurn, .meow:
            return false
        }
    }
}

/// Available feline coat palettes (Black & Orange match cat-cursor-xi.vercel.app verbatim).
public enum CatCoat: String, CaseIterable, Codable, Sendable, Identifiable {
    case black
    case orange
    case tuxedo
    case white
    case gray

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .black: return "Black"
        case .orange: return "Orange"
        case .tuxedo: return "Tuxedo"
        case .white: return "Snow"
        case .gray: return "Tabby"
        }
    }
}

/// Positioning mode of the cat overlay relative to the macOS pointer hotspot or display corner.
public enum CursorFollowMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case onPointer
    case companion
    case cornerRest

    public var id: String { rawValue }

    /// Whether the cat actively tracks and follows the macOS pointer.
    public var followsCursor: Bool {
        self != .cornerRest
    }

    public var displayName: String {
        switch self {
        case .onPointer: return "On cursor"
        case .companion: return "Companion"
        case .cornerRest: return "Corner"
        }
    }

    /// Screen-space extra offset in points applied in addition to paw-hotspot alignment.
    public var offsetPoints: CGPoint {
        switch self {
        case .onPointer:
            return .zero
        case .companion:
            return CGPoint(x: 28, y: -22)
        case .cornerRest:
            return .zero
        }
    }
}

/// Visual style of the independent zero-lag pointer dot that the cat chases.
public enum PointerDotStyle: String, CaseIterable, Codable, Sendable, Identifiable {
    case off
    case classic
    case laser

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .off: return "Off"
        case .classic: return "Dot"
        case .laser: return "Laser"
        }
    }
}

/// Lightweight 3D vector used by the procedural skeleton, IK solver, and projection pipeline.
public struct Vec3: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double

    public static let zero = Vec3(0, 0, 0)

    @inlinable
    public init(_ x: Double, _ y: Double, _ z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }

    @inlinable
    public static func + (lhs: Vec3, rhs: Vec3) -> Vec3 {
        Vec3(lhs.x + rhs.x, lhs.y + rhs.y, lhs.z + rhs.z)
    }

    @inlinable
    public static func - (lhs: Vec3, rhs: Vec3) -> Vec3 {
        Vec3(lhs.x - rhs.x, lhs.y - rhs.y, lhs.z - rhs.z)
    }

    @inlinable
    public static func * (lhs: Vec3, rhs: Double) -> Vec3 {
        Vec3(lhs.x * rhs, lhs.y * rhs, lhs.z * rhs)
    }

    @inlinable
    public static func * (lhs: Double, rhs: Vec3) -> Vec3 {
        Vec3(lhs * rhs.x, lhs * rhs.y, lhs * rhs.z)
    }

    @inlinable
    public var length: Double {
        (x * x + y * y + z * z).squareRoot()
    }

    @inlinable
    public func normalized(fallback: Vec3 = Vec3(0, 0, 1)) -> Vec3 {
        let len = length
        guard len > 1e-6 else { return fallback }
        return Vec3(x / len, y / len, z / len)
    }

    @inlinable
    public func dot(_ other: Vec3) -> Double {
        x * other.x + y * other.y + z * other.z
    }

    @inlinable
    public func cross(_ other: Vec3) -> Vec3 {
        Vec3(
            y * other.z - z * other.y,
            z * other.x - x * other.z,
            x * other.y - y * other.x
        )
    }

    @inlinable
    public func lerped(to target: Vec3, t: Double) -> Vec3 {
        Vec3(
            x + (target.x - x) * t,
            y + (target.y - y) * t,
            z + (target.z - z) * t
        )
    }

    /// Quadratic Bezier evaluation at `t`.
    @inlinable
    public static func bezier(_ a: Vec3, _ b: Vec3, _ c: Vec3, t: Double) -> Vec3 {
        let k = 1.0 - t
        let w0 = k * k
        let w1 = 2.0 * k * t
        let w2 = t * t
        return Vec3(
            a.x * w0 + b.x * w1 + c.x * w2,
            a.y * w0 + b.y * w1 + c.y * w2,
            a.z * w0 + b.z * w1 + c.z * w2
        )
    }

    /// Rodrigues rotation around unit axis `axis` by `angle` radians.
    @inlinable
    public func rotated(around axis: Vec3, by angle: Double) -> Vec3 {
        let c = cos(angle)
        let s = sin(angle)
        let d = self.dot(axis) * (1.0 - c)
        let cr = axis.cross(self)
        return Vec3(
            x * c + cr.x * s + axis.x * d,
            y * c + cr.y * s + axis.y * d,
            z * c + cr.z * s + axis.z * d
        )
    }

    /// Rotate around Y axis (yaw) by radians.
    @inlinable
    public func rotatedY(_ radians: Double) -> Vec3 {
        let c = cos(radians)
        let s = sin(radians)
        return Vec3(x * c + z * s, y, -x * s + z * c)
    }

    /// Rotate around X axis (pitch) by radians.
    @inlinable
    public func rotatedX(_ radians: Double) -> Vec3 {
        let c = cos(radians)
        let s = sin(radians)
        return Vec3(x, y * c - z * s, y * s + z * c)
    }

    /// Rotate around Z axis (roll) by radians.
    @inlinable
    public func rotatedZ(_ radians: Double) -> Vec3 {
        let c = cos(radians)
        let s = sin(radians)
        return Vec3(x * c - y * s, x * s + y * c, z)
    }
}

/// Facial expression summary (derived from continuous `CatPose.eyes` & `CatPose.mouth`).
public enum CatExpression: String, Sendable {
    case neutral
    case blink
    case happy
    case sleepy
    case asleep
    case meow
    case dizzy
    case loading
}

/// Logical audio categories controllable independently in the Menu Bar panel.
public enum CatSoundCategory: String, CaseIterable, Codable, Sendable, Identifiable {
    case click
    case scroll
    case meow
    case shake
    case sleep

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .click: return "Click"
        case .scroll: return "Scroll"
        case .meow: return "Meow"
        case .shake: return "Shake"
        case .sleep: return "Sleep"
        }
    }
}

/// Master + per-category audio gating policy shared between AppSettings and SoundEngine.
public struct CatSoundPolicy: Equatable, Sendable {
    public var masterEnabled: Bool
    public var clickEnabled: Bool
    public var scrollEnabled: Bool
    public var meowEnabled: Bool
    public var shakeEnabled: Bool
    public var sleepEnabled: Bool

    public init(
        masterEnabled: Bool = true,
        clickEnabled: Bool = true,
        scrollEnabled: Bool = true,
        meowEnabled: Bool = true,
        shakeEnabled: Bool = true,
        sleepEnabled: Bool = true
    ) {
        self.masterEnabled = masterEnabled
        self.clickEnabled = clickEnabled
        self.scrollEnabled = scrollEnabled
        self.meowEnabled = meowEnabled
        self.shakeEnabled = shakeEnabled
        self.sleepEnabled = sleepEnabled
    }

    /// Returns whether the individual category switch is enabled (ignoring master mute).
    public func isCategoryEnabled(_ category: CatSoundCategory) -> Bool {
        switch category {
        case .click: return clickEnabled
        case .scroll: return scrollEnabled
        case .meow: return meowEnabled
        case .shake: return shakeEnabled
        case .sleep: return sleepEnabled
        }
    }

    /// Returns whether playback is allowed for `category` (requires both master and category enabled).
    public func allows(_ category: CatSoundCategory) -> Bool {
        guard masterEnabled else { return false }
        return isCategoryEnabled(category)
    }

    /// Returns whether playback is allowed for a discrete `CatSoundCue`.
    public func allows(_ cue: CatSoundCue) -> Bool {
        allows(cue.category)
    }

    /// Number of individual categories currently turned on (0...5).
    public var enabledCategoryCount: Int {
        CatSoundCategory.allCases.reduce(0) { count, category in
            count + (isCategoryEnabled(category) ? 1 : 0)
        }
    }
}

/// Sound cues emitted by the state machine for the audio engine.
public enum CatSoundCue: Equatable, Sendable {
    case meow(pitch: Float)
    case laoWu
    case purr
    case pawTap(intensity: Float)
    case spinDizzy
    case rollWhoosh
    case wakeStretch

    public var category: CatSoundCategory {
        switch self {
        case .pawTap:
            return .click
        case .rollWhoosh:
            return .scroll
        case .meow, .laoWu:
            return .meow
        case .purr, .spinDizzy:
            return .shake
        case .wakeStretch:
            return .sleep
        }
    }
}

/// Exact FX channel set ported from cat-cursor-xi.vercel.app `CatPose.fx`.
public struct CatFXState: Equatable, Sendable {
    public var zzz: Double = 0
    public var hearts: Double = 0
    public var stars: Double = 0
    public var impactL: Double = 0
    public var impactR: Double = 0
    public var purr: Double = 0
    public var meow: Double = 0
    public var laoWu: Double = 0
    public var loud: Double = 1
    public var boil: Double = 0
    public var phase: Double = 0

    public init(
        zzz: Double = 0,
        hearts: Double = 0,
        stars: Double = 0,
        impactL: Double = 0,
        impactR: Double = 0,
        purr: Double = 0,
        meow: Double = 0,
        laoWu: Double = 0,
        loud: Double = 1,
        boil: Double = 0,
        phase: Double = 0
    ) {
        self.zzz = zzz
        self.hearts = hearts
        self.stars = stars
        self.impactL = impactL
        self.impactR = impactR
        self.purr = purr
        self.meow = meow
        self.laoWu = laoWu
        self.loud = loud
        self.boil = boil
        self.phase = phase
    }
}
