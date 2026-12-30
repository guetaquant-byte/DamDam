import AppKit
import Foundation
import QuartzCore
import SwiftUI

// MARK: - Observable State Model

enum HUDPhase: Equatable {
    case hidden
    case listening
    case processing
    case done
    case error
}

final class HUDState: ObservableObject {
    @Published var phase: HUDPhase = .hidden
    @Published var isExpanded: Bool = false
    @Published var teardropFactor: Double = 1.0
    @Published var isWindowShown: Bool = false
    @Published var words: [AnimatedWord] = []
    @Published var fullText: String = ""
    @Published var isRTL: Bool = true
    @Published var copied: Bool = false
    @Published var needsAXHint: Bool = false
    @Published var isHovering: Bool = false
    @Published var errorMessage: String = ""
    @Published var topOffset: CGFloat = 38.0
    let physics = VoicePhysicsModel()

    struct AnimatedWord: Identifiable, Equatable {
        let id: String
        let text: String
    }

    func setLiveText(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        fullText = trimmed

        let asciiLetters = trimmed.unicodeScalars.filter { $0.isASCII && $0.properties.isAlphabetic }.count
        let persianLetters = trimmed.unicodeScalars.filter { $0.value >= 0x0600 && $0.value <= 0x06FF }.count
        isRTL = persianLetters >= asciiLetters

        let tokens = trimmed.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).map(String.init)
        let tailTokens = tokens.count > 24 ? Array(tokens.suffix(24)) : tokens
        let baseIdx = max(0, tokens.count - tailTokens.count)
        let next = tailTokens.enumerated().map { offset, tok in
            AnimatedWord(id: "\(baseIdx + offset)-\(tok)", text: tok)
        }
        if next != words {
            words = next
        }
    }
}

// MARK: - OS 27 WWDC 2026 Refined Siri Palette

private enum OS27SiriColors {
    static let pink = Color(red: 0.90, green: 0.42, blue: 0.68)
    static let blue = Color(red: 0.28, green: 0.52, blue: 0.94)
    static let purple = Color(red: 0.56, green: 0.38, blue: 0.88)
    static let amber = Color(red: 0.95, green: 0.56, blue: 0.38)
    static let mint = Color(red: 0.34, green: 0.88, blue: 0.68)
}

// MARK: - Active Behind-Window Glass (stays crystal-clear even in non-key NSPanel!)

private struct ActiveHudGlassView: NSViewRepresentable {
    let alpha: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let ve = NSVisualEffectView()
        ve.material = .hudWindow
        ve.blendingMode = .behindWindow
        ve.state = .active
        ve.appearance = NSAppearance(named: .darkAqua)
        ve.alphaValue = alpha
        return ve
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.state = .active
        nsView.alphaValue = alpha
    }
}

private struct NativeClearGlass<S: Shape>: ViewModifier {
    let shape: S
    let alpha: CGFloat

    init(shape: S, interactive: Bool = false, alpha: CGFloat = 0.58) {
        self.shape = shape
        self.alpha = alpha
    }

    func body(content: Content) -> some View {
        content
            .background(ActiveHudGlassView(alpha: alpha).clipShape(shape))
    }
}

// MARK: - Unified Teardrop-to-Liquid-Wobble Shape (Gaussian Droplet + Fourier Harmonics)

struct LiquidDropletOrbShape: Shape {
    var time: Double
    var audioLevel: Double
    var teardrop: Double

    var animatableData: Double {
        get { teardrop }
        set { teardrop = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let cx = rect.midX
        let cy = rect.midY + CGFloat(teardrop) * (rect.height * 0.06)
        let baseRadius = Double(min(rect.width, rect.height)) * 0.42
        let steps = 64
        let stepAngle = (Double.pi * 2.0) / Double(steps)

        var points: [CGPoint] = []
        points.reserveCapacity(steps)

        for i in 0..<steps {
            let theta = Double(i) * stepAngle
            var diff = theta + Double.pi / 2.0
            while diff > Double.pi { diff -= Double.pi * 2.0 }
            while diff < -Double.pi { diff += Double.pi * 2.0 }

            let tip = teardrop * baseRadius * 0.58 * exp(-pow(diff / 0.52, 2.0))
            let shoulder = -teardrop * baseRadius * 0.14 * exp(-pow((abs(diff) - 0.85) / 0.45, 2.0))

            let h1 = sin(theta * 3.0 + time * 3.0)
            let h2 = cos(theta * 2.0 - time * 2.3) * 0.65
            let h3 = sin(theta * 5.0 + time * 4.2) * 0.35
            let wobbleAmp = baseRadius * (0.022 + min(1.0, audioLevel) * 0.085) * max(0.0, 1.0 - teardrop * 0.7)

            let r = baseRadius + tip + shoulder + (h1 + h2 + h3) * wobbleAmp
            points.append(CGPoint(x: cx + CGFloat(r * cos(theta)), y: cy + CGFloat(r * sin(theta))))
        }

        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)

        let count = points.count
        for i in 0..<count {
            let p0 = points[(i - 1 + count) % count]
            let p1 = points[i]
            let p2 = points[(i + 1) % count]
            let p3 = points[(i + 2) % count]
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) * 0.18, y: p1.y + (p2.y - p0.y) * 0.18)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) * 0.18, y: p2.y - (p3.y - p1.y) * 0.18)
            path.addCurve(to: p2, control1: c1, control2: c2)
        }
        path.closeSubpath()
        return path
    }
}

