import AppKit
import SwiftUI

struct StickyNoteView: View {
    let noteID: UUID
    let store: NoteStore
    let interactionState: PanelInteractionState
    let shouldFocusOnAppear: Bool
    let onHide: () -> Void
    let onDelete: () -> Void
    let onCreateNew: () -> Void
    let onChangeTint: (NoteTint) -> Void
    let onToggleAlwaysOnTop: () -> Void
    let onUndock: () -> Void
    var onCopyAsImage: (() async -> Bool)? = nil

    @State private var isHoveringPaper = false
    @State private var isConfirmingDelete = false
    @State private var isHoveringDockedTab = false
    @State private var isHoveringPageCurl = false
    @State private var editorScrollOffset: CGFloat = 0
    @State private var clearDrawingToken: Int = 0
    @State private var showCopiedImageToast = false

    @Environment(\.colorScheme) private var colorScheme

    /// Clean stationery top margin housing the 24pt top-right Liquid Glass buttons concentric with the 16pt card corner.
    private let paperTopMargin: CGFloat = 32

    private var note: Note? {
        store.note(for: noteID)
    }

    var body: some View {
        Group {
            if let note {
                if let dockedEdge = note.dockedEdge {
                    dockedBookmarkTabView(for: note, edge: dockedEdge)
                } else {
                    physicalPaperNoteView(for: note)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .onChange(of: note?.dockedEdge) { _, newEdge in
            if newEdge != nil {
                isConfirmingDelete = false
                isHoveringPaper = false
                isHoveringPageCurl = false
                interactionState.isDrawingMode = false
            }
        }
        .onExitCommand {
            if isConfirmingDelete {
                isConfirmingDelete = false
            } else if interactionState.isDrawingMode {
                interactionState.isDrawingMode = false
            }
        }
    }

    // MARK: - Physical Tactile Paper Card + Protruding Fastener + PaperKit Sketch + Page Curl

    private func physicalPaperNoteView(for note: Note) -> some View {
        let shapeSeed = PaperShapeSeed.from(note.id)
        let cardShape = PaperCardShape(
            style: note.paperStyle,
            cornerRadius: PaperCanvasMetrics.paperCornerRadius,
            seed: shapeSeed
        )
        let clipStyle = FillStyle(eoFill: cardShape.usesEvenOddFill)
        let isDragging = interactionState.isDragging
        let isDrawingMode = interactionState.isDrawingMode
        // While picked up / dragged, physically lift the fastener into its unpinned state
        let effectivePinnedOnTop = note.isAlwaysOnTop && !isDragging
        let clampedDragTilt = max(-1.8, min(1.8, interactionState.dragTiltDegrees))
        let totalRotation = max(-3.0, min(3.0, note.restingTiltDegrees + (isDragging ? clampedDragTilt : 0.0)))
        let effectiveTopMargin = paperTopMargin + note.paperStyle.extraTopContentInset

        return ZStack(alignment: .top) {
            // 1. Inset physical stationery card with photographic shadows in transparent outer margins
            ZStack(alignment: .top) {
                PaperPatternView(
                    tint: note.tint,
                    pattern: note.paperPattern,
                    paperStyle: note.paperStyle,
                    shapeSeed: shapeSeed,
                    topOffset: effectiveTopMargin + 8,
                    clipTop: effectiveTopMargin,
                    scrollOffset: editorScrollOffset,
                    cornerRadius: PaperCanvasMetrics.paperCornerRadius,
                    showsPinDimple: note.fastener == .pin,
                    isPinnedOnTop: effectivePinnedOnTop
                )
                .equatable()

                VStack(spacing: 0) {
                    // Unobstructed drag-friendly stationery header; floats pixel-identical 24×24pt Liquid Glass controls on hover
                    paperHoverControlsBar(for: note)
                        .frame(height: effectiveTopMargin)

                    ZStack {
                        StickyMarkdownEditor(
                            text: note.content,
                            shouldFocusOnAppear: shouldFocusOnAppear && !isDrawingMode,
                            extraLeadingInset: note.paperStyle.extraLeadingContentInset,
                            onTextChange: { newText in
                                store.updateContent(id: noteID, content: newText)
                            },
                            onRequestClose: onHide,
                            onRequestNewNote: onCreateNew,
                            onScrollOffsetChange: { offset in
                                if abs(editorScrollOffset - offset) > 0.25 {
                                    editorScrollOffset = offset
                                }
                            }
                        )
                        .allowsHitTesting(!isDrawingMode)

                        // PaperKit interactive sketch canvas (when drawing mode is active)
                        // or non-interactive cached overlay (so drawings remain visible while typing!)
                        if isDrawingMode {
                            PaperKitDrawingCanvasView(
                                noteID: noteID,
                                drawingFilename: note.drawingFilename,
                                clearToken: clearDrawingToken,
                                onDrawingFilenameChanged: { filename in
                                    store.updateDrawingFilename(id: noteID, filename: filename)
                                }
                            )
                        } else if let drawingFilename = note.drawingFilename {
                            GeometryReader { geo in
                                PaperKitStaticOverlayView(
                                    drawingFilename: drawingFilename,
                                    canvasSize: geo.size
                                )
                            }
                            .allowsHitTesting(false)
                        }
                    }
                }

                // Bottom-right physical dog-ear page curl to tear off a fresh new note
                if note.paperStyle.supportsPageCurl && !isDrawingMode {
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        HStack(spacing: 0) {
                            Spacer(minLength: 0)
                            PageCurlTearOffCorner(
                                tint: note.tint,
                                isHovered: $isHoveringPageCurl,
                                onTearOffNewNote: onCreateNew
                            )
                        }
                    }
                }

                // Subtle Liquid Glass confirmation toast when "Copy as Image" succeeds
                if showCopiedImageToast {
                    VStack {
                        Spacer(minLength: 0)
                        Label("Copied image", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .glassEffect(.regular, in: .capsule)
                            .padding(.bottom, 14)
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
                    .allowsHitTesting(false)
                }
            }
            .clipShape(cardShape, style: clipStyle)
            .background {
                PhysicalPaperShadowView(
                    tint: note.tint,
                    isPinnedOnTop: effectivePinnedOnTop,
                    isDragging: isDragging,
                    cornerRadius: PaperCanvasMetrics.paperCornerRadius,
                    paperStyle: note.paperStyle,
                    shapeSeed: shapeSeed
                )
                .equatable()
            }
            .onHover { hovering in
                withAnimation(.easeInOut(duration: 0.16)) {
                    isHoveringPaper = hovering
                }
                if !hovering {
                    isHoveringPageCurl = false
                }
            }
            .padding(.top, PaperCanvasMetrics.topInset)
            .padding(.leading, PaperCanvasMetrics.sideInset)
            .padding(.trailing, PaperCanvasMetrics.sideInset)
            .padding(.bottom, PaperCanvasMetrics.bottomInset)

            // 2. Protruding physical fastener (3D Push-Pin, Clear Tape, Washi Tape, Paperclip, or Binder Clip)
            NoteFastenerView(
                fastener: note.fastener,
                isPinnedOnTop: effectivePinnedOnTop,
                tint: note.tint,
                isDraggingNote: isDragging,
                onToggleAlwaysOnTop: onToggleAlwaysOnTop
            )
            .equatable()
        }
        // Real-world subtle resting tilt combined smoothly with pick-up drag animation.
        .scaleEffect(isDragging ? 1.028 : 1.0, anchor: UnitPoint(x: 0.5, y: 0.25))
        .rotationEffect(.degrees(totalRotation), anchor: UnitPoint(x: 0.5, y: 0.18))
        .animation(.spring(response: 0.26, dampingFraction: 0.70), value: isDragging)
        .animation(.interactiveSpring(response: 0.16, dampingFraction: 0.80), value: clampedDragTilt)
    }

    // MARK: - Pixel-Identical 24×24pt Top-Right Liquid Glass Controls

    private func paperHoverControlsBar(for note: Note) -> some View {
        let isDrawingMode = interactionState.isDrawingMode

        return HStack(spacing: 0) {
            Spacer(minLength: 0)

            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    if isConfirmingDelete {
                        Button("Delete note", role: .destructive) {
                            isConfirmingDelete = false
                            onDelete()
                        }
                        .buttonStyle(.borderless)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.red)
                        .padding(.horizontal, 9)
                        .frame(height: 24)
                        .glassEffect(.regular.interactive(), in: .capsule)

                        Button {
                            isConfirmingDelete = false
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                                .font(.system(size: 10.5, weight: .medium))
                                .frame(width: 24, height: 24)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.primary.opacity(0.76))
                        .help("Cancel")
                        .glassEffect(.regular.interactive(), in: .circle)
                    } else if isDrawingMode {
                        if note.drawingFilename != nil {
                            Button("Clear") {
                                clearDrawingToken += 1
                            }
                            .buttonStyle(.borderless)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 9)
                            .frame(height: 24)
                            .glassEffect(.regular.interactive(), in: .capsule)
                        }

                        Button("Done") {
                            interactionState.isDrawingMode = false
                        }
                        .buttonStyle(.borderless)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .glassEffect(.regular.interactive(), in: .capsule)
                    } else {
                        Button {
                            interactionState.isDrawingMode = true
                        } label: {
                            Image(systemName: "pencil.tip")
                                .font(.system(size: 10.5, weight: .medium))
                                .frame(width: 24, height: 24)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(note.drawingFilename != nil ? Color.accentColor : .primary.opacity(0.76))
                        .help("Sketch on note")
                        .glassEffect(.regular.interactive(), in: .circle)

                        Button {
                            AppearanceMenuPresenter.present(
                                for: note,
                                isDrawingMode: isDrawingMode,
                                onChangeTint: onChangeTint,
                                onChangePaperStyle: { style in
                                    store.updatePaperStyle(id: noteID, style: style)
                                },
                                onChangePattern: { pattern in
                                    store.updatePaperPattern(id: noteID, pattern: pattern)
                                },
                                onChangeFastener: { fastener in
                                    store.updateFastener(id: noteID, fastener: fastener)
                                },
                                onToggleDrawingMode: {
                                    interactionState.isDrawingMode.toggle()
                                },
                                onCopyAsImage: {
                                    triggerCopyAsImage()
                                },
                                onCreateNew: onCreateNew,
                                onRequestDelete: {
                                    isConfirmingDelete = true
                                }
                            )
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 10.5, weight: .medium))
                                .frame(width: 24, height: 24)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.primary.opacity(0.76))
                        .help("Appearance and actions")
                        .glassEffect(.regular.interactive(), in: .circle)

                        Button(action: onHide) {
                            Image(systemName: "xmark")
                                .font(.system(size: 10.5, weight: .medium))
                                .frame(width: 24, height: 24)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.primary.opacity(0.76))
                        .help("Hide from desktop")
                        .glassEffect(.regular.interactive(), in: .circle)
                    }
                }
            }
            .padding(.top, 7)
            .padding(.trailing, 8)
            .opacity(isHoveringPaper || isConfirmingDelete || isDrawingMode ? 1 : 0)
            .allowsHitTesting(isHoveringPaper || isConfirmingDelete || isDrawingMode)
        }
    }

    private func triggerCopyAsImage() {
        guard let onCopyAsImage else { return }
        Task { @MainActor in
            let success = await onCopyAsImage()
            if success {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
                    showCopiedImageToast = true
                }
                try? await Task.sleep(nanoseconds: 1_400_000_000)
                withAnimation(.easeOut(duration: 0.22)) {
                    showCopiedImageToast = false
                }
            }
        }
    }

    // MARK: - Sleek Half-Tucked Stationery Bookmark Edge Tab (Docked Mode)

    private func dockedBookmarkTabView(for note: Note, edge: DockedEdge) -> some View {
        let shape = bookmarkShape(for: edge)
        let stock = note.tint.paperStock(for: colorScheme)
        let dark = (colorScheme == .dark)
        let accentRibbon = note.tint.bookmarkAccentColor(for: colorScheme)

        return ZStack {
            LinearGradient(
                colors: [stock.topLight, stock.bodyMid, stock.bottomShade],
                startPoint: edge == .right ? .leading : (edge == .left ? .trailing : .bottom),
                endPoint: edge == .right ? .trailing : (edge == .left ? .leading : .top)
            )

            if let grainImage = PaperGrainCache.tile(for: note.paperStyle.textureKind) {
                Image(decorative: grainImage, scale: 2.0)
                    .resizable(resizingMode: .tile)
                    .blendMode(dark ? .softLight : .multiply)
                    .opacity(dark ? 0.14 : 0.095)
            }

            bookmarkBezelFoldShade(for: edge, dark: dark)
            bookmarkRibbonAccent(for: edge, color: accentRibbon)

            shape
                .inset(by: 0.25)
                .stroke(
                    LinearGradient(
                        colors: [
                            stock.cutEdgeHighlight.opacity(dark ? 0.34 : 0.88),
                            stock.cutEdgeShade.opacity(dark ? 0.52 : 0.45)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.5
                )
        }
        .clipShape(shape)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(0)
        .contentShape(shape)
        .onTapGesture {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            onUndock()
        }
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.16)) {
                isHoveringDockedTab = hovering
            }
        }
        .pointerStyle(.link)
        .help("Open note")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Open note")
        .accessibilityAddTraits(.isButton)
    }

    private func bookmarkShape(for edge: DockedEdge) -> UnevenRoundedRectangle {
        let exposedRadius: CGFloat = 10
        switch edge {
        case .left:
            return UnevenRoundedRectangle(
                topLeadingRadius: 0,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: exposedRadius,
                topTrailingRadius: exposedRadius,
                style: .continuous
            )
        case .right:
            return UnevenRoundedRectangle(
                topLeadingRadius: exposedRadius,
                bottomLeadingRadius: exposedRadius,
                bottomTrailingRadius: 0,
                topTrailingRadius: 0,
                style: .continuous
            )
        case .top:
            return UnevenRoundedRectangle(
                topLeadingRadius: 0,
                bottomLeadingRadius: exposedRadius,
                bottomTrailingRadius: exposedRadius,
                topTrailingRadius: 0,
                style: .continuous
            )
        }
    }

    @ViewBuilder
    private func bookmarkBezelFoldShade(for edge: DockedEdge, dark: Bool) -> some View {
        let shadeOpacity = dark ? 0.36 : 0.11
        switch edge {
        case .left:
            HStack(spacing: 0) {
                LinearGradient(
                    colors: [Color.black.opacity(shadeOpacity), .clear],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: 5)
                Spacer(minLength: 0)
            }
        case .right:
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                LinearGradient(
                    colors: [.clear, Color.black.opacity(shadeOpacity)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: 5)
            }
        case .top:
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [Color.black.opacity(shadeOpacity), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 5)
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder
    private func bookmarkRibbonAccent(for edge: DockedEdge, color: Color) -> some View {
        let ribbonOpacity: Double = isHoveringDockedTab ? 1.0 : 0.72
        switch edge {
        case .left:
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                Capsule()
                    .fill(color)
                    .frame(width: 2.2, height: isHoveringDockedTab ? 28 : 22)
                    .padding(.trailing, 4.5)
            }
            .opacity(ribbonOpacity)
        case .right:
            HStack(spacing: 0) {
                Capsule()
                    .fill(color)
                    .frame(width: 2.2, height: isHoveringDockedTab ? 28 : 22)
                    .padding(.leading, 4.5)
                Spacer(minLength: 0)
            }
            .opacity(ribbonOpacity)
        case .top:
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                Capsule()
                    .fill(color)
                    .frame(width: isHoveringDockedTab ? 28 : 22, height: 2.2)
                    .padding(.bottom, 4.5)
            }
            .opacity(ribbonOpacity)
        }
    }
}

