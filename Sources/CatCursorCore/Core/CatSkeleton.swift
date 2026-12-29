import Foundation
import CoreGraphics

/// Exact 3D procedural cat pose parameter set ported 1:1 from cat-cursor-xi.vercel.app (`pose.js`).
/// Coordinate space: Y-up, +Z forward (toward viewer at yaw=0), +X cat's left.
/// Rig scale: feet at y=0, standing head at y≈53, ear tips at y≈86, front paw reach z≈41.8.
public struct CatPose: Equatable, Sendable {
    public static let deg: Double = .pi / 180.0

    public struct Root: Equatable, Sendable {
        public var x: Double = 0
        public var y: Double = 0
        public var z: Double = 0
        public var yaw: Double = 0
        public var pitch: Double = 0
        public var roll: Double = 0
        public var pivotY: Double = 0
        public var squash: Double = 1

        public init(
            x: Double = 0,
            y: Double = 0,
            z: Double = 0,
            yaw: Double = 0,
            pitch: Double = 0,
            roll: Double = 0,
            pivotY: Double = 0,
            squash: Double = 1
        ) {
            self.x = x
            self.y = y
            self.z = z
            self.yaw = yaw
            self.pitch = pitch
            self.roll = roll
            self.pivotY = pivotY
            self.squash = squash
        }
    }

    public struct TorsoJoint: Equatable, Sendable {
        public var x: Double
        public var y: Double
        public var z: Double
        public var roll: Double

        public init(x: Double = 0, y: Double, z: Double, roll: Double = 0) {
            self.x = x
            self.y = y
            self.z = z
            self.roll = roll
        }
    }

    public struct Head: Equatable, Sendable {
        public var x: Double = 0
        public var y: Double = 50
        public var z: Double = 22
        public var yaw: Double = 0
        public var pitch: Double = 0
        public var roll: Double = 0

        public init(
            x: Double = 0,
            y: Double = 50,
            z: Double = 22,
            yaw: Double = 0,
            pitch: Double = 0,
            roll: Double = 0
        ) {
            self.x = x
            self.y = y
            self.z = z
            self.yaw = yaw
            self.pitch = pitch
            self.roll = roll
        }
    }

    public struct Ear: Equatable, Sendable {
        public var pitch: Double = 0
        public var splay: Double = 0

        public init(pitch: Double = 0, splay: Double = 0) {
            self.pitch = pitch
            self.splay = splay
        }
    }

    public struct LegTarget: Equatable, Sendable {
        public var x: Double
        public var y: Double
        public var z: Double
        public var curl: Double

        public init(x: Double, y: Double = 0, z: Double, curl: Double = 0) {
            self.x = x
            self.y = y
            self.z = z
            self.curl = curl
        }

        public var vec3: Vec3 { Vec3(x, y, z) }
    }

    public struct TailParams: Equatable, Sendable {
        public var lift: Double = 35.0 * (.pi / 180.0)
        public var side: Double = 0
        public var curlUp: Double = 40.0 * (.pi / 180.0)
        public var curlSide: Double = 0
        public var wave: Double = 0
        public var phase: Double = 0
        public var ground: Double = 1

        public init(
            lift: Double = 35.0 * (.pi / 180.0),
            side: Double = 0,
            curlUp: Double = 40.0 * (.pi / 180.0),
            curlSide: Double = 0,
            wave: Double = 0,
            phase: Double = 0,
            ground: Double = 1
        ) {
            self.lift = lift
            self.side = side
            self.curlUp = curlUp
            self.curlSide = curlSide
            self.wave = wave
            self.phase = phase
            self.ground = ground
        }
    }

    public struct Eyes: Equatable, Sendable {
        public var open: Double = 1
        public var lookX: Double = 0
        public var lookY: Double = 0
        public var happy: Double = 0
        public var dizzy: Double = 0
        public var phase: Double = 0

        public init(
            open: Double = 1,
            lookX: Double = 0,
            lookY: Double = 0,
            happy: Double = 0,
            dizzy: Double = 0,
            phase: Double = 0
        ) {
            self.open = open
            self.lookX = lookX
            self.lookY = lookY
            self.happy = happy
            self.dizzy = dizzy
            self.phase = phase
        }
    }

    public struct Mouth: Equatable, Sendable {
        public var open: Double = 0

        public init(open: Double = 0) {
            self.open = open
        }
    }

    public struct Spinner: Equatable, Sendable {
        public var alpha: Double = 0
        public var phase: Double = 0

        public init(alpha: Double = 0, phase: Double = 0) {
            self.alpha = alpha
            self.phase = phase
        }
    }

    public struct Shadow: Equatable, Sendable {
        public var alpha: Double = 1
        public var scale: Double = 1

        public init(alpha: Double = 1, scale: Double = 1) {
            self.alpha = alpha
            self.scale = scale
        }
    }

    public var root: Root
    public var pelvis: TorsoJoint
    public var chest: TorsoJoint
    public var head: Head
    public var earL: Ear
    public var earR: Ear
    public var legFL: LegTarget
    public var legFR: LegTarget
    public var legBL: LegTarget
    public var legBR: LegTarget
    public var tail: TailParams
    public var eyes: Eyes
    public var mouth: Mouth
    /// Procedural blend into a flat stretch. Keyframed poses use the standard camera.
    public var sploot: Double
    public var spinner: Spinner
    public var shadow: Shadow
    public var fx: CatFXState