// MARK: - 60/120fps Decoupled Spring Physics Engine (Zero @Published Audio Stutter)

struct Spring1D {
    var value: Double
    var velocity: Double = 0.0
    var target: Double
    var stiffness: Double
    var damping: Double

    mutating func step(dt: Double) {
        let clampedDt = min(0.033, max(0.001, dt))
        let force = stiffness * (target - value) - damping * velocity
        velocity += force * clampedDt
        value += velocity * clampedDt
    }
}

final class VoicePhysicsModel {
    var level = Spring1D(value: 0.0, target: 0.0, stiffness: 95, damping: 16)
    var pitch = Spring1D(value: 0.0, target: 0.0, stiffness: 55, damping: 13)
    var nodY = Spring1D(value: 0.0, target: 0.0, stiffness: 110, damping: 13)
    var tilt = Spring1D(value: 0.0, target: 0.0, stiffness: 45, damping: 10)
    var blink = Spring1D(value: 1.0, target: 1.0, stiffness: 360, damping: 26)
    var eyeScale = Spring1D(value: 1.0, target: 1.0, stiffness: 110, damping: 15)
    var browLift = Spring1D(value: 0.0, target: 0.0, stiffness: 90, damping: 14)
    var mouthOpen = Spring1D(value: 0.0, target: 0.0, stiffness: 70, damping: 13)
    var mouthWidth = Spring1D(value: 0.92, target: 0.92, stiffness: 70, damping: 13)
    var mouthSkew = Spring1D(value: 0.0, target: 0.0, stiffness: 70, damping: 13)

    var phase: HUDPhase = .hidden
    var hasWords: Bool = false

    private var lastTime: Double = CFAbsoluteTimeGetCurrent()
    private var nextBlinkTime: Double = CFAbsoluteTimeGetCurrent() + 2.6
    private var blinkEndTime: Double = 0.0
    private var lastNodTime: Double = 0.0
    private var lastSwayFlipTime: Double = 0.0
    private var prevRawLevel: Double = 0.0
    private var nodDirection: Double = 1.0

    func reset(phase: HUDPhase) {
        self.phase = phase
        let now = CFAbsoluteTimeGetCurrent()
        lastTime = now
        nextBlinkTime = now + 2.6
        blinkEndTime = 0.0
        lastNodTime = 0.0
        lastSwayFlipTime = now
        prevRawLevel = 0.0
        level.value = 0.0; level.velocity = 0.0; level.target = 0.0
        pitch.value = 0.0; pitch.velocity = 0.0; pitch.target = 0.0
        nodY.value = 0.0; nodY.velocity = 0.0; nodY.target = 0.0
        tilt.value = 0.0; tilt.velocity = 0.0; tilt.target = 0.0
        blink.value = 1.0; blink.velocity = 0.0; blink.target = 1.0
        eyeScale.value = 1.0; eyeScale.velocity = 0.0; eyeScale.target = 1.0
        browLift.value = 0.0; browLift.velocity = 0.0; browLift.target = 0.0
        mouthOpen.value = 0.0; mouthOpen.velocity = 0.0; mouthOpen.target = 0.0
        mouthWidth.value = 0.92; mouthWidth.velocity = 0.0; mouthWidth.target = 0.92
        mouthSkew.value = 0.0; mouthSkew.velocity = 0.0; mouthSkew.target = 0.0
    }

    func ingestAudio(level rawLevel: Double, pitch rawPitch: Double) {
        let clampedLevel = min(1.0, max(0.0, rawLevel))
        level.target = clampedLevel

        if rawPitch >= 0.0 {
            pitch.target = (min(1.0, max(0.0, rawPitch)) - 0.5) * 2.0
        } else {
            pitch.target *= 0.88
        }

        let now = CFAbsoluteTimeGetCurrent()
        if (clampedLevel - prevRawLevel) > 0.07 && clampedLevel > 0.16 && (now - lastNodTime) > 0.45 {
            nodY.velocity += 75.0 + clampedLevel * 55.0
            if (now - lastSwayFlipTime) > 2.2 {
                nodDirection *= -1.0
                lastSwayFlipTime = now
            }
            tilt.target = nodDirection * (5.0 + clampedLevel * 5.0)
            lastNodTime = now
        } else if clampedLevel < 0.10 {
            tilt.target = 0.0
        }
        prevRawLevel = clampedLevel
    }

