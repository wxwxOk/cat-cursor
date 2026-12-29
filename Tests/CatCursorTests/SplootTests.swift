import XCTest
@testable import CatCursorCore

final class SplootTests: XCTestCase {
    func testSplootFramingShowsBothHindPawsAndKeepsTheHeadAbovePairedForepaws() {
        let sm = CatStateMachine(chooseSploot: { true })
        let dt = 1.0 / 60.0
        for _ in 0..<(6 * 60) { _ = sm.tick(dt: dt) }
        var left = Double.infinity, right = -Double.infinity
        for _ in 0..<Int(CatClip.sploot.duration / dt) {
            let snap = sm.tick(dt: dt)
            XCTAssertEqual(snap.clip, .sploot)
            var pose = snap.pose
            pose.root.yaw += snap.yaw
            XCTAssertEqual(pose.root.yaw / CatPose.deg, -5, accuracy: 0.2)
            let rig = CatRigSolver.solve(pose)
            let frontL = rig.camera.project(rig.legFL.foot)
            let frontR = rig.camera.project(rig.legFR.foot)
            let backL = rig.camera.project(rig.legBL.foot)
            let backR = rig.camera.project(rig.legBR.foot)
            let face = rig.camera.project(rig.head)
            let tail = rig.camera.project(rig.tail[0])
            XCTAssertGreaterThan(min(frontL.y, frontR.y), face.y + 22)
            XCTAssertLessThan(max(backL.y, backR.y), face.y - 24)
            XCTAssertLessThan(abs(frontL.y - frontR.y), 2)
            XCTAssertLessThan(frontL.x - frontR.x, 13)
            XCTAssertGreaterThan(backL.x - backR.x, 38)
            XCTAssertGreaterThan(tail.x, backR.x)
            XCTAssertLessThan(tail.x, backL.x)
            XCTAssertLessThan(rig.legBL.toe.z, rig.legBL.foot.z)
            XCTAssertLessThan(rig.legBR.toe.z, rig.legBR.foot.z)
            let tip = rig.camera.project(rig.tail.last!)
            left = min(left, tip.x)
            right = max(right, tip.x)
            XCTAssertTrue(snap.soundCues.isEmpty)
            XCTAssertEqual(snap.pose.fx.zzz, 0)
        }
        XCTAssertGreaterThan(right - left, 30)
        let idle = CatRigSolver.solve(CatAnimations.evaluate(clip: .idle, progress: 0))
        XCTAssertEqual(idle.camera.sinElev, CatRigSpec.sinElev)
    }

    func testIdleChoosesOnlyOnceAndTheSplootYieldsToMovement() {
        let picked = expectation(description: "One draw per idle interval")
        picked.assertForOverFulfill = true
        let sm = CatStateMachine(chooseSploot: { picked.fulfill(); return true })
        let dt = 1.0 / 30.0
        for _ in 0..<(20 * 30) { _ = sm.tick(dt: dt) }
        wait(for: [picked], timeout: 0.1)
        XCTAssertEqual(sm.currentClip, .sploot)
        sm.updatePointerTarget(CGPoint(x: 1, y: 0))
        XCTAssertEqual(sm.tick(dt: dt).clip, .sploot)
        sm.updatePointerTarget(CGPoint(x: 65, y: 50))
        let moving = sm.tick(dt: dt)
        XCTAssertTrue([CatClip.walk, .run].contains(moving.clip))
        XCTAssertTrue(moving.soundCues.isEmpty)
    }

    func testSplootYieldsToClicksAndManualSleepBypassesTheLottery() {
        let sm = CatStateMachine(chooseSploot: { true })
        for _ in 0..<360 { _ = sm.tick(dt: 1.0 / 60) }
        XCTAssertEqual(sm.currentClip, .sploot)
        sm.handleLeftClick()
        XCTAssertEqual(sm.tick(dt: 1.0 / 60).clip, .leftPaw)
        sm.handleLeftUp()
        sm.triggerManualClip(.sploot)
        sm.triggerManualClip(.sleep)
        XCTAssertEqual(sm.tick(dt: 1.0 / 60).clip, .sleep)
    }

    func testSplootInCornerReturnsToSittingAndRespectsIdleToggle() {
        let sm = CatStateMachine(followMode: .cornerRest, chooseSploot: { true })
        let dt = 1.0 / 30.0
        var sawSploot = false
        var satBackUp = false
        for step in 0..<(37 * 30) {
            sm.updatePointerTarget(CGPoint(x: 650 + step % 45, y: 420))
            let s = sm.tick(dt: dt)
            XCTAssertTrue(s.soundCues.isEmpty)
            XCTAssertFalse([CatClip.sleep, .wakeUp, .lieDown].contains(s.clip))
            if s.clip == .sploot { sawSploot = true }
            if sawSploot && s.clip == .sit { satBackUp = true }
        }
        XCTAssertTrue(sawSploot && satBackUp)
        sm.config.idleSleepEnabled = false
        for _ in 0..<(18 * 30) {
            XCTAssertNotEqual(sm.tick(dt: dt).clip, .sploot)
        }
    }

    func testAutonomousDockPlayResumesAfterSploot() throws {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let visible = CGRect(x: 0, y: 74, width: 1440, height: 801)
        let corner = CatStateMachine.cornerAnchor(in: visible, pixelsPerUnit: 46)
        let layout = try XCTUnwrap(CornerPlayGeometry.buildEstimatedDockLayout(
            screenFrame: screen, visibleFrame: visible, orientation: .bottom, tileSize: 54, iconCount: 8
        ))
        let env = CornerEnvironment(screenVisibleFrame: visible, screenFrame: screen,
                                    dockOrientation: .bottom, dockRect: layout.dockRect, dockIcons: layout.icons)
        let sm = CatStateMachine(
            initialPosition: corner, config: CatBehaviorConfig(idleSleepEnabled: true, cornerPlayEnabled: true),
            followMode: .cornerRest, pixelsPerUnit: 46, cornerAnchor: corner, cornerEnvironment: env,
            cornerSeed: 99, chooseSploot: { true }
        )
        sm.updatePointerTarget(CGPoint(x: 240, y: 660))
        var sawSploot = false
        for _ in 0..<(120 * 30) {
            let snap = sm.tick(dt: 1.0 / 30)
            if snap.clip == .sploot { sawSploot = true }
            if sawSploot && snap.cornerActivity == .dockHopping { return }
        }
        XCTFail(sawSploot ? "Dock play did not resume after resting" : "Never entered the sploot")
    }

    func testTypingInterruptsSplootBesideTheSameInput() {
        let point = CGPoint(x: 680, y: 404)
        let sm = CatStateMachine(initialPosition: point, chooseSploot: { true })
        let zone = TypingAvoidanceZone(
            exclusionRect: CGRect(x: 500, y: 380, width: 420, height: 48),
            screenVisibleFrame: CGRect(x: 0, y: 70, width: 1440, height: 805),
            focusPoint: point
        )
        sm.handleTypingAvoidance(zone)
        for _ in 0..<(12 * 30) { _ = sm.tick(dt: 1.0 / 30) }
        XCTAssertEqual(sm.currentClip, .sploot)
        sm.handleTypingAvoidance(zone)
        let resumed = sm.tick(dt: 1.0 / 30)
        XCTAssertTrue(resumed.isAvoidingTypingInput)
        XCTAssertEqual(resumed.clip, .sit)
    }
}
