import AppKit
import SwiftUI

/// Unified interactive top-edge fastener supporting 5 tactile stationery attachments:
/// Push-Pin (SceneKit PBR 3D), Clear Tape, Opaque Washi Tape, Metallic Paperclip, and Foldback Binder Clip.
/// Clicking any fastener toggles Always-on-Top with a physical pressed/lifted visual response.
struct NoteFastenerView: View, Equatable {
    let fastener: NoteFastener
    let isPinnedOnTop: Bool
    let tint: NoteTint
    var isDraggingNote: Bool = false
    let onToggleAlwaysOnTop: () -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.fastener == rhs.fastener
            && lhs.isPinnedOnTop == rhs.isPinnedOnTop
            && lhs.tint == rhs.tint
            && lhs.isDraggingNote == rhs.isDraggingNote
    }

    var body: some View {
        switch fastener {
        case .pin:
            PushPinView(
                isPinnedOnTop: isPinnedOnTop,
                tint: tint,
                isDraggingNote: isDraggingNote,
                onToggleAlwaysOnTop: onToggleAlwaysOnTop
            )
            .equatable()

        case .clearTape:
            FastenerButtonShell(
                isPinnedOnTop: isPinnedOnTop,
                isDraggingNote: isDraggingNote,
                onToggleAlwaysOnTop: onToggleAlwaysOnTop
            ) { isHovered, isPressed in
                ClearTapeVisual(
                    isPinnedOnTop: isPinnedOnTop,
                    isHovered: isHovered,
                    isPressed: isPressed,
                    isDraggingNote: isDraggingNote
                )
            }

        case .washiTape:
            FastenerButtonShell(
                isPinnedOnTop: isPinnedOnTop,
                isDraggingNote: isDraggingNote,
                onToggleAlwaysOnTop: onToggleAlwaysOnTop
            ) { isHovered, isPressed in
                WashiTapeVisual(
                    tint: tint,
                    isPinnedOnTop: isPinnedOnTop,
                    isHovered: isHovered,
                    isPressed: isPressed,
                    isDraggingNote: isDraggingNote
                )
            }

        case .paperclip:
            FastenerButtonShell(
                isPinnedOnTop: isPinnedOnTop,
                isDraggingNote: isDraggingNote,
                onToggleAlwaysOnTop: onToggleAlwaysOnTop
            ) { isHovered, isPressed in
                PaperclipVisual(
                    tint: tint,
                    isPinnedOnTop: isPinnedOnTop,
                    isHovered: isHovered,
                    isPressed: isPressed,
                    isDraggingNote: isDraggingNote
                )
            }

        case .binderClip:
            FastenerButtonShell(
                isPinnedOnTop: isPinnedOnTop,
                isDraggingNote: isDraggingNote,
                onToggleAlwaysOnTop: onToggleAlwaysOnTop
            ) { isHovered, isPressed in
                BinderClipVisual(
                    tint: tint,
                    isPinnedOnTop: isPinnedOnTop,
                    isHovered: isHovered,
                    isPressed: isPressed,
                    isDraggingNote: isDraggingNote
                )
            }
        }
    }
}

// MARK: - Shared Interactive Fastener Button Shell

private struct FastenerButtonShell<Visual: View>: View {
    let isPinnedOnTop: Bool
    let isDraggingNote: Bool
    let onToggleAlwaysOnTop: () -> Void
    @ViewBuilder let visual: (_ isHovered: Bool, _ isPressed: Bool) -> Visual

    @State private var isHovered = false

