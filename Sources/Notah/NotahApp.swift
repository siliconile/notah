import AppKit
import Carbon
import ServiceManagement
import SwiftUI

final class LaunchAtLogin: ObservableObject {
    static let shared = LaunchAtLogin()
    @Published private(set) var isEnabled = false
    @Published var statusMessage: String?

    private init() {
        refresh()
    }

    func refresh() {
        let status = SMAppService.mainApp.status
        isEnabled = (status == .enabled || status == .requiresApproval)
    }

    func toggle() {
        setEnabled(!isEnabled)
    }

    func setEnabled(_ enable: Bool) {
        statusMessage = nil
        do {
            if enable {
                try SMAppService.mainApp.register()
                if SMAppService.mainApp.status == .requiresApproval {
                    statusMessage = L10n.shared.launchAtLoginApproval
                    SMAppService.openSystemSettingsLoginItems()
                }
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            statusMessage = error.localizedDescription
        }
        refresh()
    }
}

extension Notification.Name {
    static let notahNewNote = Self("Notah.NewNote")
    static let notahFind = Self("Notah.Find")
    static let notahMarkup = Self("Notah.Markup")
}

@main
enum NotahApplication {
    static func main() {
        let app = NSApplication.shared
        let delegate = NotahDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

private final class NotesPanel: NSPanel {
    var onRequestHide: (() -> Void)?
    var didHide: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onRequestHide?()
    }

    override func orderOut(_ sender: Any?) {
        super.orderOut(sender)
        didHide?()
    }
}

private final class EdgeHandlePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class EdgeHandleNSView: NSView {
    var onOpen: (() -> Void)?
    private var tracking: NSTrackingArea?
    private var hovered = false { didSet { needsDisplay = true } }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var isFlipped: Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        NSCursor.pointingHand.set()
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        NSCursor.arrow.set()
    }

    override func mouseDown(with event: NSEvent) {
        onOpen?()
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        // Subtle 1% alpha fill ensures macOS WindowServer delivers clicks across the full hit box.
        NSColor.black.withAlphaComponent(0.01).setFill()
        bounds.fill()

        let tabWidth: CGFloat = hovered ? 4 : 2
        let tabHeight: CGFloat = hovered ? 84 : 70
        let top = (bounds.height - tabHeight) / 2
        let radius: CGFloat = tabWidth / 2

        // Flush to the absolute right edge (Fitts's Law: slam cursor to right edge and click).
        let rect = NSRect(x: bounds.maxX - tabWidth, y: top, width: tabWidth + radius, height: tabHeight)
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

        let fill = hovered
            ? NSColor(srgbRed: 0.22, green: 0.24, blue: 0.27, alpha: 0.94)
            : NSColor(srgbRed: 0.14, green: 0.15, blue: 0.18, alpha: 0.68)
        fill.setFill()
        path.fill()

        let stroke = hovered
            ? NSColor.white.withAlphaComponent(0.38)
            : NSColor.white.withAlphaComponent(0.22)
        stroke.setStroke()
        path.lineWidth = 1
        path.stroke()
    }
}

private final class NotahDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let notes = NotesStore()
    private let vault = VaultStore()
    private var panel: NotesPanel?
    private var edgeHandle: EdgeHandlePanel?
    private var statusItem: NSStatusItem?
    private var hotKey: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?
    private let hotKeyID = EventHotKeyID(signature: 0x4E4F5448, id: 1)

    private static let widthKey = "notahSidePanelWidth"
    private static let edgeHandleKey = "notahShowEdgeHandle"
    private let minPanelWidth: CGFloat = 310
    private let maxPanelWidth: CGFloat = 560
    private var panelWidth: CGFloat = 376
    private var activeScreen: NSScreen?
    private var isAnimatingOut = false
    private var isPanelOpen = false
    private var isResizingPanel = false
    private var autoHideOnDeactivate = true
    private var edgeHandleEnabled = true

