import Foundation
import CoreGraphics

/// Configuration knobs passed into `CatStateMachine` from `AppSettings`.
public struct CatBehaviorConfig: Equatable, Sendable {
    public var reactToVolume: Bool
    public var reactToShake: Bool
    public var reactToLaoWu: Bool
    public var reactToScroll: Bool
    public var idleSleepEnabled: Bool
    public var avoidTypingInput: Bool
    public var cornerPlayEnabled: Bool

    public init(
        reactToVolume: Bool = true,
        reactToShake: Bool = true,
        reactToLaoWu: Bool = true,
        reactToScroll: Bool = true,
        idleSleepEnabled: Bool = true,
        avoidTypingInput: Bool = true,
        cornerPlayEnabled: Bool = true
    ) {
        self.reactToVolume = reactToVolume
        self.reactToShake = reactToShake
        self.reactToLaoWu = reactToLaoWu
        self.reactToScroll = reactToScroll
        self.idleSleepEnabled = idleSleepEnabled
        self.avoidTypingInput = avoidTypingInput
        self.cornerPlayEnabled = cornerPlayEnabled
    }
}

/// Output snapshot produced each tick for the renderer and overlay window.
public struct CatFrameSnapshot: Sendable {
    public let position: CGPoint
    public let yaw: Double
    public let clip: CatClip
    public let progress: Double
    public let pose: CatPose
    public let soundCues: [CatSoundCue]
    /// One-frame pulse emitted when fast wide-range shaking in `.cornerRest` completes
    /// head-tracking and requests activating cursor-following mode.
    public let didActivateFollowFromCorner: Bool
    /// True while the cat is actively holding a safe refuge outside a focused typing input box.
    public let isAvoidingTypingInput: Bool
    /// Current autonomous corner activity while in `.cornerRest` mode.
    public let cornerActivity: CornerActivityKind

    public init(
        position: CGPoint,
        yaw: Double,
        clip: CatClip,
        progress: Double,
        pose: CatPose,
        soundCues: [CatSoundCue],
        didActivateFollowFromCorner: Bool = false,
        isAvoidingTypingInput: Bool = false,
        cornerActivity: CornerActivityKind = .resting
    ) {
        self.position = position
        self.yaw = yaw
        self.clip = clip
        self.progress = progress
        self.pose = pose
        self.soundCues = soundCues
        self.didActivateFollowFromCorner = didActivateFollowFromCorner
        self.isAvoidingTypingInput = isAvoidingTypingInput
        self.cornerActivity = cornerActivity
    }
}

/// Real-time behavioral brain translating desktop cursor events, drags, teasing/shakes,
/// scroll physics, system volume, and idle durations into smooth animations and sound cues.
public final class CatStateMachine: @unchecked Sendable {
    private struct MotionSample {
        let time: Double
        let position: CGPoint
        let speed: Double
    }

    private struct MotionWindowStats {
        let reversals: Int
        let totalPath: Double
        let avgSpeed: Double
        let oscSpan: Double
        let minX: Double
        let maxX: Double
        let minY: Double
        let maxY: Double
    }

    private struct PendingClick {
        let clip: CatClip
        let tapIntensity: Float
        var elapsed: Double
    }

    private enum PerchState: Equatable {
        case none
        case dwell(Double)
        case walkingToPerch
        case settled
    }

    private enum RollStage {
        case inactive
        case rolling
        case settling
        case uncurling
    }

    private struct JumpMotion {
        let startPos: CGPoint
        let endPos: CGPoint
        let duration: Double
        let peakHeight: Double
        let mirrorLead: Bool
        let startProgress: Double
        let endProgress: Double
        var elapsed: Double = 0.0
    }

    private enum DockPerchAction {
        case quickBounce(facingYaw: Double)
        case lookAround(facingYaw: Double)
        case sitProudly(facingYaw: Double)
        case pawSwat(clip: CatClip, fired: Bool, facingYaw: Double)
    }

    private enum DockHopStage {
        case approachingLaunch(launchPos: CGPoint, iconIndex: Int)
        case aiming(destPos: CGPoint, targetIconIndex: Int?, isReturn: Bool, elapsed: Double, quickChain: Bool)
        case hopping(JumpMotion, targetIconIndex: Int, quickChainNext: Bool)
        case perchedOnIcon(iconIndex: Int, elapsed: Double, dwellDuration: Double, action: DockPerchAction, quickStreak: Int)
        case returningJump(JumpMotion)
    }

    private enum CornerPlayState {
        case resting
        case dockHopping(sequence: [Int], sequencePos: Int, stage: DockHopStage)

        var kind: CornerActivityKind {
            switch self {
            case .resting: return .resting
            case .dockHopping: return .dockHopping
            }
        }
    }

    private struct FootStep {
        var u: Double = 0
        var dur: Double
        var startX: Double
        var startZ: Double
        var targetX: Double?
        var targetZ: Double?
        var liftHeight: Double
    }

    private struct FootTrack {
        var x: Double
        var z: Double
        var y: Double = 0
        var rx: Double = 0
        var rz: Double = 0
        var h: Double = 0
        var step: FootStep? = nil
        var down: Bool = true
        var bx: Double = 0
        var bz: Double = 0
        var curl: Double = 0
    }

    private enum FootID: Int, CaseIterable {
        case fl = 0, fr = 1, bl = 2, br = 3

        var pair: FootID {
            switch self {
            case .fl: return .fr
            case .fr: return .fl
            case .bl: return .br
            case .br: return .bl
            }
        }
    }

    /// Canonical resting facing angle (radians): matches `cat-cursor-xi.vercel.app` (`DA = -π/4`),
    /// perched upper-right of the dot facing down-left 3/4 toward both the dot and the viewer.
    public static let canonicalRestYaw: Double = -.pi / 4.0

    /// Cat render-box center in macOS screen coordinates.
    public private(set) var position: CGPoint
    /// Raw macOS pointer hotspot in screen coordinates.
    public private(set) var pointerPosition: CGPoint
    /// Computed target body center after applying paw-hotspot alignment & follow-mode offset.
    public private(set) var targetPosition: CGPoint
    /// Desired resting body-center anchor when `followMode == .cornerRest`.
    public private(set) var cornerAnchor: CGPoint
    /// Live screen & Dock geometry used for autonomous Dock hopping in `.cornerRest`.
    public private(set) var cornerEnvironment: CornerEnvironment? = nil
    /// Current active corner-rest play episode.
    public var cornerActivity: CornerActivityKind { cornerPlayState.kind }

    public private(set) var yaw: Double = CatStateMachine.canonicalRestYaw
    public private(set) var targetYaw: Double = CatStateMachine.canonicalRestYaw
    public private(set) var currentClip: CatClip = .idle
    public private(set) var clipTime: Double = 0.0
    public private(set) var idleDuration: Double = 0.0
    public private(set) var isDragging: Bool = false

    /// True while the cat is planted in place turning its head left-right tracking an oscillating cursor.
    public private(set) var isFascinatedTracking: Bool = false
    /// True during the explosive dash immediately after cursor teasing stops.
    public private(set) var isPouncing: Bool = false
    /// True once the cat has finished circling around to the canonical upper-right perch.
    public var isSettledAtCanonicalPerch: Bool { perchState == .settled }
    /// True during the intermediate flat-lidded drowsy sitting phase right before lying down.
    public private(set) var isDrowsySitting: Bool = false
    /// True while the cat has stepped aside to avoid overlapping a focused typing input box.
    public private(set) var isAvoidingTypingInput: Bool = false

    /// Fast-attack / soft-release pointer velocity (`pt/s`) driving crisp Walk vs Run distinction.
    public private(set) var smoothedPointerSpeed: Double = 0.0
    /// Continuous 3D roll angle (radians) driven directly by scroll wheel / trackpad inertia.
    public private(set) var rollAngle: Double = 0.0
    public private(set) var rollAngularVelocity: Double = 0.0
    /// Smooth curl-in / uncurl-out envelope (`0` = standing, `1` = full 3D rolling ball).
    public private(set) var rollCurl: Double = 0.0

    public var config: CatBehaviorConfig

    private var followMode: CursorFollowMode = .onPointer
    private var pixelsPerUnit: Double = 34.0
    private var clock: Double = 0.0
    private var previousPointerPosition: CGPoint

    private var isCornerRestMode: Bool { followMode == .cornerRest }
    private var cornerPhaseElapsed: Double = 0.0
    private var cornerCycleIndex: Int = 0
    private var isAutonomousCornerWake: Bool = false
    private var cornerRecallTrackTime: Double = 0.0
    private var cornerWaveCenterX: Double = 0.0
    private var cornerWaveCenterY: Double = 0.0
    private var cornerWaveHalfSpan: Double = 120.0
    private var cornerWaveUsesVerticalAxis: Bool = false
    private var pendingCornerRecallActivation: Bool = false
    private var pendingCornerRecallPounce: Bool = false

    // Dock hopping play in `.cornerRest`
    private var cornerPRNG: CornerPRNG
    private var cornerScheduler = CornerActivityScheduler()
    private var cornerPlayState: CornerPlayState = .resting
    private var cornerNextActivityDelay: Double = 3.8
    private var cornerWantsNap: Bool = false
    private var isManualCornerActivity: Bool = false
    private var activeJumpPeakHeight: Double = 46.0
    private var activeJumpMirrored: Bool = false
    private var lastJumpMirrored: Bool = false
    private var cornerDockGazeTarget: CGPoint? = nil
    private var isCornerActivityActive: Bool {
        if case .resting = cornerPlayState { return false }
        return true
    }

    // Typing input-box avoidance state
    private var typingAvoidanceZone: TypingAvoidanceZone? = nil
    private var typingAvoidanceAnchor: CGPoint? = nil
    private var typingAvoidancePointerAnchor: CGPoint = .zero
    private var typingAvoidanceWatchingYaw: Double = CatStateMachine.canonicalRestYaw
    private var typingAvoidanceIdleClock: Double = 0.0

    private var previousPose: CatPose = .neutralStanding()
    private var lastEvaluatedPose: CatPose = .neutralStanding()
    private var blendProgress: Double = 1.0
    private var activeBlendDuration: Double = 0.10

    private var activeOneShot: CatClip?
    private var isSystemBusy: Bool = false
    private var isRunningMode: Bool = false
    private var runMomentumHold: Double = 0.0
    private var runBankRoll: Double = 0.0
    private var currentChaseSpeed: Double = 0.0

    // Canonical perch & idle lifecycle state (ported from `controller.js` Z/G/X)
    private var perchState: PerchState = .settled
    private var orbitDesiredYaw: Double = CatStateMachine.canonicalRestYaw
    private var yawVelocity: Double = 0.0
    private var yawTurnSign: Double = 0.0
    private var prevGroundPos: (x: Double, z: Double)? = nil
    private var groundVelocity: (x: Double, z: Double) = (0, 0)
    private var smoothedGroundSpeed: Double = 0.0
    private var feet: [FootTrack?] = [nil, nil, nil, nil]
    private var lastFootScalePPU: Double = 34.0
    private var tailTurnLagX: Double = 0.0
    private var tailTurnLagV: Double = 0.0
    private var gazeHeadYaw: Double = 0.0
    private var gazeEyeX: Double = 0.0
    private var gazeEyeY: Double = 0.0
    private var gazeWeight: Double = 1.0
    private var sleepAnchorPointer: CGPoint = .zero
    private var sitAnchorPointer: CGPoint = .zero
    private var standUpAnticTimer: Double = 0.0
    private var drowsySitFactor: Double = 0.0
    private var lieDownEyeCap: Double? = nil
    private var settlingToSleep: Bool {
        currentClip == .lieDown || currentClip == .loaf
    }

    // Pending click-on-arrival lunge when clicking while cat is far behind cursor
    private var pendingClick: PendingClick?

    // Fascinated laser head-tracking state
    private var fascinatedHeadYaw: Double = 0.0
    private var fascinatedHeadRoll: Double = 0.0
    private var fascinatedStillTimer: Double = 0.0
    private var fascinatedNoReverseTimer: Double = 0.0

    // Left-button drag tracking
    private var isLeftMouseDown: Bool = false
    private var leftDownPointer: CGPoint = .zero
    private var dragSpeed: Double = 0.0

    // Physics-based 3-stage 3D scroll roll state
    private var rollStage: RollStage = .inactive
    private var rollLandingBounce: Double = 0.0
    private var lastScrollWasPrecise: Bool = false
    private var scrollIdleTimer: Double = 0.0
    private var scrollSoundCooldown: Double = 0.0

    // Oscillation / shake detection state
    private var motionSamples: [MotionSample] = []
    private var shakeCooldown: Double = 0.0
    private var volumeMeowCooldown: Double = 0.0
    private var pendingCues: [CatSoundCue] = []

    public init(
        initialPosition: CGPoint = .zero,
        config: CatBehaviorConfig = CatBehaviorConfig(),
        followMode: CursorFollowMode = .onPointer,
        pixelsPerUnit: Double = 34.0,
        cornerAnchor: CGPoint? = nil,
        cornerEnvironment: CornerEnvironment? = nil,
        cornerSeed: UInt64? = nil
    ) {
        self.pointerPosition = initialPosition
        self.previousPointerPosition = initialPosition
        self.sleepAnchorPointer = initialPosition
        self.sitAnchorPointer = initialPosition
        self.followMode = followMode
        self.pixelsPerUnit = pixelsPerUnit
        self.config = config
        self.cornerEnvironment = cornerEnvironment
        let seedVal = cornerSeed ?? UInt64(bitPattern: Int64(Date().timeIntervalSinceReferenceDate * 1_000_000.0))
        self.cornerPRNG = CornerPRNG(seed: seedVal)
        let resolvedCorner = cornerAnchor ?? initialPosition
        self.cornerAnchor = resolvedCorner
        if followMode == .cornerRest {
            self.position = resolvedCorner
            self.targetPosition = resolvedCorner
            self.perchState = .settled
        } else {
            let aligned = Self.computeAlignedBodyCenter(
                pointer: initialPosition,
                clip: .idle,
                yaw: Self.canonicalRestYaw,
                followMode: followMode,
                pixelsPerUnit: pixelsPerUnit
            )
            self.position = aligned
            self.targetPosition = aligned
        }
        self.lastFootScalePPU = pixelsPerUnit
        self.prevGroundPos = screenPosToGroundRig(self.position)
    }

    // MARK: - External Event Inputs

    /// Updates the raw macOS pointer position along with current cursor mode, render scale,
    /// and optional bottom-right corner anchor used in `.cornerRest` mode.
    public func updatePointer(
        _ pointer: CGPoint,
        followMode: CursorFollowMode = .onPointer,
        pixelsPerUnit: Double = 34.0,
        cornerAnchor: CGPoint? = nil
    ) {
        let previousMode = self.followMode
        self.pointerPosition = pointer
        self.followMode = followMode
        self.pixelsPerUnit = pixelsPerUnit
        if let cornerAnchor {
            self.cornerAnchor = cornerAnchor
        }
        if previousMode != followMode {
            handleFollowModeTransition(from: previousMode, to: followMode)
        }
    }

    /// Updates the desktop & Dock layout used for autonomous Dock hopping in `.cornerRest`.
    public func updateCornerEnvironment(_ environment: CornerEnvironment?) {
        self.cornerEnvironment = environment
    }

    /// Manually launches a specific corner-rest activity (e.g. from the Menu Bar quick-play buttons).
    /// Returns `true` if the requested activity started; falls back to an in-place playful jump
    /// when `.dockHopping` is requested without a visible Dock.
    @discardableResult
    public func triggerCornerActivity(_ kind: CornerActivityKind) -> Bool {
        guard isCornerRestMode else { return false }
        clearTypingAvoidance()
        isFascinatedTracking = false
        isPouncing = false
        isAutonomousCornerWake = false
        cornerRecallTrackTime = 0
        pendingCornerRecallActivation = false
        pendingCornerRecallPounce = false
        isDrowsySitting = false
        drowsySitFactor = 0
        cornerWantsNap = false
        activeOneShot = nil
        stopRollImmediately()

        if kind == .resting {
            cancelCornerActivity()
            return true
        }

        let started = startCornerActivity(kind, isManual: true)
        if !started && kind == .dockHopping {
            // Dock is hidden/unavailable: offer a cute in-place hop as immediate feedback
            activeJumpPeakHeight = 44.0
            triggerOneShot(.jump, interruptible: true, blendDuration: 0.06)
        }
        return started
    }

    /// Convenience alias keeping compatibility with simpler callers/tests.
    public func updatePointerTarget(_ newTarget: CGPoint) {
        updatePointer(
            newTarget,
            followMode: followMode,
            pixelsPerUnit: pixelsPerUnit,
            cornerAnchor: cornerAnchor
        )
    }

    public func handleLeftClick(at point: CGPoint? = nil, clickCount: Int = 1) {
        if let point { pointerPosition = point }
        clearTypingAvoidance()
        if !isCornerRestMode {
            isLeftMouseDown = true
            leftDownPointer = pointerPosition
            isDragging = false
        }
        if config.reactToLaoWu && clickCount == 2 {
            reactToLaoWu()
            return
        }
        if isCornerRestMode {
            if isPointerNearCornerCat(pointerPosition) {
                triggerCornerInPlaceTap(clip: .leftPaw, intensity: 0.72)
            }
            return
        }
        triggerClickAction(clip: .leftPaw, intensity: 0.72)
    }

    public func handleLeftDrag(to point: CGPoint) {
        pointerPosition = point
        clearTypingAvoidance()
        if isCornerRestMode {
            return
        }
        idleDuration = 0
        isDrowsySitting = false
        isFascinatedTracking = false
        isPouncing = false
        pendingClick = nil
        perchState = .none

        if !isLeftMouseDown {
            isLeftMouseDown = true
            leftDownPointer = point
        }

        let dragDist = hypot(Double(point.x - leftDownPointer.x), Double(point.y - leftDownPointer.y))
        if !isDragging && dragDist >= 6.0 {
            isDragging = true
            activeOneShot = nil
            stopRollImmediately()
            switchClip(to: .drag, blendDuration: 0.06)
        }
    }

