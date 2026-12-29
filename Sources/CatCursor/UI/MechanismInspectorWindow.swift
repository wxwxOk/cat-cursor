import SwiftUI
import AppKit
import Combine
import CatCursorCore

/// Standalone native macOS window recreating the tweet video's Mechanism, Sprite sheet,
/// and Try-cursor Playground views with crisp vector styling.
@MainActor
public final class MechanismInspectorWindowController {
    private var window: NSWindow?
    private let settings: AppSettings
    private let onPlayCue: (CatSoundCue) -> Void
    private let onSandboxVolumeMeow: (Float) -> Void

    public init(
        settings: AppSettings,
        onPlayCue: @escaping (CatSoundCue) -> Void,
        onSandboxVolumeMeow: @escaping (Float) -> Void = { _ in }
    ) {
        self.settings = settings
        self.onPlayCue = onPlayCue
        self.onSandboxVolumeMeow = onSandboxVolumeMeow
    }

    public func updateLanguage(_ language: AppLanguage) {
        window?.title = AppStrings(language: language).appName
    }

    public func show() {
        if let existing = window {
            existing.title = AppStrings(language: settings.language).appName
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let content = MechanismInspectorRootView(
            settings: settings,
            onPlayCue: onPlayCue,
            onSandboxVolumeMeow: onSandboxVolumeMeow
        )
        let hosting = NSHostingController(rootView: content)
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.title = AppStrings(language: settings.language).appName
        win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = true
        win.backgroundColor = NSColor(red: 0.918, green: 0.918, blue: 0.918, alpha: 1.0)
        win.minSize = NSSize(width: 640, height: 680)
        win.contentViewController = hosting
        win.center()
        win.isReleasedWhenClosed = false
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = win
    }
}

private enum InspectorTab: String, CaseIterable, Identifiable {
    case playground = "Playground"
    case spriteSheet = "Sprite sheet"
    case mechanism = "Mechanism"

    var id: String { rawValue }

    func localizedTitle(in l10n: AppStrings) -> String {
        switch self {
        case .playground: return l10n.tabPlayground
        case .spriteSheet: return l10n.tabSpriteSheet
        case .mechanism: return l10n.tabMechanism
        }
    }
}

private struct MechanismInspectorRootView: View {
    @ObservedObject var settings: AppSettings
    let onPlayCue: (CatSoundCue) -> Void
    let onSandboxVolumeMeow: (Float) -> Void

    private var l10n: AppStrings {
        AppStrings(language: settings.language)
    }

    @State private var selectedTab: InspectorTab = .mechanism

    // Mechanism state
    @State private var selectedClip: CatClip = .walk
    @State private var isPlaying: Bool = true
    @State private var speedMultiplier: Double = 1.0
    @State private var frameFloat: Double = 0.0
    @State private var directionIndex: Int = 5 // SW 3/4 view matching video!
    @State private var customYaw: Double? = nil
    @State private var showBonesLocal: Bool = false

    // Sprite sheet drill-down state
    @State private var inspectedSheetClip: CatClip? = nil

    private let timer = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    // 8 compass directions around the 3x3 pad (index 0..7 skipping center)
    private let compassArrows: [(symbol: String, yaw: Double)] = [
        ("arrow.up.left", -3 * .pi / 4),
        ("arrow.up", .pi),
        ("arrow.up.right", 3 * .pi / 4),
        ("arrow.left", -.pi / 2),
        ("arrow.right", .pi / 2),
        ("arrow.down.left", -.pi / 4),
        ("arrow.down", 0.0),
        ("arrow.down.right", .pi / 4)
    ]

    private var activeYaw: Double {
        customYaw ?? compassArrows[directionIndex].yaw
    }

    private var currentFrameIndex: Int {
        let count = max(1, selectedClip.frameCount)
        let idx = Int(frameFloat.rounded(.down)) % count
        return idx < 0 ? idx + count : idx
    }

