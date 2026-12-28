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
    @State private var isShowingInspector = false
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
                isShowingInspector = false
                isHoveringPaper = false
                isHoveringPageCurl = false
                interactionState.isDrawingMode = false
            }
        }
        .onExitCommand {
            if isShowingInspector {
                isShowingInspector = false
            } else if isConfirmingDelete {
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
        let totalRotation = max(-3.6, min(3.6, note.restingTiltDegrees + (isDragging ? clampedDragTilt : 0.0)))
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
                            fontStyle: note.fontStyle,
                            hasDrawing: note.drawingFilename != nil || isDrawingMode,
                            prefersLightInk: note.tint.prefersLightInk,
                            isDragging: isDragging,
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
                                scrollOffset: editorScrollOffset,
                                onDrawingFilenameChanged: { filename in
                                    store.updateDrawingFilename(id: noteID, filename: filename)
                                }
                            )
                        } else if let drawingFilename = note.drawingFilename {
                            GeometryReader { geo in
                                PaperKitStaticOverlayView(
                                    drawingFilename: drawingFilename,
                                    canvasSize: geo.size,
                                    scrollOffset: editorScrollOffset
                                )
                            }
                            .clipped()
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
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        HStack(alignment: .center, spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.green)
                            Text("Copied Image")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.primary)
                        }
                        .padding(.horizontal, 13)
                        .frame(height: 28)
                        .fixedSize()
                        .glassEffect(.regular, in: .capsule)
                        .padding(.bottom, 16)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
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
        .animation(.spring(response: 0.26, dampingFraction: 0.72), value: isDragging)
        .animation(.interactiveSpring(response: 0.24, dampingFraction: 0.86), value: clampedDragTilt)
    }

    // MARK: - Pixel-Identical 24×24pt Top-Right Liquid Glass Controls

    private func paperHoverControlsBar(for note: Note) -> some View {
        let isDrawingMode = interactionState.isDrawingMode
        let iconForeground: Color = note.tint.prefersLightInk
            ? Color.white.opacity(0.86)
            : Color.primary.opacity(0.76)

        return HStack(spacing: 0) {
            Spacer(minLength: 0)

            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    if isConfirmingDelete {
                        Button(role: .destructive) {
                            isConfirmingDelete = false
                            onDelete()
                        } label: {
                            Text("Delete note")
                                .font(.system(size: 11, weight: .medium))
                                .padding(.horizontal, 10)
                                .frame(height: 24, alignment: .center)
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.red)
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
                        .foregroundStyle(iconForeground)
                        .help("Cancel")
                        .glassEffect(.regular.interactive(), in: .circle)
                    } else if isDrawingMode {
                        if note.drawingFilename != nil {
                            Button {
                                clearDrawingToken += 1
                            } label: {
                                Text("Clear")
                                    .font(.system(size: 11, weight: .medium))
                                    .padding(.horizontal, 10)
                                    .frame(height: 24, alignment: .center)
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(iconForeground)
                            .glassEffect(.regular.interactive(), in: .capsule)
                        }

                        Button {
                            interactionState.isDrawingMode = false
                        } label: {
                            Text("Done")
                                .font(.system(size: 11, weight: .semibold))
                                .padding(.horizontal, 10)
                                .frame(height: 24, alignment: .center)
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.accentColor)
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
                        .foregroundStyle(note.drawingFilename != nil ? Color.accentColor : iconForeground)
                        .help("Sketch on note")
                        .glassEffect(.regular.interactive(), in: .circle)

                        Button {
                            isShowingInspector.toggle()
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 10.5, weight: .medium))
                                .frame(width: 24, height: 24)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(isShowingInspector ? Color.accentColor : iconForeground)
                        .help("Appearance and actions")
                        .glassEffect(.regular.interactive(), in: .circle)
                        .popover(isPresented: $isShowingInspector, arrowEdge: .trailing) {
                            NoteAppearanceInspectorView(
                                note: note,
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
                                onChangeFontStyle: { fontStyle in
                                    store.updateFontStyle(id: noteID, fontStyle: fontStyle)
                                },
                                onEnterDrawingMode: {
                                    isShowingInspector = false
                                    interactionState.isDrawingMode = true
                                },
                                onCopyAsImage: {
                                    isShowingInspector = false
                                    triggerCopyAsImage()
                                },
                                onCreateNew: {
                                    isShowingInspector = false
                                    onCreateNew()
                                },
                                onRequestDelete: {
                                    isShowingInspector = false
                                    isConfirmingDelete = true
                                }
                            )
                        }

                        Button(action: onHide) {
                            Image(systemName: "xmark")
                                .font(.system(size: 10.5, weight: .medium))
                                .frame(width: 24, height: 24)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(iconForeground)
                        .help("Hide from desktop")
                        .glassEffect(.regular.interactive(), in: .circle)
                    }
                }
            }
            .padding(.top, 7)
            .padding(.trailing, 8)
            .opacity(isHoveringPaper || isConfirmingDelete || isDrawingMode || isShowingInspector ? 1 : 0)
            .allowsHitTesting(isHoveringPaper || isConfirmingDelete || isDrawingMode || isShowingInspector)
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
                    dark: colorScheme == .dark || tint.prefersLightInk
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

// MARK: - Visual Liquid Glass Note Appearance Inspector Popover

private struct NoteAppearanceInspectorView: View {
    let note: Note
    let onChangeTint: (NoteTint) -> Void
    let onChangePaperStyle: (PaperStyle) -> Void
    let onChangePattern: (PaperPattern) -> Void
    let onChangeFastener: (NoteFastener) -> Void
    let onChangeFontStyle: (NoteFontStyle) -> Void
    let onEnterDrawingMode: () -> Void
    let onCopyAsImage: () -> Void
    let onCreateNew: () -> Void
    let onRequestDelete: () -> Void

    @State private var hoveredTint: NoteTint?
    @State private var hoveredFastener: NoteFastener?
    @State private var hoveredStyle: PaperStyle?
    @State private var hoveredPattern: PaperPattern?
    @State private var hoveredFontStyle: NoteFontStyle?

    @Environment(\.colorScheme) private var colorScheme

    private let colorColumns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 6)
    private let fastenerColumns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 3)
    private let styleColumns = Array(repeating: GridItem(.flexible(), spacing: 7), count: 4)

    var body: some View {
        let shapeSeed = PaperShapeSeed.from(note.id)

        VStack(alignment: .leading, spacing: 13) {
            // 1. Color (2×6 tactile archival swatches)
            VStack(alignment: .leading, spacing: 7) {
                sectionHeader("Color", value: (hoveredTint ?? note.tint).displayName)
                LazyVGrid(columns: colorColumns, spacing: 8) {
                    ForEach(NoteTint.allCases) { tint in
                        InspectorColorSwatch(
                            tint: tint,
                            isSelected: note.tint == tint,
                            isHovered: hoveredTint == tint
                        ) {
                            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                            onChangeTint(tint)
                        }
                        .onHover { hovering in
                            withAnimation(.easeInOut(duration: 0.14)) {
                                hoveredTint = hovering ? tint : (hoveredTint == tint ? nil : hoveredTint)
                            }
                        }
                    }
                }
            }

            // 2. Fastener (2×3 visual hardware tiles harmonized to current tint)
            VStack(alignment: .leading, spacing: 7) {
                sectionHeader("Fastener", value: (hoveredFastener ?? note.fastener).displayName)
                LazyVGrid(columns: fastenerColumns, spacing: 6) {
                    ForEach(NoteFastener.allCases) { fastener in
                        InspectorFastenerTile(
                            fastener: fastener,
                            tint: note.tint,
                            isSelected: note.fastener == fastener,
                            isHovered: hoveredFastener == fastener
                        ) {
                            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                            onChangeFastener(fastener)
                        }
                        .onHover { hovering in
                            withAnimation(.easeInOut(duration: 0.14)) {
                                hoveredFastener = hovering ? fastener : (hoveredFastener == fastener ? nil : hoveredFastener)
                            }
                        }
                    }
                }
            }

            // 3. Paper Style (4×3 miniature real-silhouette stationery cards in current tint)
            VStack(alignment: .leading, spacing: 7) {
                sectionHeader("Paper Style", value: (hoveredStyle ?? note.paperStyle).displayName)
                LazyVGrid(columns: styleColumns, spacing: 7) {
                    ForEach(PaperStyle.allCases) { style in
                        InspectorPaperStyleTile(
                            style: style,
                            tint: note.tint,
                            seed: shapeSeed,
                            isSelected: note.paperStyle == style,
                            isHovered: hoveredStyle == style
                        ) {
                            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                            onChangePaperStyle(style)
                        }
                        .onHover { hovering in
                            withAnimation(.easeInOut(duration: 0.14)) {
                                hoveredStyle = hovering ? style : (hoveredStyle == style ? nil : hoveredStyle)
                            }
                        }
                    }
                }
            }

            // 4. Pattern (1×7 miniature stationery ruling previews)
            VStack(alignment: .leading, spacing: 7) {
                sectionHeader("Pattern", value: (hoveredPattern ?? note.paperPattern).displayName)
                HStack(spacing: 6) {
                    ForEach(PaperPattern.allCases) { pattern in
                        InspectorPatternTile(
                            pattern: pattern,
                            tint: note.tint,
                            isSelected: note.paperPattern == pattern,
                            isHovered: hoveredPattern == pattern
                        ) {
                            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                            onChangePattern(pattern)
                        }
                        .onHover { hovering in
                            withAnimation(.easeInOut(duration: 0.14)) {
                                hoveredPattern = hovering ? pattern : (hoveredPattern == pattern ? nil : hoveredPattern)
                            }
                        }
                    }
                }
            }

            // 5. Font (1×5 visual typography tiles showing both Latin & CJK character feel)
            VStack(alignment: .leading, spacing: 7) {
                sectionHeader("Font", value: (hoveredFontStyle ?? note.fontStyle).displayName)
                HStack(spacing: 6) {
                    ForEach(NoteFontStyle.allCases) { fontStyle in
                        InspectorFontTile(
                            fontStyle: fontStyle,
                            isSelected: note.fontStyle == fontStyle,
                            isHovered: hoveredFontStyle == fontStyle
                        ) {
                            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                            onChangeFontStyle(fontStyle)
                        }
                        .onHover { hovering in
                            withAnimation(.easeInOut(duration: 0.14)) {
                                hoveredFontStyle = hovering ? fontStyle : (hoveredFontStyle == fontStyle ? nil : hoveredFontStyle)
                            }
                        }
                    }
                }
            }

            Divider()
                .opacity(0.45)

            // 6. Actions Footer (100% SF Symbols)
            HStack(spacing: 6) {
                InspectorActionButton(
                    title: "Sketch",
                    systemImage: "pencil.tip",
                    isDestructive: false,
                    helpText: "Sketch on note",
                    action: onEnterDrawingMode
                )

                InspectorActionButton(
                    title: "Copy",
                    systemImage: "photo.on.rectangle",
                    isDestructive: false,
                    helpText: "Copy as Image",
                    action: onCopyAsImage
                )

                InspectorActionButton(
                    title: "New",
                    systemImage: "square.and.pencil",
                    isDestructive: false,
                    helpText: "New note",
                    action: onCreateNew
                )

                InspectorActionButton(
                    title: "Delete",
                    systemImage: "trash",
                    isDestructive: true,
                    helpText: "Delete note",
                    action: onRequestDelete
                )
            }
        }
        .padding(14)
        .frame(width: 286)
    }

    private func sectionHeader(_ title: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.55)
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text(value)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.primary.opacity(0.74))
                .lineLimit(1)
        }
    }
}

