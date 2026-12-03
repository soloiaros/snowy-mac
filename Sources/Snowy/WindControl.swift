import AppKit
import SnowCore
import SwiftUI

/// Direct manipulation with a short-lived spring only after an elastic pull.
@MainActor
final class WindPad: NSControl {
    var settings = WindSettings() {
        didSet {
            needsDisplay = true
            setAccessibilityValue(settings.summary)
            if !pressed && !stretch.isSettling { stretch.snap(to: settings.speedFraction) }
        }
    }
    var onChange: ((WindSettings) -> Void)?
    var onClose: (() -> Void)?
    private var pressed = false
    private var stretch = StretchyWind()
    private var springTimer: Timer?
    private var previousTick: TimeInterval = 0
    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        focusRingType = .exterior
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Wind direction and strength")
        setAccessibilityHelp("Drag from the center to rotate and stretch the arrow. Left and right rotate; up and down change strength. Space resets to calm.")
        setAccessibilityValue(settings.summary)
        setAccessibilityCustomActions([
            NSAccessibilityCustomAction(name: "Increase wind strength") { [weak self] in
                MainActor.assumeIsolated { self?.adjust(strength: 0.05); return self != nil }
            },
            NSAccessibilityCustomAction(name: "Decrease wind strength") { [weak self] in
                MainActor.assumeIsolated { self?.adjust(strength: -0.05); return self != nil }
            },
            NSAccessibilityCustomAction(name: "Rotate wind clockwise") { [weak self] in
                MainActor.assumeIsolated { self?.adjust(angle: 15); return self != nil }
            },
            NSAccessibilityCustomAction(name: "Rotate wind counterclockwise") { [weak self] in
                MainActor.assumeIsolated { self?.adjust(angle: -15); return self != nil }
            },
            NSAccessibilityCustomAction(name: "Reset wind to calm") { [weak self] in
                MainActor.assumeIsolated { self?.commit(WindSettings()); return self != nil }
            }
        ])
    }

    required init?(coder: NSCoder) { nil }

    private var pivot: CGPoint { CGPoint(x: bounds.midX, y: bounds.midY) }
    private var maximumLength: CGFloat { min(bounds.width, bounds.height) * 0.37 }

    func stopMotion() {
        springTimer?.invalidate()
        springTimer = nil
        pressed = false
        stretch.snap(to: settings.speedFraction)
        needsDisplay = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stopMotion() }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let card = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 22, yRadius: 22)
        NSColor.controlBackgroundColor.withAlphaComponent(0.62).setFill()
        card.fill()
        NSColor.separatorColor.withAlphaComponent(0.45).setStroke()
        card.lineWidth = 0.75
        card.stroke()

        let spacing: CGFloat = 28
        NSColor.secondaryLabelColor.withAlphaComponent(0.26).setFill()
        for row in -2...2 {
            for column in -2...2 where row != 0 || column != 0 {
                let point = CGPoint(x: pivot.x + CGFloat(column) * spacing, y: pivot.y + CGFloat(row) * spacing)
                NSBezierPath(ovalIn: CGRect(x: point.x - 1.6, y: point.y - 1.6, width: 3.2, height: 3.2)).fill()
            }
        }

        let vector = settings.vector
        let length = CGFloat(stretch.length) * maximumLength
        let magnitude = max(0.0001, settings.speedFraction)
        let end = CGPoint(x: pivot.x + CGFloat(vector.x / magnitude) * length,
                          y: pivot.y + CGFloat(vector.y / magnitude) * length)
        let tint = NSColor.controlAccentColor
        if length >= 4 {
            let unit = CGVector(dx: (end.x - pivot.x) / length, dy: (end.y - pivot.y) / length)
            let normal = CGVector(dx: -unit.dy, dy: unit.dx)
            let headLength = min(14, max(6, length * 0.4)) * CGFloat(stretch.thicknessScale)
            let halfHeadWidth = headLength * 0.58
            let arrow = NSBezierPath()
            arrow.lineWidth = (pressed ? 5.4 : 5) * CGFloat(stretch.thicknessScale)
            arrow.lineCapStyle = .round
            arrow.lineJoinStyle = .round
            arrow.move(to: pivot)
            arrow.line(to: end)
            arrow.move(to: CGPoint(x: end.x - unit.dx * headLength + normal.dx * halfHeadWidth,
                                  y: end.y - unit.dy * headLength + normal.dy * halfHeadWidth))
            arrow.line(to: end)
            arrow.line(to: CGPoint(x: end.x - unit.dx * headLength - normal.dx * halfHeadWidth,
                                  y: end.y - unit.dy * headLength - normal.dy * halfHeadWidth))
            tint.setStroke()
            arrow.stroke()
            // A quiet hit-target cue appears only while the user holds the arrow.
            if pressed {
                tint.withAlphaComponent(0.12).setFill()
                NSBezierPath(ovalIn: CGRect(x: end.x - 14, y: end.y - 14, width: 28, height: 28)).fill()
            }
        }
        tint.withAlphaComponent(length < 4 ? 0.65 : 1).setFill()
        NSBezierPath(ovalIn: CGRect(x: pivot.x - 3.2, y: pivot.y - 3.2, width: 6.4, height: 6.4)).fill()
        if window?.firstResponder === self {
            NSColor.keyboardFocusIndicatorColor.withAlphaComponent(0.65).setStroke()
            let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 21, yRadius: 21)
            ring.lineWidth = 2
            ring.stroke()
        }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        stopMotion()
        if event.clickCount >= 2 { commit(WindSettings()); return }
        pressed = true
        stretch.beginDrag(length: settings.speedFraction)
        update(from: event)
    }

    override func mouseDragged(with event: NSEvent) { update(from: event) }
    override func mouseUp(with event: NSEvent) {
        update(from: event)
        pressed = false
        stretch.release(to: settings.speedFraction,
                        reducedMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        startSpringIfNeeded()
        needsDisplay = true
    }

    private func update(from event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        var vector = SIMD2(Float((point.x - pivot.x) / maximumLength), Float((point.y - pivot.y) / maximumLength))
        if hypot(vector.x, vector.y) < 0.055 { vector = .zero }
        stretch.drag(to: hypot(vector.x, vector.y),
                     reducedMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        if event.modifierFlags.contains(.shift), vector != .zero {
            let heading = atan2(vector.x, -vector.y) * 180 / .pi
            commit(WindSettings(headingDegrees: (heading / 45).rounded() * 45,
                                speedFraction: hypot(vector.x, vector.y)))
        } else { commit(WindSettings(vector: vector)) }
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        let fine = event.modifierFlags.contains(.option)
        switch event.keyCode {
        case 123: adjust(angle: fine ? -1 : -15)
        case 124: adjust(angle: fine ? 1 : 15)
        case 126: adjust(strength: fine ? 0.01 : 0.05)
        case 125: adjust(strength: fine ? -0.01 : -0.05)
        case 49, 115: commit(WindSettings())
        case 53: stopMotion(); onClose?()
        default: super.keyDown(with: event)
        }
    }

    private func adjust(angle: Float = 0, strength: Float = 0) {
        stopMotion()
        let speed = max(angle == 0 ? 0 : 0.05, settings.speedFraction + strength)
        commit(WindSettings(headingDegrees: settings.headingDegrees + angle, speedFraction: speed))
    }

    private func commit(_ value: WindSettings) {
        guard value != settings else { return }
        settings = value
        onChange?(value)
        NSAccessibility.post(element: self, notification: .valueChanged)
    }

    private func startSpringIfNeeded() {
        springTimer?.invalidate()
        springTimer = nil
        guard stretch.isSettling else { return }
        previousTick = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            MainActor.assumeIsolated {
                guard self.window != nil else { self.stopMotion(); return }
                let now = ProcessInfo.processInfo.systemUptime
                let needsAnotherFrame = self.stretch.step(dt: Float(now - self.previousTick))
                self.previousTick = now
                self.needsDisplay = true
                if !needsAnotherFrame {
                    self.springTimer?.invalidate()
                    self.springTimer = nil
                }
            }
        }
        timer.tolerance = 0.002
        RunLoop.main.add(timer, forMode: .common)
        springTimer = timer
    }
}