    public func handleLeftUp() {
        isLeftMouseDown = false
        if isDragging {
            isDragging = false
            dragSpeed = 0
            perchState = .none
            if currentClip == .drag {
                switchClip(to: .idle)
            }
        }
    }

    private func reactToLaoWu() {
        guard !isDragging, activeOneShot != .laoWu,
              !isCornerRestMode || isPointerNearCornerCat(pointerPosition) else { return }
        triggerManualClip(.laoWu)
    }

    public func handleRightClick(at point: CGPoint? = nil) {
        if let point { pointerPosition = point }
        clearTypingAvoidance()
        if config.reactToLaoWu {
            reactToLaoWu()
            return
        }
        if isCornerRestMode {
            if isPointerNearCornerCat(pointerPosition) {
                triggerCornerInPlaceTap(clip: .rightPaw, intensity: 0.88)
            }
            return
        }
        triggerClickAction(clip: .rightPaw, intensity: 0.88)
    }

    public func handleMiddleClick() {
        clearTypingAvoidance()
        if isCornerRestMode {
            if isPointerNearCornerCat(pointerPosition) {
                triggerCornerInPlaceTap(clip: .bothPaws, intensity: 1.0)
            }
            return
        }
        triggerClickAction(clip: .bothPaws, intensity: 1.0)
    }

    /// Reports a focused typing input-box or caret exclusion zone so the cat politely steps aside
    /// instead of covering what the user is typing.
    public func handleTypingAvoidance(_ zone: TypingAvoidanceZone) {
        guard config.avoidTypingInput else {
            clearTypingAvoidance()
            return
        }
        guard !isDragging else { return }

        typingAvoidanceZone = zone
        typingAvoidancePointerAnchor = pointerPosition
        typingAvoidanceIdleClock = 0.0

        let desiredNormal: CGPoint = isCornerRestMode
            ? cornerAnchor
            : canonicalPerchCenter(for: pointerPosition)

        guard let safeAnchor = TypingAvoidanceGeometry.computeSafeAvoidanceAnchor(
            desiredCenter: desiredNormal,
            currentPosition: position,
            currentAvoidanceAnchor: isAvoidingTypingInput ? typingAvoidanceAnchor : nil,
            exclusionRect: zone.exclusionRect,
            screenVisibleFrame: zone.screenVisibleFrame,
            pixelsPerUnit: pixelsPerUnit
        ) else {
            if isAvoidingTypingInput {
                clearTypingAvoidance()
            }
            return
        }

        let anchorChanged = typingAvoidanceAnchor.map {
            hypot(Double($0.x - safeAnchor.x), Double($0.y - safeAnchor.y)) > 2.0
        } ?? true

        let enteringAvoidance = !isAvoidingTypingInput
        typingAvoidanceAnchor = safeAnchor
        typingAvoidanceWatchingYaw = TypingAvoidanceGeometry.watchingYaw(from: safeAnchor, toward: zone.focusPoint)
        isAvoidingTypingInput = true

        if settlingToSleep {
            // The typing clock just restarted. Keep elapsed time at the perch
            // so a cat already beside the input goes directly back to sitting.
            activeOneShot = nil
            switchClip(to: .sit, blendDuration: 0.22)
        }
        if enteringAvoidance || anchorChanged {
            cancelCornerActivity()
            isFascinatedTracking = false
            isPouncing = false
            pendingClick = nil
            isAutonomousCornerWake = false
            cornerRecallTrackTime = 0.0
            pendingCornerRecallActivation = false
            pendingCornerRecallPounce = false
            stopRollImmediately()
            motionSamples.removeAll(keepingCapacity: true)

            let dist = hypot(Double(safeAnchor.x - position.x), Double(safeAnchor.y - position.y))
            if dist > 4.5 {
                perchState = .none
                idleDuration = 0.0
                cornerPhaseElapsed = 0.0
                isDrowsySitting = false
                drowsySitFactor = 0.0
                if currentClip == .sleep || activeOneShot != nil {
                    activeOneShot = nil
                }
                isRunningMode = dist >= 135.0
                runMomentumHold = isRunningMode ? 0.18 : 0.0
                switchClip(to: isRunningMode ? .run : .walk, blendDuration: 0.07)
            } else if enteringAvoidance {
                perchState = .walkingToPerch
                orbitDesiredYaw = yaw
                yawVelocity = 0.0
                idleDuration = 0.0
                isDrowsySitting = false
                drowsySitFactor = 0.0
                if currentClip == .sleep || settlingToSleep || activeOneShot == .wakeUp {
                    activeOneShot = nil
                    switchClip(to: .idle, blendDuration: 0.08)
                }
            }
        }
    }

    /// Exits active typing avoidance so the cat smoothly resumes normal cursor following or corner resting.
    public func clearTypingAvoidance() {
        let wasAvoiding = isAvoidingTypingInput
        isAvoidingTypingInput = false
        typingAvoidanceZone = nil
        typingAvoidanceAnchor = nil
        typingAvoidanceIdleClock = 0.0
        guard wasAvoiding else { return }

        perchState = .none
        idleDuration = 0.0
        cornerPhaseElapsed = 0.0
        isDrowsySitting = false
        drowsySitFactor = 0.0
        if currentClip == .sleep || settlingToSleep || activeOneShot == .wakeUp {
            activeOneShot = nil
            switchClip(to: .idle, blendDuration: 0.08)
        }
    }

    /// Feeds macOS trackpad (precise pixel) or stepped mouse-wheel deltas into smooth 3-stage 3D rolling.
    public func handleScroll(
        deltaX: Double,
        deltaY: Double,
        isPrecise: Bool = false,
        isMomentum: Bool = false
    ) {
        guard !isCornerRestMode else { return }
        guard config.reactToScroll else { return }
        guard !isDragging else { return }
        let primary = abs(deltaY) >= abs(deltaX) ? deltaY : deltaX
        let mag = abs(primary)
        guard mag > (isPrecise ? 0.45 : 0.08) else { return }

        clearTypingAvoidance()
        idleDuration = 0
        isDrowsySitting = false
        isFascinatedTracking = false
        isPouncing = false
        pendingClick = nil
        perchState = .none
        scrollIdleTimer = 0.0
        lastScrollWasPrecise = isPrecise

        if !isMomentum {
            if primary > 0 {
                targetYaw = 0.0
            } else {
                targetYaw = (yaw >= 0) ? 1.12 : -1.12
            }
        }

        if isPrecise {
            let deltaRad = primary * 0.054
            rollAngle += deltaRad
            let instVel = min(15.0, max(-15.0, deltaRad * 60.0))
            rollAngularVelocity = rollAngularVelocity * 0.45 + instVel * 0.55
        } else {
            let sign = primary >= 0 ? 1.0 : -1.0
            let stepImpulse = sign * min(12.5, max(6.8, mag * 3.4))
            rollAngularVelocity = min(15.5, max(-15.5, rollAngularVelocity * 0.45 + stepImpulse))
        }

        if activeOneShot != .spinAndFall && activeOneShot != .meow {
            activeOneShot = nil
            if rollStage == .inactive {
                rollStage = .rolling
                rollCurl = 0.0
                rollLandingBounce = 0.0
                if !isPrecise {
                    rollAngle = 0.0
                }
                switchClip(to: .roll)
            } else {
                rollStage = .rolling
                rollLandingBounce = 0.0
                if currentClip != .roll {
                    switchClip(to: .roll)
                }
            }
        }

        if scrollSoundCooldown <= 0 && !isMomentum {
            pendingCues.append(.rollWhoosh)
            scrollSoundCooldown = 0.55
        }
    }

    public func handleVolumeChange(volume: Float, muted: Bool) {
        guard config.reactToVolume else { return }
        if isCornerRestMode && isCornerActivityActive {
            cancelCornerActivity()
        }
        idleDuration = 0
        cornerPhaseElapsed = 0
        isAutonomousCornerWake = false
        isDrowsySitting = false
        isFascinatedTracking = false
        isPouncing = false
        pendingClick = nil
        if volumeMeowCooldown <= 0 {
            stopRollImmediately()
            if abs(Self.shortestAngleDelta(from: yaw, to: 0)) > 1.7 {
                targetYaw = yaw >= 0 ? 0.45 : -0.45
            }
            triggerOneShot(.meow, interruptible: true)
            let clamped = min(max(volume, 0.0), 1.0)
            let pitch: Float = muted ? 0.76 : (0.82 + clamped * 0.46)
            pendingCues.append(.meow(pitch: pitch))
            volumeMeowCooldown = 0.36
        }
    }

    public func setSystemBusy(_ busy: Bool) {
        isSystemBusy = busy
    }

    /// Manually triggers any clip (used by Menu Bar quick-action bar).
    public func triggerManualClip(_ clip: CatClip) {
        let wasSitting = (currentClip == .sit)
        let priorDrowsyFactor = wasSitting ? drowsySitFactor : 0.0
        cancelCornerActivity()
        idleDuration = 0
        cornerPhaseElapsed = 0
        isAutonomousCornerWake = false
        cornerRecallTrackTime = 0
        pendingCornerRecallActivation = false
        pendingCornerRecallPounce = false
        isDrowsySitting = false
        drowsySitFactor = 0.0
        isDragging = false
        isFascinatedTracking = false
        isPouncing = false
        pendingClick = nil
        stopRollImmediately()
        switch clip {
        case .laoWu:
            // A rapid second press can arrive before the previous tap has been rendered.
            pendingCues.removeAll {
                if case .pawTap = $0 { return true }
                return false
            }
            targetYaw = yaw < 0 ? Self.canonicalRestYaw : -Self.canonicalRestYaw
            triggerOneShot(.laoWu, interruptible: true, blendDuration: 0.08)
        case .meow:
            triggerOneShot(.meow, interruptible: true)
            pendingCues.append(.meow(pitch: 1.05))
        case .purrAndTurn:
            triggerOneShot(.purrAndTurn, interruptible: true)
            pendingCues.append(.purr)
        case .spinAndFall:
            triggerOneShot(.spinAndFall, interruptible: true)
            pendingCues.append(.spinDizzy)
        case .leftPaw:
            triggerOneShot(.leftPaw, interruptible: true, blendDuration: 0.035)
            pendingCues.append(.pawTap(intensity: 0.75))
        case .rightPaw:
            triggerOneShot(.rightPaw, interruptible: true, blendDuration: 0.035)
            pendingCues.append(.pawTap(intensity: 0.85))
        case .bothPaws:
            triggerOneShot(.bothPaws, interruptible: true, blendDuration: 0.035)
            pendingCues.append(.pawTap(intensity: 1.0))
        case .stretch:
            triggerOneShot(.stretch, interruptible: true)
            pendingCues.append(.wakeStretch)
        case .jump:
            activeJumpPeakHeight = 46.0
            activeJumpMirrored = false
            triggerOneShot(.jump, interruptible: true, blendDuration: 0.06)
        case .roll:
            rollStage = .rolling
            rollCurl = 0.0
            rollLandingBounce = 0.0
            scrollIdleTimer = 0
            lastScrollWasPrecise = false
            rollAngle = 0
            rollAngularVelocity = 10.5
            activeOneShot = nil
            switchClip(to: .roll)
            pendingCues.append(.rollWhoosh)
        case .loaf:
            sitAnchorPointer = pointerPosition
            triggerOneShot(.loaf, interruptible: true, blendDuration: 0.26)
        case .lieDown:
            enterLieDown(fromSitting: wasSitting, drowsyFactor: priorDrowsyFactor)
        case .sleep:
            activeOneShot = nil
            perchState = .settled
            idleDuration = isCornerRestMode ? 0.0 : 5.0
            cornerPhaseElapsed = 0.0
            sleepAnchorPointer = pointerPosition
            switchClip(to: .sleep)
        case .loading:
            activeOneShot = nil
            switchClip(to: .loading)
        case .drag:
            if isCornerRestMode {
                activeOneShot = nil
                switchClip(to: .idle)
            } else {
                isDragging = true
                activeOneShot = nil
                switchClip(to: .drag)
            }
        default:
            activeOneShot = clip.loops ? nil : clip
            switchClip(to: clip)
        }
    }

    // MARK: - Per-Frame Tick