private struct InspectorColorSwatch: View {
    let tint: NoteTint
    let isSelected: Bool
    let isHovered: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let stock = tint.paperStock(for: colorScheme)
        let dark = (colorScheme == .dark)

        Button(action: action) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [stock.topLight, stock.bodyMid, stock.bottomShade],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 24, height: 24)
                    .overlay(
                        Circle()
                            .stroke(
                                dark ? Color.white.opacity(0.22) : stock.cutEdgeShade.opacity(0.75),
                                lineWidth: 0.75
                            )
                    )
                    .shadow(color: Color.black.opacity(dark ? 0.35 : 0.08), radius: 1.5, y: 0.8)

                if isSelected {
                    Circle()
                        .stroke(Color.accentColor, lineWidth: 1.8)
                        .frame(width: 29, height: 29)
                }
            }
            .frame(width: 31, height: 31)
            .scaleEffect(isHovered ? 1.09 : 1.0)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(tint.displayName)
        .accessibilityLabel(tint.displayName)
    }
}

private struct InspectorFastenerTile: View {
    let fastener: NoteFastener
    let tint: NoteTint
    let isSelected: Bool
    let isHovered: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = (colorScheme == .dark)
        let stock = tint.paperStock(for: colorScheme)

        Button(action: action) {
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        isSelected
                            ? Color.accentColor.opacity(dark ? 0.22 : 0.12)
                            : Color.primary.opacity(isHovered ? (dark ? 0.11 : 0.065) : (dark ? 0.06 : 0.035))
                    )