    private var currentProgress: Double {
        if selectedClip.loops {
            return Double(currentFrameIndex) / Double(max(1, selectedClip.frameCount))
        }
        return Double(currentFrameIndex) / Double(max(1, selectedClip.frameCount - 1))
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider().overlay(CatTheme.line)

            Group {
                switch selectedTab {
                case .playground:
                    PlaygroundSandboxView(
                        settings: settings,
                        onPlayCue: onPlayCue,
                        onVolumeSlide: onSandboxVolumeMeow
                    )
                case .spriteSheet:
                    spriteSheetView
                case .mechanism:
                    mechanismView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(CatTheme.ground)
        .onReceive(timer) { _ in
            guard selectedTab == .mechanism && isPlaying else { return }
            let fps = Double(selectedClip.frameCount) / max(0.1, selectedClip.duration)
            frameFloat += (fps * speedMultiplier) / 60.0
            if frameFloat >= Double(selectedClip.frameCount) {
                frameFloat = frameFloat.truncatingRemainder(dividingBy: Double(selectedClip.frameCount))
            }
        }
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                CatMiniPreview(coat: settings.coat, clip: .sit, progress: 0.0, yaw: -.pi / 4.0, ppuRatio: 0.50)
                    .frame(width: 30, height: 30)
                Text(l10n.appName)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(CatTheme.ink)
            }

            Spacer()

            // Language toggle pill
            Button {
                settings.toggleLanguage()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "globe")
                        .font(.system(size: 11, weight: .semibold))
                    Text(settings.language.shortBadge)
                        .font(.system(size: 12, weight: .semibold))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(CatTheme.paper, in: Capsule())
                .overlay(Capsule().stroke(CatTheme.line, lineWidth: 1))
                .foregroundStyle(CatTheme.ink)
            }
            .buttonStyle(.plain)
            .help(l10n.switchLanguageTooltip)

            // Coat quick toggle pill
            Button {
                settings.toggleCoatBlackOrange()
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(settings.coat == .black ? Color(red: 0.91, green: 0.52, blue: 0.18) : CatTheme.ink)
                        .frame(width: 10, height: 10)
                    Text(settings.coat == .black ? l10n.switchToOrangeCat : l10n.switchToBlackCat)
                        .font(.system(size: 12, weight: .semibold))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(CatTheme.paper, in: Capsule())
                .overlay(Capsule().stroke(CatTheme.line, lineWidth: 1))
                .foregroundStyle(CatTheme.ink)
            }
            .buttonStyle(.plain)

            // 3-tab segmented switcher matching the video header
            HStack(spacing: 4) {
                ForEach(InspectorTab.allCases) { tab in
                    let active = selectedTab == tab
                    Button {
                        selectedTab = tab
                    } label: {
                        Text(tab.localizedTitle(in: l10n))
                            .font(.system(size: 13, weight: active ? .bold : .medium))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(active ? CatTheme.paper : Color.clear, in: Capsule())
                            .foregroundStyle(active ? CatTheme.ink : CatTheme.text)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(CatTheme.dim, in: Capsule())
        }
        .padding(.horizontal, 22)
        .padding(.top, 34)
        .padding(.bottom, 14)
    }

    // MARK: - Mechanism View (1:1 to video 00:38 - 00:50)

    private var mechanismView: some View {
        VStack(spacing: 18) {
            // Large centered turntable stage (drag horizontally to smoothly orbit 360°)
            CatMiniPreview(
                coat: settings.coat,
                clip: selectedClip,
                progress: currentProgress,
                yaw: activeYaw,
                ppuRatio: 0.40,
                showBones: showBonesLocal,
                showPlatform: true,
                activeDirection: customYaw == nil ? directionIndex : nil
            )
            .frame(height: 280)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture()
                    .onChanged { value in
                        let base = compassArrows[directionIndex].yaw
                        customYaw = CatStateMachine.wrapAngle(base + Double(value.translation.width) * 0.015)
                    }
            )

            // Clip selector
            VStack(spacing: 9) {
                clipRow([.idle, .walk, .run, .jump, .sit, .loading, .laoWu])
                clipRow([.lieDown, .loaf, .sleep, .wakeUp, .leftPaw, .rightPaw, .bothPaws])
                clipRow([.drag, .spinAndFall, .purrAndTurn, .stretch, .meow, .roll])
            }
            .padding(.horizontal, 20)

            // Bottom Control Deck: 8-dir compass + Transport/Scrubber + Speed + Show bones
            HStack(alignment: .center, spacing: 26) {
                compassPad
                VStack(alignment: .leading, spacing: 14) {
                    // Transport row
                    HStack(spacing: 10) {
                        transportButton(icon: "chevron.left") {
                            isPlaying = false
                            frameFloat = Double((currentFrameIndex - 1 + selectedClip.frameCount) % selectedClip.frameCount)
                        }
                        transportButton(icon: isPlaying ? "pause.fill" : "play.fill") {
                            isPlaying.toggle()
                        }
                        transportButton(icon: "chevron.right") {
                            isPlaying = false
                            frameFloat = Double((currentFrameIndex + 1) % selectedClip.frameCount)
                        }

                        Text(l10n.frameProgress(current: currentFrameIndex + 1, total: selectedClip.frameCount))
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundStyle(CatTheme.text)
                            .padding(.leading, 6)
                    }

                    // Frame scrubber
                    Slider(
                        value: Binding(
                            get: { Double(currentFrameIndex) },
                            set: { newVal in
                                isPlaying = false
                                frameFloat = newVal
                            }
                        ),
                        in: 0...Double(max(1, selectedClip.frameCount - 1)),
                        step: 1
                    )
                    .tint(CatTheme.ink)

                    // Speed pills + Show bones toggle
                    HStack(spacing: 8) {
                        ForEach([0.25, 0.5, 1.0], id: \.self) { spd in
                            let active = abs(speedMultiplier - spd) < 0.01
                            Button {
                                speedMultiplier = spd
                            } label: {
                                Text(spd == 1.0 ? "1x" : "\(spd)x")
                                    .font(.system(size: 12, weight: .bold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(active ? CatTheme.amber : CatTheme.paper, in: Capsule())
                                    .foregroundStyle(CatTheme.ink)
                            }
                            .buttonStyle(.plain)
                        }

                        Spacer()

                        Button {
                            showBonesLocal.toggle()
                        } label: {
                            Text(l10n.showBones)
                                .font(.system(size: 13, weight: .bold))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .background(showBonesLocal ? CatTheme.amber : CatTheme.paper, in: Capsule())
                                .foregroundStyle(CatTheme.ink)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: 380)
            }
            .padding(.horizontal, 28)
            .padding(.top, 6)

            Spacer()
        }
        .padding(.top, 10)
    }

    private func clipRow(_ clips: [CatClip]) -> some View {
        HStack(spacing: 8) {
            ForEach(clips) { clip in
                let active = selectedClip == clip
                Button {
                    selectedClip = clip
                    frameFloat = 0
                    isPlaying = true
                    if clip == .meow { onPlayCue(.meow(pitch: 1.0)) }
                    if clip == .laoWu { onPlayCue(.laoWu) }
                    if clip == .purrAndTurn { onPlayCue(.purr) }
                    if clip == .spinAndFall { onPlayCue(.spinDizzy) }
                } label: {
                    Text(clip.localizedName(in: settings.language))
                        .font(.system(size: 13, weight: active ? .bold : .medium))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(active ? CatTheme.amber : CatTheme.paper, in: Capsule())
                        .foregroundStyle(CatTheme.ink)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var compassPad: some View {
        let gridIndices: [Int?] = [0, 1, 2, 3, nil, 4, 5, 6, 7]
        return LazyVGrid(columns: Array(repeating: GridItem(.fixed(36), spacing: 6), count: 3), spacing: 6) {
            ForEach(0..<9, id: \.self) { slot in
                if let dirIdx = gridIndices[slot] {
                    let active = customYaw == nil && directionIndex == dirIdx
                    Button {
                        customYaw = nil
                        directionIndex = dirIdx
                    } label: {
                        Image(systemName: compassArrows[dirIdx].symbol)
                            .font(.system(size: 13, weight: .bold))
                            .frame(width: 36, height: 36)
                            .background(active ? CatTheme.amber : CatTheme.paper, in: Circle())
                            .foregroundStyle(CatTheme.ink)
                    }
                    .buttonStyle(.plain)
                } else {
                    Circle()
                        .fill(CatTheme.text.opacity(0.35))
                        .frame(width: 7, height: 7)
                        .frame(width: 36, height: 36)
                }
            }
        }
    }

    private func transportButton(icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
                .frame(width: 34, height: 34)
                .background(CatTheme.paper, in: Circle())
                .foregroundStyle(CatTheme.ink)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Sprite Sheet View (1:1 to video 00:51 - 00:54)

    private var spriteSheetView: some View {
        Group {
            if let clip = inspectedSheetClip {
                VStack(spacing: 14) {
                    HStack {
                        Text(clip.localizedName(in: settings.language))
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .foregroundStyle(CatTheme.ink)
                        Spacer()
                        Button {
                            inspectedSheetClip = nil
                        } label: {
                            Text(l10n.allAnimations)
                                .font(.system(size: 13, weight: .semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(CatTheme.paper, in: Capsule())
                                .overlay(Capsule().stroke(CatTheme.line, lineWidth: 1))
                                .foregroundStyle(CatTheme.ink)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 16)

                    ScrollView {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 4), spacing: 16) {
                            ForEach(0..<clip.frameCount, id: \.self) { frameIdx in
                                let progress = Double(frameIdx) / Double(max(1, clip.frameCount - 1))
                                VStack(spacing: 4) {
                                    CatMiniPreview(
                                        coat: settings.coat,
                                        clip: clip,
                                        progress: progress,
                                        yaw: -.pi / 4,
                                        ppuRatio: 0.42
                                    )
                                    .frame(height: 112)
                                    Text("#\(frameIdx + 1)")
                                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(CatTheme.text)
                                }
                                .padding(6)
                                .background(CatTheme.paper.opacity(0.65), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .onTapGesture {
                                    selectedClip = clip
                                    frameFloat = Double(frameIdx)
                                    isPlaying = false
                                    selectedTab = .mechanism
                                }
                            }
                        }
                        .padding(.horizontal, 24)
                        .padding(.bottom, 22)
                    }
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)], spacing: 16) {
                        ForEach(CatClip.allCases) { clip in
                            Button {
                                inspectedSheetClip = clip
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text(clip.localizedName(in: settings.language))
                                            .font(.system(size: 13, weight: .bold))
                                            .foregroundStyle(CatTheme.ink)
                                        Spacer()
                                        Text(l10n.frameCountBadge(clip.frameCount))
                                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                                            .foregroundStyle(CatTheme.text)
                                    }

                                    HStack(spacing: 4) {
                                        ForEach(0..<4, id: \.self) { sample in
                                            let p = Double(sample) / 3.0 * 0.85 + 0.05
                                            CatMiniPreview(
                                                coat: settings.coat,
                                                clip: clip,
                                                progress: p,
                                                yaw: -.pi / 4.0,
                                                ppuRatio: 0.42
                                            )
                                            .frame(maxWidth: .infinity)
                                            .frame(height: 68)
                                        }
                                    }
                                }
                                .padding(12)
                                .background(CatTheme.paper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(20)
                }
            }
        }
    }
}

/// Interactive desktop sandbox inside the Inspector window with a draggable physics yarn ball
/// and live vertical volume bar (hiding native arrow inside the sandbox via standard NSCursor).
private struct PlaygroundSandboxView: View {
    @ObservedObject var settings: AppSettings
    let onPlayCue: (CatSoundCue) -> Void
    let onVolumeSlide: (Float) -> Void

    @State private var yarnPos = CGPoint(x: 420, y: 260)
    @State private var yarnVel = CGVector.zero
    @State private var isDraggingYarn = false
    @State private var volumeLevel: Double = 0.65
    @State private var cursorHiddenBySandbox = false

    private let physicsTimer = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    var body: some View {
        GeometryReader { geo in
            ZStack {
                CatTheme.paper.opacity(0.6)

                // Subtle instruction hint
                VStack {
                    Text(AppStrings(language: settings.language).playgroundHint)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(CatTheme.text)
                        .padding(.top, 16)
                    Spacer()
                }

                // Vertical Volume Bar on the left (matching video 00:24-00:28)
                HStack {
                    VStack(spacing: 0) {
                        ZStack(alignment: .bottom) {
                            Capsule()
                                .fill(Color.white.opacity(0.9))
                                .frame(width: 34, height: 184)
                                .shadow(color: .black.opacity(0.08), radius: 8, y: 3)

                            Capsule()
                                .fill(CatTheme.amber)
                                .frame(width: 34, height: max(34, CGFloat(volumeLevel) * 184))

                            Image(systemName: volumeLevel > 0.02 ? "speaker.wave.2.fill" : "speaker.slash.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(CatTheme.ink)
                                .padding(.bottom, 10)
                        }
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    let clamped = 1.0 - min(max(value.location.y / 184.0, 0), 1)
                                    let prev = volumeLevel
                                    volumeLevel = clamped
                                    if abs(clamped - prev) > 0.05 {
                                        onVolumeSlide(Float(clamped))
                                    }
                                }
                        )
                    }
                    .padding(.leading, 26)
                    Spacer()
                }

                // Interactive golden yarn ball with trailing thread
                YarnBallView()
                    .position(yarnPos)
                    .gesture(
                        DragGesture()
                            .onChanged { value in
                                isDraggingYarn = true
                                let dx = value.location.x - yarnPos.x
                                let dy = value.location.y - yarnPos.y
                                yarnVel = CGVector(dx: dx * 18, dy: dy * 18)
                                yarnPos = value.location
                            }
                            .onEnded { _ in
                                isDraggingYarn = false
                                onPlayCue(.pawTap(intensity: 0.7))
                            }
                    )
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(20)
            .onHover { hovering in
                if hovering && settings.isEnabled && !cursorHiddenBySandbox {
                    NSCursor.hide()
                    cursorHiddenBySandbox = true
                } else if !hovering && cursorHiddenBySandbox {
                    NSCursor.unhide()
                    cursorHiddenBySandbox = false
                }
            }
            .onDisappear {
                if cursorHiddenBySandbox {
                    NSCursor.unhide()
                    cursorHiddenBySandbox = false
                }
            }
            .onReceive(physicsTimer) { _ in
                guard !isDraggingYarn else { return }
                let dt = 1.0 / 60.0
                var nextX = yarnPos.x + yarnVel.dx * dt
                var nextY = yarnPos.y + yarnVel.dy * dt
                let maxX = max(80, geo.size.width - 70)
                let maxY = max(80, geo.size.height - 70)

                if nextX < 64 { nextX = 64; yarnVel.dx = abs(yarnVel.dx) * 0.72 }
                if nextX > maxX { nextX = maxX; yarnVel.dx = -abs(yarnVel.dx) * 0.72 }
                if nextY < 64 { nextY = 64; yarnVel.dy = abs(yarnVel.dy) * 0.72 }
                if nextY > maxY { nextY = maxY; yarnVel.dy = -abs(yarnVel.dy) * 0.72 }

                yarnPos = CGPoint(x: nextX, y: nextY)
                yarnVel.dx *= 0.94
                yarnVel.dy *= 0.94
                if hypot(yarnVel.dx, yarnVel.dy) < 2 { yarnVel = .zero }
            }
        }
    }
}

/// Golden wound yarn ball drawn purely in SwiftUI vector paths.
private struct YarnBallView: View {
    var body: some View {
        ZStack {
            // Trailing wavy yarn thread
            Path { p in
                p.move(to: CGPoint(x: 34, y: 40))
                p.addCurve(to: CGPoint(x: 68, y: 46), control1: CGPoint(x: 46, y: 50), control2: CGPoint(x: 56, y: 34))
            }
            .stroke(CatTheme.amber, style: StrokeStyle(lineWidth: 3.0, lineCap: .round))

            // Main golden yarn sphere
            Circle()
                .fill(CatTheme.amber)
                .frame(width: 44, height: 44)
                .overlay(
                    ZStack {
                        Ellipse().stroke(Color(red: 0.74, green: 0.52, blue: 0.12), lineWidth: 1.6).frame(width: 38, height: 18).rotationEffect(.degrees(28))
                        Ellipse().stroke(Color(red: 0.74, green: 0.52, blue: 0.12), lineWidth: 1.6).frame(width: 38, height: 20).rotationEffect(.degrees(-32))
                        Ellipse().stroke(Color(red: 0.98, green: 0.84, blue: 0.44), lineWidth: 1.4).frame(width: 30, height: 14).rotationEffect(.degrees(6))
                    }
                    .clipShape(Circle())
                )
                .shadow(color: .black.opacity(0.14), radius: 5, y: 3)
        }
        .frame(width: 72, height: 56)
    }
}