    public func tick(dt rawDt: Double) -> CatFrameSnapshot {
        let dt = min(max(rawDt, 1.0 / 240.0), 0.05)
        clock += dt
        shakeCooldown = max(0, shakeCooldown - dt)
        volumeMeowCooldown = max(0, volumeMeowCooldown - dt)
        scrollSoundCooldown = max(0, scrollSoundCooldown - dt)
        runMomentumHold = max(0, runMomentumHold - dt)
        standUpAnticTimer = max(0, standUpAnticTimer - dt)
        if isCornerRestMode {
            // If host did not switch followMode after a previous recall pulse, clear stale pounce state cleanly.
            pendingCornerRecallPounce = false
            // If user turns off autonomous Dock play mid-activity, gently conclude autonomous roaming.
            if !config.cornerPlayEnabled && isCornerActivityActive && !isManualCornerActivity {
                cancelCornerActivity()
            }
        } else if isCornerActivityActive {
            cancelCornerActivity()
        }
        cornerDockGazeTarget = nil

        // Exit typing avoidance immediately if toggle was disabled or user moved the mouse intentionally (>= 18pt).
        if isAvoidingTypingInput {
            typingAvoidanceIdleClock += dt
            let typingPointerDrift = hypot(
                Double(pointerPosition.x - typingAvoidancePointerAnchor.x),
                Double(pointerPosition.y - typingAvoidancePointerAnchor.y)
            )
            if !config.avoidTypingInput || typingPointerDrift >= 18.0 {
                clearTypingAvoidance()
            }
        }

        // 1. Measure RAW pointer displacement & velocity
        let rawDx = Double(pointerPosition.x - previousPointerPosition.x)
        let rawDy = Double(pointerPosition.y - previousPointerPosition.y)
        let rawStepDist = hypot(rawDx, rawDy)
        let rawPointerSpeed = rawStepDist / dt
        previousPointerPosition = pointerPosition

        // Asymmetric deadzones: sleeping ignores tiny <=8.5pt desk bumps; sitting ignores <=3pt micro-noise!
        let isRestingAsleep = currentClip == .sleep && activeOneShot == nil && !isDragging && rollStage == .inactive
        let sleepDrift = hypot(Double(pointerPosition.x - sleepAnchorPointer.x), Double(pointerPosition.y - sleepAnchorPointer.y))
        let suppressedBySleepDeadzone = !isCornerRestMode && !isAvoidingTypingInput && isRestingAsleep && sleepDrift < 8.5

        let isRestingSitting = ((currentClip == .sit && activeOneShot == nil) || settlingToSleep) && !isDragging && rollStage == .inactive
        let sitDrift = hypot(Double(pointerPosition.x - sitAnchorPointer.x), Double(pointerPosition.y - sitAnchorPointer.y))
        let suppressedBySitDeadzone = !isCornerRestMode && !isAvoidingTypingInput && isRestingSitting && sitDrift < 3.0

        let effectivePointerSpeed = (isCornerRestMode || isAvoidingTypingInput || suppressedBySleepDeadzone || suppressedBySitDeadzone) ? 0.0 : rawPointerSpeed
        let effectiveStepDist = (isCornerRestMode || isAvoidingTypingInput || suppressedBySleepDeadzone || suppressedBySitDeadzone) ? 0.0 : rawStepDist

        let velRate = effectivePointerSpeed > smoothedPointerSpeed ? 22.0 : 8.5
        smoothedPointerSpeed += (effectivePointerSpeed - smoothedPointerSpeed) * (1.0 - exp(-velRate * dt))
        if smoothedPointerSpeed < 2.0 { smoothedPointerSpeed = 0 }

        // 2. Oscillation / teasing / shake detection on raw pointer history
        if isAvoidingTypingInput {
            motionSamples.removeAll(keepingCapacity: true)
            isFascinatedTracking = false
        } else if isCornerRestMode {
            if !isDragging && rollStage == .inactive {
                recordMotionSample(position: pointerPosition, speed: rawPointerSpeed)
                analyzeCornerMotion(dt: dt, rawPointerSpeed: rawPointerSpeed)
            } else {
                motionSamples.removeAll(keepingCapacity: true)
                isFascinatedTracking = false
                cornerRecallTrackTime = 0.0
            }
        } else if !isDragging && !suppressedBySleepDeadzone && rollStage == .inactive {
            recordMotionSample(position: pointerPosition, speed: rawPointerSpeed)
            analyzeOscillationAndShake(dt: dt, rawPointerSpeed: rawPointerSpeed)
        } else {
            motionSamples.removeAll(keepingCapacity: true)
            if suppressedBySleepDeadzone {
                isFascinatedTracking = false
            }
        }

        // 3. Handle Sleep wake-up (gentle nudge-and-stop 8.5..26pt -> full open-eyes + deep stretch; >26pt -> immediate chase!)
        if !isCornerRestMode && !isAvoidingTypingInput {
            if isRestingAsleep && !suppressedBySleepDeadzone && sleepDrift >= 8.5 {
                idleDuration = 0
                isDrowsySitting = false
                perchState = .none
                if sleepDrift > 26.0 {
                    // Cursor moved far away: skip lazy stretch and jump directly into pursuit!
                    activeOneShot = nil
                    isRunningMode = smoothedPointerSpeed > 320.0 || sleepDrift > 65.0
                    runMomentumHold = isRunningMode ? 0.22 : 0.0
                    switchClip(to: isRunningMode ? .run : .walk, blendDuration: 0.06)
                } else {
                    // Gentle small nudge-and-stop (`e1a_s5_16px`, `e1c_s5_10px`): wake in place -> blissful play-bow stretch!
                    triggerOneShot(.wakeUp, interruptible: true, blendDuration: 0.08)
                    pendingCues.append(.wakeStretch)
                }
            }

            // If user keeps pulling the cursor away (>32pt) DURING the lazy wake-up stretch, abort stretch immediately into chase!
            if activeOneShot == .wakeUp {
                if sleepDrift > 32.0 {
                    activeOneShot = nil
                    perchState = .none
                    isRunningMode = smoothedPointerSpeed > 320.0 || sleepDrift > 68.0
                    runMomentumHold = isRunningMode ? 0.20 : 0.0
                    switchClip(to: isRunningMode ? .run : .walk, blendDuration: 0.07)
                }
            }

            // 4. Handle Sit micro-move perk-up (`d2_sit4px`, `d2_sit_start`): even a 4pt twitch springs cat onto all fours!
            if isRestingSitting && !suppressedBySitDeadzone && sitDrift >= 3.0 {
                activeOneShot = nil
                idleDuration = 0
                isDrowsySitting = false
                perchState = .none
                standUpAnticTimer = 0.16
                if rawPointerSpeed > 340.0 {
                    isRunningMode = true
                    runMomentumHold = 0.20
                    switchClip(to: .run, blendDuration: 0.06)
                } else if sitDrift >= 12.0 || rawPointerSpeed > 40.0 {
                    switchClip(to: .walk, blendDuration: 0.07)
                } else {
                    // Tiny 3..11pt twitch: stand up alertly with flaring tail, then settle again if nothing moves!
                    switchClip(to: .idle, blendDuration: 0.06)
                }
            }
        }

        // 5. Advance 3-stage 3D Scroll Roll
        let isRollActive = (rollStage != .inactive)
        if isRollActive {
            advanceScrollRoll(dt: dt)
        }
        let isRollingNow = (rollStage != .inactive)

        // 6. Determine movement intent & perch state
        let isPointerActivelyMoving = !isCornerRestMode && !isAvoidingTypingInput && (effectivePointerSpeed > 22.0 || smoothedPointerSpeed > 24.0 || effectiveStepDist > 1.5)
        if isPointerActivelyMoving && activeOneShot != .wakeUp && !isFascinatedTracking {
            perchState = .none
            idleDuration = 0
            isDrowsySitting = false
        }

        // Keep foot world-coordinates coherent if render scale changed
        if abs(pixelsPerUnit - lastFootScalePPU) > 0.1 {
            resetFootTrackers()
            lastFootScalePPU = pixelsPerUnit
            if isAvoidingTypingInput, let zone = typingAvoidanceZone {
                let desiredNormal = isCornerRestMode ? cornerAnchor : canonicalPerchCenter(for: pointerPosition)
                if let updatedAnchor = TypingAvoidanceGeometry.computeSafeAvoidanceAnchor(
                    desiredCenter: desiredNormal,
                    currentPosition: position,
                    currentAvoidanceAnchor: typingAvoidanceAnchor,
                    exclusionRect: zone.exclusionRect,
                    screenVisibleFrame: zone.screenVisibleFrame,
                    pixelsPerUnit: pixelsPerUnit
                ) {
                    typingAvoidanceAnchor = updatedAnchor
                    typingAvoidanceWatchingYaw = TypingAvoidanceGeometry.watchingYaw(from: updatedAnchor, toward: zone.focusPoint)
                }
            }
        }

        // 7. Compute desired yaw & body position across modes:
        //    (a) Fascinated Head-Tracking (planted in place, head swivels tracking dot!)
        //    (b) Pending Far-Click Lunge (high-speed dash to dot, firing slap on arrival!)
        //    (c) Ground-Plane 3D Orbit to Canonical Perch (`Z` + `G()` from `controller.js`:
        //        orbits smoothly around the cursor dot at fixed paw reach while facing it,
        //        stepping paw-by-paw via `X()` until perched upper-right!)
        //    (d) Normal velocity-clamped elastic chase / action-pinned click & drag
        let prevYaw = yaw
        let prevGround = prevGroundPos ?? screenPosToGroundRig(position)
        let scaleFactor = Double(pixelsPerUnit / 34.0)
        let activeClickPin = isDragging || activeOneShot == .leftPaw || activeOneShot == .rightPaw || activeOneShot == .bothPaws
        var useCriticallyDampedYaw = false

        if isAvoidingTypingInput, let avoidAnchor = typingAvoidanceAnchor {
            targetPosition = avoidAnchor
            fascinatedHeadYaw *= exp(-14.0 * dt)
            fascinatedHeadRoll *= exp(-14.0 * dt)

            let avoidDx = Double(avoidAnchor.x - position.x)
            let avoidDy = Double(avoidAnchor.y - position.y)
            let avoidDist = hypot(avoidDx, avoidDy)
            let desiredWatchYaw = typingAvoidanceWatchingYaw

            if perchState == .walkingToPerch && !isRollingNow && activeOneShot == nil {
                currentChaseSpeed = 0
                useCriticallyDampedYaw = true

                let orbitAngularSpeed = 95.0 / CatRigSpec.pawReachRigUnits
                let rem = Self.shortestAngleDelta(from: orbitDesiredYaw, to: desiredWatchYaw)
                let maxStep = orbitAngularSpeed * dt
                if abs(rem) <= maxStep {
                    orbitDesiredYaw = desiredWatchYaw
                } else {
                    orbitDesiredYaw = Self.wrapAngle(orbitDesiredYaw + (rem >= 0 ? maxStep : -maxStep))
                }
                targetYaw = orbitDesiredYaw
                advanceYawCriticallyDamped(toward: targetYaw, dt: dt)

                if avoidDist > 0.2 {
                    let alpha = 1.0 - exp(-14.0 * dt)
                    position = CGPoint(
                        x: position.x + CGFloat(avoidDx * alpha),
                        y: position.y + CGFloat(avoidDy * alpha)
                    )
                } else {
                    position = avoidAnchor
                }

                let yawErr = abs(Self.shortestAngleDelta(from: yaw, to: desiredWatchYaw))
                if yawErr < 0.035 && avoidDist < 2.2 {
                    perchState = .settled
                    position = avoidAnchor
                    targetYaw = desiredWatchYaw
                    orbitDesiredYaw = desiredWatchYaw
                    idleDuration = max(idleDuration, 0.50)
                }
            } else if perchState == .settled && avoidDist <= 85.0 {
                currentChaseSpeed = 0
                if !isRollingNow && activeOneShot != .meow {
                    targetYaw = desiredWatchYaw
                }
                if avoidDist < 0.35 {
                    position = avoidAnchor
                } else {
                    let alpha = 1.0 - exp(-12.0 * dt)
                    position = CGPoint(
                        x: position.x + CGFloat(avoidDx * alpha),
                        y: position.y + CGFloat(avoidDy * alpha)
                    )
                }
            } else if avoidDist < 0.35 {
                position = avoidAnchor
                currentChaseSpeed = 0
                if perchState == .settled && !isRollingNow && activeOneShot != .meow {
                    targetYaw = desiredWatchYaw
                }
            } else if activeOneShot == nil && !isRollingNow {
                if avoidDist > 4.5 {
                    perchState = .none
                    idleDuration = 0
                    isDrowsySitting = false
                    if currentClip == .sleep || settlingToSleep {
                        activeOneShot = nil
                    }
                    targetYaw = atan2(avoidDx, -avoidDy)
                }
                let maxSpeed: Double
                if isRunningMode {
                    maxSpeed = max(680.0, min(980.0, 520.0 + avoidDist * 2.2)) * scaleFactor
                } else {
                    maxSpeed = max(250.0, min(420.0, 170.0 + avoidDist * 4.5)) * scaleFactor
                }
                let arrivalGain = isRunningMode ? 11.5 : 10.5
                let desiredSpeed = min(maxSpeed, avoidDist * arrivalGain)
                let accelRate = desiredSpeed > currentChaseSpeed ? 18.0 : 22.0
                currentChaseSpeed += (desiredSpeed - currentChaseSpeed) * (1.0 - exp(-accelRate * dt))
                let step = min(avoidDist, currentChaseSpeed * dt)
                position = CGPoint(
                    x: position.x + CGFloat((avoidDx / avoidDist) * step),
                    y: position.y + CGFloat((avoidDy / avoidDist) * step)
                )
            } else {
                currentChaseSpeed = 0
            }
        } else if isCornerRestMode {
            targetPosition = cornerAnchor

            let cornerDx = Double(cornerAnchor.x - position.x)
            let cornerDy = Double(cornerAnchor.y - position.y)
            let cornerDist = hypot(cornerDx, cornerDy)

            if isFascinatedTracking {
                // Reused fascinated head-tracking planted right in the bottom-right corner:
                // orient front-3/4 toward viewer and swivel head left-right tracking the wave!
                currentChaseSpeed *= exp(-22.0 * dt)
                if cornerDist > 0.35 && cornerDist <= 85.0 {
                    let alpha = 1.0 - exp(-10.0 * dt)
                    position = CGPoint(
                        x: position.x + CGFloat(cornerDx * alpha),
                        y: position.y + CGFloat(cornerDy * alpha)
                    )
                }
                targetYaw = -0.28
                let axisDelta = cornerWaveUsesVerticalAxis
                    ? (Double(pointerPosition.y) - cornerWaveCenterY)
                    : (Double(pointerPosition.x) - cornerWaveCenterX)
                let normalized = axisDelta / max(70.0, cornerWaveHalfSpan)
                let desiredHeadYaw = min(0.95, max(-0.95, atan(normalized * 1.45) * 0.92))
                fascinatedHeadYaw += (desiredHeadYaw - fascinatedHeadYaw) * (1.0 - exp(-24.0 * dt))
                let desiredRoll = min(0.14, max(-0.14, -desiredHeadYaw * 0.14))
                fascinatedHeadRoll += (desiredRoll - fascinatedHeadRoll) * (1.0 - exp(-18.0 * dt))
            } else if isCornerActivityActive && activeOneShot == nil && !isRollingNow {
                fascinatedHeadYaw *= exp(-14.0 * dt)
                fascinatedHeadRoll *= exp(-14.0 * dt)
                advanceCornerActivity(dt: dt, scaleFactor: scaleFactor)
            } else if perchState == .walkingToPerch && !isRollingNow && activeOneShot == nil {
                fascinatedHeadYaw *= exp(-14.0 * dt)
                fascinatedHeadRoll *= exp(-14.0 * dt)
                // Arrived at bottom-right corner: pivot smoothly in place to `-π/4`
                // facing inward toward the desktop while stepping paws cleanly via IK.
                currentChaseSpeed = 0
                useCriticallyDampedYaw = true

                let orbitAngularSpeed = 95.0 / CatRigSpec.pawReachRigUnits
                let rem = Self.shortestAngleDelta(from: orbitDesiredYaw, to: Self.canonicalRestYaw)
                let maxStep = orbitAngularSpeed * dt
                if abs(rem) <= maxStep {
                    orbitDesiredYaw = Self.canonicalRestYaw
                } else {
                    orbitDesiredYaw = Self.wrapAngle(orbitDesiredYaw + (rem >= 0 ? maxStep : -maxStep))
                }
                targetYaw = orbitDesiredYaw
                advanceYawCriticallyDamped(toward: targetYaw, dt: dt)

                if cornerDist > 0.2 {
                    let alpha = 1.0 - exp(-14.0 * dt)
                    position = CGPoint(
                        x: position.x + CGFloat(cornerDx * alpha),
                        y: position.y + CGFloat(cornerDy * alpha)
                    )
                } else {
                    position = cornerAnchor
                }

                let yawErr = abs(Self.shortestAngleDelta(from: yaw, to: Self.canonicalRestYaw))
                if yawErr < 0.035 && cornerDist < 2.2 {
                    perchState = .settled
                    position = cornerAnchor
                    targetYaw = Self.canonicalRestYaw
                    orbitDesiredYaw = Self.canonicalRestYaw
                    idleDuration = max(idleDuration, 0.50)
                    cornerPhaseElapsed = 0.0
                }
            } else if perchState == .settled && cornerDist <= 85.0 {
                fascinatedHeadYaw *= exp(-14.0 * dt)
                fascinatedHeadRoll *= exp(-14.0 * dt)
                // Already resting in the corner: smoothly track minor anchor changes
                // (e.g. Size slider or Dock visibility) without waking from sleep.
                currentChaseSpeed = 0
                if !isRollingNow && activeOneShot != .meow {
                    targetYaw = Self.canonicalRestYaw
                }
                if cornerDist < 0.35 {
                    position = cornerAnchor
                } else {
                    let alpha = 1.0 - exp(-12.0 * dt)
                    position = CGPoint(
                        x: position.x + CGFloat(cornerDx * alpha),
                        y: position.y + CGFloat(cornerDy * alpha)
                    )
                }
            } else if cornerDist < 0.35 {
                fascinatedHeadYaw *= exp(-14.0 * dt)
                fascinatedHeadRoll *= exp(-14.0 * dt)
                position = cornerAnchor
                currentChaseSpeed = 0
                if perchState == .settled && !isRollingNow && activeOneShot != .meow {
                    targetYaw = Self.canonicalRestYaw
                }
            } else if activeOneShot == nil && !isRollingNow {
                fascinatedHeadYaw *= exp(-14.0 * dt)
                fascinatedHeadRoll *= exp(-14.0 * dt)
                // Smoothly walk or trot over to the bottom-right corner anchor.
                if cornerDist > 4.5 {
                    perchState = .none
                    idleDuration = 0
                    cornerPhaseElapsed = 0
                    isDrowsySitting = false
                    if currentClip == .sleep || settlingToSleep {
                        activeOneShot = nil
                    }
                    targetYaw = atan2(cornerDx, -cornerDy)
                }
                let maxSpeed: Double
                if isRunningMode {
                    maxSpeed = max(680.0, min(980.0, 520.0 + cornerDist * 2.2)) * scaleFactor
                } else {
                    maxSpeed = max(230.0, min(370.0, 150.0 + cornerDist * 4.5)) * scaleFactor
                }
                let arrivalGain = isRunningMode ? 11.5 : 10.5
                let desiredSpeed = min(maxSpeed, cornerDist * arrivalGain)
                let accelRate = desiredSpeed > currentChaseSpeed ? 18.0 : 22.0
                currentChaseSpeed += (desiredSpeed - currentChaseSpeed) * (1.0 - exp(-accelRate * dt))
                let step = min(cornerDist, currentChaseSpeed * dt)
                position = CGPoint(
                    x: position.x + CGFloat((cornerDx / cornerDist) * step),
                    y: position.y + CGFloat((cornerDy / cornerDist) * step)
                )
            } else {
                fascinatedHeadYaw *= exp(-14.0 * dt)
                fascinatedHeadRoll *= exp(-14.0 * dt)
                currentChaseSpeed = 0
            }
        } else if let pending = pendingClick {
            // Sprint straight toward the dot to execute the click right on top of it (`e3_farclick`)!
            let clickAnchorCenter = Self.computeAlignedBodyCenter(
                pointer: pointerPosition,
                clip: pending.clip,
                yaw: yaw,
                followMode: followMode,
                pixelsPerUnit: pixelsPerUnit
            )
            let dx = Double(clickAnchorCenter.x - position.x)
            let dy = Double(clickAnchorCenter.y - position.y)
            let dist = hypot(dx, dy)
            if dist > 2.0 {
                targetYaw = atan2(dx, -dy)
            }
            let lungeSpeed = max(920.0, min(1650.0, dist * 16.0))
            let step = min(dist, lungeSpeed * dt)
            if dist > 0.1 {
                position = CGPoint(
                    x: position.x + CGFloat((dx / dist) * step),
                    y: position.y + CGFloat((dy / dist) * step)
                )
            }
            targetPosition = clickAnchorCenter
            let updatedElapsed = pending.elapsed + dt
            let remaining = hypot(Double(clickAnchorCenter.x - position.x), Double(clickAnchorCenter.y - position.y))
            if remaining <= 22.0 || updatedElapsed >= 0.26 {
                pendingClick = nil
                position = clickAnchorCenter
                triggerOneShot(pending.clip, interruptible: true, blendDuration: 0.03)
                pendingCues.append(.pawTap(intensity: pending.tapIntensity))
            } else {
                pendingClick = PendingClick(clip: pending.clip, tapIntensity: pending.tapIntensity, elapsed: updatedElapsed)
                isRunningMode = true
                if currentClip != .run {
                    switchClip(to: .run, blendDuration: 0.05)
                }
            }
        } else if isFascinatedTracking {
            // Planted in place! Brake body velocity smoothly to 0 and swivel HEAD to track cursor!
            currentChaseSpeed *= exp(-22.0 * dt)
            targetPosition = position
            let toCursorX = Double(pointerPosition.x - position.x)
            let toCursorY = Double(pointerPosition.y - position.y)
            let toCursorDist = hypot(toCursorX, toCursorY)
            if toCursorDist > 6.0 {
                let cursorBearing = atan2(toCursorX, -toCursorY)
                let relYaw = Self.shortestAngleDelta(from: yaw, to: cursorBearing)
                let clampedHead = min(0.95, max(-0.95, relYaw))
                fascinatedHeadYaw += (clampedHead - fascinatedHeadYaw) * (1.0 - exp(-24.0 * dt))
                let desiredRoll = min(0.14, max(-0.14, -relYaw * 0.14))
                fascinatedHeadRoll += (desiredRoll - fascinatedHeadRoll) * (1.0 - exp(-18.0 * dt))
                // Gentle body yaw assist only if cursor swings behind our neck limits
                if abs(relYaw) > 1.12 {
                    targetYaw = Self.wrapAngle(yaw + (relYaw > 0 ? 0.35 : -0.35))
                } else {
                    targetYaw = yaw
                }
            }
        } else if perchState == .walkingToPerch && !activeClickPin && !isRollingNow && activeOneShot == nil {
            // Exact `controller.js` `Z` + `G()` ground-plane orbit around cursor dot:
            // Angular speed `95 / reach` (~2.27 rad/s), keeping gaze & paws aimed at the cursor
            // on the true 3D ground ellipse while `X()` steps each paw cleanly one by one!
            fascinatedHeadYaw *= exp(-14.0 * dt)
            fascinatedHeadRoll *= exp(-14.0 * dt)
            currentChaseSpeed = 0
            useCriticallyDampedYaw = true

            let orbitAngularSpeed = 95.0 / CatRigSpec.pawReachRigUnits
            let rem = Self.shortestAngleDelta(from: orbitDesiredYaw, to: Self.canonicalRestYaw)
            let maxStep = orbitAngularSpeed * dt
            if abs(rem) <= maxStep {
                orbitDesiredYaw = Self.canonicalRestYaw
            } else {
                orbitDesiredYaw = Self.wrapAngle(orbitDesiredYaw + (rem >= 0 ? maxStep : -maxStep))
            }
            targetYaw = orbitDesiredYaw

            // Advance yaw using the exact critically damped spring (`turn = 21, turnMax = 17`)
            advanceYawCriticallyDamped(toward: targetYaw, dt: dt)

            let ptrG = pointerToGroundRig(pointerPosition)
            let curG = screenPosToGroundRig(position)
            let goalX = ptrG.x - CatRigSpec.pawReachRigUnits * sin(yaw)
            let goalZ = ptrG.z - CatRigSpec.pawReachRigUnits * cos(yaw)
            let dx = goalX - curG.x
            let dz = goalZ - curG.z
            let dist = hypot(dx, dz)
            let moveFrac = dist > 1e-6 ? min(1.0, (700.0 * dt) / dist) : 1.0
            let nextX = curG.x + dx * moveFrac
            let nextZ = curG.z + dz * moveFrac
            position = groundRigToScreenPos(nextX, nextZ)

            let perchPos = canonicalPerchCenter(for: pointerPosition)
            targetPosition = perchPos
            let yawErr = abs(Self.shortestAngleDelta(from: yaw, to: Self.canonicalRestYaw))
            let perchDist = hypot(Double(perchPos.x - position.x), Double(perchPos.y - position.y))
            if yawErr < 0.035 && perchDist < 2.2 {
                perchState = .settled
                targetYaw = Self.canonicalRestYaw
                orbitDesiredYaw = Self.canonicalRestYaw
                // Leave ~0.5s calm upright settling before blending smoothly into Sit
                idleDuration = max(idleDuration, 0.50)
            }
        } else {
            // Decay any leftover head-track offsets smoothly back to 0
            fascinatedHeadYaw *= exp(-14.0 * dt)
            fascinatedHeadRoll *= exp(-14.0 * dt)

            // Update facing yaw from travel direction when moving
            if !suppressedBySleepDeadzone && !suppressedBySitDeadzone && activeOneShot != .wakeUp && activeOneShot != .laoWu {
                if effectiveStepDist > 1.2 {
                    targetYaw = atan2(rawDx, -rawDy)
                } else if perchState == .settled {
                    targetYaw = Self.canonicalRestYaw
                } else {
                    let ptrG = pointerToGroundRig(pointerPosition)
                    let curG = screenPosToGroundRig(position)
                    let toPtrX = ptrG.x - curG.x
                    let toPtrZ = ptrG.z - curG.z
                    if hypot(toPtrX, toPtrZ) > CatRigSpec.pawReachRigUnits * 0.45 && !isRollingNow {
                        targetYaw = atan2(toPtrX, toPtrZ)
                    }
                }
            }

            // Always align anchor to CURRENT `yaw` (never jump directly to `canonicalRestYaw`)
            targetPosition = Self.computeAlignedBodyCenter(
                pointer: pointerPosition,
                clip: currentClip,
                yaw: yaw,
                followMode: followMode,
                pixelsPerUnit: pixelsPerUnit
            )

            // Freeze body position during sleep deadzone or in-place wake-up stretch
            if !suppressedBySleepDeadzone && activeOneShot != .wakeUp {
                let bodyDx = Double(targetPosition.x - position.x)
                let bodyDy = Double(targetPosition.y - position.y)
                let bodyDist = hypot(bodyDx, bodyDy)

                if activeClickPin {
                    // Razor-tight pinning on clicks & drags so paw strikes & clutches stay dead-center on dot!
                    let alpha = 1.0 - exp(-42.0 * dt)
                    if bodyDist < 0.2 {
                        position = targetPosition
                    } else {
                        position = CGPoint(
                            x: position.x + CGFloat(bodyDx * alpha),
                            y: position.y + CGFloat(bodyDy * alpha)
                        )
                    }
                    currentChaseSpeed = 0
                } else if bodyDist < 0.35 {
                    position = targetPosition
                    currentChaseSpeed = 0
                    if isPouncing { isPouncing = false }
                } else {
                    // Velocity-clamped elastic chase physics (genuinely runs across screen to catch up!)
                    let maxSpeed: Double
                    if isPouncing {
                        maxSpeed = 1080.0 * scaleFactor
                    } else if isRunningMode {
                        maxSpeed = max(680.0, min(980.0, 520.0 + bodyDist * 2.2)) * scaleFactor
                    } else {
                        maxSpeed = max(230.0, min(370.0, 150.0 + bodyDist * 4.5)) * scaleFactor
                    }
                    let arrivalGain = (isRunningMode || isPouncing) ? 11.5 : 10.5
                    let desiredSpeed = min(maxSpeed, bodyDist * arrivalGain)
                    let accelRate = desiredSpeed > currentChaseSpeed ? 18.0 : 22.0
                    currentChaseSpeed += (desiredSpeed - currentChaseSpeed) * (1.0 - exp(-accelRate * dt))
                    let step = min(bodyDist, currentChaseSpeed * dt)
                    position = CGPoint(
                        x: position.x + CGFloat((bodyDx / bodyDist) * step),
                        y: position.y + CGFloat((bodyDy / bodyDist) * step)
                    )
                    if isPouncing && (bodyDist - step) < 12.0 {
                        isPouncing = false
                    }
                }
            }
        }

        // Smooth 360° yaw tracking (skip when critically damped orbit already integrated yaw)
        if !useCriticallyDampedYaw {
            let yawDelta = Self.shortestAngleDelta(from: yaw, to: targetYaw)
            let yawRateGain: Double = isDragging ? 13.0 : (isFascinatedTracking ? 4.5 : 15.0)
            yaw = Self.wrapAngle(yaw + yawDelta * (1.0 - exp(-yawRateGain * dt)))
            yawVelocity = Self.shortestAngleDelta(from: prevYaw, to: yaw) / dt
        }
        let instantYawRate = Self.shortestAngleDelta(from: prevYaw, to: yaw) / dt

        // Measure 3D ground-plane velocity for foot-pinning & body-inertia follow-through
        let curGround = screenPosToGroundRig(position)
        let gxVel = (curGround.x - prevGround.x) / dt
        let gzVel = (curGround.z - prevGround.z) / dt
        // Guard against discontinuous teleport jumps
        if hypot(curGround.x - prevGround.x, curGround.z - prevGround.z) > 180.0 {
            resetFootTrackers()
            groundVelocity = (0, 0)
        } else {
            groundVelocity = (gxVel, gzVel)
        }
        prevGroundPos = curGround
        let cYaw = cos(yaw), sYaw = sin(yaw)
        let fwdVel = groundVelocity.x * sYaw + groundVelocity.z * cYaw
        let latVel = groundVelocity.x * cYaw - groundVelocity.z * sYaw
        let instSpeed = hypot(fwdVel, 0.45 * latVel)
        smoothedGroundSpeed += (instSpeed - smoothedGroundSpeed) * (1.0 - exp(-dt / 0.045))

        // 8. Recompute body distance & locomotion / perch / idle state arbitration
        let bodyDistAfterStep = hypot(Double(targetPosition.x - position.x), Double(targetPosition.y - position.y))
        let isChasing: Bool
        if isAvoidingTypingInput {
            isChasing = perchState != .settled && perchState != .walkingToPerch && activeOneShot == nil && !isRollingNow && bodyDistAfterStep > 4.2
        } else if isCornerRestMode {
            isChasing = !isCornerActivityActive && !isFascinatedTracking && perchState != .settled && perchState != .walkingToPerch && activeOneShot == nil && !isRollingNow && bodyDistAfterStep > 4.2
        } else {
            isChasing = !suppressedBySleepDeadzone && !suppressedBySitDeadzone && !isFascinatedTracking && perchState != .walkingToPerch && (
                isPointerActivelyMoving || bodyDistAfterStep > 4.2 || isPouncing
            )
        }

        if isDragging {
            dragSpeed += (rawPointerSpeed - dragSpeed) * (1.0 - exp(-14.0 * dt))
        }

        // Walk vs Run hysteresis
        if isChasing && !isDragging && !isRollingNow && perchState != .walkingToPerch {
            if isPouncing {
                isRunningMode = true
            } else if !isRunningMode && (smoothedPointerSpeed >= 340.0 || (!isAvoidingTypingInput && bodyDistAfterStep >= 48.0) || (isAvoidingTypingInput && bodyDistAfterStep >= 135.0)) {
                isRunningMode = true
                runMomentumHold = 0.22
            } else if isRunningMode && smoothedPointerSpeed < 185.0 && bodyDistAfterStep < 18.0 && runMomentumHold <= 0 {
                isRunningMode = false
            }
        } else if !isChasing && !isPouncing {
            if runMomentumHold <= 0 {
                isRunningMode = false
            }
        }

        // Motion-to-Still Perch state machine (`dwell` -> `walkingToPerch` -> `settled`)
        // Mirrors `controller.js`: wait `faceAfter` (~0.42s), then step smoothly around to upper-right!
        if !isChasing && !isCornerActivityActive && !isDragging && !isRollingNow && !isFascinatedTracking && pendingClick == nil && activeOneShot == nil && !isRestingAsleep {
            switch perchState {
            case .none:
                let perchPos: CGPoint
                let desiredRestYaw: Double
                if isAvoidingTypingInput, let avoidAnchor = typingAvoidanceAnchor {
                    perchPos = avoidAnchor
                    desiredRestYaw = typingAvoidanceWatchingYaw
                } else if isCornerRestMode {
                    perchPos = cornerAnchor
                    desiredRestYaw = Self.canonicalRestYaw
                } else {
                    perchPos = canonicalPerchCenter(for: pointerPosition)
                    desiredRestYaw = Self.canonicalRestYaw
                }
                let distToPerch = hypot(Double(perchPos.x - position.x), Double(perchPos.y - position.y))
                let yawErr = abs(Self.shortestAngleDelta(from: yaw, to: desiredRestYaw))
                if distToPerch < 4.5 && yawErr < 0.16 {
                    // Already facing the desired resting yaw: settle directly without unnecessary walk-around
                    perchState = .settled
                    targetYaw = desiredRestYaw
                    orbitDesiredYaw = desiredRestYaw
                    if isCornerRestMode {
                        cornerPhaseElapsed = 0.0
                    }
                } else {
                    perchState = .dwell(0.0)
                }
            case .dwell(let elapsed):
                let next = elapsed + dt
                let dwellDuration = isAvoidingTypingInput ? 0.14 : (isCornerRestMode ? 0.20 : 0.42)
                if next >= dwellDuration {
                    perchState = .walkingToPerch
                    orbitDesiredYaw = yaw
                    yawVelocity = 0
                } else {
                    perchState = .dwell(next)
                }
            case .walkingToPerch:
                break
            case .settled:
                idleDuration += dt
                if isCornerRestMode && !isAvoidingTypingInput {
                    cornerPhaseElapsed += dt
                }
            }
        } else if isRestingAsleep && perchState == .settled {
            idleDuration += dt
            if isCornerRestMode && !isAvoidingTypingInput {
                cornerPhaseElapsed += dt
            }
        }

        // Playback speed scaling
        let playbackRate: Double
        switch currentClip {
        case .walk:
            if perchState == .walkingToPerch {
                playbackRate = 1.0
            } else {
                playbackRate = min(1.55, max(0.75, max(smoothedPointerSpeed, currentChaseSpeed) / 210.0))
            }
        case .run:
            playbackRate = min(2.15, max(1.10, max(smoothedPointerSpeed, currentChaseSpeed) / 520.0))
        case .drag:
            playbackRate = rawStepDist > 0.35 ? min(2.0, max(0.75, dragSpeed / 260.0)) : 0.18
        default:
            playbackRate = 1.0
        }

        // During Dock ballistic jumps, `stepJumpMotion` drives `clipTime` directly to stay frame-locked to the arc.
        let isJumpPhaseLocked = isCornerRestMode && isCornerActivityActive && currentClip == .jump && activeOneShot == nil
        if !isJumpPhaseLocked {
            clipTime += dt * playbackRate
        }

        // Priority arbitration: Drag > PendingClick > One-Shot > Scroll Roll > Fascinated Watch > Perch Walk > Busy > Locomotion/Idle
        // Note: during `.walkingToPerch`, we report `.walk` (matching `controller.js` `Z ? "walk" : lA`)
        // while evaluating the calm upright `idle` pose driven by world-space IK foot-stepping (`X()`),
        // so the kitten genuinely steps paw-by-paw around the cursor to the upper-right!
        if isDragging {
            if currentClip != .drag { switchClip(to: .drag) }
        } else if pendingClick != nil {
            if currentClip != .run { switchClip(to: .run, blendDuration: 0.05) }
        } else if let oneShot = activeOneShot {
            if clipTime >= oneShot.duration {
                activeOneShot = nil
                if oneShot == .lieDown {
                    triggerOneShot(.loaf, interruptible: true, blendDuration: 0.06)
                } else if oneShot == .loaf {
                    perchState = .settled
                    sleepAnchorPointer = pointerPosition
                    cornerPhaseElapsed = 0.0
                    switchClip(to: .sleep)
                } else if oneShot == .wakeUp {
                    if isCornerRestMode {
                        perchState = .settled
                        idleDuration = 0.0
                        cornerPhaseElapsed = 0.0
                        cornerWantsNap = false
                        cornerNextActivityDelay = cornerPRNG.nextDouble(in: 3.6...5.4)
                        if isAutonomousCornerWake {
                            cornerCycleIndex += 1
                            isAutonomousCornerWake = false
                        }
                        selectLocomotionOrIdleClip(isMoving: false)
                    } else {
                        perchState = .none
                        selectLocomotionOrIdleClip(isMoving: isChasing)
                    }
                } else {
                    selectLocomotionOrIdleClip(isMoving: isChasing)
                }
            }
        } else if isRollingNow {
            if currentClip != .roll { switchClip(to: .roll) }
        } else if isFascinatedTracking {
            if currentClip != .idle { switchClip(to: .idle, blendDuration: 0.07) }
        } else if pendingCornerRecallActivation {
            if currentClip != .run { switchClip(to: .run, blendDuration: 0.05) }
        } else if isCornerRestMode && isCornerActivityActive && !isAvoidingTypingInput {
            // Active corner activity owns `currentClip` and `clipTime`
        } else if perchState == .walkingToPerch {
            if currentClip != .walk { switchClip(to: .walk, blendDuration: 0.14) }
        } else if isSystemBusy && !isChasing {
            if currentClip != .loading { switchClip(to: .loading, blendDuration: 0.30) }
        } else {
            selectLocomotionOrIdleClip(isMoving: isChasing)
        }

        // 9. Evaluate 3D pose & layer expressive micro-behaviors
        let progress: Double
        var rawPose: CatPose
        if currentClip == .roll && isRollingNow {
            let tau = .pi * 2.0
            let norm = (rollAngle / tau).truncatingRemainder(dividingBy: 1.0)
            progress = norm < 0 ? norm + 1.0 : norm
            rawPose = CatAnimations.evaluateRoll(
                angle: rollAngle,
                curl: rollCurl,
                landingBounce: rollLandingBounce
            )
        } else if currentClip == .jump {
            progress = min(max(clipTime / max(0.01, CatClip.jump.duration), 0.0), 1.0)
            rawPose = CatAnimations.evaluateJump(
                progress: progress,
                peakHeight: activeJumpPeakHeight,
                mirrorLead: activeJumpMirrored
            )
        } else if perchState == .walkingToPerch && currentClip == .walk {
            // Exact `controller.js` `Z` behavior: calm upright idle body + procedural paw-by-paw stepping (`X()`)!
            progress = clipTime / max(0.01, CatClip.idle.duration)
            rawPose = CatAnimations.evaluate(clip: .idle, progress: progress, yaw: yaw, ambientTime: clock)
        } else {
            progress = clipTime / max(0.01, currentClip.duration)
            rawPose = CatAnimations.evaluate(clip: currentClip, progress: progress, yaw: yaw, ambientTime: clock)
        }

        // Layer 1: Smooth drowsy half-lidded Sit expression and seamless eyelid carry-over into Lie down
        if currentClip == .sit && drowsySitFactor > 0.001 {
            let maxOpen = 1.0 - 0.58 * drowsySitFactor
            rawPose.eyes.open = min(rawPose.eyes.open, maxOpen)
            rawPose.head.pitch += 4.0 * CatPose.deg * drowsySitFactor
        } else if currentClip == .lieDown, let eyeCap = lieDownEyeCap {
            rawPose.eyes.open = min(rawPose.eyes.open, eyeCap)
        }

        // Layer 2: Sit -> Stand-up spring anticipation
        if standUpAnticTimer > 0 && (currentClip == .idle || currentClip == .walk) && perchState != .walkingToPerch {
            let w = sin((standUpAnticTimer / 0.16) * .pi)
            let antic = CatAnimations.evaluateSitStandUpAnticipation(weight: w)
            rawPose = CatAnimations.blend(rawPose, antic, weight: w * 0.78)
        }

        // Layer 3: Fascinated laser head-tracking (planted alert stance + lively swiveling head & gaze)
        if abs(fascinatedHeadYaw) > 0.01 || isFascinatedTracking {
            let trackBlend = isFascinatedTracking ? 1.0 : min(1.0, abs(fascinatedHeadYaw) * 2.5)
            rawPose.head.yaw += fascinatedHeadYaw
            rawPose.head.roll += fascinatedHeadRoll
            rawPose.eyes.lookX = min(1.0, max(-1.0, rawPose.eyes.lookX + fascinatedHeadYaw * 1.1))
            if isFascinatedTracking {
                rawPose.chest.y -= 2.2 * trackBlend
                rawPose.head.y -= 1.8 * trackBlend
                rawPose.head.pitch += 3.5 * CatPose.deg * trackBlend
                rawPose.eyes.open = 1.0
                rawPose.tail.side += 18.0 * CatPose.deg * sin(clock * 6.5) * trackBlend
                rawPose.tail.curlSide += 28.0 * CatPose.deg * sin(clock * 6.5 - 0.8) * trackBlend
            }
        }

        // Layer 4: Subtle banking lean into turns when sprinting
        let targetBank = (currentClip == .run) ? min(0.20, max(-0.20, -instantYawRate * 0.028)) : 0.0
        runBankRoll += (targetBank - runBankRoll) * (1.0 - exp(-12.0 * dt))
        if abs(runBankRoll) > 0.002 {
            rawPose.root.roll += runBankRoll
        }

        if blendProgress < 1.0 {
            blendProgress = min(1.0, blendProgress + dt / max(0.02, activeBlendDuration))
        }
        // Smooth C2 quintic easing for silky Sit / Idle / Walk transitions (matches `controller.js` `lV`)
        let easedBlend = smoothQuintic(blendProgress)
        var finalPose = CatAnimations.blend(previousPose, rawPose, weight: easedBlend)
        // Store pre-overlay pose for future blend transitions (matches `controller.js` `_q.set(Xq)` before `MA`/`X`)
        lastEvaluatedPose = finalPose

        // Layer 5: Subtle cursor gaze + tail turn follow-through (`MA()` in `controller.js`)
        applyGazeAndInertia(&finalPose, dt: dt, groundPos: curGround, yawVel: instantYawRate)

        // Layer 6: World-space IK foot-pinning & procedural step-by-step walking (`X()` in `controller.js`)
        applyFootPinning(
            &finalPose,
            dt: dt,
            groundPos: curGround,
            groundVel: groundVelocity,
            yawVel: instantYawRate,
            isChasing: isChasing
        )

        let emitted = pendingCues
        pendingCues.removeAll(keepingCapacity: true)
        let activatedFollowFromCorner = pendingCornerRecallActivation
        pendingCornerRecallActivation = false

        return CatFrameSnapshot(
            position: position,
            yaw: yaw,
            clip: currentClip,
            progress: currentClip.loops
                ? ((progress.truncatingRemainder(dividingBy: 1.0)) + 1.0).truncatingRemainder(dividingBy: 1.0)
                : min(max(progress, 0.0), 1.0),
            pose: finalPose,
            soundCues: emitted,
            didActivateFollowFromCorner: activatedFollowFromCorner,
            isAvoidingTypingInput: isAvoidingTypingInput,
            cornerActivity: cornerActivity
        )
    }