                // Miniature paper top-edge silhouette inside tile so fastener attachment is immediately legible
                UnevenRoundedRectangle(
                    topLeadingRadius: 4,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 4,
                    style: .continuous
                )
                .fill(
                    LinearGradient(
                        colors: [stock.topLight, stock.bottomShade],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 4,
                        bottomLeadingRadius: 0,
                        bottomTrailingRadius: 0,
                        topTrailingRadius: 4,
                        style: .continuous
                    )
                    .stroke(stock.cutEdgeShade.opacity(dark ? 0.55 : 0.65), lineWidth: 0.5)
                )
                .frame(width: 34, height: 17)
                .clipped()

                // Miniature physical fastener artwork straddling the tiny paper top edge
                InspectorFastenerArtwork(fastener: fastener, tint: tint)
                    .frame(width: 44, height: 34)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(
                        isSelected
                            ? Color.accentColor
                            : Color.primary.opacity(isHovered ? 0.22 : 0.10),
                        lineWidth: isSelected ? 1.6 : 0.75
                    )
            )
            .scaleEffect(isHovered ? 1.03 : 1.0)
        }
        .buttonStyle(.plain)
        .help(fastener.displayName)
        .accessibilityLabel(fastener.displayName)
    }
}

private struct InspectorFastenerArtwork: View {
    let fastener: NoteFastener
    let tint: NoteTint

