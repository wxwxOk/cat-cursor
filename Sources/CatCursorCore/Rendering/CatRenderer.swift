import Foundation
import CoreGraphics

/// Coat palette matching cat-cursor-xi.vercel.app `CatRig.COATS` (plus Snow, Tuxedo, and Gray Tabby).
public struct CatPalette: Sendable {
    public let fur: CGColor
    public let rim: CGColor
    public let eye: CGColor
    public let lid: CGColor
    public let pupil: CGColor?
    public let spinLight: (Double, Double, Double)
    public let spinDark: (Double, Double, Double)
    public let stripe: CGColor?
    public let mouth: CGColor
    public let sticker: CGColor

    private static func hex(_ rgb: UInt32, alpha: CGFloat = 1.0) -> CGColor {
        let r = CGFloat((rgb >> 16) & 0xFF) / 255.0
        let g = CGFloat((rgb >> 8) & 0xFF) / 255.0
        let b = CGFloat(rgb & 0xFF) / 255.0
        return CGColor(srgbRed: r, green: g, blue: b, alpha: alpha)
    }

    public static let colInk = hex(0x050505)
    public static let colSticker = hex(0xF6F6F3)
    public static let colAmber = hex(0xEAB73C)
    public static let colGrey = hex(0x8D8D8D)

    private static let palettes = Dictionary(uniqueKeysWithValues: CatCoat.allCases.map { ($0, makePalette($0)) })

    public static func palette(for coat: CatCoat) -> CatPalette { palettes[coat]! }

    private static func makePalette(_ coat: CatCoat) -> CatPalette {
        switch coat {
        case .black:
            // Exact `QV.black` from cat-cursor-xi.vercel.app
            return CatPalette(
                fur: hex(0x050505),
                rim: hex(0x414141),
                eye: hex(0xEAB73C),
                lid: hex(0xEAB73C),
                pupil: nil,
                spinLight: (255, 255, 255),
                spinDark: (62, 62, 62),
                stripe: nil,
                mouth: hex(0xA32A38),
                sticker: hex(0xF6F6F3)
            )
        case .orange:
            // Exact `QV.orange` from cat-cursor-xi.vercel.app
            return CatPalette(
                fur: hex(0xEE8E35),
                rim: hex(0xB4520F),
                eye: hex(0xFFF3D6),
                lid: hex(0x4A1F06),
                pupil: hex(0x1D0D04),
                spinLight: (255, 255, 255),
                spinDark: (190, 92, 20),
                stripe: hex(0xC55F14),
                mouth: hex(0x6B1420),
                sticker: hex(0xF6F6F3)
            )
        case .tuxedo:
            return CatPalette(
                fur: hex(0x101116),
                rim: hex(0x4D505C),
                eye: hex(0xEAB73C),
                lid: hex(0xEAB73C),
                pupil: nil,
                spinLight: (255, 255, 255),
                spinDark: (72, 74, 84),
                stripe: nil,
                mouth: hex(0xA32A38),
                sticker: hex(0xF6F6F3)
            )
        case .white:
            return CatPalette(
                fur: hex(0xF7F5F0),
                rim: hex(0xCBC7BE),
                eye: hex(0x285B8E),
                lid: hex(0x3D3A35),
                pupil: hex(0x162E47),
                spinLight: (70, 70, 74),
                spinDark: (205, 202, 196),
                stripe: nil,
                mouth: hex(0xB84A5A),
                sticker: hex(0xDCDAD4)
            )
        case .gray:
            return CatPalette(
                fur: hex(0x888D96),
                rim: hex(0x5E636C),
                eye: hex(0xFAF6E6),
                lid: hex(0x2A2D33),
                pupil: hex(0x1B1E22),
                spinLight: (255, 255, 255),
                spinDark: (92, 96, 106),
                stripe: hex(0x4E535E),
                mouth: hex(0x8F2D3A),
                sticker: hex(0xF6F6F3)
            )
        }
    }
}

// MARK: - Thread-Local Reusable SDF & Ellipsoid Scratch Workspace

final class RigWorkspace {
    static let maxEllipsoids = 160
    static let numDirs = 48
    static let partBody = 0
    static let partTail = 5
    static let partSkull = 6
    static let partEarL = 7
    static let partEarR = 8
    static let sdfPad: Double = 7.0
    static let sdfFar: Float = 30.0

    struct Span {
        let part: Int
        let a: Int
        let b: Int
        let rim: Int
    }

    // Precomputed unit circle directions (48 angles)
    let cosDir: [Double]
    let sinDir: [Double]

    // Ellipsoid arrays (`IA` entries)
    var count: Int = 0
    var spans: [Span] = []
    var chestAt: Int = 0

    var part = [UInt8](repeating: 0, count: maxEllipsoids)
    var wy = [Double](repeating: 0, count: maxEllipsoids)
    var cx = [Double](repeating: 0, count: maxEllipsoids)
    var cy = [Double](repeating: 0, count: maxEllipsoids)
    var cz = [Double](repeating: 0, count: maxEllipsoids)
    var rad2 = [Double](repeating: 0, count: maxEllipsoids)
    var approxR = [Double](repeating: 0, count: maxEllipsoids)
    var cxx = [Double](repeating: 0, count: maxEllipsoids)
    var cxy = [Double](repeating: 0, count: maxEllipsoids)
    var cyy = [Double](repeating: 0, count: maxEllipsoids)
    var cxz = [Double](repeating: 0, count: maxEllipsoids)
    var cyz = [Double](repeating: 0, count: maxEllipsoids)
    var inv00 = [Double](repeating: 0, count: maxEllipsoids)
    var inv01 = [Double](repeating: 0, count: maxEllipsoids)
    var inv11 = [Double](repeating: 0, count: maxEllipsoids)
    var dzx = [Double](repeating: 0, count: maxEllipsoids)
    var dzy = [Double](repeating: 0, count: maxEllipsoids)
    var zVar = [Double](repeating: 0, count: maxEllipsoids)

    // Shadow ellipse arrays
    var shX = [Double](repeating: 0, count: maxEllipsoids)
    var shZ = [Double](repeating: 0, count: maxEllipsoids)
    var shXX = [Double](repeating: 0, count: maxEllipsoids)
    var shXZ = [Double](repeating: 0, count: maxEllipsoids)
    var shZZ = [Double](repeating: 0, count: maxEllipsoids)
    var shMinR = [Double](repeating: 0, count: maxEllipsoids)

    // Projected directional support caches (`maxEllipsoids * 48`)
    var supX = [Double](repeating: 0, count: maxEllipsoids * numDirs)
    var supY = [Double](repeating: 0, count: maxEllipsoids * numDirs)
    var supD = [Double](repeating: 0, count: maxEllipsoids * numDirs)
    var supAux = [Double](repeating: 0, count: maxEllipsoids * numDirs)

    // SDF grid buffers
    var gridW: Int = 0
    var gridH: Int = 0
    var gridX0: Double = 0
    var gridY0: Double = 0
    var gridStep: Double = 1.0
    var gridCap: Int = 0

    var partSDF: [[Float]] = []
    var mergedSDF: [Float] = []
    var sharpSDF: [Float] = []
    var blurTmp: [Float] = []
    var msNext: [Int32] = []

    init() {
        var c = [Double](repeating: 0, count: Self.numDirs)
        var s = [Double](repeating: 0, count: Self.numDirs)
        let tau = Double.pi * 2.0
        for i in 0..<Self.numDirs {
            let ang = Double(i) / Double(Self.numDirs) * tau
            c[i] = cos(ang)
            s[i] = sin(ang)
        }
        self.cosDir = c
        self.sinDir = s
        self.spans.reserveCapacity(24)
    }

    static func current() -> RigWorkspace {
        let key = "CatCursorCore.RigWorkspace"
        if let existing = Thread.current.threadDictionary[key] as? RigWorkspace {
            return existing
        }
        let ws = RigWorkspace()
        Thread.current.threadDictionary[key] = ws
        return ws
    }

    /// Bound both the projected silhouette and all shadow layers. Keep the
    /// full viewport for decorations, which can extend independently of the rig.
    func liveSize(canvas: CGSize, pose: CatPose, ppu: Double, scale: Double,
                  options: CatRenderer.RenderOptions) -> CGSize {
        let unit = CatProjection.rigScale(for: ppu)
        guard !options.showBones, !options.showPlatform, !pose.fx.isVisible,
              pose.spinner.alpha <= 0.01, unit * scale <= 3,
              options.stickerOutlineScale <= 1 else { return canvas }
        let offset = ppu * CatProjection.renderAnchorYFactor
        let shadow = pose.shadow.scale
        var extentX = 0.0, extentY = 0.0
        for i in 0..<count {
            // The contour grid ends sdfPad + one grid step beyond the hull.
            // Extra space covers the antialiased edges, rim and shadow filter.
            extentX = max(extentX, (abs(cx[i]) + cxx[i].squareRoot() + 12) * unit)
            extentY = max(extentY, abs(cy[i] * unit + offset) + (cyy[i].squareRoot() + 12) * unit)
            let pad = 4.5 * (0.55 + max(0, wy[i]) / 38)
            let sx = pose.root.x + (shX[i] - pose.root.x) * shadow
            let sz = pose.root.z + (shZ[i] - pose.root.z) * shadow
            extentX = max(extentX, (abs(sx) + shXX[i].squareRoot() * shadow + pad) * unit)
            extentY = max(extentY, abs(sz * unit * CatRigSpec.sinElev + offset)
                          + (shZZ[i].squareRoot() * shadow + pad) * unit * CatRigSpec.sinElev)
        }
        // Equal, integral insets preserve the subpixel phase. Use 16 pt blocks
        // to keep the layer image size stable through small pose changes.
        func side(_ full: Double, _ edge: Double) -> Double {
            let half = max(edge + 4, 1.35 * ppu)
            return full - 2 * max(0, floor(full * 0.5 - ceil(half / 16) * 16))
        }
        return CGSize(width: side(canvas.width, extentX), height: side(canvas.height, extentY))
    }

    func ensureGrid(scale: Double, allocate: Bool = true) {
        var minX = 1e9, minY = 1e9, maxX = -1e9, maxY = -1e9
        for i in 0..<count {
            let rx = cxx[i].squareRoot()
            let ry = cyy[i].squareRoot()
            minX = min(minX, cx[i] - rx)
            maxX = max(maxX, cx[i] + rx)
            minY = min(minY, cy[i] - ry)
            maxY = max(maxY, cy[i] + ry)
        }
        let step = scale > 3.0 ? 0.55 : min(max(3.2 / scale, 1.0), 1.25)
        gridStep = step
        gridX0 = floor((minX - Self.sdfPad) / step) * step
        gridY0 = floor((minY - Self.sdfPad) / step) * step
        gridW = Int(ceil((maxX + Self.sdfPad - gridX0) / step)) + 1
        gridH = Int(ceil((maxY + Self.sdfPad - gridY0) / step)) + 1
        let total = gridW * gridH
        if allocate && total > gridCap {
            gridCap = Int(ceil(Double(total) * 1.3))
            partSDF = (0..<9).map { _ in [Float](repeating: Self.sdfFar, count: gridCap) }
            mergedSDF = [Float](repeating: Self.sdfFar, count: gridCap)
            sharpSDF = [Float](repeating: Self.sdfFar, count: gridCap)
            blurTmp = [Float](repeating: Self.sdfFar, count: gridCap)
            msNext = [Int32](repeating: -1, count: gridCap * 2)
        }
    }

    @inline(__always)
    func pushEllipsoid(
        partId: Int,
        pos r: Vec3,
        cxx inXX: Double,
        cxy inXY: Double,
        cxz inXZ: Double,
        cyy inYY: Double,
        cyz inYZ: Double,
        czz inZZ: Double,
        floorY g: Double?
    ) -> Int {
        let idx = count
        count += 1
        var y = inXX, f = inXY, k = inXZ, a = inYY, i = inYZ, h = inZZ
        if let floorY = g {
            let m = a.squareRoot()
            let p = r.y - floorY
            if p < m {
                let j = max(0.3, p / m)
                let u = pow(j, -0.22)
                f *= j * u
                i *= j * u
                a *= j * j
                y *= u * u
                k *= u * u
                h *= u * u
            }
        }
        let sinE = CatRigSpec.sinElev
        let cosE = CatRigSpec.cosElev

        part[idx] = UInt8(partId)
        wy[idx] = r.y
        cx[idx] = r.x
        cy[idx] = r.z * sinE - r.y * cosE
        cz[idx] = r.z * cosE + r.y * sinE

        let s00 = y
        let s01 = k * sinE - f * cosE
        let s11 = h * sinE * sinE - 2.0 * i * sinE * cosE + a * cosE * cosE
        let s02 = k * cosE + f * sinE
        let s12 = h * sinE * cosE + i * (sinE * sinE - cosE * cosE) - a * sinE * cosE
        let s22 = h * cosE * cosE + 2.0 * i * sinE * cosE + a * sinE * sinE

        cxx[idx] = s00
        cxy[idx] = s01
        cyy[idx] = s11
        cxz[idx] = s02
        cyz[idx] = s12

        let det = max(s00 * s11 - s01 * s01, 1e-6)
        let i00 = s11 / det
        let i01 = -s01 / det
        let i11 = s00 / det
        inv00[idx] = i00
        inv01[idx] = i01
        inv11[idx] = i11

        let mx = i00 * s02 + i01 * s12
        let my = i01 * s02 + i11 * s12
        dzx[idx] = mx
        dzy[idx] = my
        zVar[idx] = max(0.0, s22 - (mx * s02 + my * s12))
        rad2[idx] = s00 + s11
        approxR[idx] = ((s00 + s11) * 0.5).squareRoot()

        // Ground shadow covariance (`L = 0.34, j = 0.13, EA = 34`)
        let b = exp(-max(0.0, r.y) / 34.0)
        let lx = 0.34 * b
        let lz = 0.13 * b
        let q = 34.0 * (1.0 - b)
        shX[idx] = r.x + 0.34 * q
        shZ[idx] = r.z + 0.13 * q
        let wxx = y + 2.0 * lx * f + lx * lx * a
        let wxz = k + lx * i + lz * f + lx * lz * a
        let wzz = h + 2.0 * lz * i + lz * lz * a
        shXX[idx] = wxx
        shXZ[idx] = wxz
        shZZ[idx] = wzz
        let midEig = (wxx + wzz) * 0.5
        let spreadEig = hypot((wxx - wzz) * 0.5, wxz)
        shMinR[idx] = max(0.0, partId >= Self.partEarL ? (midEig + spreadEig) : (midEig - spreadEig)).squareRoot()
        return idx
    }

