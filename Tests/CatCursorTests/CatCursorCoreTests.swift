import XCTest
import Combine
import CoreGraphics
@testable import CatCursorCore

final class CatCursorCoreTests: XCTestCase {

    func testAllClipsEvaluateCleanlyAcrossFullPhase() {
        XCTAssertEqual(CatClip.allCases.count, 20)
        for clip in CatClip.allCases {
            for frame in 0..<clip.frameCount {
                let t = Double(frame) / Double(max(1, clip.frameCount - 1))
                let pose = CatAnimations.evaluate(clip: clip, progress: t)
                let solved = CatRigSolver.solve(pose)
                XCTAssertEqual(solved.tail.count, CatRigSpec.tailN + 1, "Tail should have 13 joints for \(clip)")
                XCTAssertFalse(solved.head.x.isNaN || solved.head.y.isNaN || solved.head.z.isNaN)
                XCTAssertFalse(solved.pelvis.y.isNaN)
                XCTAssertFalse(pose.root.yaw.isNaN)
            }
        }
    }

    func testProjectionProducesFiniteCoordinatesAcross360Degrees() {
        let pose = CatAnimations.evaluate(clip: .walk, progress: 0.25)
        let solved = CatRigSolver.solve(pose)
        for deg in stride(from: -180, through: 180, by: 45) {
            let yaw = Double(deg) * .pi / 180.0
            let proj = CatProjection(center: CGPoint(x: 100, y: 100), pixelsPerUnit: 50, yaw: yaw)
            let pHead = proj.project(solved.head)
            XCTAssertFalse(pHead.point.x.isNaN)
            XCTAssertFalse(pHead.point.y.isNaN)
            XCTAssertGreaterThan(pHead.scale, 0.2)
        }
    }

    func testShortestAngleDeltaWrapsCorrectly() {
        let delta = CatStateMachine.shortestAngleDelta(from: .pi - 0.1, to: -.pi + 0.1)
        XCTAssertEqual(delta, 0.2, accuracy: 1e-6)
        let deltaBack = CatStateMachine.shortestAngleDelta(from: -.pi + 0.1, to: .pi - 0.1)
        XCTAssertEqual(deltaBack, -0.2, accuracy: 1e-6)
    }

    func testWalkAndRunTransitionsWithHysteresis() {
        let sm = CatStateMachine(initialPosition: CGPoint(x: 100, y: 100))
        // Slow slide (~150 pt/s) -> stays Walk
        var lastClip = CatClip.idle
        for i in 1...18 {
            sm.updatePointerTarget(CGPoint(x: 100 + CGFloat(i) * 2.5, y: 100))
            lastClip = sm.tick(dt: 1.0 / 60.0).clip
        }
        XCTAssertEqual(lastClip, .walk)

        // Fast swipe (~720 pt/s) -> promptly switches to Run
        for i in 1...14 {
            sm.updatePointerTarget(CGPoint(x: 145 + CGFloat(i) * 12.0, y: 100))
            lastClip = sm.tick(dt: 1.0 / 60.0).clip
        }
        XCTAssertEqual(lastClip, .run)
    }

    func testLeftDragActivatesDragClipAndReleasesCleanly() {
        let sm = CatStateMachine(initialPosition: CGPoint(x: 200, y: 200))
        sm.handleLeftClick(at: CGPoint(x: 200, y: 200))
        XCTAssertEqual(sm.tick(dt: 1.0 / 60.0).clip, .leftPaw)

        // Move > 6pt while holding left button -> transitions into Drag
        sm.handleLeftDrag(to: CGPoint(x: 180, y: 200))
        let dragSnap = sm.tick(dt: 1.0 / 60.0)
        XCTAssertEqual(dragSnap.clip, .drag)
        XCTAssertTrue(sm.isDragging)

        // Release left button -> cleanly exits Drag
        sm.handleLeftUp()
        let afterUp = sm.tick(dt: 1.0 / 60.0)
        XCTAssertFalse(sm.isDragging)
        XCTAssertNotEqual(afterUp.clip, .drag)
    }

    func testPawHotspotAlignsExactlyWithPointerAcrossAllDirections() {
        let pointer = CGPoint(x: 500, y: 400)
        let ppu = 34.0
        for deg in stride(from: -180, through: 135, by: 45) {
            let yaw = Double(deg) * .pi / 180.0
            for clip in [CatClip.leftPaw, .rightPaw, .bothPaws, .drag] {
                let bodyCenter = CatStateMachine.computeAlignedBodyCenter(
                    pointer: pointer,
                    clip: clip,
                    yaw: yaw,
                    followMode: .onPointer,
                    pixelsPerUnit: ppu
                )
                let projectedPawOffset = CatProjection.screenOffsetFromCenter(
                    localPoint: CatProjection.pawContactAnchor(for: clip),
                    yaw: yaw,
                    pixelsPerUnit: ppu
                )
                let landedPoint = CGPoint(
                    x: bodyCenter.x + projectedPawOffset.x,
                    y: bodyCenter.y + projectedPawOffset.y
                )
                XCTAssertEqual(landedPoint.x, pointer.x, accuracy: 0.01)
                XCTAssertEqual(landedPoint.y, pointer.y, accuracy: 0.01)
            }
        }
    }

    func testClicksEmitSwatsAndSoundCues() {
        let sm = CatStateMachine()
        sm.handleLeftClick()
        let left = sm.tick(dt: 1.0 / 60.0)
        XCTAssertEqual(left.clip, .leftPaw)
        XCTAssertTrue(left.soundCues.contains(where: { if case .pawTap = $0 { return true }; return false }))

        sm.handleLeftUp()
        sm.handleRightClick()
        XCTAssertEqual(sm.tick(dt: 1.0 / 60.0).clip, .laoWu)

        sm.handleMiddleClick()
        XCTAssertEqual(sm.tick(dt: 1.0 / 60.0).clip, .bothPaws)
    }

    func testLaoWuDoubleClickCancelsDashAndEndsWithoutReplayingTap() {
        let point = CGPoint(x: 850, y: 500)
        let sm = CatStateMachine(initialPosition: .zero)
        let dt = 1.0 / 60.0
        sm.handleLeftClick(at: point)
        sm.handleLeftUp()
        XCTAssertEqual(sm.tick(dt: dt).clip, .run)
        sm.handleLeftClick(at: point, clickCount: 2)
        sm.handleLeftUp()
        for frame in 0..<180 {
            let snapshot = sm.tick(dt: dt)
            if frame < 171 {
                XCTAssertEqual(snapshot.clip, .laoWu)
            } else if frame >= 175 {
                XCTAssertNotEqual(snapshot.clip, .laoWu)
            }
            XCTAssertFalse(snapshot.soundCues.contains { if case .pawTap = $0 { return true }; return false })
        }
        sm.handleRightClick(at: point)
        XCTAssertEqual(sm.tick(dt: dt).clip, .laoWu)
    }

    func testLaoWuDoesNotRestartOnRepeatOrBlockDragging() {
        let sm = CatStateMachine()
        sm.handleLeftClick()
        sm.handleLeftUp()
        sm.handleLeftClick(clickCount: 2)
        let first = sm.tick(dt: 0.04)
        XCTAssertEqual(first.clip, .laoWu)
        XCTAssertTrue(first.soundCues.isEmpty)
        sm.handleRightClick()
        XCTAssertGreaterThan(sm.tick(dt: 0.04).progress, first.progress)
        sm.handleLeftDrag(to: CGPoint(x: 120, y: 0))
        XCTAssertEqual(sm.tick(dt: 0.04).clip, .drag)
        sm.handleRightClick()
        XCTAssertTrue(sm.isDragging)
        sm.handleLeftUp()
        XCTAssertNotEqual(sm.tick(dt: 0.04).clip, .drag)
    }

    func testLaoWuTogglePreservesOriginalPawsWhenOff() {
        let sm = CatStateMachine()
        sm.config.reactToLaoWu = false
        sm.handleLeftClick(clickCount: 2)
        XCTAssertEqual(sm.tick(dt: 0.02).clip, .leftPaw)
        sm.handleLeftUp()
        sm.handleRightClick()
        XCTAssertEqual(sm.tick(dt: 0.02).clip, .rightPaw)
    }

    private func warningPose(_ seconds: Double, yaw: Double = -.pi / 4) -> CatPose {
        CatAnimations.evaluate(clip: .laoWu, progress: seconds / CatClip.laoWu.duration, yaw: yaw)
    }

    func testLaoWuKeepsGuardThroughOneSustainedCall() {
        XCTAssertFalse(CatClip.laoWu.loops)
        let idle = CatAnimations.evaluate(clip: .idle, progress: 0)
        let restRig = CatRigSolver.solve(idle)
        for t in [0.5, 1.61, 2.0] {
            let pose = warningPose(t)
            let rig = CatRigSolver.solve(pose)
            XCTAssertEqual(pose.bristle, 1, accuracy: 0.001)
            XCTAssertGreaterThan(rig.spine.y, restRig.spine.y + 6)
            XCTAssertLessThan(rig.head.y, restRig.head.y - 12)
            XCTAssertGreaterThan(pose.earL.splay, 1)
            XCTAssertGreaterThan(pose.earR.splay, 1)
            XCTAssertGreaterThan(pose.fx.laoWu, 0.9)
            XCTAssertGreaterThan(pose.mouth.open, 0.35)
            if t != 1.61 {
                XCTAssertEqual(pose.legFL.y, 0)
                XCTAssertLessThan(rig.tail.last!.y, rig.pelvis.y)
            }
        }
        XCTAssertEqual(warningPose(0), idle)
        XCTAssertEqual(warningPose(2.9), idle)
    }

    func testLaoWuJawAndBubbleFollowRecordedOnsetAndFade() {
        for t in [0.0, 0.16, 2.27, 2.5, 2.9] {
            let pose = warningPose(t)
            XCTAssertEqual(pose.mouth.open, 0, accuracy: 0.001)
            XCTAssertEqual(pose.fx.laoWu, 0, accuracy: 0.001)
        }
        for frame in 20...118 {
            let pose = warningPose(Double(frame) / 60)
            XCTAssertEqual(pose.fx.laoWu, 1, accuracy: 0.001)
            XCTAssertGreaterThan(pose.mouth.open, 0.4)
        }
        XCTAssertGreaterThan(warningPose(0.38).mouth.open, warningPose(1.1).mouth.open)
        XCTAssertGreaterThan(warningPose(1.1).mouth.open, warningPose(1.96).mouth.open)
        XCTAssertEqual(warningPose(2.12).fx.laoWu, 0.5, accuracy: 0.001)
    }

    func testLaoWuLoadsBeforeOneFastStrikeThenRecoils() {
        let ready = warningPose(0.8)
        let loaded = warningPose(1.39)
        let reach = warningPose(1.59)
        let recoil = warningPose(1.805)
        XCTAssertLessThan(loaded.eyes.open, ready.eyes.open)
        XCTAssertLessThan(reach.eyes.open, loaded.eyes.open)
        XCTAssertGreaterThan(recoil.eyes.open, reach.eyes.open)
        XCTAssertLessThan(loaded.pelvis.y, ready.pelvis.y)
        XCTAssertLessThan(loaded.chest.z, ready.chest.z)
        XCTAssertGreaterThan(reach.chest.z, ready.chest.z)
        XCTAssertLessThan(recoil.chest.z, ready.chest.z)
        let planted = CatRigSolver.solve(ready)
        var airborneFrames = 0
        for i in 22...145 {
            let pose = warningPose(Double(i) / 60)
            let rig = CatRigSolver.solve(pose)
            for (leg, base) in [(rig.legFR, planted.legFR), (rig.legBR, planted.legBR), (rig.legBL, planted.legBL)] {
                XCTAssertLessThan((leg.paw - base.paw).length, 0.001)
            }
            XCTAssertEqual(pose.head.yaw + pose.root.yaw, 36 * CatPose.deg, accuracy: 0.001)
            if pose.legFL.y > 0.1 { airborneFrames += 1 }
        }
        XCTAssertGreaterThan(airborneFrames, 5)
        XCTAssertLessThan(airborneFrames, 28)
        XCTAssertGreaterThan(CatRigSolver.solve(reach).legFL.foot.z, planted.legFL.foot.z + 17)
        XCTAssertEqual(warningPose(1.59, yaw: .pi / 4), reach.mirroredX())
    }

    func testBristledTailKeepsGroundClearanceAndSettlesWithPose() {
        let alert = warningPose(0.72)
        let idle = warningPose(0)
        let halfway = CatPose.lerp(alert, idle, t: 0.5)
        XCTAssertEqual(halfway.bristle, 0.5)
        XCTAssertGreaterThan(SolvedCatRig.tailRadius(8, bristle: alert.bristle), SolvedCatRig.tailRadius(8) * 2)
        for i in 0...174 {
            let p = warningPose(Double(i) / 60)
            let rig = CatRigSolver.solve(p)
            for (j, section) in rig.tail.enumerated() {
                let r = SolvedCatRig.tailRadius(Double(j), bristle: p.bristle)
                XCTAssertGreaterThanOrEqual(section.y + 0.001, r)
            }
        }
    }

    func testLaoWuDoesNotInterruptAnAirborneCornerCat() {
        let corner = CGPoint(x: 1370, y: 130)
        let sm = CatStateMachine(initialPosition: corner, followMode: .cornerRest, cornerAnchor: corner)
        sm.triggerManualClip(.jump)
        let dt = 1.0 / 60.0
        for _ in 0..<20 { _ = sm.tick(dt: dt) }
        XCTAssertEqual(sm.currentClip, .jump)
        sm.handleRightClick(at: sm.position)
        XCTAssertEqual(sm.tick(dt: dt).clip, .jump)
        sm.handleLeftClick(at: sm.position, clickCount: 2)
        XCTAssertEqual(sm.tick(dt: dt).clip, .jump)
    }