    // MARK: - Helpers

    /// Computes a safe resting body-center coordinate in the bottom-right corner of `visibleFrame`
    /// (Cocoa screen coordinates: origin bottom-left, +X right, +Y up), keeping paws, tail,
    /// sticker outline, and ground shadow cleanly inside the display area across all scales.
    public static func cornerAnchor(
        in visibleFrame: CGRect,
        pixelsPerUnit: Double
    ) -> CGPoint {
        let ppu = max(16.0, pixelsPerUnit)
        let rightMargin = CGFloat(ppu * 1.15 + 16.0)
        let bottomMargin = CGFloat(ppu * 1.05 + 12.0)

        let x: CGFloat
        if visibleFrame.width <= rightMargin * 2.0 {
            x = visibleFrame.midX
        } else {
            x = visibleFrame.maxX - rightMargin
        }

        let y: CGFloat
        if visibleFrame.height <= bottomMargin * 2.0 {
            y = visibleFrame.midY
        } else {
            y = visibleFrame.minY + bottomMargin
        }

        return CGPoint(x: x.rounded(), y: y.rounded())
    }

    /// Computes the render-box center that places the cat's front paw contact zone directly on `pointer`.
    public static func computeAlignedBodyCenter(
        pointer: CGPoint,
        clip: CatClip,
        yaw: Double,
        followMode: CursorFollowMode,
        pixelsPerUnit: Double
    ) -> CGPoint {
        let anchor3D = CatProjection.pawContactAnchor(for: clip)
        let pawOffset = CatProjection.screenOffsetFromCenter(
            localPoint: anchor3D,
            yaw: yaw,
            pixelsPerUnit: pixelsPerUnit
        )
        let extra = followMode.offsetPoints
        let scaleFactor = CGFloat(pixelsPerUnit / 34.0)
        return CGPoint(
            x: pointer.x - pawOffset.x + extra.x * scaleFactor,
            y: pointer.y - pawOffset.y + extra.y * scaleFactor
        )
    }

