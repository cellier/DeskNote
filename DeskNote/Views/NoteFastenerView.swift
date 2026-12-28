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

        case .patternedTape:
            FastenerButtonShell(
                isPinnedOnTop: isPinnedOnTop,
                isDraggingNote: isDraggingNote,
                onToggleAlwaysOnTop: onToggleAlwaysOnTop
            ) { isHovered, isPressed in
                PatternedTapeVisual(
                    tint: tint,
                    isPinnedOnTop: isPinnedOnTop,
                    isHovered: isHovered,
                    isPressed: isPressed,
                    isDraggingNote: isDraggingNote
                )
            }

        case .cornerTape:
            CornerTapeFastenerView(
                tint: tint,
                isPinnedOnTop: isPinnedOnTop,
                isDraggingNote: isDraggingNote,
                onToggleAlwaysOnTop: onToggleAlwaysOnTop
            )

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

        case .bulldogClip:
            FastenerButtonShell(
                isPinnedOnTop: isPinnedOnTop,
                isDraggingNote: isDraggingNote,
                onToggleAlwaysOnTop: onToggleAlwaysOnTop
            ) { isHovered, isPressed in
                BulldogClipVisual(
                    tint: tint,
                    isPinnedOnTop: isPinnedOnTop,
                    isHovered: isHovered,
                    isPressed: isPressed,
                    isDraggingNote: isDraggingNote
                )
            }

        case .safetyPin:
            FastenerButtonShell(
                isPinnedOnTop: isPinnedOnTop,
                isDraggingNote: isDraggingNote,
                onToggleAlwaysOnTop: onToggleAlwaysOnTop
            ) { isHovered, isPressed in
                SafetyPinVisual(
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
            .frame(width: 132, height: 112, alignment: .top)
            .contentShape(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .path(in: CGRect(x: 16, y: PaperCanvasMetrics.topInset - 34, width: 100, height: 54))
            )
            .animation(.spring(response: 0.36, dampingFraction: 0.72), value: isPinnedOnTop)
            .animation(.spring(response: 0.36, dampingFraction: 0.72), value: isDraggingNote)
            .animation(.spring(response: 0.24, dampingFraction: 0.76), value: isHovered)
            .animation(.spring(response: 0.16, dampingFraction: 0.74), value: configuration.isPressed)
    }
}

// MARK: - 1. Clear Translucent Frosted Tape (Serrated Dispenser Ends + Animatable Peel)

private struct ClearTapeVisual: View {
    let isPinnedOnTop: Bool
    let isHovered: Bool
    let isPressed: Bool
    let isDraggingNote: Bool

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let targetLift: CGFloat = isDraggingNote ? 1.12 : (isPinnedOnTop ? (isPressed ? -0.10 : 0.0) : (isPressed ? 0.62 : 1.0))

        AnimatedClearTapeHardwareView(
            liftProgress: targetLift,
            hoverProgress: (isHovered && !isDraggingNote) ? 1.0 : 0.0,
            pressProgress: isPressed ? 1.0 : 0.0,
            dark: colorScheme == .dark
        )
        .animation(.spring(response: 0.36, dampingFraction: 0.70), value: targetLift)
        .animation(.spring(response: 0.24, dampingFraction: 0.76), value: isHovered)
        .animation(.spring(response: 0.16, dampingFraction: 0.74), value: isPressed)
    }
}

private struct AnimatedClearTapeHardwareView: View, Animatable {
    var liftProgress: CGFloat
    var hoverProgress: CGFloat
    var pressProgress: CGFloat
    let dark: Bool

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(liftProgress, AnimatablePair(hoverProgress, pressProgress)) }
        set {
            liftProgress = newValue.first
            hoverProgress = newValue.second.first
            pressProgress = newValue.second.second
        }
    }

    var body: some View {
        let posLift = max(0, liftProgress)
        let stripShape = SerratedTapeShape(teethCount: 7, toothDepth: 2.6)

        ZStack {
            // Subtle contact shadow on paper expanding smoothly as corner peels up
            stripShape
                .fill(Color.black.opacity(dark ? (0.20 + Double(posLift) * 0.14) : (0.075 + Double(posLift) * 0.075)))
                .frame(width: 94, height: 28)
                .offset(x: 0.7 + posLift * 2.0, y: 1.6 + posLift * 3.4)
                .blur(radius: 1.4 + posLift * 2.5)

            // Frosted semi-transparent Scotch tape body
            ZStack {
                stripShape
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: Color.white.opacity(dark ? 0.27 : 0.58), location: 0.0),
                                .init(color: Color(red: 0.96, green: 0.95, blue: 0.90).opacity(dark ? 0.18 : 0.40), location: 0.46),
                                .init(color: Color.white.opacity(dark ? 0.25 : 0.54), location: 1.0)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                // Diagonal glossy cellophane specular reflection sweeping smoothly across strip on peel
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.14 + Double(posLift) * 0.09),
                        .init(color: Color.white.opacity(dark ? 0.30 : 0.62), location: 0.32 + Double(posLift) * 0.11),
                        .init(color: Color.white.opacity(dark ? 0.09 : 0.20), location: 0.43 + Double(posLift) * 0.11),
                        .init(color: .clear, location: 0.56 + Double(posLift) * 0.09)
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
                                Color.white.opacity(dark ? 0.45 : 0.88),
                                Color.white.opacity(dark ? 0.14 : 0.32)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.75
                    )
            }
            .frame(width: 94, height: 28)
            .scaleEffect((1.0 - 0.025 * pressProgress) * (1.0 + 0.03 * hoverProgress) * (1.0 + 0.018 * posLift))
            .rotation3DEffect(
                .degrees(Double(18.0 * posLift) + Double(2.8 * hoverProgress)),
                axis: (x: 0.24, y: -1.0, z: 0),
                anchor: .leading,
                perspective: 0.44
            )
            .brightness(Double(0.025 * hoverProgress))
        }
        .rotationEffect(.degrees(-2.2 - Double(posLift) * 1.1))
        .offset(y: PaperCanvasMetrics.topInset - 14.0 - liftProgress * 2.4 + pressProgress * 0.8)
    }
}

// MARK: - 2. Opaque Matte Washi / Masking Tape (Torn Ends + Color-Harmonized + Animatable Peel)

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
        case .charcoal:
            return (Color(red: 0.88, green: 0.78, blue: 0.54), Color(red: 0.74, green: 0.63, blue: 0.38), true)
        case .midnight:
            return (Color(red: 0.78, green: 0.84, blue: 0.94), Color(red: 0.64, green: 0.71, blue: 0.84), true)
        case .espresso:
            return (Color(red: 0.90, green: 0.76, blue: 0.60), Color(red: 0.76, green: 0.61, blue: 0.44), false)
        case .forest:
            return (Color(red: 0.86, green: 0.80, blue: 0.64), Color(red: 0.72, green: 0.66, blue: 0.48), true)
        case .burgundy:
            return (Color(red: 0.92, green: 0.78, blue: 0.74), Color(red: 0.78, green: 0.63, blue: 0.59), true)
        case .plum:
            return (Color(red: 0.86, green: 0.80, blue: 0.94), Color(red: 0.72, green: 0.65, blue: 0.82), true)
        }
    }

    var body: some View {
        let targetLift: CGFloat = isDraggingNote ? 1.12 : (isPinnedOnTop ? (isPressed ? -0.10 : 0.0) : (isPressed ? 0.62 : 1.0))
        let pal = washiPalette

        AnimatedWashiTapeHardwareView(
            liftProgress: targetLift,
            hoverProgress: (isHovered && !isDraggingNote) ? 1.0 : 0.0,
            pressProgress: isPressed ? 1.0 : 0.0,
            baseColor: pal.base,
            shadeColor: pal.shade,
            showsGoldStars: pal.showsGoldStars,
            dark: colorScheme == .dark
        )
        .animation(.spring(response: 0.36, dampingFraction: 0.70), value: targetLift)
        .animation(.spring(response: 0.24, dampingFraction: 0.76), value: isHovered)
        .animation(.spring(response: 0.16, dampingFraction: 0.74), value: isPressed)
    }
}