    func testCornerLaoWuOnlyReactsNearCatAndStaysPut() {
        let corner = CGPoint(x: 1370, y: 130)
        let sm = CatStateMachine(initialPosition: corner, followMode: .cornerRest, cornerAnchor: corner)
        sm.handleRightClick(at: .zero)
        XCTAssertNotEqual(sm.tick(dt: 0.02).clip, .laoWu)
        sm.handleLeftClick(at: .zero, clickCount: 2)
        XCTAssertNotEqual(sm.tick(dt: 0.02).clip, .laoWu)
        sm.handleRightClick(at: corner)
        for _ in 0..<120 {
            let frame = sm.tick(dt: 0.02)
            XCTAssertEqual(frame.clip, .laoWu)
            XCTAssertEqual(frame.position.x, corner.x, accuracy: 2)
            XCTAssertEqual(frame.position.y, corner.y, accuracy: 2)
            XCTAssertFalse(frame.didActivateFollowFromCorner)
        }
    }

    func testVolumeChangeTriggersMeowWithPitchScaling() {
        let sm = CatStateMachine()
        sm.handleVolumeChange(volume: 0.9, muted: false)
        let snap = sm.tick(dt: 1.0 / 60.0)
        XCTAssertEqual(snap.clip, .meow)
        guard case .meow(let pitch) = snap.soundCues.first else {
            return XCTFail("Expected meow sound cue")
        }
        XCTAssertGreaterThan(pitch, 1.15)
    }

    func testBidirectionalScrollDrives3DRollAndSettlesUpright() {
        // Mouse wheel stepped notch (non-precise)
        let sm = CatStateMachine()
        sm.handleScroll(deltaX: 0, deltaY: 4.0, isPrecise: false, isMomentum: false)
        let upSnap = sm.tick(dt: 1.0 / 60.0)
        XCTAssertEqual(upSnap.clip, .roll)
        XCTAssertGreaterThan(sm.rollAngularVelocity, 0)
        XCTAssertTrue(upSnap.soundCues.contains(.rollWhoosh))

        // Trackpad precise scrolling couples angle linearly to pixel deltas
        let smTrackpad = CatStateMachine()
        let beforeAnchor = CatProjection.pawContactAnchor(for: .idle)
        let rollAnchor = CatProjection.pawContactAnchor(for: .roll)
        XCTAssertEqual(beforeAnchor, rollAnchor, "Entering Roll must keep anchor stable with zero jump")

        smTrackpad.handleScroll(deltaX: 0, deltaY: 20.0, isPrecise: true, isMomentum: false)
        let angleAfterUp = smTrackpad.rollAngle
        XCTAssertGreaterThan(angleAfterUp, 0.8)

        smTrackpad.handleScroll(deltaX: 0, deltaY: -40.0, isPrecise: true, isMomentum: false)
        XCTAssertLessThan(smTrackpad.rollAngle, 0.0)

        // After scrolling stops, settles upright and uncurls cleanly back out of roll
        for _ in 0..<180 {
            _ = sm.tick(dt: 1.0 / 60.0)
        }
        XCTAssertNotEqual(sm.currentClip, .roll)
    }

    func testForwardGaitLegsNeverMoonwalkAcrossWalkRunAndDrag() {
        // Mathematical kinematics invariant (+Z is forward):
        // - During swing phase (lifted in air), dz/dt MUST be > 0 (swinging forward!)
        // - During stance phase (planted on ground), dz/dt MUST be < 0 (pushing backward!)
        let eps = 0.01

        // 1. Walk (`clips.js`: duty = 0.62; phases BL=0, FL=0.25, BR=0.5, FR=0.75)
        let walkPaws: [(String, Double, (CatPose) -> CatPose.LegTarget)] = [
            ("BL", 0.00, { $0.legBL }),
            ("FL", 0.25, { $0.legFL }),
            ("BR", 0.50, { $0.legBR }),
            ("FR", 0.75, { $0.legFR })
        ]
        for (name, offset, getter) in walkPaws {
            let swingT = (offset + 0.81).truncatingRemainder(dividingBy: 1.0)
            let pA = getter(CatAnimations.evaluate(clip: .walk, progress: swingT - eps))
            let pB = getter(CatAnimations.evaluate(clip: .walk, progress: swingT + eps))
            XCTAssertGreaterThan(pB.z, pA.z, "Walk \(name) must swing FORWARD (+Z) while lifted")
            XCTAssertGreaterThan(pA.y, 4.0, "Walk \(name) must be lifted during swing phase")

            let stanceT = (offset + 0.31).truncatingRemainder(dividingBy: 1.0)
            let sA = getter(CatAnimations.evaluate(clip: .walk, progress: stanceT - eps))
            let sB = getter(CatAnimations.evaluate(clip: .walk, progress: stanceT + eps))
            XCTAssertLessThan(sB.z, sA.z, "Walk \(name) must push BACKWARD (-Z) while planted on ground")
            XCTAssertEqual(sA.y, 0.0, accuracy: 0.01, "Walk \(name) must stay planted during stance")
        }

        // 2. Run (`clips.js`: duty = 0.27; FL offset = 0.51)
        let runFLSwingT = (0.51 + 0.635).truncatingRemainder(dividingBy: 1.0)
        let runFLSwingA = CatAnimations.evaluate(clip: .run, progress: runFLSwingT - eps).legFL
        let runFLSwingB = CatAnimations.evaluate(clip: .run, progress: runFLSwingT + eps).legFL
        XCTAssertGreaterThan(runFLSwingB.z, runFLSwingA.z, "Run FL must swing FORWARD while lifted")

        let runFLStanceT = (0.51 + 0.135).truncatingRemainder(dividingBy: 1.0)
        let runFLStanceA = CatAnimations.evaluate(clip: .run, progress: runFLStanceT - eps).legFL
        let runFLStanceB = CatAnimations.evaluate(clip: .run, progress: runFLStanceT + eps).legFL
        XCTAssertLessThan(runFLStanceB.z, runFLStanceA.z, "Run FL must pull BACKWARD during stance")

        // 3. Drag: hind leg BL (offset = 0.0) propels backward when planted
        let dragBLSwingA = CatAnimations.evaluate(clip: .drag, progress: 0.81 - eps).legBL
        let dragBLSwingB = CatAnimations.evaluate(clip: .drag, progress: 0.81 + eps).legBL
        XCTAssertGreaterThan(dragBLSwingB.z, dragBLSwingA.z, "Drag BL must swing FORWARD while lifted")

        let dragBLStanceA = CatAnimations.evaluate(clip: .drag, progress: 0.31 - eps).legBL
        let dragBLStanceB = CatAnimations.evaluate(clip: .drag, progress: 0.31 + eps).legBL
        XCTAssertLessThan(dragBLStanceB.z, dragBLStanceA.z, "Drag BL must push BACKWARD while planted")
    }

    func testGentleShakeTriggersPurrAndHardShakeTriggersSpinAndFall() {
        // Gentle shake
        let gentle = CatStateMachine(initialPosition: CGPoint(x: 300, y: 300))
        var triggeredPurr = false
        for step in 0..<24 {
            let offset: CGFloat = (step / 4) % 2 == 0 ? 32 : -32
            gentle.updatePointerTarget(CGPoint(x: 300 + offset, y: 300))
            let snap = gentle.tick(dt: 1.0 / 60.0)
            if snap.clip == .purrAndTurn {
                triggeredPurr = true
                break
            }
        }
        XCTAssertTrue(triggeredPurr, "Gentle back-and-forth shake should trigger Purr and turn")

        // Hard shake
        let hard = CatStateMachine(initialPosition: CGPoint(x: 300, y: 300))
        var triggeredSpin = false
        for step in 0..<24 {
            let offset: CGFloat = (step / 2) % 2 == 0 ? 140 : -140
            hard.updatePointerTarget(CGPoint(x: 300 + offset, y: 300))
            let snap = hard.tick(dt: 1.0 / 60.0)
            if snap.clip == .spinAndFall {
                triggeredSpin = true
                break
            }
        }
        XCTAssertTrue(triggeredSpin, "Vigorous rapid shake should trigger Spin and fall")
    }

    func testIdleProgressionThroughSitDrowsyLieDownSleepDeadzoneAndGentleWakeStretch() {
        let sm = CatStateMachine(initialPosition: CGPoint(x: 200, y: 200))
        var seen: Set<CatClip> = []
        var sawDrowsySit = false

        // Include the entire paw-tucking phase at the canonical perch.
        for _ in 0..<(8 * 30) {
            let snap = sm.tick(dt: 1.0 / 30.0)
            seen.insert(snap.clip)
            if snap.clip == .sit && snap.pose.expression == .sleepy {
                sawDrowsySit = true
            }
        }
        XCTAssertTrue(seen.contains(.sit))
        XCTAssertTrue(sawDrowsySit, "Should enter flat-lidded drowsy sit right before lying down")
        XCTAssertTrue(seen.contains(.lieDown))
        XCTAssertTrue(seen.contains(.loaf))
        XCTAssertTrue(seen.contains(.sleep))
        XCTAssertEqual(sm.currentClip, .sleep)

        // Tiny 5pt desk bump must NOT wake a sleeping cat!
        sm.updatePointerTarget(CGPoint(x: 205, y: 200))
        for _ in 0..<15 {
            _ = sm.tick(dt: 1.0 / 60.0)
        }
        XCTAssertEqual(sm.currentClip, .sleep, "Sleeping cat should ignore tiny <=8pt pointer micro-jitter")

        // Gentle 16pt nudge-and-stop should wake in place into the full open-eyes + deep stretch wakeUp!
        sm.updatePointerTarget(CGPoint(x: 216, y: 200))
        let wakeSnap = sm.tick(dt: 1.0 / 60.0)
        XCTAssertEqual(wakeSnap.clip, .wakeUp)
        XCTAssertTrue(wakeSnap.soundCues.contains(.wakeStretch))

        // Mid-stretch should keep eyes closed blissfully while staying in wakeUp
        for _ in 0..<50 {
            _ = sm.tick(dt: 1.0 / 60.0)
        }
        XCTAssertEqual(sm.currentClip, .wakeUp)

        // Pulling cursor far away mid-stretch must immediately cancel lazy stretch into chase!
        sm.updatePointerTarget(CGPoint(x: 340, y: 200))
        let chaseSnap = sm.tick(dt: 1.0 / 60.0)
        XCTAssertTrue(chaseSnap.clip == .walk || chaseSnap.clip == .run)
    }

    func testSitToLieDownToLoafToSleepNeverStandsUpOrTwitches() {
        let sm = CatStateMachine(initialPosition: CGPoint(x: 200, y: 200), pixelsPerUnit: 46.0)
        let dt = 1.0 / 60.0

        var prevPose: CatPose?
        var prevClip: CatClip?
        var enteredSettledSit = false
        var sawLieDown = false
        var sawLoaf = false
        var firstLieDownProgress: Double?
        var sawSleep = false

        var maxPelvisY = -Double.greatestFiniteMagnitude
        var minBackLegZ = Double.greatestFiniteMagnitude
        var maxTailLift = -Double.greatestFiniteMagnitude
        var maxPelvisStep = 0.0
        var maxChestStep = 0.0
        var maxHeadPitchStep = 0.0
        var prevLieDownEyeOpen: Double?
        var maxLieDownEyeOpen = 0.0

        for _ in 0..<(8 * 60 + 30) {
            let snap = sm.tick(dt: dt)
            let p = snap.pose

            if snap.clip == .sit && sm.idleDuration >= 2.0 {
                enteredSettledSit = true
            }

            if enteredSettledSit {
                if snap.clip == .lieDown {
                    if !sawLieDown {
                        sawLieDown = true
                        firstLieDownProgress = snap.progress
                    }
                    maxLieDownEyeOpen = max(maxLieDownEyeOpen, p.eyes.open)
                    if let prevEye = prevLieDownEyeOpen {
                        XCTAssertLessThanOrEqual(
                            p.eyes.open,
                            prevEye + 1e-4,
                            "Eyelids must close monotonically during drowsy sit -> lieDown (prev=\(prevEye), cur=\(p.eyes.open))"
                        )
                    }
                    prevLieDownEyeOpen = p.eyes.open
                }
                if snap.clip == .loaf {
                    XCTAssertTrue(sawLieDown)
                    XCTAssertEqual(p.fx.zzz, 0)
                    sawLoaf = true
                }
                if snap.clip == .sleep {
                    XCTAssertTrue(sawLoaf)
                    sawSleep = true
                }

                maxPelvisY = max(maxPelvisY, p.pelvis.y)
                minBackLegZ = min(minBackLegZ, min(p.legBL.z, p.legBR.z))
                maxTailLift = max(maxTailLift, p.tail.lift)

                if let prev = prevPose, prevClip != nil {
                    let pelvisDelta = hypot(p.pelvis.y - prev.pelvis.y, p.pelvis.z - prev.pelvis.z)
                    let chestDelta = hypot(p.chest.y - prev.chest.y, p.chest.z - prev.chest.z)
                    let headPitchDelta = abs(p.head.pitch - prev.head.pitch)
                    maxPelvisStep = max(maxPelvisStep, pelvisDelta)
                    maxChestStep = max(maxChestStep, chestDelta)
                    maxHeadPitchStep = max(maxHeadPitchStep, headPitchDelta)
                }
            }

            prevPose = p
            prevClip = snap.clip
        }

        XCTAssertTrue(sawLieDown, "Stationary sitting cat should transition through lieDown")
        XCTAssertTrue(sawLoaf)
        XCTAssertTrue(sawSleep, "Stationary sitting cat should finish loaf and enter sleep")
        XCTAssertEqual(
            firstLieDownProgress ?? -1.0,
            CatAnimations.lieDownSeatedProgress,
            accuracy: 0.02,
            "Entering lieDown from sit should start from seated handoff phase rather than standing 0.0"
        )
        // Standing idleZero has pelvis.y=28, legBL/BR.z=-17, tail.lift=50° (~0.87 rad)
        XCTAssertLessThan(maxPelvisY, 16.0, "Cat must not stand back up during sit -> lieDown -> sleep (maxPelvisY=\(maxPelvisY))")
        XCTAssertGreaterThan(minBackLegZ, -12.0, "Hind legs must not snap back to standing stance (minBackLegZ=\(minBackLegZ))")
        XCTAssertLessThan(maxTailLift, 0.09, "Tail must not whip upward toward standing lift (maxTailLift=\(maxTailLift))")
        XCTAssertLessThanOrEqual(maxLieDownEyeOpen, 0.43, "Drowsy eyes must not pop back wide open when starting lieDown")
        XCTAssertLessThan(maxPelvisStep, 1.5, "Pelvis trajectory must stay smooth without abrupt twitch (maxPelvisStep=\(maxPelvisStep))")
        XCTAssertLessThan(maxChestStep, 2.2, "Chest trajectory must stay smooth without abrupt twitch (maxChestStep=\(maxChestStep))")
        XCTAssertLessThan(maxHeadPitchStep, 1.5 * CatPose.deg, "Drowsy head pitch must ramp smoothly without 1-frame snap")
    }

