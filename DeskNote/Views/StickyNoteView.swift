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

    @State private var isHoveringPaper = false
    @State private var isConfirmingDelete = false
    @State private var isHoveringDockedTab = false
    @State private var isHoveringPageCurl = false
    @State private var editorScrollOffset: CGFloat = 0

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
            }
        }
        .onExitCommand {
            if isConfirmingDelete {
                isConfirmingDelete = false
            }
        }
    }

    // MARK: - Physical Rounded Paper Card + Protruding 3D Push-Pin + Page Curl

    private func physicalPaperNoteView(for note: Note) -> some View {
        let cardShape = RoundedRectangle(cornerRadius: PaperCanvasMetrics.paperCornerRadius, style: .continuous)
        let isDragging = interactionState.isDragging
        // While picked up / dragged, physically pull the push-pin into its full unpinned/lifted 3D state
        let effectivePinnedOnTop = note.isAlwaysOnTop && !isDragging
        let clampedTilt = max(-1.8, min(1.8, interactionState.dragTiltDegrees))

        return ZStack(alignment: .top) {
            // 1. Inset physical stationery card with photographic shadows in transparent outer margins
            ZStack(alignment: .top) {
                PaperPatternView(
                    tint: note.tint,
                    pattern: note.paperPattern,
                    topOffset: paperTopMargin + 8,
                    clipTop: paperTopMargin,
                    scrollOffset: editorScrollOffset,
                    cornerRadius: PaperCanvasMetrics.paperCornerRadius,
                    showsPinDimple: true,
                    isPinnedOnTop: effectivePinnedOnTop
                )
                .equatable()

                VStack(spacing: 0) {
                    // Unobstructed drag-friendly stationery header; floats pixel-identical 24×24pt Liquid Glass controls on hover
                    paperHoverControlsBar(for: note)
                        .frame(height: paperTopMargin)

                    StickyMarkdownEditor(
                        text: note.content,
                        shouldFocusOnAppear: shouldFocusOnAppear,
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
                }

                // Bottom-right physical dog-ear page curl to tear off a fresh new note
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
            .clipShape(cardShape)
            .background {
                PhysicalPaperShadowView(
                    tint: note.tint,
                    isPinnedOnTop: effectivePinnedOnTop,
                    isDragging: isDragging,
                    cornerRadius: PaperCanvasMetrics.paperCornerRadius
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
                // Intentionally never clear `isConfirmingDelete` on hover exit so inline confirmation stays stable.
            }
            .padding(.top, PaperCanvasMetrics.topInset)
            .padding(.leading, PaperCanvasMetrics.sideInset)
            .padding(.trailing, PaperCanvasMetrics.sideInset)
            .padding(.bottom, PaperCanvasMetrics.bottomInset)

            // 2. Protruding SceneKit PBR 3D Push-Pin straddling ABOVE the paper's top cut edge
            PushPinView(
                isPinnedOnTop: effectivePinnedOnTop,
                tint: note.tint,
                isDraggingNote: isDragging,
                onToggleAlwaysOnTop: onToggleAlwaysOnTop
            )
            .equatable()
        }
        // Physical pick-up & put-down drag animation; anchored near top-third (y = 0.25) so scaling up
        // preserves >= 7pt transparent headroom above the lifted 3D push-pin crown with zero top clipping.
        .scaleEffect(isDragging ? 1.028 : 1.0, anchor: UnitPoint(x: 0.5, y: 0.25))
        .rotationEffect(.degrees(isDragging ? clampedTilt : 0.0), anchor: UnitPoint(x: 0.5, y: 0.18))
        .animation(.spring(response: 0.26, dampingFraction: 0.70), value: isDragging)
        .animation(.interactiveSpring(response: 0.16, dampingFraction: 0.80), value: clampedTilt)
    }

    // MARK: - Pixel-Identical 24×24pt Top-Right Liquid Glass Controls

    private func paperHoverControlsBar(for note: Note) -> some View {
        HStack(spacing: 0) {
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
                    } else {
                        // Standard SwiftUI Button popping a native NSMenu guarantees 100% pixel-identical
                        // 24×24pt Liquid Glass circle geometry matching the adjacent × button.
                        Button {
                            AppearanceMenuPresenter.present(
                                for: note,
                                onChangeTint: onChangeTint,
                                onChangePattern: { pattern in
                                    store.updatePaperPattern(id: noteID, pattern: pattern)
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
            .opacity(isHoveringPaper || isConfirmingDelete ? 1 : 0)
            .allowsHitTesting(isHoveringPaper || isConfirmingDelete)
        }
    }

    // MARK: - Sleek Half-Tucked Stationery Bookmark Edge Tab (Docked Mode)

    private func dockedBookmarkTabView(for note: Note, edge: DockedEdge) -> some View {
        let shape = bookmarkShape(for: edge)
        let stock = note.tint.paperStock(for: colorScheme)
        let dark = (colorScheme == .dark)
        let accentRibbon = note.tint.bookmarkAccentColor(for: colorScheme)

        return ZStack {
            // 1. Tactile archival paper stock flush against the screen bezel
            LinearGradient(
                colors: [stock.topLight, stock.bodyMid, stock.bottomShade],
                startPoint: edge == .right ? .leading : (edge == .left ? .trailing : .bottom),
                endPoint: edge == .right ? .trailing : (edge == .left ? .leading : .top)
            )

            // 2. Subtle Retina laid-cotton fiber grain
            if let grainImage = PaperGrainCache.tileImage {
                Image(decorative: grainImage, scale: 2.0)
                    .resizable(resizingMode: .tile)
                    .blendMode(dark ? .softLight : .multiply)
                    .opacity(dark ? 0.14 : 0.095)
            }

            // 3. Whisper screen-bezel fold shadow giving depth where the bookmark tucks off-screen
            bookmarkBezelFoldShade(for: edge, dark: dark)

            // 4. Delicate stationery bookmark ribbon thread near the desktop-facing edge
            bookmarkRibbonAccent(for: edge, color: accentRibbon)

            // 5. Razor-fine 0.5pt cut-edge catchlight along the exposed paper rim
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

// MARK: - Bottom-Right Physical Dog-Ear Page Curl Tear-Off Control

private struct PageCurlTearOffCorner: View {
    let tint: NoteTint
    @Binding var isHovered: Bool
    let onTearOffNewNote: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let stock = tint.paperStock(for: colorScheme)
        let dark = (colorScheme == .dark)
        let curlSize: CGFloat = isHovered ? 28 : 0.01

        Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            withAnimation(.spring(response: 0.22, dampingFraction: 0.75)) {
                isHovered = false
            }
            onTearOffNewNote()
        } label: {
            ZStack(alignment: .bottomTrailing) {
                // Invisible 36×36pt hover trigger corner
                Color.clear
                    .frame(width: 36, height: 36)

                if isHovered {
                    ZStack(alignment: .bottomTrailing) {
                        // 1. Shaded recessed nook revealed under the peeled paper corner
                        PageCurlUnderneathShape()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        dark ? Color.black.opacity(0.45) : stock.cutEdgeShade.opacity(0.42),
                                        dark ? Color.black.opacity(0.28) : stock.bottomShade.opacity(0.95)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: curlSize, height: curlSize)

                        // 2. Whisper-subtle `+` icon nestled cleanly inside the 16pt rounded peeled nook
                        Image(systemName: "plus")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(dark ? Color.white.opacity(0.62) : Color.black.opacity(0.46))
                            .offset(x: -7.5, y: -7.5)

                        // 3. Soft directional fold shadow cast by the curled flap onto the paper
                        PageCurlFlapShape()
                            .fill(Color.black.opacity(dark ? 0.44 : 0.20))
                            .frame(width: curlSize, height: curlSize)
                            .offset(x: -1.8, y: -1.8)
                            .blur(radius: 2.4)

                        // 4. Curved curled paper-backside triangular flap
                        PageCurlFlapShape()
                            .fill(
                                LinearGradient(
                                    stops: [
                                        .init(color: stock.bottomShade, location: 0.0),
                                        .init(color: stock.cutEdgeHighlight, location: 0.46),
                                        .init(color: stock.topLight, location: 0.72),
                                        .init(color: stock.cutEdgeShade.opacity(dark ? 0.9 : 0.72), location: 1.0)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .overlay(
                                PageCurlFlapShape()
                                    .stroke(
                                        stock.cutEdgeHighlight.opacity(dark ? 0.34 : 0.85),
                                        lineWidth: 0.5
                                    )
                            )
                            .frame(width: curlSize, height: curlSize)
                    }
                    .transition(.opacity)
                }
            }
            .frame(width: 36, height: 36, alignment: .bottomTrailing)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
                isHovered = hovering
            }
        }
        .pointerStyle(.link)
        .help("Tear off new note")
        .accessibilityLabel("Tear off new note")
    }
}

/// Curled triangular paper flap peeling up-left from the bottom-right corner with a natural curved fold crease.
private struct PageCurlFlapShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        // Fold starts at top-right (maxX, minY) and curves down-left to bottom-left (minX, maxY),
        // with the curled paper tip resting softly toward top-left (minX + 1.5, minY + 1.5).
        path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + 1.5, y: rect.minY + 1.5),
            control: CGPoint(x: rect.midX + 1.0, y: rect.minY + 3.2)
        )
        path.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.maxY),
            control: CGPoint(x: rect.minX + 3.2, y: rect.midY + 1.0)
        )
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.midX + 1.5, y: rect.midY + 1.5)
        )
        path.closeSubpath()
        return path
    }
}