    func buildEllipsoids(rig: SolvedCatRig, pose: CatPose, hi: Bool) {
        count = 0
        spans.removeAll(keepingCapacity: true)

        let frame = rig.frame
        let up = rig.up
        let rootY = pose.root.y
        let s0 = frame.vec(Vec3(1, 0, 0))
        let s1 = frame.vec(Vec3(0, 1, 0))
        let s2 = frame.vec(Vec3(0, 0, 1))
        let m00 = s0.x * s0.x + s1.x * s1.x + s2.x * s2.x
        let m01 = s0.x * s0.y + s1.x * s1.y + s2.x * s2.y
        let m02 = s0.x * s0.z + s1.x * s1.z + s2.x * s2.z
        let m11 = s0.y * s0.y + s1.y * s1.y + s2.y * s2.y
        let m12 = s0.y * s0.z + s1.y * s1.z + s2.y * s2.z
        let m22 = s0.z * s0.z + s1.z * s1.z + s2.z * s2.z

        @inline(__always)
        func addSphere(_ partId: Int, _ pos: Vec3, _ r: Double, floorY: Double?) {
            let r2 = r * r
            _ = pushEllipsoid(
                partId: partId, pos: pos,
                cxx: m00 * r2, cxy: m01 * r2, cxz: m02 * r2,
                cyy: m11 * r2, cyz: m12 * r2, czz: m22 * r2,
                floorY: floorY
            )
        }

        @inline(__always)
        func addOriented(_ partId: Int, _ pos: Vec3, _ ax: Vec3, _ ay: Vec3, _ az: Vec3, _ rx: Double, _ ry: Double, _ rz: Double) {
            let x2 = rx * rx, y2 = ry * ry, z2 = rz * rz
            _ = pushEllipsoid(
                partId: partId, pos: pos,
                cxx: ax.x * ax.x * x2 + ay.x * ay.x * y2 + az.x * az.x * z2,
                cxy: ax.x * ax.y * x2 + ay.x * ay.y * y2 + az.x * az.y * z2,
                cxz: ax.x * ax.z * x2 + ay.x * ay.z * y2 + az.x * az.z * z2,
                cyy: ax.y * ax.y * x2 + ay.y * ay.y * y2 + az.y * az.y * z2,
                cyz: ax.y * ax.z * x2 + ay.y * ay.z * y2 + az.y * az.z * z2,
                czz: ax.z * ax.z * x2 + ay.z * ay.z * y2 + az.z * az.z * z2,
                floorY: nil
            )
        }

        @inline(__always)
        func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

        // 1. Torso & Neck (`FA`)
        var startIdx = count
        let slScale = min(max(pow(28.0 / max(rig.spineLen, 8.0), 0.25), 0.93), 1.13)
        let rPelvis = mix(CatRigSpec.bodyPelvis.0, CatRigSpec.bodyPelvis.1, up) * slScale
        let rMid = mix(CatRigSpec.bodyMid.0, CatRigSpec.bodyMid.1, up) * slScale
        let rChest = mix(CatRigSpec.bodyChest.0, CatRigSpec.bodyChest.1, up) * slScale
        let rNeck = mix(CatRigSpec.bodyNeck.0, CatRigSpec.bodyNeck.1, up)
        let uSteps = hi ? 10 : 5
        let dSteps = hi ? 8 : 3

        for i in 0...uSteps {
            let u = Double(i) / Double(uSteps)
            let r = (1 - u) * (1 - u) * rPelvis + 2 * u * (1 - u) * rMid + u * u * rChest
            addSphere(Self.partBody, Vec3.bezier(rig.pelvis, rig.mid, rig.chest, t: u), r, floorY: rootY)
        }
        for i in 1...dSteps {
            let u = Double(i) / Double(dSteps)
            addSphere(Self.partBody, Vec3.bezier(rig.chest, rig.neckCtl, rig.head, t: u), mix(rChest, rNeck, u.squareRoot()), floorY: rootY)
        }
        spans.append(Span(part: Self.partBody, a: startIdx, b: count - 1, rim: 0))
        chestAt = startIdx + uSteps

        // 2. 4 Articulated Legs & Feet (`1..4`)
        let legs: [SolvedLeg] = [rig.legFL, rig.legFR, rig.legBL, rig.legBR]
        let legSteps = hi ? 8 : 4
        for (idx, leg) in legs.enumerated() {
            let partId = 1 + idx
            let rootAnchor = leg.hip.lerped(to: leg.isFront ? rig.chest : rig.pelvis, t: 0.22)
            startIdx = count
            let ctrl = Vec3(
                leg.knee.x * 1.7 - (leg.hip.x + leg.paw.x) * 0.35,
                leg.knee.y * 1.7 - (leg.hip.y + leg.paw.y) * 0.35,
                leg.knee.z * 1.7 - (leg.hip.z + leg.paw.z) * 0.35
            )
            let r0 = leg.isFront ? CatRigSpec.bodyFront.0 : mix(CatRigSpec.bodyBack0.0, CatRigSpec.bodyBack0.1, up)
            let r1 = leg.isFront ? CatRigSpec.bodyFront.1 : mix(CatRigSpec.bodyBack1.0, CatRigSpec.bodyBack1.1, up)
            let r2 = CatRigSpec.bodyPaw
            for k in 0...legSteps {
                let u = Double(k) / Double(legSteps)
                let rad = (1 - u) * (1 - u) * r0 + 2 * u * (1 - u) * r1 + u * u * r2
                addSphere(partId, Vec3.bezier(rootAnchor, ctrl, leg.paw, t: u), rad, floorY: rootY)
            }
            let dirW = frame.vec(leg.dir)
            let f0Sq = CatRigSpec.bodyFoot.0 * CatRigSpec.bodyFoot.0
            let f1Diff = CatRigSpec.bodyFoot.1 * CatRigSpec.bodyFoot.1 - f0Sq
            let sideLocal = Vec3(0, 1, 0).cross(leg.dir).normalized(fallback: Vec3(1, 0, 0))
            let sideW = frame.vec(sideLocal)
            let f2Diff = CatRigSpec.bodyFoot.2 * CatRigSpec.bodyFoot.2 - f0Sq
            _ = pushEllipsoid(
                partId: partId,
                pos: leg.foot,
                cxx: m00 * f0Sq + dirW.x * dirW.x * f1Diff + sideW.x * sideW.x * f2Diff,
                cxy: m01 * f0Sq + dirW.x * dirW.y * f1Diff + sideW.x * sideW.y * f2Diff,
                cxz: m02 * f0Sq + dirW.x * dirW.z * f1Diff + sideW.x * sideW.z * f2Diff,
                cyy: m11 * f0Sq + dirW.y * dirW.y * f1Diff + sideW.y * sideW.y * f2Diff,
                cyz: m12 * f0Sq + dirW.y * dirW.z * f1Diff + sideW.y * sideW.z * f2Diff,
                czz: m22 * f0Sq + dirW.z * dirW.z * f1Diff + sideW.z * sideW.z * f2Diff,
                floorY: rootY
            )
            spans.append(Span(part: partId, a: startIdx, b: count - 1, rim: 1))
        }

        // 3. 12-segment Tail (`Qq = 5`)
        startIdx = count
        let tailN = CatRigSpec.tailN
        for i in 0...tailN {
            addSphere(Self.partTail, rig.tail[i], SolvedCatRig.tailRadius(Double(i)), floorY: nil)
            if hi && i < tailN {
                let pPrev = rig.tail[max(0, i - 1)]
                let pCur = rig.tail[i]
                let pNext = rig.tail[i + 1]
                let pNext2 = rig.tail[min(tailN, i + 2)]
                let midPt = Vec3(
                    (9.0 * (pCur.x + pNext.x) - pPrev.x - pNext2.x) / 16.0,
                    (9.0 * (pCur.y + pNext.y) - pPrev.y - pNext2.y) / 16.0,
                    (9.0 * (pCur.z + pNext.z) - pPrev.z - pNext2.z) / 16.0
                )
                addSphere(Self.partTail, midPt, SolvedCatRig.tailRadius(Double(i) + 0.5), floorY: nil)
            }
        }
        spans.append(Span(part: Self.partTail, a: startIdx, b: count - 1, rim: 1))

        // 4. Skull (`lA = 6`)
        let hx = rig.headAxisX
        let hy = rig.headAxisY
        let hz = rig.headAxisZ
        let sk = CatRigSpec.skull
        startIdx = count
        addOriented(Self.partSkull, rig.head, hx, hy, hz, sk.0, sk.1, sk.2)
        spans.append(Span(part: Self.partSkull, a: startIdx, b: count - 1, rim: 2))

        // 5. Ears (`EARL = 7`, `EARR = 8`) + skull base weld
        let earSpecs: [(Int, Double, CatPose.Ear)] = [
            (Self.partEarL, 1.0, pose.earL),
            (Self.partEarR, -1.0, pose.earR)
        ]
        let earSteps = hi ? 12 : 6
        for (partId, side, earParam) in earSpecs {
            startIdx = count
            for d in 0..<earSteps {
                let u = Double(d) / Double(earSteps - 1)
                let wa = CatRigSpec.earH * (0.4 * u + 0.6 * u * u)
                let sl = CatRigSolver.earSlice(side: side, ear: earParam, depth: wa)
                let ca = cos(sl.a), sa = sin(sl.a)
                let cb = cos(sl.b), sb = sin(sl.b)
                @inline(__always)
                func earAxis(_ ex: Double, _ ey: Double, _ ez: Double) -> Vec3 {
                    let pv = ey * ca - ez * sa
                    let ev = ey * sa + ez * ca
                    let nq = ex * cb - pv * sb
                    let xa = ex * sb + pv * cb
                    return Vec3(
                        hx.x * nq + hy.x * xa + hz.x * ev,
                        hx.y * nq + hy.y * xa + hz.y * ev,
                        hx.z * nq + hy.z * xa + hz.z * ev
                    )
                }
                addOriented(
                    partId,
                    rig.headPoint(sl.x, sl.y, sl.z),
                    earAxis(1, 0, 0), earAxis(0, 1, 0), earAxis(0, 0, 1),
                    sl.hw, 1.0 + 0.03 * wa, sl.th
                )
            }
            spans.append(Span(part: partId, a: startIdx, b: count - 1, rim: 3))
            // Weld ear root smoothly into skull
            let weldStart = count - 1
            addOriented(Self.partSkull, rig.head, hx, hy, hz, sk.0 * 0.995, sk.1 * 0.995, sk.2 * 0.995)
            spans.append(Span(part: partId, a: weldStart, b: count - 1, rim: 0))
        }
    }

    /// Precomputes directional ellipse support projections (`bq` in `rig.js`).
    func projectSupports(dirStep: Int) {
        let n = Self.numDirs
        for r in 0..<count {
            let s00 = cxx[r], s01 = cxy[r], s11 = cyy[r]
            let ax = cx[r], ay = cy[r]
            let base = r * n
            var g = 0
            while g < n {
                let dx = cosDir[g], dy = sinDir[g]
                let gx = s00 * dx + s01 * dy
                let gy = s01 * dx + s11 * dy
                let w = max(1e-12, gx * dx + gy * dy).squareRoot()
                supX[base + g] = ax + gx / w
                supY[base + g] = ay + gy / w
                supD[base + g] = ax * dx + ay * dy + w
                g += dirStep
            }
        }
    }

    /// Front-most ellipsoid ray-hit depth at 2D rig coordinate `(px, py)` excluding bitmask `skipMask` (`hq` in `rig.js`).
    @inline(__always)
    func depthAt(x px: Double, y py: Double, skipMask: Int) -> Double {
        var best = -1e9
        for k in 0..<count {
            if ((skipMask >> Int(part[k])) & 1) != 0 { continue }
            let dx = px - cx[k]
            let dy = py - cy[k]
            if dx * dx + dy * dy > rad2[k] { continue }
            let h = 1.0 - (dx * dx * inv00[k] + 2.0 * dx * dy * inv01[k] + dy * dy * inv11[k])
            if h <= 0 { continue }
            let d = cz[k] + dzx[k] * dx + dzy[k] * dy + (h * zVar[k]).squareRoot()
            if d > best { best = d }
        }
        return best
    }

    /// Stamps the 2D signed distance of the capsule/hull between ellipsoids `r` and `y` onto `grid` (`zA` in `rig.js`).
    func stampSegmentSDF(
        grid: inout [Float],
        r: Int,
        y: Int,
        dirStep: Int,
        smoothK: Double,
        shrink: Double = 0
    ) {
        let n = Self.numDirs
        let iBase = r * n
        let hBase = y * n
        let oct = n / 8

        var dIdx = 0
        while dIdx < n {
            supAux[dIdx] = max(supD[iBase + dIdx], supD[hBase + dIdx]) - shrink
            dIdx += dirStep
        }

        let sCol = max(0, Int(floor((-supAux[n / 2] - Self.sdfPad - gridX0) / gridStep)))
        let eCol = min(gridW - 1, Int(ceil((supAux[0] + Self.sdfPad - gridX0) / gridStep)))
        let sRow = max(0, Int(floor((-supAux[n * 3 / 4] - Self.sdfPad - gridY0) / gridStep)))
        let eRow = min(gridH - 1, Int(ceil((supAux[n / 4] + Self.sdfPad - gridY0) / gridStep)))
        if sCol > eCol || sRow > eRow { return }

        let d0 = supAux[0], d1 = supAux[oct], d2 = supAux[2 * oct], d3 = supAux[3 * oct]
        let d4 = supAux[4 * oct], d5 = supAux[5 * oct], d6 = supAux[6 * oct], d7 = supAux[7 * oct]
        let midX = (cx[r] + cx[y]) * 0.5
        let midY = (cy[r] + cy[y]) * 0.5
        let boundR = max(
            (max(cxx[r], cyy[r]) + abs(cxy[r])).squareRoot(),
            (max(cxx[y], cyy[y]) + abs(cxy[y])).squareRoot()
        ) + hypot(cx[r] - cx[y], cy[r] - cy[y]) * 0.5 - shrink
        let invSqrt2 = 0.7071067811865476
        let pad = Self.sdfPad
        let gw = gridW
        let x0 = gridX0
        let y0 = gridY0
        let step = gridStep

        grid.withUnsafeMutableBufferPointer { buf in
            for row in sRow...eRow {
                let py = y0 + Double(row) * step
                let dy2 = (py - midY) * (py - midY)
                let rowOff = row * gw
                for col in sCol...eCol {
                    let off = rowOff + col
                    let cur = Double(buf[off])
                    if cur < -7.0 { continue }
                    let px = x0 + Double(col) * step
                    let limit = boundR + (cur + smoothK < pad ? cur + smoothK : pad)
                    if limit < 0 || (px - midX) * (px - midX) + dy2 > limit * limit { continue }

                    let diag1 = (px + py) * invSqrt2
                    let diag2 = (py - px) * invSqrt2
                    var best = px - d0
                    var bestIdx = 0
                    var cand = diag1 - d1
                    if cand > best { best = cand; bestIdx = oct }
                    cand = py - d2
                    if cand > best { best = cand; bestIdx = 2 * oct }
                    cand = diag2 - d3
                    if cand > best { best = cand; bestIdx = 3 * oct }
                    cand = -px - d4
                    if cand > best { best = cand; bestIdx = 4 * oct }
                    cand = -diag1 - d5
                    if cand > best { best = cand; bestIdx = 5 * oct }
                    cand = -py - d6
                    if cand > best { best = cand; bestIdx = 6 * oct }
                    cand = -diag2 - d7
                    if cand > best { best = cand; bestIdx = 7 * oct }

                    if best > cur + smoothK || best > pad { continue }

                    var nxt = bestIdx + dirStep
                    if nxt == n { nxt = 0 }
                    var rightVal = px * cosDir[nxt] + py * sinDir[nxt] - supAux[nxt]
                    var prv = bestIdx != 0 ? bestIdx - dirStep : n - dirStep
                    var leftVal = px * cosDir[prv] + py * sinDir[prv] - supAux[prv]

                    if rightVal > best {
                        repeat {
                            leftVal = best
                            best = rightVal
                            bestIdx = bestIdx + dirStep == n ? 0 : bestIdx + dirStep
                            nxt = bestIdx + dirStep == n ? 0 : bestIdx + dirStep
                            rightVal = px * cosDir[nxt] + py * sinDir[nxt] - supAux[nxt]
                        } while rightVal > best
                    } else {
                        while leftVal > best {
                            rightVal = best
                            best = leftVal
                            bestIdx = bestIdx != 0 ? bestIdx - dirStep : n - dirStep
                            prv = bestIdx != 0 ? bestIdx - dirStep : n - dirStep
                            leftVal = px * cosDir[prv] + py * sinDir[prv] - supAux[prv]
                        }
                    }

                    let curv = 2.0 * best - leftVal - rightVal
                    if curv > 1e-6 {
                        best += (rightVal - leftVal) * (rightVal - leftVal) / (8.0 * curv)
                    }

                    if smoothK > 0 {
                        let h = max(smoothK - abs(best - cur), 0.0) / smoothK
                        buf[off] = Float(min(best, cur) - h * h * smoothK * 0.25)
                    } else if best < cur {
                        buf[off] = Float(best)
                    }
                }
            }
        }
    }