    func testLoafTucksOnePawAtATimeBeforeRestingChinAndSleeping() {
        func loaf(_ seconds: Double) -> CatPose {
            CatAnimations.evaluate(clip: .loaf, progress: seconds / CatClip.loaf.duration)
        }
        let down = CatAnimations.evaluate(clip: .lieDown, progress: 1)
        let start = loaf(0)
        XCTAssertEqual(start.head.y, down.head.y, accuracy: 0.01)
        XCTAssertEqual(start.legFL.z, down.legFL.z, accuracy: 0.01)
        let first = loaf(0.35)
        XCTAssertGreaterThan(first.legFR.curl, 0.9)
        XCTAssertGreaterThan(first.legFR.y, 0)
        XCTAssertEqual(first.legFL.curl, 0)
        XCTAssertEqual(first.legFL.z, start.legFL.z)
        XCTAssertGreaterThan(first.chest.x, 0)
        let second = loaf(0.58)
        XCTAssertLessThan(second.chest.x, 0)
        XCTAssertGreaterThan(second.legFL.y, 0)
        let hold = loaf(1.46)
        for leg in [hold.legFL, hold.legFR] {
            XCTAssertEqual(leg.curl, 1)
            XCTAssertLessThan(leg.z, hold.chest.z)
            XCTAssertLessThan(abs(leg.x), 5)
        }
        XCTAssertGreaterThan(hold.chest.y, loaf(1.05).chest.y)
        XCTAssertGreaterThan(hold.head.y, 32)
        XCTAssertGreaterThan(hold.eyes.open, 0.2)
        XCTAssertLessThan(hold.eyes.open, 0.5)
        XCTAssertEqual(loaf(2.2).eyes.open, 0)
        let end = loaf(CatClip.loaf.duration)
        let sleep = CatAnimations.evaluate(clip: .sleep, progress: 0)
        XCTAssertEqual(end.head.y, sleep.head.y, accuracy: 0.001)
        XCTAssertEqual(end.tail.curlSide, sleep.tail.curlSide, accuracy: 0.001)
        XCTAssertEqual(end.fx.zzz, 0)
        XCTAssertGreaterThan(sleep.fx.zzz, 0)
    }

    func testLoafCanBeInterruptedBeforeSleep() {
        let dt = 1.0 / 60.0
        func restingCat() -> CatStateMachine {
            let sm = CatStateMachine(initialPosition: .zero)
            for _ in 0..<(5 * 60) { _ = sm.tick(dt: dt) }
            XCTAssertEqual(sm.currentClip, .loaf)
            return sm
        }
        let moving = restingCat()
        moving.updatePointerTarget(CGPoint(x: 1, y: 1))
        XCTAssertEqual(moving.tick(dt: dt).clip, .loaf)
        moving.updatePointerTarget(CGPoint(x: 80, y: 40))
        let resumed = moving.tick(dt: dt)
        XCTAssertTrue([CatClip.walk, .run].contains(resumed.clip))
        XCTAssertTrue(resumed.soundCues.isEmpty)
        let clicked = restingCat()
        clicked.handleRightClick()
        XCTAssertEqual(clicked.tick(dt: dt).clip, .laoWu)
    }

    func testResumedTypingInterruptsLoafAtSafeAnchor() {
        let point = CGPoint(x: 680, y: 404)
        let sm = CatStateMachine(initialPosition: point, followMode: .onPointer)
        let zone = TypingAvoidanceZone(
            exclusionRect: CGRect(x: 500, y: 380, width: 420, height: 48),
            screenVisibleFrame: CGRect(x: 0, y: 70, width: 1440, height: 805),
            focusPoint: point
        )
        sm.handleTypingAvoidance(zone)
        let dt = 1.0 / 60.0
        for _ in 0..<(12 * 60) {
            if sm.tick(dt: dt).clip == .loaf { break }
        }
        XCTAssertEqual(sm.currentClip, .loaf)
        sm.handleTypingAvoidance(zone)
        let resumed = sm.tick(dt: dt)
        XCTAssertTrue(resumed.isAvoidingTypingInput)
        XCTAssertEqual(resumed.clip, .sit)
        XCTAssertEqual(resumed.pose.fx.zzz, 0)
    }

    func testManualLieDownPreservesFullSequenceFromStandingAndSkipsStandUpFromSitting() {
        let dt = 1.0 / 60.0

        // From standing (.idle): plays full clip starting near progress 0.0
        let fromStand = CatStateMachine(initialPosition: CGPoint(x: 200, y: 200))
        _ = fromStand.tick(dt: dt)
        XCTAssertEqual(fromStand.currentClip, .idle)
        fromStand.triggerManualClip(.lieDown)
        let standSnap = fromStand.tick(dt: dt)
        XCTAssertEqual(standSnap.clip, .lieDown)
        XCTAssertLessThan(standSnap.progress, 0.05)

        // From sitting (.sit): skips standing prefix and stays seated while lowering
        let fromSit = CatStateMachine(initialPosition: CGPoint(x: 200, y: 200))
        for _ in 0..<120 { // 2.0s -> settled in .sit
            _ = fromSit.tick(dt: dt)
        }
        XCTAssertEqual(fromSit.currentClip, .sit)
        fromSit.triggerManualClip(.lieDown)
        let firstSitLieSnap = fromSit.tick(dt: dt)
        XCTAssertEqual(firstSitLieSnap.clip, .lieDown)
        XCTAssertEqual(firstSitLieSnap.progress, CatAnimations.lieDownSeatedProgress, accuracy: 0.02)

        var maxPelvisY = firstSitLieSnap.pose.pelvis.y
        for _ in 0..<Int((CatClip.lieDown.duration + CatClip.loaf.duration) / dt) {
            let snap = fromSit.tick(dt: dt)
            maxPelvisY = max(maxPelvisY, snap.pose.pelvis.y)
        }
        XCTAssertLessThan(maxPelvisY, 16.0, "Manual lieDown from sit must not stand up first")
        XCTAssertEqual(fromSit.currentClip, .sleep)
    }

    func testAllFourApproachDirectionsSettleToIdenticalCanonicalPerch() {
        let stopPoint = CGPoint(x: 500, y: 400)
        let starts = [
            CGPoint(x: 320, y: 400), // from left
            CGPoint(x: 680, y: 400), // from right
            CGPoint(x: 500, y: 580), // from top
            CGPoint(x: 500, y: 220)  // from bottom
        ]

        var settledPositions: [CGPoint] = []
        var settledYaws: [Double] = []

        for start in starts {
            let sm = CatStateMachine(initialPosition: start)
            // Move steadily to stopPoint
            for i in 1...18 {
                let t = CGFloat(i) / 18.0
                let pt = CGPoint(x: start.x + (stopPoint.x - start.x) * t, y: start.y + (stopPoint.y - start.y) * t)
                sm.updatePointerTarget(pt)
                _ = sm.tick(dt: 1.0 / 60.0)
            }
            // Wait 2.0 seconds after stopping so dwell + outer-arc walk-around finishes
            for _ in 0..<120 {
                _ = sm.tick(dt: 1.0 / 60.0)
            }
            XCTAssertTrue(sm.isSettledAtCanonicalPerch, "Approach from \(start) should settle at canonical perch")
            settledPositions.append(sm.position)
            settledYaws.append(sm.yaw)
        }

        let expectedPerch = CatStateMachine(initialPosition: stopPoint).canonicalPerchCenter(for: stopPoint)
        for idx in 0..<starts.count {
            XCTAssertEqual(settledPositions[idx].x, expectedPerch.x, accuracy: 2.5)
            XCTAssertEqual(settledPositions[idx].y, expectedPerch.y, accuracy: 2.5)
            XCTAssertEqual(
                CatStateMachine.shortestAngleDelta(from: settledYaws[idx], to: CatStateMachine.canonicalRestYaw),
                0.0,
                accuracy: 0.12
            )
        }
    }

    func testMotionToStillWalksStepByStepAroundDotWithoutTeleporting() {
        let stopPoint = CGPoint(x: 500, y: 400)
        let startPoint = CGPoint(x: 320, y: 400) // Moving left -> right, so cat stops to the LEFT of the dot!
        let sm = CatStateMachine(initialPosition: startPoint, pixelsPerUnit: 46.0)
        let dt = 1.0 / 60.0

        // Move steadily to stopPoint
        for i in 1...18 {
            let t = CGFloat(i) / 18.0
            sm.updatePointer(
                CGPoint(x: startPoint.x + (stopPoint.x - startPoint.x) * t, y: stopPoint.y),
                followMode: .onPointer,
                pixelsPerUnit: 46.0
            )
            _ = sm.tick(dt: dt)
        }

        // Wait for elastic chase to finish arriving near the dot
        for _ in 0..<20 {
            _ = sm.tick(dt: dt)
        }

        // Now observe 2.6 seconds of motion-to-still transition (dwell -> step-by-step orbit -> settle -> sit)
        var prevPos = sm.position
        var maxFrameJump = 0.0
        var pawLiftFrames = 0
        var sawOrbitWalk = false
        var sawSitAfterSettle = false
        var stepTransitions = 0
        var prevAnyPawLifted = false

        for _ in 0..<156 {
            let snap = sm.tick(dt: dt)
            let frameJump = hypot(Double(snap.position.x - prevPos.x), Double(snap.position.y - prevPos.y))
            maxFrameJump = max(maxFrameJump, frameJump)
            prevPos = snap.position

            let anyPawLifted = snap.pose.legFL.y > 1.5 || snap.pose.legFR.y > 1.5
                || snap.pose.legBL.y > 1.5 || snap.pose.legBR.y > 1.5
            if snap.clip == .walk && !sm.isSettledAtCanonicalPerch {
                sawOrbitWalk = true
                if anyPawLifted { pawLiftFrames += 1 }
                if anyPawLifted && !prevAnyPawLifted { stepTransitions += 1 }
            }
            prevAnyPawLifted = anyPawLifted

            if sm.isSettledAtCanonicalPerch && snap.clip == .sit {
                sawSitAfterSettle = true
            }
        }

        XCTAssertTrue(sawOrbitWalk, "Cat should enter step-by-step walk-around when stopped off-perch")
        XCTAssertLessThan(maxFrameJump, 4.0, "Cat must glide step-by-step around the dot with zero teleporting (maxFrameJump=\(maxFrameJump))")
        XCTAssertGreaterThanOrEqual(pawLiftFrames, 15, "Paws must visibly lift and step during walk-around")
        XCTAssertGreaterThanOrEqual(stepTransitions, 2, "Multiple distinct paw steps should occur during orbit")
        XCTAssertTrue(sm.isSettledAtCanonicalPerch, "Cat should settle at canonical upper-right perch")
        XCTAssertTrue(sawSitAfterSettle, "Cat should smoothly sit down after arriving at upper-right perch")
    }

    func testLeftRightTeasingLocksPlantedHeadTrackingAndPouncesOnStop() {
        let sm = CatStateMachine(initialPosition: CGPoint(x: 400, y: 300))
        var enteredTracking = false
        var plantedPos: CGPoint?
        var minHeadYaw = Double.greatestFiniteMagnitude
        var maxHeadYaw = -Double.greatestFiniteMagnitude

        // Medium-fast left-right waving (±110pt at ~2.2 Hz -> ~960 pt/s, well inside teasing tier!)
        let dt = 1.0 / 60.0
        for i in 1...90 {
            let t = Double(i) * dt
            let x = 400.0 + sin(t * .pi * 2.0 * 2.2) * 110.0
            sm.updatePointerTarget(CGPoint(x: x, y: 300))
            let snap = sm.tick(dt: dt)
            if sm.isFascinatedTracking {
                if !enteredTracking {
                    enteredTracking = true
                    plantedPos = sm.position
                } else if let anchor = plantedPos {
                    // Cat must stay planted in place rather than chasing back and forth!
                    let drift = hypot(Double(sm.position.x - anchor.x), Double(sm.position.y - anchor.y))
                    XCTAssertLessThan(drift, 6.0, "Planted fascinated cat must not chase cursor back-and-forth")
                }
                minHeadYaw = min(minHeadYaw, snap.pose.head.yaw)
                maxHeadYaw = max(maxHeadYaw, snap.pose.head.yaw)
            }
        }
        XCTAssertTrue(enteredTracking, "Rhythmic medium-fast left-right waving should trigger fascinated head-tracking")
        XCTAssertGreaterThan(maxHeadYaw - minHeadYaw, 0.7, "Head must visibly swivel left and right tracking cursor")

        // Now STOP the cursor on the far right (+110pt) -> cat must exit tracking and POUNCE rapidly!
        sm.updatePointerTarget(CGPoint(x: 510, y: 300))
        var triggeredPounce = false
        for _ in 0..<20 {
            let snap = sm.tick(dt: dt)
            if sm.isPouncing || snap.clip == .run {
                triggeredPounce = true
                break
            }
        }
        XCTAssertTrue(triggeredPounce, "Stopping after teasing should immediately launch a rapid Run pounce toward the cursor")
    }

    func testFarAwayClickDashesToDotBeforeSlapping() {
        let sm = CatStateMachine(initialPosition: CGPoint(x: 200, y: 200))
        // Jump pointer 220pt away and click immediately
        sm.handleLeftClick(at: CGPoint(x: 420, y: 200))
        let dashSnap = sm.tick(dt: 1.0 / 60.0)
        XCTAssertEqual(dashSnap.clip, .run, "Far-away click should dash toward dot first instead of slapping empty air")

        var slappedNearDot = false
        for _ in 0..<30 {
            let snap = sm.tick(dt: 1.0 / 60.0)
            if snap.clip == .leftPaw {
                let distToDot = hypot(Double(sm.position.x - 420.0), Double(sm.position.y - 200.0))
                XCTAssertLessThan(distToDot, 45.0, "Paw slap should fire once cat has reached the dot")
                slappedNearDot = true
                break
            }
        }
        XCTAssertTrue(slappedNearDot, "Far-away click should complete dash and fire leftPaw at the dot")
    }