// MARK: - Bottom-Right Apple Books-Style Fluid Page Curl Tear-Off Control

private struct PageCurlTearOffCorner: View {
    let tint: NoteTint
    @Binding var isHovered: Bool
    let onTearOffNewNote: () -> Void

    @State private var curlProgress: CGFloat = 0
    @State private var isPeelingThrough = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button {
            guard !isPeelingThrough else { return }
            isPeelingThrough = true
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
                curlProgress = 1.32
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 95_000_000)
                onTearOffNewNote()
                withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) {
                    isHovered = false
                    curlProgress = 0
                }
                isPeelingThrough = false
            }
        } label: {
            ZStack(alignment: .bottomTrailing) {
                Color.clear
                    .frame(width: 42, height: 42)

                PageCurlCornerVisual(
                    progress: curlProgress,
                    stock: tint.paperStock(for: colorScheme),
                    dark: colorScheme == .dark
                )
                .frame(width: 42, height: 42, alignment: .bottomTrailing)
                .allowsHitTesting(false)
            }
            .frame(width: 42, height: 42, alignment: .bottomTrailing)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            guard !isPeelingThrough else { return }
            isHovered = hovering
            withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) {
                curlProgress = hovering ? 1.0 : 0.0
            }
        }
        .onChange(of: isHovered) { _, hovering in
            guard !isPeelingThrough else { return }
            withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) {
                curlProgress = hovering ? 1.0 : 0.0
            }
        }
        .pointerStyle(.link)
        .help("Tear off new note")
        .accessibilityLabel("Tear off new note")
    }
}