/// The wind page inside the menu bar panel, built around the same arrow pad.
struct PanelWindPage: View {
    @ObservedObject var model: SnowyPanelModel

    var body: some View {
        VStack(spacing: 12) {
            PanelPageHeader(title: "Wind", back: model.back) {
                Button("Reset") { model.setWind(WindSettings()) }
                    .controlSize(.small)
                    .disabled(model.wind.speedFraction < 0.01)
                    .accessibilityLabel("Reset wind to calm")
            }
            WindPadView(settings: model.wind, onChange: model.setWind, onClose: model.back)
                .frame(width: 216, height: 216)
            VStack(spacing: 3) {
                Text(model.wind.moodLine)
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .contentTransition(.numericText())
                    .accessibilityLabel(model.wind.spokenDescription)
                Text("Drag from the center to set the wind")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .padding(.bottom, 2)
        }
        .padding(12)
    }
}

private struct WindPadView: NSViewRepresentable {
    var settings: WindSettings
    var onChange: (WindSettings) -> Void
    var onClose: () -> Void

    func makeNSView(context: Context) -> WindPad {
        // The pad takes focus (and shows its ring) when clicked or tabbed to, not on arrival.
        let pad = WindPad(frame: CGRect(x: 0, y: 0, width: 216, height: 216))
        pad.settings = settings
        return pad
    }

    func updateNSView(_ pad: WindPad, context: Context) {
        pad.onChange = onChange
        pad.onClose = onClose
        if pad.settings != settings { pad.settings = settings }
    }

    static func dismantleNSView(_ pad: WindPad, coordinator: ()) {
        pad.stopMotion()
    }
}
