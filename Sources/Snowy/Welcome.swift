import AppKit
import SwiftUI

enum WelcomeStep: Int, CaseIterable {
    case desktop, wind, menu

    var title: String {
        switch self {
        case .desktop: "Snow on your desktop"
        case .wind: "Sweep snow and set the wind"
        case .menu: "Snowy lives up here"
        }
    }

    var detail: String {
        switch self {
        case .desktop: "Snow settles on windows, widgets, and the bottom Dock. When you move a window, its snow moves with it."
        case .wind: "Sweep across a pile with your pointer. For a wider sweep, pick the Shovel."
        case .menu: "This snowflake holds everything: snowfall, wind, wallpapers, and decorations."
        }
    }

    var secondaryDetail: String? {
        switch self {
        case .desktop: nil
        case .wind: "Open Wind and drag the arrow to set its direction and strength."
        case .menu: "Right-click the snowflake for a quick Pause or Quit."
        }
    }

    var symbol: String {
        switch self {
        case .desktop: "snowflake"
        case .wind: "wind"
        case .menu: "menubar.rectangle"
        }
    }
}

/// The first-run walkthrough opens right under the snowflake, so the first thing people
/// learn is where Snowy lives. The panel stays put while it's showing, so they can try things.
struct PanelWelcomePage: View {
    @ObservedObject var model: SnowyPanelModel
    @State private var step = WelcomeStep.desktop

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            WelcomePreview(step: step)
                .frame(height: 188)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 6) {
                Text(step.title)
                    .font(.system(size: 15, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(step.detail)
                    .foregroundStyle(.secondary)
                if let secondaryDetail = step.secondaryDetail {
                    Text(secondaryDetail)
                        .foregroundStyle(.secondary)
                }
            }
            .font(.system(size: 12))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
            .id(step)
            .transition(.opacity)

            HStack(spacing: 8) {
                Button("Skip", action: model.finishWalkthrough)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                Spacer()
                StepDots(current: step.rawValue, count: WelcomeStep.allCases.count)
                Spacer()
                if let previous = WelcomeStep(rawValue: step.rawValue - 1) {
                    Button("Back") { step = previous }
                }
                Button(step == .menu ? "Let It Snow" : "Continue") {
                    if let next = WelcomeStep(rawValue: step.rawValue + 1) {
                        step = next
                    } else {
                        model.finishWalkthrough()
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .controlSize(.regular)
            .font(.system(size: 12))
        }
        .padding(12)
        .animation(.easeInOut(duration: 0.2), value: step)
    }
}

private struct StepDots: View {
    let current: Int
    let count: Int

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<count, id: \.self) { index in
                Image(systemName: "snowflake")
                    .font(.system(size: index == current ? 9 : 7, weight: .bold))
                    .foregroundStyle(index == current ? Color.accentColor : Color.secondary.opacity(0.4))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(current + 1) of \(count)")
    }
}

struct PanelGuidePage: View {
    @ObservedObject var model: SnowyPanelModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PanelPageHeader(title: "Guide", back: model.back)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    PanelModule(title: "Snow controls") {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(WelcomeStep.allCases, id: \.self) { step in
                                row(step.title, symbol: step.symbol, detail: step.detail, note: step.secondaryDetail)
                            }
                        }
                    }
                    PanelModule(title: "Make it yours") {
                        VStack(alignment: .leading, spacing: 10) {
                            row("Set a wallpaper", symbol: "photo.on.rectangle",
                                detail: "Open Wallpaper and click a picture, or add your own images.")
                            row("Decorate the desktop", symbol: "tree",
                                detail: "Pick a preset in Decorations, or choose Edit Scene to place props and hang lights. Turn on Push with cursor to slide a prop, and Reset Positions to put the scene back.")
                        }
                    }
                }
            }
            .frame(maxHeight: 360)
            Button {
                model.replayWalkthrough()
            } label: {
                Label("Replay Walkthrough", systemImage: "play.circle")
                    .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
        }
        .padding(12)
    }

    private func row(_ title: String, symbol: String, detail: String, note: String? = nil) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.accentColor)
                .frame(width: 18)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 12, weight: .semibold))
                Text(detail).foregroundStyle(.secondary)
                if let note { Text(note).foregroundStyle(.secondary) }
            }
            .font(.system(size: 11))
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Feature previews drawn from sample content.
private struct WelcomePreview: View {
    let step: WelcomeStep
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var demoFinished = true
    private let surface = Color(nsColor: .controlBackgroundColor)
    private let divider = Color(nsColor: .separatorColor)