private struct AnimatedWashiTapeHardwareView: View, Animatable {
    var liftProgress: CGFloat
    var hoverProgress: CGFloat
    var pressProgress: CGFloat
    let baseColor: Color
    let shadeColor: Color
    let showsGoldStars: Bool
    let dark: Bool

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(liftProgress, AnimatablePair(hoverProgress, pressProgress)) }
        set {
            liftProgress = newValue.first
            hoverProgress = newValue.second.first
            pressProgress = newValue.second.second
        }
    }

    var body: some View {
        let posLift = max(0, liftProgress)
        let tapeShape = TornWashiTapeShape()

        ZStack {
            // Soft contact shadow cast onto the paper expanding smoothly on peel
            tapeShape
                .fill(Color.black.opacity(dark ? (0.30 + Double(posLift) * 0.18) : (0.11 + Double(posLift) * 0.10)))
                .frame(width: 96, height: 28)
                .offset(x: 0.9 + posLift * 2.0, y: 1.8 + posLift * 3.5)
                .blur(radius: 1.5 + posLift * 2.6)

            // Matte opaque Japanese washi paper strip
            ZStack {
                tapeShape
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: baseColor, location: 0.0),
                                .init(color: baseColor.opacity(0.96), location: 0.65),
                                .init(color: shadeColor, location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                // Subtle daylight sheen rolling across the peeling strip
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.25),
                        .init(color: Color.white.opacity(Double(0.14 * posLift)), location: 0.68),
                        .init(color: .clear, location: 1.0)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .clipShape(tapeShape)

                // Subtle washi fiber texture
                if let grain = PaperGrainCache.tile(for: .laidCotton) {
                    Image(decorative: grain, scale: 2.0)
                        .resizable(resizingMode: .tile)
                        .blendMode(.multiply)
                        .opacity(0.18)
                        .clipShape(tapeShape)
                }

                // Optional delicate gold-foil star motif on cream washi
                if showsGoldStars {
                    WashiStarPattern()
                        .clipShape(tapeShape)
                }

                // Soft matte paper highlight along top edge
                tapeShape
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.38),
                                Color.black.opacity(0.14)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.65
                    )
            }
            .frame(width: 96, height: 28)
            .scaleEffect((1.0 - 0.025 * pressProgress) * (1.0 + 0.03 * hoverProgress) * (1.0 + 0.018 * posLift))
            .rotation3DEffect(
                .degrees(Double(19.5 * posLift) + Double(2.8 * hoverProgress)),
                axis: (x: 0.18, y: -1.0, z: 0),
                anchor: .leading,
                perspective: 0.44
            )
            .brightness(Double(0.025 * hoverProgress))
        }
        .rotationEffect(.degrees(-1.6 - Double(posLift) * 1.0))
        .offset(y: PaperCanvasMetrics.topInset - 14.0 - liftProgress * 2.6 + pressProgress * 0.8)
    }
}

// MARK: - 2B. Cute Patterned Japanese mt-Washi Tape (Gingham / Daisies / Hearts / Stripes / Polka Dots)

private enum CuteWashiMotif {
    case gingham
    case daisies
    case heartsAndStars
    case candyStripes
    case polkaDots
}

private struct PatternedTapeVisual: View {
    let tint: NoteTint
    let isPinnedOnTop: Bool
    let isHovered: Bool
    let isPressed: Bool
    let isDraggingNote: Bool

    @Environment(\.colorScheme) private var colorScheme

    private var spec: (base: Color, accent: Color, secondary: Color, motif: CuteWashiMotif) {
        switch tint {
        case .neutral:
            return (Color(red: 0.98, green: 0.95, blue: 0.92), Color(red: 0.90, green: 0.46, blue: 0.42), Color(red: 0.95, green: 0.72, blue: 0.68), .gingham)
        case .warm:
            return (Color(red: 0.97, green: 0.93, blue: 0.84), Color(red: 1.0, green: 0.99, blue: 0.96), Color(red: 0.92, green: 0.72, blue: 0.24), .daisies)
        case .butter:
            return (Color(red: 0.99, green: 0.92, blue: 0.76), Color(red: 1.0, green: 0.99, blue: 0.95), Color(red: 0.90, green: 0.56, blue: 0.30), .daisies)
        case .apricot:
            return (Color(red: 0.99, green: 0.91, blue: 0.87), Color(red: 0.90, green: 0.40, blue: 0.38), Color(red: 0.88, green: 0.68, blue: 0.28), .heartsAndStars)
        case .terracotta:
            return (Color(red: 0.96, green: 0.92, blue: 0.86), Color(red: 0.82, green: 0.44, blue: 0.34), Color(red: 0.90, green: 0.68, blue: 0.56), .candyStripes)
        case .blush:
            return (Color(red: 0.99, green: 0.92, blue: 0.94), Color(red: 0.88, green: 0.36, blue: 0.46), Color(red: 0.90, green: 0.70, blue: 0.34), .heartsAndStars)
        case .lavender:
            return (Color(red: 0.94, green: 0.91, blue: 0.98), Color(red: 0.66, green: 0.54, blue: 0.86), Color(red: 0.92, green: 0.74, blue: 0.40), .polkaDots)
        case .sky:
            return (Color(red: 0.93, green: 0.96, blue: 0.99), Color(red: 0.46, green: 0.66, blue: 0.86), Color(red: 0.72, green: 0.84, blue: 0.94), .gingham)
        case .cobalt:
            return (Color(red: 0.92, green: 0.94, blue: 0.98), Color(red: 0.38, green: 0.50, blue: 0.78), Color(red: 0.92, green: 0.76, blue: 0.36), .polkaDots)
        case .mint:
            return (Color(red: 0.91, green: 0.97, blue: 0.94), Color(red: 0.42, green: 0.72, blue: 0.62), Color(red: 0.70, green: 0.88, blue: 0.81), .gingham)
        case .sage:
            return (Color(red: 0.91, green: 0.95, blue: 0.90), Color(red: 1.0, green: 0.99, blue: 0.96), Color(red: 0.90, green: 0.74, blue: 0.30), .daisies)
        case .sand:
            return (Color(red: 0.96, green: 0.94, blue: 0.89), Color(red: 0.74, green: 0.56, blue: 0.40), Color(red: 0.86, green: 0.76, blue: 0.64), .candyStripes)
        case .charcoal:
            return (Color(red: 0.95, green: 0.92, blue: 0.86), Color(red: 0.28, green: 0.26, blue: 0.24), Color(red: 0.88, green: 0.72, blue: 0.34), .polkaDots)
        case .midnight:
            return (Color(red: 0.90, green: 0.93, blue: 0.98), Color(red: 0.32, green: 0.44, blue: 0.70), Color(red: 0.92, green: 0.78, blue: 0.40), .gingham)
        case .espresso:
            return (Color(red: 0.95, green: 0.90, blue: 0.83), Color(red: 0.58, green: 0.38, blue: 0.26), Color(red: 0.88, green: 0.72, blue: 0.48), .candyStripes)
        case .forest:
            return (Color(red: 0.92, green: 0.95, blue: 0.91), Color(red: 0.28, green: 0.52, blue: 0.40), Color(red: 0.92, green: 0.76, blue: 0.32), .daisies)
        case .burgundy:
            return (Color(red: 0.97, green: 0.91, blue: 0.92), Color(red: 0.68, green: 0.24, blue: 0.34), Color(red: 0.92, green: 0.74, blue: 0.36), .heartsAndStars)
        case .plum:
            return (Color(red: 0.93, green: 0.90, blue: 0.97), Color(red: 0.50, green: 0.36, blue: 0.70), Color(red: 0.92, green: 0.76, blue: 0.40), .polkaDots)
        }
    }

    var body: some View {
        let targetLift: CGFloat = isDraggingNote ? 1.12 : (isPinnedOnTop ? (isPressed ? -0.10 : 0.0) : (isPressed ? 0.62 : 1.0))
        let s = spec

        AnimatedPatternedTapeHardwareView(
            liftProgress: targetLift,
            hoverProgress: (isHovered && !isDraggingNote) ? 1.0 : 0.0,
            pressProgress: isPressed ? 1.0 : 0.0,
            baseColor: s.base,
            accentColor: s.accent,
            secondaryColor: s.secondary,
            motif: s.motif,
            dark: colorScheme == .dark
        )
        .animation(.spring(response: 0.36, dampingFraction: 0.70), value: targetLift)
        .animation(.spring(response: 0.24, dampingFraction: 0.76), value: isHovered)
        .animation(.spring(response: 0.16, dampingFraction: 0.74), value: isPressed)
    }
}