    var body: some View {
        Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            withAnimation(.spring(response: 0.36, dampingFraction: 0.72)) {
                onToggleAlwaysOnTop()
            }
        } label: {
            Color.clear
                .frame(width: 78, height: 48)
        }
        .buttonStyle(
            FastenerPressStyle(
                isPinnedOnTop: isPinnedOnTop,
                isDraggingNote: isDraggingNote,
                isHovered: isHovered,
                visual: visual
            )
        )
        .onHover { hovering in
            withAnimation(.spring(response: 0.24, dampingFraction: 0.76)) {
                isHovered = hovering
            }
        }
        .help(isPinnedOnTop ? "Unpin from top" : "Pin on top")
        .accessibilityLabel(isPinnedOnTop ? "Unpin from top" : "Pin on top")
        .accessibilityValue(isPinnedOnTop ? "Pinned on top" : "Not pinned on top")
    }
}

private struct FastenerPressStyle<Visual: View>: ButtonStyle {
    let isPinnedOnTop: Bool
    let isDraggingNote: Bool
    let isHovered: Bool
    @ViewBuilder let visual: (_ isHovered: Bool, _ isPressed: Bool) -> Visual

    func makeBody(configuration: Configuration) -> some View {
        visual(isHovered, configuration.isPressed)
            .frame(width: 112, height: 104, alignment: .top)
            .contentShape(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .path(in: CGRect(x: 16, y: PaperCanvasMetrics.topInset - 32, width: 80, height: 50))
            )
            .animation(.spring(response: 0.36, dampingFraction: 0.72), value: isPinnedOnTop)
            .animation(.spring(response: 0.36, dampingFraction: 0.72), value: isDraggingNote)
            .animation(.spring(response: 0.24, dampingFraction: 0.76), value: isHovered)
            .animation(.spring(response: 0.16, dampingFraction: 0.74), value: configuration.isPressed)
    }
}

// MARK: - 1. Clear Translucent Frosted Tape (Serrated Dispenser Ends)

private struct ClearTapeVisual: View {
    let isPinnedOnTop: Bool
    let isHovered: Bool
    let isPressed: Bool
    let isDraggingNote: Bool

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = (colorScheme == .dark)
        let lift: CGFloat = isDraggingNote ? 1.12 : (isPinnedOnTop ? (isPressed ? -0.1 : 0.0) : (isPressed ? 0.65 : 1.0))
        let posLift = max(0, lift)
        let stripShape = SerratedTapeShape(teethCount: 6, toothDepth: 2.2)

        ZStack {
            // Subtle contact shadow on paper expanding smoothly as tape peels up
            stripShape
                .fill(Color.black.opacity(dark ? (0.20 + Double(posLift) * 0.12) : (0.075 + Double(posLift) * 0.065)))
                .frame(width: 76, height: 23)
                .offset(x: 0.6 + posLift * 1.4, y: 1.4 + posLift * 2.6)
                .blur(radius: 1.3 + posLift * 2.0)

            // Frosted semi-transparent Scotch tape body
            ZStack {
                stripShape
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: Color.white.opacity(dark ? 0.26 : 0.56), location: 0.0),
                                .init(color: Color(red: 0.96, green: 0.95, blue: 0.90).opacity(dark ? 0.18 : 0.40), location: 0.45),
                                .init(color: Color.white.opacity(dark ? 0.24 : 0.52), location: 1.0)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                // Diagonal glossy cellophane specular reflection shifting subtly on peel
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.16 + Double(posLift) * 0.05),
                        .init(color: Color.white.opacity(dark ? 0.28 : 0.58), location: 0.34 + Double(posLift) * 0.06),
                        .init(color: Color.white.opacity(dark ? 0.08 : 0.18), location: 0.44 + Double(posLift) * 0.06),
                        .init(color: .clear, location: 0.58 + Double(posLift) * 0.05)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .clipShape(stripShape)