private struct PageCurlCornerVisual: View, Animatable {
    var progress: CGFloat
    let stock: PaperStockPalette
    let dark: Bool

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let p = max(0, progress)
        let curlSize: CGFloat = 29.0 * p
        let plusReveal = max(0, min(1, (p - 0.30) / 0.55))
        let shadowAlpha = min(1, p) * (dark ? 0.46 : 0.22)

        ZStack(alignment: .bottomTrailing) {
            if curlSize > 0.35 {
                // 1. Recessed nook revealed beneath the peeling sheet
                PageCurlUnderneathShape(curvature: min(1.15, p))
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: dark ? Color.black.opacity(0.54) : stock.cutEdgeShade.opacity(0.52), location: 0.0),
                                .init(color: dark ? Color.black.opacity(0.32) : stock.bottomShade.opacity(0.92), location: 0.58),
                                .init(color: dark ? Color.black.opacity(0.22) : stock.bodyMid.opacity(0.96), location: 1.0)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: curlSize, height: curlSize)

                // 2. Subtle SF Symbol (`plus`) fading & scaling in cleanly inside the opened nook
                Image(systemName: "plus")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(dark ? Color.white.opacity(0.68) : Color.black.opacity(0.48))
                    .scaleEffect(0.68 + 0.32 * plusReveal)
                    .opacity(Double(plusReveal))
                    .offset(x: -7.5 * min(1.1, p), y: -7.5 * min(1.1, p))