    /// Returns the canonical upper-right resting body center for `pointer`.
    public func canonicalPerchCenter(for pointer: CGPoint) -> CGPoint {
        Self.computeAlignedBodyCenter(
            pointer: pointer,
            clip: .idle,
            yaw: Self.canonicalRestYaw,
            followMode: followMode,
            pixelsPerUnit: pixelsPerUnit
        )
    }

    private func effectiveOrbitCenter(for pointer: CGPoint) -> CGPoint {
        let extra = followMode.offsetPoints
        let scaleFactor = CGFloat(pixelsPerUnit / 34.0)
        return CGPoint(x: pointer.x + extra.x * scaleFactor, y: pointer.y + extra.y * scaleFactor)
    }

    private func triggerClickAction(clip: CatClip, intensity: Float) {
        idleDuration = 0
        isDrowsySitting = false
        isFascinatedTracking = false
        isPouncing = false
        perchState = .none
        stopRollImmediately()

        let clickCenter = Self.computeAlignedBodyCenter(
            pointer: pointerPosition,
            clip: clip,
            yaw: yaw,
            followMode: followMode,
            pixelsPerUnit: pixelsPerUnit
        )
        let dist = hypot(Double(clickCenter.x - position.x), Double(clickCenter.y - position.y))
        if dist > 42.0 {
            // Far-away click (`e3_farclick`): dash straight to the dot and strike on arrival!
            activeOneShot = nil
            pendingClick = PendingClick(clip: clip, tapIntensity: intensity, elapsed: 0)
            isRunningMode = true
            switchClip(to: .run, blendDuration: 0.04)
        } else {
            // Immediate snappy slap (even from deep sleep — 20ms startle snap `d1_lc_sleep`!)
            pendingClick = nil
            triggerOneShot(clip, interruptible: true, blendDuration: 0.03)
            pendingCues.append(.pawTap(intensity: intensity))
        }
    }

    private func advanceScrollRoll(dt: Double) {
        scrollIdleTimer += dt
        switch rollStage {
        case .rolling:
            rollCurl = min(1.0, rollCurl + dt / 0.11)
            if !lastScrollWasPrecise {
                rollAngle += rollAngularVelocity * dt
                let damping = scrollIdleTimer > 0.06 ? 5.2 : 2.2
                rollAngularVelocity *= exp(-damping * dt)
            } else {
                if scrollIdleTimer > 0.025 {
                    rollAngle += rollAngularVelocity * dt * 0.45
                    rollAngularVelocity *= exp(-9.5 * dt)
                }
            }
            let idleCutoff = lastScrollWasPrecise ? 0.12 : 0.14
            if scrollIdleTimer > idleCutoff && abs(rollAngularVelocity) < 2.2 {
                rollStage = .settling
            }

        case .settling:
            rollCurl = min(1.0, rollCurl + dt / 0.11)
            let tau = .pi * 2.0
            let nearestUpright = (rollAngle / tau).rounded() * tau
            let err = nearestUpright - rollAngle
            rollAngle += err * (1.0 - exp(-15.0 * dt))
            rollAngularVelocity *= exp(-12.0 * dt)
            if abs(err) < 0.10 {
                rollAngle = nearestUpright
                rollAngularVelocity = 0
                rollStage = .uncurling
                rollLandingBounce = 0.0
            }

        case .uncurling:
            rollCurl = max(0.0, rollCurl - dt / 0.17)
            rollLandingBounce = min(1.0, rollLandingBounce + dt / 0.17)
            if rollCurl <= 0.001 {
                rollStage = .inactive
                rollAngle = 0
                rollAngularVelocity = 0
                rollLandingBounce = 0
            }

        case .inactive:
            break
        }
    }

    private func selectLocomotionOrIdleClip(isMoving: Bool) {
        if isMoving {
            isDrowsySitting = false
            let desired: CatClip = isRunningMode ? .run : .walk
            if currentClip != desired {
                switchClip(to: desired)
            }
            return
        }

        if isAvoidingTypingInput && perchState == .settled {
            selectTypingAvoidanceClip()
            return
        }

        if isCornerRestMode && perchState == .settled {
            selectCornerRestClip()
            return
        }

        if config.idleSleepEnabled && perchState == .settled {
            if currentClip == .sleep {
                isDrowsySitting = false
                drowsySitFactor = 0.0
                return
            }
            if idleDuration >= 3.6 {
                let wasSitting = (currentClip == .sit)
                let priorDrowsyFactor = wasSitting ? drowsySitFactor : 0.0
                isDrowsySitting = false
                drowsySitFactor = 0.0
                enterLieDown(fromSitting: wasSitting, drowsyFactor: priorDrowsyFactor)
                return
            }
            if idleDuration >= 1.0 {
                isDrowsySitting = idleDuration >= 2.5
                drowsySitFactor = smoothstep(2.35, 2.75, idleDuration)
                if currentClip != .sit {
                    sitAnchorPointer = pointerPosition
                    switchClip(to: .sit, blendDuration: 0.34)
                }
                return
            }
        }

        isDrowsySitting = false
        drowsySitFactor = 0.0
        if currentClip != .idle {
            switchClip(to: .idle)
        }
    }

    /// Attentive seated watching while the user types, transitioning into a calm nap beside
    /// the input box only after a longer typing pause.
    private func selectTypingAvoidanceClip() {
        if config.idleSleepEnabled {
            if currentClip == .sleep {
                isDrowsySitting = false
                drowsySitFactor = 0.0
                return
            }
            if typingAvoidanceIdleClock >= 8.0 && idleDuration >= 8.0 {
                let wasSitting = (currentClip == .sit)
                let priorDrowsyFactor = wasSitting ? drowsySitFactor : 0.0
                isDrowsySitting = false
                drowsySitFactor = 0.0
                enterLieDown(fromSitting: wasSitting, drowsyFactor: priorDrowsyFactor)
                return
            }
            if idleDuration >= 1.2 {
                let drowsyProgress = smoothstep(6.2, 7.6, typingAvoidanceIdleClock)
                isDrowsySitting = typingAvoidanceIdleClock >= 6.4
                drowsySitFactor = drowsyProgress
                if currentClip != .sit {
                    sitAnchorPointer = pointerPosition
                    switchClip(to: .sit, blendDuration: 0.34)
                }
                return
            }
        } else if idleDuration >= 1.2 {
            isDrowsySitting = false
            drowsySitFactor = 0.0
            if currentClip != .sit {
                sitAnchorPointer = pointerPosition
                switchClip(to: .sit, blendDuration: 0.34)
            }
            return
        }

        isDrowsySitting = false
        drowsySitFactor = 0.0
        if currentClip != .idle {
            switchClip(to: .idle)
        }
    }

    /// Gentle, silent autonomous routine while chilling by itself in the bottom-right corner.
    /// When `config.cornerPlayEnabled` and `cornerEnvironment` are available, alternates
    /// playful Dock icon hopping sessions with cozy corner rest/nap cycles.
    private func selectCornerRestClip() {
        let awakeDurations = [11.0, 14.0, 12.5]
        let napDurations = [20.0, 26.0, 23.0]
        let slot = cornerCycleIndex % awakeDurations.count
        let sitEnd = awakeDurations[slot]
        let napDuration = napDurations[slot]

        // Autonomous Dock hopping loop when environment is provided and corner play is enabled
        if config.cornerPlayEnabled, let env = cornerEnvironment, !cornerWantsNap {
            if currentClip == .sleep {
                isDrowsySitting = false
                drowsySitFactor = 0.0
                if cornerPhaseElapsed >= napDuration {
                    isAutonomousCornerWake = true
                    cornerPhaseElapsed = 0.0
                    triggerOneShot(.wakeUp, interruptible: true, blendDuration: 0.14)
                }
                return
            }

            if cornerPhaseElapsed >= cornerNextActivityDelay {
                let nextKind = cornerScheduler.nextActivity(
                    environment: env,
                    pointerPosition: pointerPosition,
                    idleSleepEnabled: config.idleSleepEnabled
                )
                if nextKind == .resting {
                    if config.idleSleepEnabled {
                        cornerWantsNap = true
                        idleDuration = max(idleDuration, max(2.4, sitEnd - 3.0))
                    } else {
                        cornerPhaseElapsed = 0.0
                        cornerNextActivityDelay = cornerPRNG.nextDouble(in: 5.0...7.5)
                    }
                } else if startCornerActivity(nextKind, isManual: false) {
                    return
                } else {
                    cornerPhaseElapsed = 0.0
                    cornerNextActivityDelay = cornerPRNG.nextDouble(in: 2.5...4.0)
                }
            }

            if !cornerWantsNap {
                isDrowsySitting = false
                drowsySitFactor = 0.0
                if idleDuration >= 2.0 {
                    if currentClip != .sit {
                        sitAnchorPointer = pointerPosition
                        switchClip(to: .sit, blendDuration: 0.34)
                    }
                } else if currentClip != .idle {
                    switchClip(to: .idle)
                }
                return
            }
        }

        if config.idleSleepEnabled {
            if currentClip == .sleep {
                isDrowsySitting = false
                drowsySitFactor = 0.0
                if cornerPhaseElapsed >= napDuration {
                    isAutonomousCornerWake = true
                    cornerPhaseElapsed = 0.0
                    triggerOneShot(.wakeUp, interruptible: true, blendDuration: 0.14)
                }
                return
            }
            if idleDuration >= sitEnd {
                let wasSitting = (currentClip == .sit)
                let priorDrowsyFactor = wasSitting ? drowsySitFactor : 0.0
                isDrowsySitting = false
                drowsySitFactor = 0.0
                cornerPhaseElapsed = 0.0
                enterLieDown(fromSitting: wasSitting, drowsyFactor: priorDrowsyFactor)
                return
            }
            if idleDuration >= 2.2 {
                let drowsyStart = sitEnd - 1.8
                isDrowsySitting = idleDuration >= drowsyStart
                drowsySitFactor = smoothstep(drowsyStart, sitEnd - 0.25, idleDuration)
                if currentClip != .sit {
                    sitAnchorPointer = pointerPosition
                    switchClip(to: .sit, blendDuration: 0.34)
                }
                return
            }
        } else {
            if currentClip == .sleep {
                idleDuration = 0.0
                cornerPhaseElapsed = 0.0
                isDrowsySitting = false
                drowsySitFactor = 0.0
                switchClip(to: .idle, blendDuration: 0.22)
                return
            }
            let cycleLen = 15.0
            if idleDuration >= cycleLen {
                idleDuration = 0.0
                standUpAnticTimer = 0.16
                switchClip(to: .idle, blendDuration: 0.20)
                return
            }
            if idleDuration >= 2.5 {
                isDrowsySitting = false
                drowsySitFactor = 0.0
                if currentClip != .sit {
                    sitAnchorPointer = pointerPosition
                    switchClip(to: .sit, blendDuration: 0.34)
                }
                return
            }
        }

        isDrowsySitting = false
        drowsySitFactor = 0.0
        if currentClip != .idle {
            switchClip(to: .idle)
        }
    }

    // MARK: - Dock Icon Hopping Play

    @discardableResult
    private func startCornerActivity(_ kind: CornerActivityKind, isManual: Bool) -> Bool {
        guard isCornerRestMode else { return false }

        switch kind {
        case .resting:
            cancelCornerActivity()
            return true

        case .dockHopping:
            guard let env = cornerEnvironment, env.isDockVisible, !env.dockIcons.isEmpty else {
                return false
            }
            if !isManual && CornerPlayGeometry.isPointerOverDock(pointerPosition, dockRect: env.dockRect) {
                return false
            }
            // Pick one of the nearest Dock icons to the cat as the entry icon
            let sortedByDist = env.dockIcons.enumerated().sorted { a, b in
                let da = hypot(Double(a.element.frame.midX - position.x), Double(a.element.frame.midY - position.y))
                let db = hypot(Double(b.element.frame.midX - position.x), Double(b.element.frame.midY - position.y))
                return da < db
            }
            let nearPoolCount = min(3, sortedByDist.count)
            let entryIndex = sortedByDist[cornerPRNG.nextInt(in: 0...(nearPoolCount - 1))].offset
            let hopCount = env.dockIcons.count >= 2 ? cornerPRNG.nextInt(in: 4...6) : 1
            let sequence = CornerPlayGeometry.buildDockHopSequence(
                iconCount: env.dockIcons.count,
                startIndex: entryIndex,
                hopCount: hopCount,
                rng: &cornerPRNG
            )
            guard let firstIconIdx = sequence.first else { return false }
            let firstIcon = env.dockIcons[firstIconIdx]
            let launchPos = CornerPlayGeometry.dockLaunchPosition(
                toward: firstIcon,
                orientation: env.dockOrientation,
                visibleFrame: env.screenVisibleFrame,
                from: position,
                pixelsPerUnit: pixelsPerUnit
            )
            let launchDist = hypot(Double(launchPos.x - position.x), Double(launchPos.y - position.y))
            let initialStage: DockHopStage
            if launchDist <= 28.0 {
                let dest = CornerPlayGeometry.dockIconPerchCenter(
                    for: firstIcon,
                    orientation: env.dockOrientation,
                    screenFrame: env.screenFrame,
                    pixelsPerUnit: pixelsPerUnit
                )
                initialStage = makeAimOrHopStage(
                    destPos: dest,
                    targetIconIndex: firstIconIdx,
                    isReturn: false,
                    quickEntry: false,
                    quickChainNext: false
                )
            } else {
                initialStage = .approachingLaunch(launchPos: launchPos, iconIndex: firstIconIdx)
                switchClip(to: launchDist >= 120.0 ? .run : .walk, blendDuration: 0.08)
            }
            cornerPlayState = .dockHopping(sequence: sequence, sequencePos: 0, stage: initialStage)
            cornerScheduler.recordPlayed(.dockHopping)
            isManualCornerActivity = isManual
            perchState = .none
            idleDuration = 0.0
            cornerPhaseElapsed = 0.0
            isDrowsySitting = false
            drowsySitFactor = 0.0
            return true
        }
    }