    func partBounds(partId: Int) -> (Int, Int, Int, Int) {
        var minX = 1e9, minY = 1e9, maxX = -1e9, maxY = -1e9
        for a in 0..<count {
            let p = Int(part[a])
            if p == partId || (partId >= Self.partEarL && p == Self.partSkull) {
                let rad = approxR[a] * 1.5 + 4.0
                minX = min(minX, cx[a] - rad)
                maxX = max(maxX, cx[a] + rad)
                minY = min(minY, cy[a] - rad)
                maxY = max(maxY, cy[a] + rad)
            }
        }
        return (
            max(0, Int(floor((minX - gridX0) / gridStep))),
            max(0, Int(floor((minY - gridY0) / gridStep))),
            min(gridW - 1, Int(ceil((maxX - gridX0) / gridStep))),
            min(gridH - 1, Int(ceil((maxY - gridY0) / gridStep)))
        )
    }

    /// Separable `[1, 2, 1] / 4` box blur (`_q` in `rig.js`).
    func blurGrid(_ grid: inout [Float], passes: Int, bounds: (Int, Int, Int, Int)? = nil) {
        guard passes > 0 else { return }
        let (xMin, yMin, xMax, yMax) = bounds ?? (0, 0, gridW - 1, gridH - 1)
        if xMin >= xMax || yMin >= yMax { return }
        let gw = gridW
        for _ in 0..<passes {
            grid.withUnsafeMutableBufferPointer { e in
                blurTmp.withUnsafeMutableBufferPointer { tmp in
                    for row in yMin...yMax {
                        let g = row * gw + xMin
                        let end = row * gw + xMax
                        tmp[g] = e[g]
                        tmp[end] = e[end]
                        if g + 1 < end {
                            for s in (g + 1)..<end {
                                tmp[s] = (e[s - 1] + 2.0 * e[s] + e[s + 1]) * 0.25
                            }
                        }
                    }
                    if yMin + 1 < yMax {
                        for row in (yMin + 1)..<yMax {
                            let g = row * gw + xMin
                            let end = row * gw + xMax
                            for s in g...end {
                                e[s] = (tmp[s - gw] + 2.0 * tmp[s] + tmp[s + gw]) * 0.25
                            }
                        }
                    }
                }
            }
        }
    }

    @inline(__always) private func smooth(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
        let f = min(max((x - e0) / (e1 - e0), 0.0), 1.0)
        return f * f * (3.0 - 2.0 * f)
    }

    /// Both rasterizers use the same pairings between the feet and the chest.
    func bellyWelds(rig: SolvedCatRig, pose: CatPose, weld: (Int, Int, Double) -> Void) -> Double {
        let rootY = pose.root.y
        let up = rig.up
        let crouch = (1.0 - smooth(17.0, 24.0, rig.pelvis.y - rootY)) * (1.0 - smooth(0.2, 0.6, abs(pose.root.roll)))
        if crouch > 0.02 {
            var feet: [(idx: Int, up: Double)] = []
            for sp in spans where sp.rim == 1 && sp.part != Self.partTail {
                feet.append((sp.b, max(0.0, wy[sp.b] - rootY - 5.0)))
            }
            if feet.count >= 4 {
                for q in 0..<4 {
                    for m in (q + 1)..<4 {
                        weld(
                            feet[q].idx,
                            feet[m].idx,
                            14.0 * (1.0 - crouch) + 1.2 * max(feet[q].up, feet[m].up)
                        )
                    }
                    if q < 2 && up > 0.05 {
                        weld(
                            chestAt,
                            feet[q].idx,
                            14.0 * (1.0 - crouch * up) + 1.2 * feet[q].up
                        )
                    }
                }
            }
        }

        return crouch
    }

    func evaluateSDF(scale: Double, dirStep: Int, rig: SolvedCatRig, pose: CatPose) {
        ensureGrid(scale: scale)
        let total = gridW * gridH
        var touched = [Bool](repeating: false, count: 9)

        for sp in spans {
            if !touched[sp.part] {
                touched[sp.part] = true
                partSDF[sp.part].withUnsafeMutableBufferPointer { buf in
                    for i in 0..<total { buf[i] = Self.sdfFar }
                }
            }
            let lastStart = max(sp.b, sp.a + 1)
            let isLeg = sp.rim == 1 && sp.part != Self.partTail
            for j in sp.a..<lastStart {
                stampSegmentSDF(
                    grid: &partSDF[sp.part],
                    r: j,
                    y: min(j + 1, sp.b),
                    dirStep: dirStep,
                    smoothK: (isLeg && j == lastStart - 1) ? 2.5 : 0.0
                )
            }
        }

        let crouch = bellyWelds(rig: rig, pose: pose) { a, b, shrink in
            stampSegmentSDF(grid: &partSDF[Self.partBody], r: a, y: b, dirStep: dirStep,
                            smoothK: 0, shrink: shrink)
        }

        @inline(__always) func blurCount(_ r: Double) -> Int {
            Int((2.0 * r * r / (gridStep * gridStep)).rounded())
        }
        for legPart in 1...4 where touched[legPart] {
            blurGrid(&partSDF[legPart], passes: blurCount(1.1), bounds: partBounds(partId: legPart))
        }

        let legMelt = Float(0.5 + 4.5 * (1.0 - crouch))
        let earMelt = Float(CatRigSpec.earMelt)

        @inline(__always) func smin(_ a: Float, _ b: Float, _ k: Float) -> Float {
            let h = k - abs(a - b)
            return (a < b ? a : b) - (h > 0 ? h * h / k * 0.25 : 0)
        }

        for t in 0..<total {
            let bodyV = partSDF[Self.partBody][t]
            let skullV = partSDF[Self.partSkull][t]
            var m = smin(bodyV, skullV, 4.0)
            for p in 1...4 {
                let lv = smin(bodyV, partSDF[p][t], legMelt)
                if lv < m { m = lv }
            }
            let earV = min(partSDF[Self.partEarL][t], partSDF[Self.partEarR][t])
            let headEar = smin(skullV, earV, earMelt)
            let v = min(m, headEar)
            mergedSDF[t] = v
            sharpSDF[t] = v
        }

        blurGrid(&mergedSDF, passes: blurCount(1.7))

        // Restore crisp pointed ear tips & smooth-min merge tail
        let tipL = CatRigSolver.projectRigYDown(rig.earL.tip)
        let tipR = CatRigSolver.projectRigYDown(rig.earR.tip)
        let gw = gridW
        let gh = gridH
        let x0 = gridX0
        let y0 = gridY0
        let step = gridStep
        var qIdx = 0
        for row in 0..<gh {
            let py = y0 + Double(row) * step
            for col in 0..<gw {
                let px = x0 + Double(col) * step
                let dL = (px - tipL.x) * (px - tipL.x) + (py - tipL.y) * (py - tipL.y)
                let dR = (px - tipR.x) * (px - tipR.x) + (py - tipR.y) * (py - tipR.y)
                let dMin = min(dL, dR)
                if dMin < 144.0 {
                    let blend = Float(smooth(4.0, 12.0, dMin.squareRoot()))
                    mergedSDF[qIdx] = sharpSDF[qIdx] + (mergedSDF[qIdx] - sharpSDF[qIdx]) * blend
                }
                mergedSDF[qIdx] = smin(mergedSDF[qIdx], partSDF[Self.partTail][qIdx], 5.0)
                qIdx += 1
            }
        }
        blurGrid(&mergedSDF, passes: 1)
    }

    /// Marching Squares iso-contour extractor + Laplacian smoothing (`Pq` in `rig.js`).
    func marchingSquares(
        grid: [Float],
        iso: Float,
        smoothPasses: Int,
        bounds: (Int, Int, Int, Int)? = nil
    ) -> [[Double]] {
        let gw = gridW
        let gh = gridH
        let total = gw * gh
        let (xMin, yMin, xMax, yMax) = bounds ?? (0, 0, gw - 1, gh - 1)
        if xMin >= xMax || yMin >= yMax { return [] }

        msNext.withUnsafeMutableBufferPointer { next in
            for i in 0..<(total * 2) { next[i] = -1 }
            grid.withUnsafeBufferPointer { e in
                for row in yMin..<yMax {
                    var g = row * gw + xMin
                    let end = row * gw + xMax
                    while g < end {
                        let w = (e[g] < iso ? 1 : 0)
                            | (e[g + 1] < iso ? 2 : 0)
                            | (e[g + gw + 1] < iso ? 4 : 0)
                            | (e[g + gw] < iso ? 8 : 0)
                        if w != 0 && w != 15 {
                            let top = Int32(g * 2)
                            let right = Int32((g + 1) * 2 + 1)
                            let bot = Int32((g + gw) * 2)
                            let left = Int32(g * 2 + 1)
                            switch w {
                            case 1: next[Int(left)] = top
                            case 2: next[Int(top)] = right
                            case 3: next[Int(left)] = right
                            case 4: next[Int(right)] = bot
                            case 6: next[Int(top)] = bot
                            case 7: next[Int(left)] = bot
                            case 8: next[Int(bot)] = left
                            case 9: next[Int(bot)] = top
                            case 11: next[Int(bot)] = right
                            case 12: next[Int(right)] = left
                            case 13: next[Int(right)] = top
                            case 14: next[Int(top)] = left
                            case 5: next[Int(left)] = top; next[Int(right)] = bot
                            case 10: next[Int(top)] = right; next[Int(bot)] = left
                            default: break
                            }
                        }
                        g += 1
                    }
                }
            }
        }

        var loops: [[Double]] = []
        let startEdge = yMin * gw * 2
        let endEdge = min(total, (yMax + 1) * gw) * 2
        let x0 = gridX0
        let y0 = gridY0
        let step = gridStep

        for s in startEdge..<endEdge {
            if msNext[s] < 0 { continue }
            var pts: [Double] = []
            var cur = s
            while cur >= 0 && msNext[cur] >= 0 {
                let cell = cur >> 1
                let isVert = (cur & 1) != 0
                let vA = grid[cell]
                let vB = grid[isVert ? (cell + gw) : (cell + 1)]
                let denom = vB - vA
                let frac: Double = abs(denom) > 1e-12 ? min(max(Double((iso - vA) / denom), 0.0), 1.0) : 0.5
                let col = cell % gw
                let row = (cell - col) / gw
                pts.append(x0 + (Double(col) + (isVert ? 0.0 : frac)) * step)
                pts.append(y0 + (Double(row) + (isVert ? frac : 0.0)) * step)
                let nxt = Int(msNext[cur])
                msNext[cur] = -1
                cur = nxt
            }
            if pts.count >= 12 {
                if smoothPasses > 0 {
                    for _ in 0..<smoothPasses {
                        let m = pts.count
                        var smoothed = [Double](repeating: 0, count: m)
                        for i in 0..<m {
                            smoothed[i] = (pts[(i - 2 + m) % m] + 2.0 * pts[i] + pts[(i + 2) % m]) * 0.25
                        }
                        pts = smoothed
                    }
                }
                loops.append(pts)
            }
        }
        return loops
    }
}

// MARK: - High-DPI CoreGraphics SDF-Metaball Cat Renderer (Ported 1:1 from `rig.js`)

public enum CatRenderer {
    public struct RenderOptions: Equatable, Sendable {
        public var coat: CatCoat
        public var showBones: Bool
        public var showShadow: Bool
        public var showPlatform: Bool
        public var platformActiveDirection: Int? // 0..7 compass dots for Mechanism view
        public var stickerOutlineScale: Double

        public init(
            coat: CatCoat = .black,
            showBones: Bool = false,
            showShadow: Bool = true,
            showPlatform: Bool = false,
            platformActiveDirection: Int? = nil,
            stickerOutlineScale: Double = 1.0
        ) {
            self.coat = coat
            self.showBones = showBones
            self.showShadow = showShadow
            self.showPlatform = showPlatform
            self.platformActiveDirection = platformActiveDirection
            self.stickerOutlineScale = stickerOutlineScale
        }
    }

    /// Keep the full drawing coordinates and clear only the previous frame's ink.
    public final class LiveSurface {
        private var context: CGContext?
        private var contextScale = 0.0

        public func releaseBuffers() { context = nil }
        private var dirty = CGRect.zero
        public init() {}