private struct AnimatedPatternedTapeHardwareView: View, Animatable {
    var liftProgress: CGFloat
    var hoverProgress: CGFloat
    var pressProgress: CGFloat
    let baseColor: Color
    let accentColor: Color
    let secondaryColor: Color
    let motif: CuteWashiMotif
    let dark: Bool

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(liftProgress, AnimatablePair(hoverProgress, pressProgress)) }
        set {
            liftProgress = newValue.first
            hoverProgress = newValue.second.first
            pressProgress = newValue.second.second
        }
    }

    var body: some View {
        let posLift = max(0, liftProgress)
        let tapeShape = TornWashiTapeShape()

        ZStack {
            // Soft contact shadow expanding smoothly on peel
            tapeShape
                .fill(Color.black.opacity(dark ? (0.30 + Double(posLift) * 0.18) : (0.11 + Double(posLift) * 0.10)))
                .frame(width: 96, height: 28)
                .offset(x: 0.9 + posLift * 2.0, y: 1.8 + posLift * 3.5)
                .blur(radius: 1.5 + posLift * 2.6)

            // Patterned Japanese mt-washi strip
            ZStack {
                tapeShape
                    .fill(baseColor.opacity(dark ? 0.88 : 0.95))

                CuteWashiMotifCanvas(
                    motif: motif,
                    accent: accentColor,
                    secondary: secondaryColor
                )
                .clipShape(tapeShape)

                // Soft rolling daylight sheen on peel
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.22),
                        .init(color: Color.white.opacity(Double(0.18 * posLift)), location: 0.68),
                        .init(color: .clear, location: 1.0)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .clipShape(tapeShape)

                // Subtle washi fiber texture
                if let grain = PaperGrainCache.tile(for: .laidCotton) {
                    Image(decorative: grain, scale: 2.0)
                        .resizable(resizingMode: .tile)
                        .blendMode(.multiply)
                        .opacity(0.15)
                        .clipShape(tapeShape)
                }

                // Soft matte highlight rim
                tapeShape
                    .stroke(
                        LinearGradient(
                            colors: [Color.white.opacity(0.45), Color.black.opacity(0.12)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.65
                    )
            }
            .frame(width: 96, height: 28)
            .scaleEffect((1.0 - 0.025 * pressProgress) * (1.0 + 0.03 * hoverProgress) * (1.0 + 0.018 * posLift))
            .rotation3DEffect(
                .degrees(Double(19.5 * posLift) + Double(2.8 * hoverProgress)),
                axis: (x: 0.18, y: -1.0, z: 0),
                anchor: .leading,
                perspective: 0.44
            )
            .brightness(Double(0.025 * hoverProgress))
        }
        .rotationEffect(.degrees(-1.8 - Double(posLift) * 1.0))
        .offset(y: PaperCanvasMetrics.topInset - 14.0 - liftProgress * 2.6 + pressProgress * 0.8)
    }
}

private struct CuteWashiMotifCanvas: View {
    let motif: CuteWashiMotif
    let accent: Color
    let secondary: Color

    var body: some View {
        Canvas { context, size in
            switch motif {
            case .gingham:
                let step: CGFloat = 7.0
                var x: CGFloat = 0
                var col = 0
                while x < size.width {
                    if col % 2 == 0 {
                        context.fill(Path(CGRect(x: x, y: 0, width: step, height: size.height)), with: .color(accent.opacity(0.24)))
                    }
                    x += step
                    col += 1
                }
                var y: CGFloat = 0
                var row = 0
                while y < size.height {
                    if row % 2 == 0 {
                        context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: step)), with: .color(accent.opacity(0.24)))
                    }
                    y += step
                    row += 1
                }

            case .daisies:
                let centers: [(CGFloat, CGFloat, CGFloat)] = [
                    (14, 9, 3.2), (34, 18, 3.4), (54, 9, 3.1), (75, 18, 3.3), (87, 8, 2.7), (22, 22, 2.5), (65, 22, 2.6)
                ]
                for (cx, cy, r) in centers {
                    for i in 0..<5 {
                        let angle = (CGFloat(i) / 5.0) * .pi * 2 - .pi / 2
                        let px = cx + cos(angle) * r * 0.92
                        let py = cy + sin(angle) * r * 0.92
                        context.fill(
                            Path(ellipseIn: CGRect(x: px - r * 0.56, y: py - r * 0.56, width: r * 1.12, height: r * 1.12)),
                            with: .color(accent.opacity(0.95))
                        )
                    }
                    context.fill(
                        Path(ellipseIn: CGRect(x: cx - r * 0.45, y: cy - r * 0.45, width: r * 0.9, height: r * 0.9)),
                        with: .color(secondary)
                    )
                }

            case .heartsAndStars:
                let hearts: [(CGFloat, CGFloat, CGFloat)] = [(16, 13, 3.2), (46, 10, 3.0), (76, 15, 3.2)]
                for (cx, cy, s) in hearts {
                    var h = Path()
                    h.move(to: CGPoint(x: cx, y: cy + s * 0.95))
                    h.addCurve(to: CGPoint(x: cx - s, y: cy - s * 0.2), control1: CGPoint(x: cx - s * 1.1, y: cy + s * 0.35), control2: CGPoint(x: cx - s * 1.05, y: cy - s * 0.65))
                    h.addCurve(to: CGPoint(x: cx, y: cy - s * 0.2), control1: CGPoint(x: cx - s * 0.55, y: cy - s * 0.85), control2: CGPoint(x: cx - s * 0.08, y: cy - s * 0.55))
                    h.addCurve(to: CGPoint(x: cx + s, y: cy - s * 0.2), control1: CGPoint(x: cx + s * 0.08, y: cy - s * 0.55), control2: CGPoint(x: cx + s * 0.55, y: cy - s * 0.85))
                    h.addCurve(to: CGPoint(x: cx, y: cy + s * 0.95), control1: CGPoint(x: cx + s * 1.05, y: cy - s * 0.65), control2: CGPoint(x: cx + s * 1.1, y: cy + s * 0.35))
                    h.closeSubpath()
                    context.fill(h, with: .color(accent.opacity(0.84)))
                }
                let stars: [(CGFloat, CGFloat, CGFloat)] = [(31, 18, 2.8), (61, 18, 2.7), (86, 9, 2.4), (27, 7, 2.0)]
                for (cx, cy, r) in stars {
                    var st = Path()
                    for i in 0..<8 {
                        let a = (CGFloat(i) / 8.0) * .pi * 2 - .pi / 2
                        let rad = (i % 2 == 0) ? r : r * 0.38
                        let pt = CGPoint(x: cx + cos(a) * rad, y: cy + sin(a) * rad)
                        if i == 0 { st.move(to: pt) } else { st.addLine(to: pt) }
                    }
                    st.closeSubpath()
                    context.fill(st, with: .color(secondary.opacity(0.86)))
                }

            case .candyStripes:
                let pitch: CGFloat = 11.0
                var x: CGFloat = -size.height
                while x < size.width + size.height {
                    var stripe = Path()
                    stripe.move(to: CGPoint(x: x, y: size.height))
                    stripe.addLine(to: CGPoint(x: x + 4.4, y: size.height))
                    stripe.addLine(to: CGPoint(x: x + 4.4 + size.height * 0.72, y: 0))
                    stripe.addLine(to: CGPoint(x: x + size.height * 0.72, y: 0))
                    stripe.closeSubpath()
                    context.fill(stripe, with: .color(accent.opacity(0.68)))
                    x += pitch
                }

            case .polkaDots:
                let dots: [(CGFloat, CGFloat, CGFloat, Bool)] = [
                    (12, 8, 2.4, true), (25, 18, 2.8, false), (39, 9, 2.2, true),
                    (53, 19, 2.6, true), (67, 8, 2.8, false), (81, 17, 2.3, true),
                    (19, 23, 1.8, false), (46, 22, 1.9, false), (74, 23, 1.8, true), (88, 9, 2.0, false)
                ]
                for (cx, cy, r, useAccent) in dots {
                    context.fill(
                        Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)),
                        with: .color((useAccent ? accent : secondary).opacity(0.76))
                    )
                }
            }
        }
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

// MARK: - 3. Sculptural Plump Capsule-Wire Paperclip (Modern Satin Enamel-Metallic + Animatable Slide)

private struct PaperclipVisual: View {
    let tint: NoteTint
    let isPinnedOnTop: Bool
    let isHovered: Bool
    let isPressed: Bool
    let isDraggingNote: Bool

    @Environment(\.colorScheme) private var colorScheme