    private func cancelCornerActivity() {
        let wasActive = isCornerActivityActive
        cornerPlayState = .resting
        isManualCornerActivity = false
        cornerDockGazeTarget = nil
        if wasActive {
            perchState = .none
            idleDuration = 0.0
            cornerPhaseElapsed = 0.0
            cornerNextActivityDelay = cornerPRNG.nextDouble(in: 4.5...7.0)
        }
    }

    private func finishCornerActivity() {
        cornerPlayState = .resting
        isManualCornerActivity = false
        cornerDockGazeTarget = nil
        perchState = .none
        idleDuration = 0.0
        cornerPhaseElapsed = 0.0
        cornerNextActivityDelay = cornerPRNG.nextDouble(in: 4.8...7.6)
        let distHome = hypot(Double(cornerAnchor.x - position.x), Double(cornerAnchor.y - position.y))
        if distHome > 4.5 {
            isRunningMode = distHome >= 165.0
            switchClip(to: isRunningMode ? .run : .walk, blendDuration: 0.10)
        } else {
            switchClip(to: .idle, blendDuration: 0.12)
        }
    }

    private func makeJumpMotion(
        from start: CGPoint,
        to end: CGPoint,
        quickEntry: Bool = false,
        quickExit: Bool = false
    ) -> JumpMotion {
        let dist = hypot(Double(end.x - start.x), Double(end.y - start.y))
        // Keep peak height proportional to hop distance so adjacent icon hops feel crisp & lively
        let peak = min(60.0, max(28.0, 22.0 + dist * 0.16))
        let baseDur = min(0.80, max(0.56, 0.50 + dist * 0.00125))
        let startP = quickEntry ? 0.08 : 0.0
        let endP = quickExit ? 0.85 : 1.0
        let scaledDur = baseDur * (endP - startP)
        lastJumpMirrored.toggle()
        return JumpMotion(
            startPos: start,
            endPos: end,
            duration: max(0.38, scaledDur),
            peakHeight: peak,
            mirrorLead: lastJumpMirrored,
            startProgress: startP,
            endProgress: endP,
            elapsed: 0.0
        )
    }

    /// Either launches immediately into `.hopping`/`.returningJump` when already facing `destPos`,
    /// or inserts a brief natural `.aiming` pivot so the cat never twists sideways mid-jump.
    private func makeAimOrHopStage(
        destPos: CGPoint,
        targetIconIndex: Int?,
        isReturn: Bool,
        quickEntry: Bool,
        quickChainNext: Bool
    ) -> DockHopStage {
        let dx = Double(destPos.x - position.x)
        let dy = Double(destPos.y - position.y)
        let desiredYaw = hypot(dx, dy) > 4.0 ? atan2(dx, -dy) : yaw
        let yawErr = abs(Self.shortestAngleDelta(from: yaw, to: desiredYaw))

        if yawErr <= 0.22 {
            targetYaw = desiredYaw
            let jump = makeJumpMotion(
                from: position,
                to: destPos,
                quickEntry: quickEntry,
                quickExit: quickChainNext
            )
            activeJumpPeakHeight = jump.peakHeight
            activeJumpMirrored = jump.mirrorLead
            switchClip(
                to: .jump,
                blendDuration: quickEntry ? 0.035 : 0.06,
                initialClipTime: jump.startProgress * CatClip.jump.duration
            )
            if isReturn {
                return .returningJump(jump)
            }
            return .hopping(jump, targetIconIndex: targetIconIndex ?? 0, quickChainNext: quickChainNext)
        } else {
            targetYaw = desiredYaw
            cornerDockGazeTarget = destPos
            if currentClip != .idle {
                switchClip(to: .idle, blendDuration: 0.08)
            }
            return .aiming(
                destPos: destPos,
                targetIconIndex: targetIconIndex,
                isReturn: isReturn,
                elapsed: 0.0,
                quickChain: quickChainNext
            )
        }
    }

    /// Advances a ballistic quadruped jump:
    /// - Planted crouch coil with subtle back-shift (`u <= takeoffT`)
    /// - Constant-velocity ballistic flight (`takeoffT < u < landT`) matching the gravity parabola in `evaluateJump`
    /// - Smooth constant-deceleration landing cushion slide (`landT <= u <= 0.88`)
    private func stepJumpMotion(_ jump: inout JumpMotion, dt: Double) -> Bool {
        jump.elapsed += dt
        let rawFrac = min(1.0, jump.elapsed / max(0.25, jump.duration))
        let u = jump.startProgress + (jump.endProgress - jump.startProgress) * rawFrac

        activeJumpPeakHeight = jump.peakHeight
        activeJumpMirrored = jump.mirrorLead
        if currentClip != .jump {
            switchClip(to: .jump, blendDuration: 0.05, initialClipTime: u * CatClip.jump.duration)
        }
        clipTime = u * CatClip.jump.duration

        let dx = Double(jump.endPos.x - jump.startPos.x)
        let dy = Double(jump.endPos.y - jump.startPos.y)
        let totalDist = hypot(dx, dy)
        if totalDist > 4.0 {
            targetYaw = atan2(dx, -dy)
        }

        let takeoffT = CatAnimations.jumpTakeoffProgress
        let landT = CatAnimations.jumpLandProgress
        let settleT = 0.88

        if u < takeoffT {
            cornerDockGazeTarget = jump.endPos
        } else {
            cornerDockGazeTarget = nil
        }

        let horizProg: Double
        if u <= takeoffT {
            // Subtle backward anticipation weight shift without leaving the takeoff icon
            let cU = u / max(0.01, takeoffT)
            let backShift = totalDist > 12.0 ? -min(3.0, totalDist * 0.025) / totalDist * sin(cU * .pi) : 0.0
            horizProg = backShift
        } else if u < landT {
            // Constant horizontal ballistic velocity across flight (covering 94% of span before touchdown)
            let airU = (u - takeoffT) / (landT - takeoffT)
            horizProg = 0.94 * airU
        } else if u < settleT {
            // Soft friction deceleration cushion on paws absorbing landing momentum (final 6%)
            let slideU = (u - landT) / (settleT - landT)
            let decel = 1.0 - (1.0 - slideU) * (1.0 - slideU)
            horizProg = 0.94 + 0.06 * decel
        } else {
            horizProg = 1.0
        }

        position = CGPoint(
            x: jump.startPos.x + CGFloat(dx * horizProg),
            y: jump.startPos.y + CGFloat(dy * horizProg)
        )
        targetPosition = jump.endPos
        currentChaseSpeed = 0.0
        return rawFrac >= 1.0
    }

    /// Walks or runs smoothly toward `destination` during a Dock play approach, returning remaining distance.
    private func moveTowardCornerTarget(
        _ destination: CGPoint,
        preferRun: Bool,
        speedMultiplier: Double,
        dt: Double,
        scaleFactor: Double
    ) -> Double {
        targetPosition = destination
        let dx = Double(destination.x - position.x)
        let dy = Double(destination.y - position.y)
        let dist = hypot(dx, dy)
        guard dist > 1.5 else {
            position = destination
            currentChaseSpeed = 0.0
            return 0.0
        }

        targetYaw = atan2(dx, -dy)
        isRunningMode = preferRun
        let desiredClip: CatClip = preferRun ? .run : .walk
        if currentClip != desiredClip {
            switchClip(to: desiredClip, blendDuration: 0.08)
        }

        let baseMax = preferRun
            ? max(420.0, min(680.0, 340.0 + dist * 1.9))
            : max(195.0, min(310.0, 140.0 + dist * 3.4))
        let maxSpeed = baseMax * speedMultiplier * scaleFactor
        let desiredSpeed = min(maxSpeed, dist * (preferRun ? 9.5 : 8.5))
        let accelRate = desiredSpeed > currentChaseSpeed ? 16.0 : 20.0
        currentChaseSpeed += (desiredSpeed - currentChaseSpeed) * (1.0 - exp(-accelRate * dt))
        let step = min(dist, currentChaseSpeed * dt)
        position = CGPoint(
            x: position.x + CGFloat((dx / dist) * step),
            y: position.y + CGFloat((dy / dist) * step)
        )
        return max(0.0, dist - step)
    }

    private func advanceCornerActivity(dt: Double, scaleFactor: Double) {
        switch cornerPlayState {
        case .resting:
            return

        case .dockHopping(let sequence, let sequencePos, let stage):
            guard let env = cornerEnvironment, env.isDockVisible, !env.dockIcons.isEmpty else {
                finishCornerActivity()
                return
            }

            // Politely hop off the Dock whenever the user's cursor moves into the Dock zone
            if CornerPlayGeometry.isPointerOverDock(pointerPosition, dockRect: env.dockRect) {
                switch stage {
                case .returningJump:
                    break
                case .aiming(_, _, let isReturn, _, _) where isReturn:
                    break
                case .approachingLaunch:
                    finishCornerActivity()
                    return
                case .aiming, .hopping, .perchedOnIcon:
                    let exitSpot = computeDockExitLanding(in: env)
                    let exitStage = makeAimOrHopStage(
                        destPos: exitSpot,
                        targetIconIndex: nil,
                        isReturn: true,
                        quickEntry: false,
                        quickChainNext: false
                    )
                    cornerPlayState = .dockHopping(sequence: sequence, sequencePos: sequencePos, stage: exitStage)
                    return
                }
            }

            switch stage {
            case .approachingLaunch(let launchPos, let iconIndex):
                let dist = hypot(Double(launchPos.x - position.x), Double(launchPos.y - position.y))
                let remaining = moveTowardCornerTarget(
                    launchPos,
                    preferRun: dist > 135.0,
                    speedMultiplier: 1.0,
                    dt: dt,
                    scaleFactor: scaleFactor
                )
                if remaining <= 7.0 {
                    let safeIdx = min(max(0, iconIndex), env.dockIcons.count - 1)
                    let icon = env.dockIcons[safeIdx]
                    let dest = CornerPlayGeometry.dockIconPerchCenter(
                        for: icon,
                        orientation: env.dockOrientation,
                        screenFrame: env.screenFrame,
                        pixelsPerUnit: pixelsPerUnit
                    )
                    let nextStage = makeAimOrHopStage(
                        destPos: dest,
                        targetIconIndex: safeIdx,
                        isReturn: false,
                        quickEntry: false,
                        quickChainNext: false
                    )
                    cornerPlayState = .dockHopping(sequence: sequence, sequencePos: sequencePos, stage: nextStage)
                }

            case .aiming(let destPos, let targetIconIndex, let isReturn, var elapsed, let quickChain):
                elapsed += dt
                currentChaseSpeed = 0.0
                targetPosition = position
                cornerDockGazeTarget = destPos

                let liveDest: CGPoint
                if !isReturn, let idx = targetIconIndex {
                    let safeIdx = min(max(0, idx), env.dockIcons.count - 1)
                    liveDest = CornerPlayGeometry.dockIconPerchCenter(
                        for: env.dockIcons[safeIdx],
                        orientation: env.dockOrientation,
                        screenFrame: env.screenFrame,
                        pixelsPerUnit: pixelsPerUnit
                    )
                } else {
                    liveDest = destPos
                }

                let dx = Double(liveDest.x - position.x)
                let dy = Double(liveDest.y - position.y)
                if hypot(dx, dy) > 4.0 {
                    targetYaw = atan2(dx, -dy)
                }
                if currentClip != .idle {
                    switchClip(to: .idle, blendDuration: 0.08)
                }

                let yawErr = abs(Self.shortestAngleDelta(from: yaw, to: targetYaw))
                let minAimTime = quickChain ? 0.05 : 0.10
                if (yawErr < 0.15 && elapsed >= minAimTime) || elapsed >= 0.28 {
                    let jump = makeJumpMotion(
                        from: position,
                        to: liveDest,
                        quickEntry: false,
                        quickExit: quickChain && !isReturn
                    )
                    activeJumpPeakHeight = jump.peakHeight
                    activeJumpMirrored = jump.mirrorLead
                    switchClip(
                        to: .jump,
                        blendDuration: 0.05,
                        initialClipTime: jump.startProgress * CatClip.jump.duration
                    )
                    if isReturn {
                        cornerPlayState = .dockHopping(sequence: sequence, sequencePos: sequencePos, stage: .returningJump(jump))
                    } else {
                        let safeIdx = min(max(0, targetIconIndex ?? 0), env.dockIcons.count - 1)
                        cornerPlayState = .dockHopping(
                            sequence: sequence,
                            sequencePos: sequencePos,
                            stage: .hopping(jump, targetIconIndex: safeIdx, quickChainNext: quickChain)
                        )
                    }
                } else {
                    cornerPlayState = .dockHopping(
                        sequence: sequence,
                        sequencePos: sequencePos,
                        stage: .aiming(
                            destPos: liveDest,
                            targetIconIndex: targetIconIndex,
                            isReturn: isReturn,
                            elapsed: elapsed,
                            quickChain: quickChain
                        )
                    )
                }

            case .hopping(var jump, let targetIconIndex, let quickChainNext):
                if stepJumpMotion(&jump, dt: dt) {
                    let hasNext = sequencePos + 1 < sequence.count
                    if quickChainNext && hasNext {
                        let nextIdx = min(max(0, sequence[sequencePos + 1]), env.dockIcons.count - 1)
                        let nextDest = CornerPlayGeometry.dockIconPerchCenter(
                            for: env.dockIcons[nextIdx],
                            orientation: env.dockOrientation,
                            screenFrame: env.screenFrame,
                            pixelsPerUnit: pixelsPerUnit
                        )
                        let dx = Double(nextDest.x - position.x)
                        let dy = Double(nextDest.y - position.y)
                        let nextYaw = hypot(dx, dy) > 4.0 ? atan2(dx, -dy) : yaw
                        cornerPlayState = .dockHopping(
                            sequence: sequence,
                            sequencePos: sequencePos,
                            stage: .perchedOnIcon(
                                iconIndex: targetIconIndex,
                                elapsed: 0.0,
                                dwellDuration: cornerPRNG.nextDouble(in: 0.05...0.11),
                                action: .quickBounce(facingYaw: nextYaw),
                                quickStreak: 1
                            )
                        )
                    } else {
                        let facingYaw: Double = cornerPRNG.nextDouble() < 0.5 ? -0.48 : 0.42
                        let rollChoice = cornerPRNG.nextDouble()
                        let action: DockPerchAction
                        let dwell: Double
                        if rollChoice < 0.40 {
                            let pawClip: CatClip = cornerPRNG.nextDouble() < 0.5 ? .leftPaw : .rightPaw
                            action = .pawSwat(clip: pawClip, fired: false, facingYaw: facingYaw)
                            dwell = cornerPRNG.nextDouble(in: 0.72...1.05)
                        } else if rollChoice < 0.70 {
                            action = .sitProudly(facingYaw: facingYaw)
                            dwell = cornerPRNG.nextDouble(in: 0.90...1.38)
                        } else {
                            action = .lookAround(facingYaw: facingYaw)
                            dwell = cornerPRNG.nextDouble(in: 0.52...0.88)
                        }
                        cornerPlayState = .dockHopping(
                            sequence: sequence,
                            sequencePos: sequencePos,
                            stage: .perchedOnIcon(
                                iconIndex: targetIconIndex,
                                elapsed: 0.0,
                                dwellDuration: dwell,
                                action: action,
                                quickStreak: 0
                            )
                        )
                        switchClip(to: .idle, blendDuration: 0.08)
                    }
                } else {
                    cornerPlayState = .dockHopping(
                        sequence: sequence,
                        sequencePos: sequencePos,
                        stage: .hopping(jump, targetIconIndex: targetIconIndex, quickChainNext: quickChainNext)
                    )
                }

            case .perchedOnIcon(let iconIndex, var elapsed, let dwellDuration, var action, let quickStreak):
                elapsed += dt
                let safeIdx = min(max(0, iconIndex), env.dockIcons.count - 1)
                let livePerch = CornerPlayGeometry.dockIconPerchCenter(
                    for: env.dockIcons[safeIdx],
                    orientation: env.dockOrientation,
                    screenFrame: env.screenFrame,
                    pixelsPerUnit: pixelsPerUnit
                )
                targetPosition = livePerch
                let pDx = Double(livePerch.x - position.x)
                let pDy = Double(livePerch.y - position.y)
                if hypot(pDx, pDy) > 0.35 && hypot(pDx, pDy) <= 60.0 {
                    let alpha = 1.0 - exp(-10.0 * dt)
                    position = CGPoint(x: position.x + CGFloat(pDx * alpha), y: position.y + CGFloat(pDy * alpha))
                }
                currentChaseSpeed = 0.0

                var swatStillRunning = false
                var isQuickBounce = false
                switch action {
                case .quickBounce(let facingYaw):
                    isQuickBounce = true
                    targetYaw = facingYaw

                case .lookAround(let facingYaw):
                    targetYaw = facingYaw
                    if currentClip != .idle { switchClip(to: .idle, blendDuration: 0.08) }

                case .sitProudly(let facingYaw):
                    targetYaw = facingYaw
                    if elapsed >= 0.14 && currentClip != .sit {
                        switchClip(to: .sit, blendDuration: 0.24)
                    }

                case .pawSwat(let pawClip, let fired, let facingYaw):
                    targetYaw = facingYaw
                    if !fired && elapsed >= 0.14 {
                        action = .pawSwat(clip: pawClip, fired: true, facingYaw: facingYaw)
                        switchClip(to: pawClip, blendDuration: 0.04)
                        swatStillRunning = true
                    } else if fired && currentClip == pawClip {
                        if clipTime >= pawClip.duration {
                            switchClip(to: .idle, blendDuration: 0.08)
                        } else {
                            swatStillRunning = true
                        }
                    }
                }

                if elapsed >= dwellDuration && !swatStillRunning {
                    let nextPos = sequencePos + 1
                    if nextPos < sequence.count {
                        let nextIconIdx = min(max(0, sequence[nextPos]), env.dockIcons.count - 1)
                        let nextDest = CornerPlayGeometry.dockIconPerchCenter(
                            for: env.dockIcons[nextIconIdx],
                            orientation: env.dockOrientation,
                            screenFrame: env.screenFrame,
                            pixelsPerUnit: pixelsPerUnit
                        )
                        // Chain smoothly into another quick bounce when continuing in the same direction
                        let canChainFurther: Bool
                        if nextPos + 1 < sequence.count && quickStreak < 2 {
                            let step1 = nextIconIdx - safeIdx
                            let step2 = sequence[nextPos + 1] - nextIconIdx
                            let sameDir = (step1 * step2) > 0
                            canChainFurther = sameDir && cornerPRNG.nextDouble() < 0.62
                        } else {
                            canChainFurther = false
                        }
                        let nextStage = makeAimOrHopStage(
                            destPos: nextDest,
                            targetIconIndex: nextIconIdx,
                            isReturn: false,
                            quickEntry: isQuickBounce,
                            quickChainNext: canChainFurther
                        )
                        cornerPlayState = .dockHopping(sequence: sequence, sequencePos: nextPos, stage: nextStage)
                    } else {
                        let exitSpot = computeDockExitLanding(in: env)
                        let exitStage = makeAimOrHopStage(
                            destPos: exitSpot,
                            targetIconIndex: nil,
                            isReturn: true,
                            quickEntry: false,
                            quickChainNext: false
                        )
                        cornerPlayState = .dockHopping(sequence: sequence, sequencePos: sequencePos, stage: exitStage)
                    }
                } else {
                    cornerPlayState = .dockHopping(
                        sequence: sequence,
                        sequencePos: sequencePos,
                        stage: .perchedOnIcon(
                            iconIndex: safeIdx,
                            elapsed: elapsed,
                            dwellDuration: dwellDuration,
                            action: action,
                            quickStreak: quickStreak
                        )
                    )
                }

            case .returningJump(var jump):
                if stepJumpMotion(&jump, dt: dt) {
                    finishCornerActivity()
                } else {
                    cornerPlayState = .dockHopping(
                        sequence: sequence,
                        sequencePos: sequencePos,
                        stage: .returningJump(jump)
                    )
                }
            }
        }
    }