    @Environment(\.colorScheme) private var colorScheme

    private var metalColors: (light: Color, mid: Color, dark: Color) {
        switch tint.pinPalette.metalFinish {
        case .satinBrass:
            return (Color(red: 0.96, green: 0.88, blue: 0.64), Color(red: 0.78, green: 0.64, blue: 0.36), Color(red: 0.48, green: 0.36, blue: 0.16))
        case .brushedTitanium:
            return (Color(red: 0.95, green: 0.96, blue: 0.99), Color(red: 0.72, green: 0.75, blue: 0.80), Color(red: 0.36, green: 0.39, blue: 0.44))
        case .roseBronze:
            return (Color(red: 0.96, green: 0.83, blue: 0.78), Color(red: 0.78, green: 0.56, blue: 0.50), Color(red: 0.48, green: 0.31, blue: 0.27))
        }
    }

    private var washiColor: Color {
        switch tint {
        case .neutral: Color(red: 0.86, green: 0.38, blue: 0.23)
        case .warm: Color(red: 0.84, green: 0.67, blue: 0.44)
        case .butter: Color(red: 0.91, green: 0.45, blue: 0.35)
        case .apricot: Color(red: 0.85, green: 0.32, blue: 0.30)
        case .terracotta: Color(red: 0.90, green: 0.84, blue: 0.74)
        case .blush: Color(red: 0.89, green: 0.28, blue: 0.32)
        case .lavender: Color(red: 0.93, green: 0.90, blue: 0.83)
        case .sky: Color(red: 0.35, green: 0.52, blue: 0.69)
        case .cobalt: Color(red: 0.89, green: 0.84, blue: 0.73)
        case .mint: Color(red: 0.34, green: 0.60, blue: 0.52)
        case .sage: Color(red: 0.83, green: 0.77, blue: 0.66)
        case .sand: Color(red: 0.79, green: 0.44, blue: 0.31)
        case .charcoal: Color(red: 0.88, green: 0.78, blue: 0.54)
        case .midnight: Color(red: 0.78, green: 0.84, blue: 0.94)
        case .espresso: Color(red: 0.90, green: 0.76, blue: 0.60)
        case .forest: Color(red: 0.86, green: 0.80, blue: 0.64)
        case .burgundy: Color(red: 0.92, green: 0.78, blue: 0.74)
        case .plum: Color(red: 0.86, green: 0.80, blue: 0.94)
        }
    }