    public init(
        root: Root = Root(),
        pelvis: TorsoJoint = TorsoJoint(x: 0, y: 25, z: -15, roll: 0),
        chest: TorsoJoint = TorsoJoint(x: 0, y: 27, z: 13, roll: 0),
        head: Head = Head(),
        earL: Ear = Ear(),
        earR: Ear = Ear(),
        legFL: LegTarget = LegTarget(x: 10, y: 0, z: 17, curl: 0),
        legFR: LegTarget = LegTarget(x: -10, y: 0, z: 17, curl: 0),
        legBL: LegTarget = LegTarget(x: 10, y: 0, z: -17, curl: 0),
        legBR: LegTarget = LegTarget(x: -10, y: 0, z: -17, curl: 0),
        tail: TailParams = TailParams(),
        eyes: Eyes = Eyes(),
        mouth: Mouth = Mouth(),
        sploot: Double = 0,
        spinner: Spinner = Spinner(),
        shadow: Shadow = Shadow(),
        fx: CatFXState = CatFXState()
    ) {
        self.root = root
        self.pelvis = pelvis
        self.chest = chest
        self.head = head
        self.earL = earL
        self.earR = earR
        self.legFL = legFL
        self.legFR = legFR
        self.legBL = legBL
        self.legBR = legBR
        self.tail = tail
        self.eyes = eyes
        self.mouth = mouth
        self.sploot = sploot
        self.spinner = spinner
        self.shadow = shadow
        self.fx = fx
    }

    /// Exact `CatPose.rest()` from `pose.js`.
    public static func rest() -> CatPose {
        CatPose()
    }

    /// Standing pose matching `CatClips` idle neutral stance (`mq` in `clips.js`).
    public static func neutralStanding() -> CatPose {
        var p = CatPose()
        p.pelvis.y = 28
        p.pelvis.z = -16.5
        p.chest.y = 29.5
        p.chest.z = 14
        p.head.y = 53
        p.head.z = 23
        p.tail.lift = 50.0 * deg
        p.tail.curlUp = 55.0 * deg
        return p
    }

    /// High-level expression derived from continuous rig face channels.
    public var expression: CatExpression {
        if eyes.dizzy > 0.45 { return .dizzy }
        if spinner.alpha > 0.25 { return .loading }
        if mouth.open > 0.15 || fx.meow > 0.15 { return .meow }
        if eyes.happy > 0.45 { return .happy }
        if eyes.open <= 0.08 {
            return fx.zzz > 0.05 ? .asleep : .blink
        }
        if eyes.open < 0.72 { return .sleepy }
        return .neutral
    }

    /// Wraps an angle into `[-π, π]` (`CatPose.wrap`).
    @inlinable
    public static func wrap(_ a: Double) -> Double {
        atan2(sin(a), cos(a))
    }

    /// Exact `CatPose.lerp(a, b, t)` with angular shortest-path wrapping on
    /// `root.yaw`, `root.roll`, `root.pitch`, `head.yaw`, and `tail.phase`.
    public static func lerp(_ a: CatPose, _ b: CatPose, t rawT: Double) -> CatPose {
        let t = rawT
        @inline(__always) func mix(_ x: Double, _ y: Double) -> Double { x + (y - x) * t }
        @inline(__always) func mixA(_ x: Double, _ y: Double) -> Double { x + wrap(y - x) * t }

        return CatPose(
            root: Root(
                x: mix(a.root.x, b.root.x),
                y: mix(a.root.y, b.root.y),
                z: mix(a.root.z, b.root.z),
                yaw: mixA(a.root.yaw, b.root.yaw),
                pitch: mixA(a.root.pitch, b.root.pitch),
                roll: mixA(a.root.roll, b.root.roll),
                pivotY: mix(a.root.pivotY, b.root.pivotY),
                squash: mix(a.root.squash, b.root.squash)
            ),
            pelvis: TorsoJoint(
                x: mix(a.pelvis.x, b.pelvis.x),
                y: mix(a.pelvis.y, b.pelvis.y),
                z: mix(a.pelvis.z, b.pelvis.z),
                roll: mix(a.pelvis.roll, b.pelvis.roll)
            ),
            chest: TorsoJoint(
                x: mix(a.chest.x, b.chest.x),
                y: mix(a.chest.y, b.chest.y),
                z: mix(a.chest.z, b.chest.z),
                roll: mix(a.chest.roll, b.chest.roll)
            ),
            head: Head(
                x: mix(a.head.x, b.head.x),
                y: mix(a.head.y, b.head.y),
                z: mix(a.head.z, b.head.z),
                yaw: mixA(a.head.yaw, b.head.yaw),
                pitch: mix(a.head.pitch, b.head.pitch),
                roll: mix(a.head.roll, b.head.roll)
            ),
            earL: Ear(pitch: mix(a.earL.pitch, b.earL.pitch), splay: mix(a.earL.splay, b.earL.splay)),
            earR: Ear(pitch: mix(a.earR.pitch, b.earR.pitch), splay: mix(a.earR.splay, b.earR.splay)),
            legFL: LegTarget(x: mix(a.legFL.x, b.legFL.x), y: mix(a.legFL.y, b.legFL.y), z: mix(a.legFL.z, b.legFL.z), curl: mix(a.legFL.curl, b.legFL.curl)),
            legFR: LegTarget(x: mix(a.legFR.x, b.legFR.x), y: mix(a.legFR.y, b.legFR.y), z: mix(a.legFR.z, b.legFR.z), curl: mix(a.legFR.curl, b.legFR.curl)),
            legBL: LegTarget(x: mix(a.legBL.x, b.legBL.x), y: mix(a.legBL.y, b.legBL.y), z: mix(a.legBL.z, b.legBL.z), curl: mix(a.legBL.curl, b.legBL.curl)),
            legBR: LegTarget(x: mix(a.legBR.x, b.legBR.x), y: mix(a.legBR.y, b.legBR.y), z: mix(a.legBR.z, b.legBR.z), curl: mix(a.legBR.curl, b.legBR.curl)),
            tail: TailParams(
                lift: mix(a.tail.lift, b.tail.lift),
                side: mix(a.tail.side, b.tail.side),
                curlUp: mix(a.tail.curlUp, b.tail.curlUp),
                curlSide: mix(a.tail.curlSide, b.tail.curlSide),
                wave: mix(a.tail.wave, b.tail.wave),
                phase: mixA(a.tail.phase, b.tail.phase),
                ground: mix(a.tail.ground, b.tail.ground)
            ),
            eyes: Eyes(
                open: mix(a.eyes.open, b.eyes.open),
                lookX: mix(a.eyes.lookX, b.eyes.lookX),
                lookY: mix(a.eyes.lookY, b.eyes.lookY),
                happy: mix(a.eyes.happy, b.eyes.happy),
                dizzy: mix(a.eyes.dizzy, b.eyes.dizzy),
                phase: mix(a.eyes.phase, b.eyes.phase)
            ),
            mouth: Mouth(open: mix(a.mouth.open, b.mouth.open)),
            sploot: mix(a.sploot, b.sploot),
            spinner: Spinner(alpha: mix(a.spinner.alpha, b.spinner.alpha), phase: mix(a.spinner.phase, b.spinner.phase)),
            shadow: Shadow(alpha: mix(a.shadow.alpha, b.shadow.alpha), scale: mix(a.shadow.scale, b.shadow.scale)),
            fx: CatFXState(
                zzz: mix(a.fx.zzz, b.fx.zzz),
                hearts: mix(a.fx.hearts, b.fx.hearts),
                stars: mix(a.fx.stars, b.fx.stars),
                impactL: mix(a.fx.impactL, b.fx.impactL),
                impactR: mix(a.fx.impactR, b.fx.impactR),
                purr: mix(a.fx.purr, b.fx.purr),
                meow: mix(a.fx.meow, b.fx.meow),
                loud: mix(a.fx.loud, b.fx.loud),
                boil: mix(a.fx.boil, b.fx.boil),
                phase: mix(a.fx.phase, b.fx.phase)
            )
        )
    }