    private func computeDockExitLanding(in env: CornerEnvironment) -> CGPoint {
        let safe = TypingAvoidanceGeometry.safeScreenBounds(in: env.screenVisibleFrame, pixelsPerUnit: pixelsPerUnit)
        let blendedX = position.x + (cornerAnchor.x - position.x) * 0.32
        let rawTarget: CGPoint
        switch env.dockOrientation {
        case .bottom:
            rawTarget = CGPoint(x: blendedX, y: max(safe.minY + 12.0, cornerAnchor.y))
        case .left:
            rawTarget = CGPoint(x: safe.minX + 36.0, y: position.y + (cornerAnchor.y - position.y) * 0.32)
        case .right:
            rawTarget = CGPoint(x: safe.maxX - 36.0, y: position.y + (cornerAnchor.y - position.y) * 0.32)
        }
        // Keep the single exit jump comfortably within ~150pt so the landing arc looks athletic and natural
        let dx = Double(rawTarget.x - position.x)
        let dy = Double(rawTarget.y - position.y)
        let dist = hypot(dx, dy)
        let clampedPoint: CGPoint
        if dist > 150.0 {
            let scale = 150.0 / dist
            clampedPoint = CGPoint(
                x: position.x + CGFloat(dx * scale),
                y: position.y + CGFloat(dy * scale)
            )
        } else {
            clampedPoint = rawTarget
        }
        return CGPoint(
            x: min(max(clampedPoint.x, safe.minX), safe.maxX).rounded(),
            y: min(max(clampedPoint.y, safe.minY), safe.maxY).rounded()
        )
    }

    private func handleFollowModeTransition(from oldMode: CursorFollowMode, to newMode: CursorFollowMode) {
        let preservingRecallPounce = (oldMode == .cornerRest && newMode != .cornerRest && pendingCornerRecallPounce)
        cancelCornerActivity()
        cornerScheduler.reset()
        cornerWantsNap = false
        cornerNextActivityDelay = cornerPRNG.nextDouble(in: 3.4...4.8)
        isAvoidingTypingInput = false
        typingAvoidanceZone = nil
        typingAvoidanceAnchor = nil
        typingAvoidanceIdleClock = 0.0
        pendingCornerRecallActivation = false
        pendingCornerRecallPounce = false
        cornerRecallTrackTime = 0.0
        previousPointerPosition = pointerPosition
        smoothedPointerSpeed = 0
        motionSamples.removeAll(keepingCapacity: true)
        isFascinatedTracking = false
        isPouncing = preservingRecallPounce
        pendingClick = nil
        isAutonomousCornerWake = false

        if newMode == .cornerRest {
            isLeftMouseDown = false
            isDragging = false
            dragSpeed = 0
            stopRollImmediately()
            cornerPhaseElapsed = 0.0

            let dist = hypot(Double(cornerAnchor.x - position.x), Double(cornerAnchor.y - position.y))
            if dist > 4.5 {
                perchState = .none
                idleDuration = 0.0
                isDrowsySitting = false
                if currentClip == .sleep || settlingToSleep || currentClip == .drag || currentClip == .roll || activeOneShot == .wakeUp {
                    activeOneShot = nil
                    isRunningMode = dist >= 90.0
                    runMomentumHold = isRunningMode ? 0.20 : 0.0
                    switchClip(to: isRunningMode ? .run : .walk, blendDuration: 0.08)
                }
            } else {
                if currentClip == .drag || currentClip == .roll {
                    switchClip(to: .idle, blendDuration: 0.10)
                }
            }
        } else if oldMode == .cornerRest {
            idleDuration = 0.0
            cornerPhaseElapsed = 0.0
            isDrowsySitting = false
            perchState = .none

            if currentClip == .sleep || settlingToSleep || activeOneShot == .wakeUp {
                activeOneShot = nil
            }
            if preservingRecallPounce {
                isRunningMode = true
                runMomentumHold = max(runMomentumHold, 0.35)
                if currentClip != .run {
                    switchClip(to: .run, blendDuration: 0.05)
                }
                return
            }
            let target = Self.computeAlignedBodyCenter(
                pointer: pointerPosition,
                clip: .idle,
                yaw: yaw,
                followMode: newMode,
                pixelsPerUnit: pixelsPerUnit
            )
            let dist = hypot(Double(target.x - position.x), Double(target.y - position.y))
            if dist > 16.0 {
                isRunningMode = dist >= 64.0
                runMomentumHold = isRunningMode ? 0.22 : 0.0
                switchClip(to: isRunningMode ? .run : .walk, blendDuration: 0.08)
            } else if currentClip == .sleep || settlingToSleep {
                switchClip(to: .idle, blendDuration: 0.10)
            }
        }
    }

    private func isPointerNearCornerCat(_ point: CGPoint) -> Bool {
        if currentClip == .jump { return false }
        let visualCenter = CGPoint(
            x: position.x,
            y: position.y - CGFloat(pixelsPerUnit * 0.15)
        )
        let hitRadius = max(32.0, pixelsPerUnit * 0.90)
        return hypot(Double(point.x - visualCenter.x), Double(point.y - visualCenter.y)) <= hitRadius
    }

    private func triggerCornerInPlaceTap(clip: CatClip, intensity: Float) {
        cancelCornerActivity()
        idleDuration = 0
        cornerPhaseElapsed = 0
        cornerRecallTrackTime = 0
        pendingCornerRecallActivation = false
        pendingCornerRecallPounce = false
        isAutonomousCornerWake = false
        isDrowsySitting = false
        isFascinatedTracking = false
        isPouncing = false
        pendingClick = nil
        stopRollImmediately()
        triggerOneShot(clip, interruptible: true, blendDuration: 0.03)
        pendingCues.append(.pawTap(intensity: intensity))
    }

    private func computeMotionWindowStats() -> MotionWindowStats? {
        guard motionSamples.count >= 6 else { return nil }

        var reversals = 0
        var lastDir: CGVector?
        var totalPath: Double = 0
        var lastStrokeStart = motionSamples[0].position
        var minX = Double(motionSamples[0].position.x)
        var maxX = minX
        var minY = Double(motionSamples[0].position.y)
        var maxY = minY

        for i in 1..<motionSamples.count {
            let prev = motionSamples[i - 1]
            let curr = motionSamples[i]
            let cx = Double(curr.position.x)
            let cy = Double(curr.position.y)
            minX = min(minX, cx); maxX = max(maxX, cx)
            minY = min(minY, cy); maxY = max(maxY, cy)

            totalPath += hypot(cx - Double(prev.position.x), cy - Double(prev.position.y))

            let strokeX = cx - Double(lastStrokeStart.x)
            let strokeY = cy - Double(lastStrokeStart.y)
            let strokeLen = hypot(strokeX, strokeY)
            if strokeLen >= 16.0 {
                let dir = CGVector(dx: strokeX / strokeLen, dy: strokeY / strokeLen)
                if let prevDir = lastDir {
                    let dot = Double(prevDir.dx * dir.dx + prevDir.dy * dir.dy)
                    if dot < -0.45 {
                        reversals += 1
                    }
                }
                lastDir = dir
                lastStrokeStart = curr.position
            }
        }

        let span = max(0.15, motionSamples.last!.time - motionSamples.first!.time)
        let avgSpeed = totalPath / span
        let oscSpan = hypot(maxX - minX, maxY - minY)

        return MotionWindowStats(
            reversals: reversals,
            totalPath: totalPath,
            avgSpeed: avgSpeed,
            oscSpan: oscSpan,
            minX: minX,
            maxX: maxX,
            minY: minY,
            maxY: maxY
        )
    }

    /// Analyzes cursor motion while resting in the bottom-right corner:
    /// 1. Fast wide-range shake anywhere on screen -> wakes & reuses `isFascinatedTracking`
    ///    left-right head swiveling, then activates cursor-following mode with a pounce.
    /// 2. Gentle rub directly over the cat -> purrs in place without leaving the corner.
    private func analyzeCornerMotion(dt: Double, rawPointerSpeed: Double) {
        if isFascinatedTracking {
            cornerRecallTrackTime += dt
            if rawPointerSpeed < 48.0 {
                fascinatedStillTimer += dt
            } else {
                fascinatedStillTimer = 0
            }

            if let stats = computeMotionWindowStats() {
                if stats.reversals >= 1 {
                    fascinatedNoReverseTimer = 0
                    let midX = (stats.minX + stats.maxX) * 0.5
                    let midY = (stats.minY + stats.maxY) * 0.5
                    let alpha = 1.0 - exp(-6.0 * dt)
                    cornerWaveCenterX += (midX - cornerWaveCenterX) * alpha
                    cornerWaveCenterY += (midY - cornerWaveCenterY) * alpha
                    let axisSpan = cornerWaveUsesVerticalAxis ? (stats.maxY - stats.minY) : (stats.maxX - stats.minX)
                    let targetHalf = max(70.0, axisSpan * 0.5)
                    cornerWaveHalfSpan += (targetHalf - cornerWaveHalfSpan) * alpha
                } else {
                    fascinatedNoReverseTimer += dt
                }
            } else {
                fascinatedNoReverseTimer += dt
            }

            let userStoppedWaving = cornerRecallTrackTime >= 0.45 && (fascinatedStillTimer >= 0.12 || fascinatedNoReverseTimer >= 0.35)
            let continuousShakeComplete = cornerRecallTrackTime >= 1.25
            if userStoppedWaving || continuousShakeComplete {
                finishCornerRecallIntoFollow()
            }
            return
        }

        guard shakeCooldown <= 0 else { return }
        guard let stats = computeMotionWindowStats() else { return }

        // 1. Fast wide-range shake -> wake & enter reused left-right head-tracking before activating follow
        let canInterruptForRecall = (activeOneShot == nil || settlingToSleep || activeOneShot == .wakeUp)
        if canInterruptForRecall &&
            stats.reversals >= 3 &&
            stats.oscSpan >= 180.0 &&
            stats.totalPath >= 450.0 &&
            stats.avgSpeed >= 900.0 {
            cancelCornerActivity()
            activeOneShot = nil
            isAutonomousCornerWake = false
            isFascinatedTracking = true
            isPouncing = false
            isRunningMode = false
            idleDuration = 0
            cornerPhaseElapsed = 0
            isDrowsySitting = false
            drowsySitFactor = 0
            fascinatedStillTimer = 0
            fascinatedNoReverseTimer = 0
            cornerRecallTrackTime = 0
            cornerWaveCenterX = (stats.minX + stats.maxX) * 0.5
            cornerWaveCenterY = (stats.minY + stats.maxY) * 0.5
            let spanX = stats.maxX - stats.minX
            let spanY = stats.maxY - stats.minY
            cornerWaveUsesVerticalAxis = (spanX < 50.0 && spanY >= 80.0)
            cornerWaveHalfSpan = max(70.0, (cornerWaveUsesVerticalAxis ? spanY : spanX) * 0.5)
            targetYaw = -0.28
            switchClip(to: .idle, blendDuration: 0.08)
            return
        }

        // 2. Gentle rub directly over the cat -> purr in place
        if config.reactToShake &&
            activeOneShot != .spinAndFall &&
            activeOneShot != .purrAndTurn &&
            (perchState == .settled || isCornerActivityActive) &&
            isPointerNearCornerCat(pointerPosition) &&
            stats.reversals >= 3 &&
            stats.oscSpan <= 90.0 &&
            stats.totalPath >= 120.0 &&
            stats.avgSpeed >= 220.0 {
            cancelCornerActivity()
            shakeCooldown = 2.0
            idleDuration = 0
            cornerPhaseElapsed = 0
            isAutonomousCornerWake = false
            isDrowsySitting = false
            stopRollImmediately()
            motionSamples.removeAll(keepingCapacity: true)
            triggerOneShot(.purrAndTurn, interruptible: true)
            pendingCues.append(.purr)
        }
    }

    private func finishCornerRecallIntoFollow() {
        isFascinatedTracking = false
        cornerRecallTrackTime = 0.0
        fascinatedStillTimer = 0.0
        fascinatedNoReverseTimer = 0.0
        shakeCooldown = 1.6
        motionSamples.removeAll(keepingCapacity: true)
        perchState = .none
        idleDuration = 0.0
        cornerPhaseElapsed = 0.0
        isDrowsySitting = false
        isAutonomousCornerWake = false
        isPouncing = true
        isRunningMode = true
        runMomentumHold = 0.35
        pendingCornerRecallActivation = true
        pendingCornerRecallPounce = true
        switchClip(to: .run, blendDuration: 0.05)
    }

    private func enterLieDown(fromSitting: Bool, drowsyFactor: Double) {
        sitAnchorPointer = pointerPosition
        let startProgress = fromSitting ? CatAnimations.lieDownSeatedProgress : 0.0
        let eyeCap: Double? = (fromSitting && drowsyFactor > 0.01) ? (1.0 - 0.58 * drowsyFactor) : nil
        triggerOneShot(
            .lieDown,
            interruptible: true,
            blendDuration: fromSitting ? 0.18 : 0.10,
            initialClipTime: startProgress * CatClip.lieDown.duration
        )
        lieDownEyeCap = eyeCap
    }

    private func stopRollImmediately() {
        rollStage = .inactive
        rollCurl = 0
        rollAngle = 0
        rollAngularVelocity = 0
        rollLandingBounce = 0
        scrollIdleTimer = 0
    }

    private func triggerOneShot(
        _ clip: CatClip,
        interruptible: Bool,
        blendDuration: Double = 0.10,
        initialClipTime: Double = 0.0
    ) {
        if !interruptible && activeOneShot != nil { return }
        activeOneShot = clip
        switchClip(to: clip, blendDuration: blendDuration, initialClipTime: initialClipTime)
    }

    private func switchClip(
        to newClip: CatClip,
        blendDuration: Double = 0.10,
        initialClipTime: Double = 0.0
    ) {
        previousPose = lastEvaluatedPose
        blendProgress = 0.0
        activeBlendDuration = blendDuration
        if newClip != .sit {
            drowsySitFactor = 0.0
        }
        if newClip != .lieDown {
            lieDownEyeCap = nil
        }
        currentClip = newClip
        clipTime = initialClipTime
    }

    private func recordMotionSample(position: CGPoint, speed: Double) {
        motionSamples.append(MotionSample(time: clock, position: position, speed: speed))
        let cutoff = clock - 0.62
        while let first = motionSamples.first, first.time < cutoff {
            motionSamples.removeFirst()
        }
    }

