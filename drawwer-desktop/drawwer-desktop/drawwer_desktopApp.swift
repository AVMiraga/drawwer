import SwiftUI
import AppKit
import drawwer_coreFFI

@main
struct drawwer_desktopApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    var body: some Scene {
//        Settings {
//            DrawwerSettingsView()
//                .environmentObject(appDelegate.coordinator)
//        }
    }
}

// MARK: - KeyablePanel

/// An NSPanel subclass that can temporarily accept keyboard input.
/// `.nonactivatingPanel` makes `canBecomeKey` return false by default,
/// blocking all keyDown events (typing, Return, Escape) even if the app
/// is active. We gate it behind a flag so normal behaviour is preserved.
final class KeyablePanel: NSPanel {
    var acceptsKeyEvents = false
    override var canBecomeKey: Bool  { acceptsKeyEvents }
    override var canBecomeMain: Bool { false }
}

// MARK: - AppDelegate

final class AppDelegate: NSObject, NSApplicationDelegate {
    let coordinator = AppCoordinator()
    private(set) var panel: KeyablePanel?
    private var statusItem: NSStatusItem?

    // Own the settings window so we control its lifecycle.
    private var settingsWindow: NSWindow?
    private var settingsDelegate: OwnedWindowDelegate?

    // History window
    private var historyWindow: NSWindow?
    private var historyDelegate: OwnedWindowDelegate?

