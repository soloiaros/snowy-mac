import SnowCore
import SwiftUI

/// The panel's header: a little window onto Snowy's weather. Flakes follow the real
/// snowfall and wind, the sky follows the clock, and the current decorations stand in the drift.
/// It animates only while the panel is open and snow is falling, and holds still for Reduce Motion.
struct SnowGlobe: View {
    var snowfall: Snowfall
    var wind: WindSettings
    var paused: Bool
    var isVisible: Bool
    var clearCount: Int
    var pieces: [CGImage]
    var status: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var startDate = Date()
    @State private var shakeDate: Date?
    @State private var driftLevel: CGFloat = 1
    @State private var sky = GlobeSky(date: Date())
    @State private var lightsUp = SnowySeason.lightsAreUp(on: Date())

    private var moving: Bool { isVisible && !paused && !reduceMotion }

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: sky.colors, startPoint: .top, endPoint: .bottom)
            if sky.isNight {
                NightSky().allowsHitTesting(false)
            }
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !moving)) { timeline in
                Canvas { context, size in
                    let time = moving ? timeline.date.timeIntervalSince(startDate) : 0
                    if !paused { drawFlakes(in: context, size: size, time: time, now: timeline.date) }
                    if lightsUp { drawLights(in: context, size: size, time: time) }
                }
            }
            .allowsHitTesting(false)

            HStack(alignment: .bottom, spacing: 7) {
                ForEach(Array(pieces.enumerated()), id: \.offset) { _, piece in
                    Image(decorative: piece, scale: 1)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: CGFloat(piece.width) * pieceScale, height: CGFloat(piece.height) * pieceScale)
                }
            }
            .padding(.trailing, 14)
            .padding(.bottom, 7)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)

            SnowDrift(level: driftLevel)
                .fill(LinearGradient(colors: [.white, Color(red: 0.80, green: 0.87, blue: 0.95)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(height: 24)
                .frame(maxHeight: .infinity, alignment: .bottom)

            VStack(alignment: .leading, spacing: 2) {
                Text("Snowy")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                Text(status)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.86))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.28), radius: 2, y: 1)
            .frame(maxWidth: 176, alignment: .leading)
            .padding(.leading, 13)
            .padding(.top, lightsUp ? 19 : 13)
        }
        .frame(height: 104)
        .clipShape(.rect(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.white.opacity(0.14), lineWidth: 0.5)
        }
        .contentShape(.rect(cornerRadius: 12))
        .onTapGesture(perform: shake)
        .help(paused || reduceMotion ? "" : "Give it a shake")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Snowy")
        .accessibilityValue(status)
        .accessibilityAddTraits(.isHeader)
        .onChange(of: clearCount) { sweepDrift() }
        .onChange(of: isVisible) {
            guard isVisible else { return }
            sky = GlobeSky(date: Date())
            lightsUp = SnowySeason.lightsAreUp(on: Date())
        }
    }

    /// Whole-pixel scaling keeps the pixel art crisp; small pieces like the snowman double up.
    private var pieceScale: CGFloat {
        let tallest = CGFloat(pieces.map(\.height).max() ?? 1)
        if tallest > 52 { return 52 / tallest }
        return tallest <= 26 ? 2 : 1
    }

    private func shake() {
        guard moving else { return }
        shakeDate = Date()
    }

    private func sweepDrift() {
        guard !reduceMotion else { return }
        shakeDate = moving ? Date() : nil
        withAnimation(.easeIn(duration: 0.22)) { driftLevel = 0 }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(420))
            withAnimation(.easeOut(duration: 2.4)) { driftLevel = 1 }
        }
    }

    private static func noise(_ index: Int, _ salt: Double) -> Double {
        let value = sin(Double(index) * 12.9898 + salt * 78.233) * 43_758.5453
        return value - floor(value)
    }

    private func drawFlakes(in context: GraphicsContext, size: CGSize, time: Double, now: Date) {
        let count = switch snowfall {
        case .light: 16
        case .steady: 30
        case .flurry: 52
        }
        let width = size.width + 8
        let height = size.height + 8
        let push = Double(wind.vector.x)
        let gust = Double(wind.vector.y)
        let shake = shakeDate.map { now.timeIntervalSince($0) }.flatMap { $0 < 1.8 ? $0 : nil }
        for index in 0..<count {
            let seedX = Self.noise(index, 1)
            let seedY = Self.noise(index, 2)
            let depth = 0.4 + 0.6 * Self.noise(index, 3)
            let swayRate = 0.6 + 0.9 * Self.noise(index, 4)
            let fall = (9 + 17 * depth) * max(0.35, 1 + gust * 0.8)
            let drift = push * 48 * depth
            let sway = (2 + 4 * Self.noise(index, 5)) * sin(time * swayRate + seedX * 6.283)
            var x = (seedX * width + drift * time + sway).truncatingRemainder(dividingBy: width)
            var y = (seedY * height + fall * time).truncatingRemainder(dividingBy: height)
            if x < 0 { x += width }
            if y < 0 { y += height }
            x -= 4
            y -= 4
            if let shake {
                // A shaken globe throws its flakes up and sideways, then lets them settle.
                let energy = exp(-2.3 * shake)
                x += energy * 11 * sin(shake * 13 + seedX * 9)
                y -= energy * (18 + 26 * depth) * sin(min(Double.pi, shake * 2.6 + seedY))
            }
            let radius = 0.7 + 1.5 * depth
            context.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)),
                         with: .color(.white.opacity(0.5 + 0.5 * depth)))
        }
    }

    private static let bulbColors: [Color] = [
        Color(red: 0.93, green: 0.35, blue: 0.39), Color(red: 1, green: 0.80, blue: 0.47),
        Color(red: 0.47, green: 0.75, blue: 0.78), Color(red: 0.49, green: 0.82, blue: 0.53)
    ]

    private func drawLights(in context: GraphicsContext, size: CGSize, time: Double) {
        let swags = 3
        let span = size.width / CGFloat(swags)
        var bulb = 0
        for swag in 0..<swags {
            let start = CGPoint(x: CGFloat(swag) * span, y: 2)
            let end = CGPoint(x: CGFloat(swag + 1) * span, y: 2)
            let control = CGPoint(x: (start.x + end.x) / 2, y: 17)
            var cable = Path()
            cable.move(to: start)
            cable.addQuadCurve(to: end, control: control)
            context.stroke(cable, with: .color(Color(red: 0.08, green: 0.2, blue: 0.2).opacity(0.85)), lineWidth: 1)
            for step in 1...4 {
                let t = CGFloat(step) / 5
                let point = CGPoint(x: (1 - t) * (1 - t) * start.x + 2 * (1 - t) * t * control.x + t * t * end.x,
                                    y: (1 - t) * (1 - t) * start.y + 2 * (1 - t) * t * control.y + t * t * end.y)
                let color = Self.bulbColors[bulb % Self.bulbColors.count]
                let twinkle = 0.7 + 0.3 * sin(time * 2.2 + Double(bulb) * 1.7)
                let glow = CGRect(x: point.x - 4.5, y: point.y - 2, width: 9, height: 10)
                context.fill(Path(ellipseIn: glow), with: .color(color.opacity(0.28 * twinkle)))
                context.fill(Path(ellipseIn: CGRect(x: point.x - 1.8, y: point.y + 0.5, width: 3.6, height: 5)),
                             with: .color(color.opacity(twinkle)))
                bulb += 1
            }
        }
    }
}