    /// Mirrors a pose left-to-right (`YV` in `clips.js`, used for `pawRight` from `pawLeft`).
    public func mirroredX() -> CatPose {
        var out = self
        out.earL = earR
        out.earR = earL
        out.legFL = legFR
        out.legFR = legFL
        out.legBL = legBR
        out.legBR = legBL

        out.root.x = -out.root.x
        out.root.yaw = -out.root.yaw
        out.root.roll = -out.root.roll
        out.pelvis.x = -out.pelvis.x
        out.pelvis.roll = -out.pelvis.roll
        out.chest.x = -out.chest.x
        out.chest.roll = -out.chest.roll
        out.head.x = -out.head.x
        out.head.yaw = -out.head.yaw
        out.head.roll = -out.head.roll
        out.legFL.x = -out.legFL.x
        out.legFR.x = -out.legFR.x
        out.legBL.x = -out.legBL.x
        out.legBR.x = -out.legBR.x
        out.tail.side = -out.tail.side
        out.tail.curlSide = -out.tail.curlSide
        out.eyes.lookX = -out.eyes.lookX
        let tmpImpact = out.fx.impactL
        out.fx.impactL = out.fx.impactR
        out.fx.impactR = tmpImpact
        return out
    }
}

// MARK: - CatRig Dimensions & Analytical 3D IK Solver (Ported 1:1 from `rig.js`)

public enum CatRigSpec {
    public static let elevationDeg: Double = 22.0
    public static let elevationRad: Double = elevationDeg * .pi / 180.0
    public static let sinElev: Double = sin(elevationRad)
    public static let cosElev: Double = cos(elevationRad)

    public static let headScale: Double = 0.8
    public static let headPull: Double = 0.85

    // Exact `Iq` (DIM) from `rig.js`
    public static let skull: (Double, Double, Double) = (26.0, 20.0, 21.5)
    public static let thigh: Double = 11.5
    public static let shin: Double = 11.0
    public static let upper: Double = 10.5
    public static let fore: Double = 10.5
    public static let tailN: Int = 12
    public static let tailLen: Double = 52.0
    public static let tailR0: Double = 4.5
    public static let tailR1: Double = 1.7
    public static let outline: Double = 3.1
    public static let eyeAz: Double = 0.485
    public static let eyeEl: Double = 0.12
    public static let eyeR: Double = 5.6
    public static let eyeW: Double = 1.5
    public static let spinEl: Double = 0.99
    public static let spinR: Double = 7.4
    public static let spokeL: Double = 5.4
    public static let spokeW: Double = 3.5

    // Exact `mq.body` from `rig.js`
    public static let bodyPelvis: (Double, Double) = (14.8, 19.0)
    public static let bodyMid: (Double, Double) = (14.4, 19.0)
    public static let bodyChest: (Double, Double) = (14.6, 16.4)
    public static let bodyNeck: (Double, Double) = (10.6, 12.6)
    public static let bodyFront: (Double, Double) = (7.4, 6.4)
    public static let bodyBack0: (Double, Double) = (8.6, 12.0)
    public static let bodyBack1: (Double, Double) = (7.2, 9.5)
    public static let bodyPaw: Double = 5.1
    public static let bodyFoot: (Double, Double, Double) = (4.5, 7.0, 5.2)
    public static let earMelt: Double = 2.0

    // Exact ear constants `ZA` from `rig.js`
    public static let earTipX: Double = 15.5
    public static let earTipY: Double = 41.0
    public static let earTipZ: Double = -2.5
    public static let earH: Double = 25.0