/// Shaded corner nook exposed beneath the curled paper flap.
private struct PageCurlUnderneathShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.midX + 1.5, y: rect.midY + 1.5)
        )
        path.closeSubpath()
        return path
    }
}

// MARK: - Native AppKit Appearance NSMenu Presenter (with Crisp Circular Color Swatches)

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
        onChangeTint: @escaping (NoteTint) -> Void,
        onChangePattern: @escaping (PaperPattern) -> Void,
        onCreateNew: @escaping () -> Void,
        onRequestDelete: @escaping () -> Void
    ) {
        activeTargets.removeAll()
        let menu = NSMenu(title: "")
        menu.autoenablesItems = false

        // 1. Color submenu (12 curated archival stationery tones with crisp swatch dots)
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

        // 2. Paper submenu (7 archival stationery styles with SF Symbols)
        let paperParent = NSMenuItem(title: "Paper", action: nil, keyEquivalent: "")
        let paperSubmenu = NSMenu(title: "Paper")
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

        menu.addItem(.separator())

        // 3. New note
        let newTarget = MenuClosureTarget { onCreateNew() }
        activeTargets.append(newTarget)
        let newItem = NSMenuItem(title: "New note", action: #selector(MenuClosureTarget.invoke(_:)), keyEquivalent: "")
        newItem.target = newTarget
        menu.addItem(newItem)

        // 4. Delete note (triggers stable inline Liquid Glass confirmation bar)
        let deleteTarget = MenuClosureTarget { onRequestDelete() }
        activeTargets.append(deleteTarget)
        let deleteItem = NSMenuItem(title: "Delete note", action: #selector(MenuClosureTarget.invoke(_:)), keyEquivalent: "")
        deleteItem.target = deleteTarget
        menu.addItem(deleteItem)

        // Anchor directly beneath the clicked `...` button in the current note panel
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
