import ServiceManagement
import SwiftUI

struct StatusBarPopoverView: View {
    let store: NoteStore
    let onCreateNote: () -> Void
    let onSelectNote: (UUID) -> Void
    let onTogglePin: (Note) -> Void
    let onDeleteNote: (UUID) -> Void
    let onHideAll: () -> Void
    let onQuit: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var confirmingDeleteID: UUID?
    @State private var showAllNotes = false
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    private let popoverWidth: CGFloat = 436
    private let initialVisibleLimit = 12
    private let columnSpacing: CGFloat = 18
    private let rowSpacing: CGFloat = 16
    private let maxGalleryHeight: CGFloat = 472

    private var gridColumns: [GridItem] {
        [
            GridItem(.flexible(), spacing: columnSpacing, alignment: .top),
            GridItem(.flexible(), spacing: columnSpacing, alignment: .top)
        ]
    }

    private var sortedNotes: [Note] {
        store.sortedNotes
    }

    private var visibleNotes: [Note] {
        if showAllNotes || sortedNotes.count <= initialVisibleLimit {
            return sortedNotes
        }
        return Array(sortedNotes.prefix(initialVisibleLimit))
    }

    private var hasMoreNotes: Bool {
        !showAllNotes && sortedNotes.count > initialVisibleLimit
    }

    private var hiddenNoteCount: Int {
        max(0, sortedNotes.count - visibleNotes.count)
    }

    private var computedGalleryHeight: CGFloat {
        guard !visibleNotes.isEmpty else { return 0 }
        let rowCount = Int(ceil(Double(visibleNotes.count) / 2.0))
        let rowHeight = NoteRowView.cardHeight + NoteRowView.topFastenerHeadroom
        let rowsTotal = CGFloat(rowCount) * rowHeight
        let gapsTotal = CGFloat(max(0, rowCount - 1)) * rowSpacing
        let showMoreHeight: CGFloat = hasMoreNotes ? (rowSpacing + 34) : 0
        let verticalPadding: CGFloat = 28
        return min(rowsTotal + gapsTotal + showMoreHeight + verticalPadding, maxGalleryHeight)
    }

    var body: some View {
        ZStack {
            ArchitecturalBoardBackdrop()
                .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 0) {
                if sortedNotes.isEmpty {
                    emptyState
                        .padding(16)
                } else {
                    topBar
                        .padding(.horizontal, 16)
                        .padding(.top, 14)
                        .padding(.bottom, 8)

                    galleryBoard
                }
            }
        }
        .frame(width: popoverWidth)
        .onAppear {
            launchAtLogin = SMAppService.mainApp.status == .enabled
            confirmingDeleteID = nil
            showAllNotes = false
        }
    }

    private var topBar: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                LiquidGlassNewNoteButton(action: onCreateNote)
                overflowMenu
            }
        }
    }

    private var overflowMenu: some View {
        Menu {
            if !store.pinnedNotes.isEmpty {
                Button {
                    onHideAll()
                } label: {
                    Label("Hide all", systemImage: "eye.slash")
                }
                Divider()
            }

            Toggle("Launch at login", isOn: Binding(
                get: { launchAtLogin },
                set: { newValue in
                    setLaunchAtLogin(newValue)
                }
            ))

            Divider()

            Button("Quit DeskNote") {
                onQuit()
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.primary.opacity(0.78))
                .frame(width: 30, height: 30)
                .contentShape(Circle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 30, height: 30)
        .glassEffect(.regular.interactive(), in: .circle)
        .help("More options")
    }

    private var galleryBoard: some View {
        ScrollView {
            VStack(spacing: rowSpacing) {
                LazyVGrid(columns: gridColumns, spacing: rowSpacing) {
                    ForEach(visibleNotes) { note in
                        NoteRowView(
                            note: note,
                            isConfirmingDelete: confirmingDeleteID == note.id,
                            onSelect: {
                                confirmingDeleteID = nil
                                onSelectNote(note.id)
                            },
                            onTogglePin: {
                                confirmingDeleteID = nil
                                onTogglePin(note)
                            },
                            onRequestDelete: {
                                confirmingDeleteID = note.id
                            },
                            onConfirmDelete: {
                                confirmingDeleteID = nil
                                onDeleteNote(note.id)
                            },
                            onCancelDelete: {
                                if confirmingDeleteID == note.id {
                                    confirmingDeleteID = nil
                                }
                            }
                        )
                    }
                }

                if hasMoreNotes {
                    ShowMoreGalleryButton(hiddenCount: hiddenNoteCount) {
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.80)) {
                            showAllNotes = true
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 18)
        }
        .frame(height: computedGalleryHeight)
        .scrollIndicators(.automatic)
    }

    private var emptyState: some View {
        GlassEffectContainer(spacing: 8) {
            ZStack(alignment: .topTrailing) {
                VStack(spacing: 14) {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(.secondary.opacity(0.65))
                        .padding(.top, 26)

                    Text("No notes yet")
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 4)

                    LiquidGlassNewNoteButton(action: onCreateNote)
                        .frame(maxWidth: 220)
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, 14)

                overflowMenu
            }
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = SMAppService.mainApp.status == .enabled
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

// MARK: - Subtle Architectural Grid Board Canvas

private struct ArchitecturalBoardBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = (colorScheme == .dark)

        Canvas { context, size in
            let spacing: CGFloat = 28
            let lineColor = dark
                ? Color.white.opacity(0.038)
                : Color.black.opacity(0.042)

            var path = Path()
            var x: CGFloat = spacing
            while x < size.width {
                let px = floor(x) + 0.5
                path.move(to: CGPoint(x: px, y: 0))
                path.addLine(to: CGPoint(x: px, y: size.height))
                x += spacing
            }

            var y: CGFloat = spacing
            while y < size.height {
                let py = floor(y) + 0.5
                path.move(to: CGPoint(x: 0, y: py))
                path.addLine(to: CGPoint(x: size.width, y: py))
                y += spacing
            }

            context.stroke(path, with: .color(lineColor), lineWidth: 0.5)
        }
    }
}

// MARK: - Liquid Glass Controls

private struct LiquidGlassNewNoteButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .semibold))
                Text("New note")
                    .font(.system(size: 13, weight: .medium))
            }
            .foregroundStyle(Color.white)
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(Color.accentColor).interactive(), in: .capsule)
        .help("Create a new desktop note (⌥⌘N)")
    }
}

private struct ShowMoreGalleryButton: View {
    let hiddenCount: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 10.5, weight: .semibold))
                Text("Show \(hiddenCount) more")
                    .font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .frame(height: 30)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
    }
}