                // Subtle adhesive frost edge catchlight
                stripShape
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(dark ? 0.42 : 0.84),
                                Color.white.opacity(dark ? 0.14 : 0.32)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.7
                    )
            }
            .frame(width: 76, height: 23)
            .scaleEffect((isPressed ? 0.975 : (isHovered && !isDraggingNote ? 1.03 : 1.0)) * (1.0 + 0.015 * posLift))
            .rotation3DEffect(
                .degrees(Double(16.0 * posLift) + (isHovered && !isDraggingNote ? 2.5 : 0)),
                axis: (x: 0.22, y: -1.0, z: 0),
                anchor: .leading,
                perspective: 0.45
            )
            .brightness(isHovered && !isDraggingNote ? 0.025 : 0)
        }
        .rotationEffect(.degrees(-2.2 - Double(posLift) * 0.8))
        .offset(y: PaperCanvasMetrics.topInset - 11.5 - lift * 1.9 + (isPressed ? 0.8 : 0))
    }
}

// MARK: - 2. Opaque Matte Washi / Masking Tape (Torn Ends + Color-Harmonized)

private struct WashiTapeVisual: View {
    let tint: NoteTint
    let isPinnedOnTop: Bool
    let isHovered: Bool
    let isPressed: Bool
    let isDraggingNote: Bool

    @Environment(\.colorScheme) private var colorScheme

    private var washiPalette: (base: Color, shade: Color, showsGoldStars: Bool) {
        switch tint {
        case .neutral:
            // Classic warm terracotta-vermilion masking tape (like reference image 5!)
            return (Color(red: 0.86, green: 0.38, blue: 0.23), Color(red: 0.72, green: 0.27, blue: 0.15), false)
        case .warm:
            return (Color(red: 0.84, green: 0.67, blue: 0.44), Color(red: 0.71, green: 0.53, blue: 0.32), false)
        case .butter:
            return (Color(red: 0.91, green: 0.45, blue: 0.35), Color(red: 0.77, green: 0.33, blue: 0.24), false)
        case .apricot:
            return (Color(red: 0.85, green: 0.32, blue: 0.30), Color(red: 0.70, green: 0.22, blue: 0.20), false)
        case .terracotta:
            return (Color(red: 0.90, green: 0.84, blue: 0.74), Color(red: 0.78, green: 0.71, blue: 0.60), true)
        case .blush:
            return (Color(red: 0.89, green: 0.28, blue: 0.32), Color(red: 0.74, green: 0.19, blue: 0.23), false)
        case .lavender:
            // Cream washi tape with delicate gold foil stars (like reference image 3!)
            return (Color(red: 0.93, green: 0.90, blue: 0.83), Color(red: 0.82, green: 0.78, blue: 0.70), true)
        case .sky:
            return (Color(red: 0.35, green: 0.52, blue: 0.69), Color(red: 0.25, green: 0.40, blue: 0.56), false)
        case .cobalt:
            return (Color(red: 0.89, green: 0.84, blue: 0.73), Color(red: 0.77, green: 0.71, blue: 0.60), true)
        case .mint:
            return (Color(red: 0.34, green: 0.60, blue: 0.52), Color(red: 0.24, green: 0.48, blue: 0.41), false)
        case .sage:
            return (Color(red: 0.83, green: 0.77, blue: 0.66), Color(red: 0.71, green: 0.64, blue: 0.53), false)
        case .sand:
            return (Color(red: 0.79, green: 0.44, blue: 0.31), Color(red: 0.65, green: 0.32, blue: 0.21), false)
        }
    }

