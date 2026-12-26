import AppKit
import CodeIslandCore
import Combine
import SwiftUI

enum IslandState: Equatable {
    case hidden
    case compact
    case expanded
    case copied
}

final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class IslandController: ObservableObject {
    @Published private(set) var state: IslandState = .hidden
    @Published private(set) var codes: [DetectedCode] = []
    @Published private(set) var selectedIndex: Int = 0

    var selectedCode: DetectedCode? {
        guard codes.indices.contains(selectedIndex) else { return nil }
        return codes[selectedIndex]
    }

    var otherCodeCount: Int {
        max(codes.count - 1, 0)
    }

    private var panel: IslandPanel?
    private var hostingView: NSHostingView<IslandView>?
    private var collapseTask: Task<Void, Never>?
    private var expiryTask: Task<Void, Never>?

    func present(_ detectedCodes: [DetectedCode]) {
        let normalized = detectedCodes.map(normalizedCode).filter { !isExpired($0) }
        guard !normalized.isEmpty else { return }

        var merged = normalized + codes
        merged.sort { $0.detectedAt > $1.detectedAt }

        var seenIDs = Set<String>()
        codes = merged
            .filter { seenIDs.insert($0.id).inserted }
            .prefix(5)
            .map { $0 }
        selectedIndex = 0

        ensurePanel()
        state = .expanded
        refreshPanel()
        scheduleCollapse(after: 8)
        scheduleExpiryCheck()
    }

    func expand() {
        removeExpiredCodes()
        guard selectedCode != nil else {
            hide()
            return
        }

        ensurePanel()
        state = .expanded
        refreshPanel()
        scheduleCollapse(after: 8)
    }

    func collapse() {
        collapseTask?.cancel()
        collapseTask = nil

        guard selectedCode != nil else {
            hide()
            return
        }

        state = .compact
        refreshPanel()
    }

    func copySelected() {
        guard let selectedCode else { return }

        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(selectedCode.code, forType: .string)

        state = .copied
        refreshPanel()
        scheduleCollapse(after: 2)
    }

    func dismissSelected() {
        collapseTask?.cancel()
        guard codes.indices.contains(selectedIndex) else {
            hide()
            return
        }

        codes.remove(at: selectedIndex)
        guard !codes.isEmpty else {
            hide()
            return
        }

        selectedIndex = min(selectedIndex, codes.count - 1)
        state = .expanded
        refreshPanel()
        scheduleCollapse(after: 8)
        scheduleExpiryCheck()
    }

    func showNextCode() {
        guard codes.count > 1 else { return }
        selectedIndex = (selectedIndex + 1) % codes.count
        state = .expanded
        refreshPanel()
        scheduleCollapse(after: 8)
    }

    func clear() {
        collapseTask?.cancel()
        expiryTask?.cancel()
        collapseTask = nil
        expiryTask = nil
        codes = []
        selectedIndex = 0
        hide()
    }

    private func hide() {
        collapseTask?.cancel()
        expiryTask?.cancel()
        collapseTask = nil
        expiryTask = nil
        state = .hidden
        panel?.orderOut(nil)
    }

    private func normalizedCode(_ code: DetectedCode) -> DetectedCode {
        guard code.expiresAt == nil else { return code }
        return DetectedCode(
            id: code.id,
            code: code.code,
            formattedCode: code.formattedCode,
            source: code.source,
            sender: code.sender,
            subject: code.subject,
            receivedAt: code.receivedAt,
            detectedAt: code.detectedAt,
            expiresAt: code.detectedAt.addingTimeInterval(600),
            confidence: code.confidence
        )
    }

    private func isExpired(_ code: DetectedCode, now: Date = Date()) -> Bool {
        guard let expiresAt = code.expiresAt else { return false }
        return expiresAt <= now
    }

    private func removeExpiredCodes() {
        let now = Date()
        codes.removeAll { isExpired($0, now: now) }

        guard !codes.isEmpty else {
            hide()
            return
        }

        selectedIndex = min(selectedIndex, codes.count - 1)
    }

    private func scheduleCollapse(after seconds: Int) {
        collapseTask?.cancel()
        collapseTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.collapse()
        }
    }

    private func scheduleExpiryCheck() {
        expiryTask?.cancel()
        let now = Date()
        guard let nextExpiry = codes.compactMap(\.expiresAt).filter({ $0 > now }).min() else {
            return
        }

        let delay = nextExpiry.timeIntervalSince(now)
        expiryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            guard let self else { return }
            self.removeExpiredCodes()
            if self.state != .hidden {
                if self.selectedCode == nil {
                    self.hide()
                } else {
                    self.refreshPanel()
                    self.scheduleExpiryCheck()
                }
            }
        }
    }

    private func ensurePanel() {
        guard panel == nil else { return }

        let view = IslandView(controller: self)
        let host = NSHostingView(rootView: view)
        host.autoresizingMask = [.width, .height]

        let panel = IslandPanel(
            contentRect: NSRect(x: 0, y: 0, width: 1, height: 1),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovable = false
        panel.isMovableByWindowBackground = false
        panel.animationBehavior = .none
        panel.contentView = host

        self.panel = panel
        self.hostingView = host
    }

    private func refreshPanel() {
        guard let panel, let hostingView else { return }
        guard state != .hidden else {
            panel.orderOut(nil)
            return
        }

        let size = panelSize(for: state)
        guard let screen = targetScreen() else { return }

        let frame = NSRect(
            x: screen.frame.midX - size.width / 2,
            y: screen.frame.maxY - size.height,
            width: size.width,
            height: size.height
        )
        hostingView.frame = NSRect(origin: .zero, size: size)
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
    }

    private func panelSize(for state: IslandState) -> NSSize {
        switch state {
        case .hidden:
            return .zero
        case .compact:
            return NSSize(width: 274, height: 44)
        case .expanded:
            return NSSize(width: 560, height: 168)
        case .copied:
            return NSSize(width: 560, height: 88)
        }
    }

    private func targetScreen() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }
}