    /// Conversion ratio between external `pixelsPerUnit` (legacy ~34pt cursor / ~118pt mechanism)
    /// and `CatRig`'s internal pixel scale (`1 rig unit = pixelsPerUnit / rigUnitsPerUnit` points).
    /// Calibrated so `ppu = 117.6` (Mechanism 280pt) yields `scale ≈ 1.96` matching `cat-cursor-xi.vercel.app`.
    public static let rigUnitsPerUnit: Double = 60.0

    /// Exact front-paw strike reach in rig units (`CA.reach = 40 + 1.8 = 41.8` in `controller.js`).
    public static let pawReachRigUnits: Double = 41.8
}

/// Root squash-stretch & Z-X-Y Euler transform (`aq` in `rig.js`).
public struct CatRootFrame: Sendable {
    public let rootX: Double
    public let rootY: Double
    public let rootZ: Double
    public let pivotY: Double
    public let kx: Double
    public let sq: Double
    public var lift: Double

    private let cy: Double
    private let sy: Double
    private let cp: Double
    private let sp: Double
    private let cr: Double
    private let sr: Double

    public init(root: CatPose.Root) {
        let sqVal = min(max(root.squash, 0.4), 2.0)
        self.sq = sqVal
        self.kx = 1.0 / sqVal.squareRoot()
        self.pivotY = root.pivotY
        self.rootX = root.x
        self.rootY = root.y
        self.rootZ = root.z
        self.lift = 0
        self.cy = cos(root.yaw)
        self.sy = sin(root.yaw)
        self.cp = cos(root.pitch)
        self.sp = sin(root.pitch)
        self.cr = cos(root.roll)
        self.sr = sin(root.roll)
    }

    @inline(__always)
    private func rotate(_ m: Double, _ w: Double, _ t: Double) -> Vec3 {
        let ma = m * cr - w * sr
        let x = m * sr + w * cr
        let b = x * cp - t * sp
        let u = x * sp + t * cp
        return Vec3(ma * cy + u * sy, b, -ma * sy + u * cy)
    }

    @inline(__always)
    public func dir(_ v: Vec3) -> Vec3 {
        rotate(v.x, v.y, v.z)
    }

    @inline(__always)
    public func vec(_ v: Vec3) -> Vec3 {
        rotate(v.x * kx, v.y * sq, v.z * kx)
    }

    @inline(__always)
    public func pt(_ v: Vec3) -> Vec3 {
        let w = rotate(v.x * kx, v.y * sq - pivotY, v.z * kx)
        return Vec3(w.x + rootX, w.y + pivotY + rootY + lift, w.z + rootZ)
    }
}

/// Solved 3D articulated leg joints (`tA[nq]` in `rig.js`).
public struct SolvedLeg: Sendable {
    public let hip: Vec3
    public let knee: Vec3
    public let paw: Vec3
    public let foot: Vec3
    public let toe: Vec3
    public let dir: Vec3
    public let side: Double // +1 left, -1 right
    public let isFront: Bool
    public let floor: Vec3
}

/// Solved 3D ear segment (`LA` in `rig.js`).
public struct EarSlice: Sendable {
    public let x: Double
    public let y: Double
    public let z: Double
    public let hw: Double
    public let th: Double
    public let a: Double
    public let b: Double
}

/// Solved 3D ear endpoints.
public struct SolvedEar: Sendable {
    public let base: Vec3
    public let tip: Vec3
}

/// Orthographic camera shared by the silhouette, joints, markings and ground shadow.
struct RigCamera: Sendable {
    static let standard = RigCamera(sinElev: CatRigSpec.sinElev, cosElev: CatRigSpec.cosElev)
    let sinElev: Double
    let cosElev: Double

    static func forPose(_ pose: CatPose) -> RigCamera {
        guard pose.sploot > 0 else { return .standard }
        let elevation = CatRigSpec.elevationRad + (56 - CatRigSpec.elevationDeg) * CatPose.deg * pose.sploot
        return RigCamera(sinElev: sin(elevation), cosElev: cos(elevation))
    }

    @inline(__always)
    func project(_ v: Vec3) -> (x: Double, y: Double, depth: Double) {
        (x: v.x, y: v.z * sinElev - v.y * cosElev, depth: v.z * cosElev + v.y * sinElev)
    }
}

/// Complete analytical IK solution produced by `CatRigSolver.solve(_:)` (`fA` in `rig.js`).
public struct SolvedCatRig: Sendable {
    public let root: Vec3
    public let pelvis: Vec3
    public let spine: Vec3
    public let chest: Vec3
    public let neck: Vec3
    public let head: Vec3
    public let earL: SolvedEar
    public let earR: SolvedEar
    public let legFL: SolvedLeg
    public let legFR: SolvedLeg
    public let legBL: SolvedLeg
    public let legBR: SolvedLeg
    public let tail: [Vec3] // tailN + 1 = 13 points

    public let headAxisX: Vec3
    public let headAxisY: Vec3
    public let headAxisZ: Vec3

    // Internal solver intermediates used by `CatRenderer` (`e._` in `rig.js`)
    let camera: RigCamera
    let torsoScale: Double
    public let frame: CatRootFrame
    public let mid: Vec3
    public let neckCtl: Vec3
    public let back: Vec3
    public let up: Double
    public let spineLen: Double

    @inline(__always)
    public func headPoint(_ x: Double, _ y: Double, _ z: Double) -> Vec3 {
        Vec3(
            head.x + headAxisX.x * x + headAxisY.x * y + headAxisZ.x * z,
            head.y + headAxisX.y * x + headAxisY.y * y + headAxisZ.y * z,
            head.z + headAxisX.z * x + headAxisY.z * y + headAxisZ.z * z
        )
    }