/// The sky follows the local clock: dawn, a pale day, alpenglow, and blue night.
struct GlobeSky {
    let colors: [Color]
    let isNight: Bool

    init(date: Date, calendar: Calendar = .current) {
        let hour = calendar.component(.hour, from: date)
        switch hour {
        case 6..<9:
            colors = [Self.color(0x2B3A67), Self.color(0x8A7FA8), Self.color(0xE0B0A4)]
            isNight = false
        case 9..<16:
            colors = [Self.color(0x4F7AA3), Self.color(0x86A9C6), Self.color(0xC4D6E3)]
            isNight = false
        case 16..<19:
            colors = [Self.color(0x201C38), Self.color(0x57496A), Self.color(0xB57E84)]
            isNight = false
        default:
            colors = [Self.color(0x0B1C38), Self.color(0x2D5578), Self.color(0x6E8FA6)]
            isNight = true
        }
    }

    static func color(_ rgb: UInt32) -> Color {
        Color(red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255,
              blue: Double(rgb & 255) / 255)
    }
}

private struct NightSky: View {
    var body: some View {
        Canvas { context, size in
            for index in 0..<14 {
                let x = size.width * CGFloat((index * 41 + 17) % 97) / 97
                let y = size.height * 0.55 * CGFloat((index * 29 + 5) % 61) / 61
                let radius: CGFloat = index.isMultiple(of: 5) ? 0.9 : 0.55
                context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: radius * 2, height: radius * 2)),
                             with: .color(.white.opacity(0.55)))
            }
            let moon = CGRect(x: size.width - 42, y: 14, width: 15, height: 15)
            context.fill(Path(ellipseIn: moon.insetBy(dx: -7, dy: -7)), with: .color(.white.opacity(0.07)))
            context.fill(Path(ellipseIn: moon), with: .color(Color(red: 0.92, green: 0.95, blue: 0.96)))
            context.fill(Path(ellipseIn: moon.offsetBy(dx: 4.5, dy: -2.5)),
                         with: .color(GlobeSky.color(0x173052)))
        }
    }
}

/// Rolling drifts along the bottom of the globe. Clear Snow sinks them, then they build back.
struct SnowDrift: Shape {
    var level: CGFloat

    var animatableData: CGFloat {
        get { level }
        set { level = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let height = rect.height * (0.18 + 0.82 * min(1, max(0, level)))
        let w = rect.width
        let base = rect.maxY
        func y(_ fraction: CGFloat) -> CGFloat { base - height * fraction }
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: base))
        path.addLine(to: CGPoint(x: rect.minX, y: y(0.62)))
        path.addCurve(to: CGPoint(x: w * 0.34, y: y(0.78)),
                      control1: CGPoint(x: w * 0.1, y: y(1.02)), control2: CGPoint(x: w * 0.22, y: y(0.62)))
        path.addCurve(to: CGPoint(x: w * 0.7, y: y(0.6)),
                      control1: CGPoint(x: w * 0.48, y: y(0.98)), control2: CGPoint(x: w * 0.58, y: y(0.56)))
        path.addCurve(to: CGPoint(x: w, y: y(0.74)),
                      control1: CGPoint(x: w * 0.84, y: y(0.66)), control2: CGPoint(x: w * 0.93, y: y(0.95)))
        path.addLine(to: CGPoint(x: w, y: base))
        path.closeSubpath()
        return path
    }
}