    func step(now: Double) {
        let dt = min(1.0 / 30.0, max(1.0 / 240.0, now - lastTime))
        lastTime = now

        if phase == .listening {
            if level.value < 0.16 && now >= nextBlinkTime {
                blink.target = 0.08
                blinkEndTime = now + 0.11
                nextBlinkTime = now + Double.random(in: 2.8...4.4)
            } else if blinkEndTime > 0.0 && now >= blinkEndTime {
                blink.target = 1.0
                blinkEndTime = 0.0
            } else if level.value >= 0.16 && blinkEndTime == 0.0 {
                blink.target = 1.0
            }

            browLift.target = level.value * 3.8 + max(0.0, pitch.value) * 2.8
            eyeScale.target = 1.0 + level.value * 0.22
            nodY.target = hasWords ? 1.2 : 0.0

            // 5-expression listening mouth state machine
            if level.value > 0.55 || pitch.value > 0.35 {
                // 1. Curious 'o' on high pitch or emphasis
                mouthOpen.target = 0.85
                mouthWidth.target = 0.55
                mouthSkew.target = 0.0
            } else if pitch.value < -0.20 {
                // 2. Thoughtful side smirk on low tone
                mouthOpen.target = 0.0
                mouthWidth.target = 0.85
                mouthSkew.target = 0.75
            } else if level.value > 0.20 {
                // 3. Warm engaged smile while steadily speaking
                mouthOpen.target = 0.12
                mouthWidth.target = 1.18
                mouthSkew.target = 0.0
            } else {
                // 4. Calm attentive smile in quiet listening
                mouthOpen.target = 0.0
                mouthWidth.target = 0.92
                mouthSkew.target = 0.0
            }
        } else if phase == .processing {
            blink.target = 1.0
            tilt.target = -5.0
            nodY.target = -2.0
            browLift.target = 1.8
            eyeScale.target = 0.85
            mouthOpen.target = 0.0
            mouthWidth.target = 0.85
            mouthSkew.target = 0.75
        } else {
            blink.target = 1.0
            tilt.target = 0.0
            nodY.target = 0.0
            browLift.target = 0.0
            eyeScale.target = 1.0
            mouthOpen.target = 0.0
            mouthWidth.target = 0.92
            mouthSkew.target = 0.0
        }

        level.step(dt: dt)
        pitch.step(dt: dt)
        nodY.step(dt: dt)
        nodY.value = min(7.0, max(-5.0, nodY.value))
        tilt.step(dt: dt)
        blink.step(dt: dt)
        eyeScale.step(dt: dt)
        browLift.step(dt: dt)
        mouthOpen.step(dt: dt)
        mouthWidth.step(dt: dt)
        mouthSkew.step(dt: dt)
    }
}

// MARK: - GPU-Accelerated 60/120fps Duolingo/Pixar Character Face Canvas

struct DamDamFaceCanvas: View {
    let physics: VoicePhysicsModel
    let phase: HUDPhase