    private var wireColors: (specular: Color, highlight: Color, mid: Color, shadow: Color) {
        switch tint.pinPalette.metalFinish {
        case .satinBrass:
            return (
                Color(red: 1.0, green: 0.96, blue: 0.84),
                Color(red: 0.96, green: 0.86, blue: 0.58),
                Color(red: 0.80, green: 0.65, blue: 0.35),
                Color(red: 0.48, green: 0.36, blue: 0.16)
            )
        case .brushedTitanium:
            return (
                Color(red: 1.0, green: 1.0, blue: 1.0),
                Color(red: 0.93, green: 0.95, blue: 0.99),
                Color(red: 0.72, green: 0.76, blue: 0.82),
                Color(red: 0.40, green: 0.44, blue: 0.50)
            )
        case .roseBronze:
            return (
                Color(red: 1.0, green: 0.93, blue: 0.90),
                Color(red: 0.96, green: 0.81, blue: 0.76),
                Color(red: 0.80, green: 0.57, blue: 0.51),
                Color(red: 0.50, green: 0.32, blue: 0.28)
            )
        }
    }

    var body: some View {
        let targetPull: CGFloat = isDraggingNote ? 1.06 : (isPinnedOnTop ? (isPressed ? -0.10 : 0.0) : (isPressed ? 0.62 : 1.0))
        let colors = wireColors

        AnimatedPaperclipHardwareView(
            pullProgress: targetPull,
            hoverProgress: (isHovered && !isDraggingNote) ? 1.0 : 0.0,
            pressProgress: isPressed ? 1.0 : 0.0,
            specular: colors.specular,
            highlight: colors.highlight,
            mid: colors.mid,
            shadow: colors.shadow,
            dark: colorScheme == .dark
        )
        .animation(.spring(response: 0.42, dampingFraction: 0.72), value: targetPull)
        .animation(.spring(response: 0.24, dampingFraction: 0.74), value: isHovered)
        .animation(.spring(response: 0.16, dampingFraction: 0.72), value: isPressed)
    }
}

private struct AnimatedPaperclipHardwareView: View, Animatable {
    var pullProgress: CGFloat
    var hoverProgress: CGFloat
    var pressProgress: CGFloat
    let specular: Color
    let highlight: Color
    let mid: Color
    let shadow: Color
    let dark: Bool

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(pullProgress, AnimatablePair(hoverProgress, pressProgress)) }
        set {
            pullProgress = newValue.first
            hoverProgress = newValue.second.first
            pressProgress = newValue.second.second
        }
    }

    var body: some View {
        let pull = max(0, pullProgress)
        let clampedPull = min(1.12, pull)
        // ~1.15x larger plump capsule wire: deeply seated at topInset - 17.5pt (30.5pt in 48pt topInset),
        // sliding 17.5pt upward along its 7° axis on extraction (top arch stays ~13pt below y = 0, zero clipping!).
        let baseY: CGFloat = PaperCanvasMetrics.topInset - 17.5
        let axialDistance: CGFloat = 17.5 * pullProgress
        let axialOffsetX: CGFloat = axialDistance * 0.122 // sin(7°)
        let axialOffsetY: CGFloat = -axialDistance * 0.992 // -cos(7°)
        let wireTwist: Double = 7.0 + Double(clampedPull) * 5.0 - Double(hoverProgress) * 1.6
        let releasePitch3D: Double = Double(-20.0 * clampedPull) - Double(3.5 * hoverProgress)
        let clipScale: CGFloat = (1.0 - 0.032 * pressProgress) * (1.0 + 0.038 * hoverProgress) * (1.0 + 0.028 * clampedPull)

        ZStack(alignment: .top) {
            // 1. Paper-plane shadows (strictly masked to paper region y >= PaperCanvasMetrics.topInset)
            ZStack(alignment: .top) {
                // Whisper-subtle paper-edge pinch shadow right where the wire crosses the top cut edge
                Capsule()
                    .fill(Color.black.opacity((dark ? 0.44 : 0.20) * Double(max(0, 1.0 - clampedPull * 1.25))))
                    .frame(width: 23, height: 3.8)
                    .offset(x: 0.4, y: PaperCanvasMetrics.topInset - 0.5)
                    .blur(radius: 1.1)

                // Tight hairline contact occlusion directly under the seated front wire (fades out on extraction)
                PaperclipFrontWirePath()
                    .stroke(
                        Color.black.opacity((dark ? 0.44 : 0.24) * Double(max(0, 1.0 - clampedPull * 1.25))),
                        style: StrokeStyle(lineWidth: 4.4, lineCap: .round, lineJoin: .round)
                    )
                    .frame(width: 30, height: 55)
                    .rotationEffect(.degrees(wireTwist), anchor: .top)
                    .offset(x: axialOffsetX + 0.7, y: baseY + axialOffsetY + 0.9 + pressProgress * 0.8)
                    .blur(radius: 0.8 + clampedPull * 0.8)

                // Elevated floating drop shadow separating progressively as the clip extracts and pitches outward
                PaperclipFrontWirePath()
                    .stroke(
                        Color.black.opacity(dark ? (0.36 - Double(clampedPull) * 0.08) : (0.18 - Double(clampedPull) * 0.05)),
                        style: StrokeStyle(lineWidth: 3.8, lineCap: .round, lineJoin: .round)
                    )
                    .frame(width: 30, height: 55)
                    .rotationEffect(.degrees(wireTwist), anchor: .top)
                    .offset(
                        x: axialOffsetX + 0.8 + clampedPull * 3.6,
                        y: baseY + axialOffsetY + 1.0 + clampedPull * 4.8 + pressProgress * 0.8
                    )
                    .blur(radius: 0.9 + clampedPull * 2.8)
            }
            .mask(
                VStack(spacing: 0) {
                    Color.clear.frame(height: PaperCanvasMetrics.topInset)
                    Color.black
                }
            )

            // 2. Back wire loop strictly masked above the paper top edge (y <= PaperCanvasMetrics.topInset)
            //    so it disappears behind the paper as it inserts and emerges smoothly as it extracts!
            ZStack(alignment: .top) {
                PaperclipBackLoopPath()
                    .stroke(
                        LinearGradient(
                            colors: [mid, shadow],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        style: StrokeStyle(lineWidth: 3.6, lineCap: .round, lineJoin: .round)
                    )
                    .frame(width: 30, height: 55)
                    .scaleEffect(clipScale, anchor: .top)
                    .rotationEffect(.degrees(wireTwist), anchor: .top)
                    .rotation3DEffect(
                        .degrees(releasePitch3D),
                        axis: (x: 1, y: 0.15, z: 0),
                        anchor: .top,
                        perspective: 0.42
                    )
                    .offset(x: axialOffsetX, y: baseY + axialOffsetY + pressProgress * 0.8)
            }
            .mask(
                VStack(spacing: 0) {
                    Color.black.frame(height: PaperCanvasMetrics.topInset + 0.8)
                    Color.clear
                }
            )

            // 3. Sculptural plump capsule-wire front loop with dynamic studio specular sweep during motion
            ZStack {
                // Subtle outer rim depth shadow
                PaperclipFrontWirePath()
                    .stroke(
                        shadow.opacity(0.66),
                        style: StrokeStyle(lineWidth: 4.3, lineCap: .round, lineJoin: .round)
                    )
                    .offset(x: 0.4, y: 0.5)

                // Lush satin anodized metallic capsule body with shifting light stops as wire pitches
                PaperclipFrontWirePath()
                    .stroke(
                        LinearGradient(
                            stops: [
                                .init(color: highlight, location: 0.0),
                                .init(color: mid, location: 0.36 + Double(clampedPull) * 0.10),
                                .init(color: shadow, location: 0.74 + Double(clampedPull) * 0.06),
                                .init(color: highlight, location: 1.0)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        style: StrokeStyle(lineWidth: 3.8, lineCap: .round, lineJoin: .round)
                    )

                // Primary bright studio catchlight gliding slightly along the curved wire as it extracts
                PaperclipFrontWirePath()
                    .stroke(
                        specular.opacity(0.82 + Double(clampedPull) * 0.10),
                        style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round)
                    )
                    .offset(x: -0.6 + clampedPull * 0.28, y: -0.6 + clampedPull * 0.22)

                // Secondary subtle warm bounce highlight on lower inner rim
                PaperclipFrontWirePath()
                    .stroke(
                        highlight.opacity(0.42),
                        style: StrokeStyle(lineWidth: 0.65, lineCap: .round, lineJoin: .round)
                    )
                    .offset(x: 0.5, y: 0.5)
            }
            .frame(width: 30, height: 55)
            .scaleEffect(clipScale, anchor: .top)
            .rotationEffect(.degrees(wireTwist), anchor: .top)
            .rotation3DEffect(
                .degrees(releasePitch3D),
                axis: (x: 1, y: 0.15, z: 0),
                anchor: .top,
                perspective: 0.42
            )
            .offset(x: axialOffsetX, y: baseY + axialOffsetY + pressProgress * 0.8)
            .brightness(Double(0.035 * hoverProgress + 0.025 * clampedPull))
        }
    }
}

private struct PaperclipFrontWirePath: Shape {
    func path(in rect: CGRect) -> Path {
        // Plump, friendly, modern capsule-wire proportions
        var p = Path()
        let w = rect.width
        let h = rect.height
        p.move(to: CGPoint(x: w * 0.67, y: h * 0.58))
        p.addLine(to: CGPoint(x: w * 0.67, y: h * 0.25))
        p.addArc(
            center: CGPoint(x: w * 0.50, y: h * 0.25),
            radius: w * 0.17,
            startAngle: .degrees(0),
            endAngle: .degrees(180),
            clockwise: true
        )
        p.addLine(to: CGPoint(x: w * 0.33, y: h * 0.76))
        p.addArc(
            center: CGPoint(x: w * 0.56, y: h * 0.76),
            radius: w * 0.23,
            startAngle: .degrees(180),
            endAngle: .degrees(0),
            clockwise: true
        )
        p.addLine(to: CGPoint(x: w * 0.79, y: h * 0.19))
        p.addArc(
            center: CGPoint(x: w * 0.50, y: h * 0.19),
            radius: w * 0.29,
            startAngle: .degrees(0),
            endAngle: .degrees(180),
            clockwise: true
        )
        p.addLine(to: CGPoint(x: w * 0.21, y: h * 0.42))
        return p
    }
}

private struct PaperclipBackLoopPath: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let w = rect.width
        let h = rect.height
        p.move(to: CGPoint(x: w * 0.21, y: h * 0.72))
        p.addLine(to: CGPoint(x: w * 0.21, y: h * 0.19))
        p.addArc(
            center: CGPoint(x: w * 0.50, y: h * 0.19),
            radius: w * 0.29,
            startAngle: .degrees(180),
            endAngle: .degrees(0),
            clockwise: false
        )
        p.addLine(to: CGPoint(x: w * 0.79, y: h * 0.72))
        return p
    }
}

