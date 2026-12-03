import AppKit
import SwiftUI

/// A borderless panel that hangs from the snowflake like the system's own menu bar
/// extras. It becomes key without activating Snowy, so the app in front stays in front.
private final class SnowyPanelWindow: NSPanel {
    var onEscape: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        // Escape steps back a page, then closes. Menus opened from the panel track their own keys.
        if event.type == .keyDown, event.keyCode == 53,
           event.modifierFlags.intersection([.command, .option, .control]).isEmpty {
            onEscape?()
            return
        }
        super.sendEvent(event)
    }
}

@MainActor
final class MenuBarPanelController: NSObject, NSWindowDelegate, NSMenuDelegate {
    static let width: CGFloat = 320
    private static let gapBelowMenuBar: CGFloat = 5
    private static let screenMargin: CGFloat = 8
    private static let glassCornerRadius: CGFloat = 18

    private let statusItem: NSStatusItem
    private let panel: SnowyPanelWindow
    private let hosting: NSHostingController<AnyView>
    private var clickMonitor: Any?
    private var spaceObserver: NSObjectProtocol?
    private var contentHeight: CGFloat = 0
    private var pendingHeight: CGFloat?
    private var closeGeneration = 0
    private var lastAutomaticClose: CFTimeInterval = -.infinity
    private(set) var isOpen = false

    /// While pinned (the walkthrough), outside clicks don't close the panel, so people can try things.
    var isPinned = false
    var onOpen: (() -> Void)?
    var onClose: (() -> Void)?
    var onEscape: (() -> Void)?
    var makeContextMenu: (() -> NSMenu?)?

    var screen: NSScreen? { statusItem.button?.window?.screen ?? NSScreen.main }