    var body: some View {
        let dark = (colorScheme == .dark)
        let lift: CGFloat = isDraggingNote ? 1.12 : (isPinnedOnTop ? (isPressed ? -0.1 : 0.0) : (isPressed ? 0.65 : 1.0))
        let posLift = max(0, lift)
        let palette = washiPalette
        let tapeShape = TornWashiTapeShape()

        ZStack {
            // Soft contact shadow cast onto the paper expanding smoothly on peel
            tapeShape
                .fill(Color.black.opacity(dark ? (0.30 + Double(posLift) * 0.16) : (0.11 + Double(posLift) * 0.09)))
                .frame(width: 80, height: 24)
                .offset(x: 0.8 + posLift * 1.4, y: 1.6 + posLift * 2.8)
                .blur(radius: 1.4 + posLift * 2.2)

            // Matte opaque Japanese washi paper strip
            ZStack {
                tapeShape
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: palette.base, location: 0.0),
                                .init(color: palette.base.opacity(0.96), location: 0.65),
                                .init(color: palette.shade, location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                // Subtle washi fiber texture
                if let grain = PaperGrainCache.tile(for: .laidCotton) {
                    Image(decorative: grain, scale: 2.0)
                        .resizable(resizingMode: .tile)
                        .blendMode(.multiply)
                        .opacity(0.18)
                        .clipShape(tapeShape)
                }

                // Optional delicate gold-foil star motif on cream washi
                if palette.showsGoldStars {
                    WashiStarPattern()
                        .clipShape(tapeShape)
                }

                // Soft matte paper highlight along top edge
                tapeShape
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.36),
                                Color.black.opacity(0.14)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.6
                    )
            }
            .frame(width: 80, height: 24)
            .scaleEffect((isPressed ? 0.975 : (isHovered && !isDraggingNote ? 1.03 : 1.0)) * (1.0 + 0.015 * posLift))
            .rotation3DEffect(
                .degrees(Double(18.0 * posLift) + (isHovered && !isDraggingNote ? 2.5 : 0)),
                axis: (x: 0.16, y: -1.0, z: 0),
                anchor: .leading,
                perspective: 0.45
            )
            .brightness(isHovered && !isDraggingNote ? 0.025 : 0)
        }
        .rotationEffect(.degrees(-1.6 - Double(posLift) * 0.8))
        .offset(y: PaperCanvasMetrics.topInset - 12.0 - lift * 2.1 + (isPressed ? 0.8 : 0))
    }
}

private struct WashiStarPattern: View {
    var body: some View {
        Canvas { context, size in
            let gold = Color(red: 0.76, green: 0.58, blue: 0.24).opacity(0.75)
            let positions: [(CGFloat, CGFloat, CGFloat)] = [
                (14, 8, 2.6), (31, 15, 2.2), (48, 7, 2.8), (64, 14, 2.4), (22, 19, 1.8), (57, 19, 1.9)
            ]
            for (x, y, r) in positions {
                var p = Path()
                for i in 0..<8 {
                    let angle = (CGFloat(i) / 8.0) * .pi * 2 - .pi / 2
                    let rad = (i % 2 == 0) ? r : r * 0.42
                    let pt = CGPoint(x: x + cos(angle) * rad, y: y + sin(angle) * rad)
                    if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                }
                p.closeSubpath()
                context.fill(p, with: .color(gold))
            }
        }
    }
}

// MARK: - 3. Metallic Wire Paperclip (Realistic Layered Brass / Titanium / Rose-Bronze)

private struct PaperclipVisual: View {
    let tint: NoteTint
    let isPinnedOnTop: Bool
    let isHovered: Bool
    let isPressed: Bool
    let isDraggingNote: Bool

    @Environment(\.colorScheme) private var colorScheme

    private var wireColors: (highlight: Color, mid: Color, shadow: Color) {
        switch tint.pinPalette.metalFinish {
        case .satinBrass:
            return (
                Color(red: 0.96, green: 0.88, blue: 0.64),
                Color(red: 0.78, green: 0.64, blue: 0.36),
                Color(red: 0.46, green: 0.36, blue: 0.18)
            )
        case .brushedTitanium:
            return (
                Color(red: 0.96, green: 0.97, blue: 0.99),
                Color(red: 0.74, green: 0.77, blue: 0.82),
                Color(red: 0.42, green: 0.45, blue: 0.50)
            )
        case .roseBronze:
            return (
                Color(red: 0.96, green: 0.83, blue: 0.78),
                Color(red: 0.79, green: 0.58, blue: 0.52),
                Color(red: 0.48, green: 0.32, blue: 0.28)
            )
        }
    }

