import AppKit
import SwiftUI

/// Wallpapers apply on click, like the tiles in System Settings. Imports go through the
/// standard Open panel; the menu bar panel steps aside for it and comes back afterwards.
struct PanelWallpapersPage: View {
    private enum DisplayTarget: Hashable {
        case all
        case display(UInt32)
    }

    private struct Display: Identifiable {
        let id: UInt32
        let name: String
    }

    @ObservedObject var model: SnowyPanelModel
    private let starters = WinterWallpaper.allCases.map(WallpaperEntry.builtIn)
    @State private var imported: [WallpaperEntry] = []
    @State private var current: WallpaperEntry?
    @State private var applying: WallpaperEntry?
    @State private var displays: [Display] = []
    @State private var target = DisplayTarget.all
    @State private var status: String?

    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PanelPageHeader(title: "Wallpaper", back: model.back) {
                Button {
                    model.onImportWallpapers?()
                } label: {
                    Label("Add…", systemImage: "plus")
                }
                .controlSize(.small)
                .disabled(applying != nil)
                .help("Import your own images")
            }

            if displays.count > 1 {
                Picker("Show on", selection: $target) {
                    Text("All Displays").tag(DisplayTarget.all)
                    ForEach(displays) { display in
                        Text(display.name).tag(DisplayTarget.display(display.id))
                    }
                }
                .controlSize(.small)
                .font(.system(size: 12))
                .onChange(of: target) { refreshCurrent() }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    gallery("Winter collection", entries: starters)
                    if !imported.isEmpty { gallery("Your images", entries: imported) }
                }
            }
            .frame(maxHeight: 440)

            Text(status ?? model.wallpaperNotice ?? "Click a picture to make it your wallpaper.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .animation(.easeOut(duration: 0.15), value: status)
        }
        .padding(12)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            updateDisplays()
        }
        .task {
            updateDisplays()
            refreshCurrent()
            do {
                imported = try await WallpaperLibrary.shared.importedEntries()
            } catch {
                status = "Couldn’t open the wallpaper library."
            }
        }
    }

    private func gallery(_ title: String, entries: [WallpaperEntry]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                ForEach(entries) { entry in
                    WallpaperTile(entry: entry, isCurrent: entry == current, isApplying: entry == applying) {
                        apply(entry)
                    }
                }
            }
            .disabled(applying != nil)
        }
    }

    private var targetScreens: [NSScreen] {
        NSScreen.screens.filter { screen in
            switch target {
            case .all: true
            case .display(let id): Self.displayID(screen) == id
            }
        }
    }

    private func refreshCurrent() {
        let url = (targetScreens.first ?? NSScreen.main).flatMap { NSWorkspace.shared.desktopImageURL(for: $0) }
        Task { current = await WallpaperLibrary.shared.entry(matching: url) }
    }

    private func apply(_ entry: WallpaperEntry) {
        let screens = targetScreens
        guard !screens.isEmpty else {
            status = "The selected display is unavailable."
            return
        }
        applying = entry
        status = "Hanging it up…"
        Task {
            defer { applying = nil }
            do {
                let file = try await WallpaperLibrary.shared.fileURL(for: entry)
                let options: [NSWorkspace.DesktopImageOptionKey: Any] = [
                    .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
                    .allowClipping: true
                ]
                var applied = 0
                for screen in screens {
                    do {
                        try NSWorkspace.shared.setDesktopImageURL(file, for: screen, options: options)
                        applied += 1
                    } catch {
                        continue
                    }
                }
                if applied == screens.count {
                    current = entry
                    status = "Wallpaper set. Looking frosty."
                } else if applied > 0 {
                    current = entry
                    status = "Wallpaper set on \(applied) of \(screens.count) displays."
                } else {
                    status = "macOS couldn’t set this wallpaper."
                }
            } catch {
                status = "Couldn’t open this wallpaper."
            }
        }
    }

    private func updateDisplays() {
        displays = NSScreen.screens.compactMap { screen in
            Self.displayID(screen).map { Display(id: $0, name: screen.localizedName) }
        }
        if case .display(let id) = target, !displays.contains(where: { $0.id == id }) {
            target = .all
        }
    }

    private static func displayID(_ screen: NSScreen) -> UInt32? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}

/// Thumbnails survive the panel closing, so reopening the page is instant.
@MainActor
private enum WallpaperThumbnails {
    static var cache: [WallpaperEntry: CGImage] = [:]
}

private struct WallpaperTile: View {
    let entry: WallpaperEntry
    let isCurrent: Bool
    let isApplying: Bool
    let select: () -> Void
    @State private var image: CGImage?
    @State private var hovering = false

    var body: some View {
        Button(action: select) {
            VStack(alignment: .leading, spacing: 5) {
                Color.primary.opacity(0.06)
                    .aspectRatio(16 / 10, contentMode: .fit)
                    .overlay {
                        if let image {
                            GeometryReader { geometry in
                                Image(decorative: image, scale: 1)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: geometry.size.width, height: geometry.size.height)
                            }
                        } else {
                            ProgressView().controlSize(.small)
                        }
                    }
                    .overlay {
                        if isApplying {
                            ZStack {
                                Color.black.opacity(0.25)
                                ProgressView().controlSize(.small)
                            }
                        }
                    }
                    .clipShape(.rect(cornerRadius: 8, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(isCurrent ? Color.accentColor : Color.primary.opacity(hovering ? 0.3 : 0.12),
                                          lineWidth: isCurrent ? 2 : 1)
                    }
                    .overlay(alignment: .topTrailing) {
                        if isCurrent {
                            Image(systemName: "checkmark.circle.fill")
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, Color.accentColor)
                                .font(.system(size: 15))
                                .padding(5)
                                .transition(.scale.combined(with: .opacity))
                                .accessibilityHidden(true)
                        }
                    }
                    .scaleEffect(hovering && !isCurrent ? 1.02 : 1)
                    .animation(.easeOut(duration: 0.15), value: hovering)
                    .animation(.spring(duration: 0.3, bounce: 0.4), value: isCurrent)
                Text(entry.title)
                    .lineLimit(1)
                    .font(.system(size: 11, weight: isCurrent ? .semibold : .regular))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(entry.title)
        .accessibilityHint("Sets this picture as your wallpaper")
        .accessibilityAddTraits(isCurrent ? [.isSelected] : [])
        .task {
            if let cached = WallpaperThumbnails.cache[entry] {
                image = cached
            } else if let made = await WallpaperLibrary.shared.thumbnail(for: entry) {
                WallpaperThumbnails.cache[entry] = made
                image = made
            }
        }
    }
}