    init<Content: View>(rootView: Content) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        hosting = NSHostingController(rootView: AnyView(rootView))
        hosting.sizingOptions = []
        panel = SnowyPanelWindow(contentRect: CGRect(x: 0, y: 0, width: Self.width, height: 420),
                                 styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: true)
        super.init()
        configureStatusItem()
        configurePanel()
    }

    private func configureStatusItem() {
        guard let button = statusItem.button else { return }
        button.image = NSImage(systemSymbolName: "snowflake", accessibilityDescription: "Snowy")
        button.image?.isTemplate = true
        button.toolTip = "Snowy"
        button.target = self
        button.action = #selector(statusItemPressed(_:))
        button.sendAction(on: [.leftMouseDown, .rightMouseDown])
    }

    private func configurePanel() {
        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.becomesKeyOnlyIfNeeded = false
        panel.worksWhenModal = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.delegate = self
        panel.onEscape = { [weak self] in self?.onEscape?() }
        panel.setAccessibilityLabel("Snowy")

        let content = hosting.view
        content.autoresizingMask = [.width, .height]
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = Self.glassCornerRadius
            glass.contentView = content
            // The window server cuts the shadow from the panel's pixels, and the glass fills its whole
            // rectangle there. Clipping it to its own corners keeps a square shadow from showing.
            let clip = NSView()
            clip.wantsLayer = true
            clip.layer?.cornerRadius = Self.glassCornerRadius
            clip.layer?.cornerCurve = .continuous
            clip.layer?.masksToBounds = true
            glass.frame = clip.bounds
            glass.autoresizingMask = [.width, .height]
            clip.addSubview(glass)
            panel.contentView = clip
        } else {
            let material = NSVisualEffectView()
            material.material = .menu
            material.blendingMode = .behindWindow
            material.state = .active
            material.maskImage = Self.roundedMask(radius: 12)
            content.frame = material.bounds
            material.addSubview(content)
            panel.contentView = material
        }
    }

    private static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: CGSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }

    // MARK: Status item

    @objc private func statusItemPressed(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseDown || event?.modifierFlags.contains(.control) == true {
            showContextMenu()
        } else if !isOpen, CACurrentMediaTime() - lastAutomaticClose < 0.3 {
            // This same click took key focus from the panel and closed it; don't reopen.
            return
        } else {
            toggle()
        }
    }

    private func showContextMenu() {
        guard let menu = makeContextMenu?(), let button = statusItem.button else { return }
        close()
        menu.delegate = self
        statusItem.menu = menu
        button.performClick(nil)
    }

    func menuDidClose(_ menu: NSMenu) {
        statusItem.menu = nil
    }

    func setDimmed(_ dimmed: Bool) {
        statusItem.button?.appearsDisabled = dimmed
    }

    // MARK: Showing and hiding

    func toggle() {
        if isOpen { close() } else { show() }
    }

    func show() {
        if isOpen {
            panel.makeKeyAndOrderFront(nil)
            return
        }
        isOpen = true
        closeGeneration += 1
        onOpen?()
        hosting.view.layoutSubtreeIfNeeded()
        let measured = hosting.sizeThatFits(in: CGSize(width: Self.width, height: 0)).height
        if measured > 1 { contentHeight = measured }
        panel.setFrame(frame(forHeight: contentHeight > 1 ? contentHeight : 480), display: false)
        fitContentToPanel()
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            panel.animator().alphaValue = 1
        }
        statusItem.button?.highlight(true)
        installMonitors()
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        isPinned = false
        removeMonitors()
        statusItem.button?.highlight(false)
        closeGeneration += 1
        let generation = closeGeneration
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.1
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.closeGeneration == generation else { return }
                self.panel.orderOut(nil)
                self.panel.alphaValue = 1
            }
        })
        onClose?()
    }

    /// The SwiftUI content reports its natural height; the panel keeps its top edge under the menu bar.
    /// Like a native menu, it changes size at once: an animated window frame stretches the content.
    ///
    /// SwiftUI reports the height from inside its own layout pass. Resizing the window there can leave
    /// the SwiftUI view at its old size, so the new height is applied on the next turn of the run loop.
    func contentHeightChanged(_ height: CGFloat) {
        guard height > 1 else { return }
        let isScheduled = pendingHeight != nil
        pendingHeight = height
        guard !isScheduled else { return }
        DispatchQueue.main.async { [weak self] in self?.applyPendingHeight() }
    }

    private func applyPendingHeight() {
        guard let height = pendingHeight else { return }
        pendingHeight = nil
        guard abs(height - contentHeight) > 0.5 else { return }
        contentHeight = height
        guard isOpen else { return }
        panel.setFrame(frame(forHeight: height), display: true)
    }

    /// The glass doesn't reliably resize its content view along with the window, which left pages
    /// drawn at the previous page's height. The SwiftUI view is fitted to the panel by hand instead.
    private func fitContentToPanel() {
        guard let container = panel.contentView, let holder = hosting.view.superview else { return }
        let target = holder.convert(container.bounds, from: container)
        if hosting.view.frame != target { hosting.view.frame = target }
        // The window server cuts the shadow from what the panel last drew, so recut it at the new size.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isOpen else { return }
            self.panel.invalidateShadow()
        }
    }

    private func frame(forHeight requested: CGFloat) -> CGRect {
        let width = Self.width
        let screen = self.screen ?? NSScreen.screens.first
        let bounds = screen?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let visible = screen?.visibleFrame ?? bounds
        var top = visible.maxY - Self.gapBelowMenuBar
        var x = visible.maxX - width - Self.screenMargin
        if let button = statusItem.button, let window = button.window {
            let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
            if bounds.intersects(anchor) {
                top = anchor.minY - Self.gapBelowMenuBar
                x = anchor.minX - 10
            }
        }
        x = min(max(x, bounds.minX + Self.screenMargin), bounds.maxX - width - Self.screenMargin)
        let height = ceil(min(requested, top - visible.minY - Self.screenMargin))
        return CGRect(x: round(x), y: round(top - height), width: width, height: height)
    }

    // MARK: Dismissal

    private func installMonitors() {
        removeMonitors()
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.closeUnlessPinned() }
        }
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.closeUnlessPinned() }
        }
    }

    private func removeMonitors() {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
        spaceObserver = nil
    }

    private func closeUnlessPinned() {
        guard isOpen, !isPinned else { return }
        lastAutomaticClose = CACurrentMediaTime()
        close()
    }

    func windowDidResize(_ notification: Notification) {
        fitContentToPanel()
    }

    func windowDidResignKey(_ notification: Notification) {
        closeUnlessPinned()
    }
}