    @inline(__always)
    public static func tailRadius(_ index: Double) -> Double {
        let u = pow(index / Double(CatRigSpec.tailN), 0.9)
        return CatRigSpec.tailR0 + (CatRigSpec.tailR1 - CatRigSpec.tailR0) * u
    }
}

/// Analytical IK & rig solver ported 1:1 from `rig.js` (`fA`, `YV`, `LA`, `CA`, `dq`).
public enum CatRigSolver {
    @inline(__always)
    private static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double {
        v < lo ? lo : (v > hi ? hi : v)
    }

    @inline(__always)
    private static func smooth(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
        let f = clamp((x - e0) / (e1 - e0), 0, 1)
        return f * f * (3.0 - 2.0 * f)
    }

    @inline(__always)
    private static func mix(_ a: Double, _ b: Double, _ t: Double) -> Double {
        a + (b - a) * t
    }

    /// Ear profile curve (`eq` and `CA` in `rig.js`).
    public static func earSlice(side: Double, ear: CatPose.Ear, depth y: Double) -> EarSlice {
        @inline(__always) func curve(_ e: Double, _ r: Double, _ p: Double) -> Double {
            r * pow(1.0 - pow(1.0 - min(e / 34.0, 1.0), p), 0.86)
        }
        let fo = 1.0 + curve(y, 10.4, 1.9)
        let fi = 1.0 + curve(y, 12.5, 1.6)
        let fth = 1.0 + curve(y, 9.5, 1.5)
        let k = smooth(-34.0, -10.0, -y)

        let ax = CatRigSpec.earTipX + (fo - fi) * 0.5
        let ay = CatRigSpec.earTipY - y
        let az = CatRigSpec.earTipZ + 0.06 * y
        let g = 15.0, e = 13.0, s = -2.0
        let pitchAng = -ear.pitch * k
        let splayAng = -ear.splay * k

        var w = ax - g
        var t = ay - e
        var ma = az - s
        let cp = cos(pitchAng), sp = sin(pitchAng)
        let cs = cos(splayAng), ss = sin(splayAng)

        var tmp = t * cp - ma * sp
        ma = t * sp + ma * cp
        t = tmp

        tmp = w * cs - t * ss
        t = w * ss + t * cs
        w = tmp

        return EarSlice(
            x: side * (g + w),
            y: e + t,
            z: s + ma,
            hw: (fo + fi) * 0.5,
            th: fth,
            a: pitchAng,
            b: side * splayAng
        )
    }

    /// 2-bone analytical leg IK (`YV` in `rig.js`).
    private static func solveTwoBoneIK(
        hip: Vec3,
        target: Vec3,
        upperLen rawUpper: Double,
        lowerLen rawLower: Double,
        bendHint: Vec3
    ) -> (knee: Vec3, paw: Vec3) {
        var upperLen = rawUpper
        var lowerLen = rawLower
        var diff = target - hip
        var dist = diff.length
        let maxReach = (upperLen + lowerLen) * 0.985
        var clampedTarget = target

        if dist > maxReach {
            let stretch = min(dist / maxReach, 1.7)
            upperLen *= stretch
            lowerLen *= stretch
            if dist > maxReach * 1.7 {
                clampedTarget = hip + diff * (maxReach * 1.7 / dist)
                diff = clampedTarget - hip
                dist = maxReach * 1.7
            }
        }

        let dir = diff.normalized(fallback: Vec3(0, -1, 0))
        let safeDist = max(dist, abs(upperLen - lowerLen) + 0.5)
        var pole = bendHint - dir * bendHint.dot(dir)
        if pole.length < 0.05 {
            pole = Vec3(0, 1, 0) - dir * dir.y
        }
        pole = pole.normalized(fallback: Vec3(0, 1, 0))

        let along = clamp((upperLen * upperLen - lowerLen * lowerLen + safeDist * safeDist) / (2.0 * safeDist), -upperLen, upperLen)
        let perp = max(0.0, upperLen * upperLen - along * along).squareRoot()
        let knee = hip + dir * along + pole * perp
        return (knee, clampedTarget)
    }

    /// Exact orthographic elevated 22° projection in Canvas 2D Y-down rig space (`dq` in `rig.js`).
    @inline(__always)
    public static func projectRigYDown(_ v: Vec3) -> (x: Double, y: Double, depth: Double) {
        RigCamera.standard.project(v)
    }

