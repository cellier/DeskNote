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

    @State private var confirmingDeleteID: UUID?
    @State private var showAllNotes = false
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    private let initialVisibleLimit = 8
    private let cardSpacing: CGFloat = 8
    private let maxListHeight: CGFloat = 420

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

    private var computedListHeight: CGFloat {
        guard !visibleNotes.isEmpty else { return 0 }
        let cardsTotal = visibleNotes.reduce(CGFloat(0)) { partial, note in
            partial + NoteCardFormatter.estimatedCardHeight(for: note)
        }
        let gapsTotal = CGFloat(max(0, visibleNotes.count - 1)) * cardSpacing
        let showMoreHeight: CGFloat = hasMoreNotes ? (cardSpacing + 30) : 0
        let shadowPadding: CGFloat = 8
        return min(cardsTotal + gapsTotal + showMoreHeight + shadowPadding, maxListHeight)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if sortedNotes.isEmpty {
                emptyState
            } else {
                topBar
                noteList
            }
        }
        .padding(14)
        .frame(width: 324)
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
                Button("Hide all") {
                    onHideAll()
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

    private var noteList: some View {
        ScrollView {
            LazyVStack(spacing: cardSpacing) {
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

                if hasMoreNotes {
                    ShowMoreRowButton {
                        showAllNotes = true
                    }
                }
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 3)
        }
        .frame(height: computedListHeight)
        .scrollIndicators(.automatic)
    }

    private var emptyState: some View {
        GlassEffectContainer(spacing: 8) {
            ZStack(alignment: .topTrailing) {
                VStack(spacing: 14) {
                    Text("No notes yet")
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(.secondary)
                        .padding(.top, 28)
                        .padding(.bottom, 6)

                    LiquidGlassNewNoteButton(action: onCreateNote)
                }
                .frame(maxWidth: .infinity)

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

private struct ShowMoreRowButton: View {
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Text("Show more")
                .font(.system(size: 12.5, weight: .regular))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .frame(height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isHovering ? hoverFill : Color.clear)
                )
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovering = hovering
            }
        }
    }

    private var hoverFill: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.09)
            : Color.black.opacity(0.06)
    }
}