    var body: some View {
        let dark = (colorScheme == .dark)
        let lift: CGFloat = isDraggingNote ? 1.12 : (isPinnedOnTop ? (isPressed ? -0.12 : 0.0) : (isPressed ? 0.65 : 1.0))
        let posLift = max(0, lift)
        let colors = wireColors
        let baseY: CGFloat = PaperCanvasMetrics.topInset - 21.0
        let clipLiftY: CGFloat = -5.6 * lift

        ZStack(alignment: .top) {
            // Wire cast shadow onto the paper (clipped to paper region y >= PaperCanvasMetrics.topInset)
            PaperclipFrontWirePath()
                .stroke(
                    Color.black.opacity(dark ? (0.32 + Double(posLift) * 0.10) : (0.22 - Double(posLift) * 0.04)),
                    style: StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round)
                )
                .frame(width: 24, height: 50)
                .offset(
                    x: 1.6 + posLift * 1.8,
                    y: baseY + clipLiftY + 1.6 + posLift * 2.0
                )
                .blur(radius: 1.2 + posLift * 1.6)
                .mask(
                    VStack(spacing: 0) {
                        Color.clear.frame(height: PaperCanvasMetrics.topInset)
                        Color.black
                    }
                )

            // Back wire top arch peeking above the paper edge
            PaperclipBackLoopPath()
                .stroke(
                    LinearGradient(
                        colors: [colors.mid, colors.shadow],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round)
                )
                .frame(width: 24, height: 50)
                .offset(y: baseY + clipLiftY)
                .mask(
                    VStack(spacing: 0) {
                        Color.black.frame(height: PaperCanvasMetrics.topInset + 1.5)
                        Color.clear
                    }
                )

            // Front continuous metallic paperclip wire resting over the paper
            ZStack {
                PaperclipFrontWirePath()
                    .stroke(
                        LinearGradient(
                            stops: [
                                .init(color: colors.highlight, location: 0.0),
                                .init(color: colors.mid, location: 0.42),
                                .init(color: colors.shadow, location: 0.78),
                                .init(color: colors.highlight, location: 1.0)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round)
                    )

                // Hairline specular metal catchlight ridge along center of wire
                PaperclipFrontWirePath()
                    .stroke(
                        colors.highlight.opacity(0.75),
                        style: StrokeStyle(lineWidth: 0.85, lineCap: .round, lineJoin: .round)
                    )
                    .offset(x: -0.35, y: -0.35)
            }
            .frame(width: 24, height: 50)
            .offset(y: baseY + clipLiftY)
            .brightness(isHovered && !isDraggingNote ? 0.03 : 0)
        }
        .rotationEffect(.degrees(7.5 + Double(posLift) * 2.8), anchor: UnitPoint(x: 0.5, y: 0.42))
        .rotation3DEffect(
            .degrees(Double(posLift) * 9.5 + (isHovered && !isDraggingNote ? 3.0 : 0)),
            axis: (x: 1, y: -0.25, z: 0),
            anchor: UnitPoint(x: 0.5, y: 0.44),
            perspective: 0.45
        )
        .scaleEffect((isPressed ? 0.96 : (isHovered && !isDraggingNote ? 1.04 : 1.0)) * (1.0 + 0.02 * posLift), anchor: UnitPoint(x: 0.5, y: 0.42))
        .offset(y: isPressed ? 1.0 : 0)
    }
}