    /// Solves the complete articulated 3D skeleton for `pose` (`fA` in `rig.js`).
    public static func solve(_ pose: CatPose) -> SolvedCatRig {
        var frame = CatRootFrame(root: pose.root)
        let fPelvis = Vec3(pose.pelvis.x, pose.pelvis.y, pose.pelvis.z)
        let fChest = Vec3(pose.chest.x, pose.chest.y, pose.chest.z)
        let spineVec = fChest - fPelvis
        let spineDir = spineVec.normalized()
        let spineLen = spineVec.length
        let upFactor = smooth(0.05, 0.85, spineDir.y)

        let fwd = Vec3(spineVec.x, 0, max(spineVec.z, -6.0) + 9.0 + 6.0 * upFactor).normalized()
        let sideAxis = Vec3(fwd.z, 0, -fwd.x)

        func torsoOffset(_ origin: Vec3, side: Double, width: Double, drop: Double, forward: Double, roll: Double) -> Vec3 {
            let cr = cos(roll)
            let sr = sin(roll)
            let kv = side * width
            let uv = -drop
            let fv = kv * cr - uv * sr
            let gv = kv * sr + uv * cr
            return Vec3(origin.x, origin.y + gv, origin.z) + sideAxis * fv + fwd * forward
        }

        var backVec = Vec3(-fwd.x * upFactor, 1.0 - upFactor, -fwd.z * upFactor)
        backVec = (backVec - spineDir * backVec.dot(spineDir)).normalized(fallback: Vec3(0, 1, 0))
        let arch = clamp(1.5 + (28.0 - spineLen) * 0.35, -2.0, 7.0)
        let midLocal = fPelvis.lerped(to: fChest, t: 0.5) + backVec * arch

        // Automatic body lift so pelvis/chest never sink below ground during pitch/roll/squash
        let minTorsoY = min(frame.pt(fPelvis).y - pose.root.y, frame.pt(fChest).y - pose.root.y)
        frame.lift = max(0.0, 8.0 - minTorsoY)

        // Head orientation & auto floor clearance
        let h = pose.head
        let cy = cos(h.yaw), sy = sin(h.yaw)
        let cp = cos(h.pitch), sp = sin(h.pitch)
        let cr = cos(h.roll), sr = sin(h.roll)
        @inline(__always)
        func headRot(_ nx: Double, _ ny: Double, _ nz: Double) -> Vec3 {
            let pa = nx * cr - ny * sr
            let cq = nx * sr + ny * cr
            let dq = cq * cp - nz * sp
            let nq = cq * sp + nz * cp
            return Vec3(pa * cy + nq * sy, dq, -pa * sy + nq * cy)
        }

        let uHead = CatRigSpec.headScale
        let axisX = frame.vec(headRot(uHead, 0, 0))
        let axisY = frame.vec(headRot(0, uHead, 0))
        let axisZ = frame.vec(headRot(0, 0, uHead))
        var headPos = frame.pt(fChest.lerped(to: Vec3(h.x, h.y, h.z), t: CatRigSpec.headPull))
        let sk = CatRigSpec.skull
        let skullHalfHeight = hypot(hypot(axisX.y * sk.0, axisY.y * sk.1), axisZ.y * sk.2)
        headPos.y += max(0.0, skullHalfHeight - (headPos.y - pose.root.y))

        @inline(__always)
        func hp(_ x: Double, _ y: Double, _ z: Double) -> Vec3 {
            Vec3(
                headPos.x + axisX.x * x + axisY.x * y + axisZ.x * z,
                headPos.y + axisX.y * x + axisY.y * y + axisZ.y * z,
                headPos.z + axisX.z * x + axisY.z * y + axisZ.z * z
            )
        }

        // Solve 4 articulated legs
        func solveLeg(side: Double, isFront: Bool, target: CatPose.LegTarget) -> SolvedLeg {
            let hipLocal = isFront
                ? torsoOffset(fChest, side: side, width: 8.6, drop: 5.0 + 1.0 * upFactor, forward: 1.0 + 9.5 * upFactor, roll: pose.chest.roll)
                : torsoOffset(fPelvis, side: side, width: 9.2 + 2.0 * upFactor, drop: 5.0 - 4.0 * upFactor, forward: 2.5 * upFactor, roll: pose.pelvis.roll)
            let liftFactor = smooth(4.0, 16.0, target.y)
            let curlVal = clamp(target.curl, 0.0, 1.0)
            let baseFootDir = (Vec3(0.1 * side, 0, 1) + fwd * 0.6).normalized()
            let pawTarget = Vec3(target.x, target.y + 4.6, target.z)
            let limbDir = (pawTarget - hipLocal).normalized(fallback: Vec3(0, -1, 0))
            let bendCross = limbDir.cross(sideAxis)
            let bendSign = isFront ? -1.0 : 1.0
            let sideDotSq = limbDir.dot(sideAxis) * limbDir.dot(sideAxis)
            let bendHint = Vec3(bendCross.x * bendSign, bendCross.y * bendSign, bendCross.z * bendSign)
                + (isFront ? Vec3(0, 1, 0) : fwd) * (0.7 * bendSign * sideDotSq)
                + sideAxis * (0.28 * side)

            let ik = isFront
                ? solveTwoBoneIK(hip: hipLocal, target: pawTarget, upperLen: CatRigSpec.upper, lowerLen: CatRigSpec.fore, bendHint: bendHint)
                : solveTwoBoneIK(hip: hipLocal, target: pawTarget, upperLen: CatRigSpec.thigh, lowerLen: CatRigSpec.shin, bendHint: bendHint)

            let shinDir = ((ik.paw - ik.knee).normalized(fallback: Vec3(0, -1, 0)) + fwd * (isFront ? 0.9 : 0.0)).normalized()
            var footDir = baseFootDir.lerped(to: shinDir, t: liftFactor * 0.85).normalized(fallback: baseFootDir)
            footDir = footDir.lerped(to: Vec3(0, -1, -0.25), t: curlVal * 0.8).normalized(fallback: baseFootDir)
            if !isFront, pose.sploot > 0 {
                // Turn out through the side, keeping both soles on the floor.
                let turn = 2.38 * pose.sploot
                footDir = footDir.rotated(around: Vec3(0, 1, 0), by: side * turn)
            }
            var footLocal = ik.paw + footDir * 1.8
            footLocal.y -= 0.2

            return SolvedLeg(
                hip: frame.pt(hipLocal),
                knee: frame.pt(ik.knee),
                paw: frame.pt(ik.paw),
                foot: frame.pt(footLocal),
                toe: frame.pt(footLocal + footDir * 6.5),
                dir: footDir,
                side: side,
                isFront: isFront,
                floor: frame.pt(Vec3(target.x, target.y, target.z))
            )
        }

        let legFL = solveLeg(side: 1, isFront: true, target: pose.legFL)
        let legFR = solveLeg(side: -1, isFront: true, target: pose.legFR)
        let legBL = solveLeg(side: 1, isFront: false, target: pose.legBL)
        let legBR = solveLeg(side: -1, isFront: false, target: pose.legBR)

        // Solve 12-segment ground-colliding tail
        let tailP = pose.tail
        let tailN = CatRigSpec.tailN
        let segLen = CatRigSpec.tailLen / Double(tailN)

        var tTan = Vec3(-fwd.x * cos(tailP.lift), sin(tailP.lift), -fwd.z * cos(tailP.lift))
        var tUp = Vec3(fwd.x * sin(tailP.lift), cos(tailP.lift), fwd.z * sin(tailP.lift))
        tTan = tTan.rotated(around: Vec3(0, 1, 0), by: -tailP.side)
        tUp = tUp.rotated(around: Vec3(0, 1, 0), by: -tailP.side)

        let tailBaseLocal = fPelvis + spineDir * (-9.0 - 1.0 * upFactor) + fwd * (-3.0 - 7.0 * upFactor) + backVec * (3.0 * (1.0 - upFactor))
        tTan = frame.dir(tTan)
        tUp = frame.dir(tUp)

        var tailPts: [Vec3] = []
        tailPts.reserveCapacity(tailN + 1)
        var p0 = frame.pt(tailBaseLocal)
        let rootY = pose.root.y
        let groundWeight = clamp(tailP.ground, 0.0, 1.0)
        if groundWeight > 0 {
            p0.y = max(p0.y, mix(p0.y, rootY + SolvedCatRig.tailRadius(0), groundWeight))
        }
        tailPts.append(p0)

        var prevWave = 0.0
        var horizDir: (x: Double, z: Double)
        do {
            let initH = frame.dir(Vec3(-fwd.x, 0, -fwd.z).rotated(around: Vec3(0, 1, 0), by: -tailP.side))
            let lenH = hypot(initH.x, initH.z)
            horizDir = lenH > 0.05 ? (initH.x / lenH, initH.z / lenH) : (0, 1)
        }

        for idx in 1...tailN {
            let latAxis = tUp.cross(tTan)
            let u = Double(idx) / Double(tailN)
            let waveVal = tailP.wave * sin(tailP.phase - 3.6 * u) * (0.15 + 0.85 * u)
            // On the floor, the root stays between the hind legs and the tip curls freely.
            let midU = (Double(idx) - 0.5) / Double(tailN)
            let dSide = tailP.curlSide / Double(tailN) * mix(1, 3 * midU * midU, pose.sploot) + (waveVal - prevWave)
            let dUp = tailP.curlUp / Double(tailN)
            prevWave = waveVal

            let tanSide = (tTan + latAxis * (-tan(clamp(dSide, -1.2, 1.2)))).normalized()
            let tanCurved = Vec3(tanSide.x * cos(dUp), tanSide.y * cos(dUp), tanSide.z * cos(dUp)) + tUp * sin(dUp)
            tUp = (tUp - tanSide * (sin(dUp) / max(0.2, cos(dUp)))).normalized()
            tTan = tanCurved.normalized()
            tUp = (tUp - tTan * tUp.dot(tTan)).normalized()

            let prevPt = tailPts[idx - 1]
            var nextPt = prevPt + tTan * segLen
            let floorY = rootY + SolvedCatRig.tailRadius(Double(idx))

            if groundWeight > 0 && nextPt.y < floorY {
                let rawPt = nextPt
                let rawUp = tUp
                let pen = min(1.0, (floorY - nextPt.y) / segLen)
                let clampedY = mix(nextPt.y, floorY, groundWeight)
                let dy = clamp(clampedY - prevPt.y, -segLen, segLen)
                let horizLen = max(0.05, segLen * segLen - dy * dy).squareRoot()
                let push = max(0.0, 0.45 - (tTan.x * horizDir.x + tTan.z * horizDir.z))
                var hx = tTan.x + horizDir.x * push
                var hz = tTan.z + horizDir.z * push
                let hNorm = hypot(hx, hz)
                if hNorm > 1e-6 {
                    hx /= hNorm
                    hz /= hNorm
                } else {
                    hx = horizDir.x
                    hz = horizDir.z
                }
                nextPt = Vec3(prevPt.x + hx * horizLen, clampedY, prevPt.z + hz * horizLen)
                tTan = (nextPt - prevPt).normalized()
                tUp = tUp + Vec3(0, 1, 0) * (3.0 * pen * groundWeight)
                tUp = (tUp - tTan * tUp.dot(tTan)).normalized(fallback: Vec3(0, 1, 0))
                if groundWeight < 1.0 {
                    nextPt = rawPt.lerped(to: nextPt, t: groundWeight)
                    tTan = (nextPt - prevPt).normalized()
                    tUp = rawUp.lerped(to: tUp, t: groundWeight)
                    tUp = (tUp - tTan * tUp.dot(tTan)).normalized(fallback: rawUp)
                }
            }

            let curHoriz = hypot(tTan.x, tTan.z)
            let blendX = horizDir.x * (1.0 - curHoriz) + tTan.x
            let blendZ = horizDir.z * (1.0 - curHoriz) + tTan.z
            let blendLen = hypot(blendX, blendZ)
            if blendLen > 1e-6 {
                horizDir = (blendX / blendLen, blendZ / blendLen)
            }
            tailPts.append(nextPt)
        }

        let pelvisW = frame.pt(fPelvis)
        let chestW = frame.pt(fChest)
        let spineW = frame.pt(fPelvis.lerped(to: fChest, t: 0.5).lerped(to: midLocal, t: 0.5))
        let neckCtlLocal = fChest + spineDir * 6.0
        let neckCtlW = frame.pt(neckCtlLocal)
        let neckW = neckCtlW.lerped(to: headPos, t: 0.45)

        func solveEar(side: Double, ear: CatPose.Ear) -> SolvedEar {
            let tipS = earSlice(side: side, ear: ear, depth: 0)
            let baseS = earSlice(side: side, ear: ear, depth: CatRigSpec.earH)
            return SolvedEar(
                base: hp(baseS.x, baseS.y, baseS.z),
                tip: hp(tipS.x, tipS.y, tipS.z)
            )
        }

        return SolvedCatRig(
            root: Vec3(pose.root.x, pose.root.y, pose.root.z),
            pelvis: pelvisW,
            spine: spineW,
            chest: chestW,
            neck: neckW,
            head: headPos,
            earL: solveEar(side: 1, ear: pose.earL),
            earR: solveEar(side: -1, ear: pose.earR),
            legFL: legFL,
            legFR: legFR,
            legBL: legBL,
            legBR: legBR,
            tail: tailPts,
            headAxisX: axisX,
            headAxisY: axisY,
            headAxisZ: axisZ,
            camera: .forPose(pose),
            torsoScale: clamp(pow(28.0 / max(spineLen, 8.0), 0.25), 0.93, 1.13) * (1 + 0.32 * pose.sploot),
            frame: frame,
            mid: frame.pt(midLocal),
            neckCtl: neckCtlW,
            back: frame.dir(backVec),
            up: upFactor,
            spineLen: spineLen
        )
    }
}