    var body: some View {
        let dark = (colorScheme == .dark)
        let pin = tint.pinPalette
        let metal = metalColors

        switch fastener {
        case .pin:
            ZStack {
                Ellipse()
                    .fill(Color.black.opacity(dark ? 0.42 : 0.18))
                    .frame(width: 11, height: 6)
                    .offset(x: 2.2, y: 4.0)
                    .blur(radius: 1.4)

                // Metal stem & base flange
                Capsule()
                    .fill(LinearGradient(colors: [metal.light, metal.mid, metal.dark], startPoint: .leading, endPoint: .trailing))
                    .frame(width: 4.5, height: 9)
                    .offset(y: -1.5)

                // Domed lacquer crown
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [pin.softboxTint, pin.highlight, pin.midtone, pin.deepShadow],
                            center: UnitPoint(x: 0.32, y: 0.28),
                            startRadius: 0.5,
                            endRadius: 6.5
                        )
                    )
                    .frame(width: 11, height: 11)
                    .overlay(Circle().stroke(Color.white.opacity(0.42), lineWidth: 0.5))
                    .offset(y: -5.5)
            }
            .offset(y: 1.5)

        case .clearTape:
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(dark ? 0.34 : 0.66),
                            Color(red: 0.95, green: 0.94, blue: 0.88).opacity(dark ? 0.22 : 0.46),
                            Color.white.opacity(dark ? 0.32 : 0.62)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .stroke(Color.white.opacity(dark ? 0.45 : 0.85), lineWidth: 0.6)
                )
                .frame(width: 26, height: 9.5)
                .rotationEffect(.degrees(-5))
                .shadow(color: Color.black.opacity(dark ? 0.28 : 0.10), radius: 1.2, y: 1.0)
                .offset(y: -0.5)

        case .washiTape:
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(washiColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .stroke(Color.white.opacity(0.28), lineWidth: 0.5)
                )
                .frame(width: 28, height: 10)
                .rotationEffect(.degrees(-4))
                .shadow(color: Color.black.opacity(dark ? 0.32 : 0.14), radius: 1.3, y: 1.1)
                .offset(y: -0.5)

        case .patternedTape:
            ZStack {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(Color(red: 0.98, green: 0.95, blue: 0.92))
                Canvas { context, size in
                    let step: CGFloat = 4.5
                    var x: CGFloat = 0
                    var c = 0
                    while x < size.width {
                        if c % 2 == 0 {
                            context.fill(Path(CGRect(x: x, y: 0, width: step, height: size.height)), with: .color(washiColor.opacity(0.32)))
                        }
                        x += step
                        c += 1
                    }
                    context.fill(Path(CGRect(x: 0, y: 2.5, width: size.width, height: 4.5)), with: .color(washiColor.opacity(0.28)))
                    for px in [7.0, 14.0, 21.0] {
                        context.fill(Path(ellipseIn: CGRect(x: px - 1.2, y: 3.8, width: 2.4, height: 2.4)), with: .color(Color(red: 0.94, green: 0.74, blue: 0.28)))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 1.5, style: .continuous))
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .stroke(Color.white.opacity(0.45), lineWidth: 0.5)
            }
            .frame(width: 28, height: 10)
            .rotationEffect(.degrees(-4))
            .shadow(color: Color.black.opacity(dark ? 0.32 : 0.14), radius: 1.3, y: 1.1)
            .offset(y: -0.5)

        case .paperclip:
            Canvas { context, size in
                let cx = size.width * 0.5
                var p = Path()
                p.move(to: CGPoint(x: cx + 2.8, y: 21))
                p.addLine(to: CGPoint(x: cx + 2.8, y: 10))
                p.addArc(center: CGPoint(x: cx, y: 10), radius: 2.8, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: true)
                p.addLine(to: CGPoint(x: cx - 2.8, y: 24))
                p.addArc(center: CGPoint(x: cx + 0.8, y: 24), radius: 3.6, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: true)
                p.addLine(to: CGPoint(x: cx + 4.4, y: 9))
                p.addArc(center: CGPoint(x: cx, y: 9), radius: 4.4, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: true)
                p.addLine(to: CGPoint(x: cx - 4.4, y: 16))
                context.stroke(
                    p,
                    with: .linearGradient(
                        Gradient(colors: [metal.light, metal.mid, metal.dark]),
                        startPoint: CGPoint(x: cx - 4, y: 6),
                        endPoint: CGPoint(x: cx + 4, y: 26)
                    ),
                    style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round)
                )
            }
            .rotationEffect(.degrees(8))

        case .binderClip:
            ZStack(alignment: .top) {
                // Wire teardrop handle
                Capsule()
                    .stroke(
                        LinearGradient(colors: [metal.light, metal.mid], startPoint: .top, endPoint: .bottom),
                        lineWidth: 1.5
                    )
                    .frame(width: 9, height: 11)
                    .offset(y: 4)

                // Folded metallic jaw
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: tint.pinPalette.metalFinish == .brushedTitanium
                                ? [Color(white: 0.28), Color(white: 0.14), Color(white: 0.08)]
                                : [metal.light, metal.mid, metal.dark],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        Capsule()
                            .fill(Color.white.opacity(0.35))
                            .frame(width: 12, height: 1)
                            .offset(y: -2)
                    )
                    .frame(width: 16, height: 9.5)
                    .offset(y: 12.5)
                    .shadow(color: Color.black.opacity(dark ? 0.36 : 0.18), radius: 1.4, y: 1.2)
            }

        case .bulldogClip:
            ZStack(alignment: .top) {
                // Flat stamped top paddle with finger hole
                ZStack {
                    Capsule()
                        .fill(LinearGradient(colors: [metal.light, metal.mid, metal.dark], startPoint: .top, endPoint: .bottom))
                        .frame(width: 12, height: 12)
                    Circle()
                        .fill(dark ? Color(white: 0.16) : Color(white: 0.92))
                        .frame(width: 4.2, height: 4.2)
                        .offset(y: -1.5)
                }
                .offset(y: 4.5)

                // Wide flat clamp jaw
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(LinearGradient(colors: [metal.light, metal.mid, metal.dark], startPoint: .top, endPoint: .bottom))
                    .frame(width: 20, height: 8.5)
                    .overlay(Capsule().fill(Color.white.opacity(0.35)).frame(width: 14, height: 1).offset(y: 0.5))
                    .offset(y: 13.5)
                    .shadow(color: Color.black.opacity(dark ? 0.36 : 0.18), radius: 1.3, y: 1.1)
            }

        case .safetyPin:
            ZStack {
                Capsule()
                    .fill(LinearGradient(colors: [metal.light, metal.mid], startPoint: .top, endPoint: .bottom))
                    .frame(width: 18, height: 1.6)
                    .offset(y: 2.2)
                Capsule()
                    .fill(LinearGradient(colors: [Color.white, metal.light], startPoint: .top, endPoint: .bottom))
                    .frame(width: 17, height: 1.4)
                    .offset(y: -1.6)
                Circle()
                    .stroke(metal.mid, lineWidth: 1.5)
                    .frame(width: 5.5, height: 5.5)
                    .offset(x: -9.5, y: 0.3)
                Capsule()
                    .fill(LinearGradient(colors: [metal.light, metal.dark], startPoint: .top, endPoint: .bottom))
                    .frame(width: 7, height: 5.5)
                    .offset(x: 8.5, y: 0.3)
            }
            .rotationEffect(.degrees(-12))
            .offset(y: -0.5)

        case .cornerTape:
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 1.2, style: .continuous)
                    .fill(Color.white.opacity(dark ? 0.36 : 0.72))
                    .overlay(RoundedRectangle(cornerRadius: 1.2).stroke(Color.white.opacity(0.75), lineWidth: 0.5))
                    .frame(width: 13, height: 5.5)
                    .rotationEffect(.degrees(-38))
                RoundedRectangle(cornerRadius: 1.2, style: .continuous)
                    .fill(Color.white.opacity(dark ? 0.36 : 0.72))
                    .overlay(RoundedRectangle(cornerRadius: 1.2).stroke(Color.white.opacity(0.75), lineWidth: 0.5))
                    .frame(width: 13, height: 5.5)
                    .rotationEffect(.degrees(38))
            }
            .offset(y: 1.5)
        }
    }
}

