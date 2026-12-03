import AppKit
import SnowCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var coordinator: DesktopCoordinator?
    private let model = SnowyPanelModel()
    private let decorationSettings = DecorationSettings()
    private let updater = AppDelegate.makeUpdater()
    private var panel: MenuBarPanelController?
    private var sceneEditor: SceneEditorWindowController?
    private var updateCheckTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Read the persisted domain before coordinator startup can write settings.
        let defaults = UserDefaults.standard
        let domainName = Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName
        let shouldShowWelcome = FirstLaunchPolicy.shouldPresent(in: defaults, domainName: domainName)
        configurePanel()
        updater.start()

        let timer = Timer(timeInterval: 1800, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updater.probeForUpdates() }
        }
        RunLoop.main.add(timer, forMode: .common)
        updateCheckTimer = timer

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.updater.probeForUpdates() }
        }
        do {
            let coordinator = try DesktopCoordinator()
            self.coordinator = coordinator
            coordinator.onStateChange = { [weak self] in self?.syncState() }
            decorationSettings.onChange = { [weak coordinator] configuration in
                coordinator?.setDecorations(configuration)
            }
            decorationSettings.desktops = coordinator.editorDesktops
            decorationSettings.onEditorVisibility = { [weak coordinator] visible in
                coordinator?.setEditorVisible(visible)
            }
            coordinator.onDesktopGeometryChange = { [weak self] desktops in
                self?.decorationSettings.desktops = desktops
            }
            decorationSettings.apply()
        } catch {
            model.markUnavailable()
        }
        syncState()
        if coordinator != nil {
            FirstLaunchPolicy.markConsidered(in: defaults)
            if shouldShowWelcome {
                // Give the status item a moment to take its place in the menu bar.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.presentWelcome() }
            }
        }
        #if DEBUG
        openDebugPageIfRequested()
        #endif
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        panel?.show()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        updateCheckTimer?.invalidate()
        updateCheckTimer = nil
        panel?.close()
        sceneEditor?.close()
        coordinator?.stop()
    }

    private func configurePanel() {
        let panel = MenuBarPanelController(
            rootView: SnowyPanelView(model: model, updater: updater, settings: decorationSettings)
        )
        self.panel = panel
        panel.onOpen = { [weak self] in
            guard let self else { return }
            self.model.panelWillOpen()
            self.model.isVisible = true
            self.updater.probeForUpdates()
        }
        panel.onClose = { [weak self] in
            self?.model.isVisible = false
            self?.model.panelDidClose()
        }
        panel.onEscape = { [weak self] in self?.model.back() }
        panel.makeContextMenu = { [weak self] in self?.makeContextMenu() }

        model.onContentHeight = { [weak panel] height in panel?.contentHeightChanged(height) }
        model.onClose = { [weak panel] in panel?.close() }
        model.onSnowfall = { [weak self] value in self?.coordinator?.snowfall = value }
        model.onTool = { [weak self] value in self?.coordinator?.tool = value }
        model.onWind = { [weak self] value in self?.coordinator?.wind = value }
        model.onTogglePause = { [weak self] in self?.togglePause() }
        model.onClear = { [weak self] in self?.coordinator?.clear() }
        model.onEditScene = { [weak self] in self?.openSceneEditor() }
        model.onResetDecorations = { [weak self] in self?.coordinator?.resetDecorations() }
        model.onImportWallpapers = { [weak self] in self?.importWallpapers() }
        model.onReplayWalkthrough = { [weak self] in self?.presentWelcome() }
        model.onFinishWalkthrough = { [weak panel] in panel?.close() }
        model.onQuit = { NSApp.terminate(nil) }
    }

    private func syncState() {
        guard let coordinator else {
            panel?.setDimmed(false)
            return
        }
        let status: SnowyPanelModel.Status?
        if coordinator.failed { status = .failed }
        else if coordinator.policy.suspended { status = .resting }
        else if coordinator.paused { status = .paused }
        else if coordinator.policy.reducedMotion { status = .reducedMotion }
        else if coordinator.policy.particleScale < 1 { status = .savingEnergy }
        else { status = nil }
        model.update(paused: coordinator.paused, snowfall: coordinator.snowfall, tool: coordinator.tool,
                     wind: coordinator.wind, status: status)
        panel?.setDimmed(coordinator.paused)
    }

    /// Right-click keeps a classic menu for the two things people reach for in a hurry.
    private func makeContextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let pause = NSMenuItem(title: coordinator?.paused == true ? "Resume Snow" : "Pause Snow",
                               action: #selector(togglePause), keyEquivalent: "")
        pause.target = self
        pause.isEnabled = coordinator != nil
        menu.addItem(pause)
        let clear = NSMenuItem(title: "Clear Settled Snow", action: #selector(clearSnow), keyEquivalent: "")
        clear.target = self
        clear.isEnabled = coordinator != nil
        menu.addItem(clear)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Snowy", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return menu
    }

    @objc private func togglePause() { coordinator?.paused.toggle() }
    @objc private func clearSnow() { model.clear() }

    private func presentWelcome() {
        guard let panel else { return }
        model.showWalkthrough()
        panel.show()
        panel.isPinned = true
    }

    private func openSceneEditor() {
        let screen = panel?.screen
        panel?.close()
        if sceneEditor == nil {
            sceneEditor = SceneEditorWindowController(settings: decorationSettings, screen: screen) { [weak self] in
                self?.sceneEditor = nil
            }
        }
        sceneEditor?.present()
    }

    /// The menu bar panel steps aside for the Open panel, then returns to the gallery.
    private func importWallpapers() {
        panel?.close()
        let chooser = NSOpenPanel()
        chooser.allowedContentTypes = WallpaperLibrary.importTypes
        chooser.allowsMultipleSelection = true
        chooser.canChooseDirectories = false
        chooser.prompt = "Add"
        chooser.message = "Choose pictures for your wallpaper collection."
        NSApp.activate()
        chooser.begin { [weak self] response in
            MainActor.assumeIsolated {
                let urls = response == .OK ? chooser.urls : []
                self?.finishImport(urls)
            }
        }
    }

    private func finishImport(_ urls: [URL]) {
        Task { @MainActor in
            var notice: String?
            if !urls.isEmpty {
                do {
                    let result = try await WallpaperLibrary.shared.importImages(urls)
                    if result.added.count == urls.count {
                        notice = result.added.count == 1 ? "Added 1 picture. Click it to use it."
                            : "Added \(result.added.count) pictures. Click one to use it."
                    } else if result.entries.count >= WallpaperLibrary.importLimit {
                        notice = "The library holds up to \(WallpaperLibrary.importLimit) imported wallpapers."
                    } else {
                        notice = "Some images couldn’t be imported. Choose readable images under 64 MB and 80 megapixels."
                    }
                } catch {
                    notice = "Couldn’t save images to the wallpaper library."
                }
            }
            model.navigate(to: .wallpapers)
            panel?.show()
            model.wallpaperNotice = notice
        }
    }

    private static func makeUpdater() -> SnowyUpdater {
        #if DEBUG
        if let version = ProcessInfo.processInfo.environment["SNOWY_DEBUG_UPDATE"] {
            return SnowyUpdater(testVersion: version)
        }
        #endif
        return SnowyUpdater()
    }

    #if DEBUG
    /// Development aid: `SNOWY_DEBUG_PANEL=wallpapers swift run Snowy` opens the panel on a page
    /// and pins it, so it can be inspected without clicking. Compiled out of release builds.
    private func openDebugPageIfRequested() {
        guard let name = ProcessInfo.processInfo.environment["SNOWY_DEBUG_PANEL"] else { return }
        let pages: [String: SnowyPanelModel.Page] = [
            "home": .home, "wind": .wind, "wallpapers": .wallpapers, "decorations": .decorations,
            "releaseNotes": .releaseNotes, "guide": .guide
        ]
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, let panel = self.panel else { return }
            if name == "welcome" { self.presentWelcome(); return }
            panel.show()
            self.model.navigate(to: pages[name] ?? .home)
            panel.isPinned = true
        }
    }
    #endif
}
