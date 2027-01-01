import AppKit
import SwiftUI
import Combine
import CatCursorCore

/// Coordinates the macOS Menu Bar status item, global overlay window, input/volume monitors,
/// behavioral state machine, audio synthesizer, and Mechanism Inspector window.
@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings: AppSettings
    private let stateMachine: CatStateMachine
    private let overlayWindow = CatOverlayWindow()
    private let pointerDotWindow = PointerDotWindow()
    private let inputMonitor = InputMonitor()
    private let focusedInputMonitor = FocusedInputMonitor()
    private let dockMonitor = DockMonitor()
    private let volumeMonitor = VolumeMonitor()
    private let soundEngine = SoundEngine()
    private var inspectorController: MechanismInspectorWindowController?
    private var cachedCornerAnchor: CGPoint
    private var trustPollFrameCounter: Int = 0

    public override init() {
        let settings = AppSettings()
        self.settings = settings
        let ppu = CatOverlayWindow.basePixelsPerUnit * settings.sizeScale
        let initialCorner = Self.computeCornerAnchor(pixelsPerUnit: ppu)
        self.cachedCornerAnchor = initialCorner
        let pointer = NSEvent.mouseLocation
        self.stateMachine = CatStateMachine(
            initialPosition: settings.followMode == .cornerRest ? initialCorner : pointer,
            config: CatBehaviorConfig(
                reactToVolume: settings.reactToVolume,
                reactToShake: settings.reactToShake,
                reactToScroll: settings.reactToScroll,
                idleSleepEnabled: settings.idleSleepEnabled,
                avoidTypingInput: settings.avoidTypingInput,
                cornerPlayEnabled: settings.cornerPlayEnabled
            ),
            followMode: settings.followMode,
            pixelsPerUnit: ppu,
            cornerAnchor: initialCorner,
            cornerEnvironment: dockMonitor.latestEnvironment
        )
        super.init()
    }

    private func getOrCreateInspectorController() -> MechanismInspectorWindowController {
        if let existing = inspectorController {
            return existing
        }
        let controller = MechanismInspectorWindowController(
            settings: settings,
            onPlayCue: { [weak self] cue in
                self?.soundEngine.play(cue)
            },
            onSandboxVolumeMeow: { [weak self] vol in
                guard let self else { return }
                if !self.settings.isEnabled { self.settings.isEnabled = true }
                self.stateMachine.handleVolumeChange(volume: vol, muted: vol <= 0.01)
            }
        )
        inspectorController = controller
        return controller
    }

    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private enum Suspension { case screens, sleep, session }
    private var suspensions: Set<Suspension> = []
    private var renderingActive: Bool { settings.isEnabled && suspensions.isEmpty }
    private var frameTimer: Timer?
    private var lastFrameTimestamp: CFTimeInterval = CACurrentMediaTime()
    private var cancellables: Set<AnyCancellable> = []

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupMenuBar()
        bindSettings()
        setupMonitors()
    }

    public func applicationWillTerminate(_ notification: Notification) {
        frameTimer?.invalidate()
        inputMonitor.stop()
        focusedInputMonitor.stop()
        dockMonitor.stop()
        volumeMonitor.stop()
        soundEngine.stopAll()
        overlayWindow.hide()
        pointerDotWindow.hide()
    }

    // MARK: - Menu Bar Setup

    private func setupMenuBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = MenuBarIconRenderer.makeMenuBarTemplateIcon(isPaused: !settings.isEnabled)
            button.toolTip = AppStrings(language: settings.language).appName
            button.action = #selector(togglePopover(_:))
            button.target = self
        }
        statusItem = item

        popover.behavior = .transient
        popover.animates = true
        refreshPopoverContent()
    }

    private func refreshPopoverContent() {
        _ = inputMonitor.refreshAccessibilityTrustIfNeeded()
        let view = MenuBarPopoverView(
            settings: settings,
            isAccessibilityTrusted: inputMonitor.isAccessibilityTrusted,
            onTriggerClip: { [weak self] clip in
                guard let self else { return }
                if !self.settings.isEnabled {
                    self.settings.isEnabled = true
                }
                self.stateMachine.triggerManualClip(clip)
            },
            onTriggerCornerActivity: { [weak self] kind in
                guard let self else { return }
                if !self.settings.isEnabled {
                    self.settings.isEnabled = true
                }
                if self.settings.followMode != .cornerRest {
                    self.settings.followMode = .cornerRest
                }
                self.dockMonitor.refreshNow()
                self.stateMachine.updateCornerEnvironment(self.dockMonitor.latestEnvironment)
                self.stateMachine.triggerCornerActivity(kind)
            },
            onOpenInspector: { [weak self] in
                self?.popover.performClose(nil)
                self?.getOrCreateInspectorController().show()
            },
            onOpenAccessibility: { [weak self] in
                self?.inputMonitor.openAccessibilitySettings()
            },
            onQuit: {
                NSApp.terminate(nil)
            }
        )
        popover.contentViewController = NSHostingController(rootView: view)
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        guard let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            refreshPopoverContent()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    // MARK: - Settings & Monitor Wiring

    private func bindSettings() {
        syncSettingsToSubsystems()

        settings.didChange
            .sink { [weak self] in
                self?.syncSettingsToSubsystems()
            }
            .store(in: &cancellables)

        // Sleep and screen notifications can overlap. Resume only when all
        // reasons have cleared, regardless of the order of wake notifications.
        observeSuspension(.screens, start: NSWorkspace.screensDidSleepNotification, end: NSWorkspace.screensDidWakeNotification)
        observeSuspension(.sleep, start: NSWorkspace.willSleepNotification, end: NSWorkspace.didWakeNotification)
        observeSuspension(.session, start: NSWorkspace.sessionDidResignActiveNotification, end: NSWorkspace.sessionDidBecomeActiveNotification)

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in
                self?.refreshCornerAnchor()
            }
            .store(in: &cancellables)
    }

    private func observeSuspension(_ reason: Suspension, start: Notification.Name, end: Notification.Name) {
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [start, end] {
            workspace.publisher(for: name)
                .sink { [weak self] _ in
                    guard let self else { return }
                    let wasActive = self.suspensions.isEmpty
                    if name == start { self.suspensions.insert(reason) }
                    else { self.suspensions.remove(reason) }
                    guard wasActive != self.suspensions.isEmpty else { return }
                    self.syncSettingsToSubsystems()
                }
                .store(in: &cancellables)
        }
    }

    private static func computeCornerAnchor(pixelsPerUnit: Double) -> CGPoint {
        let screen = NSScreen.screens.first ?? NSScreen.main
        let visibleFrame = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        return CatStateMachine.cornerAnchor(in: visibleFrame, pixelsPerUnit: pixelsPerUnit)
    }

    private func refreshCornerAnchor() {
        let ppu = CatOverlayWindow.basePixelsPerUnit * settings.sizeScale
        let visibleFrame = dockMonitor.latestEnvironment.screenVisibleFrame
        if visibleFrame.width >= 100, visibleFrame.height >= 100 {
            cachedCornerAnchor = CatStateMachine.cornerAnchor(in: visibleFrame, pixelsPerUnit: ppu)
        } else {
            cachedCornerAnchor = Self.computeCornerAnchor(pixelsPerUnit: ppu)
        }
    }

    private func syncSettingsToSubsystems() {
        refreshCornerAnchor()
        soundEngine.coat = settings.coat
        soundEngine.soundPolicy = settings.soundPolicy
        soundEngine.masterVolume = Float(settings.soundVolume)
        stateMachine.config = CatBehaviorConfig(
            reactToVolume: settings.reactToVolume,
            reactToShake: settings.reactToShake,
            reactToScroll: settings.reactToScroll,
            idleSleepEnabled: settings.idleSleepEnabled,
            avoidTypingInput: settings.avoidTypingInput,
            cornerPlayEnabled: settings.cornerPlayEnabled
        )
        let shouldMonitorDock = renderingActive && settings.followMode == .cornerRest
        dockMonitor.setActive(shouldMonitorDock)
        if shouldMonitorDock {
            stateMachine.updateCornerEnvironment(dockMonitor.latestEnvironment)
        }
        if !settings.isEnabled || !settings.avoidTypingInput {
            focusedInputMonitor.resetSession()
            stateMachine.clearTypingAvoidance()
        }
        statusItem?.button?.image = MenuBarIconRenderer.makeMenuBarTemplateIcon(isPaused: !settings.isEnabled)
        statusItem?.button?.toolTip = AppStrings(language: settings.language).appName
        inspectorController?.updateLanguage(settings.language)
        if renderingActive {
            if frameTimer == nil { startAnimationLoop() }
            overlayWindow.show()
            if !settings.followMode.followsCursor {
                pointerDotWindow.hide()
            }
        } else {
            frameTimer?.invalidate()
            frameTimer = nil
            soundEngine.syncState(clip: .idle, coat: settings.coat, dt: 1.0 / 60.0, active: false)
            overlayWindow.hide()
            pointerDotWindow.hide()
        }
    }

    private func setupMonitors() {
        inputMonitor.shouldHandleLocalMouseEvent = { [weak self] event in
            guard let self, let win = event.window else { return true }
            if let popoverWin = self.popover.contentViewController?.view.window, win === popoverWin {
                return false
            }
            if let statusWin = self.statusItem?.button?.window, win === statusWin {
                return false
            }
            return true
        }
        inputMonitor.onLeftClick = { [weak self] point in
            guard let self, self.settings.isEnabled else { return }
            self.focusedInputMonitor.resetSession()
            self.stateMachine.handleLeftClick(at: point)
        }
        inputMonitor.onLeftDrag = { [weak self] point in
            guard let self, self.settings.isEnabled else { return }
            self.focusedInputMonitor.resetSession()
            self.stateMachine.handleLeftDrag(to: point)
        }
        inputMonitor.onLeftUp = { [weak self] in
            guard let self else { return }
            self.stateMachine.handleLeftUp()
        }
        inputMonitor.onRightClick = { [weak self] in
            guard let self, self.settings.isEnabled else { return }
            self.focusedInputMonitor.resetSession()
            self.stateMachine.handleRightClick()
        }
        inputMonitor.onMiddleClick = { [weak self] in
            guard let self, self.settings.isEnabled else { return }
            self.focusedInputMonitor.resetSession()
            self.stateMachine.handleMiddleClick()
        }
        inputMonitor.onScroll = { [weak self] dx, dy, isPrecise, isMomentum in
            guard let self, self.settings.isEnabled else { return }
            self.focusedInputMonitor.resetSession()
            self.stateMachine.handleScroll(
                deltaX: dx,
                deltaY: dy,
                isPrecise: isPrecise,
                isMomentum: isMomentum
            )
        }
        inputMonitor.onTypingKeyDown = { [weak self] in
            guard let self, self.settings.isEnabled, self.settings.avoidTypingInput else { return }
            self.focusedInputMonitor.notifyTypingKeystroke(pointerLocation: NSEvent.mouseLocation)
        }
        inputMonitor.onEscapeKeyDown = { [weak self] in
            guard let self else { return }
            self.focusedInputMonitor.resetSession()
            self.stateMachine.clearTypingAvoidance()
        }
        inputMonitor.onTogglePauseHotkey = { [weak self] in
            self?.settings.isEnabled.toggle()
        }
        inputMonitor.start()

        focusedInputMonitor.onAvoidanceZone = { [weak self] zone in
            guard let self, self.settings.isEnabled, self.settings.avoidTypingInput else { return }
            self.stateMachine.handleTypingAvoidance(zone)
        }
        focusedInputMonitor.onClearAvoidance = { [weak self] in
            self?.stateMachine.clearTypingAvoidance()
        }
        focusedInputMonitor.start()

        dockMonitor.onEnvironmentUpdate = { [weak self] env in
            guard let self else { return }
            self.stateMachine.updateCornerEnvironment(env)
            self.refreshCornerAnchor()
        }
        dockMonitor.setActive(renderingActive && settings.followMode == .cornerRest)

        volumeMonitor.onVolumeChange = { [weak self] volume, muted in
            guard let self, self.settings.isEnabled else { return }
            self.stateMachine.handleVolumeChange(volume: volume, muted: muted)
        }
        volumeMonitor.start()
    }

    // MARK: - 60Hz Main Loop (runs across modal/menu tracking via `.common` mode)

    private func startAnimationLoop() {
        lastFrameTimestamp = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            // The timer runs exclusively on RunLoop.main.
            MainActor.assumeIsolated { self?.stepFrame() }
        }
        RunLoop.main.add(timer, forMode: .common)
        frameTimer = timer
    }

    private func stepFrame() {
        let now = CACurrentMediaTime()
        let dt = now - lastFrameTimestamp
        lastFrameTimestamp = now

        guard renderingActive else { return }

        // Periodically detect newly granted Accessibility trust so global typing/click monitors activate live.
        if inputMonitor.needsAccessibilityTrustRefresh {
            trustPollFrameCounter += 1
            if trustPollFrameCounter >= 120 {
                trustPollFrameCounter = 0
                if inputMonitor.refreshAccessibilityTrustIfNeeded() && settings.followMode == .cornerRest {
                    dockMonitor.refreshNow()
                }
            }
        } else if trustPollFrameCounter != 0 {
            trustPollFrameCounter = 0
        }

        let pointer = NSEvent.mouseLocation
        let ppu = CatOverlayWindow.basePixelsPerUnit * settings.sizeScale

        // Safety fallback: if a global leftMouseUp occurred over a secure window, exit drag cleanly
        if stateMachine.isDragging && (NSEvent.pressedMouseButtons & 1) == 0 {
            stateMachine.handleLeftUp()
        }

        stateMachine.updatePointer(
            pointer,
            followMode: settings.followMode,
            pixelsPerUnit: ppu,
            cornerAnchor: cachedCornerAnchor
        )

        let wasAvoidingTyping = stateMachine.isAvoidingTypingInput
        let snapshot = stateMachine.tick(dt: dt)
        if wasAvoidingTyping && !snapshot.isAvoidingTypingInput {
            focusedInputMonitor.resetSession()
        }
        if snapshot.didActivateFollowFromCorner && !settings.followMode.followsCursor {
            settings.activateCursorFollow()
            stateMachine.updatePointer(
                pointer,
                followMode: settings.followMode,
                pixelsPerUnit: ppu,
                cornerAnchor: cachedCornerAnchor
            )
        }
        soundEngine.syncState(
            clip: snapshot.clip,
            coat: settings.coat,
            dt: dt,
            active: settings.isEnabled
        )
        for cue in snapshot.soundCues {
            // Loops & state-edge audio (`purr`, `roll`, `fall`, `sleep`, `rub`, `drop`) are driven by `syncState`.
            switch cue {
            case .meow, .pawTap, .wakeStretch:
                soundEngine.play(cue)
            case .purr, .spinDizzy, .rollWhoosh:
                break
            }
        }

        overlayWindow.update(
            snapshot: snapshot,
            settings: settings
        )
        pointerDotWindow.update(
            pointerScreenPos: pointer,
            style: settings.pointerDotStyle,
            enabled: settings.isEnabled && settings.followMode.followsCursor && !snapshot.isAvoidingTypingInput
        )
    }
}