    var body: some View {
        Canvas { ctx, size in
            let cx = size.width * 0.5
            let cy = size.height * 0.5

            let gazeX: CGFloat = phase == .processing ? -3.0 : 0.0
            let gazeY: CGFloat = CGFloat(physics.nodY.value - physics.pitch.value * 5.0)

            ctx.translateBy(x: cx + gazeX, y: cy + gazeY)
            ctx.rotate(by: .degrees(physics.tilt.value))

            if phase == .done {
                // 5. Joyful green upward-curved Pixar/EVE happy eyes (^ ^) + matching happy smile
                let green = Color(red: 0.10, green: 0.78, blue: 0.50)
                let halo = Color.white.opacity(0.50)
                for side in [-1.0, 1.0] {
                    let ex = CGFloat(side * 12.5)
                    var arc = Path()
                    arc.move(to: CGPoint(x: ex - 7.0, y: -1.5))
                    arc.addQuadCurve(to: CGPoint(x: ex + 7.0, y: -1.5), control: CGPoint(x: ex, y: -10.5))
                    ctx.stroke(arc, with: .color(halo), style: StrokeStyle(lineWidth: 4.8, lineCap: .round))
                    ctx.stroke(arc, with: .color(green), style: StrokeStyle(lineWidth: 2.8, lineCap: .round))
                }
                var smile = Path()
                smile.move(to: CGPoint(x: -8.5, y: 10.5))
                smile.addQuadCurve(to: CGPoint(x: 8.5, y: 10.5), control: CGPoint(x: 0.0, y: 18.5))
                ctx.stroke(smile, with: .color(halo), style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                ctx.stroke(smile, with: .color(green), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                return
            }

            let lv = max(0.0, min(1.0, physics.level.value))
            let eyeCenterY: CGFloat = -4.5
            let eyeW = CGFloat(10.8 * (0.95 + lv * 0.14))
            let eyeH = max(2.6, CGFloat(14.2 * physics.eyeScale.value * physics.blink.value))
            let browY = eyeCenterY - (eyeH * 0.5) - 5.0 - CGFloat(physics.browLift.value)

            // Warm subtle cheek blush dots when speaking
            if phase == .listening && lv > 0.08 {
                let blushAlpha = min(0.55, lv * 0.60)
                for side in [-1.0, 1.0] {
                    let bx = CGFloat(side * 21.0)
                    let by = eyeCenterY + (eyeH * 0.5) - 1.0
                    let blushRect = CGRect(x: bx - 3.5, y: by - 2.0, width: 7.0, height: 4.0)
                    ctx.fill(Path(ellipseIn: blushRect), with: .color(OS27SiriColors.pink.opacity(blushAlpha)))
                }
            }

            for side in [-1.0, 1.0] {
                let ex = CGFloat(side * 12.5)

                // Expressive curved eyebrow (frosted-white halo + dark-indigo core for universal contrast)
                var brow = Path()
                brow.move(to: CGPoint(x: ex - 5.0, y: browY + 1.5))
                brow.addQuadCurve(
                    to: CGPoint(x: ex + 5.0, y: browY + 1.5),
                    control: CGPoint(x: ex, y: browY - 2.0)
                )
                ctx.stroke(
                    brow,
                    with: .color(Color.white.opacity(0.58)),
                    style: StrokeStyle(lineWidth: 3.8, lineCap: .round)
                )
                ctx.stroke(
                    brow,
                    with: .color(Color(red: 0.10, green: 0.18, blue: 0.34).opacity(0.92)),
                    style: StrokeStyle(lineWidth: 1.9, lineCap: .round)
                )

                // Luminous cyan outer halo behind eye for pure-black wallpapers
                let eyeRect = CGRect(x: ex - eyeW * 0.5, y: eyeCenterY - eyeH * 0.5, width: eyeW, height: eyeH)
                let haloRect = eyeRect.insetBy(dx: -1.2, dy: -1.2)
                let haloPath = Path(roundedRect: haloRect, cornerRadius: haloRect.width * 0.5)
                ctx.stroke(haloPath, with: .color(Color.cyan.opacity(0.32 + lv * 0.25)), lineWidth: 1.8)

                // Glossy dark-indigo capsule eye
                let eyePath = Path(roundedRect: eyeRect, cornerRadius: eyeW * 0.5)
                ctx.fill(
                    eyePath,
                    with: .linearGradient(
                        Gradient(colors: [
                            Color(red: 0.07, green: 0.10, blue: 0.22),
                            Color(red: 0.13, green: 0.19, blue: 0.38),
                        ]),
                        startPoint: CGPoint(x: ex, y: eyeRect.minY),
                        endPoint: CGPoint(x: ex, y: eyeRect.maxY)
                    )
                )
                ctx.stroke(eyePath, with: .color(Color.white.opacity(0.75)), lineWidth: 1.35)
                ctx.stroke(eyePath, with: .color(Color.cyan.opacity(0.85)), lineWidth: 0.9)

                // Crisp white specular catchlight
                if physics.blink.value > 0.35 {
                    let dotSize: CGFloat = 3.2
                    let dotY = eyeCenterY - eyeH * 0.24 - CGFloat(physics.pitch.value * 1.2)
                    let dotRect = CGRect(x: ex - 1.8 - dotSize * 0.5, y: dotY - dotSize * 0.5, width: dotSize, height: dotSize)
                    ctx.fill(Path(ellipseIn: dotRect), with: .color(Color.white.opacity(0.96)))
                }
            }

            // Smooth 5-expression listening mouth
            let mOpen = max(0.0, min(1.0, physics.mouthOpen.value))
            let mWidth = CGFloat(13.0 * max(0.45, physics.mouthWidth.value))
            let mSkew = CGFloat(physics.mouthSkew.value)
            let mouthY: CGFloat = 12.5
            let mouthInk = Color(red: 0.10, green: 0.16, blue: 0.32).opacity(0.90)

            if mOpen > 0.35 {
                // Cute curious 'o' / oval mouth
                let ovalW = max(5.5, mWidth * 0.65)
                let ovalH = CGFloat(4.5 + mOpen * 5.0)
                let ovalRect = CGRect(x: -ovalW * 0.5, y: mouthY - ovalH * 0.5, width: ovalW, height: ovalH)
                let ovalPath = Path(ellipseIn: ovalRect)
                ctx.fill(ovalPath, with: .color(Color(red: 0.08, green: 0.12, blue: 0.26).opacity(0.85)))
                ctx.stroke(ovalPath, with: .color(Color.white.opacity(0.75)), lineWidth: 1.6)
            } else {
                // Smooth morphing smile / thoughtful side-smirk (frosted-white halo + dark-indigo core)
                var mouth = Path()
                let halfW = mWidth * 0.5
                let leftY = mouthY - mSkew * 1.5
                let rightY = mouthY - mSkew * 2.8
                let curveAmt: CGFloat = CGFloat(2.5) + (CGFloat(1.0) - abs(mSkew)) * CGFloat(2.2) + CGFloat(mOpen * 3.0)
                let ctrlY = mouthY + curveAmt
                mouth.move(to: CGPoint(x: -halfW, y: leftY))
                mouth.addQuadCurve(
                    to: CGPoint(x: halfW, y: rightY),
                    control: CGPoint(x: mSkew * 2.2, y: ctrlY)
                )
                ctx.stroke(mouth, with: .color(Color.white.opacity(0.58)), style: StrokeStyle(lineWidth: 4.0, lineCap: .round))
                ctx.stroke(mouth, with: .color(mouthInk), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
            }
        }
        .frame(width: 72, height: 72)
    }
}

// MARK: - Internal Fluid Siri Silk Ribbons (normal blend = vivid on BOTH pure white & dark!)

struct SiriInnerRibbons: View {
    let level: Double
    let phase: HUDPhase
    let time: Double

    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            let midY = h * 0.5
            let ampScale: Double

            switch phase {
            case .listening:
                ampScale = 0.28 + min(1.0, level * 1.2) * 0.72
            case .processing:
                ampScale = 0.45
            case .done:
                ampScale = 0.24
            case .error:
                ampScale = 0.18
            case .hidden:
                ampScale = 0.10
            }

            let ribbons: [(color: Color, speed: Double, freq: Double, phaseShift: Double, ampMul: Double, width: CGFloat)] = phase == .done ? [
                (OS27SiriColors.mint, 3.2, 2.2, 0.0, 0.55, 3.2),
                (OS27SiriColors.blue, -2.5, 2.6, 1.4, 0.42, 2.4),
            ] : phase == .error ? [
                (Color.orange, 3.0, 2.2, 0.0, 0.5, 3.0),
                (Color.red.opacity(0.8), -2.4, 2.5, 1.0, 0.4, 2.2),
            ] : [
                (OS27SiriColors.blue, 3.4, 2.0, 0.0, 0.85, 4.2),
                (OS27SiriColors.purple, -2.8, 2.5, 1.3, 0.75, 3.6),
                (OS27SiriColors.pink, 4.1, 2.9, 2.4, 0.68, 3.0),
                (OS27SiriColors.amber, -3.6, 2.3, 3.9, 0.56, 2.4),
            ]

            ctx.blendMode = .normal

            for r in ribbons {
                var p = Path()
                let steps = 36
                for i in 0...steps {
                    let u = Double(i) / Double(steps)
                    let edge = sin(u * .pi)
                    let envelope = edge * edge
                    let yOff = sin(u * .pi * r.freq + time * r.speed + r.phaseShift) * (h * 0.34 * ampScale * r.ampMul * envelope)
                    let pt = CGPoint(x: u * w, y: midY + yOff)
                    if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                }
                ctx.stroke(p, with: .color(r.color.opacity(0.78)), style: StrokeStyle(lineWidth: r.width, lineCap: .round))
            }

            var core = Path()
            let steps = 36
            for i in 0...steps {
                let u = Double(i) / Double(steps)
                let edge = sin(u * .pi)
                let env = edge * edge
                let yOff = sin(u * .pi * 2.6 + time * 4.2) * (h * 0.18 * ampScale * env)
                let pt = CGPoint(x: u * w, y: midY + yOff)
                if i == 0 { core.move(to: pt) } else { core.addLine(to: pt) }
            }
            ctx.stroke(core, with: .color(Color.white.opacity(0.86)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        }
        .blur(radius: phase == .processing ? 2.2 : 1.0)
    }
}

// MARK: - Magic Streaming Word Chip

private struct MagicWordChip: View {
    let text: String
    @State private var appeared = false

    var body: some View {
        Text(text)
            .font(persianFont(size: 14.0))
            .foregroundStyle(Color(red: 0.10, green: 0.11, blue: 0.15).opacity(appeared ? 1.0 : 0.0))
            .blur(radius: appeared ? 0 : 7)
            .offset(y: appeared ? 0 : 4)
            .scaleEffect(appeared ? 1.0 : 0.92)
            .onAppear {
                withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                    appeared = true
                }
            }
    }

    private func persianFont(size: CGFloat) -> Font {
        if NSFont(name: "Vazirmatn-Medium", size: size) != nil {
            return .custom("Vazirmatn-Medium", size: size)
        }
        return .system(size: size, weight: .medium)
    }
}

// MARK: - Clean RTL / LTR Wrapping Flow Layout

struct MagicFlowLayout: Layout {
    var spacing: CGFloat = 5
    var lineSpacing: CGFloat = 5
    var isRTL: Bool = true

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? 360
        let rows = computeRows(maxWidth: maxW, subviews: subviews)
        let totalH = rows.reduce(0) { $0 + $1.height } + max(0, CGFloat(rows.count - 1)) * lineSpacing
        let widest = rows.map { $0.width }.max() ?? 0
        return CGSize(width: min(maxW, widest), height: totalH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = computeRows(maxWidth: bounds.width, subviews: subviews)
        var y = bounds.minY
        for row in rows {
            if isRTL {
                var x = bounds.maxX
                for item in row.items {
                    x -= item.size.width
                    item.subview.place(
                        at: CGPoint(x: x, y: y + (row.height - item.size.height) * 0.5),
                        proposal: ProposedViewSize(item.size)
                    )
                    x -= spacing
                }
            } else {
                var x = bounds.minX
                for item in row.items {
                    item.subview.place(
                        at: CGPoint(x: x, y: y + (row.height - item.size.height) * 0.5),
                        proposal: ProposedViewSize(item.size)
                    )
                    x += item.size.width + spacing
                }
            }
            y += row.height + lineSpacing
        }
    }

    private struct RowItem { let subview: LayoutSubview; let size: CGSize }
    private struct Row { var items: [RowItem] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func computeRows(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for sv in subviews {
            let sz = sv.sizeThatFits(.unspecified)
            let extra = current.items.isEmpty ? sz.width : spacing + sz.width
            if !current.items.isEmpty && current.width + extra > maxWidth {
                rows.append(current)
                current = Row(items: [RowItem(subview: sv, size: sz)], width: sz.width, height: sz.height)
            } else {
                current.items.append(RowItem(subview: sv, size: sz))
                current.width += extra
                current.height = max(current.height, sz.height)
            }
        }
        if !current.items.isEmpty { rows.append(current) }
        return rows
    }
}

// MARK: - Clean Isolated OS 27 Siri Liquid Glass Droplet HUD
// Zero white line above orb! Zero GlassEffectContainer scrambling!
// Orb glides cleanly out from behind the MacBook notch and blooms smoothly!

struct OS27SiriDropletRootView: View {
    @ObservedObject var state: HUDState
    var onCopy: () -> Void
    var onHoverChange: (Bool) -> Void

    private let orbSize: CGFloat = 80.0

    var body: some View {
        ZStack(alignment: .top) {
            if state.isWindowShown {
                TimelineView(.animation) { timeline in
                    let t = timeline.date.timeIntervalSinceReferenceDate
                    let _ = state.physics.step(now: t)
                    let reactive = state.phase == .listening ? max(0.0, min(1.0, state.physics.level.value)) : 0.0
                    let voiceScale = 1.0 + CGFloat(reactive * 0.09)
                    let nodSquash = CGFloat(min(0.05, max(-0.05, state.physics.nodY.value * 0.004)))
                    let stateScale: CGFloat = state.phase == .processing ? 0.88 : (state.phase == .done ? 1.04 : 1.0)
                    let restingTopY = state.topOffset + 12.0
                    let headTilt: Double = state.physics.tilt.value * 0.45
                    let headNodY = CGFloat(state.physics.nodY.value * 0.45)

                    VStack(spacing: 14) {
                        // Crisp 3D Cut-Glass Droplet/Wobble Orb emerging higher & smaller from inside the notch
                        glassOrbContent(time: t, reactive: reactive)
                            .rotationEffect(.degrees(state.phase == .listening ? headTilt : 0))
                            .scaleEffect(
                                x: state.isExpanded ? (stateScale * voiceScale * (1.0 + nodSquash)) : 0.18,
                                y: state.isExpanded ? (stateScale * voiceScale * (1.0 - nodSquash)) : 0.18
                            )
                            .opacity(state.isExpanded ? 1.0 : 0.0)
                            .offset(y: state.isExpanded ? (state.phase == .listening ? headNodY : 0) : -54)
                            .padding(.top, restingTopY)

                        // Bright frosted-white Liquid Glass text capsule (dark ink always legible!)
                        if state.isExpanded && (state.phase == .listening || state.phase == .processing || state.phase == .done) {
                            VStack(spacing: 8) {
                                Group {
                                    if state.words.isEmpty {
                                        Text(statusCaption)
                                            .font(persianFont(size: 13.5))
                                            .foregroundStyle(Color(red: 0.15, green: 0.16, blue: 0.20))
                                            .padding(.horizontal, 16)
                                            .padding(.vertical, 6)
                                    } else {
                                        MagicFlowLayout(spacing: 4.5, lineSpacing: 5, isRTL: state.isRTL) {
                                            ForEach(state.words) { w in
                                                MagicWordChip(text: w.text)
                                            }
                                        }
                                        .frame(maxWidth: 370, alignment: state.isRTL ? .trailing : .leading)
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 10)
                                    }
                                }
                                .background(
                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                        .fill(Color.white.opacity(state.words.isEmpty ? 0.88 : 0.94))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                                .strokeBorder(Color.black.opacity(0.08), lineWidth: 0.8)
                                        )
                                        .shadow(color: Color.black.opacity(0.14), radius: 10, y: 4)
                                )
                                .animation(.spring(response: 0.34, dampingFraction: 0.80), value: state.words.count)

                                if state.phase == .done && !state.fullText.isEmpty {
                                    VStack(spacing: 6) {
                                        Button(action: onCopy) {
                                            HStack(spacing: 6) {
                                                Image(systemName: state.copied ? "checkmark" : "doc.on.doc")
                                                    .font(.system(size: 12, weight: .semibold))
                                                Text(state.copied ? "کپی شد" : "کپی متن")
                                                    .font(persianFont(size: 13.0))
                                            }
                                            .foregroundStyle(state.copied ? Color(red: 0.08, green: 0.58, blue: 0.38) : Color(red: 0.10, green: 0.11, blue: 0.15))
                                            .padding(.horizontal, 16)
                                            .padding(.vertical, 7)
                                            .contentShape(Capsule())
                                            .background(
                                                Capsule(style: .continuous)
                                                    .fill(Color.white.opacity(0.94))
                                                    .overlay(
                                                        Capsule(style: .continuous)
                                                            .strokeBorder(Color.black.opacity(0.08), lineWidth: 0.8)
                                                    )
                                                    .shadow(color: Color.black.opacity(0.14), radius: 8, y: 3)
                                            )
                                        }
                                        .buttonStyle(.plain)
                                        .onHover { hovering in
                                            onHoverChange(hovering)
                                        }

                                        if state.needsAXHint {
                                            Text("برای پیست خودکار، دسترسی کنترل کلید را فعال کنید")
                                                .font(persianFont(size: 11.0))
                                                .foregroundStyle(Color.orange)
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 3)
                                                .background(
                                                    Capsule(style: .continuous)
                                                        .fill(Color.white.opacity(0.92))
                                                        .overlay(Capsule().strokeBorder(Color.black.opacity(0.08), lineWidth: 0.7))
                                                )
                                        }
                                    }
                                    .transition(.opacity.combined(with: .scale(scale: 0.90)))
                                }
                            }
                            .transition(.opacity.combined(with: .offset(y: -8)))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .top)
                }
            }

            if state.phase == .error && state.isWindowShown && !state.errorMessage.isEmpty {
                Text(state.errorMessage)
                    .font(persianFont(size: 12.5))
                    .foregroundStyle(Color.orange)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .modifier(NativeClearGlass(shape: Capsule(style: .continuous), interactive: false))
                    .padding(.top, state.topOffset + 108)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private func glassOrbContent(time t: Double, reactive: Double) -> some View {
        let orbShape = LiquidDropletOrbShape(time: t, audioLevel: reactive, teardrop: state.teardropFactor)
        ZStack {
            // Subtle outer rim thickness (center stays 100% crystal transparent!)
            orbShape
                .fill(
                    RadialGradient(
                        colors: [
                            Color.clear,
                            Color.clear,
                            Color(red: 0.14, green: 0.18, blue: 0.28).opacity(0.14),
                            Color(red: 0.08, green: 0.10, blue: 0.18).opacity(0.26),
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: orbSize * 0.50
                    )
                )

            // Delicate ambient Siri color glow at lower center behind the eyes
            Ellipse()
                .fill(
                    LinearGradient(
                        colors: [OS27SiriColors.blue.opacity(0.22), OS27SiriColors.pink.opacity(0.20)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(width: orbSize * 0.62, height: orbSize * 0.28)
                .offset(y: orbSize * 0.16)
                .blur(radius: 6)

            // GPU-accelerated 60/120fps Duolingo/Pixar character face inside the 3D glass orb
            DamDamFaceCanvas(physics: state.physics, phase: state.phase)

            // Top-left convex dome reflection
            Ellipse()
                .fill(
                    LinearGradient(
                        colors: [Color.white.opacity(0.90), Color.white.opacity(0.16), Color.clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: orbSize * 0.46, height: orbSize * 0.16)
                .offset(x: -orbSize * 0.10, y: -orbSize * 0.31)
                .rotationEffect(.degrees(-24))
                .blur(radius: 0.6)

            // Pinpoint specular sparkle
            Circle()
                .fill(Color.white.opacity(0.95))
                .frame(width: 4.0, height: 4.0)
                .offset(x: -orbSize * 0.24, y: -orbSize * 0.17)
                .blur(radius: 0.25)

            // Bottom chromatic caustic crescent
            Circle()
                .trim(from: 0.09, to: 0.41)
                .stroke(
                    LinearGradient(
                        colors: [OS27SiriColors.pink.opacity(0.62), Color.white.opacity(0.88), OS27SiriColors.blue.opacity(0.62)],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    style: StrokeStyle(lineWidth: 2.0, lineCap: .round)
                )
                .frame(width: orbSize - 5, height: orbSize - 5)
                .blur(radius: 0.9)

            // Inner dark refraction hairline (crisp glass visibility on pure WHITE!)
            orbShape
                .stroke(
                    LinearGradient(
                        colors: [Color.black.opacity(0.10), Color.black.opacity(0.22), Color.black.opacity(0.28)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )

            // Outer white + prismatic Fresnel rim
            orbShape
                .stroke(
                    LinearGradient(
                        colors: [Color.white.opacity(0.95), Color.cyan.opacity(0.45), OS27SiriColors.pink.opacity(0.42), Color.white.opacity(0.85)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.45
                )
        }
        .frame(width: 96, height: 108)
        .background(orbShape.fill(Color.clear))
        .modifier(NativeClearGlass(shape: Circle(), interactive: false, alpha: 0.32))
        .shadow(color: Color.white.opacity(0.18), radius: 8, x: 0, y: 0)
        .shadow(color: Color.black.opacity(0.24), radius: 12, x: 0, y: 6)
        .shadow(color: Color.black.opacity(0.10), radius: 3, x: 0, y: 1.5)
    }

    private var statusCaption: String {
        switch state.phase {
        case .listening: return "دارم گوش می‌دم…"
        case .processing: return "در حال پردازش…"
        case .done: return "انجام شد"
        default: return ""
        }
    }

    private func persianFont(size: CGFloat) -> Font {
        if NSFont(name: "Vazirmatn-Medium", size: size) != nil {
            return .custom("Vazirmatn-Medium", size: size)
        }
        return .system(size: size, weight: .medium)
    }
}

// MARK: - Top-Center NSPanel

final class HUDPanel: NSPanel {
    private let state = HUDState()
    private var hideWorkItem: DispatchWorkItem?
    private var hostingView: NSHostingView<OS27SiriDropletRootView>!

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 380),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        let root = OS27SiriDropletRootView(
            state: state,
            onCopy: { [weak self] in self?.handleCopy() },
            onHoverChange: { [weak self] hovering in self?.handleHover(hovering) }
        )
        hostingView = NSHostingView(rootView: root)
        hostingView.sizingOptions = []

        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = true
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        ignoresMouseEvents = true

        hostingView.frame = NSRect(x: 0, y: 0, width: 440, height: 380)
        hostingView.autoresizingMask = [.width, .height]
        contentView = hostingView
    }

    func showListening(badge: String) {
        hideWorkItem?.cancel()
        positionUnderBezel()
        ignoresMouseEvents = true
        state.words = []
        state.fullText = ""
        state.copied = false
        state.needsAXHint = false
        state.isHovering = false
        state.isRTL = true
        state.errorMessage = ""
        state.phase = .listening
        state.physics.reset(phase: .listening)
        state.isExpanded = false
        state.teardropFactor = 1.25
        state.isWindowShown = true
        orderFrontRegardless()

        DispatchQueue.main.async { [weak self] in
            withAnimation(.spring(response: 0.42, dampingFraction: 0.72)) {
                self?.state.isExpanded = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.13) { [weak self] in
                guard let self = self, self.state.isWindowShown else { return }
                withAnimation(.interpolatingSpring(stiffness: 170, damping: 13)) {
                    self.state.teardropFactor = 0.0
                }
            }
        }
    }

    func updateBadge(_ badge: String) {}

    func updateLevel(_ level: Float) {
        state.physics.ingestAudio(level: Double(level), pitch: -1.0)
    }

    func updateVoiceMetrics(level: Float, pitch: Float) {
        state.physics.ingestAudio(level: Double(level), pitch: Double(pitch))
    }

    func updateLiveText(_ text: String) {
        state.setLiveText(text)
        state.physics.hasWords = !state.words.isEmpty
    }

    func showProcessing() {
        hideWorkItem?.cancel()
        ignoresMouseEvents = true
        state.physics.phase = .processing
        withAnimation(.easeInOut(duration: 0.22)) {
            state.phase = .processing
        }
    }

    func flashDone(_ text: String, needsAX: Bool = false) {
        hideWorkItem?.cancel()
        if !text.isEmpty {
            state.setLiveText(text)
        }
        state.copied = false
        state.needsAXHint = needsAX
        positionUnderBezel()
        if !state.isWindowShown {
            state.isWindowShown = true
            state.isExpanded = true
            state.teardropFactor = 0.0
        }
        orderFrontRegardless()
        ignoresMouseEvents = state.fullText.isEmpty
        state.physics.phase = .done
        withAnimation(.spring(response: 0.30, dampingFraction: 0.80)) {
            state.phase = .done
            state.isExpanded = true
        }
        scheduleHide(after: state.fullText.isEmpty ? 0.5 : 4.5)
    }

    func showError(_ message: String) {
        hideWorkItem?.cancel()
        positionUnderBezel()
        ignoresMouseEvents = true
        state.errorMessage = message
        state.phase = .error
        state.physics.phase = .error
        state.isWindowShown = true
        orderFrontRegardless()
        withAnimation(.spring(response: 0.40, dampingFraction: 0.74)) {
            state.isExpanded = true
        }
        scheduleHide(after: 2.6)
    }

    func hide() {
        hideWorkItem?.cancel()
        ignoresMouseEvents = true
        withAnimation(.easeInOut(duration: 0.24)) {
            state.teardropFactor = 1.25
            state.isExpanded = false
        }
        let item = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            if !self.state.isExpanded {
                self.state.isWindowShown = false
                self.state.phase = .hidden
                self.state.words = []
                self.state.fullText = ""
                self.state.copied = false
                self.state.errorMessage = ""
                self.state.physics.reset(phase: .hidden)
                self.orderOut(nil)
            }
        }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28, execute: item)
    }

    private func handleCopy() {
        guard !state.fullText.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(state.fullText, forType: .string)
        SoundFeedback.shared.playStart()
        withAnimation(.spring(response: 0.25, dampingFraction: 0.75)) {
            state.copied = true
        }
        scheduleHide(after: 0.90)
    }

    private func handleHover(_ hovering: Bool) {
        state.isHovering = hovering
        if hovering {
            hideWorkItem?.cancel()
        } else if state.phase == .done {
            scheduleHide(after: 1.6)
        }
    }

    private func scheduleHide(after delay: TimeInterval) {
        hideWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            if self.state.isHovering && self.state.phase == .done { return }
            self.hide()
        }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func positionUnderBezel() {
        let screen = NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let screen = screen else { return }

        let panelW: CGFloat = 440
        let panelH: CGFloat = 380
        let safeTop = screen.safeAreaInsets.top

        let centerX: CGFloat
        if safeTop > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            state.topOffset = safeTop + 2
            centerX = (left.maxX + right.minX) / 2.0
        } else {
            state.topOffset = max(24, screen.frame.maxY - screen.visibleFrame.maxY) + 4
            centerX = screen.visibleFrame.midX
        }
        let topY = screen.frame.maxY
        setFrame(NSRect(x: centerX - panelW / 2.0, y: topY - panelH, width: panelW, height: panelH), display: true)
    }
}