                // 3. Progressive soft cast shadow thrown onto the paper behind the cylindrical roll
                PageCurlFlapShape(curvature: min(1.15, p))
                    .fill(Color.black.opacity(Double(shadowAlpha)))
                    .frame(width: curlSize, height: curlSize)
                    .offset(x: -2.1 * p, y: -2.1 * p)
                    .blur(radius: 0.6 + 2.4 * p)

                // 4. Curled backside paper flap with realistic cylindrical specular roll gradient
                PageCurlFlapShape(curvature: min(1.15, p))
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: stock.bottomShade, location: 0.0),
                                .init(color: stock.bodyMid, location: 0.26),
                                .init(color: stock.cutEdgeHighlight, location: 0.49),
                                .init(color: stock.topLight, location: 0.72),
                                .init(color: stock.cutEdgeShade.opacity(dark ? 0.92 : 0.74), location: 0.93),
                                .init(color: Color.black.opacity(dark ? 0.36 : 0.14), location: 1.0)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        PageCurlFlapShape(curvature: min(1.15, p))
                            .stroke(
                                LinearGradient(
                                    colors: [
                                        stock.cutEdgeHighlight.opacity(dark ? 0.42 : 0.92),
                                        stock.cutEdgeShade.opacity(dark ? 0.36 : 0.34)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.55
                            )
                    )
                    .frame(width: curlSize, height: curlSize)
            }
        }
    }
}