    /// 3-tier back-and-forth oscillation analyzer:
    /// 1. Frantic high-speed shake -> `Spin and fall` (dizzy stars)
    /// 2. Tight gentle rub over cat -> `Purr and turn` (hearts & purring)
    /// 3. Wide medium-fast left-right teasing -> `Fascinated Head-Tracking` (planted body + head tracks cursor -> pounces on stop!)
    private func analyzeOscillationAndShake(dt: Double, rawPointerSpeed: Double) {
        // Check exit condition first if already in fascinated head-tracking mode!
        if isFascinatedTracking {
            if rawPointerSpeed < 48.0 {
                fascinatedStillTimer += dt
            } else {
                fascinatedStillTimer = 0
            }

            let distToCursor = hypot(Double(pointerPosition.x - position.x), Double(pointerPosition.y - position.y))
            // Exit immediately into explosive pounce once cursor stops waving (or leaves far without reversing)!
            if fascinatedStillTimer >= 0.085 || (distToCursor > 360.0 && fascinatedNoReverseTimer > 0.30) {
                isFascinatedTracking = false
                fascinatedStillTimer = 0
                fascinatedNoReverseTimer = 0
                motionSamples.removeAll(keepingCapacity: true)
                perchState = .none
                if distToCursor >= 24.0 {
                    isPouncing = true
                    isRunningMode = true
                    runMomentumHold = 0.28
                    switchClip(to: .run, blendDuration: 0.05)
                }
                return
            }
        }

        guard activeOneShot != .spinAndFall && activeOneShot != .purrAndTurn else { return }
        guard motionSamples.count >= 6 else { return }

        var reversals = 0
        var lastDir: CGVector?
        var totalPath: Double = 0
        var lastStrokeStart = motionSamples[0].position
        var minX = Double(motionSamples[0].position.x)
        var maxX = minX
        var minY = Double(motionSamples[0].position.y)
        var maxY = minY

        for i in 1..<motionSamples.count {
            let prev = motionSamples[i - 1]
            let curr = motionSamples[i]
            let cx = Double(curr.position.x)
            let cy = Double(curr.position.y)
            minX = min(minX, cx); maxX = max(maxX, cx)
            minY = min(minY, cy); maxY = max(maxY, cy)

            let segX = cx - Double(prev.position.x)
            let segY = cy - Double(prev.position.y)
            totalPath += hypot(segX, segY)

            let strokeX = cx - Double(lastStrokeStart.x)
            let strokeY = cy - Double(lastStrokeStart.y)
            let strokeLen = hypot(strokeX, strokeY)
            if strokeLen >= 16.0 {
                let dir = CGVector(dx: strokeX / strokeLen, dy: strokeY / strokeLen)
                if let prevDir = lastDir {
                    let dot = Double(prevDir.dx * dir.dx + prevDir.dy * dir.dy)
                    if dot < -0.45 {
                        reversals += 1
                    }
                }
                lastDir = dir
                lastStrokeStart = curr.position
            }
        }

        if isFascinatedTracking {
            if reversals >= 1 {
                fascinatedNoReverseTimer = 0
            } else {
                fascinatedNoReverseTimer += dt
            }
        }

        let span = max(0.15, motionSamples.last!.time - motionSamples.first!.time)
        let avgSpeed = totalPath / span
        let oscSpan = hypot(maxX - minX, maxY - minY)

        // Tier 3: Vigorous frantic shake -> Spin and fall (can upgrade even out of fascinated watch!)
        if config.reactToShake && shakeCooldown <= 0 && reversals >= 4 && totalPath >= 520.0 && avgSpeed >= 1350.0 {
            shakeCooldown = 2.2
            isFascinatedTracking = false
            isPouncing = false
            stopRollImmediately()
            motionSamples.removeAll(keepingCapacity: true)
            triggerOneShot(.spinAndFall, interruptible: true)
            pendingCues.append(.spinDizzy)
            return
        }

        // Tier 1: Tight small rub over the cat -> Purr and turn
        if config.reactToShake && shakeCooldown <= 0 && !isFascinatedTracking &&
            reversals >= 3 && oscSpan <= 80.0 && totalPath >= 120.0 && totalPath < 520.0 && avgSpeed >= 220.0 {
            shakeCooldown = 2.0
            stopRollImmediately()
            motionSamples.removeAll(keepingCapacity: true)
            triggerOneShot(.purrAndTurn, interruptible: true)
            pendingCues.append(.purr)
            return
        }

        // Tier 2: Wider medium-fast left-right teasing -> Planted Fascinated Head-Tracking (`sheet_G` row 1!)
        if !isFascinatedTracking && shakeCooldown <= 0 && activeOneShot == nil &&
            reversals >= 2 && oscSpan >= 85.0 && avgSpeed >= 360.0 && avgSpeed < 1450.0 {
            isFascinatedTracking = true
            isPouncing = false
            isRunningMode = false
            perchState = .none
            idleDuration = 0
            isDrowsySitting = false
            fascinatedStillTimer = 0
            fascinatedNoReverseTimer = 0
            // Bias planted stance toward viewer-front 3/4 so both golden eyes clearly track left & right!
            if abs(Self.shortestAngleDelta(from: yaw, to: 0)) > 1.35 {
                targetYaw = yaw >= 0 ? 0.35 : -0.35
            }
            switchClip(to: .idle, blendDuration: 0.08)
        }
    }

    // MARK: - Ground-Plane Kinematics, Foot-Pinning (`X()`) & Gaze (`MA()`)

    private func screenPosToGroundRig(_ screenCenter: CGPoint) -> (x: Double, z: Double) {
        let rigS = CatProjection.rigScale(for: pixelsPerUnit)
        let sinE = CatRigSpec.sinElev
        let anchorY = Double(screenCenter.y) - pixelsPerUnit * CatProjection.renderAnchorYFactor
        return (Double(screenCenter.x) / rigS, -anchorY / (rigS * sinE))
    }

    private func groundRigToScreenPos(_ gx: Double, _ gz: Double) -> CGPoint {
        let rigS = CatProjection.rigScale(for: pixelsPerUnit)
        let sinE = CatRigSpec.sinElev
        let anchorX = gx * rigS
        let anchorY = -gz * rigS * sinE
        return CGPoint(x: anchorX, y: anchorY + pixelsPerUnit * CatProjection.renderAnchorYFactor)
    }

    private func pointerToGroundRig(_ pointer: CGPoint) -> (x: Double, z: Double) {
        let extra = followMode.offsetPoints
        let scaleFactor = CGFloat(pixelsPerUnit / 34.0)
        let targetPt = CGPoint(x: pointer.x + extra.x * scaleFactor, y: pointer.y + extra.y * scaleFactor)
        let rigS = CatProjection.rigScale(for: pixelsPerUnit)
        let sinE = CatRigSpec.sinElev
        return (Double(targetPt.x) / rigS, -Double(targetPt.y) / (rigS * sinE))
    }

    private func rawScreenPointToGroundRig(_ point: CGPoint) -> (x: Double, z: Double) {
        let rigS = CatProjection.rigScale(for: pixelsPerUnit)
        let sinE = CatRigSpec.sinElev
        return (Double(point.x) / rigS, -Double(point.y) / (rigS * sinE))
    }

    private func resetFootTrackers() {
        feet = [nil, nil, nil, nil]
    }

    /// Critically damped yaw spring ported from `controller.js` (`G()`, `pA.turn = 21, turnMax = 17`).
    private func advanceYawCriticallyDamped(toward goal: Double, dt: Double) {
        var delta = Self.shortestAngleDelta(from: yaw, to: goal)
        if abs(delta) > 2.6 && yawTurnSign == 0 {
            yawTurnSign = sin(yaw) > 0 ? -1.0 : 1.0
        }
        if abs(delta) > 2.4 && yawTurnSign != 0 && (delta >= 0 ? 1.0 : -1.0) != yawTurnSign {
            delta += (.pi * 2.0) * yawTurnSign
        } else {
            yawTurnSign = abs(delta) > 0.6 ? (delta >= 0 ? 1.0 : -1.0) : 0.0
        }
        let turnGain = 21.0
        let accel = turnGain * turnGain * delta - 2.0 * turnGain * yawVelocity
        yawVelocity = min(17.0, max(-17.0, yawVelocity + accel * dt))
        yaw = Self.wrapAngle(yaw + yawVelocity * dt)
    }

    @inline(__always)
    private func smoothQuintic(_ x: Double) -> Double {
        let u = min(max(x, 0.0), 1.0)
        return u * u * u * (10.0 + u * (-15.0 + 6.0 * u))
    }

    @inline(__always)
    private func smoothstep(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
        let u = min(max((x - e0) / (e1 - e0), 0.0), 1.0)
        return u * u * (3.0 - 2.0 * u)
    }

    /// Subtle cursor gaze tracking and tail turn follow-through (`MA()` in `controller.js`).
    private func applyGazeAndInertia(
        _ pose: inout CatPose,
        dt: Double,
        groundPos: (x: Double, z: Double),
        yawVel: Double
    ) {
        let dockGazeTarget = isCornerRestMode ? cornerDockGazeTarget : nil
        let hasDockGaze = dockGazeTarget != nil
        let isIdleLike = (currentClip == .idle || (currentClip == .walk && perchState == .walkingToPerch)) && activeOneShot == nil && !isDragging && rollStage == .inactive
        let sitGazeWeight: Double = isAvoidingTypingInput ? 0.55 : 0.25
        let targetW: Double = (isIdleLike || hasDockGaze) ? 1.0 : ((currentClip == .sit || currentClip == .loading) ? sitGazeWeight : 0.0)
        gazeWeight += (targetW - gazeWeight) * (1.0 - exp(-dt / 0.09))

        // Tail angular inertia spring (4 substeps matching `controller.js`)
        let subDt = dt / 4.0
        let clampedTurn = min(9.0, max(-9.0, yawVel)) * 0.075
        for _ in 0..<4 {
            tailTurnLagV += ((clampedTurn - tailTurnLagX) * 210.0 - tailTurnLagV * 13.0) * subDt
            tailTurnLagX += tailTurnLagV * subDt
        }
        let tailLag = 0.75 * tanh(tailTurnLagX / 0.75) * gazeWeight
        pose.tail.side -= tailLag * 0.6
        pose.tail.curlSide -= tailLag * 1.5

        // Gentle cursor / typing-focus / Dock-target gaze when not overridden by fascinated tracking
        if !isFascinatedTracking && gazeWeight > 0.01 {
            let ptrG: (x: Double, z: Double)
            if let dockTarget = dockGazeTarget {
                ptrG = rawScreenPointToGroundRig(dockTarget)
            } else if isAvoidingTypingInput, let focusPt = typingAvoidanceZone?.focusPoint {
                ptrG = rawScreenPointToGroundRig(focusPt)
            } else {
                ptrG = pointerToGroundRig(pointerPosition)
            }
            let dx = ptrG.x - groundPos.x
            let dz = ptrG.z - groundPos.z
            let dist = hypot(dx, dz)
            var wantYaw = 0.0
            var wantEx = 0.0
            var wantEy = 0.0
            let canTrackGaze = isIdleLike || (isAvoidingTypingInput && currentClip == .sit) || hasDockGaze
            if canTrackGaze && (hasDockGaze || dist > 0.5 * CatRigSpec.pawReachRigUnits) {
                let rel = Self.shortestAngleDelta(from: yaw, to: atan2(dx, dz))
                wantYaw = min(0.85, max(-0.85, rel)) * (abs(rel) > 2.6 ? 0.3 : 1.0)
                wantEx = min(1.0, max(-1.0, rel * 1.4))
                wantEy = -min(0.6, max(0.0, (CatRigSpec.pawReachRigUnits - dist) / CatRigSpec.pawReachRigUnits))
            }
            let alpha = 1.0 - exp(-dt / 0.055)
            gazeHeadYaw += (wantYaw * 0.8 - gazeHeadYaw) * alpha
            gazeEyeX += (wantEx - gazeEyeX) * alpha
            gazeEyeY += (wantEy - gazeEyeY) * alpha

            pose.head.yaw += gazeHeadYaw * gazeWeight
            pose.head.roll -= gazeHeadYaw * 0.12 * gazeWeight
            pose.eyes.lookX = min(1.0, max(-1.0, pose.eyes.lookX + gazeEyeX * gazeWeight))
            pose.eyes.lookY = min(1.0, max(-1.0, pose.eyes.lookY + gazeEyeY * gazeWeight))
        }
    }

    /// World-space IK foot-pinning & procedural alternating paw-stepping (`X()` in `controller.js`).
    /// Keeps planted feet locked to the floor and lifts each paw in a natural alternating arc
    /// as the cat pivots around the cursor dot to the upper-right perch or settles to rest.
    private func applyFootPinning(
        _ pose: inout CatPose,
        dt: Double,
        groundPos: (x: Double, z: Double),
        groundVel: (x: Double, z: Double),
        yawVel: Double,
        isChasing: Bool
    ) {
        let jq = pow(CatRigSpec.sinElev, 0.62)
        let uYaw = yaw + pose.root.yaw
        let c = cos(uYaw)
        let s = sin(uYaw)
        let kx = groundPos.x + pose.root.x
        let kz = groundPos.z + pose.root.z

        let eligibleClip = (
            currentClip == .idle ||
            currentClip == .walk ||
            currentClip == .run ||
            currentClip == .sit ||
            currentClip == .loading
        ) && activeOneShot == nil && !isDragging && rollStage == .inactive
        let airborne = pose.root.y > 1.2 || !eligibleClip

        let isSettling = smoothedGroundSpeed < 14.0 && abs(yawVel) < 0.6 && !isChasing && perchState != .walkingToPerch
        let bodyMotionMag = hypot(groundVel.x, groundVel.z * jq) + abs(yawVel) * 20.0
        let baseStepDur = min(0.17, max(0.09, 0.17 - bodyMotionMag * 2e-4))

        func legValue(_ id: FootID, in p: CatPose) -> CatPose.LegTarget {
            switch id {
            case .fl: return p.legFL
            case .fr: return p.legFR
            case .bl: return p.legBL
            case .br: return p.legBR
            }
        }

        func setLegValue(_ id: FootID, _ value: CatPose.LegTarget, in p: inout CatPose) {
            switch id {
            case .fl: p.legFL = value
            case .fr: p.legFR = value
            case .bl: p.legBL = value
            case .br: p.legBR = value
            }
        }

        var inAirCount = 0
        for f in feet where f?.step != nil { inAirCount += 1 }

        var candidates: [(err: Double, id: FootID)] = []
        candidates.reserveCapacity(4)

        for id in FootID.allCases {
            let leg = legValue(id, in: pose)
            let bx = kx + leg.x * c + leg.z * s
            let bz = kz - leg.x * s + leg.z * c

            var track = feet[id.rawValue] ?? FootTrack(x: bx, z: bz, y: leg.y)
            track.bx = bx
            track.bz = bz
            track.curl = leg.curl

            if airborne || leg.y > 0.9 {
                track.step = nil
                track.down = false
                let decay = exp(-dt / (airborne ? 0.05 : 0.04))
                track.rx *= decay
                track.rz *= decay
                track.h *= decay
            } else if var step = track.step {
                step.u = min(1.0, step.u + dt / step.dur)
                let sq = smoothstep(0.0, 1.0, step.u)
                let retargetW = step.targetX == nil ? 1.0 : (1.0 - smoothstep(0.35, 0.70, step.u))
                let leadX = bx + min(14.0, max(-14.0, groundVel.x * step.dur * 0.6))
                let leadZ = bz + min(14.0, max(-14.0, groundVel.z * step.dur * 0.6))
                step.targetX = (retargetW >= 1.0) ? leadX : (step.targetX! + (leadX - step.targetX!) * retargetW)
                step.targetZ = (retargetW >= 1.0) ? leadZ : (step.targetZ! + (leadZ - step.targetZ!) * retargetW)
                let curX = step.startX + (step.targetX! - step.startX) * sq
                let curZ = step.startZ + (step.targetZ! - step.startZ) * sq
                track.rx = curX - bx
                track.rz = curZ - bz
                let arc = sin(.pi * step.u)
                track.h = step.liftHeight * arc
                track.curl = max(track.curl, 0.5 * arc)
                if step.u >= 1.0 {
                    track.step = nil
                    track.down = true
                    track.h = 0
                } else {
                    track.step = step
                }
            } else {
                if track.down {
                    track.rx = track.x - bx
                    track.rz = track.z - bz
                } else {
                    track.down = true
                }
                track.h *= exp(-dt / 0.03)
                let err = hypot(track.rx, track.rz * jq)
                candidates.append((err, id))
            }
            feet[id.rawValue] = track
        }

        // Largest-error feet step first, alternating pairs (`FL/FR` & `BL/BR`) with at most 2 paws lifted
        candidates.sort { $0.err > $1.err }
        let stepThresh: Double = isSettling ? 2.2 : 9.0
        let stepMax: Double = 17.0 * (currentClip == .run ? 1.4 : 1.0)
        for cand in candidates {
            guard var track = feet[cand.id.rawValue] else { continue }
            let pairStepping = feet[cand.id.pair.rawValue]?.step != nil
            if cand.err > stepMax || (cand.err > stepThresh && inAirCount < 2 && !pairStepping) {
                track.step = FootStep(
                    u: 0,
                    dur: cand.err > stepMax ? baseStepDur * 0.75 : baseStepDur,
                    startX: track.x,
                    startZ: track.z,
                    targetX: nil,
                    targetZ: nil,
                    liftHeight: min(9.0, max(3.0, 3.0 + cand.err * 0.35))
                )
                feet[cand.id.rawValue] = track
                inAirCount += 1
            }
        }

        // Write pinned/stepping world-space paw positions back into cat-local leg targets
        for id in FootID.allCases {
            guard var track = feet[id.rawValue] else { continue }
            var leg = legValue(id, in: pose)
            let wx = track.bx + track.rx
            let wz = track.bz + track.rz
            track.x = wx
            track.z = wz
            track.y = leg.y + track.h
            feet[id.rawValue] = track

            let vx = wx - kx
            let vz = wz - kz
            leg.x = vx * c - vz * s
            leg.z = vx * s + vz * c
            leg.y = track.y
            leg.curl = track.curl
            setLegValue(id, leg, in: &pose)
        }
    }

    // MARK: - Angle Utilities

    public static func wrapAngle(_ angle: Double) -> Double {
        var a = angle.truncatingRemainder(dividingBy: .pi * 2.0)
        if a > .pi { a -= .pi * 2.0 }
        if a < -.pi { a += .pi * 2.0 }
        return a
    }

    public static func shortestAngleDelta(from: Double, to: Double) -> Double {
        wrapAngle(to - from)
    }
}
