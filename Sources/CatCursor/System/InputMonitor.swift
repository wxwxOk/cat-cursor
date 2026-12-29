import AppKit
import ApplicationServices

/// Global and local macOS mouse, scroll, and shortcut monitor built purely on public AppKit APIs.
@MainActor
public final class InputMonitor {
    public var onLeftClick: ((CGPoint, Int) -> Void)?
    public var onLeftDrag: ((CGPoint) -> Void)?
    public var onLeftUp: (() -> Void)?
    public var onRightClick: ((CGPoint) -> Void)?
    public var onMiddleClick: (() -> Void)?
    public var onScroll: ((Double, Double, Bool, Bool) -> Void)?
    public var onTogglePauseHotkey: (() -> Void)?
    public var onTypingKeyDown: (() -> Void)?
    public var onEscapeKeyDown: (() -> Void)?
    public var shouldHandleLocalMouseEvent: ((NSEvent) -> Bool)?

    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var globalKeyMonitor: Any?
    private var localKeyMonitor: Any?
    private var isStarted = false
    private var lastKnownAccessibilityTrust = false

    public init() {}

    public var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// True when global monitors were registered before Accessibility permission was granted
    /// and should be re-registered once `AXIsProcessTrusted()` becomes `true`.
    public var needsAccessibilityTrustRefresh: Bool {
        isStarted && !lastKnownAccessibilityTrust
    }

    /// Re-registers global monitors once Accessibility trust flips from `false` to `true`
    /// so global click and typing avoidance work immediately without relaunching the app.
    @discardableResult
    public func refreshAccessibilityTrustIfNeeded() -> Bool {
        let trusted = AXIsProcessTrusted()
        if trusted && !lastKnownAccessibilityTrust && isStarted {
            start()
        } else {
            lastKnownAccessibilityTrust = trusted
        }
        return trusted
    }

    public func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    public func start() {
        stop()
        isStarted = true
        lastKnownAccessibilityTrust = AXIsProcessTrusted()

        let mouseMask: NSEvent.EventTypeMask = [
            .leftMouseDown,
            .leftMouseDragged,
            .leftMouseUp,
            .rightMouseDown,
            .otherMouseDown,
            .scrollWheel
        ]

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: mouseMask) { [weak self] event in
            self?.dispatchMouseEvent(event)
        }

        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: mouseMask) { [weak self] event in
            if event.type == .leftMouseUp || (self?.shouldHandleLocalMouseEvent?(event) ?? true) {
                self?.dispatchMouseEvent(event)
            }
            return event
        }

        // Global + local keyboard monitor: ⌘⌥P toggles Pause/Active; regular typing triggers input avoidance.
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.dispatchKeyEvent(event)
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if Self.isPauseHotkey(event) {
                self?.onTogglePauseHotkey?()
                return nil
            }
            self?.dispatchKeyEvent(event)
            return event
        }
    }

    public func stop() {
        isStarted = false
        if let m = globalMouseMonitor { NSEvent.removeMonitor(m); globalMouseMonitor = nil }
        if let m = localMouseMonitor { NSEvent.removeMonitor(m); localMouseMonitor = nil }
        if let m = globalKeyMonitor { NSEvent.removeMonitor(m); globalKeyMonitor = nil }
        if let m = localKeyMonitor { NSEvent.removeMonitor(m); localKeyMonitor = nil }
    }

    private func dispatchMouseEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            onLeftClick?(NSEvent.mouseLocation, event.clickCount)
        case .leftMouseDragged:
            onLeftDrag?(NSEvent.mouseLocation)
        case .leftMouseUp:
            onLeftUp?()
        case .rightMouseDown:
            onRightClick?(NSEvent.mouseLocation)
        case .otherMouseDown:
            onMiddleClick?()
        case .scrollWheel:
            let isPrecise = event.hasPreciseScrollingDeltas
            let isMomentum = !event.momentumPhase.isEmpty
            onScroll?(Double(event.scrollingDeltaX), Double(event.scrollingDeltaY), isPrecise, isMomentum)
        default:
            break
        }
    }

    private func dispatchKeyEvent(_ event: NSEvent) {
        if Self.isPauseHotkey(event) {
            onTogglePauseHotkey?()
            return
        }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        // Escape (without Command/Control/Option) dismisses popups like Spotlight or search bars.
        if event.keyCode == 53 && flags.intersection([.command, .control, .option]).isEmpty {
            onEscapeKeyDown?()
            return
        }

        if Self.isTypingKeyEvent(event, flags: flags) {
            onTypingKeyDown?()
        }
    }

    private static func isPauseHotkey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let wants: NSEvent.ModifierFlags = [.command, .option]
        return flags == wants && event.charactersIgnoringModifiers?.lowercased() == "p"
    }

    private static func isTypingKeyEvent(_ event: NSEvent, flags: NSEvent.ModifierFlags) -> Bool {
        // Ignore app/system shortcuts with Command or Control modifiers.
        if flags.contains(.command) || flags.contains(.control) {
            return false
        }
        // Ignore function, media/help, and page-navigation keys (F1..F20, Help, Home, PageUp, End, PageDown, CapsLock).
        let ignoredKeyCodes: Set<UInt16> = [
            57, // CapsLock
            64, 79, 80, 90, // F17..F20
            96, 97, 98, 99, 100, 101, 103, 105, 106, 107, 109, 111, 113, 118, 120, 122, // F1..F16
            114, 115, 116, 119, 121 // Help, Home, PageUp, End, PageDown
        ]
        if ignoredKeyCodes.contains(event.keyCode) {
            return false
        }
        return true
    }
}