// MARK: - Projection & Paw-Hotspot Alignment

/// Projected 2D point + depth & scale returned by `CatProjection`.
public struct ProjectedPoint: Sendable {
    public var point: CGPoint
    public var depth: Double
    public var scale: Double

    public init(point: CGPoint, depth: Double, scale: Double) {
        self.point = point
        self.depth = depth
        self.scale = scale
    }
}

/// 3D-to-2D orthographic camera projection matching `CatRig` (22° elevation, Y-up CoreGraphics).
public struct CatProjection: Sendable {
    public let center: CGPoint
    public let pixelsPerUnit: Double
    public let yaw: Double
    public let bodyRoll: Double
    public let bodyPitch: Double
    public let rootOffset: Vec3
    public let cameraPitch: Double

    public init(
        center: CGPoint,
        pixelsPerUnit: Double,
        yaw: Double,
        bodyRoll: Double = 0,
        bodyPitch: Double = 0,
        rootOffset: Vec3 = .zero,
        cameraPitch: Double = CatRigSpec.elevationRad
    ) {
        self.center = center
        self.pixelsPerUnit = pixelsPerUnit
        self.yaw = yaw
        self.bodyRoll = bodyRoll
        self.bodyPitch = bodyPitch
        self.rootOffset = rootOffset
        self.cameraPitch = cameraPitch
    }