private struct PaperclipFrontWirePath: Shape {
    func path(in rect: CGRect) -> Path {
        // Outer right leg descending into bottom U-turn, ascending left leg, top U-turn, and inner tongue
        var p = Path()
        let w = rect.width
        let h = rect.height
        // Start near top-left inner end, go up over top arch, down right side, around bottom arch, up left side
        p.move(to: CGPoint(x: w * 0.68, y: h * 0.58))
        p.addLine(to: CGPoint(x: w * 0.68, y: h * 0.24))
        p.addArc(
            center: CGPoint(x: w * 0.50, y: h * 0.24),
            radius: w * 0.18,
            startAngle: .degrees(0),
            endAngle: .degrees(180),
            clockwise: true
        )
        p.addLine(to: CGPoint(x: w * 0.32, y: h * 0.78))
        p.addArc(
            center: CGPoint(x: w * 0.55, y: h * 0.78),
            radius: w * 0.23,
            startAngle: .degrees(180),
            endAngle: .degrees(0),
            clockwise: true
        )
        p.addLine(to: CGPoint(x: w * 0.78, y: h * 0.18))
        p.addArc(
            center: CGPoint(x: w * 0.50, y: h * 0.18),
            radius: w * 0.28,
            startAngle: .degrees(0),
            endAngle: .degrees(180),
            clockwise: true
        )
        p.addLine(to: CGPoint(x: w * 0.22, y: h * 0.42))
        return p
    }
}

private struct PaperclipBackLoopPath: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let w = rect.width
        let h = rect.height
        p.move(to: CGPoint(x: w * 0.22, y: h * 0.42))
        p.addLine(to: CGPoint(x: w * 0.22, y: h * 0.18))
        p.addArc(
            center: CGPoint(x: w * 0.50, y: h * 0.18),
            radius: w * 0.28,
            startAngle: .degrees(180),
            endAngle: .degrees(0),
            clockwise: false
        )
        p.addLine(to: CGPoint(x: w * 0.78, y: h * 0.42))
        return p
    }
}

// MARK: - 4. Foldback Metallic Binder Clip (Brass / Matte Charcoal / Rose-Bronze)

private struct BinderClipVisual: View {
    let tint: NoteTint
    let isPinnedOnTop: Bool
    let isHovered: Bool
    let isPressed: Bool
    let isDraggingNote: Bool

    @Environment(\.colorScheme) private var colorScheme

    private var clipPalette: (jawLight: Color, jawMid: Color, jawDark: Color, wireLight: Color, wireMid: Color) {
        switch tint.pinPalette.metalFinish {
        case .satinBrass:
            return (
                Color(red: 0.91, green: 0.80, blue: 0.54),
                Color(red: 0.73, green: 0.60, blue: 0.34),
                Color(red: 0.44, green: 0.34, blue: 0.16),
                Color(red: 0.94, green: 0.85, blue: 0.60),
                Color(red: 0.72, green: 0.60, blue: 0.34)
            )
        case .brushedTitanium:
            // Classic matte charcoal-black binder clip with brushed steel wire handles (like image 1!)
            return (
                Color(red: 0.30, green: 0.31, blue: 0.34),
                Color(red: 0.17, green: 0.18, blue: 0.20),
                Color(red: 0.08, green: 0.09, blue: 0.10),
                Color(red: 0.94, green: 0.95, blue: 0.98),
                Color(red: 0.68, green: 0.71, blue: 0.76)
            )
        case .roseBronze:
            return (
                Color(red: 0.90, green: 0.73, blue: 0.68),
                Color(red: 0.73, green: 0.52, blue: 0.46),
                Color(red: 0.44, green: 0.29, blue: 0.25),
                Color(red: 0.95, green: 0.82, blue: 0.77),
                Color(red: 0.74, green: 0.54, blue: 0.48)
            )
        }
    }