// MARK: - 4. Charming Modern Foldback Binder Clip (Soft Rounded Bevel + Embossed Detail + Animatable Swing)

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
                Color(red: 0.94, green: 0.84, blue: 0.58),
                Color(red: 0.78, green: 0.64, blue: 0.36),
                Color(red: 0.48, green: 0.36, blue: 0.17),
                Color(red: 0.98, green: 0.91, blue: 0.68),
                Color(red: 0.76, green: 0.63, blue: 0.36)
            )
        case .brushedTitanium:
            return (
                Color(red: 0.34, green: 0.36, blue: 0.40),
                Color(red: 0.20, green: 0.21, blue: 0.24),
                Color(red: 0.10, green: 0.11, blue: 0.13),
                Color(red: 0.97, green: 0.98, blue: 1.0),
                Color(red: 0.70, green: 0.74, blue: 0.80)
            )
        case .roseBronze:
            return (
                Color(red: 0.94, green: 0.77, blue: 0.72),
                Color(red: 0.78, green: 0.56, blue: 0.50),
                Color(red: 0.48, green: 0.31, blue: 0.27),
                Color(red: 0.98, green: 0.86, blue: 0.82),
                Color(red: 0.78, green: 0.57, blue: 0.51)
            )
        }
    }

    var body: some View {
        let targetOpen: CGFloat = isDraggingNote ? 1.08 : (isPinnedOnTop ? (isPressed ? -0.10 : 0.0) : (isPressed ? 0.62 : 1.0))
        let pal = clipPalette

        AnimatedBinderClipHardwareView(
            openProgress: targetOpen,
            hoverProgress: (isHovered && !isDraggingNote) ? 1.0 : 0.0,
            pressProgress: isPressed ? 1.0 : 0.0,
            jawLight: pal.jawLight,
            jawMid: pal.jawMid,
            jawDark: pal.jawDark,
            wireLight: pal.wireLight,
            wireMid: pal.wireMid,
            dark: colorScheme == .dark
        )
        .animation(.spring(response: 0.36, dampingFraction: 0.66), value: targetOpen)
        .animation(.spring(response: 0.24, dampingFraction: 0.74), value: isHovered)
        .animation(.spring(response: 0.16, dampingFraction: 0.72), value: isPressed)
    }
}