private struct PageCurlFlapShape: Shape {
    var curvature: CGFloat = 1.0

    var animatableData: CGFloat {
        get { curvature }
        set { curvature = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let bow = 0.125 * curvature
        let spineBow = 0.065 * curvature
        let tipInset = min(w, h) * 0.055 * curvature

        var path = Path()
        path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + tipInset, y: rect.minY + tipInset),
            control: CGPoint(x: rect.midX + w * 0.04, y: rect.minY + h * bow)
        )
        path.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.maxY),
            control: CGPoint(x: rect.minX + w * bow, y: rect.midY + h * 0.04)
        )
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.midX + w * spineBow, y: rect.midY + h * spineBow)
        )
        path.closeSubpath()
        return path
    }
}

private struct PageCurlUnderneathShape: Shape {
    var curvature: CGFloat = 1.0

    var animatableData: CGFloat {
        get { curvature }
        set { curvature = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let spineBow = 0.065 * curvature

        var path = Path()
        path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.midX + w * spineBow, y: rect.midY + h * spineBow)
        )
        path.closeSubpath()
        return path
    }
}

// MARK: - Native AppKit Appearance & Actions NSMenu Presenter

@MainActor
private final class MenuClosureTarget: NSObject {
    let action: () -> Void

    init(_ action: @escaping () -> Void) {
        self.action = action
    }