        public func frame(size: CGSize, pose: CatPose, yaw: Double, pixelsPerUnit ppu: Double,
                          scale: Double, options: RenderOptions) -> CGImage? {
            let width = Int(ceil(size.width * scale)), height = Int(ceil(size.height * scale))
            if context?.width != width || context?.height != height || contextScale != scale {
                let format = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
                context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: format)
                context?.scaleBy(x: scale, y: scale)
                contextScale = scale
                dirty = CGRect(origin: .zero, size: size)
            }
            guard let context else { return nil }
            context.clear(dirty)
            let rect = CGRect(origin: .zero, size: size)
            CatRenderer.draw(in: context, rect: rect, pose: pose, yaw: yaw, pixelsPerUnit: ppu, options: options)
            let area = RigWorkspace.current().liveSize(canvas: size, pose: pose, ppu: ppu, scale: scale, options: options)
            dirty = rect.insetBy(dx: (size.width - area.width) * 0.5, dy: (size.height - area.height) * 0.5)
            // A cropped CGImage can still retain the entire bitmap via copy-on-write.
            // Give Core Animation an independent copy of just the occupied rows.
            let pixels = dirty.applying(.init(scaleX: scale, y: scale)).integral
            let rowBytes = Int(pixels.width) * 4
            let rows = Int(pixels.height)
            guard !pixels.isEmpty, pixels.minX >= 0, pixels.minY >= 0,
                  pixels.maxX <= CGFloat(width), pixels.maxY <= CGFloat(height),
                  let base = context.data, let space = context.colorSpace else { return nil }
            let stride = context.bytesPerRow
            let start = base + (height - Int(pixels.maxY)) * stride + Int(pixels.minX) * 4
            let size = rows * rowBytes
            let copy = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 64)
            for y in 0..<rows {
                (copy + y * rowBytes).copyMemory(from: start + y * stride, byteCount: rowBytes)
            }
            guard let provider = CGDataProvider(dataInfo: nil, data: copy, size: size,
                                                releaseData: { _, ptr, _ in ptr.deallocate() }) else {
                copy.deallocate()
                return nil
            }
            return CGImage(width: Int(pixels.width), height: rows, bitsPerComponent: 8, bitsPerPixel: 32,
                           bytesPerRow: rowBytes, space: space, bitmapInfo: context.bitmapInfo,
                           provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
    }

    private enum FXLayer {
        case back
        case front
    }

    private static let tau: Double = .pi * 2.0

    @inline(__always)
    private static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double {
        v < lo ? lo : (v > hi ? hi : v)
    }

    @inline(__always)
    private static func mix(_ a: Double, _ b: Double, _ t: Double) -> Double {
        a + (b - a) * t
    }

    @inline(__always)
    private static func smooth(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
        let f = clamp((x - e0) / (e1 - e0), 0.0, 1.0)
        return f * f * (3.0 - 2.0 * f)
    }

    /// Renders the cat pose into `ctx` (CoreGraphics Y-up coordinate space), using the exact
    /// cat-cursor-xi.vercel.app SDF metaball silhouette, rim highlights, tabby stripes, facial decals, and comic FX.
    public static func draw(
        in ctx: CGContext,
        rect: CGRect,
        pose rawPose: CatPose,
        yaw: Double,
        pixelsPerUnit: Double,
        options: RenderOptions = RenderOptions()
    ) {
        ctx.saveGState()
        defer { ctx.restoreGState() }

        var pose = rawPose
        pose.root.yaw += yaw

        let palette = CatPalette.palette(for: options.coat)
        let rigScale = CatProjection.rigScale(for: pixelsPerUnit)
        let anchorX = rect.midX
        let anchorY = rect.midY - CGFloat(pixelsPerUnit * CatProjection.renderAnchorYFactor)

        // Effective pixel density scale (`A` in `uV`), measured BEFORE applying `rigScale`
        let ctm = ctx.ctm
        let backingScale = max(1.0, hypot(Double(ctm.a), Double(ctm.b)))
        let effScale = rigScale * backingScale
        let hi = effScale > 3.0
        let dirStep = hi ? 1 : 2

        // Flip into Canvas 2D Y-down rig space centered at (anchorX, anchorY)
        ctx.translateBy(x: anchorX, y: anchorY)
        ctx.scaleBy(x: CGFloat(rigScale), y: CGFloat(-rigScale))

        // View bounds in rig coordinates (used to keep MEOW! bubble inside rect)
        let viewRectRig: (Double, Double, Double, Double) = (
            (Double(rect.minX) - Double(anchorX)) / rigScale,
            (Double(anchorY) - Double(rect.maxY)) / rigScale,
            (Double(rect.maxX) - Double(anchorX)) / rigScale,
            (Double(anchorY) - Double(rect.minY)) / rigScale
        )

        // 0. Optional turntable platform (matching Mechanism view in `ui.js`)
        if options.showPlatform {
            drawPlatform(in: ctx, activeDir: options.platformActiveDirection)
        }

        // Solve 3D skeleton IK & build initial low-res ellipsoids for ground shadow
        let rig = CatRigSolver.solve(pose)
        let ws = RigWorkspace.current()
        ws.buildEllipsoids(rig: rig, pose: pose, hi: false)

        // 1. Multi-layer projected 3D ellipsoid ground shadow (`Aq`)
        if options.showShadow {
            drawShadow(in: ctx, ws: ws, pose: pose, hi: hi)
        }

        // 2. Back-layer FX (back orbiting stars, purr arcs, rear paw impact)
        drawFX(in: ctx, rig: rig, pose: pose, layer: .back, viewBounds: viewRectRig)

        // 3. Hi-res ellipsoids (if high scale) + support projection + 9-part SDF metaball blend
        if hi {
            ws.buildEllipsoids(rig: rig, pose: pose, hi: true)
        }
        ws.projectSupports(dirStep: dirStep)
        ws.evaluateSDF(scale: effScale, dirStep: dirStep, rig: rig, pose: pose)

        // 4. Die-cut white sticker outline (`iso = outline * stickerOutlineScale`, 6 smoothing passes)
        if options.stickerOutlineScale > 0.01 {
            let outlineIso = Float(CatRigSpec.outline * options.stickerOutlineScale)
            let outlineLoops = ws.marchingSquares(grid: ws.mergedSDF, iso: outlineIso, smoothPasses: 6)
            let outlinePath = makeSmoothContourPath(loops: outlineLoops)
            ctx.setFillColor(palette.sticker)
            ctx.addPath(outlinePath)
            ctx.fillPath()
        }

        // 5. Fur silhouette (`iso = 0`, 1 smoothing pass)
        let furLoops = ws.marchingSquares(grid: ws.mergedSDF, iso: 0.0, smoothPasses: 1)
        let furPath = makeSmoothContourPath(loops: furLoops)
        ctx.setFillColor(palette.fur)
        ctx.addPath(furPath)
        ctx.fillPath()

        // 6. Optional coat markings clipped inside fur silhouette (3D surface-wrapped stripes / tuxedo chest)
        if let stripeColor = palette.stripe {
            ctx.saveGState()
            ctx.addPath(furPath)
            ctx.clip()
            drawStripes(in: ctx, ws: ws, rig: rig, pose: pose, stripeColor: stripeColor, hi: hi)
            ctx.restoreGState()
        } else if options.coat == .tuxedo {
            ctx.saveGState()
            ctx.addPath(furPath)
            ctx.clip()
            drawTuxedoMarkings(in: ctx, rig: rig)
            ctx.restoreGState()
        }

        // 7. 3D geodesic skull decals (eyes, mouth/tongue/fangs, forehead loading spinner)
        drawFace(in: ctx, ws: ws, rig: rig, pose: pose, palette: palette, effScale: effScale, hi: hi)

        // 8. 3D depth-aware crease/rim highlights (`zq`)
        drawDepthRim(in: ctx, ws: ws, rig: rig, rimColor: palette.rim, effScale: effScale)

        // 9. Front-layer comic FX (front stars, Zzz, hearts, MEOW! bubble, front paw impact)
        drawFX(in: ctx, rig: rig, pose: pose, layer: .front, viewBounds: viewRectRig)

        // 10. Optional colorful 3D bone rig overlay (`xV`)
        if options.showBones {
            drawBones(in: ctx, rig: rig, scale: rigScale)
        }
    }

    // MARK: - Quadratic Bezier Loop Path Builder (`Xq`)

    private static func makeSmoothContourPath(loops: [[Double]]) -> CGPath {
        let path = CGMutablePath()
        for loop in loops {
            let n = loop.count
            guard n >= 4 else { continue }
            path.move(to: CGPoint(x: (loop[n - 2] + loop[0]) * 0.5, y: (loop[n - 1] + loop[1]) * 0.5))
            var k = 0
            while k < n {
                let next = (k + 2) % n
                path.addQuadCurve(
                    to: CGPoint(x: (loop[k] + loop[next]) * 0.5, y: (loop[k + 1] + loop[next + 1]) * 0.5),
                    control: CGPoint(x: loop[k], y: loop[k + 1])
                )
                k += 2
            }
            path.closeSubpath()
        }
        return path
    }

    // MARK: - Mechanism Turntable Platform (`ui.js`)

    private static func drawPlatform(in ctx: CGContext, activeDir: Int?) {
        let r = 66.0
        let ry = r * CatRigSpec.sinElev
        ctx.saveGState()
        ctx.setFillColor(CGColor(srgbRed: 0.878, green: 0.878, blue: 0.867, alpha: 1.0)) // #e0e0dd
        ctx.fillEllipse(in: CGRect(x: -r, y: -ry, width: r * 2, height: ry * 2))

        // Compass order matching MechanismInspectorWindow's 3x3 pad:
        // 0: NW (-3π/4), 1: N (π), 2: NE (3π/4), 3: W (-π/2), 4: E (π/2), 5: SW (-π/4), 6: S (0), 7: SE (π/4)
        let compassYaws: [Double] = [
            -3 * .pi / 4, .pi, 3 * .pi / 4,
            -.pi / 2,          .pi / 2,
            -.pi / 4,     0,   .pi / 4
        ]
        let ringR = r * 0.9
        for (idx, a) in compassYaws.enumerated() {
            let isActive = (activeDir == idx)
            let px = sin(a) * ringR
            let py = cos(a) * ringR * CatRigSpec.sinElev
            let dr = isActive ? 5.2 : 2.6
            let dry = dr * CatRigSpec.sinElev
            ctx.setFillColor(
                isActive
                    ? CGColor(srgbRed: 0.914, green: 0.710, blue: 0.227, alpha: 1.0)
                    : CGColor(srgbRed: 0.741, green: 0.741, blue: 0.729, alpha: 1.0)
            )
            ctx.fillEllipse(in: CGRect(x: px - dr, y: py - dry, width: dr * 2, height: dry * 2))
        }
        ctx.restoreGState()
    }

    // MARK: - Multi-Layer Projected 3D Ground Shadow (`Aq`)