private struct AnimatedBinderClipHardwareView: View, Animatable {
    var openProgress: CGFloat
    var hoverProgress: CGFloat
    var pressProgress: CGFloat
    let jawLight: Color
    let jawMid: Color
    let jawDark: Color
    let wireLight: Color
    let wireMid: Color
    let dark: Bool

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(openProgress, AnimatablePair(hoverProgress, pressProgress)) }
        set {
            openProgress = newValue.first
            hoverProgress = newValue.second.first
            pressProgress = newValue.second.second
        }
    }

    var body: some View {
        let open = max(0, openProgress)
        let clampedOpen = min(1.12, open)
        let jawTopY: CGFloat = PaperCanvasMetrics.topInset - 7.5 - open * 2.2
        let handleHeight: CGFloat = 27.0
        // Both sculpted wire handles remain UPWARD above the jaw in both closed and open states:
        // closed = relaxed splayed V (+18° front / -16° back); opening = smoothly pinches inward (+2° / -2°)
        // to mechanically lever the front jaw plate open (0° -> -34°).
        let handleBaseY: CGFloat = jawTopY - handleHeight + 2.5

        ZStack(alignment: .top) {
            // 1. Paper-plane shadows: tight barrel contact occlusion when closed -> expanded soft mouth shadow when open
            ZStack(alignment: .top) {
                // Tight contact occlusion directly under the clamped barrel (fades out as jaw pries open)
                Capsule()
                    .fill(Color.black.opacity((dark ? 0.54 : 0.28) * Double(max(0, 1.0 - clampedOpen * 1.15))))
                    .frame(width: 42, height: 5.5)
                    .offset(x: 0.5, y: jawTopY + 20.5)
                    .blur(radius: 1.2 + clampedOpen * 1.5)

                // Expanded soft cast shadow beneath the opened jaw mouth
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.black.opacity(dark ? (0.34 + Double(clampedOpen) * 0.16) : (0.14 + Double(clampedOpen) * 0.11)))
                    .frame(width: 42 + clampedOpen * 4.5, height: 15 + clampedOpen * 7.0)
                    .offset(
                        x: 1.2 + clampedOpen * 2.4,
                        y: jawTopY + 10.5 + clampedOpen * 6.2
                    )
                    .blur(radius: 2.0 + clampedOpen * 3.2)
            }
            .mask(
                VStack(spacing: 0) {
                    Color.clear.frame(height: PaperCanvasMetrics.topInset)
                    Color.black
                }
            )

            // 2. Back upright wire handle (relaxed backward -16° when closed -> pinches forward to -2° when open)
            ZStack {
                BinderClipWireHandleShape()
                    .stroke(
                        Color.black.opacity(dark ? 0.34 : 0.14),
                        style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round)
                    )
                    .offset(x: 0.9, y: 1.2)
                    .blur(radius: 1.1)

                BinderClipWireHandleShape()
                    .stroke(
                        LinearGradient(
                            colors: [wireMid, wireLight.opacity(0.86), wireMid],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round)
                    )
            }
            .frame(width: 26, height: handleHeight)
            .scaleEffect(x: 1.05 - 0.07 * clampedOpen, y: 0.94 + 0.08 * clampedOpen, anchor: .bottom)
            .rotation3DEffect(
                .degrees(Double(-16.0 * (1.0 - min(1.0, clampedOpen))) - Double(2.0 * clampedOpen)),
                axis: (x: 1, y: 0, z: 0),
                anchor: .bottom,
                perspective: 0.40
            )
            .offset(y: handleBaseY - 2.2 - clampedOpen * 2.2)

            // 3. Back jaw lip gripping behind the top paper edge + dark recessed mouth gap when pried open
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [jawDark, jawMid.opacity(0.86)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 41, height: 9.5)
                .offset(y: jawTopY - 0.5)

            // Crisp dark recessed interior mouth gap revealed beneath the pivoting front jaw lip
            if clampedOpen > 0.02 {
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.black.opacity(dark ? 0.72 : 0.48),
                                Color.black.opacity(dark ? 0.30 : 0.18)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 39, height: 2.5 + clampedOpen * 7.5)
                    .offset(y: jawTopY + 14.0)
                    .opacity(Double(min(1.0, clampedOpen * 1.25)))
            }

            // 4. Larger jewel-like pivoting front jaw plate (44×23pt, hinged at top: clamps flat at 0°, opens to -34°)
            ZStack {
                BinderClipJawShape()
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: jawDark, location: 0.0),
                                .init(color: jawLight, location: 0.24 + Double(clampedOpen) * 0.11),
                                .init(color: jawMid, location: 0.60 + Double(clampedOpen) * 0.08),
                                .init(color: jawDark, location: 0.90),
                                .init(color: jawLight.opacity(0.92), location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                // Dynamic overhead studio sheen sweeping smoothly down the metal face as the jaw pivots open
                Capsule()
                    .fill(Color.white.opacity(0.36 + Double(clampedOpen) * 0.16))
                    .frame(width: 34, height: 2.1)
                    .offset(y: -5.8 + clampedOpen * 4.0)

                // Refined jewel-like embossed pill + twin-dot stationery detail on the jaw face
                HStack(spacing: 4.5) {
                    Circle()
                        .fill(Color.black.opacity(0.18))
                        .overlay(Circle().stroke(Color.white.opacity(0.28), lineWidth: 0.45).offset(y: 0.45))
                        .frame(width: 2.6, height: 2.6)
                    Capsule()
                        .fill(Color.black.opacity(0.16))
                        .overlay(Capsule().stroke(Color.white.opacity(0.28), lineWidth: 0.45).offset(y: 0.45))
                        .frame(width: 11.5, height: 2.6)
                    Circle()
                        .fill(Color.black.opacity(0.18))
                        .overlay(Circle().stroke(Color.white.opacity(0.28), lineWidth: 0.45).offset(y: 0.45))
                        .frame(width: 2.6, height: 2.6)
                }
                .offset(y: 0.6)

                // Rounded bottom wire-pivot barrel
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [jawLight, jawMid, jawDark],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 42.5, height: 4.2)
                    .offset(y: 8.8)

                // Crisp specular rim highlight
                BinderClipJawShape()
                    .stroke(
                        LinearGradient(
                            colors: [Color.white.opacity(0.38), Color.white.opacity(0.12)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.7
                    )
            }
            .frame(width: 44, height: 23)
            .rotation3DEffect(
                .degrees(Double(-34.0 * clampedOpen) - Double(4.0 * hoverProgress)),
                axis: (x: 1, y: 0, z: 0),
                anchor: .top,
                perspective: 0.38
            )
            .offset(y: jawTopY)
            .brightness(Double(0.035 * hoverProgress + 0.035 * clampedOpen))

            // 5. Front upright sculpted wire handle: stays UPWARD above the jaw —
            //    relaxed forward +18° when closed, smoothly pinches inward to +2° with back handle when opening!
            ZStack {
                BinderClipWireHandleShape()
                    .stroke(
                        Color.black.opacity(dark ? 0.36 : 0.16),
                        style: StrokeStyle(lineWidth: 2.7, lineCap: .round, lineJoin: .round)
                    )
                    .offset(x: 0.9 + clampedOpen * 0.5, y: 1.3 + clampedOpen * 0.5)
                    .blur(radius: 1.1 + clampedOpen * 0.6)

                BinderClipWireHandleShape()
                    .stroke(
                        LinearGradient(
                            colors: [wireLight, wireMid, wireLight],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        style: StrokeStyle(lineWidth: 2.55, lineCap: .round, lineJoin: .round)
                    )

                BinderClipWireHandleShape()
                    .stroke(
                        Color.white.opacity(0.74),
                        style: StrokeStyle(lineWidth: 0.85, lineCap: .round, lineJoin: .round)
                    )
                    .offset(x: -0.4, y: -0.4)
            }
            .frame(width: 28, height: handleHeight)
            .scaleEffect(x: 1.0 - 0.04 * clampedOpen, y: 0.96 + 0.06 * clampedOpen, anchor: .bottom)
            .rotation3DEffect(
                .degrees(Double(18.0 * (1.0 - min(1.0, clampedOpen))) + Double(2.0 * clampedOpen) - Double(3.5 * hoverProgress)),
                axis: (x: 1, y: 0, z: 0),
                anchor: .bottom,
                perspective: 0.40
            )
            .offset(y: handleBaseY + 1.8 - clampedOpen * 2.5)
        }
        .scaleEffect((1.0 - 0.035 * pressProgress) * (1.0 + 0.04 * hoverProgress) * (1.0 + 0.022 * clampedOpen), anchor: UnitPoint(x: 0.5, y: 0.38))
        .offset(y: pressProgress * 1.0)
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

// MARK: - 5. Archival Flat-Stamped Bulldog Clip (Matte Enamel/Brass + Finger Hole + Animatable Clamp)

private struct BulldogClipVisual: View {
    let tint: NoteTint
    let isPinnedOnTop: Bool
    let isHovered: Bool
    let isPressed: Bool
    let isDraggingNote: Bool

    @Environment(\.colorScheme) private var colorScheme

    private var palette: (light: Color, mid: Color, dark: Color, accent: Color) {
        switch tint.pinPalette.metalFinish {
        case .satinBrass:
            return (
                Color(red: 0.95, green: 0.85, blue: 0.59),
                Color(red: 0.79, green: 0.65, blue: 0.37),
                Color(red: 0.48, green: 0.37, blue: 0.18),
                Color(red: 1.0, green: 0.96, blue: 0.84)
            )
        case .brushedTitanium:
            return (
                Color(red: 0.88, green: 0.90, blue: 0.94),
                Color(red: 0.68, green: 0.72, blue: 0.78),
                Color(red: 0.38, green: 0.42, blue: 0.48),
                Color.white
            )
        case .roseBronze:
            return (
                Color(red: 0.95, green: 0.79, blue: 0.74),
                Color(red: 0.80, green: 0.58, blue: 0.52),
                Color(red: 0.48, green: 0.31, blue: 0.27),
                Color(red: 1.0, green: 0.93, blue: 0.90)
            )
        }
    }

    var body: some View {
        let targetOpen: CGFloat = isDraggingNote ? 1.08 : (isPinnedOnTop ? (isPressed ? -0.10 : 0.0) : (isPressed ? 0.62 : 1.0))
        let pal = palette

        AnimatedBulldogClipHardwareView(
            openProgress: targetOpen,
            hoverProgress: (isHovered && !isDraggingNote) ? 1.0 : 0.0,
            pressProgress: isPressed ? 1.0 : 0.0,
            light: pal.light,
            mid: pal.mid,
            darkTone: pal.dark,
            accent: pal.accent,
            isDark: colorScheme == .dark
        )
        .animation(.spring(response: 0.36, dampingFraction: 0.66), value: targetOpen)
        .animation(.spring(response: 0.24, dampingFraction: 0.74), value: isHovered)
        .animation(.spring(response: 0.16, dampingFraction: 0.72), value: isPressed)
    }
}

private struct AnimatedBulldogClipHardwareView: View, Animatable {
    var openProgress: CGFloat
    var hoverProgress: CGFloat
    var pressProgress: CGFloat
    let light: Color
    let mid: Color
    let darkTone: Color
    let accent: Color
    let isDark: Bool

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(openProgress, AnimatablePair(hoverProgress, pressProgress)) }
        set {
            openProgress = newValue.first
            hoverProgress = newValue.second.first
            pressProgress = newValue.second.second
        }
    }

    var body: some View {
        let open = max(0, openProgress)
        let clampedOpen = min(1.12, open)
        let jawTopY: CGFloat = PaperCanvasMetrics.topInset - 6.0 - open * 2.0
        let paddleShape = BulldogPaddleShape()

        ZStack(alignment: .top) {
            // 1. Paper-plane shadows: tight flat clamp occlusion -> expanded opened mouth shadow
            ZStack(alignment: .top) {
                Capsule()
                    .fill(Color.black.opacity((isDark ? 0.52 : 0.26) * Double(max(0, 1.0 - clampedOpen * 1.15))))
                    .frame(width: 48, height: 5.0)
                    .offset(x: 0.5, y: jawTopY + 15.5)
                    .blur(radius: 1.1 + clampedOpen * 1.5)

                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.black.opacity(isDark ? (0.34 + Double(clampedOpen) * 0.16) : (0.14 + Double(clampedOpen) * 0.10)))
                    .frame(width: 48 + clampedOpen * 4.0, height: 13 + clampedOpen * 6.5)
                    .offset(x: 1.0 + clampedOpen * 2.2, y: jawTopY + 8.5 + clampedOpen * 5.8)
                    .blur(radius: 1.8 + clampedOpen * 3.0)
            }
            .mask(
                VStack(spacing: 0) {
                    Color.clear.frame(height: PaperCanvasMetrics.topInset)
                    Color.black
                }
            )

            // 2. Back flat stamped paddle (slightly behind)
            paddleShape
                .fill(
                    LinearGradient(colors: [mid, darkTone], startPoint: .top, endPoint: .bottom),
                    style: FillStyle(eoFill: true)
                )
                .frame(width: 30, height: 24)
                .rotation3DEffect(
                    .degrees(Double(10.0 * clampedOpen)),
                    axis: (x: 1, y: 0, z: 0),
                    anchor: .bottom,
                    perspective: 0.40
                )
                .offset(y: jawTopY - 22.0 - clampedOpen * 1.2)

            // 3. Front stamped finger-hole paddle (tilts back -26° when squeezed to pry wide jaw open)
            ZStack {
                paddleShape
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: light, location: 0.0),
                                .init(color: mid, location: 0.55),
                                .init(color: darkTone, location: 1.0)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        style: FillStyle(eoFill: true)
                    )

                paddleShape
                    .stroke(accent.opacity(0.42), lineWidth: 0.65)
            }
            .frame(width: 30, height: 24)
            .rotation3DEffect(
                .degrees(Double(-26.0 * clampedOpen) - Double(4.0 * hoverProgress)),
                axis: (x: 1, y: 0, z: 0),
                anchor: .bottom,
                perspective: 0.40
            )
            .offset(y: jawTopY - 20.5 - clampedOpen * 1.0)

            // 4. Recessed mouth gap revealed under the wide clamp jaw when opened
            if clampedOpen > 0.02 {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(Color.black.opacity(isDark ? 0.68 : 0.44))
                    .frame(width: 44, height: 2.2 + clampedOpen * 6.5)
                    .offset(y: jawTopY + 11.0)
                    .opacity(Double(min(1.0, clampedOpen * 1.25)))
            }

            // 5. Wide flat stamped bulldog clamp jaw (48×17pt) with embossed ridge & hinge barrel
            ZStack {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: darkTone, location: 0.0),
                                .init(color: light, location: 0.22 + Double(clampedOpen) * 0.12),
                                .init(color: mid, location: 0.62),
                                .init(color: darkTone, location: 0.90),
                                .init(color: light.opacity(0.88), location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                // Top rolled spring hinge barrel
                Capsule()
                    .fill(LinearGradient(colors: [accent.opacity(0.8), mid, darkTone], startPoint: .top, endPoint: .bottom))
                    .frame(width: 34, height: 4.5)
                    .offset(y: -7.5)

                // Embossed horizontal grip ridges across the flat jaw
                VStack(spacing: 2.4) {
                    Capsule().fill(Color.black.opacity(0.16)).frame(width: 36, height: 1.2)
                    Capsule().fill(Color.white.opacity(0.32)).frame(width: 36, height: 1.0)
                }
                .offset(y: 1.2)

                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .stroke(accent.opacity(0.36), lineWidth: 0.65)
            }
            .frame(width: 48, height: 17)
            .rotation3DEffect(
                .degrees(Double(-32.0 * clampedOpen) - Double(3.5 * hoverProgress)),
                axis: (x: 1, y: 0, z: 0),
                anchor: .top,
                perspective: 0.38
            )
            .offset(y: jawTopY)
            .brightness(Double(0.035 * hoverProgress + 0.03 * clampedOpen))
        }
        .scaleEffect((1.0 - 0.032 * pressProgress) * (1.0 + 0.04 * hoverProgress) * (1.0 + 0.02 * clampedOpen), anchor: UnitPoint(x: 0.5, y: 0.40))
        .offset(y: pressProgress * 1.0)
    }
}