    func testOffscreenCoreGraphicsRenderSucceedsForAllCoatsAndBones() {
        let size = 180
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return XCTFail("Failed to allocate bitmap context")
        }

        for coat in CatCoat.allCases {
            for clip in [CatClip.walk, .jump, .meow, .laoWu, .purrAndTurn, .spinAndFall, .loading, .loaf, .sleep, .roll] {
                let pose = CatAnimations.evaluate(clip: clip, progress: 0.45)
                ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))
                CatRenderer.draw(
                    in: ctx,
                    rect: CGRect(x: 0, y: 0, width: size, height: size),
                    pose: pose,
                    yaw: 0.45,
                    pixelsPerUnit: 52,
                    options: CatRenderer.RenderOptions(coat: coat, showBones: clip == .purrAndTurn)
                )
            }
        }
        XCTAssertNotNil(ctx.makeImage())
    }

    func testSoundPolicyMasterAndPerCategoryGating() {
        let allCues: [CatSoundCue] = [
            .pawTap(intensity: 0.8),
            .rollWhoosh,
            .meow(pitch: 1.0),
            .laoWu,
            .purr,
            .spinDizzy,
            .wakeStretch
        ]

        var policy = CatSoundPolicy()
        XCTAssertEqual(policy.enabledCategoryCount, CatSoundCategory.allCases.count)
        for category in CatSoundCategory.allCases {
            XCTAssertTrue(policy.allows(category))
        }
        for cue in allCues {
            XCTAssertTrue(policy.allows(cue))
        }

        // Turning off click + scroll blocks only click and scroll cues while keeping others enabled
        policy.clickEnabled = false
        policy.scrollEnabled = false
        XCTAssertEqual(policy.enabledCategoryCount, 3)
        XCTAssertFalse(policy.allows(.click))
        XCTAssertFalse(policy.allows(.pawTap(intensity: 0.72)))
        XCTAssertFalse(policy.allows(.scroll))
        XCTAssertFalse(policy.allows(.rollWhoosh))
        XCTAssertTrue(policy.allows(.meow))
        XCTAssertTrue(policy.allows(.meow(pitch: 1.05)))
        XCTAssertTrue(policy.allows(.laoWu))
        XCTAssertTrue(policy.allows(.shake))
        XCTAssertTrue(policy.allows(.purr))
        XCTAssertTrue(policy.allows(.spinDizzy))
        XCTAssertTrue(policy.allows(.sleep))
        XCTAssertTrue(policy.allows(.wakeStretch))

        // Turning off meow / shake / sleep gates only their corresponding cues
        policy.meowEnabled = false
        XCTAssertFalse(policy.allows(.meow(pitch: 0.85)))
        XCTAssertFalse(policy.allows(.laoWu))
        policy.shakeEnabled = false
        XCTAssertFalse(policy.allows(.purr))
        XCTAssertFalse(policy.allows(.spinDizzy))
        policy.sleepEnabled = false
        XCTAssertFalse(policy.allows(.wakeStretch))
        XCTAssertEqual(policy.enabledCategoryCount, 0)

        // Master mute overrides all enabled category switches
        var muted = CatSoundPolicy()
        muted.masterEnabled = false
        XCTAssertEqual(muted.enabledCategoryCount, 5)
        for category in CatSoundCategory.allCases {
            XCTAssertFalse(muted.allows(category))
        }
        for cue in allCues {
            XCTAssertFalse(muted.allows(cue))
        }
    }

    @MainActor
    func testAppSettingsSoundPolicyPersistenceAndSynchronousDidChange() {
        let suiteName = "catcursor.tests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            return XCTFail("Failed to create isolated UserDefaults suite")
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.soundPolicy, CatSoundPolicy())
        XCTAssertTrue(settings.reactToLaoWu)
        settings.reactToLaoWu = false

        var observedPolicies: [CatSoundPolicy] = []
        var observedVolumes: [Double] = []
        var cancellables: Set<AnyCancellable> = []
        settings.didChange
            .sink {
                observedPolicies.append(settings.soundPolicy)
                observedVolumes.append(settings.soundVolume)
            }
            .store(in: &cancellables)

        // Each mutation must notify synchronously AFTER writing the new value
        settings.clickSoundEnabled = false
        XCTAssertEqual(observedPolicies.last?.clickEnabled, false)

        settings.scrollSoundEnabled = false
        XCTAssertEqual(observedPolicies.last?.scrollEnabled, false)

        settings.soundVolume = 0.25
        XCTAssertEqual(observedVolumes.last ?? -1, 0.25, accuracy: 1e-6)

        settings.soundEnabled = false
        XCTAssertEqual(observedPolicies.last?.masterEnabled, false)

        // Reloading from the same UserDefaults preserves every sound toggle
        let reloaded = AppSettings(defaults: defaults)
        XCTAssertFalse(reloaded.soundEnabled)
        XCTAssertFalse(reloaded.reactToLaoWu)
        XCTAssertFalse(reloaded.clickSoundEnabled)
        XCTAssertFalse(reloaded.scrollSoundEnabled)
        XCTAssertTrue(reloaded.meowSoundEnabled)
        XCTAssertTrue(reloaded.shakeSoundEnabled)
        XCTAssertTrue(reloaded.sleepSoundEnabled)
        XCTAssertEqual(reloaded.soundVolume, 0.25, accuracy: 1e-6)
    }

    func testDisablingClickAndScrollSoundsPreservesAnimations() {
        let policy = CatSoundPolicy(
            masterEnabled: true,
            clickEnabled: false,
            scrollEnabled: false
        )
        let sm = CatStateMachine(initialPosition: CGPoint(x: 240, y: 240))

        // Click still animates paw slap, but click audio cue is blocked by policy
        sm.handleLeftClick(at: CGPoint(x: 240, y: 240))
        let clickSnap = sm.tick(dt: 1.0 / 60.0)
        XCTAssertEqual(clickSnap.clip, .leftPaw)
        XCTAssertFalse(clickSnap.soundCues.isEmpty)
        XCTAssertTrue(clickSnap.soundCues.allSatisfy { !policy.allows($0) })

        // Drag still animates drag clip, while click/drag sound category is blocked
        sm.handleLeftDrag(to: CGPoint(x: 210, y: 240))
        let dragSnap = sm.tick(dt: 1.0 / 60.0)
        XCTAssertEqual(dragSnap.clip, .drag)
        XCTAssertFalse(policy.allows(.click))
        sm.handleLeftUp()
        _ = sm.tick(dt: 1.0 / 60.0)

        // Scroll still animates 3D roll, while scroll sound category is blocked
        sm.handleScroll(deltaX: 0, deltaY: 5.0, isPrecise: false, isMomentum: false)
        let scrollSnap = sm.tick(dt: 1.0 / 60.0)
        XCTAssertEqual(scrollSnap.clip, .roll)
        XCTAssertFalse(policy.allows(.scroll))
        XCTAssertTrue(scrollSnap.soundCues.allSatisfy { !policy.allows($0) })

        // Volume meow remains both animated and audible
        sm.handleVolumeChange(volume: 0.8, muted: false)
        let meowSnap = sm.tick(dt: 1.0 / 60.0)
        XCTAssertEqual(meowSnap.clip, .meow)
        XCTAssertTrue(meowSnap.soundCues.contains(where: { policy.allows($0) }))
    }

    @MainActor
    func testLanguageDefaultsToChinesePersistsAndEmitsDidChange() {
        let suiteName = "catcursor.tests.lang.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            return XCTFail("Failed to create isolated UserDefaults suite")
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.language, .zhHans, "App should default to Simplified Chinese")

        var observedLanguages: [AppLanguage] = []
        var cancellables: Set<AnyCancellable> = []
        settings.didChange
            .sink {
                observedLanguages.append(settings.language)
            }
            .store(in: &cancellables)

        settings.toggleLanguage()
        XCTAssertEqual(settings.language, .en)
        XCTAssertEqual(observedLanguages, [.en])

        let reloadedEn = AppSettings(defaults: defaults)
        XCTAssertEqual(reloadedEn.language, .en)

        reloadedEn.toggleLanguage()
        XCTAssertEqual(reloadedEn.language, .zhHans)
        let reloadedZh = AppSettings(defaults: defaults)
        XCTAssertEqual(reloadedZh.language, .zhHans)
    }

    func testBilingualStringsAndEnumNamesCoverBothLanguages() {
        let zh = AppStrings(language: .zhHans)
        let en = AppStrings(language: .en)

        XCTAssertNotEqual(zh.appName, en.appName)
        XCTAssertNotEqual(zh.soundEffectsTitle, en.soundEffectsTitle)
        XCTAssertNotEqual(zh.reactionsTitle, en.reactionsTitle)
        XCTAssertNotEqual(zh.mechanismAndSprites, en.mechanismAndSprites)
        XCTAssertNotEqual(zh.soundStatusPartial(enabled: 3, total: 5), en.soundStatusPartial(enabled: 3, total: 5))
        XCTAssertNotEqual(zh.frameProgress(current: 1, total: 16), en.frameProgress(current: 1, total: 16))
        XCTAssertNotEqual(zh.frameCountBadge(16), en.frameCountBadge(16))

        for clip in CatClip.allCases {
            XCTAssertFalse(clip.localizedName(in: .zhHans).isEmpty)
            XCTAssertEqual(clip.localizedName(in: .en), clip.displayName)
            XCTAssertNotEqual(clip.localizedName(in: .zhHans), clip.localizedName(in: .en))
        }
        for coat in CatCoat.allCases {
            XCTAssertFalse(coat.localizedName(in: .zhHans).isEmpty)
            XCTAssertEqual(coat.localizedName(in: .en), coat.displayName)
            XCTAssertNotEqual(coat.localizedName(in: .zhHans), coat.localizedName(in: .en))
        }
        for mode in CursorFollowMode.allCases {
            XCTAssertFalse(mode.localizedName(in: .zhHans).isEmpty)
            XCTAssertEqual(mode.localizedName(in: .en), mode.displayName)
            XCTAssertNotEqual(mode.localizedName(in: .zhHans), mode.localizedName(in: .en))
        }
        for style in PointerDotStyle.allCases {
            XCTAssertFalse(style.localizedName(in: .zhHans).isEmpty)
            XCTAssertEqual(style.localizedName(in: .en), style.displayName)
            XCTAssertNotEqual(style.localizedName(in: .zhHans), style.localizedName(in: .en))
        }
        for category in CatSoundCategory.allCases {
            XCTAssertFalse(category.localizedName(in: .zhHans).isEmpty)
            XCTAssertEqual(category.localizedName(in: .en), category.displayName)
            XCTAssertNotEqual(category.localizedName(in: .zhHans), category.localizedName(in: .en))
        }
        XCTAssertNotEqual(zh.statusCornerRest, en.statusCornerRest)
    }

    func testCornerAnchorStaysInsideVisibleFrameAcrossScalesAndDockOffsets() {
        let bottomDockFrame = CGRect(x: 0, y: 70, width: 1440, height: 805)
        let smallPPU = 46.0 * 0.6
        let normalPPU = 46.0 * 1.0
        let largePPU = 46.0 * 1.6

        let smallAnchor = CatStateMachine.cornerAnchor(in: bottomDockFrame, pixelsPerUnit: smallPPU)
        let normalAnchor = CatStateMachine.cornerAnchor(in: bottomDockFrame, pixelsPerUnit: normalPPU)
        let largeAnchor = CatStateMachine.cornerAnchor(in: bottomDockFrame, pixelsPerUnit: largePPU)

        for anchor in [smallAnchor, normalAnchor, largeAnchor] {
            XCTAssertTrue(bottomDockFrame.contains(anchor), "Corner anchor \(anchor) must stay inside visibleFrame")
            XCTAssertGreaterThan(anchor.x, bottomDockFrame.midX, "Anchor must sit on the right half")
            XCTAssertLessThan(anchor.y, bottomDockFrame.midY, "Anchor must sit on the bottom half")
        }

        // Larger cat reserves larger margin from both right and bottom edges
        XCTAssertLessThan(largeAnchor.x, normalAnchor.x)
        XCTAssertLessThan(normalAnchor.x, smallAnchor.x)
        XCTAssertGreaterThan(largeAnchor.y, normalAnchor.y)
        XCTAssertGreaterThan(normalAnchor.y, smallAnchor.y)

        // Right-side Dock shifts visibleFrame.maxX inward and anchor tracks it cleanly
        let rightDockFrame = CGRect(x: 0, y: 0, width: 1360, height: 875)
        let rightDockAnchor = CatStateMachine.cornerAnchor(in: rightDockFrame, pixelsPerUnit: normalPPU)
        XCTAssertTrue(rightDockFrame.contains(rightDockAnchor))
        XCTAssertLessThan(rightDockAnchor.x, normalAnchor.x)

        // Degenerate tiny frame falls back safely inside bounds
        let tinyFrame = CGRect(x: 10, y: 20, width: 60, height: 50)
        let tinyAnchor = CatStateMachine.cornerAnchor(in: tinyFrame, pixelsPerUnit: largePPU)
        XCTAssertTrue(tinyFrame.contains(tinyAnchor))
    }

    func testCornerRestWalksToCornerSettlesAndIgnoresDistantCursorActivity() {
        let ppu = 46.0
        let visibleFrame = CGRect(x: 0, y: 70, width: 1440, height: 805)
        let corner = CatStateMachine.cornerAnchor(in: visibleFrame, pixelsPerUnit: ppu)
        let sm = CatStateMachine(
            initialPosition: CGPoint(x: 320, y: 560),
            followMode: .onPointer,
            pixelsPerUnit: ppu
        )
        let dt = 1.0 / 60.0

        // Switch into cornerRest while pointer stays in the upper-left area
        sm.updatePointer(CGPoint(x: 320, y: 560), followMode: .cornerRest, pixelsPerUnit: ppu, cornerAnchor: corner)
        var sawTravelLocomotion = false
        for _ in 0..<240 { // up to 4s
            let snap = sm.tick(dt: dt)
            if snap.clip == .walk || snap.clip == .run {
                sawTravelLocomotion = true
            }
            if sm.isSettledAtCanonicalPerch {
                break
            }
        }

        XCTAssertTrue(sawTravelLocomotion, "Switching to cornerRest from afar should walk/run smoothly to the corner")
        XCTAssertTrue(sm.isSettledAtCanonicalPerch, "Cat should settle in the bottom-right corner")
        XCTAssertEqual(sm.position.x, corner.x, accuracy: 2.0)
        XCTAssertEqual(sm.position.y, corner.y, accuracy: 2.0)
        XCTAssertEqual(
            CatStateMachine.shortestAngleDelta(from: sm.yaw, to: CatStateMachine.canonicalRestYaw),
            0.0,
            accuracy: 0.08
        )

        // Distant clicks, drags, scrolls, and normal/small movements elsewhere must NOT pull or disturb the cat
        sm.handleLeftClick(at: CGPoint(x: 200, y: 600))
        sm.handleLeftDrag(to: CGPoint(x: 420, y: 600))
        sm.handleLeftUp()
        sm.handleRightClick()
        sm.handleMiddleClick()
        sm.handleScroll(deltaX: 0, deltaY: 12.0, isPrecise: false, isMomentum: false)

        // Normal work pointer moves + small distant wiggle (span 90pt < 180pt wide-shake threshold)
        for step in 0..<48 {
            let offset: CGFloat = (step / 4) % 2 == 0 ? 45 : -45
            sm.updatePointer(
                CGPoint(x: 400 + offset, y: 500),
                followMode: .cornerRest,
                pixelsPerUnit: ppu,
                cornerAnchor: corner
            )
            let snap = sm.tick(dt: dt)
            XCTAssertFalse(sm.isDragging)
            XCTAssertFalse(sm.isFascinatedTracking)
            XCTAssertFalse(snap.didActivateFollowFromCorner)
            XCTAssertNotEqual(snap.clip, .drag)
            XCTAssertNotEqual(snap.clip, .roll)
            XCTAssertNotEqual(snap.clip, .leftPaw)
            XCTAssertNotEqual(snap.clip, .rightPaw)
            XCTAssertNotEqual(snap.clip, .bothPaws)
            XCTAssertNotEqual(snap.clip, .spinAndFall)
            XCTAssertTrue(snap.soundCues.isEmpty, "Distant normal cursor activity should not emit sound cues in cornerRest")
            XCTAssertEqual(snap.position.x, corner.x, accuracy: 2.0)
            XCTAssertEqual(snap.position.y, corner.y, accuracy: 2.0)
        }
    }

    func testCornerRestFastWideShakeReusesHeadTrackingThenActivatesFollow() {
        let ppu = 46.0
        let corner = CGPoint(x: 1370, y: 130)
        let dt = 1.0 / 60.0

        // 1. Start sleeping in the bottom-right corner; fast wide-range shake -> wakes into left-right head tracking -> stop -> pounces into follow!
        let sm = CatStateMachine(
            initialPosition: corner,
            followMode: .cornerRest,
            pixelsPerUnit: ppu,
            cornerAnchor: corner
        )
        sm.triggerManualClip(.sleep)
        _ = sm.tick(dt: dt)
        XCTAssertEqual(sm.currentClip, .sleep)

        var enteredTracking = false
        var minHeadYaw = Double.greatestFiniteMagnitude
        var maxHeadYaw = -Double.greatestFiniteMagnitude
        var trackingFrames = 0

        // Fast wide horizontal shake (~320pt peak-to-peak at 2.8Hz -> ~2800pt/s) for 0.85s
        for i in 1...51 {
            let t = Double(i) * dt
            let x = 520.0 + sin(t * .pi * 2.0 * 2.8) * 160.0
            sm.updatePointer(CGPoint(x: x, y: 500), followMode: .cornerRest, pixelsPerUnit: ppu, cornerAnchor: corner)
            let snap = sm.tick(dt: dt)
            XCTAssertFalse(snap.didActivateFollowFromCorner, "Should finish head tracking before activating follow")
            if sm.isFascinatedTracking {
                enteredTracking = true
                trackingFrames += 1
                // Must stay planted in bottom-right corner while swiveling head
                XCTAssertEqual(snap.position.x, corner.x, accuracy: 2.5)
                XCTAssertEqual(snap.position.y, corner.y, accuracy: 2.5)
                XCTAssertEqual(snap.clip, .idle)
                minHeadYaw = min(minHeadYaw, snap.pose.head.yaw)
                maxHeadYaw = max(maxHeadYaw, snap.pose.head.yaw)
            }
        }

        XCTAssertTrue(enteredTracking, "Fast wide shake in cornerRest should wake cat into reused fascinated head tracking")
        XCTAssertGreaterThanOrEqual(trackingFrames, 20, "Head tracking should stay active visibly while waving")
        XCTAssertLessThan(minHeadYaw, -0.35, "Head must swivel visibly to the left (minHeadYaw=\(minHeadYaw))")
        XCTAssertGreaterThan(maxHeadYaw, 0.35, "Head must swivel visibly to the right (maxHeadYaw=\(maxHeadYaw))")
        XCTAssertGreaterThan(maxHeadYaw - minHeadYaw, 0.9, "Left-right head swivel amplitude should be prominent")

        // Stop shaking at (680, 500) -> should emit didActivateFollowFromCorner and launch pounce!
        let stopPoint = CGPoint(x: 680, y: 500)
        var activatedFollow = false
        for _ in 0..<30 {
            sm.updatePointer(stopPoint, followMode: .cornerRest, pixelsPerUnit: ppu, cornerAnchor: corner)
            let snap = sm.tick(dt: dt)
            if snap.didActivateFollowFromCorner {
                activatedFollow = true
                XCTAssertEqual(snap.clip, .run)
                XCTAssertTrue(sm.isPouncing)
                break
            }
        }
        XCTAssertTrue(activatedFollow, "Stopping after fast wide shake should request activating cursor follow")

        // Host switches followMode back to .onPointer; cat preserves pounce sprint and never triggers spinAndFall
        sm.updatePointer(stopPoint, followMode: .onPointer, pixelsPerUnit: ppu, cornerAnchor: corner)
        XCTAssertTrue(sm.isPouncing, "Mode handoff from corner recall must preserve pounce sprint")
        var reachedPointer = false
        for _ in 0..<180 {
            let snap = sm.tick(dt: dt)
            XCTAssertNotEqual(snap.clip, .spinAndFall, "Activating follow via wide shake must not misfire spinAndFall")
            if hypot(Double(snap.position.x - stopPoint.x), Double(snap.position.y - stopPoint.y)) < 60.0 {
                reachedPointer = true
                break
            }
        }
        XCTAssertTrue(reachedPointer, "Cat should dash out of corner straight to the cursor after follow activates")

        // 2. Continuous fast wide shaking without stopping also auto-activates follow after head-tracking beat
        let continuousSM = CatStateMachine(
            initialPosition: corner,
            followMode: .cornerRest,
            pixelsPerUnit: ppu,
            cornerAnchor: corner
        )
        var sawContinuousTracking = false
        var continuousActivated = false
        for i in 1...130 {
            let t = Double(i) * dt
            let x = 500.0 + sin(t * .pi * 2.0 * 2.6) * 165.0
            continuousSM.updatePointer(CGPoint(x: x, y: 520), followMode: .cornerRest, pixelsPerUnit: ppu, cornerAnchor: corner)
            let snap = continuousSM.tick(dt: dt)
            if continuousSM.isFascinatedTracking {
                sawContinuousTracking = true
            }
            if snap.didActivateFollowFromCorner {
                continuousActivated = true
                break
            }
        }
        XCTAssertTrue(sawContinuousTracking)
        XCTAssertTrue(continuousActivated, "Continuous fast wide shaking should activate follow after head-tracking showcase")
    }

    func testCornerRestAutonomousCycleNapsAndWakesSilentlyAndRespectsIdleSleepToggle() {
        let ppu = 46.0
        let corner = CGPoint(x: 1370, y: 130)
        let dt = 1.0 / 30.0

        // 1. With idleSleepEnabled == true: idle -> sit -> drowsy sit -> lieDown -> loaf -> sleep -> silent wakeUp -> idle
        let sm = CatStateMachine(
            initialPosition: corner,
            config: CatBehaviorConfig(idleSleepEnabled: true),
            followMode: .cornerRest,
            pixelsPerUnit: ppu,
            cornerAnchor: corner
        )

        var seenClips: Set<CatClip> = []
        var sawDrowsy = false
        var sawWakeAfterSleep = false
        var hasSlept = false
        var maxLieDownPelvisY = -Double.greatestFiniteMagnitude

        for step in 0..<(42 * 30) {
            // Keep pointer moving far away to verify distant cursor never interrupts autonomous cycle
            let cursorX = CGFloat(250 + (step % 120))
            sm.updatePointer(CGPoint(x: cursorX, y: 640), followMode: .cornerRest, pixelsPerUnit: ppu, cornerAnchor: corner)
            let snap = sm.tick(dt: dt)
            seenClips.insert(snap.clip)
            XCTAssertTrue(snap.soundCues.isEmpty, "Autonomous corner rest must never emit unsolicited sound cues")
            XCTAssertEqual(snap.position.x, corner.x, accuracy: 2.0)
            XCTAssertEqual(snap.position.y, corner.y, accuracy: 2.0)
            if snap.clip == .sit && sm.isDrowsySitting {
                sawDrowsy = true
            }
            if snap.clip == .lieDown {
                maxLieDownPelvisY = max(maxLieDownPelvisY, snap.pose.pelvis.y)
            }
            if snap.clip == .sleep {
                hasSlept = true
            }
            if hasSlept && snap.clip == .wakeUp {
                sawWakeAfterSleep = true
            }
        }

        XCTAssertTrue(seenClips.contains(.idle))
        XCTAssertTrue(seenClips.contains(.sit))
        XCTAssertTrue(sawDrowsy, "Corner rest should smoothly transition through drowsy sit before lying down")
        XCTAssertTrue(seenClips.contains(.lieDown))
        XCTAssertTrue(seenClips.contains(.loaf))
        XCTAssertTrue(seenClips.contains(.sleep))
        XCTAssertTrue(sawWakeAfterSleep, "Corner rest should naturally stretch awake after its nap")
        XCTAssertLessThan(maxLieDownPelvisY, 16.0, "Corner sit -> lieDown must stay seated without standing twitch")

        // 2. With idleSleepEnabled == false: stays awake in corner alternating idle/sit, never sleeps
        let awakeSM = CatStateMachine(
            initialPosition: corner,
            config: CatBehaviorConfig(idleSleepEnabled: false),
            followMode: .cornerRest,
            pixelsPerUnit: ppu,
            cornerAnchor: corner
        )
        var awakeClips: Set<CatClip> = []
        for _ in 0..<(22 * 30) {
            let snap = awakeSM.tick(dt: dt)
            awakeClips.insert(snap.clip)
            XCTAssertNotEqual(snap.clip, .lieDown)
            XCTAssertNotEqual(snap.clip, .loaf)
            XCTAssertNotEqual(snap.clip, .sleep)
            XCTAssertTrue(snap.soundCues.isEmpty)
        }
        XCTAssertTrue(awakeClips.contains(.idle))
        XCTAssertTrue(awakeClips.contains(.sit))
    }

    func testCornerRestInPlaceInteractionsAnchorShiftAndResumeFollowMode() {
        let ppu = 46.0
        let corner = CGPoint(x: 1370, y: 130)
        let dt = 1.0 / 60.0
        let sm = CatStateMachine(
            initialPosition: corner,
            followMode: .cornerRest,
            pixelsPerUnit: ppu,
            cornerAnchor: corner
        )

        // Direct click right on top of the corner cat reacts in place without leaving the corner
        sm.handleLeftClick(at: corner)
        let tapSnap = sm.tick(dt: dt)
        XCTAssertEqual(tapSnap.clip, .leftPaw)
        XCTAssertEqual(tapSnap.position.x, corner.x, accuracy: 2.0)
        XCTAssertEqual(tapSnap.position.y, corner.y, accuracy: 2.0)
        XCTAssertFalse(sm.isDragging)

        // Volume change still meows right in place at the corner
        sm.handleVolumeChange(volume: 0.8, muted: false)
        let meowSnap = sm.tick(dt: dt)
        XCTAssertEqual(meowSnap.clip, .meow)
        XCTAssertEqual(meowSnap.position.x, corner.x, accuracy: 2.0)
        XCTAssertEqual(meowSnap.position.y, corner.y, accuracy: 2.0)

        // Finish meow one-shot cleanly, then gently rub right over the cat -> purrs in place
        for _ in 0..<80 {
            _ = sm.tick(dt: dt)
        }
        var purredInPlace = false
        for step in 0..<30 {
            let offset: CGFloat = (step / 4) % 2 == 0 ? 22 : -22
            sm.updatePointer(
                CGPoint(x: corner.x + offset, y: corner.y - 6),
                followMode: .cornerRest,
                pixelsPerUnit: ppu,
                cornerAnchor: corner
            )
            let snap = sm.tick(dt: dt)
            XCTAssertEqual(snap.position.x, corner.x, accuracy: 2.0)
            XCTAssertEqual(snap.position.y, corner.y, accuracy: 2.0)
            if snap.clip == .purrAndTurn {
                purredInPlace = true
                break
            }
        }
        XCTAssertTrue(purredInPlace, "Gentle rub right on top of the corner cat should purr in place")

        // Put cat to sleep and shift cornerAnchor slightly (simulating Size slider / Dock resize):
        // position glides smoothly to the new anchor WITHOUT waking the sleeping cat!
        sm.triggerManualClip(.sleep)
        _ = sm.tick(dt: dt)
        XCTAssertEqual(sm.currentClip, .sleep)

        let resizedCorner = CGPoint(x: 1345, y: 155)
        sm.updatePointer(CGPoint(x: 300, y: 500), followMode: .cornerRest, pixelsPerUnit: 60.0, cornerAnchor: resizedCorner)
        for _ in 0..<60 {
            let snap = sm.tick(dt: dt)
            XCTAssertEqual(snap.clip, .sleep, "Minor anchor adjustment must not wake a sleeping corner cat")
        }
        XCTAssertEqual(sm.position.x, resizedCorner.x, accuracy: 2.0)
        XCTAssertEqual(sm.position.y, resizedCorner.y, accuracy: 2.0)

        // Switch back to .onPointer with cursor far away -> wakes up immediately and chases cursor cleanly
        let distantPointer = CGPoint(x: 420, y: 520)
        sm.updatePointer(distantPointer, followMode: .onPointer, pixelsPerUnit: ppu, cornerAnchor: resizedCorner)
        var reachedPointer = false
        for _ in 0..<240 {
            let snap = sm.tick(dt: dt)
            XCTAssertNotEqual(snap.clip, .spinAndFall, "Resuming follow mode must not trigger a fake velocity spike")
            if hypot(Double(snap.position.x - distantPointer.x), Double(snap.position.y - distantPointer.y)) < 60.0 {
                reachedPointer = true
                break
            }
        }
        XCTAssertTrue(reachedPointer, "Switching back to onPointer should wake the cat and chase back to cursor")
    }

    @MainActor
    func testCornerRestFollowModePersistence() {
        let suiteName = "catcursor.tests.corner.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            return XCTFail("Failed to create isolated UserDefaults suite")
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        XCTAssertTrue(settings.followMode.followsCursor)
        XCTAssertEqual(settings.lastCursorFollowMode, .onPointer)

        // Switching companion -> cornerRest -> reload -> activateCursorFollow restores .companion
        settings.followMode = .companion
        XCTAssertEqual(settings.lastCursorFollowMode, .companion)
        settings.followMode = .cornerRest
        XCTAssertFalse(settings.followMode.followsCursor)
        XCTAssertEqual(settings.lastCursorFollowMode, .companion)

        let reloaded = AppSettings(defaults: defaults)
        XCTAssertEqual(reloaded.followMode, .cornerRest)
        XCTAssertEqual(reloaded.lastCursorFollowMode, .companion)
        XCTAssertFalse(reloaded.followMode.followsCursor)

        reloaded.activateCursorFollow()
        XCTAssertEqual(reloaded.followMode, .companion)
        XCTAssertTrue(reloaded.followMode.followsCursor)

        // Switching onPointer -> cornerRest -> activateCursorFollow restores .onPointer
        reloaded.followMode = .onPointer
        reloaded.followMode = .cornerRest
        reloaded.activateCursorFollow()
        XCTAssertEqual(reloaded.followMode, .onPointer)
    }

    func testAXRectToCocoaConversionAcrossPrimaryAndSecondaryDisplays() {
        let primaryHeight: CGFloat = 900.0

        // Primary display (AX y=50, height=40 -> Cocoa y=810, top=850)
        let primaryAX = CGRect(x: 120, y: 50, width: 320, height: 40)
        let primaryCocoa = TypingAvoidanceGeometry.axRectToCocoa(primaryAX, primaryScreenHeight: primaryHeight)
        XCTAssertEqual(primaryCocoa, CGRect(x: 120, y: 810, width: 320, height: 40))

        // Secondary display positioned ABOVE primary (AX y in [-1080, 0] -> Cocoa y in [900, 1980])
        let upperAX = CGRect(x: 200, y: -980, width: 400, height: 40)
        let upperCocoa = TypingAvoidanceGeometry.axRectToCocoa(upperAX, primaryScreenHeight: primaryHeight)
        XCTAssertEqual(upperCocoa, CGRect(x: 200, y: 1840, width: 400, height: 40))

        // Secondary display positioned BELOW primary (AX y in [900, 1980] -> Cocoa y in [-1080, 0])
        let lowerAX = CGRect(x: 150, y: 1000, width: 260, height: 40)
        let lowerCocoa = TypingAvoidanceGeometry.axRectToCocoa(lowerAX, primaryScreenHeight: primaryHeight)
        XCTAssertEqual(lowerCocoa, CGRect(x: 150, y: -140, width: 260, height: 40))
    }

    func testTypingAvoidanceZoneCompactBoxVsLargeEditorCorridor() {
        let screen = CGRect(x: 0, y: 70, width: 1440, height: 805)

        // 1. Compact input box -> avoids the entire input box
        let searchBox = CGRect(x: 420, y: 460, width: 480, height: 44)
        let searchCaret = CGRect(x: 560, y: 472, width: 2, height: 20)
        let compactZone = TypingAvoidanceGeometry.resolveZone(
            elementRect: searchBox,
            caretRect: searchCaret,
            fallbackPointer: CGPoint(x: 560, y: 480),
            screenVisibleFrame: screen
        )
        XCTAssertNotNil(compactZone)
        XCTAssertEqual(compactZone?.exclusionRect, searchBox)
        XCTAssertEqual(compactZone?.focusPoint.x ?? 0, searchCaret.midX, accuracy: 0.5)

        // 2. Large multi-line editor WITH caret -> avoids a focused IME-aware corridor around caret (not whole window!)
        let editorBox = CGRect(x: 60, y: 90, width: 1300, height: 740)
        let editorCaret = CGRect(x: 480, y: 420, width: 2, height: 22)
        let editorZone = TypingAvoidanceGeometry.resolveZone(
            elementRect: editorBox,
            caretRect: editorCaret,
            fallbackPointer: CGPoint(x: 480, y: 430),
            screenVisibleFrame: screen
        )
        XCTAssertNotNil(editorZone)
        if let excl = editorZone?.exclusionRect {
            XCTAssertTrue(excl.contains(editorCaret), "Corridor must cover the active caret")
            XCTAssertLessThan(excl.width, 500.0, "Large editor corridor should stay focused around the caret")
            XCTAssertLessThan(excl.height, 180.0, "Large editor corridor should not cover the entire editor height")
            XCTAssertLessThanOrEqual(excl.minY, editorCaret.minY - 60.0, "Corridor must leave IME clearance below the caret")
        }

        // 3. Maximized large editor WITHOUT caret -> uses local pointer corridor instead of trapping the cat
        let noCaretZone = TypingAvoidanceGeometry.resolveZone(
            elementRect: editorBox,
            caretRect: nil,
            fallbackPointer: CGPoint(x: 700, y: 450),
            screenVisibleFrame: screen
        )
        XCTAssertNotNil(noCaretZone)
        XCTAssertLessThan(noCaretZone?.exclusionRect.width ?? 9999, 500.0)
        XCTAssertLessThan(noCaretZone?.exclusionRect.height ?? 9999, 220.0)
    }

    func testTypingAvoidanceSafeAnchorPrefersAboveHandlesTopBarAndKeepsHysteresis() {
        let screen = CGRect(x: 0, y: 70, width: 1440, height: 805)
        let ppu = 46.0

        // 1. Mid-screen input box: cat inside box moves strictly outside forbidden rect & prefers ABOVE (IME-safe)
        let midBox = CGRect(x: 500, y: 380, width: 420, height: 44)
        let insidePt = CGPoint(x: 680, y: 400)
        let forbiddenMid = TypingAvoidanceGeometry.forbiddenBodyCenterRect(for: midBox, pixelsPerUnit: ppu)
        let safeScreen = TypingAvoidanceGeometry.safeScreenBounds(in: screen, pixelsPerUnit: ppu)

        let refuge = TypingAvoidanceGeometry.computeSafeAvoidanceAnchor(
            desiredCenter: insidePt,
            currentPosition: insidePt,
            currentAvoidanceAnchor: nil,
            exclusionRect: midBox,
            screenVisibleFrame: screen,
            pixelsPerUnit: ppu
        )
        XCTAssertNotNil(refuge)
        if let refuge {
            XCTAssertFalse(forbiddenMid.contains(refuge), "Refuge must stay strictly outside forbidden body rect")
            XCTAssertTrue(safeScreen.insetBy(dx: -1.0, dy: -1.0).contains(refuge), "Refuge must stay inside safe screen bounds")
            XCTAssertGreaterThan(refuge.y, midBox.maxY, "Mid-screen box should prefer perching ABOVE away from IME popup")

            // Hysteresis: slight caret movement keeps the exact same refuge with zero jitter!
            let shiftedBox = midBox.offsetBy(dx: 24, dy: 0)
            let stableRefuge = TypingAvoidanceGeometry.computeSafeAvoidanceAnchor(
                desiredCenter: insidePt,
                currentPosition: refuge,
                currentAvoidanceAnchor: refuge,
                exclusionRect: shiftedBox,
                screenVisibleFrame: screen,
                pixelsPerUnit: ppu
            )
            XCTAssertEqual(stableRefuge, refuge, "Existing clear refuge must remain locked while typing to prevent jitter")
        }

        // 2. Top-edge browser URL bar (too close to menu bar to perch above): picks valid on-screen side/below refuge
        let topBar = CGRect(x: 320, y: 825, width: 800, height: 34)
        let forbiddenTop = TypingAvoidanceGeometry.forbiddenBodyCenterRect(for: topBar, pixelsPerUnit: ppu)
        let topRefuge = TypingAvoidanceGeometry.computeSafeAvoidanceAnchor(
            desiredCenter: CGPoint(x: 720, y: 838),
            currentPosition: CGPoint(x: 720, y: 838),
            currentAvoidanceAnchor: nil,
            exclusionRect: topBar,
            screenVisibleFrame: screen,
            pixelsPerUnit: ppu
        )
        XCTAssertNotNil(topRefuge)
        if let topRefuge {
            XCTAssertFalse(forbiddenTop.contains(topRefuge), "Top-bar refuge must stay outside forbidden rect")
            XCTAssertTrue(safeScreen.insetBy(dx: -1.0, dy: -1.0).contains(topRefuge), "Top-bar refuge must never clip above menu bar")
        }

        // 3. Cat already far away from input box -> returns nil (no unnecessary movement)
        let farAway = TypingAvoidanceGeometry.computeSafeAvoidanceAnchor(
            desiredCenter: CGPoint(x: 120, y: 180),
            currentPosition: CGPoint(x: 120, y: 180),
            currentAvoidanceAnchor: nil,
            exclusionRect: midBox,
            screenVisibleFrame: screen,
            pixelsPerUnit: ppu
        )
        XCTAssertNil(farAway, "Cat already clear of the input box should not be disturbed")
    }

    func testCatStateMachineDodgesInputBoxSmoothlyWakesFromSleepAndResumesOnMouseMove() {
        let ppu = 46.0
        let dt = 1.0 / 60.0
        let screen = CGRect(x: 0, y: 70, width: 1440, height: 805)
        let inputBox = CGRect(x: 500, y: 380, width: 420, height: 48)
        let clickPoint = CGPoint(x: 680, y: 404)

        let sm = CatStateMachine(initialPosition: clickPoint, followMode: .onPointer, pixelsPerUnit: ppu)
        sm.triggerManualClip(.sleep)
        _ = sm.tick(dt: dt)
        XCTAssertEqual(sm.currentClip, .sleep)

        let zone = TypingAvoidanceZone(
            exclusionRect: inputBox,
            screenVisibleFrame: screen,
            focusPoint: clickPoint
        )
        sm.handleTypingAvoidance(zone)
        XCTAssertTrue(sm.isAvoidingTypingInput)

        let forbidden = TypingAvoidanceGeometry.forbiddenBodyCenterRect(for: inputBox, pixelsPerUnit: ppu)
        var prevPos = sm.position
        var maxFrameJump = 0.0
        var sawLocomotion = false
        var sawSettledSit = false

        for step in 0..<240 { // 4 seconds while typing keeps arriving every ~0.5s
            if step % 30 == 0 {
                let updatedZone = TypingAvoidanceZone(
                    exclusionRect: inputBox,
                    screenVisibleFrame: screen,
                    focusPoint: CGPoint(x: clickPoint.x + CGFloat(step / 6), y: clickPoint.y)
                )
                sm.handleTypingAvoidance(updatedZone)
            }
            let snap = sm.tick(dt: dt)
            XCTAssertTrue(snap.isAvoidingTypingInput)
            let jump = hypot(Double(snap.position.x - prevPos.x), Double(snap.position.y - prevPos.y))
            maxFrameJump = max(maxFrameJump, jump)
            prevPos = snap.position
            if snap.clip == .walk || snap.clip == .run {
                sawLocomotion = true
            }
            if snap.clip == .sit && sm.isSettledAtCanonicalPerch {
                sawSettledSit = true
            }
            XCTAssertNotEqual(snap.clip, .sleep, "Active typing should keep cat watching attentively rather than falling asleep")
        }

        XCTAssertTrue(sawLocomotion, "Cat should smoothly walk/trot out of the input box")
        XCTAssertLessThan(maxFrameJump, 22.0, "Cat must step out smoothly without teleporting")
        XCTAssertFalse(forbidden.contains(sm.position), "Cat must end strictly outside the input box exclusion region")
        XCTAssertTrue(sawSettledSit, "Cat should settle and sit calmly beside the input box")

        // Small <18pt trackpad palm-brush jitter must NOT break typing avoidance
        sm.updatePointer(CGPoint(x: clickPoint.x + 10, y: clickPoint.y + 4), followMode: .onPointer, pixelsPerUnit: ppu)
        let jitterSnap = sm.tick(dt: dt)
        XCTAssertTrue(jitterSnap.isAvoidingTypingInput, "Tiny pointer jitter while typing must not cancel avoidance")

        // Intentional >=18pt mouse movement immediately resumes cursor following!
        let movedPointer = CGPoint(x: clickPoint.x + 60, y: clickPoint.y)
        sm.updatePointer(movedPointer, followMode: .onPointer, pixelsPerUnit: ppu)
        let resumeSnap = sm.tick(dt: dt)
        XCTAssertFalse(resumeSnap.isAvoidingTypingInput, "Intentional mouse move should immediately exit typing avoidance")
        XCTAssertFalse(sm.isAvoidingTypingInput)
    }

    func testTypingAvoidanceInCornerRestOnlyMovesWhenOverlappingCorner() {
        let ppu = 46.0
        let dt = 1.0 / 60.0
        let screen = CGRect(x: 0, y: 70, width: 1440, height: 805)
        let corner = CatStateMachine.cornerAnchor(in: screen, pixelsPerUnit: ppu)

        let sm = CatStateMachine(
            initialPosition: corner,
            followMode: .cornerRest,
            pixelsPerUnit: ppu,
            cornerAnchor: corner
        )

        // 1. Distant upper-left input box does NOT disturb the bottom-right corner cat
        let distantZone = TypingAvoidanceZone(
            exclusionRect: CGRect(x: 140, y: 680, width: 420, height: 44),
            screenVisibleFrame: screen
        )
        sm.handleTypingAvoidance(distantZone)
        let distantSnap = sm.tick(dt: dt)
        XCTAssertFalse(distantSnap.isAvoidingTypingInput)
        XCTAssertEqual(distantSnap.position.x, corner.x, accuracy: 1.5)
        XCTAssertEqual(distantSnap.position.y, corner.y, accuracy: 1.5)

        // 2. Bottom-right chat box overlapping the corner makes the cat scoot clear of the box
        let cornerChatBox = CGRect(x: corner.x - 160, y: corner.y - 20, width: 220, height: 64)
        let overlapZone = TypingAvoidanceZone(
            exclusionRect: cornerChatBox,
            screenVisibleFrame: screen
        )
        let forbidden = TypingAvoidanceGeometry.forbiddenBodyCenterRect(for: cornerChatBox, pixelsPerUnit: ppu)
        sm.handleTypingAvoidance(overlapZone)
        XCTAssertTrue(sm.isAvoidingTypingInput)

        for _ in 0..<180 {
            _ = sm.tick(dt: dt)
        }
        XCTAssertFalse(forbidden.contains(sm.position), "Corner cat must clear an overlapping bottom-right input box")

        // Clearing avoidance returns the cat smoothly back to its corner anchor
        sm.clearTypingAvoidance()
        for _ in 0..<240 {
            _ = sm.tick(dt: dt)
        }
        XCTAssertEqual(sm.position.x, corner.x, accuracy: 2.5)
        XCTAssertEqual(sm.position.y, corner.y, accuracy: 2.5)
    }

    @MainActor
    func testAvoidTypingInputSettingPersistenceAndBilingualStrings() {
        let suiteName = "catcursor.tests.typing.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            return XCTFail("Failed to create isolated UserDefaults suite")
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        XCTAssertTrue(settings.avoidTypingInput, "Typing avoidance should default to enabled")

        var observed: [Bool] = []
        var cancellables: Set<AnyCancellable> = []
        settings.didChange
            .sink { observed.append(settings.avoidTypingInput) }
            .store(in: &cancellables)

        settings.avoidTypingInput = false
        XCTAssertEqual(observed, [false])

        let reloaded = AppSettings(defaults: defaults)
        XCTAssertFalse(reloaded.avoidTypingInput)

        let zh = AppStrings(language: .zhHans)
        let en = AppStrings(language: .en)
        XCTAssertFalse(zh.reactionAvoidTyping.isEmpty)
        XCTAssertFalse(en.reactionAvoidTyping.isEmpty)
        XCTAssertNotEqual(zh.reactionAvoidTyping, en.reactionAvoidTyping)
        XCTAssertNotEqual(zh.grantAccessibility, en.grantAccessibility)
    }

    func testJumpAnimationSpineWaveGravityParabolaAndAsymmetry() {
        let crouch = CatAnimations.evaluateJump(progress: 0.14, peakHeight: 50.0)
        XCTAssertEqual(crouch.root.pivotY, 24.0, accuracy: 0.01, "Jump should pivot around torso center of mass")
        XCTAssertEqual(crouch.root.y, 0.0, accuracy: 0.01)
        XCTAssertLessThan(crouch.root.squash, 0.90, "Takeoff anticipation should coil down")
        XCTAssertLessThan(crouch.pelvis.y, 18.0, "Crouch should drop pelvis low before launch")

        // Staggered feline launch: chest rockets upward and front paws lift BEFORE hind paws leave ground
        let launch = CatAnimations.evaluateJump(progress: CatAnimations.jumpTakeoffProgress, peakHeight: 50.0)
        XCTAssertGreaterThan(launch.chest.y, launch.pelvis.y + 10.0, "Chest should lead upward on takeoff spine wave")
        XCTAssertGreaterThan(launch.legFL.y, launch.legBL.y + 12.0, "Front paws should lift while hind legs drive off")
        XCTAssertNotEqual(launch.legFL.y, launch.legFR.y, accuracy: 1.0, "Leading/trailing front paws should stagger naturally")

        // Exact gravity parabola 4*u*(1-u): quarter-flight = 75% peak, midpoint = 100% peak
        let span = CatAnimations.jumpLandProgress - CatAnimations.jumpTakeoffProgress
        let quarterT = CatAnimations.jumpTakeoffProgress + span * 0.25
        let apexT = CatAnimations.jumpTakeoffProgress + span * 0.50
        let quarter = CatAnimations.evaluateJump(progress: quarterT, peakHeight: 52.0)
        let apex = CatAnimations.evaluateJump(progress: apexT, peakHeight: 52.0)
        XCTAssertEqual(quarter.root.y, 52.0 * 0.75, accuracy: 0.25, "Quarter-flight lift should follow exact gravity parabola")
        XCTAssertEqual(apex.root.y, 52.0, accuracy: 0.25, "Apex should reach configured peakHeight")
        XCTAssertLessThan(apex.shadow.alpha, 0.70, "Airborne shadow should soften at apex")
        XCTAssertLessThan(apex.shadow.scale, 0.88, "Airborne shadow should contract slightly at apex")
        XCTAssertEqual(apex.tail.ground, 0.0, accuracy: 0.05, "Tail should float freely while airborne")

        let lowHopApex = CatAnimations.evaluateJump(progress: apexT, peakHeight: 28.0)
        XCTAssertLessThan(lowHopApex.root.y, apex.root.y - 20.0, "Jump apex should scale dynamically with peakHeight")

        // Descending spine wave: chest dips toward landing while pelvis rides high
        let descend = CatAnimations.evaluateJump(progress: 0.65, peakHeight: 52.0)
        XCTAssertGreaterThan(descend.pelvis.y, descend.chest.y + 5.0, "Pelvis should trail above chest during descent")

        // Two-stage overlapping landing: front paws cushion first, then pelvis settles as chest begins rebounding
        let frontTouch = CatAnimations.evaluateJump(progress: CatAnimations.jumpLandProgress, peakHeight: 52.0)
        let settle = CatAnimations.evaluateJump(progress: 0.83, peakHeight: 52.0)
        XCTAssertEqual(frontTouch.root.y, 0.0, accuracy: 0.01)
        XCTAssertLessThan(settle.root.squash, 0.92, "Landing should cushion with elastic squash")
        XCTAssertLessThan(settle.pelvis.y, frontTouch.pelvis.y, "Pelvis should finish settling after front-paw contact")
        XCTAssertGreaterThan(settle.chest.y, frontTouch.chest.y, "Chest should begin rebounding while pelvis bottoms out")

        let finish = CatAnimations.evaluateJump(progress: 1.0, peakHeight: 52.0)
        XCTAssertEqual(finish.root.y, 0.0, accuracy: 0.01)
        XCTAssertEqual(finish.root.squash, 1.0, accuracy: 0.02)

        // Mirrored lead alternates leading front paw cleanly
        let mirroredLaunch = CatAnimations.evaluateJump(
            progress: CatAnimations.jumpTakeoffProgress,
            peakHeight: 50.0,
            mirrorLead: true
        )
        XCTAssertEqual(mirroredLaunch.legFR.y, launch.legFL.y, accuracy: 0.01)
        XCTAssertEqual(mirroredLaunch.legFL.y, launch.legFR.y, accuracy: 0.01)
    }

    func testDockGeometryPerchAlignmentAndEstimatedDockLayout() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let bottomVisible = CGRect(x: 0, y: 74, width: 1440, height: 801)
        let ppu = 46.0

        // 1. Estimated bottom Dock layout creates centered icons inside the Dock strip
        let estBottom = CornerPlayGeometry.buildEstimatedDockLayout(
            screenFrame: screen,
            visibleFrame: bottomVisible,
            orientation: .bottom,
            tileSize: 54,
            iconCount: 10
        )
        XCTAssertNotNil(estBottom)
        if let estBottom {
            XCTAssertEqual(estBottom.icons.count, 10)
            XCTAssertEqual(estBottom.dockRect.minY, 0.0, accuracy: 0.5)
            XCTAssertLessThanOrEqual(estBottom.dockRect.maxY, bottomVisible.minY + 0.5)
            for idx in 1..<estBottom.icons.count {
                XCTAssertGreaterThan(estBottom.icons[idx].frame.minX, estBottom.icons[idx - 1].frame.maxX)
            }
            let sampleIcon = estBottom.icons[5]
            let perch = CornerPlayGeometry.dockIconPerchCenter(
                for: sampleIcon,
                orientation: .bottom,
                screenFrame: screen,
                pixelsPerUnit: ppu
            )
            let pawY = Double(perch.y) - ppu * CatProjection.renderAnchorYFactor
            XCTAssertEqual(Double(perch.x), Double(sampleIcon.frame.midX), accuracy: 1.5)
            XCTAssertEqual(pawY, Double(sampleIcon.frame.maxY), accuracy: 5.0, "Standing paws should rest right on top of the Dock icon")
        }

        // 2. Left & right vertical Dock layouts also produce valid on-screen perches
        let leftVisible = CGRect(x: 72, y: 0, width: 1368, height: 875)
        let estLeft = CornerPlayGeometry.buildEstimatedDockLayout(
            screenFrame: screen,
            visibleFrame: leftVisible,
            orientation: .left,
            tileSize: 52,
            iconCount: 8
        )
        XCTAssertNotNil(estLeft)
        if let firstLeft = estLeft?.icons.first {
            let leftPerch = CornerPlayGeometry.dockIconPerchCenter(
                for: firstLeft,
                orientation: .left,
                screenFrame: screen,
                pixelsPerUnit: ppu
            )
            XCTAssertTrue(screen.contains(leftPerch))
        }

        // 3. Auto-hidden Dock (no visible inset) returns nil cleanly
        let hiddenDock = CornerPlayGeometry.buildEstimatedDockLayout(
            screenFrame: screen,
            visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875),
            orientation: .bottom,
            tileSize: 54,
            iconCount: 10
        )
        XCTAssertNil(hiddenDock)

        // 4. Hop sequence visits multiple distinct icons back and forth without self-repeats
        var rng = CornerPRNG(seed: 42)
        let seq = CornerPlayGeometry.buildDockHopSequence(iconCount: 9, startIndex: 7, hopCount: 6, rng: &rng)
        XCTAssertEqual(seq.count, 7)
        XCTAssertGreaterThanOrEqual(Set(seq).count, 3)
        var sawPositiveStep = false
        var sawNegativeStep = false
        for i in 1..<seq.count {
            let delta = seq[i] - seq[i - 1]
            XCTAssertNotEqual(delta, 0, "Consecutive hops should move to a different Dock icon")
            if delta > 0 { sawPositiveStep = true }
            if delta < 0 { sawNegativeStep = true }
        }
        XCTAssertTrue(sawPositiveStep && sawNegativeStep, "Multi-hop sequence should hop back and forth across Dock icons")
    }

    func testCornerRestDockHoppingHopsBackAndForthWithAlignedBallisticsAndReturns() {
        let ppu = 46.0
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let visible = CGRect(x: 0, y: 74, width: 1440, height: 801)
        let corner = CatStateMachine.cornerAnchor(in: visible, pixelsPerUnit: ppu)
        let layout = CornerPlayGeometry.buildEstimatedDockLayout(
            screenFrame: screen,
            visibleFrame: visible,
            orientation: .bottom,
            tileSize: 54,
            iconCount: 10
        )!
        let env = CornerEnvironment(
            screenVisibleFrame: visible,
            screenFrame: screen,
            dockOrientation: .bottom,
            dockRect: layout.dockRect,
            dockIcons: layout.icons
        )

        let sm = CatStateMachine(
            initialPosition: corner,
            followMode: .cornerRest,
            pixelsPerUnit: ppu,
            cornerAnchor: corner,
            cornerEnvironment: env,
            cornerSeed: 2026
        )
        sm.updatePointer(CGPoint(x: 320, y: 640), followMode: .cornerRest, pixelsPerUnit: ppu, cornerAnchor: corner)

        XCTAssertTrue(sm.triggerCornerActivity(.dockHopping))
        XCTAssertEqual(sm.cornerActivity, .dockHopping)

        let dt = 1.0 / 60.0
        var jumpTransitions = 0
        var prevWasJump = false
        var visitedIconIndices: Set<Int> = []
        var sawReturnToResting = false
        var maxAirborneRootY = 0.0
        var prevJumpPos: CGPoint?
        var prevJumpTravelVec: CGVector?

        for _ in 0..<(20 * 60) {
            let snap = sm.tick(dt: dt)
            XCTAssertTrue(snap.soundCues.isEmpty, "Dock hopping play must stay silent")
            let isJump = (snap.clip == .jump)
            if isJump && !prevWasJump {
                jumpTransitions += 1
                prevJumpPos = snap.position
                prevJumpTravelVec = nil
            }
            if isJump {
                maxAirborneRootY = max(maxAirborneRootY, snap.pose.root.y)
                // Verify pre-jump aiming already aligned body yaw closely before takeoff
                let isAirborne = snap.progress > CatAnimations.jumpTakeoffProgress + 0.04
                    && snap.progress < CatAnimations.jumpLandProgress - 0.04
                if isAirborne, let prevPos = prevJumpPos {
                    let stepDx = Double(snap.position.x - prevPos.x)
                    let stepDy = Double(snap.position.y - prevPos.y)
                    let stepLen = hypot(stepDx, stepDy)
                    if stepLen > 0.5 {
                        let travelYaw = atan2(stepDx, -stepDy)
                        let yawErr = abs(CatStateMachine.shortestAngleDelta(from: snap.yaw, to: travelYaw))
                        XCTAssertLessThan(yawErr, 0.36, "Cat should already face its jump heading cleanly in flight (yawErr=\(yawErr))")
                        if let prevVec = prevJumpTravelVec {
                            let dot = Double(prevVec.dx) * stepDx + Double(prevVec.dy) * stepDy
                            XCTAssertGreaterThan(dot, 0.0, "Airborne ballistic travel must stay forward without stalling/reversing")
                        }
                        prevJumpTravelVec = CGVector(dx: stepDx, dy: stepDy)
                    }
                }
                prevJumpPos = snap.position
            } else {
                prevJumpPos = nil
                prevJumpTravelVec = nil
            }
            prevWasJump = isJump

            if snap.cornerActivity == .dockHopping && !isJump {
                for (idx, icon) in layout.icons.enumerated() {
                    let expected = CornerPlayGeometry.dockIconPerchCenter(
                        for: icon,
                        orientation: .bottom,
                        screenFrame: screen,
                        pixelsPerUnit: ppu
                    )
                    if hypot(Double(snap.position.x - expected.x), Double(snap.position.y - expected.y)) < 6.0 {
                        visitedIconIndices.insert(idx)
                    }
                }
            }

            if jumpTransitions >= 4 && snap.cornerActivity == .resting && sm.isSettledAtCanonicalPerch {
                sawReturnToResting = true
                break
            }
        }

        XCTAssertGreaterThanOrEqual(jumpTransitions, 5, "Should leap onto Dock, hop back and forth across icons, and jump off")
        XCTAssertGreaterThan(maxAirborneRootY, 24.0, "Jumps must lift visibly in 3D above the Dock")
        XCTAssertGreaterThanOrEqual(visitedIconIndices.count, 3, "Cat should perch on at least 3 distinct Dock icons (visited=\(visitedIconIndices))")
        XCTAssertTrue(sawReturnToResting, "Cat should finish Dock hopping and settle back in the bottom-right corner")
        XCTAssertEqual(sm.position.x, corner.x, accuracy: 3.0)
        XCTAssertEqual(sm.position.y, corner.y, accuracy: 3.0)
    }

    func testCornerRestDockHoppingYieldsWhenPointerEntersDock() {
        let ppu = 46.0
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let visible = CGRect(x: 0, y: 74, width: 1440, height: 801)
        let corner = CatStateMachine.cornerAnchor(in: visible, pixelsPerUnit: ppu)
        let layout = CornerPlayGeometry.buildEstimatedDockLayout(
            screenFrame: screen,
            visibleFrame: visible,
            orientation: .bottom,
            tileSize: 54,
            iconCount: 8
        )!
        let env = CornerEnvironment(
            screenVisibleFrame: visible,
            screenFrame: screen,
            dockOrientation: .bottom,
            dockRect: layout.dockRect,
            dockIcons: layout.icons
        )

        let sm = CatStateMachine(
            initialPosition: corner,
            followMode: .cornerRest,
            pixelsPerUnit: ppu,
            cornerAnchor: corner,
            cornerEnvironment: env,
            cornerSeed: 77
        )
        sm.updatePointer(CGPoint(x: 400, y: 600), followMode: .cornerRest, pixelsPerUnit: ppu, cornerAnchor: corner)
        XCTAssertTrue(sm.triggerCornerActivity(.dockHopping))

        let dt = 1.0 / 60.0
        var landedOnDock = false
        for _ in 0..<240 {
            let snap = sm.tick(dt: dt)
            if snap.cornerActivity == .dockHopping && snap.clip != .jump && snap.position.y < visible.minY + 35.0 {
                landedOnDock = true
                break
            }
        }
        XCTAssertTrue(landedOnDock, "Cat should land on a Dock icon first")

        let dockHover = CGPoint(x: layout.dockRect.midX, y: layout.dockRect.midY)
        sm.updatePointer(dockHover, followMode: .cornerRest, pixelsPerUnit: ppu, cornerAnchor: corner)

        var exitedDockCleanly = false
        for _ in 0..<240 {
            let snap = sm.tick(dt: dt)
            if snap.cornerActivity == .resting && snap.position.y >= visible.minY + 45.0 {
                exitedDockCleanly = true
                break
            }
        }
        XCTAssertTrue(exitedDockCleanly, "Cat must promptly yield and hop off the Dock when user pointer enters Dock")
    }

    func testCornerRestAutonomousDirectorAlternatesDockPlayRespectsToggleAndHiddenDock() {
        let ppu = 46.0
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let visible = CGRect(x: 0, y: 74, width: 1440, height: 801)
        let corner = CatStateMachine.cornerAnchor(in: visible, pixelsPerUnit: ppu)
        let layout = CornerPlayGeometry.buildEstimatedDockLayout(
            screenFrame: screen,
            visibleFrame: visible,
            orientation: .bottom,
            tileSize: 54,
            iconCount: 8
        )!
        let visibleDockEnv = CornerEnvironment(
            screenVisibleFrame: visible,
            screenFrame: screen,
            dockOrientation: .bottom,
            dockRect: layout.dockRect,
            dockIcons: layout.icons
        )

        // 1. Autonomous play enabled with visible Dock enters Dock hopping silently & returns to corner
        let activeSM = CatStateMachine(
            initialPosition: corner,
            config: CatBehaviorConfig(idleSleepEnabled: true, cornerPlayEnabled: true),
            followMode: .cornerRest,
            pixelsPerUnit: ppu,
            cornerAnchor: corner,
            cornerEnvironment: visibleDockEnv,
            cornerSeed: 99
        )
        activeSM.updatePointer(CGPoint(x: 240, y: 660), followMode: .cornerRest, pixelsPerUnit: ppu, cornerAnchor: corner)

        let dt = 1.0 / 30.0
        var sawDockHopping = false
        var sawRestingAfterHop = false
        for _ in 0..<(32 * 30) {
            let snap = activeSM.tick(dt: dt)
            XCTAssertTrue(snap.soundCues.isEmpty)
            if snap.cornerActivity == .dockHopping {
                sawDockHopping = true
            } else if sawDockHopping && snap.cornerActivity == .resting && activeSM.isSettledAtCanonicalPerch {
                sawRestingAfterHop = true
                break
            }
        }
        XCTAssertTrue(sawDockHopping, "Autonomous corner rest should launch Dock hopping when Dock is visible")
        XCTAssertTrue(sawRestingAfterHop, "Cat should return to resting at the corner after finishing Dock hopping")

        // Follow the same seeded schedule through its first nap after Dock play.
        var restSequence: [CatClip] = []
        for _ in 0..<(60 * 30) {
            let snap = activeSM.tick(dt: dt)
            if [.lieDown, .loaf, .sleep].contains(snap.clip), restSequence.last != snap.clip {
                XCTAssertEqual(snap.cornerActivity, .resting)
                restSequence.append(snap.clip)
            }
            if snap.clip == .sleep { break }
        }
        XCTAssertEqual(restSequence, [.lieDown, .loaf, .sleep])

        // 2. Hidden Dock stays peacefully in resting mode without errors
        let hiddenDockEnv = CornerEnvironment(
            screenVisibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875),
            screenFrame: screen,
            dockOrientation: .bottom,
            dockRect: nil,
            dockIcons: []
        )
        let hiddenSM = CatStateMachine(
            initialPosition: corner,
            config: CatBehaviorConfig(idleSleepEnabled: true, cornerPlayEnabled: true),
            followMode: .cornerRest,
            pixelsPerUnit: ppu,
            cornerAnchor: corner,
            cornerEnvironment: hiddenDockEnv,
            cornerSeed: 99
        )
        for _ in 0..<(20 * 30) {
            let snap = hiddenSM.tick(dt: dt)
            XCTAssertEqual(snap.cornerActivity, .resting, "Hidden Dock must stay cleanly in resting mode")
            XCTAssertEqual(snap.position.x, corner.x, accuracy: 2.0)
            XCTAssertEqual(snap.position.y, corner.y, accuracy: 2.0)
        }

        // 3. Disabling cornerPlayEnabled keeps cat quietly anchored in the corner even when Dock is visible
        let quietSM = CatStateMachine(
            initialPosition: corner,
            config: CatBehaviorConfig(idleSleepEnabled: true, cornerPlayEnabled: false),
            followMode: .cornerRest,
            pixelsPerUnit: ppu,
            cornerAnchor: corner,
            cornerEnvironment: visibleDockEnv,
            cornerSeed: 99
        )
        for _ in 0..<(20 * 30) {
            let snap = quietSM.tick(dt: dt)
            XCTAssertEqual(snap.cornerActivity, .resting)
            XCTAssertEqual(snap.position.x, corner.x, accuracy: 2.0)
            XCTAssertEqual(snap.position.y, corner.y, accuracy: 2.0)
        }
    }

    func testCornerRestDockHoppingInterruptsCleanlyOnRecallShakeTypingAvoidanceAndModeSwitch() {
        let ppu = 46.0
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let visible = CGRect(x: 0, y: 74, width: 1440, height: 801)
        let corner = CatStateMachine.cornerAnchor(in: visible, pixelsPerUnit: ppu)
        let layout = CornerPlayGeometry.buildEstimatedDockLayout(
            screenFrame: screen,
            visibleFrame: visible,
            orientation: .bottom,
            tileSize: 54,
            iconCount: 8
        )!
        let env = CornerEnvironment(
            screenVisibleFrame: visible,
            screenFrame: screen,
            dockOrientation: .bottom,
            dockRect: layout.dockRect,
            dockIcons: layout.icons
        )
        let dt = 1.0 / 60.0

        // 1. Fast wide recall shake interrupts Dock hopping immediately and enters head tracking
        let shakeSM = CatStateMachine(
            initialPosition: corner,
            followMode: .cornerRest,
            pixelsPerUnit: ppu,
            cornerAnchor: corner,
            cornerEnvironment: env,
            cornerSeed: 7
        )
        shakeSM.updatePointer(CGPoint(x: 400, y: 600), followMode: .cornerRest, pixelsPerUnit: ppu, cornerAnchor: corner)
        XCTAssertTrue(shakeSM.triggerCornerActivity(.dockHopping))
        for _ in 0..<25 { _ = shakeSM.tick(dt: dt) }
        XCTAssertEqual(shakeSM.cornerActivity, .dockHopping)

        var enteredRecallTracking = false
        for i in 1...45 {
            let t = Double(i) * dt
            let x = 520.0 + sin(t * .pi * 2.0 * 2.8) * 165.0
            shakeSM.updatePointer(CGPoint(x: x, y: 500), followMode: .cornerRest, pixelsPerUnit: ppu, cornerAnchor: corner)
            let snap = shakeSM.tick(dt: dt)
            if shakeSM.isFascinatedTracking {
                enteredRecallTracking = true
                XCTAssertEqual(snap.cornerActivity, .resting)
                break
            }
        }
        XCTAssertTrue(enteredRecallTracking, "Wide recall shake must interrupt active Dock play immediately")

        // 2. Switching followMode back to .onPointer immediately cancels Dock hopping
        let switchSM = CatStateMachine(
            initialPosition: corner,
            followMode: .cornerRest,
            pixelsPerUnit: ppu,
            cornerAnchor: corner,
            cornerEnvironment: env,
            cornerSeed: 8
        )
        switchSM.updatePointer(CGPoint(x: 400, y: 600), followMode: .cornerRest, pixelsPerUnit: ppu, cornerAnchor: corner)
        XCTAssertTrue(switchSM.triggerCornerActivity(.dockHopping))
        _ = switchSM.tick(dt: dt)
        switchSM.updatePointer(CGPoint(x: 420, y: 500), followMode: .onPointer, pixelsPerUnit: ppu, cornerAnchor: corner)
        let afterSwitch = switchSM.tick(dt: dt)
        XCTAssertEqual(afterSwitch.cornerActivity, .resting)

        // 3. Overlapping typing input box interrupts Dock hopping cleanly
        let typingSM = CatStateMachine(
            initialPosition: corner,
            followMode: .cornerRest,
            pixelsPerUnit: ppu,
            cornerAnchor: corner,
            cornerEnvironment: env,
            cornerSeed: 9
        )
        typingSM.updatePointer(CGPoint(x: 400, y: 600), followMode: .cornerRest, pixelsPerUnit: ppu, cornerAnchor: corner)
        XCTAssertTrue(typingSM.triggerCornerActivity(.dockHopping))
        for _ in 0..<15 { _ = typingSM.tick(dt: dt) }
        let overlapBox = CGRect(x: typingSM.position.x - 100, y: typingSM.position.y - 24, width: 200, height: 60)
        typingSM.handleTypingAvoidance(TypingAvoidanceZone(exclusionRect: overlapBox, screenVisibleFrame: visible))
        let afterTyping = typingSM.tick(dt: dt)
        XCTAssertTrue(afterTyping.isAvoidingTypingInput)
        XCTAssertEqual(afterTyping.cornerActivity, .resting)
    }

    @MainActor
    func testCornerPlaySettingPersistenceAndBilingualStrings() {
        let suiteName = "catcursor.tests.cornerplay.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            return XCTFail("Failed to create isolated UserDefaults suite")
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        XCTAssertTrue(settings.cornerPlayEnabled, "Dock play should default to enabled")
        var observed: [Bool] = []
        var cancellables: Set<AnyCancellable> = []
        settings.didChange
            .sink { observed.append(settings.cornerPlayEnabled) }
            .store(in: &cancellables)
        settings.cornerPlayEnabled = false
        XCTAssertEqual(observed, [false])
        XCTAssertFalse(AppSettings(defaults: defaults).cornerPlayEnabled)

        let zh = AppStrings(language: .zhHans)
        let en = AppStrings(language: .en)
        XCTAssertNotEqual(zh.cornerPlayDockHop, en.cornerPlayDockHop)
        XCTAssertNotEqual(zh.cornerPlayAuto, en.cornerPlayAuto)
        XCTAssertEqual(CatClip.jump.localizedName(in: .zhHans), "跳跃")
        XCTAssertEqual(CatClip.jump.localizedName(in: .en), "Jump")
    }
}