    private static func drawShadow(in ctx: CGContext, ws: RigWorkspace, pose: CatPose, hi: Bool) {
        let totalAlpha = clamp(pose.shadow.alpha, 0.0, 1.0) * 0.16
        guard totalAlpha > 0.002 else { return }
        let shScale = pose.shadow.scale
        let layers = hi ? 11 : 8
        let rx0 = pose.root.x
        let rz0 = pose.root.z
        let gStep = 4
        let n = RigWorkspace.numDirs

        ctx.saveGState()
        ctx.scaleBy(x: 1.0, y: CGFloat(CatRigSpec.sinElev))

        for e in 0..<ws.count {
            let base = e * n
            let gx = rx0 + (ws.shX[e] - rx0) * shScale
            let gz = rz0 + (ws.shZ[e] - rz0) * shScale
            let w00 = ws.shXX[e] * shScale * shScale
            let w01 = ws.shXZ[e] * shScale * shScale
            let w11 = ws.shZZ[e] * shScale * shScale
            var k = 0
            while k < n {
                let dx = ws.cosDir[k], dy = ws.sinDir[k]
                let tx = w00 * dx + w01 * dy
                let ty = w01 * dx + w11 * dy
                let m = max(1e-12, tx * dx + ty * dy).squareRoot()
                ws.supX[base + k] = gx + tx / m
                ws.supY[base + k] = gz + ty / m
                ws.supD[base + k] = gx * dx + gz * dy + m
                ws.supAux[base + k] = m * 0.95
                k += gStep
            }
        }

        let perLayerAlpha = 1.0 - pow(1.0 - totalAlpha, 1.0 / Double(layers))
        ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: CGFloat(perLayerAlpha)))

        for layer in 0..<layers {
            let spread = mix(-4.5, 4.5, Double(layer) / Double(layers - 1))
            ctx.beginPath()
            for sp in ws.spans {
                let stride: Int
                if sp.part >= RigWorkspace.partEarL && sp.b > sp.a {
                    stride = sp.b - sp.a
                } else if sp.a == sp.b {
                    stride = 1
                } else if sp.part == RigWorkspace.partTail {
                    stride = 2
                } else {
                    stride = 1
                }
                let endT = max(sp.b, sp.a + 1)
                var t = sp.a
                while t < endT {
                    let t2 = min(t + stride, sp.b)
                    let xBase = t * n
                    let bBase = t2 * n
                    let e1 = spread * (0.55 + max(0.0, ws.wy[t]) / 38.0)
                    let e2 = spread * (0.55 + max(0.0, ws.wy[t2]) / 38.0)
                    if !(e1 < -ws.shMinR[t] && e2 < -ws.shMinR[t2]) {
                        var q = 0
                        while q < n {
                            let dx = ws.cosDir[q], dy = ws.sinDir[q]
                            let d1 = max(e1, -ws.supAux[xBase + q])
                            let d2 = max(e2, -ws.supAux[bBase + q])
                            let useFirst = (ws.supD[xBase + q] + d1) >= (ws.supD[bBase + q] + d2)
                            let idx = (useFirst ? xBase : bBase) + q
                            let off = useFirst ? d1 : d2
                            let pt = CGPoint(x: ws.supX[idx] + dx * off, y: ws.supY[idx] + dy * off)
                            if q == 0 { ctx.move(to: pt) } else { ctx.addLine(to: pt) }
                            q += gStep
                        }
                        ctx.closePath()
                    }
                    t += stride
                }
            }
            ctx.fillPath()
        }
        ctx.restoreGState()
    }

    // MARK: - 3D Depth-Aware Crease / Rim Highlights (`zq`)

    private static func drawDepthRim(
        in ctx: CGContext,
        ws: RigWorkspace,
        rig: SolvedCatRig,
        rimColor: CGColor,
        effScale: Double
    ) {
        let rimWidth = max(0.85, 1.0 / effScale)
        ctx.setFillColor(rimColor)
        ctx.beginPath()

        let gw = ws.gridW
        let gh = ws.gridH
        let x0 = ws.gridX0
        let y0 = ws.gridY0
        let step = ws.gridStep

        for sp in ws.spans where sp.rim != 0 {
            let rimKind = sp.rim
            let selfBit = 1 << sp.part
            let mask: Int
            if rimKind == 1 {
                mask = selfBit
            } else if rimKind == 2 {
                mask = selfBit | (1 << RigWorkspace.partEarL) | (1 << RigWorkspace.partEarR)
            } else {
                mask = selfBit | (1 << RigWorkspace.partSkull)
            }
            let dMin: Double = rimKind == 3 ? 5.0 : (rimKind == 2 ? 0.8 : 0.6)
            let dMax: Double = rimKind == 3 ? 14.0 : (rimKind == 2 ? 5.0 : 3.6)
            let earTip: (x: Double, y: Double, depth: Double)? = rimKind == 3
                ? CatRigSolver.projectRigYDown(sp.part == RigWorkspace.partEarL ? rig.earL.tip : rig.earR.tip)
                : nil

            let loops = ws.marchingSquares(
                grid: ws.partSDF[sp.part],
                iso: 0.0,
                smoothPasses: 3,
                bounds: ws.partBounds(partId: sp.part)
            )
            for loop in loops {
                let m = loop.count / 2
                guard m >= 6 else { continue }
                var weight = [Double](repeating: 0, count: m)
                var nx = [Double](repeating: 0, count: m)
                var ny = [Double](repeating: 0, count: m)
                var anyPositive = false

                for q in 0..<m {
                    let prev = (q - 2 + m) % m
                    let next = (q + 2) % m
                    let tx = loop[next * 2] - loop[prev * 2]
                    let ty = loop[next * 2 + 1] - loop[prev * 2 + 1]
                    let len = max(1e-6, hypot(tx, ty))
                    let onx = ty / len
                    let ony = -tx / len
                    nx[q] = onx
                    ny[q] = ony

                    let ux = loop[q * 2]
                    let uy = loop[q * 2 + 1]
                    var depthSum = 0.0
                    var wSum = 0.0
                    for idx in sp.a...sp.b {
                        let dx = ux - ws.cx[idx]
                        let dy = uy - ws.cy[idx]
                        let dist = (dx * dx + dy * dy).squareRoot() - ws.approxR[idx]
                        if dist > 12.0 { continue }
                        let wt = dist > 0 ? exp(-dist / 1.5) : 1.0
                        depthSum += wt * (ws.cz[idx] + ws.dzx[idx] * dx + ws.dzy[idx] * dy)
                        wSum += wt
                    }
                    if wSum < 1e-9 { continue }
                    let myDepth = depthSum / wSum
                    let bgDepth = ws.depthAt(x: ux + onx * 0.6, y: uy + ony * 0.6, skipMask: mask)
                    let gc = min(max(Int(((ux - x0) / step).rounded()), 0), gw - 1)
                    let gr = min(max(Int(((uy - y0) / step).rounded()), 0), gh - 1)
                    let inside = Double(-ws.mergedSDF[gr * gw + gc])
                    if bgDepth > -1e8 && bgDepth < myDepth + 0.4 {
                        var val = smooth(dMin, dMax, myDepth - bgDepth) * smooth(0.8, 2.6, inside)
                        if let tip = earTip {
                            val *= 1.0 - smooth(7.0, 15.0, hypot(ux - tip.x, uy - tip.y))
                        }
                        weight[q] = val
                        if val > 0 { anyPositive = true }
                    }
                }
                if !anyPositive { continue }

                // Morphological close + open + 2 box smooths
                let rad = max(1, Int((2.6 / step).rounded()))
                func morph(_ useMax: Bool) {
                    var nextW = [Double](repeating: 0, count: m)
                    for p in 0..<m {
                        var v = weight[p]
                        for u in -rad...rad {
                            let cand = weight[(p + u + m) % m]
                            v = useMax ? max(v, cand) : min(v, cand)
                        }
                        nextW[p] = v
                    }
                    weight = nextW
                }
                morph(true); morph(false); morph(false); morph(true)
                let denom = Double(2 * rad + 1)
                for _ in 0..<2 {
                    var nextW = [Double](repeating: 0, count: m)
                    for p in 0..<m {
                        var sum = 0.0
                        for u in -rad...rad {
                            sum += weight[(p + u + m) % m]
                        }
                        nextW[p] = sum / denom
                    }
                    weight = nextW
                }

                var start = 0
                while start < m && weight[start] > 0.04 { start += 1 }
                if start == m { start = 0 }

                var q = 0
                while q < m {
                    if weight[(start + q) % m] <= 0.04 {
                        q += 1
                        continue
                    }
                    var end = q
                    var arcLen = 0.0
                    var peak = 0.0
                    while end < m && weight[(start + end) % m] > 0.04 {
                        let d0 = (start + end) % m
                        let d1 = (d0 + 1) % m
                        arcLen += hypot(loop[d1 * 2] - loop[d0 * 2], loop[d1 * 2 + 1] - loop[d0 * 2 + 1])
                        peak = max(peak, weight[d0])
                        end += 1
                    }
                    if arcLen > 9.0 && peak > 0.45 {
                        for u in q..<end {
                            let d = (start + u) % m
                            let pt = CGPoint(x: loop[d * 2], y: loop[d * 2 + 1])
                            if u == q { ctx.move(to: pt) } else { ctx.addLine(to: pt) }
                        }
                        for u in stride(from: end - 1, through: q, by: -1) {
                            let d = (start + u) % m
                            let thick = weight[d] * rimWidth
                            ctx.addLine(to: CGPoint(x: loop[d * 2] - nx[d] * thick, y: loop[d * 2 + 1] - ny[d] * thick))
                        }
                        ctx.closePath()
                    }
                    q = end
                }
            }
        }
        ctx.fillPath()
    }

    // MARK: - 3D Surface-Wrapped Tabby Stripes (`sV` + `Tq`)

    private struct SurfaceSample {
        let p: Vec3
        let n: Vec3
        let t: Vec3
    }

    private static func drawSurfaceBand(
        in ctx: any CatInk,
        ws: RigWorkspace,
        sampleAt: (Double) -> SurfaceSample,
        halfWidth: Double,
        steps: Int,
        depthBias: Double,
        taper: Bool = true
    ) {
        struct EvalPt {
            let k: Double
            let s: SurfaceSample
            let q: (x: Double, y: Double, depth: Double)
            let hidden: Int // 0 visible, 1 backfacing, 2 occluded
        }

        let sinE = CatRigSpec.sinElev
        let cosE = CatRigSpec.cosElev

        func eval(_ k: Double) -> EvalPt {
            let s = sampleAt(k)
            let q = CatRigSolver.projectRigYDown(s.p)
            let hidden: Int
            if s.n.y * sinE + s.n.z * cosE < -0.12 {
                hidden = 1
            } else if ws.depthAt(x: q.x, y: q.y, skipMask: 0) > q.depth + depthBias {
                hidden = 2
            } else {
                hidden = 0
            }
            return EvalPt(k: k, s: s, q: q, hidden: hidden)
        }

        func bisect(_ vis: EvalPt, _ hid: EvalPt) -> (pt: EvalPt, cut: Bool) {
            var a = vis
            var b = hid
            for _ in 0..<4 {
                let mid = eval((a.k + b.k) * 0.5)
                if mid.hidden != 0 { b = mid } else { a = mid }
            }
            return (a, b.hidden == 2)
        }

        var run: [EvalPt] = []
        var startCut = false

        func flush(endCut: Bool) {
            let wCount = run.count
            guard wCount >= 2 else { run.removeAll(keepingCapacity: true); return }
            var dists = [Double](repeating: 0, count: wCount)
            for i in 1..<wCount {
                dists[i] = dists[i - 1] + hypot(run[i].q.x - run[i - 1].q.x, run[i].q.y - run[i - 1].q.y)
            }
            let totalLen = dists[wCount - 1]
            let visScale = smooth(halfWidth * 1.4, halfWidth * 4.0, totalLen)
            let endFade = halfWidth * 4.0
            if visScale > 0.05 {
                var sideA: [CGPoint] = []
                var sideB: [CGPoint] = []
                sideA.reserveCapacity(wCount)
                sideB.reserveCapacity(wCount)
                for i in 0..<wCount {
                    let pt = run[i]
                    var hw = halfWidth * visScale * (taper ? pow(max(0.0, 1.0 - pt.k * pt.k), 0.6) : 1.0)
                    if taper && startCut { hw *= min(1.0, dists[i] / endFade).squareRoot() }
                    if taper && endCut { hw *= min(1.0, (totalLen - dists[i]) / endFade).squareRoot() }
                    let pA = CatRigSolver.projectRigYDown(pt.s.p + pt.s.t * hw)
                    let pB = CatRigSolver.projectRigYDown(pt.s.p - pt.s.t * hw)
                    sideA.append(CGPoint(x: pA.x, y: pA.y))
                    sideB.append(CGPoint(x: pB.x, y: pB.y))
                }
                func trace(_ pts: [CGPoint]) {
                    for p in 1..<pts.count {
                        ctx.addQuadCurve(
                            to: CGPoint(x: (pts[p - 1].x + pts[p].x) * 0.5, y: (pts[p - 1].y + pts[p].y) * 0.5),
                            control: pts[p - 1]
                        )
                    }
                    ctx.addLine(to: pts[pts.count - 1])
                }
                ctx.move(to: sideA[0])
                trace(sideA)
                sideB.reverse()
                ctx.addLine(to: sideB[0])
                trace(sideB)
                ctx.closePath()
            }
            run.removeAll(keepingCapacity: true)
        }

        var prev: EvalPt?
        for m in 0...steps {
            let cur = eval(Double(m) / Double(steps) * 2.0 - 1.0)
            if cur.hidden != 0 {
                if let p = prev, p.hidden == 0 {
                    let edge = bisect(p, cur)
                    if edge.pt.k != p.k { run.append(edge.pt) }
                    flush(endCut: edge.cut)
                }
            } else {
                if let p = prev, p.hidden != 0 {
                    let edge = bisect(cur, p)
                    startCut = edge.cut
                    if edge.pt.k != cur.k { run.append(edge.pt) }
                } else if prev == nil {
                    startCut = false
                }
                run.append(cur)
            }
            prev = cur
        }
        flush(endCut: false)
    }

    private static func drawStripes(
        in ctx: any CatInk,
        ws: RigWorkspace,
        rig: SolvedCatRig,
        pose: CatPose,
        stripeColor: CGColor,
        hi: Bool
    ) {
        let frame = rig.frame
        let steps = hi ? 28 : 16
        ctx.setFillColor(stripeColor)
        ctx.beginPath()

        func ringSampler(center: Vec3, tangent: Vec3, upHint: Vec3, radius: Double, arcSpan: Double) -> (Double) -> SurfaceSample {
            let v = (upHint - tangent * upHint.dot(tangent)).normalized(fallback: Vec3(0, 1, 0))
            let o = tangent.cross(v)
            return { k in
                let ang = k * arcSpan
                let n = v * cos(ang) + o * sin(ang)
                return SurfaceSample(p: center + n * radius, n: n, t: tangent)
            }
        }

        func bezTangent(_ a: Vec3, _ b: Vec3, _ c: Vec3, _ u: Double) -> Vec3 {
            (Vec3.bezier(a, b, c, t: min(1.0, u + 0.05)) - Vec3.bezier(a, b, c, t: max(0.0, u - 0.05))).normalized()
        }

        // Torso stripes
        let up = rig.up
        let slScale = clamp(pow(28.0 / max(rig.spineLen, 8.0), 0.25), 0.93, 1.13)
        let rPelvis = mix(14.8, 19.0, up) * slScale
        let rMid = mix(14.4, 19.0, up) * slScale
        let rChest = mix(14.6, 16.4, up) * slScale
        let torsoBands: [(Double, Double, Double)] = [
            (-0.02, 1.5, 1.9), (0.24, 1.95, 2.1), (0.49, 1.5, 2.1), (0.74, 1.95, 2.1), (0.98, 1.45, 1.9)
        ]
        for (u, arc, hw) in torsoBands {
            let center = Vec3.bezier(rig.pelvis, rig.mid, rig.chest, t: u)
            let rad = (1 - u) * (1 - u) * rPelvis + 2 * u * (1 - u) * rMid + u * u * rChest
            drawSurfaceBand(
                in: ctx, ws: ws,
                sampleAt: ringSampler(
                    center: center,
                    tangent: bezTangent(rig.pelvis, rig.mid, rig.chest, clamp(u, 0, 1)),
                    upHint: rig.back,
                    radius: rad,
                    arcSpan: arc
                ),
                halfWidth: hw, steps: steps, depthBias: 4.0
            )
        }

        // Leg stripes
        for leg in [rig.legFL, rig.legFR, rig.legBL, rig.legBR] {
            let rootAnchor = leg.hip.lerped(to: leg.isFront ? rig.chest : rig.pelvis, t: 0.22)
            let outHint = frame.dir(Vec3(leg.side, 0, 0.35))
            let ctrl = Vec3(
                leg.knee.x * 1.7 - (leg.hip.x + leg.paw.x) * 0.35,
                leg.knee.y * 1.7 - (leg.hip.y + leg.paw.y) * 0.35,
                leg.knee.z * 1.7 - (leg.hip.z + leg.paw.z) * 0.35
            )
            let r0 = leg.isFront ? 7.4 : mix(8.6, 12.0, up)
            let r1 = leg.isFront ? 6.4 : mix(7.2, 9.5, up)
            for u in [0.56, 0.86] {
                let rad = (1 - u) * (1 - u) * r0 + 2 * u * (1 - u) * r1 + u * u * 5.1
                drawSurfaceBand(
                    in: ctx, ws: ws,
                    sampleAt: ringSampler(
                        center: Vec3.bezier(rootAnchor, ctrl, leg.paw, t: u),
                        tangent: bezTangent(rootAnchor, ctrl, leg.paw, u),
                        upHint: outHint,
                        radius: rad,
                        arcSpan: 1.35
                    ),
                    halfWidth: 1.35, steps: 10, depthBias: 2.5
                )
            }
        }

        // Tail stripes & tip
        let tailN = CatRigSpec.tailN
        let viewUp = Vec3(0, CatRigSpec.sinElev, CatRigSpec.cosElev)
        for u in [2.5, 4.7, 6.9, 9.1] {
            let idx = Int(floor(u))
            let pos = rig.tail[idx].lerped(to: rig.tail[idx + 1], t: u - Double(idx))
            let tan = (rig.tail[idx + 1] - rig.tail[idx]).normalized(fallback: Vec3(0, 1, 0))
            drawSurfaceBand(
                in: ctx, ws: ws,
                sampleAt: ringSampler(center: pos, tangent: tan, upHint: viewUp, radius: SolvedCatRig.tailRadius(u), arcSpan: 1.75),
                halfWidth: 1.25, steps: 10, depthBias: 2.0, taper: false
            )
        }
        ctx.fillPath()

        let tipProj = CatRigSolver.projectRigYDown(rig.tail[tailN])
        if ws.depthAt(x: tipProj.x, y: tipProj.y, skipMask: 1 << RigWorkspace.partTail) < tipProj.depth + 1.0 {
            ctx.beginPath()
            for u in [10.9, 11.4, 12.0] {
                let idx = min(tailN - 1, Int(floor(u)))
                let pt = CatRigSolver.projectRigYDown(rig.tail[idx].lerped(to: rig.tail[idx + 1], t: u - Double(idx)))
                let r = SolvedCatRig.tailRadius(u) + 0.9
                ctx.move(to: CGPoint(x: pt.x + r, y: pt.y))
                ctx.addArc(center: CGPoint(x: pt.x, y: pt.y), radius: CGFloat(r), startAngle: 0, endAngle: CGFloat(tau), clockwise: false)
            }
            ctx.fillPath()
        }

        // Head cheek, crown & forehead M stripes
        let sk = CatRigSpec.skull
        let hxN = rig.headAxisX.normalized()
        let hyN = rig.headAxisY.normalized()
        let hzN = rig.headAxisZ.normalized()

        func skullPoint(az: Double, el: Double) -> (p: Vec3, n: Vec3) {
            let sx = sk.0 * sin(az)
            let sy = sk.1 * cos(az) * sin(el)
            let sz = sk.2 * cos(az) * cos(el)
            let nx = sx / (sk.0 * sk.0)
            let ny = sy / (sk.1 * sk.1)
            let nz = sz / (sk.2 * sk.2)
            let n = (hxN * nx + hyN * ny + hzN * nz).normalized()
            return (rig.headPoint(sx, sy, sz), n)
        }

        func headBand(_ a0: Double, _ e0: Double, _ a1: Double, _ e1: Double, _ hw: Double, _ st: Int) {
            drawSurfaceBand(
                in: ctx, ws: ws,
                sampleAt: { k in
                    let u = (k + 1.0) * 0.5
                    let p0 = skullPoint(az: mix(a0, a1, u), el: mix(e0, e1, u))
                    let p1 = skullPoint(az: mix(a0, a1, u + 0.03), el: mix(e0, e1, u + 0.03))
                    let t = (p1.p - p0.p).cross(p0.n).normalized()
                    return SurfaceSample(p: p0.p, n: p0.n, t: t)
                },
                halfWidth: hw, steps: st, depthBias: 1.2
            )
        }

        ctx.beginPath()
        for side in [1.0, -1.0] {
            headBand(side * 0.98, 0.02, side * 1.5, -0.25, 1.25, 8)
            headBand(side * 0.94, -0.42, side * 1.42, -0.95, 1.2, 8)
            headBand(side * 0.36, 1.85, side * 0.42, 2.75, 1.5, 10)
        }
        headBand(0, 1.75, 0, 2.95, 1.7, 12)
        ctx.fillPath()

        // Forehead M-stripes fade smoothly out under the Loading spinner
        let foreheadAlpha = 1.0 - clamp(pose.spinner.alpha, 0.0, 1.0)
        if foreheadAlpha > 0.01 {
            ctx.saveGState()
            ctx.setAlpha(CGFloat(foreheadAlpha))
            ctx.beginPath()
            headBand(0, 0.62, 0, 1.6, 1.7, 12)
            for side in [1.0, -1.0] {
                headBand(side * 0.27, 0.68, side * 0.3, 1.5, 1.5, 12)
            }
            ctx.fillPath()
            ctx.restoreGState()
        }
    }

    /// Subtle white chest bib & paw mittens for the Tuxedo coat, clipped cleanly inside the SDF silhouette.
    private static func drawTuxedoMarkings(in ctx: any CatInk, rig: SolvedCatRig) {
        let sinE = CatRigSpec.sinElev
        let cosE = CatRigSpec.cosElev
        let forwardDot = rig.headAxisZ.y * sinE + rig.headAxisZ.z * cosE
        ctx.setFillColor(CGColor(srgbRed: 0.965, green: 0.965, blue: 0.955, alpha: 1.0))

        if forwardDot > 0.05 {
            let bibPos = CatRigSolver.projectRigYDown(rig.chest + rig.headAxisZ.normalized() * 8.0 + Vec3(0, -3.5, 0))
            let rx = 8.5 * min(1.0, forwardDot * 1.4)
            let ry = 10.5
            ctx.fillEllipse(in: CGRect(x: bibPos.x - rx, y: bibPos.y - ry, width: rx * 2, height: ry * 2))
        }
        for leg in [rig.legFL, rig.legFR, rig.legBL, rig.legBR] {
            let p = CatRigSolver.projectRigYDown(leg.foot)
            ctx.fillEllipse(in: CGRect(x: p.x - 4.4, y: p.y - 3.6, width: 8.8, height: 7.2))
        }
    }

    // MARK: - 3D Geodesic Skull Decals (`CV`, `BV`, `DV`)

    private struct DecalPoint {
        let u: Double
        let v: Double
        let f: Double
        let ok: Bool
    }

    private static func makeSkullDecal(
        ws: RigWorkspace,
        rig: SolvedCatRig,
        az: Double,
        el: Double,
        depthBias: Double = 0.3
    ) -> (Double, Double) -> DecalPoint {
        let sk = CatRigSpec.skull
        let hx = rig.headAxisX
        let hy = rig.headAxisY
        let hz = rig.headAxisZ
        let sinE = CatRigSpec.sinElev
        let cosE = CatRigSpec.cosElev

        let h = sin(az) * cos(el)
        let g = sin(el)
        let e = cos(az) * cos(el)
        let s = 1.0 / ((h / sk.0) * (h / sk.0) + (g / sk.1) * (g / sk.1) + (e / sk.2) * (e / sk.2)).squareRoot()
        let gx = h * s, gy = g * s, gz = e * s
        let normal = Vec3(gx / (sk.0 * sk.0), gy / (sk.1 * sk.1), gz / (sk.2 * sk.2)).normalized()
        let tangentU = Vec3(normal.z, 0, -normal.x).normalized(fallback: Vec3(1, 0, 0))
        let tangentV = normal.cross(tangentU)

        return { b, d in
            var tx = gx + tangentU.x * b + tangentV.x * d
            var ty = gy + tangentU.y * b + tangentV.y * d
            var tz = gz + tangentU.z * b + tangentV.z * d
            let p = 1.0 / ((tx / sk.0) * (tx / sk.0) + (ty / sk.1) * (ty / sk.1) + (tz / sk.2) * (tz / sk.2)).squareRoot()
            tx *= p; ty *= p; tz *= p
            let nx = tx / (sk.0 * sk.0)
            let ny = ty / (sk.1 * sk.1)
            let nz = tz / (sk.2 * sk.2)
            let nLen = hypot(hypot(nx, ny), nz)
            let ky = hx.y * nx + hy.y * ny + hz.y * nz
            let kz = hx.z * nx + hy.z * ny + hz.z * nz
            let world = rig.headPoint(tx, ty, tz)
            let facing = (ky * sinE + kz * cosE) / max(1e-9, nLen) / CatRigSpec.headScale
            let u = world.x
            let v = world.z * sinE - world.y * cosE
            let depth = world.z * cosE + world.y * sinE
            let ok = facing > 0.06 && ws.depthAt(x: u, y: v, skipMask: 1 << RigWorkspace.partSkull) < depth + depthBias
            return DecalPoint(u: u, v: v, f: facing, ok: ok)
        }
    }

    private static func strokeDecal(
        in ctx: any CatInk,
        pts: [DecalPoint],
        closed: Bool,
        width: Double,
        minWidth: Double
    ) {
        let count = pts.count
        var fSum = 0.0
        var okCount = 0
        for p in pts where p.ok {
            fSum += p.f
            okCount += 1
        }
        guard okCount >= 2 else { return }
        ctx.setLineWidth(CGFloat(max(minWidth, width * (0.45 + 0.55 * clamp(fSum / Double(okCount) * 1.15, 0, 1)))))
        ctx.beginPath()
        if closed && okCount == count {
            for (i, p) in pts.enumerated() {
                let pt = CGPoint(x: p.u, y: p.v)
                if i == 0 { ctx.move(to: pt) } else { ctx.addLine(to: pt) }
            }
            ctx.closePath()
        } else {
            var start = 0
            if closed {
                while start < count && pts[start].ok { start += 1 }
            }
            var drawing = false
            for i in 0..<count {
                let p = pts[(start + i) % count]
                if p.ok {
                    let pt = CGPoint(x: p.u, y: p.v)
                    if drawing { ctx.addLine(to: pt) } else { ctx.move(to: pt) }
                    drawing = true
                } else {
                    drawing = false
                }
            }
        }
        ctx.strokePath()
    }

    private static func drawFace(
        in ctx: any CatInk,
        ws: RigWorkspace,
        rig: SolvedCatRig,
        pose: CatPose,
        palette: CatPalette,
        effScale: Double,
        hi: Bool
    ) {
        let eyes = pose.eyes
        let minW = 0.95 / effScale
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        let openVal = clamp(eyes.open, 0.0, 1.25)
        let happyVal = clamp(eyes.happy, 0.0, 1.0)
        let dizzyVal = clamp(eyes.dizzy, 0.0, 1.0)

        // 1. Eyes (left +1, right -1)
        for side in [1.0, -1.0] {
            let decal = makeSkullDecal(
                ws: ws, rig: rig,
                az: side * CatRigSpec.eyeAz + clamp(eyes.lookX, -1, 1) * 0.09,
                el: CatRigSpec.eyeEl + clamp(eyes.lookY, -1, 1) * 0.09
            )
            let vis = smooth(0.08, 0.26, decal(0, 0).f)
            if vis <= 0 { continue }

            ctx.saveGState()
            ctx.setAlpha(CGFloat(vis))

            let isLid = max(happyVal, 1.0 - smooth(0.3, 0.55, openVal))
            ctx.setStrokeColor((dizzyVal > 0.5 || isLid > 0.5) ? palette.lid : palette.eye)

            if dizzyVal > 0.5 {
                let segs = hi ? 44 : 30
                let phase = eyes.phase * side
                let maxR = CatRigSpec.eyeR + 0.5
                var pts: [DecalPoint] = []
                pts.reserveCapacity(segs + 1)
                for i in 0...segs {
                    let u = Double(i) / Double(segs)
                    let ang = u * tau * 2.15 + phase
                    let rad = maxR * (0.06 + 0.94 * u)
                    pts.append(decal(cos(ang) * rad * side, sin(ang) * rad))
                }
                strokeDecal(in: ctx, pts: pts, closed: false, width: CatRigSpec.eyeW * 0.92, minWidth: minW)
                ctx.restoreGState()
                continue
            }

            let radius = CatRigSpec.eyeR * mix(1.0, 0.75, dizzyVal * 2.0)
            let segs = hi ? 40 : 26
            let p = min(openVal, 1.0)
            var topLift = p > 0.12 ? mix(0.3, 1.0, (p - 0.12) / 0.88) : mix(-0.5, 0.3, p / 0.12)
            var botDrop = mix(-0.5, -1.0, min(1.0, p / 0.3))
            let tilt = 0.16 * smooth(0.0, 0.3, p) * (1.0 - smooth(0.45, 0.95, p)) * (1.0 - happyVal) * side
            if openVal > 1.0 {
                topLift = openVal
                botDrop = -openVal
            }
            topLift = mix(topLift, 0.62, happyVal)
            botDrop = mix(botDrop, 0.62, happyVal)
            let yOff = mix(mix(1.2, 0.0, p), -2.0, happyVal)
            let xScale = mix(1.0, 1.04, max(happyVal, 1.0 - p))

            var pts: [DecalPoint] = []
            pts.reserveCapacity(segs)
            for k in 0..<segs {
                let ang = Double(k) / Double(segs) * tau
                let sv = sin(ang)
                let cv = cos(ang)
                let lx = cv * radius * xScale
                let ly = yOff + radius * ((sv > 0 ? topLift * sv : -botDrop * sv) - (sv > 0 ? tilt * cv * sv : 0.0))
                pts.append(decal(lx, ly))
            }

            if let pupilColor = palette.pupil, isLid <= 0.5 {
                let visible = pts.filter(\.ok)
                if visible.count > 5 {
                    ctx.setFillColor(pupilColor)
                    ctx.beginPath()
                    for (i, pt) in visible.enumerated() {
                        let cg = CGPoint(x: pt.u, y: pt.v)
                        if i == 0 { ctx.move(to: cg) } else { ctx.addLine(to: cg) }
                    }
                    ctx.closePath()
                    ctx.fillPath()
                }
            }
            strokeDecal(in: ctx, pts: pts, closed: true, width: CatRigSpec.eyeW * mix(1.0, 1.12, happyVal), minWidth: minW)
            ctx.restoreGState()
        }

        // 2. Open mouth with tongue & twin white fangs (`m > 0.03`)
        let m = clamp(pose.mouth.open, 0.0, 1.15)
        if m > 0.03 {
            let decal = makeSkullDecal(ws: ws, rig: rig, az: 0, el: -0.3, depthBias: 0.6)
            let vis = smooth(0.06, 0.24, decal(0, 0).f)
            if vis > 0 {
                let b = mix(2.8, 8.0, min(1.0, m).squareRoot())
                let depth = 12.5 * m
                let topY = 3.2
                let segs = hi ? 36 : 22

                func fillPoly(_ coords: [(Double, Double)], color: CGColor) {
                    let mapped = coords.map { decal($0.0, $0.1) }.filter(\.ok)
                    guard mapped.count >= 3 else { return }
                    ctx.setFillColor(color)
                    ctx.beginPath()
                    for (i, pt) in mapped.enumerated() {
                        let cg = CGPoint(x: pt.u, y: pt.v)
                        if i == 0 { ctx.move(to: cg) } else { ctx.addLine(to: cg) }
                    }
                    ctx.closePath()
                    ctx.fillPath()
                }

                ctx.saveGState()
                ctx.setAlpha(CGFloat(vis))

                var cavity: [(Double, Double)] = []
                var tongue: [(Double, Double)] = []
                cavity.reserveCapacity(segs)
                tongue.reserveCapacity(segs)
                for i in 0..<segs {
                    let u = Double(i) / Double(segs) * tau
                    let su = sin(u)
                    let cu = cos(u)
                    cavity.append((
                        cu * b * (su < 0 ? (1.0 - 0.1 * su * su) : 1.0),
                        topY - 1.6 * m + su * (su > 0 ? 2.2 * m : depth)
                    ))
                    tongue.append((
                        cu * b * 0.62,
                        topY - 1.6 * m - depth * 0.72 + su * depth * (su > 0 ? 0.26 : 0.2)
                    ))
                }

                fillPoly(cavity, color: palette.mouth)
                fillPoly(tongue, color: CGColor(srgbRed: 0.949, green: 0.529, blue: 0.549, alpha: 1.0)) // #F2878C
                if m > 0.35 {
                    let white = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
                    for side in [1.0, -1.0] {
                        fillPoly([
                            (side * b * 0.74, topY - 0.5 * m),
                            (side * b * 0.34, topY + 0.3 * m),
                            (side * b * 0.52, topY - 4.2 * m)
                        ], color: white)
                    }
                }
                ctx.restoreGState()
            }
        }

        // 3. Forehead 8-spoke loading spinner
        let sinE = CatRigSpec.sinElev
        let cosE = CatRigSpec.cosElev
        let spinVis = clamp(pose.spinner.alpha, 0.0, 1.0) * smooth(-0.5, -0.15, rig.headAxisZ.y * sinE + rig.headAxisZ.z * cosE)
        if spinVis > 0.01 {
            let decal = makeSkullDecal(ws: ws, rig: rig, az: 0, el: CatRigSpec.spinEl, depthBias: 5.0)
            let spinR = CatRigSpec.spinR
            let halfSeg = (CatRigSpec.spokeL - CatRigSpec.spokeW) * 0.5
            let capR = CatRigSpec.spokeW * 0.5
            let phase = pose.spinner.phase - floor(pose.spinner.phase)

            for q in 0..<8 {
                let ang = Double(q) / 8.0 * tau
                let sa = sin(ang), ca = cos(ang)
                @inline(__always) func spokePt(_ o: Double, _ oa: Double) -> DecalPoint {
                    decal(-(sa * o) - ca * oa, ca * o - sa * oa)
                }
                let centerPt = spokePt(spinR, 0)
                let spokeVis = centerPt.ok ? smooth(0.16, 0.42, centerPt.f) : 0.0
                if spokeVis < 0.02 { continue }

                let k = (phase - Double(q) / 8.0) - floor(phase - Double(q) / 8.0)
                let shade = smooth(0.12, 0.98, k)
                let r = mix(palette.spinLight.0, palette.spinDark.0, shade) / 255.0
                let g = mix(palette.spinLight.1, palette.spinDark.1, shade) / 255.0
                let b = mix(palette.spinLight.2, palette.spinDark.2, shade) / 255.0
                ctx.setFillColor(CGColor(srgbRed: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: CGFloat(spinVis * spokeVis)))
                ctx.beginPath()
                for o in 0..<14 {
                    let dir: Double = o < 7 ? 1.0 : -1.0
                    let capAng = Double(o % 7) / 6.0 * .pi - .pi * 0.5 + (dir < 0 ? .pi : 0.0)
                    let pt = spokePt(spinR + dir * halfSeg + cos(capAng) * capR, sin(capAng) * capR)
                    let cg = CGPoint(x: pt.u, y: pt.v)
                    if o == 0 { ctx.move(to: cg) } else { ctx.addLine(to: cg) }
                }
                ctx.closePath()
                ctx.fillPath()
            }
        }
    }

    // MARK: - Comic & Atmospheric FX (`qV`, `yV`, `cV`, `AV`)

    private static let letterGlyphs: [Character: (width: Double, strokes: [[(Double, Double)]])] = [
        "M": (10.6, [[(0.2, 10.3), (0.9, 0.1), (4.7, 6.6), (8.5, -0.3), (9.5, 10.0)]]),
        "E": (6.6, [[(6.3, 0.2), (0.5, 0.0), (0.0, 9.8), (6.6, 10.1)], [(-0.3, 5.1), (5.3, 4.6)]]),
        "O": (9.4, [[(5.4, -0.2), (1.5, 0.9), (-0.1, 5.2), (1.8, 9.4), (5.2, 10.1), (8.8, 8.0), (9.3, 4.0), (7.3, 0.6), (4.0, 0.1)]]),
        "W": (12.0, [[(0.0, -0.2), (2.8, 10.1), (6.0, 2.6), (8.9, 9.8), (12.1, -0.6)]]),
        "!": (1.2, [[(0.9, -0.9), (0.4, 6.3)], [(0.1, 9.7), (0.4, 10.0)]])
    ]

    private static let letterJitter: [(Double, Double)] = [
        (-7, 0.7), (4, -0.8), (-3, 0.5), (6, -0.3), (9, -0.9)
    ]

    @inline(__always)
    private static func hashNoise(_ e: Double) -> Double {
        let r = sin(e * 127.1 + 3.7) * 43758.5453
        return (r - floor(r)) * 2.0 - 1.0
    }

    private static func drawTaperedInkLine(in ctx: any CatInk, pts: [(Double, Double)], widthAt: (Double) -> Double) {
        let n = pts.count
        guard n >= 2 else { return }
        var sideA: [CGPoint] = []
        var sideB: [CGPoint] = []
        sideA.reserveCapacity(n)
        sideB.reserveCapacity(n)
        for i in 0..<n {
            let pPrev = pts[max(0, i - 1)]
            let pNext = pts[min(n - 1, i + 1)]
            let len = max(1e-6, hypot(pNext.0 - pPrev.0, pNext.1 - pPrev.1))
            let hw = widthAt(Double(i) / Double(n - 1)) * 0.5
            let nx = -(pNext.1 - pPrev.1) / len * hw
            let ny = (pNext.0 - pPrev.0) / len * hw
            sideA.append(CGPoint(x: pts[i].0 + nx, y: pts[i].1 + ny))
            sideB.append(CGPoint(x: pts[i].0 - nx, y: pts[i].1 - ny))
        }
        ctx.beginPath()
        for (i, pt) in sideA.enumerated() {
            if i == 0 { ctx.move(to: pt) } else { ctx.addLine(to: pt) }
        }
        for pt in sideB.reversed() {
            ctx.addLine(to: pt)
        }
        ctx.closePath()
        ctx.fillPath()

        for (pt, u) in [(pts[0], 0.0), (pts[n - 1], 1.0)] {
            let r = widthAt(u) * 0.5
            ctx.beginPath()
            ctx.addArc(center: CGPoint(x: pt.0, y: pt.1), radius: CGFloat(r), startAngle: 0, endAngle: CGFloat(tau), clockwise: false)
            ctx.fillPath()
        }
    }

    private static func drawStickerShape(
        in ctx: any CatInk,
        buildPath: () -> Void,
        fillColor: CGColor?,
        strokeColor: CGColor?,
        strokeWidth: Double
    ) {
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        ctx.setStrokeColor(CatPalette.colSticker)
        ctx.setLineWidth(CGFloat((strokeColor != nil ? strokeWidth : 0.0) + 2.6))
        buildPath()
        ctx.strokePath()
        if let fill = fillColor {
            ctx.setFillColor(fill)
            buildPath()
            ctx.fillPath()
        }
        if let stroke = strokeColor {
            ctx.setStrokeColor(stroke)
            ctx.setLineWidth(CGFloat(strokeWidth))
            buildPath()
            ctx.strokePath()
        }
    }

    private static func drawMeowBubble(
        in ctx: any CatInk,
        rig: SolvedCatRig,
        fx: CatFXState,
        viewBounds: (Double, Double, Double, Double)?
    ) {
        let loud = clamp(fx.loud, 0.0, 1.0)
        let meowVal = clamp(fx.meow, 0.0, 1.0)
        let word = loud > 0.5 ? "MEOW!" : "MEOW"
        let spacing = 3.1
        let boilSeed = fx.boil * 31.0
        let scale = mix(0.72, 1.0, loud) * mix(0.35, 1.0, meowVal)

        let chars = Array(word)
        var textWidth = -spacing
        for ch in chars {
            textWidth += (letterGlyphs[ch]?.width ?? 8.0) + spacing
        }
        let rx = (textWidth * 0.5 + 10.5) * scale
        let ry = 13.6 * scale
        let head2D = CatRigSolver.projectRigYDown(rig.head)
        let biasX = clamp(rig.headAxisZ.x / CatRigSpec.headScale * 1.5, -1.0, 1.0)
        var bx = head2D.x + biasX * 24.0
        var by = head2D.y - 53.5 - 4.0 * loud
        if let vb = viewBounds {
            bx = clamp(bx, vb.0 + rx + 5.0, max(vb.0 + rx + 5.0, vb.2 - rx - 5.0))
            by = clamp(by, vb.1 + ry + 4.5, max(vb.1 + ry + 4.5, vb.3))
        }

        func wobblePt(_ cx: Double, _ cy: Double, _ k: Double, _ n: Double, _ ang: Double, _ seed: Double, _ amp: Double) -> (Double, Double) {
            let ca = cos(ang), sa = sin(ang)
            let w = 1.0 + amp * (sin(2.0 * ang + seed) * 0.5 + sin(3.0 * ang + seed * 1.7) * 0.35 + sin(5.0 * ang + seed * 2.3) * 0.18)
            let expP = k > 9.0 * scale ? 0.86 : 1.0
            let sx = (ca < 0 ? -1.0 : (ca > 0 ? 1.0 : 0.0)) * pow(abs(ca), expP)
            let sy = (sa < 0 ? -1.0 : (sa > 0 ? 1.0 : 0.0)) * pow(abs(sa), expP)
            return (cx + sx * k * w, cy + sy * n * w)
        }

        func drawBubbleOval(_ cx: Double, _ cy: Double, _ k: Double, _ n: Double, _ seed: Double, _ amp: Double, _ overlap: Double, _ inkW: Double) {
            let segs = k > 9.0 * scale ? 64 : 24
            let startA = -2.2
            ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            ctx.beginPath()
            for i in 0..<segs {
                let pt = wobblePt(cx, cy, k, n, startA + Double(i) / Double(segs) * tau, seed, amp)
                if i == 0 { ctx.move(to: CGPoint(x: pt.0, y: pt.1)) } else { ctx.addLine(to: CGPoint(x: pt.0, y: pt.1)) }
            }
            ctx.closePath()
            if k < 9.0 * scale {
                ctx.saveGState()
                ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
                ctx.setLineWidth(CGFloat(inkW + 3.0 * scale))
                ctx.drawPath(using: .fillStroke)
                ctx.restoreGState()
            } else {
                ctx.fillPath()
            }

            var outlinePts: [(Double, Double)] = []
            outlinePts.reserveCapacity(segs + 1)
            for i in 0...segs {
                let u = Double(i) / Double(segs)
                let pt = wobblePt(cx, cy, k, n, startA + u * (tau + overlap), seed, amp)
                let grow = 1.0 + amp * 1.5 * (smooth(0.8, 1.0, u) - smooth(0.86, 1.0, 1.0 - u) * 0.5)
                outlinePts.append((cx + (pt.0 - cx) * grow, cy + (pt.1 - cy) * grow))
            }
            ctx.setFillColor(CatPalette.colInk)
            drawTaperedInkLine(in: ctx, pts: outlinePts) { u in
                inkW * (0.8 + 0.3 * sin(u * 9.0 + seed) * sin(u * 4.0 + 1.0)) * (0.45 + 0.55 * smooth(0.0, 0.09, min(u, 1.0 - u)))
            }
        }

        ctx.saveGState()
        ctx.setAlpha(CGFloat(smooth(0.05, 0.4, meowVal)))
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)

        let qx = head2D.x + biasX * 5.0
        let mx = bx + clamp((qx - bx) * 0.55, -rx * 0.62, rx * 0.62)
        let ratio = (mx - bx) / max(1e-6, rx)
        let py = ry * max(0.0, 1.0 - ratio * ratio).squareRoot() + 1.2 * scale
        let jx = clamp(qx - mx, -8.0, 8.0) * scale

        drawBubbleOval(mx + jx * 0.35, by + py + 4.6 * scale, 3.9 * scale, 3.0 * scale, 1.3 + boilSeed, 0.1, 0.4, 1.7 * scale)
        drawBubbleOval(mx + jx, by + py + 11.2 * scale, 2.2 * scale, 1.8 * scale, 4.1 + boilSeed, 0.1, 0.4, 1.4 * scale)
        drawBubbleOval(bx, by, rx, ry, 0.6 + boilSeed * 0.4, 0.045, 0.3, 3.0 * scale)

        ctx.setStrokeColor(CatPalette.colInk)
        var cursorX = bx - textWidth * 0.5 * scale
        for (uIdx, ch) in chars.enumerated() {
            guard let glyph = letterGlyphs[ch] else { continue }
            let jit = letterJitter[uIdx % letterJitter.count]
            let rot = (jit.0 + 1.6 * hashNoise(Double(uIdx) + boilSeed)) * .pi / 180.0
            let cr = cos(rot), sr = sin(rot)
            for (sIdx, stroke) in glyph.strokes.enumerated() {
                var pts: [CGPoint] = []
                pts.reserveCapacity(stroke.count)
                for (dIdx, rawPt) in stroke.enumerated() {
                    let seed = Double(uIdx * 40 + sIdx * 9 + dIdx) + boilSeed
                    let lx = (rawPt.0 - glyph.width * 0.5 + hashNoise(seed) * 0.32) * scale
                    let ly = (rawPt.1 - 5.0 + hashNoise(seed + 0.5) * 0.32) * scale
                    pts.append(CGPoint(
                        x: cursorX + glyph.width * 0.5 * scale + lx * cr - ly * sr,
                        y: by + jit.1 * scale + lx * sr + ly * cr
                    ))
                }
                ctx.setLineWidth(CGFloat((2.45 + 0.35 * hashNoise(Double(uIdx * 3 + sIdx))) * scale))
                ctx.beginPath()
                ctx.move(to: pts[0])
                for r in 1..<pts.count {
                    let prev = pts[r - 1]
                    let curr = pts[r]
                    if ch == "O" {
                        if r + 1 < pts.count {
                            let nxt = pts[r + 1]
                            ctx.addQuadCurve(to: CGPoint(x: (curr.x + nxt.x) * 0.5, y: (curr.y + nxt.y) * 0.5), control: curr)
                        } else {
                            ctx.addLine(to: curr)
                        }
                    } else {
                        let bend = 0.045 * hashNoise(Double(uIdx * 7 + sIdx * 3 + r))
                        let ctrl = CGPoint(
                            x: (prev.x + curr.x) * 0.5 - (curr.y - prev.y) * CGFloat(bend),
                            y: (prev.y + curr.y) * 0.5 + (curr.x - prev.x) * CGFloat(bend)
                        )
                        ctx.addQuadCurve(to: curr, control: ctrl)
                    }
                }
                ctx.strokePath()
            }
            cursorX += (glyph.width + spacing) * scale
        }
        ctx.restoreGState()
    }

    private static func drawFX(
        in ctx: any CatInk,
        rig: SolvedCatRig,
        pose: CatPose,
        layer: FXLayer,
        viewBounds: (Double, Double, Double, Double)?
    ) {
        let fx = pose.fx
        guard fx.isVisible else { return }
        let gPhase = fx.phase - floor(fx.phase)
        let isFront = layer == .front
        let isBack = layer == .back
        let head2D = CatRigSolver.projectRigYDown(rig.head)

        ctx.saveGState()
        defer { ctx.restoreGState() }

        // 1. Orbiting 3D dizzy stars (depth-split across back & front layers!)
        if fx.stars > 0.01 {
            let orbitR = 24.0 * (0.7 + 0.3 * fx.stars)
            let starY = rig.head.y + 40.0
            var stars: [Vec3] = []
            stars.reserveCapacity(5)
            for i in 0..<5 {
                let ang = (Double(i) / 5.0 + gPhase) * tau
                stars.append(Vec3(rig.head.x + cos(ang) * orbitR, starY + 1.5 * sin(ang * 2.0), rig.head.z + sin(ang) * orbitR))
            }
            stars.sort { $0.z < $1.z }
            for st in stars {
                let behindHead = st.z < rig.head.z
                if behindHead ? !isBack : !isFront { continue }
                let pt = CatRigSolver.projectRigYDown(st)
                let rad = 4.1 * (0.85 + 0.15 * (st.z - rig.head.z) / orbitR) * mix(0.4, 1.0, fx.stars)
                ctx.saveGState()
                ctx.setAlpha(CGFloat(clamp(fx.stars * 1.5, 0, 1)))
                drawStickerShape(in: ctx, buildPath: {
                    ctx.beginPath()
                    for d in 0..<10 {
                        let ang = -.pi * 0.5 + Double(d) * .pi / 5.0
                        let r = (d & 1) != 0 ? rad * 0.52 : rad
                        let cg = CGPoint(x: pt.x + cos(ang) * r, y: pt.y + sin(ang) * r)
                        if d == 0 { ctx.move(to: cg) } else { ctx.addLine(to: cg) }
                    }
                    ctx.closePath()
                }, fillColor: CatPalette.colAmber, strokeColor: nil, strokeWidth: 0)
                ctx.restoreGState()
            }
        }

        // 2. Sleep Zzz (front layer)
        if isFront && fx.zzz > 0.01 {
            let zStroke = CGColor(srgbRed: 0.227, green: 0.227, blue: 0.227, alpha: 1.0) // #3a3a3a
            for b in 0..<3 {
                let u = (gPhase + Double(b) / 3.0).truncatingRemainder(dividingBy: 1.0)
                let alpha = smooth(0.0, 0.18, u) * (1.0 - smooth(0.72, 1.0, u)) * fx.zzz
                if alpha < 0.02 { continue }
                let sz = mix(2.4, 5.4, u)
                let px = head2D.x + 17.0 + u * 17.0 + sin(u * 7.0) * 2.2
                let py = head2D.y - 20.0 - u * 30.0
                let rot = -0.14 + 0.1 * sin(u * 6.0)
                ctx.saveGState()
                ctx.setAlpha(CGFloat(alpha))
                ctx.translateBy(x: CGFloat(px), y: CGFloat(py))
                ctx.rotate(by: CGFloat(rot))
                drawStickerShape(in: ctx, buildPath: {
                    ctx.beginPath()
                    ctx.move(to: CGPoint(x: -sz * 0.8, y: -sz))
                    ctx.addLine(to: CGPoint(x: sz * 0.8, y: -sz))
                    ctx.addLine(to: CGPoint(x: -sz * 0.8, y: sz))
                    ctx.addLine(to: CGPoint(x: sz * 0.8, y: sz))
                }, fillColor: nil, strokeColor: zStroke, strokeWidth: mix(1.5, 2.2, u))
                ctx.restoreGState()
            }
        }

        // 3. Rising golden hearts (front layer)
        if isFront && fx.hearts > 0.01 {
            for b in 0..<3 {
                let u = (gPhase + Double(b) / 3.0).truncatingRemainder(dividingBy: 1.0)
                let alpha = smooth(0.0, 0.15, u) * (1.0 - smooth(0.7, 1.0, u)) * fx.hearts
                if alpha < 0.02 { continue }
                let side: Double = b == 1 ? -1.0 : 1.0
                let sz = mix(2.6, 4.8, smooth(0.0, 0.5, u))
                let px = head2D.x + side * (22.0 + 9.0 * u + 2.5 * sin(u * 9.0 + Double(b)))
                let py = head2D.y - 14.0 - u * 32.0
                let rot = 0.16 * sin(u * 8.0 + Double(b))
                ctx.saveGState()
                ctx.setAlpha(CGFloat(alpha))
                ctx.translateBy(x: CGFloat(px), y: CGFloat(py))
                ctx.rotate(by: CGFloat(rot))
                ctx.scaleBy(x: CGFloat(sz), y: CGFloat(sz))
                let heartPath = CGMutablePath()
                heartPath.move(to: CGPoint(x: 0, y: 1))
                heartPath.addCurve(to: CGPoint(x: -0.5, y: -1.05), control1: CGPoint(x: -1.5, y: -0.05), control2: CGPoint(x: -1.15, y: -1.15))
                heartPath.addCurve(to: CGPoint(x: 0, y: -0.5), control1: CGPoint(x: -0.2, y: -1.0), control2: CGPoint(x: 0, y: -0.75))
                heartPath.addCurve(to: CGPoint(x: 0.5, y: -1.05), control1: CGPoint(x: 0, y: -0.75), control2: CGPoint(x: 0.2, y: -1.0))
                heartPath.addCurve(to: CGPoint(x: 0, y: 1), control1: CGPoint(x: 1.15, y: -1.15), control2: CGPoint(x: 1.5, y: -0.05))
                heartPath.closeSubpath()

                ctx.setLineJoin(.round)
                ctx.setStrokeColor(CatPalette.colSticker)
                ctx.setLineWidth(CGFloat(2.6 / sz))
                ctx.addPath(heartPath)
                ctx.strokePath()
                ctx.setFillColor(CatPalette.colAmber)
                ctx.addPath(heartPath)
                ctx.fillPath()
                ctx.restoreGState()
            }
        }

        // 4. Hand-drawn MEOW! speech bubble (front layer)
        if isFront && fx.meow > 0.01 {
            drawMeowBubble(in: ctx, rig: rig, fx: fx, viewBounds: viewBounds)
        }

        // 5. Flanking purr vibration arcs (back layer)
        if isBack && fx.purr > 0.01 {
            let body2D = CatRigSolver.projectRigYDown(rig.chest.lerped(to: rig.head, t: 0.15))
            let leftEdge = min(rig.pelvis.x - 17.0, min(rig.chest.x - 18.0, head2D.x - 24.0))
            let rightEdge = max(rig.pelvis.x + 17.0, max(rig.chest.x + 18.0, head2D.x + 24.0))
            ctx.setLineCap(.round)
            let span = 0.3
            for side in [-1.0, 1.0] {
                for j in 0..<3 {
                    let u = (gPhase * 2.0 + Double(j) / 3.0).truncatingRemainder(dividingBy: 1.0)
                    let rad = 29.0 + u * 11.0
                    let alpha = smooth(0.0, 0.25, u) * (1.0 - smooth(0.55, 1.0, u)) * fx.purr
                    if alpha < 0.02 { continue }
                    ctx.saveGState()
                    ctx.setAlpha(CGFloat(alpha))
                    ctx.setStrokeColor(CatPalette.colGrey)
                    ctx.setLineWidth(1.5)
                    ctx.beginPath()
                    ctx.addArc(
                        center: CGPoint(x: side > 0 ? rightEdge - 24.0 : leftEdge + 24.0, y: body2D.y),
                        radius: CGFloat(rad),
                        startAngle: CGFloat(side > 0 ? -span : .pi - span),
                        endAngle: CGFloat(side > 0 ? span : .pi + span),
                        clockwise: false
                    )
                    ctx.strokePath()
                    ctx.restoreGState()
                }
            }
        }

        // 6. Radial paw-strike impact lines (layer chosen by facing Z)
        let fwdW = rig.frame.dir(Vec3(0, 0, 1))
        let impL = fx.impactL
        let impR = fx.impactR
        let both = impL > 0.01 && impR > 0.01
        if fwdW.z > 0.1 ? isFront : isBack {
            let strikes: [(Double, Vec3)] = both
                ? [(max(impL, impR), rig.legFL.foot.lerped(to: rig.legFR.foot, t: 0.5))]
                : [(impL, rig.legFL.foot), (impR, rig.legFR.foot)]
            let sinE = CatRigSpec.sinElev
            let cosE = CatRigSpec.cosElev
            let coreInk = CGColor(srgbRed: 0.169, green: 0.169, blue: 0.169, alpha: 1.0) // #2b2b2b

            for (strength, foot) in strikes where strength >= 0.01 {
                let rootY = pose.root.y
                let innerR = (both ? 17.0 : 11.0) + (1.0 - strength) * 7.0
                let rayLen = (3.0 + 5.0 * strength) * (both ? 1.15 : 1.0)
                let baseAng = atan2(fwdW.x, fwdW.z)

                ctx.saveGState()
                ctx.setAlpha(CGFloat(clamp(strength * 1.8, 0.0, 1.0)))
                ctx.setLineCap(.round)
                for pass in 0...1 {
                    ctx.beginPath()
                    for d in -2...2 {
                        let ang = baseAng + Double(d) * 0.62
                        let lenScale = (d & 1) != 0 ? 0.6 : 1.0
                        let sa = sin(ang), ca = cos(ang)
                        let r1 = innerR + rayLen * lenScale
                        ctx.move(to: CGPoint(x: foot.x + sa * innerR, y: (foot.z + ca * innerR) * sinE - rootY * cosE))
                        ctx.addLine(to: CGPoint(x: foot.x + sa * r1, y: (foot.z + ca * r1) * sinE - rootY * cosE))
                    }
                    ctx.setStrokeColor(pass == 1 ? coreInk : CatPalette.colSticker)
                    ctx.setLineWidth(pass == 1 ? 2.0 : 4.4)
                    ctx.strokePath()
                }
                ctx.restoreGState()
            }
        }
    }

    // MARK: - 5-Color Skeleton Debug Overlay (`xV`)

    private static func drawBones(in ctx: any CatInk, rig: SolvedCatRig, scale: Double) {
        let invScale = 1.0 / max(0.25, scale)
        ctx.saveGState()
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        let cyan = CGColor(srgbRed: 0.200, green: 0.710, blue: 0.898, alpha: 1.0)     // #33b5e5
        let pink = CGColor(srgbRed: 1.000, green: 0.365, blue: 0.451, alpha: 1.0)     // #ff5d73
        let violet = CGColor(srgbRed: 0.690, green: 0.486, blue: 1.000, alpha: 1.0)   // #b07cff
        let mint = CGColor(srgbRed: 0.373, green: 0.827, blue: 0.553, alpha: 1.0)     // #5fd38d
        let amber = CatPalette.colAmber                                                // #EAB73C
        let white = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)

        func chain(_ pts: [Vec3], color: CGColor) {
            ctx.setStrokeColor(color)
            ctx.setLineWidth(CGFloat(max(1.1, 1.4 * invScale)))
            ctx.beginPath()
            for (i, v) in pts.enumerated() {
                let p = CatRigSolver.projectRigYDown(v)
                if i == 0 { ctx.move(to: CGPoint(x: p.x, y: p.y)) } else { ctx.addLine(to: CGPoint(x: p.x, y: p.y)) }
            }
            ctx.strokePath()

            let r = CGFloat(max(1.15, 1.5 * invScale))
            ctx.setFillColor(white)
            ctx.setLineWidth(CGFloat(max(0.5, 0.7 * invScale)))
            for v in pts {
                let p = CatRigSolver.projectRigYDown(v)
                ctx.beginPath()
                ctx.addArc(center: CGPoint(x: p.x, y: p.y), radius: r, startAngle: 0, endAngle: CGFloat(tau), clockwise: false)
                ctx.drawPath(using: .fillStroke)
            }
        }

        chain([rig.chest, rig.legFL.hip, rig.legFL.knee, rig.legFL.paw, rig.legFL.toe], color: cyan)
        chain([rig.pelvis, rig.legBL.hip, rig.legBL.knee, rig.legBL.paw, rig.legBL.toe], color: cyan)
        chain([rig.chest, rig.legFR.hip, rig.legFR.knee, rig.legFR.paw, rig.legFR.toe], color: pink)
        chain([rig.pelvis, rig.legBR.hip, rig.legBR.knee, rig.legBR.paw, rig.legBR.toe], color: pink)
        chain([rig.pelvis] + rig.tail, color: violet)
        chain([rig.head, rig.earL.base, rig.earL.tip], color: mint)
        chain([rig.head, rig.earR.base, rig.earR.tip], color: mint)
        chain([rig.pelvis, rig.spine, rig.chest, rig.neck, rig.head], color: amber)
        ctx.restoreGState()
    }
}