private struct BulldogPaddleShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let w = rect.width
        let h = rect.height
        // Rounded arched paddle silhouette
        p.move(to: CGPoint(x: w * 0.14, y: h))
        p.addCurve(to: CGPoint(x: w * 0.16, y: h * 0.34), control1: CGPoint(x: w * 0.08, y: h * 0.72), control2: CGPoint(x: w * 0.10, y: h * 0.50))
        p.addArc(center: CGPoint(x: w * 0.50, y: h * 0.34), radius: w * 0.34, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        p.addCurve(to: CGPoint(x: w * 0.86, y: h), control1: CGPoint(x: w * 0.90, y: h * 0.50), control2: CGPoint(x: w * 0.92, y: h * 0.72))
        p.closeSubpath()

        // Circular punch finger-hole at top (even-odd cutout)
        let holeR = w * 0.17
        p.addEllipse(in: CGRect(x: w * 0.50 - holeR, y: h * 0.34 - holeR, width: holeR * 2, height: holeR * 2))
        return p
    }
}

// MARK: - 6. Jewel-Like Metallic Safety Pin (Coiled Eye + Clasped Hood + Animatable Unclasp)

private struct SafetyPinVisual: View {
    let tint: NoteTint
    let isPinnedOnTop: Bool
    let isHovered: Bool
    let isPressed: Bool
    let isDraggingNote: Bool

    @Environment(\.colorScheme) private var colorScheme

    private var metal: (specular: Color, light: Color, mid: Color, dark: Color) {
        switch tint.pinPalette.metalFinish {
        case .satinBrass:
            return (Color(red: 1.0, green: 0.97, blue: 0.86), Color(red: 0.96, green: 0.86, blue: 0.58), Color(red: 0.79, green: 0.64, blue: 0.35), Color(red: 0.46, green: 0.35, blue: 0.16))
        case .brushedTitanium:
            return (Color.white, Color(red: 0.94, green: 0.96, blue: 1.0), Color(red: 0.72, green: 0.76, blue: 0.82), Color(red: 0.38, green: 0.42, blue: 0.48))
        case .roseBronze:
            return (Color(red: 1.0, green: 0.93, blue: 0.90), Color(red: 0.96, green: 0.81, blue: 0.76), Color(red: 0.79, green: 0.57, blue: 0.51), Color(red: 0.48, green: 0.31, blue: 0.27))
        }
    }

    var body: some View {
        let targetOpen: CGFloat = isDraggingNote ? 1.08 : (isPinnedOnTop ? (isPressed ? -0.10 : 0.0) : (isPressed ? 0.62 : 1.0))
        let m = metal

        AnimatedSafetyPinHardwareView(
            openProgress: targetOpen,
            hoverProgress: (isHovered && !isDraggingNote) ? 1.0 : 0.0,
            pressProgress: isPressed ? 1.0 : 0.0,
            specular: m.specular,
            light: m.light,
            mid: m.mid,
            darkTone: m.dark,
            isDark: colorScheme == .dark
        )
        .animation(.spring(response: 0.38, dampingFraction: 0.68), value: targetOpen)
        .animation(.spring(response: 0.24, dampingFraction: 0.74), value: isHovered)
        .animation(.spring(response: 0.16, dampingFraction: 0.72), value: isPressed)
    }
}