    var body: some View {
        ZStack {
            Color(nsColor: .underPageBackgroundColor)
            switch step {
            case .desktop: desktop
            case .wind: wind
            case .menu: menu
            }
        }
        .clipShape(.rect(cornerRadius: 10, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(divider, lineWidth: 1) }
        .task(id: step) {
            demoFinished = reduceMotion
            guard !demoFinished else { return }
            do {
                try await Task.sleep(for: .milliseconds(250))
                withAnimation(.spring(duration: 0.55, bounce: 0.25)) { demoFinished = true }
            } catch {
                // Leaving the page cancels its preview.
            }
        }
    }

    private var desktop: some View {
        ZStack {
            Color(red: 0.49, green: 0.55, blue: 0.62)
            ForEach(0..<21) { index in
                Circle()
                    .fill(.white.opacity(index.isMultiple(of: 4) ? 0.85 : 0.48))
                    .frame(width: index.isMultiple(of: 4) ? 3 : 2)
                    .offset(x: CGFloat((index * 71) % 284) - 142,
                            y: CGFloat((index * 67 + index * index * 7) % 180) - 90)
            }
            sampleWindow("Notes", width: 150, height: 88)
                .offset(x: demoFinished ? -40 : -62, y: -20)
            sampleWindow("Finder", width: 120, height: 66)
                .offset(x: 52, y: 38)
            Image(systemName: "cursorarrow")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.black)
                .shadow(color: .white.opacity(0.7), radius: 0, x: 1, y: 1)
                .offset(x: demoFinished ? 14 : -8, y: -60)
        }
    }