    @objc func invoke(_ sender: Any?) {
        action()
    }
}

@MainActor
private enum AppearanceMenuPresenter {
    private static var activeTargets: [MenuClosureTarget] = []

    static func present(
        for note: Note,
        isDrawingMode: Bool,
        onChangeTint: @escaping (NoteTint) -> Void,
        onChangePaperStyle: @escaping (PaperStyle) -> Void,
        onChangePattern: @escaping (PaperPattern) -> Void,
        onChangeFastener: @escaping (NoteFastener) -> Void,
        onToggleDrawingMode: @escaping () -> Void,
        onCopyAsImage: @escaping () -> Void,
        onCreateNew: @escaping () -> Void,
        onRequestDelete: @escaping () -> Void
    ) {
        activeTargets.removeAll()
        let menu = NSMenu(title: "")
        menu.autoenablesItems = false

        // 1. Color submenu (12 curated archival stationery tones)
        let colorParent = NSMenuItem(title: "Color", action: nil, keyEquivalent: "")
        let colorSubmenu = NSMenu(title: "Color")
        for tint in NoteTint.allCases {
            let target = MenuClosureTarget { onChangeTint(tint) }
            activeTargets.append(target)
            let item = NSMenuItem(title: tint.displayName, action: #selector(MenuClosureTarget.invoke(_:)), keyEquivalent: "")
            item.target = target
            item.state = (note.tint == tint) ? .on : .off
            item.image = makeSwatchImage(color: tint.swatchNSColor)
            colorSubmenu.addItem(item)
        }
        colorParent.submenu = colorSubmenu
        menu.addItem(colorParent)

        // 2. Paper Style submenu (12 tactile paper shapes, edge cuts, and textures)
        let styleParent = NSMenuItem(title: "Paper Style", action: nil, keyEquivalent: "")
        let styleSubmenu = NSMenu(title: "Paper Style")
        for style in PaperStyle.allCases {
            let target = MenuClosureTarget { onChangePaperStyle(style) }
            activeTargets.append(target)
            let item = NSMenuItem(title: style.displayName, action: #selector(MenuClosureTarget.invoke(_:)), keyEquivalent: "")
            item.target = target
            item.state = (note.paperStyle == style) ? .on : .off
            if let symbol = NSImage(systemSymbolName: style.symbolName, accessibilityDescription: style.displayName) {
                symbol.isTemplate = true
                item.image = symbol
            }
            styleSubmenu.addItem(item)
        }
        styleParent.submenu = styleSubmenu
        menu.addItem(styleParent)

        // 3. Pattern submenu (7 scroll-locked stationery rulings)
        let paperParent = NSMenuItem(title: "Pattern", action: nil, keyEquivalent: "")
        let paperSubmenu = NSMenu(title: "Pattern")
        for pattern in PaperPattern.allCases {
            let target = MenuClosureTarget { onChangePattern(pattern) }
            activeTargets.append(target)
            let item = NSMenuItem(title: pattern.displayName, action: #selector(MenuClosureTarget.invoke(_:)), keyEquivalent: "")
            item.target = target
            item.state = (note.paperPattern == pattern) ? .on : .off
            if let symbol = NSImage(systemSymbolName: pattern.symbolName, accessibilityDescription: pattern.displayName) {
                symbol.isTemplate = true
                item.image = symbol
            }
            paperSubmenu.addItem(item)
        }
        paperParent.submenu = paperSubmenu
        menu.addItem(paperParent)

        // 4. Fastener submenu (Push-Pin, Clear Tape, Washi Tape, Paperclip, Binder Clip)
        let fastenerParent = NSMenuItem(title: "Fastener", action: nil, keyEquivalent: "")
        let fastenerSubmenu = NSMenu(title: "Fastener")
        for fastener in NoteFastener.allCases {
            let target = MenuClosureTarget { onChangeFastener(fastener) }
            activeTargets.append(target)
            let item = NSMenuItem(title: fastener.displayName, action: #selector(MenuClosureTarget.invoke(_:)), keyEquivalent: "")
            item.target = target
            item.state = (note.fastener == fastener) ? .on : .off
            if let symbol = NSImage(systemSymbolName: fastener.symbolName, accessibilityDescription: fastener.displayName) {
                symbol.isTemplate = true
                item.image = symbol
            }
            fastenerSubmenu.addItem(item)
        }
        fastenerParent.submenu = fastenerSubmenu
        menu.addItem(fastenerParent)

        menu.addItem(.separator())

        // 5. Sketch / Draw (PaperKit)
        let drawTarget = MenuClosureTarget { onToggleDrawingMode() }
        activeTargets.append(drawTarget)
        let drawItem = NSMenuItem(
            title: isDrawingMode ? "Finish Sketch" : "Sketch / Draw",
            action: #selector(MenuClosureTarget.invoke(_:)),
            keyEquivalent: ""
        )
        drawItem.target = drawTarget
        if let symbol = NSImage(systemSymbolName: "pencil.tip", accessibilityDescription: "Sketch") {
            symbol.isTemplate = true
            drawItem.image = symbol
        }
        menu.addItem(drawItem)

        // 6. Copy as Image
        let copyImageTarget = MenuClosureTarget { onCopyAsImage() }
        activeTargets.append(copyImageTarget)
        let copyImageItem = NSMenuItem(
            title: "Copy as Image",
            action: #selector(MenuClosureTarget.invoke(_:)),
            keyEquivalent: ""
        )
        copyImageItem.target = copyImageTarget
        if let symbol = NSImage(systemSymbolName: "photo.on.rectangle", accessibilityDescription: "Copy as Image") {
            symbol.isTemplate = true
            copyImageItem.image = symbol
        }
        menu.addItem(copyImageItem)

        menu.addItem(.separator())

        // 7. New note
        let newTarget = MenuClosureTarget { onCreateNew() }
        activeTargets.append(newTarget)
        let newItem = NSMenuItem(title: "New note", action: #selector(MenuClosureTarget.invoke(_:)), keyEquivalent: "")
        newItem.target = newTarget
        if let symbol = NSImage(systemSymbolName: "square.and.pencil", accessibilityDescription: "New note") {
            symbol.isTemplate = true
            newItem.image = symbol
        }
        menu.addItem(newItem)

        // 8. Delete note
        let deleteTarget = MenuClosureTarget { onRequestDelete() }
        activeTargets.append(deleteTarget)
        let deleteItem = NSMenuItem(title: "Delete note", action: #selector(MenuClosureTarget.invoke(_:)), keyEquivalent: "")
        deleteItem.target = deleteTarget
        if let symbol = NSImage(systemSymbolName: "trash", accessibilityDescription: "Delete note") {
            symbol.isTemplate = true
            deleteItem.image = symbol
        }
        menu.addItem(deleteItem)

        if let event = NSApp.currentEvent,
           let window = event.window,
           let contentView = window.contentView {
            let clickInView = contentView.convert(event.locationInWindow, from: nil)
            let anchor = NSPoint(x: clickInView.x - 10, y: clickInView.y - 14)
            menu.popUp(positioning: nil, at: anchor, in: contentView)
        } else {
            let screenMouse = NSEvent.mouseLocation
            menu.popUp(positioning: nil, at: NSPoint(x: screenMouse.x, y: screenMouse.y - 14), in: nil)
        }
    }

    private static func makeSwatchImage(color: NSColor) -> NSImage {
        let size = NSSize(width: 12, height: 12)
        let image = NSImage(size: size, flipped: false) { rect in
            let insetRect = rect.insetBy(dx: 1.0, dy: 1.0)
            let path = NSBezierPath(ovalIn: insetRect)
            color.setFill()
            path.fill()
            NSColor.labelColor.withAlphaComponent(0.18).setStroke()
            path.lineWidth = 0.75
            path.stroke()
            return true
        }
        image.isTemplate = false
        return image
    }
}