private extension CatFXState {
    var isVisible: Bool {
        zzz > 0.01 || hearts > 0.01 || stars > 0.01 || impactL > 0.01 || impactR > 0.01 ||
        purr > 0.01 || meow > 0.01
    }
}

extension CatRenderer {
    /// Project the same bones and decals as draw(in:). No bitmap or contour
    /// samples pass back from the GPU to prepare the next frame.
    static func prepare(_ scene: MetalScene, width: Int, height: Int, pose rawPose: CatPose,
                        yaw: Double, ppu: Double, scale: Double, options: RenderOptions) {
        var pose = rawPose
        pose.root.yaw += yaw
        let rig = CatRigSolver.solve(pose)
        let ws = scene.workspace
        ws.buildEllipsoids(rig: rig, pose: pose, hi: false)
        let rigScale = CatProjection.rigScale(for: ppu)
        let unit = rigScale * scale
        ws.ensureGrid(scale: unit, allocate: false)
        let anchor = Double(height) / 2 + ppu * scale * CatProjection.renderAnchorYFactor
        let half = Double(width) / 2 / unit
        let view = (-half, -anchor / unit, half, (Double(height) - anchor) / unit)
        scene.project(ws, rig: rig, pose: pose, unit: unit, anchor: anchor,
                      width: width, height: height, options: options)

        let ink = scene.ink
        let palette = CatPalette.palette(for: options.coat)
        drawFX(in: ink, rig: rig, pose: pose, layer: .back, viewBounds: view)
        if options.stickerOutlineScale > 0.01 {
            ink.mask(.outline, bounds: scene.bounds, color: palette.sticker)
        }
        ink.mask(.fur, bounds: scene.bounds, color: palette.fur)
        ink.clipToFur = true
        ink.saveGState()
        if let stripe = palette.stripe {
            drawStripes(in: ink, ws: ws, rig: rig, pose: pose, stripeColor: stripe, hi: false)
        } else if options.coat == .tuxedo {
            drawTuxedoMarkings(in: ink, rig: rig)
        }
        ink.restoreGState()
        ink.clipToFur = false
        drawFace(in: ink, ws: ws, rig: rig, pose: pose, palette: palette, effScale: unit, hi: false)
        ink.mask(.rim, bounds: scene.bounds, color: palette.rim)
        drawFX(in: ink, rig: rig, pose: pose, layer: .front, viewBounds: view)
        if options.showBones { drawBones(in: ink, rig: rig, scale: rigScale) }
    }
}
