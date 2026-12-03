import AppKit
import SnowCore

/// State and actions shared by everything in the menu bar panel.
@MainActor
final class SnowyPanelModel: ObservableObject {
    enum Page: Hashable {
        case home, wind, wallpapers, decorations, releaseNotes, guide, welcome
    }

    /// Accurate system states always win over the playful greeting.
    enum Status: Equatable {
        case unavailable, failed, resting, paused, reducedMotion, savingEnergy

        var text: String {
            switch self {
            case .unavailable: "Metal is unavailable on this Mac"
            case .failed: "Rendering stopped. Relaunch to retry."
            case .resting: "Resting while your Mac cools down"
            case .paused: "Snow is taking a break"
            case .reducedMotion: "Quiet drifts for Reduce Motion"
            case .savingEnergy: "Gentle snowfall, saving energy"
            }
        }
    }

    @Published private(set) var page: Page = .home
    /// True when the newest page was reached by going deeper, so transitions slide the right way.
    @Published private(set) var movingForward = true
    @Published var isVisible = false
    @Published private(set) var available = true
    @Published private(set) var paused = false
    @Published private(set) var snowfall: Snowfall = .steady
    @Published private(set) var tool: SnowTool = .glove
    @Published private(set) var wind = WindSettings()
    @Published private(set) var status: Status?
    @Published private(set) var greetingVariation = 0
    /// Bumped by Clear Snow so the snow globe can sweep its own drift.
    @Published private(set) var clearCount = 0
    @Published var wallpaperNotice: String?

    let releaseNotes = ReleaseNotesProvider()

    var onSnowfall: ((Snowfall) -> Void)?
    var onTool: ((SnowTool) -> Void)?
    var onWind: ((WindSettings) -> Void)?
    var onTogglePause: (() -> Void)?
    var onClear: (() -> Void)?
    var onEditScene: (() -> Void)?
    var onResetDecorations: (() -> Void)?
    var onImportWallpapers: (() -> Void)?
    var onReplayWalkthrough: (() -> Void)?
    var onFinishWalkthrough: (() -> Void)?
    var onClose: (() -> Void)?
    var onQuit: (() -> Void)?
    var onContentHeight: ((CGFloat) -> Void)?

    var greeting: String { SnowySeason.greeting(on: Date(), variation: greetingVariation) }

    func update(paused: Bool, snowfall: Snowfall, tool: SnowTool, wind: WindSettings, status: Status?) {
        if self.paused != paused { self.paused = paused }
        if self.snowfall != snowfall { self.snowfall = snowfall }
        if self.tool != tool { self.tool = tool }
        if self.wind != wind { self.wind = wind }
        if self.status != status { self.status = status }
    }

    func markUnavailable() {
        available = false
        status = .unavailable
    }

    func navigate(to destination: Page) {
        guard destination != page else { return }
        movingForward = destination != .home
        page = destination
    }

    func back() {
        if page == .welcome { finishWalkthrough() }
        else if page == .home { onClose?() }
        else { navigate(to: .home) }
    }

    func panelWillOpen() {
        greetingVariation += 1
    }

    /// The panel always reopens at its front page. Closing the walkthrough is final, like skipping it.
    func panelDidClose() {
        movingForward = false
        page = .home
        wallpaperNotice = nil
    }

    func setSnowfall(_ value: Snowfall) { onSnowfall?(value) }
    func setTool(_ value: SnowTool) { onTool?(value) }
    func setWind(_ value: WindSettings) { onWind?(value) }
    func togglePause() { onTogglePause?() }

    func clear() {
        clearCount += 1
        onClear?()
    }

    func finishWalkthrough() {
        movingForward = false
        page = .home
        onFinishWalkthrough?()
    }

    func showWalkthrough() {
        movingForward = true
        page = .welcome
    }

    /// Replaying from the Guide behaves like the first run: the panel stays put while it shows.
    func replayWalkthrough() {
        if let onReplayWalkthrough { onReplayWalkthrough() } else { showWalkthrough() }
    }

    func openSupport() {
        guard let url = URL(string: "https://snowy.aauburn.com/#drop-some-coins") else { return }
        NSWorkspace.shared.open(url)
        onClose?()
    }
}
