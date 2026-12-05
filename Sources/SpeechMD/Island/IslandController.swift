import AppKit
import SwiftUI

@MainActor
final class IslandController {
    private static let warningSeconds = 3
    private static let resultSeconds = 15

    var onActivate: (() -> Void)?
    var onRecordMeeting: (() -> Void)?
    var onDismissMeeting: (() -> Void)?
    var isVisible = false { didSet { if isVisible != oldValue { render() } } }
    var isProcessing = false { didSet { if isProcessing != oldValue { render() } } }

    var staysVisible = false {
        didSet {
            guard staysVisible != oldValue else { return }
            if staysVisible {
                isVisible = true
            } else if !isSessionActive, result == nil {
                isVisible = false
            }
        }
    }

    var isSessionActive = false {
        didSet {
            guard isSessionActive != oldValue else { return }
            isSessionActive ? startTicker() : stopTicker()
            render()
        }
    }

    var warning: String? {
        didSet {
            guard warning != oldValue else { return }
            render()
            warningDismissal?.cancel()
            guard warning != nil else { return }
            warningDismissal = after(.seconds(Self.warningSeconds)) { island in
                island.warning = nil
                island.settle()
            }
        }
    }

    private var result: String? {
        didSet {
            guard result != oldValue else { return }
            if result != nil { stopTicker() }
            render()
        }
    }

    var meetingPrompt: DetectedCall? { didSet { if meetingPrompt != oldValue { render() } } }

    private var isClosing = false { didSet { if isClosing != oldValue { render() } } }
    private var elapsed: TimeInterval = 0 { didSet { render() } }
    private var placement = IslandPlacement(rawValue: UserDefaults.standard.string(forKey: "islandPlacement") ?? "") ?? .notch {
        didSet { UserDefaults.standard.set(placement.rawValue, forKey: "islandPlacement") }
    }

    private var dragStart: (mouse: NSPoint, origin: NSPoint)?
    private var panel: NSPanel?
    private var hostingView: NSHostingView<DynamicIslandView>?
    private var zonesPanel: NSPanel?
    private var ticker: Timer?
    private var warningDismissal: Task<Void, Never>?
    private var resultDismissal: Task<Void, Never>?

    func hide() {
        if staysVisible {
            isVisible = true
            return
        }
        guard isVisible, !isClosing else {
            isVisible = false
            return
        }
        isClosing = true
        _ = after(.milliseconds(260)) { island in
            island.isClosing = false
            island.isVisible = island.staysVisible
        }
    }

    func flashWarning(_ text: String) {
        warning = text
        isVisible = true
    }

    func showResult(_ text: String) {
        warning = nil
        isClosing = false
        result = text
        isVisible = true
        resultDismissal?.cancel()
        resultDismissal = after(.seconds(Self.resultSeconds)) { $0.dismissResult() }
    }

    func showMeetingPrompt(_ call: DetectedCall) {
        warning = nil
        meetingPrompt = call
        isVisible = true
    }

    func dismissMeetingPrompt() {
        guard meetingPrompt != nil else { return }
        meetingPrompt = nil
        if !isSessionActive, result == nil { isVisible = staysVisible }
    }

    private func dismissResult() {
        resultDismissal?.cancel()
        isClosing = true
        resultDismissal = after(.milliseconds(280)) { island in
            island.result = nil
            island.isClosing = false
            island.settle()
        }
    }

    private func settle() {
        if !isSessionActive { isVisible = staysVisible }
    }

