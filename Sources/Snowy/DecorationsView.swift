import SwiftUI

/// Presets and quick settings live in the panel. Hands-on arranging opens the scene editor,
/// the one place a full-size canvas is worth a window.
struct PanelDecorationsPage: View {
    @ObservedObject var model: SnowyPanelModel
    @Bindable var settings: DecorationSettings

    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    private var isActive: Bool { settings.usesCustomScenes || settings.layout != .none }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PanelPageHeader(title: "Decorations", back: model.back)

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    LazyVGrid(columns: columns, spacing: 8) {
                        card(title: "Just the Snow", pieces: [],
                             selected: !settings.usesCustomScenes && settings.layout == .none) {
                            settings.selectPreset(.none)
                        }
                        ForEach(DecorationLayout.allCases.filter { $0 != .none }) { layout in
                            card(title: layout.title, pieces: layout.pieces,
                                 selected: !settings.usesCustomScenes && settings.layout == layout) {
                                settings.selectPreset(layout)
                            }
                            .help(layout.detail)
                        }
                        if !settings.scenes.isEmpty {
                            card(title: "Your Scene", pieces: customPieces, selected: settings.usesCustomScenes) {
                                settings.useCustomScenes()
                            }
                            .help("The scene you arranged in the editor")
                        }
                    }

                    if isActive { options }
                }
            }
            .frame(maxHeight: 440)
            .scrollIndicators(.automatic)

            Button {
                model.onEditScene?()
            } label: {
                Label("Edit Scene…", systemImage: "square.and.pencil")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .help("Place pieces and hang string lights on a full-size canvas")
        }
        .padding(12)
    }

    private var options: some View {
        PanelModule {
            VStack(alignment: .leading, spacing: 8) {
                if !settings.usesCustomScenes {
                    HStack(spacing: 8) {
                        Text("Size").font(.system(size: 12))
                        Slider(value: $settings.scale, in: DecorationSettings.scaleRange, step: 0.05) {
                            Text("Size")
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        Text(settings.scale, format: .percent.precision(.fractionLength(0)))
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 34, alignment: .trailing)
                            .accessibilityHidden(true)
                    }
                    Toggle("Push with cursor", isOn: $settings.pushes)
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .font(.system(size: 12))
                }
                Button("Reset Positions") { model.onResetDecorations?() }
                    .controlSize(.small)
                    .help("Put every piece back where it started")
            }
        }
    }

    private var customPieces: [DecorationPiece] {
        var ids: [String] = []
        for scene in settings.scenes.values {
            for prop in scene.props where !ids.contains(prop.assetID) { ids.append(prop.assetID) }
        }
        return ids.sorted().prefix(3).compactMap { DecorationCatalog.piece($0) }
    }

    private func card(title: String, pieces: [DecorationPiece], selected: Bool,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 0) {
                DecorationThumbnail(pieces: pieces)
                    .frame(height: 58)
                HStack(spacing: 4) {
                    Text(title)
                        .font(.system(size: 11, weight: selected ? .semibold : .medium))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 12))
                        .foregroundStyle(selected ? Color.accentColor : Color.secondary.opacity(0.45))
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
            }
            .background(PanelPlatter())
            .clipShape(.rect(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.1),
                                  lineWidth: selected ? 2 : 0.5)
            }
            .contentShape(.rect(cornerRadius: 10))
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A night-sky postcard of a layout, drawn from the same pixel art the desktop uses.
private struct DecorationThumbnail: View {
    let pieces: [DecorationPiece]

    var body: some View {
        GeometryReader { geometry in
            let gap: CGFloat = 5
            let pixelWidth = CGFloat(pieces.reduce(0) { $0 + $1.image.width })
            let pixelHeight = CGFloat(pieces.map { $0.image.height }.max() ?? 1)
            let availableWidth = geometry.size.width - 16 - gap * CGFloat(max(0, pieces.count - 1))
            let scale = max(0.1, min(availableWidth / max(1, pixelWidth), (geometry.size.height - 10) / pixelHeight, 1))

            ZStack(alignment: .bottom) {
                LinearGradient(colors: [Color(red: 0.09, green: 0.17, blue: 0.29),
                                        Color(red: 0.30, green: 0.44, blue: 0.59)],
                               startPoint: .top, endPoint: .bottom)
                Canvas { context, size in
                    for index in 0..<15 {
                        let x = size.width * Double((index * 37 + 13) % 97) / 97
                        let y = size.height * Double((index * 23 + 8) % 67) / 76
                        context.fill(Path(CGRect(x: x, y: y, width: 1, height: 1)), with: .color(.white.opacity(0.6)))
                    }
                }
                Rectangle().fill(Color(red: 0.83, green: 0.89, blue: 0.94))
                    .frame(height: 5)
                if pieces.isEmpty {
                    Image(systemName: "snowflake")
                        .font(.system(size: 18, weight: .light))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(maxHeight: .infinity)
                } else {
                    HStack(alignment: .bottom, spacing: gap) {
                        ForEach(Array(pieces.enumerated()), id: \.offset) { _, piece in
                            Image(decorative: piece.image, scale: 1)
                                .interpolation(.none)
                                .resizable()
                                .frame(width: CGFloat(piece.image.width) * scale,
                                       height: CGFloat(piece.image.height) * scale)
                        }
                    }
                    .padding(.bottom, 4)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