private struct InspectorPaperStyleTile: View {
    let style: PaperStyle
    let tint: NoteTint
    let seed: UInt64
    let isSelected: Bool
    let isHovered: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = (colorScheme == .dark)
        let stock = tint.paperStock(for: colorScheme)
        let cornerRadius: CGFloat = 5
        let cardShape = PaperCardShape(style: style, cornerRadius: cornerRadius, seed: seed)
        let clipStyle = FillStyle(eoFill: cardShape.usesEvenOddFill)

        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        isSelected
                            ? Color.accentColor.opacity(dark ? 0.22 : 0.12)
                            : Color.primary.opacity(isHovered ? (dark ? 0.11 : 0.065) : (dark ? 0.06 : 0.035))
                    )

                ZStack {
                    if style == .stacked {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(stock.bottomShade)
                            .overlay(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .stroke(stock.cutEdgeShade.opacity(0.6), lineWidth: 0.5)
                            )
                            .frame(width: 42, height: 28)
                            .rotationEffect(.degrees(3.5))
                            .offset(x: 1.8, y: 1.6)
                    } else if style == .collage {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(dark ? Color(white: 0.26) : Color(red: 0.94, green: 0.91, blue: 0.86))
                            .overlay(
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .stroke(stock.cutEdgeShade.opacity(0.6), lineWidth: 0.5)
                            )
                            .frame(width: 42, height: 28)
                            .rotationEffect(.degrees(-4.0))
                            .offset(x: -1.8, y: 1.6)
                    }

                    PaperSurfaceView(
                        tint: tint,
                        cornerRadius: cornerRadius,
                        paperStyle: style,
                        shapeSeed: seed,
                        showsPinDimple: false
                    )
                    .frame(width: 42, height: 28)
                    .clipShape(cardShape, style: clipStyle)
                    .shadow(color: Color.black.opacity(dark ? 0.38 : 0.14), radius: 2.0, x: 0.5, y: 1.2)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(
                        isSelected
                            ? Color.accentColor
                            : Color.primary.opacity(isHovered ? 0.22 : 0.10),
                        lineWidth: isSelected ? 1.6 : 0.75
                    )
            )
            .scaleEffect(isHovered ? 1.03 : 1.0)
        }
        .buttonStyle(.plain)
        .help(style.displayName)
        .accessibilityLabel(style.displayName)
    }
}