    var body: some View {
        let dark = (colorScheme == .dark)
        let lift: CGFloat = isDraggingNote ? 1.12 : (isPinnedOnTop ? (isPressed ? -0.12 : 0.0) : (isPressed ? 0.62 : 1.0))
        let posLift = max(0, lift)
        let pal = clipPalette
        let liftY: CGFloat = -4.2 * lift

        ZStack(alignment: .top) {
            // 1. Cast shadow from binder clip jaw onto the paper
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(Color.black.opacity(dark ? (0.38 + Double(posLift) * 0.10) : (0.24 - Double(posLift) * 0.03)))
                .frame(width: 36 + posLift * 2.0, height: 14 + posLift * 1.4)
                .offset(
                    x: 1.0 + posLift * 1.4,
                    y: PaperCanvasMetrics.topInset + 2.5 + liftY + 1.5 + posLift * 2.4
                )
                .blur(radius: 2.0 + posLift * 2.0)
                .mask(
                    VStack(spacing: 0) {
                        Color.clear.frame(height: PaperCanvasMetrics.topInset)
                        Color.black
                    }
                )

            // 2. Iconic pinched-teardrop wire handle protruding above the jaw
            ZStack {
                BinderClipWireHandleShape()
                    .stroke(
                        Color.black.opacity(dark ? 0.36 : 0.16),
                        style: StrokeStyle(lineWidth: 2.3, lineCap: .round, lineJoin: .round)
                    )
                    .offset(x: 1.0 + posLift * 0.6, y: 1.4 + posLift * 0.8)
                    .blur(radius: 1.2 + posLift * 0.6)

                BinderClipWireHandleShape()
                    .stroke(
                        LinearGradient(
                            colors: [pal.wireLight, pal.wireMid, pal.wireLight],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        style: StrokeStyle(lineWidth: 2.1, lineCap: .round, lineJoin: .round)
                    )
            }
            .frame(width: 24, height: 24)
            .rotation3DEffect(
                .degrees(Double(-6.0 * posLift)),
                axis: (x: 1, y: 0, z: 0),
                anchor: .bottom,
                perspective: 0.45
            )
            .offset(y: PaperCanvasMetrics.topInset - 27.5 + liftY)

            // 3. Folded metallic triangular/trapezoid jaw straddling the paper's top edge
            ZStack {
                BinderClipJawShape()
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: pal.jawDark, location: 0.0),
                                .init(color: pal.jawLight, location: 0.28),
                                .init(color: pal.jawMid, location: 0.62),
                                .init(color: pal.jawDark, location: 0.88),
                                .init(color: pal.jawLight.opacity(0.85), location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                // Horizontal metallic specular highlight across the rolled lip
                Capsule()
                    .fill(Color.white.opacity(0.32))
                    .frame(width: 31, height: 1.6)
                    .offset(y: -4.5)

                // Bottom curled wire-pivot barrel
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [pal.jawLight, pal.jawDark],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 35, height: 3.2)
                    .offset(y: 7.0)

                // Subtle vertical side bevels
                BinderClipJawShape()
                    .stroke(Color.white.opacity(0.20), lineWidth: 0.55)
            }
            .frame(width: 36, height: 19)
            .offset(y: PaperCanvasMetrics.topInset - 6.0 + liftY)
            .brightness(isHovered && !isDraggingNote ? 0.03 : 0)
        }
        .scaleEffect((isPressed ? 0.96 : (isHovered && !isDraggingNote ? 1.04 : 1.0)) * (1.0 + 0.02 * posLift), anchor: UnitPoint(x: 0.5, y: 0.36))
        .rotation3DEffect(
            .degrees(Double(10.0 * posLift) + (isHovered && !isDraggingNote ? 3.5 : 0)),
            axis: (x: 1, y: 0, z: 0),
            anchor: UnitPoint(x: 0.5, y: 0.45),
            perspective: 0.45
        )
        .offset(y: isPressed ? 1.0 : 0)
    }
}

private struct BinderClipWireHandleShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let w = rect.width
        let h = rect.height
        // Left pin emerging from jaw -> pinched waist -> rounded crown -> pinched waist -> right pin
        p.move(to: CGPoint(x: w * 0.22, y: h * 0.96))
        p.addCurve(
            to: CGPoint(x: w * 0.36, y: h * 0.54),
            control1: CGPoint(x: w * 0.24, y: h * 0.72),
            control2: CGPoint(x: w * 0.34, y: h * 0.66)
        )
        p.addCurve(
            to: CGPoint(x: w * 0.50, y: h * 0.08),
            control1: CGPoint(x: w * 0.14, y: h * 0.34),
            control2: CGPoint(x: w * 0.22, y: h * 0.08)
        )
        p.addCurve(
            to: CGPoint(x: w * 0.64, y: h * 0.54),
            control1: CGPoint(x: w * 0.78, y: h * 0.08),
            control2: CGPoint(x: w * 0.86, y: h * 0.34)
        )
        p.addCurve(
            to: CGPoint(x: w * 0.78, y: h * 0.96),
            control1: CGPoint(x: w * 0.66, y: h * 0.66),
            control2: CGPoint(x: w * 0.76, y: h * 0.72)
        )
        return p
    }
}