    func applicationDidFinishLaunching(_ notification: Notification) {
        let savedWidth = UserDefaults.standard.double(forKey: Self.widthKey)
        if savedWidth >= minPanelWidth && savedWidth <= maxPanelWidth {
            panelWidth = CGFloat(savedWidth)
        }
        if UserDefaults.standard.object(forKey: Self.edgeHandleKey) != nil {
            edgeHandleEnabled = UserDefaults.standard.bool(forKey: Self.edgeHandleKey)
        }

        configureMenus()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "sidebar.right", accessibilityDescription: "Notah")
        item.button?.toolTip = "Notah (⌃⌥⌘ Space)"
        item.button?.target = self
        item.button?.action = #selector(statusClicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem = item
        registerShortcut()

        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(lockVault), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(lockVault), name: NSWorkspace.willSleepNotification, object: nil)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(lockVault), name: NSNotification.Name("com.apple.screenIsLocked"), object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(screenParametersChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)

        showPanel(animated: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showPanel(animated: true)
        return true
    }

    func applicationDidResignActive(_ notification: Notification) {
        if vault.contents != nil { vault.lock() }
        if autoHideOnDeactivate, isPanelOpen, !isResizingPanel, !vault.busy, NSApp.modalWindow == nil, panel?.attachedSheet == nil {
            hidePanel(animated: true)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        notes.flushBeforeClosing() ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        vault.lock()
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let eventHandler { RemoveEventHandler(eventHandler) }
    }

    func windowWillClose(_ notification: Notification) {
        isPanelOpen = false
        vault.lock()
        showEdgeHandle()
    }

    @objc private func lockVault() { vault.lock() }

    @objc private func screenParametersChanged() {
        guard let screen = currentScreen() else { return }
        if isPanelOpen, let panel, panel.isVisible {
            panel.setFrame(openFrame(on: screen), display: true)
        } else {
            positionEdgeHandle(on: screen)
        }
    }

    @objc private func statusClicked() {
        guard NSApp.currentEvent?.type == .rightMouseUp, let item = statusItem, let button = item.button else {
            togglePanel()
            return
        }
        let menu = NSMenu()
        let l10n = L10n.shared
        menu.addItem(command(isPanelOpen ? (l10n.isArabic ? "إخفاء نوتة" : "Hide Notah") : (l10n.isArabic ? "إظهار نوتة" : "Show Notah"), #selector(togglePanel)))
        let autoHideItem = command(l10n.isArabic ? "إغلاق تلقائي عند النقر بالخارج" : "Auto-Hide When Clicking Outside", #selector(toggleAutoHide))
        autoHideItem.state = autoHideOnDeactivate ? .on : .off
        menu.addItem(autoHideItem)
        let edgeItem = command(l10n.isArabic ? "إظهار شريط الفتح الجانبي" : "Show Right-Edge Handle", #selector(toggleEdgeHandle))
        edgeItem.state = edgeHandleEnabled ? .on : .off
        menu.addItem(edgeItem)
        LaunchAtLogin.shared.refresh()
        let loginItem = command(l10n.launchAtLoginTitle, #selector(toggleLaunchAtLogin))
        loginItem.state = LaunchAtLogin.shared.isEnabled ? .on : .off
        menu.addItem(loginItem)
        menu.addItem(command(l10n.isArabic ? "التبديل إلى English" : "Switch to العربية", #selector(toggleLanguage)))
        menu.addItem(.separator())
        menu.addItem(command(l10n.isArabic ? "اختيار مجلد iCloud Drive…" : "Choose iCloud Drive Folder…", #selector(configureSync)))
        menu.addItem(.separator())
        menu.addItem(command(l10n.isArabic ? "إنهاء نوتة" : "Quit Notah", #selector(NSApplication.terminate(_:)), target: NSApp))
        item.menu = menu
        button.performClick(nil)
        item.menu = nil
    }

    @objc private func toggleAutoHide() {
        autoHideOnDeactivate.toggle()
    }

    @objc private func toggleEdgeHandle() {
        edgeHandleEnabled.toggle()
        UserDefaults.standard.set(edgeHandleEnabled, forKey: Self.edgeHandleKey)
        if edgeHandleEnabled && !isPanelOpen {
            showEdgeHandle()
        } else {
            hideEdgeHandle()
        }
    }

    @objc private func toggleLanguage() {
        L10n.shared.toggle()
    }

    @objc private func toggleLaunchAtLogin() {
        LaunchAtLogin.shared.toggle()
        if let message = LaunchAtLogin.shared.statusMessage {
            notes.status = message
        }
    }

    @objc private func togglePanel() {
        if isPanelOpen, let panel, panel.isVisible, !isAnimatingOut {
            hidePanel(animated: true)
        } else {
            showPanel(animated: true)
        }
    }

    @objc private func configureSync() {
        showPanel(animated: false)
        notes.chooseLibrary()
    }

    @objc private func newNote() {
        showPanel(animated: true)
        NotificationCenter.default.post(name: .notahNewNote, object: nil)
    }

    @objc private func find() {
        showPanel(animated: true)
        NotificationCenter.default.post(name: .notahFind, object: nil)
    }

    @objc private func toggleMarkup() {
        notes.showMarkup.toggle()
    }

    private func currentScreen() -> NSScreen? {
        NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) })
            ?? activeScreen
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    private func openFrame(on screen: NSScreen) -> NSRect {
        let visible = screen.visibleFrame
        let clampedWidth = min(max(panelWidth, minPanelWidth), min(maxPanelWidth, visible.width - 40))
        return NSRect(
            x: visible.maxX - clampedWidth,
            y: visible.minY,
            width: clampedWidth,
            height: visible.height
        )
    }

    private func hiddenFrame(on screen: NSScreen) -> NSRect {
        let target = openFrame(on: screen)
        return NSRect(
            x: screen.visibleFrame.maxX + 4,
            y: target.minY,
            width: target.width,
            height: target.height
        )
    }

    private func ensurePanel() -> NotesPanel {
        if let panel { return panel }
        let initial = currentScreen().map { openFrame(on: $0) } ?? NSRect(x: 0, y: 0, width: panelWidth, height: 800)
        let window = NotesPanel(
            contentRect: initial,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.title = "Notah"
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.isMovable = false
        window.isMovableByWindowBackground = false
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.delegate = self
        window.onRequestHide = { [weak self] in self?.hidePanel(animated: true) }
        window.didHide = { [weak self] in self?.vault.lock() }

        let rootView = WorkspaceView(
            notes: notes,
            vault: vault,
            close: { [weak self] in self?.hidePanel(animated: true) },
            onResizeWidth: { [weak self] delta in self?.resizePanel(deltaWidth: delta) },
            onResizeStateChange: { [weak self] resizing in self?.isResizingPanel = resizing }
        )
        let hosting = NSHostingView(rootView: rootView)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        window.contentView = hosting
        panel = window
        return window
    }

    private func resizePanel(deltaWidth: CGFloat) {
        guard let panel, let screen = activeScreen ?? currentScreen() else { return }
        let visible = screen.visibleFrame
        let maxAllowed = min(maxPanelWidth, visible.width - 40)
        let updated = min(max(panelWidth + deltaWidth, minPanelWidth), maxAllowed)
        guard abs(updated - panelWidth) >= 0.5 else { return }
        panelWidth = updated
        UserDefaults.standard.set(Double(panelWidth), forKey: Self.widthKey)
        panel.setFrame(openFrame(on: screen), display: true)
    }

    private func showPanel(animated: Bool) {
        let window = ensurePanel()
        guard let screen = currentScreen() else { return }
        activeScreen = screen
        isAnimatingOut = false
        hideEdgeHandle()

        let targetFrame = openFrame(on: screen)
        let wasVisible = window.isVisible && isPanelOpen
        isPanelOpen = true

        notes.refresh()
        NSApp.activate(ignoringOtherApps: true)

        if !wasVisible && animated {
            window.setFrame(hiddenFrame(on: screen), display: false)
            window.alphaValue = 0.0
            window.makeKeyAndOrderFront(nil)
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.22
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                window.animator().setFrame(targetFrame, display: true)
                window.animator().alphaValue = 1.0
            }
        } else {
            window.setFrame(targetFrame, display: true)
            window.alphaValue = 1.0
            window.makeKeyAndOrderFront(nil)
        }
    }

    private func hidePanel(animated: Bool) {
        guard let window = panel, window.isVisible, !isAnimatingOut else {
            isPanelOpen = false
            showEdgeHandle()
            return
        }
        isPanelOpen = false
        let screen = activeScreen ?? currentScreen()

        guard animated, let screen else {
            window.orderOut(nil)
            showEdgeHandle()
            return
        }

        isAnimatingOut = true
        let offscreen = hiddenFrame(on: screen)
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.18
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            window.animator().setFrame(offscreen, display: true)
            window.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            guard let self else { return }
            self.isAnimatingOut = false
            if !self.isPanelOpen {
                window.orderOut(nil)
                window.alphaValue = 1.0
                self.showEdgeHandle()
            }
        })
    }

    private func ensureEdgeHandle() -> EdgeHandlePanel {
        if let edgeHandle { return edgeHandle }
        let handle = EdgeHandlePanel(
            contentRect: NSRect(x: 0, y: 0, width: 6, height: 96),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        handle.isOpaque = false
        handle.backgroundColor = .clear
        handle.hasShadow = false
        handle.isMovable = false
        handle.hidesOnDeactivate = false
        handle.level = .statusBar
        handle.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let view = EdgeHandleNSView(frame: NSRect(x: 0, y: 0, width: 6, height: 96))
        view.toolTip = L10n.shared.isArabic ? "فتح نوتة (⌃⌥⌘ Space)" : "Open Notah (⌃⌥⌘ Space)"
        view.onOpen = { [weak self] in
            self?.showPanel(animated: true)
        }
        handle.contentView = view
        edgeHandle = handle
        return handle
    }

    private func positionEdgeHandle(on screen: NSScreen) {
        let handle = ensureEdgeHandle()
        let visible = screen.visibleFrame
        let height: CGFloat = 96
        let width: CGFloat = 6
        let frame = NSRect(
            x: visible.maxX - width,
            y: visible.midY - height / 2,
            width: width,
            height: height
        )
        handle.setFrame(frame, display: true)
    }

    private func showEdgeHandle() {
        guard edgeHandleEnabled, !isPanelOpen, let screen = activeScreen ?? currentScreen() else { return }
        positionEdgeHandle(on: screen)
        edgeHandle?.orderFrontRegardless()
    }

    private func hideEdgeHandle() {
        edgeHandle?.orderOut(nil)
    }

    private func registerShortcut() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let target = GetApplicationEventTarget()
        let install = InstallEventHandler(target, { _, event, data in
            guard let event, let data else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<NotahDelegate>.fromOpaque(data).takeUnretainedValue()
            var identifier = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &identifier)
            guard result == noErr, identifier.signature == owner.hotKeyID.signature, identifier.id == owner.hotKeyID.id else {
                return OSStatus(eventNotHandledErr)
            }
            DispatchQueue.main.async { owner.togglePanel() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &eventHandler)

        if install != noErr || RegisterEventHotKey(UInt32(kVK_Space), UInt32(controlKey | optionKey | cmdKey),
                                                    hotKeyID, target, UInt32(kEventHotKeyExclusive), &hotKey) != noErr {
            notes.status = "⌃⌥⌘ Space is unavailable. Open Notah from the menu bar."
        }
    }

    private func configureMenus() {
        let bar = NSMenu()
        let app = NSMenuItem()
        app.submenu = NSMenu(title: "Notah")
        app.submenu?.addItem(command("Show / Hide Notah", #selector(togglePanel)))
        app.submenu?.addItem(command("Choose iCloud Drive Folder…", #selector(configureSync)))
        app.submenu?.addItem(.separator())
        app.submenu?.addItem(command("Quit Notah", #selector(NSApplication.terminate(_:)), key: "q", target: NSApp))
        bar.addItem(app)

        let file = NSMenuItem()
        file.submenu = NSMenu(title: "File")
        file.submenu?.addItem(command("New Note", #selector(newNote), key: "n"))
        bar.addItem(file)

        let edit = NSMenuItem()
        edit.submenu = NSMenu(title: "Edit")
        let commands = [
            ("Undo", "undo:", "z"), ("Redo", "redo:", "Z"),
            ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")
        ]
        for (title, action, key) in commands {
            edit.submenu?.addItem(NSMenuItem(title: title, action: NSSelectorFromString(action), keyEquivalent: key))
        }
        edit.submenu?.addItem(.separator())
        edit.submenu?.addItem(command("Find Notes", #selector(find), key: "f"))
        let markup = command("Show / Hide Markdown Markup", #selector(toggleMarkup), key: "r")
        markup.keyEquivalentModifierMask = [.command, .shift]
        edit.submenu?.addItem(markup)
        bar.addItem(edit)
        NSApp.mainMenu = bar
    }

    private func command(_ title: String, _ action: Selector, key: String = "", target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = target ?? self
        return item
    }
}