    /// Standard anchor Y offset below rect midY used identically by `CatRenderer` and paw-hotspot alignment.
    public static let renderAnchorYFactor: Double = 0.56

    /// Scale multiplier converting `CatRig` coordinates into points.
    @inlinable
    public static func rigScale(for pixelsPerUnit: Double) -> Double {
        pixelsPerUnit / CatRigSpec.rigUnitsPerUnit
    }

    /// Local 3D contact point directly at the cat's front-paw reach (`z = 41.8` rig units).
    public static func pawContactAnchor(for clip: CatClip) -> Vec3 {
        Vec3(0.0, 0.0, CatRigSpec.pawReachRigUnits)
    }

    /// Transforms a rig-space point (`CatRig` units) into world space after roll/pitch/offset/yaw.
    @inlinable
    public func toWorld(_ local: Vec3) -> Vec3 {
        var v = local
        if abs(bodyRoll) > 1e-5 { v = v.rotatedZ(bodyRoll) }
        if abs(bodyPitch) > 1e-5 { v = v.rotatedX(bodyPitch) }
        v = v + rootOffset
        return v.rotatedY(yaw)
    }

    /// Projects a rig-space 3D point into CoreGraphics (Y-up) 2D coordinates.
    @inlinable
    public func project(_ local: Vec3) -> ProjectedPoint {
        let w = toWorld(local)
        let cosP = cos(cameraPitch)
        let sinP = sin(cameraPitch)
        let rigS = Self.rigScale(for: pixelsPerUnit)

        let cx = w.x
        let cy = w.y * cosP - w.z * sinP
        let cz = w.y * sinP + w.z * cosP

        let screenX = center.x + CGFloat(cx * rigS)
        let screenY = center.y + CGFloat(cy * rigS)
        return ProjectedPoint(point: CGPoint(x: screenX, y: screenY), depth: cz, scale: 1.0)
    }

    /// Returns the exact screen-space displacement from a render rect's center `(midX, midY)`
    /// to the given rig-space 3D point (e.g. front paw strike point), matching `CatRenderer.draw`.
    public static func screenOffsetFromCenter(
        localPoint: Vec3,
        yaw: Double,
        pixelsPerUnit: Double,
        bodyRoll: Double = 0,
        bodyPitch: Double = 0,
        rootOffset: Vec3 = .zero
    ) -> CGPoint {
        let proj = CatProjection(
            center: CGPoint(x: 0, y: -CGFloat(pixelsPerUnit * renderAnchorYFactor)),
            pixelsPerUnit: pixelsPerUnit,
            yaw: yaw,
            bodyRoll: bodyRoll,
            bodyPitch: bodyPitch,
            rootOffset: rootOffset
        )
        return proj.project(localPoint).point
    }
}