    private func after(_ delay: Duration, _ action: @escaping @MainActor (IslandController) -> Void) -> Task<Void, Never> {
        Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            action(self)
        }
    }

    private func startTicker() {
        elapsed = 0
        ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.elapsed += 1 }
        }
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
        elapsed = 0
    }

    private func render(animated: Bool = false) {
        guard isVisible else {
            panel?.orderOut(nil)
            hostingView = nil
            return
        }
        let panel = self.panel ?? Self.makePanel(ignoresMouse: false)
        self.panel = panel

        let size = contentSize(for: placement)
        let view = DynamicIslandView(
            isListening: isSessionActive,
            elapsed: elapsed,
            notchWidth: notchWidth,
            warning: warning,
            countdownDuration: TimeInterval(result == nil ? Self.warningSeconds : Self.resultSeconds),
            result: result,
            isProcessing: isProcessing,
            isClosing: isClosing,
            placement: placement,
            isVertical: isVertical(placement),
            onCopy: { [weak self] in
                guard let self, let result else { return }
                copyToPasteboard(result)
                resultDismissal?.cancel()
                resultDismissal = after(.milliseconds(420)) { $0.dismissResult() }
            },
            onActivate: { [weak self] in self?.onActivate?() },
            onDragChange: { [weak self] in self?.dragChanged() },
            onDragEnd: { [weak self] moved in self?.dragEnded(moved: moved) },
            meetingPrompt: meetingPrompt,
            onRecordMeeting: { [weak self] in self?.onRecordMeeting?() },
            onDismissMeeting: { [weak self] in self?.onDismissMeeting?() }
        )

        if let hostingView {
            hostingView.rootView = view
        } else {
            let hosting = NSHostingView(rootView: view)
            hosting.wantsLayer = true
            hosting.layer?.backgroundColor = .clear
            hostingView = hosting
            panel.setContentSize(size)
            panel.contentView = hosting
        }

        let frame = NSRect(origin: origin(of: size, at: placement, on: panel.screen ?? notchScreen), size: size)
        if dragStart == nil, panel.frame != frame {
            panel.setFrame(frame, display: true, animate: animated)
        }
        panel.orderFrontRegardless()
    }

    private func isVertical(_ placement: IslandPlacement) -> Bool {
        (placement == .left || placement == .right) && warning == nil && result == nil && meetingPrompt == nil
    }

    private func contentSize(for placement: IslandPlacement) -> NSSize {
        if isVertical(placement) {
            return NSSize(width: DynamicIslandView.height + 24, height: DynamicIslandView.verticalHeight + 24)
        }
        let pillWidth = notchWidth + DynamicIslandView.earWidth + DynamicIslandView.warningEarWidth + 24
        let bubbleHeight = result.map { DynamicIslandView.resultHeight(for: $0, notchWidth: notchWidth) }
            ?? (meetingPrompt == nil ? 0 : DynamicIslandView.meetingPromptHeight)
        return NSSize(
            width: max(pillWidth, DynamicIslandView.resultWidth(notchWidth: notchWidth) + 24),
            height: DynamicIslandView.height + 24 + bubbleHeight
        )
    }

    private func origin(of size: NSSize, at placement: IslandPlacement, on screen: NSScreen) -> NSPoint {
        let area = screen.frame
        return switch placement {
        case .notch: NSPoint(x: area.midX - size.width / 2, y: area.maxY - size.height)
        case .left: NSPoint(x: area.minX, y: area.midY - size.height / 2)
        case .right: NSPoint(x: area.maxX - size.width, y: area.midY - size.height / 2)
        case .bottom: NSPoint(x: area.midX - size.width / 2, y: area.minY)
        }
    }

    private func zone(of placement: IslandPlacement, on screen: NSScreen) -> NSRect {
        let size = contentSize(for: placement)
        return NSRect(origin: origin(of: size, at: placement, on: screen), size: size)
    }

    private func dragChanged() {
        guard let panel else { return }
        let mouse = NSEvent.mouseLocation
        let start = dragStart ?? (mouse, panel.frame.origin)
        dragStart = start
        panel.setFrameOrigin(NSPoint(x: start.origin.x + mouse.x - start.mouse.x, y: start.origin.y + mouse.y - start.mouse.y))
        let screen = panel.screen ?? notchScreen
        showZones(on: screen, active: nearestPlacement(to: panel.frame, on: screen))
    }

    private func dragEnded(moved: Bool) {
        dragStart = nil
        zonesPanel?.orderOut(nil)
        zonesPanel?.contentView = nil
        guard moved, let panel else { return }
        placement = nearestPlacement(to: panel.frame, on: panel.screen ?? notchScreen)
        render(animated: true)
    }

    private func nearestPlacement(to frame: NSRect, on screen: NSScreen) -> IslandPlacement {
        IslandPlacement.allCases.min { first, second in
            let a = zone(of: first, on: screen), b = zone(of: second, on: screen)
            return hypot(frame.midX - a.midX, frame.midY - a.midY) < hypot(frame.midX - b.midX, frame.midY - b.midY)
        } ?? .notch
    }

    private func showZones(on screen: NSScreen, active: IslandPlacement) {
        let zonesPanel = self.zonesPanel ?? Self.makePanel(ignoresMouse: true)
        self.zonesPanel = zonesPanel
        let zones = Dictionary(uniqueKeysWithValues: IslandPlacement.allCases.map { candidate in
            let rect = zone(of: candidate, on: screen)
            return (candidate, CGRect(
                x: rect.minX - screen.frame.minX - 8,
                y: screen.frame.maxY - rect.maxY - 8,
                width: rect.width + 16,
                height: rect.height + 16
            ))
        })
        let view = IslandDropZonesView(zones: zones, active: active)
        if let hosting = zonesPanel.contentView as? NSHostingView<IslandDropZonesView> {
            hosting.rootView = view
        } else {
            zonesPanel.contentView = NSHostingView(rootView: view)
        }
        zonesPanel.setFrame(screen.frame, display: true)
        zonesPanel.orderFrontRegardless()
        panel?.orderFrontRegardless()
    }

    private var notchScreen: NSScreen {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    private var notchWidth: CGFloat {
        guard let left = notchScreen.auxiliaryTopLeftArea, let right = notchScreen.auxiliaryTopRightArea else { return 0 }
        return max(0, right.minX - left.maxX)
    }

    private static func makePanel(ignoresMouse: Bool) -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = ignoresMouse
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.worksWhenModal = true
        return panel
    }
}