    // Cmd+Z global monitor (only fires when our app is active)
    private var undoMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        coordinator.appDelegate = self
        NSApp.setActivationPolicy(.accessory)
        setupStatusItem()
        setupPanel()
        observeState()
        installUndoMonitor()
        // Best-effort: hydrate the active tab from the shared CLI state file.
        DrawerStateBridge.shared.loadIntoState()
    }

    // MARK: Status Item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem?.button else { return }
        button.image = NSImage(systemSymbolName: "tray.fill", accessibilityDescription: "Drawwer")
        
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.action = #selector(handleStatusItemClick)
        button.target = self
    }

    @objc private func handleStatusItemClick() {
        guard let event = NSApp.currentEvent else { return }
        
        let isRightClick = event.type == .rightMouseUp || event.modifierFlags.contains(.control)
        
        if isRightClick {
            let menu = NSMenu()
            menu.addItem(NSMenuItem(title: "Open Settings", action: #selector(handleOpenSettings), keyEquivalent: "s"))
            menu.addItem(NSMenuItem(title: "History…", action: #selector(handleOpenHistory), keyEquivalent: "h"))
            menu.addItem(NSMenuItem.separator())
            menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
            
            statusItem?.menu = menu
            statusItem?.button?.performClick(nil)
            statusItem?.menu = nil
        } else {
            togglePanel()
        }
    }

    private func observeState() {
        withObservationTracking {
            updateStatusItemIcon(count: DrawwerState.shared.totalFileCount)
        } onChange: {
            Task { @MainActor in self.observeState() }
        }
    }
    
    private func updateStatusItemIcon(count: Int) {
        statusItem?.button?.image = NSImage(
            systemSymbolName: count > 0 ? "tray.full.fill" : "tray.fill",
            accessibilityDescription: "Drawwer"
        )
    }

    // MARK: Panel

    private func setupPanel() {
        let p = KeyablePanel(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 192),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        p.level = .floating
        p.isMovable = false
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let content = DrawwerPanelView()
            .environment(DrawwerState.shared)
            .environmentObject(coordinator)
        p.contentView = NSHostingView(rootView: content)
        self.panel = p
    }

    public func togglePanel() {
        guard let p = panel else { return }
        if p.isVisible {
            p.orderOut(nil)
        } else {
            positionPanel()
            p.makeKeyAndOrderFront(nil)
        }
    }

    private func positionPanel() {
        guard let button = statusItem?.button,
              let bw = button.window,
              let p = panel else { return }

        let rect   = button.convert(button.bounds, to: nil)
        let screen = bw.convertToScreen(rect)

        let w: CGFloat = 480, h: CGFloat = 192
        var x = screen.midX + w / 2
        let y = screen.minY - h - 2

        if let sv = NSScreen.main?.visibleFrame {
            x = max(sv.minX, min(x, sv.maxX - w))
        }
        p.setFrameOrigin(NSPoint(x: x, y: y))
    }

    @objc public func handleOpenSettings() {
        // If already open, just bring it forward.
        if let win = settingsWindow, win.isVisible {
            win.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: false)
            return
        }

        // Build the window once.
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 520),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = "Settings"
        win.isReleasedWhenClosed = false
        win.center()

        let hosting = NSHostingView(rootView: DrawwerSettingsView()
            .environmentObject(coordinator)
            .environment(ConfigService.shared))
        win.contentView = hosting

        // Track close so we can restore the accessory policy.
        let delegate = OwnedWindowDelegate { [weak self] in
            self?.settingsWindow = nil
            self?.settingsDelegate = nil
            self?.maybeRevertToAccessory()
        }
        settingsDelegate = delegate
        win.delegate   = delegate
        settingsWindow = win

        // Become a regular app so the settings window gets proper chrome + focus.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: false)
        win.makeKeyAndOrderFront(nil)
    }

    @objc public func handleOpenHistory() {
        if let win = historyWindow, win.isVisible {
            win.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: false)
            return
        }

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 440),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "History"
        win.isReleasedWhenClosed = false
        win.center()

        let hosting = NSHostingView(rootView: HistoryPanelView())
        win.contentView = hosting

        let delegate = OwnedWindowDelegate { [weak self] in
            self?.historyWindow = nil
            self?.historyDelegate = nil
            self?.maybeRevertToAccessory()
        }
        historyDelegate = delegate
        win.delegate    = delegate
        historyWindow   = win

        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: false)
        win.makeKeyAndOrderFront(nil)

        Task { @MainActor in HistoryService.shared.refresh() }
    }

    private func maybeRevertToAccessory() {
        // Only drop back to accessory once *all* owned windows are gone.
        if settingsWindow == nil && historyWindow == nil {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    // MARK: Cmd+Z

    private func installUndoMonitor() {
        undoMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let isCmdZ = event.modifierFlags.contains(.command)
                && !event.modifierFlags.contains(.shift)
                && event.charactersIgnoringModifiers == "z"
            guard isCmdZ else { return event }

            // Local monitor only fires while our app is active; further gate
            // to our owned windows when one is the key window. If the panel
            // is open but not key (status-bar style), still honor Cmd+Z.
            let key = NSApp.keyWindow
            let ours = key === self.panel
                    || key === self.historyWindow
                    || key === self.settingsWindow
                    || (self.panel?.isVisible == true)
            guard ours else { return event }

            Task { @MainActor in HistoryService.shared.undoLastInSession() }
            return nil
        }
    }

    public func makeKeyPanel() {
        // Unlock key-window capability, activate the app so the panel can
        // become key, then make it key. Order matters: flag → activate → makeKey.
        panel?.acceptsKeyEvents = true
        NSApp.activate(ignoringOtherApps: true)
        panel?.makeKeyAndOrderFront(nil)
    }

    public func resignKeyPanel() {
        // Lock key-window capability back, resign key status, then deactivate
        // so Drawwer disappears from the Dock / app-switcher again.
        panel?.acceptsKeyEvents = false
        panel?.resignKey()
        NSApp.deactivate()
    }

    public func applySpacesBehavior(showOnAllSpaces: Bool) {
        panel?.collectionBehavior = showOnAllSpaces
            ? [.canJoinAllSpaces, .fullScreenAuxiliary]
            : [.fullScreenAuxiliary]
    }

    public func applyAppearance(scheme: String) {
        switch scheme {
        case "light": panel?.appearance = NSAppearance(named: .aqua)
        case "dark":  panel?.appearance = NSAppearance(named: .darkAqua)
        default:      panel?.appearance = nil
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

// MARK: - Settings Window Delegate

final class OwnedWindowDelegate: NSObject, NSWindowDelegate {
    private let onClose: () -> Void
    init(onClose: @escaping () -> Void) { self.onClose = onClose }
    func windowWillClose(_ notification: Notification) { onClose() }
}

// MARK: - Notification Names
//
//extension Notification.Name {
//    // Left for legacy usage or can be removed if strictly converted.
//    static let drawwerOpenSettings    = Notification.Name("drawwerOpenSettings")
//    static let drawwerApplyAppearance = Notification.Name("drawwerApplyAppearance")
//    static let drawwerMakeKeyPanel    = Notification.Name("drawwerMakeKeyPanel")
//    static let drawwerResignKeyPanel  = Notification.Name("drawwerResignKeyPanel")
//}