private struct BinderClipJawShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let topInset: CGFloat = 2.0
        p.move(to: CGPoint(x: rect.minX + topInset, y: rect.minY + 1.5))
        p.addQuadCurve(
            to: CGPoint(x: rect.minX + topInset + 2, y: rect.minY),
            control: CGPoint(x: rect.minX + topInset, y: rect.minY)
        )
        p.addLine(to: CGPoint(x: rect.maxX - topInset - 2, y: rect.minY))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX - topInset, y: rect.minY + 1.5),
            control: CGPoint(x: rect.maxX - topInset, y: rect.minY)
        )
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - 2))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX - 2, y: rect.maxY),
            control: CGPoint(x: rect.maxX, y: rect.maxY)
        )
        p.addLine(to: CGPoint(x: rect.minX + 2, y: rect.maxY))
        p.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.maxY - 2),
            control: CGPoint(x: rect.minX, y: rect.maxY)
        )
        p.closeSubpath()
        return p
    }
}

// MARK: - Tape Edge Shapes

private struct SerratedTapeShape: Shape {
    let teethCount: Int
    let toothDepth: CGFloat

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let step = rect.height / CGFloat(teethCount)
        p.move(to: CGPoint(x: rect.minX + toothDepth, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - toothDepth, y: rect.minY))

        // Right serrated dispenser edge
        for i in 0..<teethCount {
            let yMid = rect.minY + (CGFloat(i) + 0.5) * step
            let yEnd = rect.minY + CGFloat(i + 1) * step
            p.addLine(to: CGPoint(x: rect.maxX, y: yMid))
            p.addLine(to: CGPoint(x: rect.maxX - toothDepth, y: yEnd))
        }

        p.addLine(to: CGPoint(x: rect.minX + toothDepth, y: rect.maxY))

        // Left serrated dispenser edge
        for i in stride(from: teethCount - 1, through: 0, by: -1) {
            let yMid = rect.minY + (CGFloat(i) + 0.5) * step
            let yStart = rect.minY + CGFloat(i) * step
            p.addLine(to: CGPoint(x: rect.minX, y: yMid))
            p.addLine(to: CGPoint(x: rect.minX + toothDepth, y: yStart))
        }

        p.closeSubpath()
        return p
    }
}

private struct TornWashiTapeShape: Shape {
    func path(in rect: CGRect) -> Path {
        let rightOffsets: [CGFloat] = [0.0, -1.8, -0.5, -2.4, -1.0, -2.0, -0.4, -1.5, 0.0]
        let leftOffsets: [CGFloat] = [0.0, 1.4, 0.3, 2.2, 0.8, 1.9, 0.5, 1.6, 0.0]
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + leftOffsets[0], y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX + rightOffsets[0], y: rect.minY))

        let count = rightOffsets.count - 1
        for i in 1...count {
            let t = CGFloat(i) / CGFloat(count)
            p.addLine(to: CGPoint(x: rect.maxX + rightOffsets[i], y: rect.minY + rect.height * t))
        }
        for i in stride(from: count, through: 0, by: -1) {
            let t = CGFloat(i) / CGFloat(count)
            p.addLine(to: CGPoint(x: rect.minX + leftOffsets[i], y: rect.minY + rect.height * t))
        }
        p.closeSubpath()
        return p
    }
}