private struct AnimatedSafetyPinHardwareView: View, Animatable {
    var openProgress: CGFloat
    var hoverProgress: CGFloat
    var pressProgress: CGFloat
    let specular: Color
    let light: Color
    let mid: Color
    let darkTone: Color
    let isDark: Bool

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(openProgress, AnimatablePair(hoverProgress, pressProgress)) }
        set {
            openProgress = newValue.first
            hoverProgress = newValue.second.first
            pressProgress = newValue.second.second
        }
    }

    var body: some View {
        let open = max(0, openProgress)
        let clampedOpen = min(1.12, open)
        let pinY: CGFloat = PaperCanvasMetrics.topInset - 6.0 - clampedOpen * 3.5

        ZStack(alignment: .top) {
            // 1. Progressive cast shadow on paper
            Capsule()
                .fill(Color.black.opacity(isDark ? (0.42 - Double(clampedOpen) * 0.08) : (0.18 - Double(clampedOpen) * 0.04)))
                .frame(width: 54, height: 7.5 + clampedOpen * 4.0)
                .rotationEffect(.degrees(-11))
                .offset(x: 1.5 + clampedOpen * 2.8, y: pinY + 8.5 + clampedOpen * 4.5)
                .blur(radius: 1.5 + clampedOpen * 2.4)
                .mask(
                    VStack(spacing: 0) {
                        Color.clear.frame(height: PaperCanvasMetrics.topInset)
                        Color.black
                    }
                )

            // 2. Sculpted Safety Pin Assembly at charming -11° diagonal
            ZStack {
                // Back wire spine resting along the lower side
                Capsule()
                    .fill(LinearGradient(colors: [light, mid, darkTone], startPoint: .top, endPoint: .bottom))
                    .frame(width: 44, height: 2.5)
                    .offset(x: 0, y: 4.5)

                // Gleaming tapered pin needle that smoothly unclasps & springs upward (-22°) when open!
                ZStack {
                    Capsule()
                        .fill(LinearGradient(colors: [specular, light, mid], startPoint: .top, endPoint: .bottom))
                        .frame(width: 41, height: 2.2)
                    Capsule()
                        .fill(specular.opacity(0.85))
                        .frame(width: 39, height: 0.7)
                        .offset(y: -0.45)
                }
                .rotationEffect(.degrees(Double(-22.0 * clampedOpen)), anchor: .leading)
                .rotation3DEffect(
                    .degrees(Double(-18.0 * clampedOpen)),
                    axis: (x: 1, y: 0.1, z: 0),
                    anchor: .leading,
                    perspective: 0.42
                )
                .offset(x: -1.0, y: -3.2)

                // Left coiled wire spring loop
                ZStack {
                    Circle()
                        .stroke(LinearGradient(colors: [light, mid, darkTone], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 2.6)
                        .frame(width: 11.5, height: 11.5)
                    Circle()
                        .stroke(specular.opacity(0.75), lineWidth: 0.85)
                        .frame(width: 11.5, height: 11.5)
                        .offset(x: -0.4, y: -0.4)
                }
                .offset(x: -22.5, y: 0.8)

                // Right sculpted clasp hood shield
                ZStack {
                    Capsule()
                        .fill(
                            LinearGradient(
                                stops: [
                                    .init(color: light, location: 0.0),
                                    .init(color: mid, location: 0.45),
                                    .init(color: darkTone, location: 1.0)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 15, height: 11.5)

                    // Dark clasp recess revealed slightly as needle unclasps
                    if clampedOpen > 0.05 {
                        Capsule()
                            .fill(Color.black.opacity(0.55))
                            .frame(width: 6, height: 3.2)
                            .offset(x: -3.0, y: -2.2)
                            .opacity(Double(min(1.0, clampedOpen * 1.4)))
                    }

                    Capsule()
                        .fill(specular.opacity(0.55))
                        .frame(width: 10, height: 1.5)
                        .offset(y: -3.2)

                    Capsule()
                        .stroke(specular.opacity(0.35), lineWidth: 0.6)
                        .frame(width: 15, height: 11.5)
                }
                .offset(x: 20.5, y: 0.5)
            }
            .frame(width: 62, height: 24)
            .rotationEffect(.degrees(-11.0 - Double(clampedOpen) * 3.0))
            .offset(y: pinY)
            .brightness(Double(0.035 * hoverProgress + 0.025 * clampedOpen))
        }
        .scaleEffect((1.0 - 0.032 * pressProgress) * (1.0 + 0.04 * hoverProgress) * (1.0 + 0.024 * clampedOpen), anchor: UnitPoint(x: 0.5, y: 0.44))
        .offset(y: pressProgress * 1.0)
    }
}

// MARK: - 7. Dual Diagonal Corner Tape (Top-Left & Top-Right Corners + Synchronized Animatable Peel)

private struct CornerTapeFastenerView: View {
    let tint: NoteTint
    let isPinnedOnTop: Bool
    let isDraggingNote: Bool
    let onToggleAlwaysOnTop: () -> Void

    @State private var isHovered = false
    @State private var isPressed = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let targetLift: CGFloat = isDraggingNote ? 1.12 : (isPinnedOnTop ? (isPressed ? -0.10 : 0.0) : (isPressed ? 0.62 : 1.0))

        AnimatedCornerTapeHardwareView(
            liftProgress: targetLift,
            hoverProgress: (isHovered && !isDraggingNote) ? 1.0 : 0.0,
            pressProgress: isPressed ? 1.0 : 0.0,
            tint: tint,
            dark: colorScheme == .dark
        )
        .animation(.spring(response: 0.36, dampingFraction: 0.70), value: targetLift)
        .animation(.spring(response: 0.24, dampingFraction: 0.76), value: isHovered)
        .animation(.spring(response: 0.16, dampingFraction: 0.74), value: isPressed)
        .onHover { hovering in
            withAnimation(.spring(response: 0.24, dampingFraction: 0.76)) {
                isHovered = hovering
            }
        }
        .onTapGesture {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            withAnimation(.spring(response: 0.36, dampingFraction: 0.70)) {
                onToggleAlwaysOnTop()
            }
        }
        .help(isPinnedOnTop ? "Unpin from top" : "Pin on top")
        .accessibilityLabel(isPinnedOnTop ? "Unpin from top" : "Pin on top")
    }
}

private struct AnimatedCornerTapeHardwareView: View, Animatable {
    var liftProgress: CGFloat
    var hoverProgress: CGFloat
    var pressProgress: CGFloat
    let tint: NoteTint
    let dark: Bool

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(liftProgress, AnimatablePair(hoverProgress, pressProgress)) }
        set {
            liftProgress = newValue.first
            hoverProgress = newValue.second.first
            pressProgress = newValue.second.second
        }
    }

    var body: some View {
        let posLift = max(0, liftProgress)
        let stripShape = SerratedTapeShape(teethCount: 5, toothDepth: 2.0)

        HStack(spacing: 0) {
            cornerStrip(shape: stripShape, posLift: posLift, isLeft: true)
            Spacer(minLength: 0)
            cornerStrip(shape: stripShape, posLift: posLift, isLeft: false)
        }
        .padding(.horizontal, max(4, PaperCanvasMetrics.sideInset - 18))
        .offset(y: PaperCanvasMetrics.topInset - 6.0 - liftProgress * 2.2 + pressProgress * 0.8)
    }

    private func cornerStrip(shape: SerratedTapeShape, posLift: CGFloat, isLeft: Bool) -> some View {
        let angle: Double = isLeft ? -38.0 : 38.0
        let peelAnchor: UnitPoint = isLeft ? .trailing : .leading
        let peelAxisY: CGFloat = isLeft ? 1.0 : -1.0

        return ZStack {
            shape
                .fill(Color.black.opacity(dark ? (0.24 + Double(posLift) * 0.14) : (0.09 + Double(posLift) * 0.08)))
                .frame(width: 54, height: 19)
                .offset(x: (isLeft ? 1.0 : -1.0) + posLift * 1.6, y: 1.5 + posLift * 3.0)
                .blur(radius: 1.3 + posLift * 2.2)

            ZStack {
                shape
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: Color.white.opacity(dark ? 0.30 : 0.62), location: 0.0),
                                .init(color: tint.swatchColor.opacity(dark ? 0.24 : 0.30), location: 0.48),
                                .init(color: Color.white.opacity(dark ? 0.26 : 0.56), location: 1.0)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.18 + Double(posLift) * 0.08),
                        .init(color: Color.white.opacity(dark ? 0.28 : 0.58), location: 0.38 + Double(posLift) * 0.10),
                        .init(color: .clear, location: 0.60 + Double(posLift) * 0.08)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .clipShape(shape)

                shape
                    .stroke(Color.white.opacity(dark ? 0.42 : 0.84), lineWidth: 0.7)
            }
            .frame(width: 54, height: 19)
            .scaleEffect((1.0 - 0.025 * pressProgress) * (1.0 + 0.03 * hoverProgress) * (1.0 + 0.018 * posLift))
            .rotation3DEffect(
                .degrees(Double(18.0 * posLift) + Double(2.5 * hoverProgress)),
                axis: (x: 0.2, y: peelAxisY, z: 0),
                anchor: peelAnchor,
                perspective: 0.44
            )
            .brightness(Double(0.025 * hoverProgress))
        }
        .rotationEffect(.degrees(angle + (isLeft ? -1.5 : 1.5) * Double(posLift)))
    }
}