    private func sampleWindow(_ title: String, width: CGFloat, height: CGFloat) -> some View {
        VStack(spacing: 0) {
            Text(title)
                .font(.system(size: 9, weight: .medium))
                .frame(maxWidth: .infinity)
                .frame(height: 18)
                .overlay(alignment: .leading) {
                    HStack(spacing: 3) {
                        ForEach([Color.red, .yellow, .green], id: \.self) { color in
                            Circle().fill(color.opacity(0.75)).frame(width: 4, height: 4)
                        }
                    }
                    .padding(.leading, 7)
                }
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Capsule().fill(.secondary.opacity(0.25)).frame(width: width * 0.44, height: 3)
                Capsule().fill(.secondary.opacity(0.13)).frame(width: width * 0.63, height: 3)
                Capsule().fill(.secondary.opacity(0.13)).frame(width: width * 0.36, height: 3)
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: width, height: height)
        .background(surface)
        .clipShape(.rect(cornerRadius: 6))
        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(divider, lineWidth: 1) }
        .shadow(color: .black.opacity(0.15), radius: 5, x: 0, y: 3)
        .overlay(alignment: .top) {
            SnowCap()
                .fill(.white)
                .frame(width: width - 8, height: 10)
                .offset(y: -9)
        }
    }

    private var wind: some View {
        VStack(spacing: 8) {
            Text("Wind")
                .font(.system(size: 11, weight: .semibold))
            ZStack {
                RoundedRectangle(cornerRadius: 11).strokeBorder(divider, lineWidth: 1)
                VStack(spacing: 14) {
                    ForEach(0..<5) { _ in
                        HStack(spacing: 14) {
                            ForEach(0..<5) { _ in
                                Circle().fill(.secondary.opacity(0.27)).frame(width: 2, height: 2)
                            }
                        }
                    }
                }
                Path { path in
                    path.move(to: CGPoint(x: 53, y: 53))
                    path.addLine(to: CGPoint(x: 79, y: 27))
                    path.move(to: CGPoint(x: 65, y: 28))
                    path.addLine(to: CGPoint(x: 79, y: 27))
                    path.addLine(to: CGPoint(x: 78, y: 41))
                }
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                .scaleEffect(demoFinished ? 1 : 0.55)
                .rotationEffect(.degrees(demoFinished ? 0 : -32))
                Circle().fill(Color.accentColor).frame(width: 4, height: 4)
            }
            .frame(width: 106, height: 106)
            Text("Brisk wind · 68%")
                .font(.system(size: 10, weight: .medium).monospacedDigit())
        }
        .padding(12)
        .background(surface, in: RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(divider, lineWidth: 1) }
        .shadow(color: .black.opacity(0.08), radius: 6, x: 0, y: 3)
    }

    /// A miniature of the real panel hanging from the snowflake.
    private var menu: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "apple.logo")
                Text("Finder").fontWeight(.semibold)
                Text("File")
                Text("Edit")
                Spacer()
                Image(systemName: "snowflake")
                    .foregroundStyle(.white)
                    .frame(width: 20, height: 17)
                    .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 4))
                    .scaleEffect(demoFinished ? 1 : 1.25)
                Text("9:41")
            }
            .font(.system(size: 10))
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(surface)
            .overlay(alignment: .bottom) { Divider() }

            VStack(spacing: 5) {
                ZStack(alignment: .bottomTrailing) {
                    LinearGradient(colors: [GlobeSky.color(0x0B1C38), GlobeSky.color(0x2D5578)],
                                   startPoint: .top, endPoint: .bottom)
                    ForEach(0..<9) { index in
                        Circle().fill(.white.opacity(0.8)).frame(width: 2, height: 2)
                            .offset(x: CGFloat(-10 - (index * 37) % 96), y: CGFloat(-6 - (index * 23) % 22))
                    }
                    SnowDrift(level: 1).fill(.white).frame(height: 8)
                }
                .frame(height: 34)
                .clipShape(.rect(cornerRadius: 5))
                HStack(spacing: 4) {
                    miniTile(on: true)
                    miniTile(on: false)
                }
                VStack(spacing: 3) {
                    ForEach(0..<3) { _ in
                        HStack(spacing: 4) {
                            Circle().fill(.secondary.opacity(0.25)).frame(width: 7, height: 7)
                            Capsule().fill(.secondary.opacity(0.22)).frame(width: 46, height: 3)
                            Spacer()
                        }
                    }
                }
                .padding(5)
                .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
            }
            .padding(6)
            .frame(width: 132)
            .background(surface, in: RoundedRectangle(cornerRadius: 9))
            .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(divider, lineWidth: 1) }
            .shadow(color: .black.opacity(0.14), radius: 6, x: 0, y: 3)
            .padding(.trailing, 18)
            .opacity(demoFinished ? 1 : 0)
            .offset(y: demoFinished ? 0 : -6)
            Spacer(minLength: 0)
        }
    }

    private func miniTile(on: Bool) -> some View {
        HStack(spacing: 4) {
            Circle().fill(on ? Color.accentColor : .secondary.opacity(0.25)).frame(width: 9, height: 9)
            Capsule().fill(.secondary.opacity(0.22)).frame(width: 22, height: 3)
            Spacer(minLength: 0)
        }
        .padding(4)
        .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
    }
}

private struct SnowCap: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: 0, y: rect.height))
            path.addCurve(to: CGPoint(x: rect.width * 0.23, y: rect.height * 0.39),
                          control1: CGPoint(x: rect.width * 0.04, y: rect.height * 0.55),
                          control2: CGPoint(x: rect.width * 0.13, y: rect.height * 0.8))
            path.addCurve(to: CGPoint(x: rect.width * 0.53, y: rect.height * 0.48),
                          control1: CGPoint(x: rect.width * 0.33, y: -rect.height * 0.1),
                          control2: CGPoint(x: rect.width * 0.42, y: rect.height * 0.64))
            path.addCurve(to: CGPoint(x: rect.width, y: rect.height),
                          control1: CGPoint(x: rect.width * 0.75, y: rect.height * 0.1),
                          control2: CGPoint(x: rect.width * 0.95, y: rect.height * 0.45))
            path.closeSubpath()
        }
    }
}