private struct InspectorPatternTile: View {
    let pattern: PaperPattern
    let tint: NoteTint
    let isSelected: Bool
    let isHovered: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = (colorScheme == .dark)
        let stock = tint.paperStock(for: colorScheme)
        let ruleColor = tint.ruleInkColor(for: colorScheme).opacity(dark ? 2.2 : 1.9)
        let marginColor = tint.marginRuleColor(for: colorScheme).opacity(dark ? 2.0 : 1.7)
        let dotColor = tint.dotInkColor(for: colorScheme).opacity(dark ? 2.0 : 1.7)

        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [stock.topLight, stock.bottomShade],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                Canvas { context, size in
                    switch pattern {
                    case .plain:
                        break

                    case .lined:
                        var p = Path()
                        for row in 1...4 {
                            let y = floor(CGFloat(row) * (size.height / 5.0)) + 0.5
                            p.move(to: CGPoint(x: 4, y: y))
                            p.addLine(to: CGPoint(x: size.width - 4, y: y))
                        }
                        context.stroke(p, with: .color(ruleColor), lineWidth: 0.75)
                        var m = Path()
                        m.move(to: CGPoint(x: 7.5, y: 3))
                        m.addLine(to: CGPoint(x: 7.5, y: size.height - 3))
                        context.stroke(m, with: .color(marginColor), lineWidth: 0.75)

                    case .dotted:
                        for row in 1...4 {
                            for col in 1...4 {
                                let x = CGFloat(col) * (size.width / 5.0)
                                let y = CGFloat(row) * (size.height / 5.0)
                                context.fill(
                                    Path(ellipseIn: CGRect(x: x - 0.85, y: y - 0.85, width: 1.7, height: 1.7)),
                                    with: .color(dotColor)
                                )
                            }
                        }

                    case .grid:
                        var p = Path()
                        for i in 1...4 {
                            let x = floor(CGFloat(i) * (size.width / 5.0)) + 0.5
                            let y = floor(CGFloat(i) * (size.height / 5.0)) + 0.5
                            p.move(to: CGPoint(x: x, y: 3))
                            p.addLine(to: CGPoint(x: x, y: size.height - 3))
                            p.move(to: CGPoint(x: 3, y: y))
                            p.addLine(to: CGPoint(x: size.width - 3, y: y))
                        }
                        context.stroke(p, with: .color(ruleColor), lineWidth: 0.65)

                    case .cornell:
                        var rules = Path()
                        for row in 2...4 {
                            let y = floor(CGFloat(row) * (size.height / 5.0)) + 0.5
                            rules.move(to: CGPoint(x: 4, y: y))
                            rules.addLine(to: CGPoint(x: size.width - 4, y: y))
                        }
                        context.stroke(rules, with: .color(ruleColor), lineWidth: 0.7)
                        var accent = Path()
                        let hy = floor(size.height * 0.28) + 0.5
                        accent.move(to: CGPoint(x: 4, y: hy))
                        accent.addLine(to: CGPoint(x: size.width - 4, y: hy))
                        accent.move(to: CGPoint(x: 10.5, y: hy))
                        accent.addLine(to: CGPoint(x: 10.5, y: size.height - 3))
                        context.stroke(accent, with: .color(marginColor), lineWidth: 0.8)

                    case .checklist:
                        var rules = Path()
                        for row in 1...4 {
                            let y = floor(CGFloat(row) * (size.height / 5.0)) + 0.5
                            rules.move(to: CGPoint(x: 4, y: y))
                            rules.addLine(to: CGPoint(x: size.width - 4, y: y))
                        }
                        context.stroke(rules, with: .color(ruleColor), lineWidth: 0.7)
                        var cols = Path()
                        cols.move(to: CGPoint(x: 7.5, y: 3))
                        cols.addLine(to: CGPoint(x: 7.5, y: size.height - 3))
                        cols.move(to: CGPoint(x: size.width - 8.5, y: 3))
                        cols.addLine(to: CGPoint(x: size.width - 8.5, y: size.height - 3))
                        context.stroke(cols, with: .color(marginColor), lineWidth: 0.75)

                    case .crosshair:
                        var p = Path()
                        for row in 1...3 {
                            for col in 1...3 {
                                let x = floor(CGFloat(col) * (size.width / 4.0)) + 0.5
                                let y = floor(CGFloat(row) * (size.height / 4.0)) + 0.5
                                p.move(to: CGPoint(x: x - 1.8, y: y))
                                p.addLine(to: CGPoint(x: x + 1.8, y: y))
                                p.move(to: CGPoint(x: x, y: y - 1.8))
                                p.addLine(to: CGPoint(x: x, y: y + 1.8))
                            }
                        }
                        context.stroke(p, with: .color(dotColor), lineWidth: 0.7)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 31)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(
                        isSelected
                            ? Color.accentColor
                            : (dark ? Color.white.opacity(isHovered ? 0.28 : 0.14) : stock.cutEdgeShade.opacity(isHovered ? 0.95 : 0.65)),
                        lineWidth: isSelected ? 1.6 : 0.75
                    )
            )
            .scaleEffect(isHovered ? 1.05 : 1.0)
        }
        .buttonStyle(.plain)
        .help(pattern.displayName)
        .accessibilityLabel(pattern.displayName)
    }
}

private struct InspectorFontTile: View {
    let fontStyle: NoteFontStyle
    let isSelected: Bool
    let isHovered: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = (colorScheme == .dark)

        Button(action: action) {
            Text("Aa字")
                .font(fontStyle.swiftUIFont(size: 13.5, weight: .medium))
                .foregroundStyle(isSelected ? Color.accentColor : Color.primary.opacity(0.86))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity)
                .frame(height: 31)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(
                            isSelected
                                ? Color.accentColor.opacity(dark ? 0.22 : 0.12)
                                : Color.primary.opacity(isHovered ? (dark ? 0.11 : 0.065) : (dark ? 0.06 : 0.035))
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(
                            isSelected
                                ? Color.accentColor
                                : Color.primary.opacity(isHovered ? 0.22 : 0.10),
                            lineWidth: isSelected ? 1.6 : 0.75
                        )
                )
                .scaleEffect(isHovered ? 1.04 : 1.0)
        }
        .buttonStyle(.plain)
        .help(fontStyle.displayName)
        .accessibilityLabel(fontStyle.displayName)
    }
}

private struct InspectorActionButton: View {
    let title: String
    let systemImage: String
    let isDestructive: Bool
    let helpText: String
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = (colorScheme == .dark)

        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: systemImage)
                    .font(.system(size: 12.5, weight: .medium))
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(
                isDestructive
                    ? (isHovered ? Color.red : Color.red.opacity(0.82))
                    : (isHovered ? Color.primary : Color.primary.opacity(0.82))
            )
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        isDestructive && isHovered
                            ? Color.red.opacity(dark ? 0.18 : 0.10)
                            : Color.primary.opacity(isHovered ? (dark ? 0.12 : 0.075) : (dark ? 0.06 : 0.038))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(
                        isDestructive && isHovered
                            ? Color.red.opacity(0.32)
                            : Color.primary.opacity(isHovered ? 0.16 : 0.07),
                        lineWidth: 0.6
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
        .help(helpText)
        .accessibilityLabel(helpText)
    }
}
