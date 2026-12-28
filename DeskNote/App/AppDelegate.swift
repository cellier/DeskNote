import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var store: NoteStore!
    private var windowManager: StickyNoteWindowManager!
    private var hotKeyManager: GlobalHotKeyManager?

    private var globalClickMonitor: Any?
    private var lastClosedByStatusButtonAt: Date?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        setupMainMenu()

        store = NoteStore()
        windowManager = StickyNoteWindowManager(store: store)

        setupStatusItem()
        setupPopover()
        setupGlobalHotKey()

        if store.notes.isEmpty {
            _ = windowManager.createAndOpenNewNote()
        } else {
            windowManager.restorePinnedWindows()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            if store.pinnedNotes.isEmpty {
                showPopover()
            } else {
                windowManager.restorePinnedWindows()
                NSApp.activate(ignoringOtherApps: true)
            }
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        removeGlobalClickMonitor()
        hotKeyManager?.unregister()
        store.flushSave()
    }

    // MARK: - Standard Main Menu (Restores ⌘C, ⌘V, ⌘X, ⌘A, ⌘Z, ⇧⌘Z in .accessory apps)

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // App menu
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "DeskNote")
        appMenu.addItem(
            withTitle: "Quit DeskNote",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // File menu
        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: "File")
        let newNoteItem = NSMenuItem(
            title: "New Note",
            action: #selector(newNoteFromMenu(_:)),
            keyEquivalent: "n"
        )
        newNoteItem.target = self
        fileMenu.addItem(newNoteItem)
        fileMenu.addItem(
            withTitle: "Close",
            action: #selector(NSWindow.performClose(_:)),
            keyEquivalent: "w"
        )
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        // Edit menu
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        let pastePlainItem = NSMenuItem(
            title: "Paste and Match Style",
            action: #selector(NSTextView.pasteAsPlainText(_:)),
            keyEquivalent: "v"
        )
        pastePlainItem.keyEquivalentModifierMask = [.command, .option, .shift]
        editMenu.addItem(pastePlainItem)
        editMenu.addItem(withTitle: "Delete", action: #selector(NSText.delete(_:)), keyEquivalent: "")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }

    @objc private func newNoteFromMenu(_ sender: Any?) {
        closePopover()
        _ = windowManager.createAndOpenNewNote()
    }

    // MARK: - Status Bar & Popover

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let symbolConfig = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
            let image = NSImage(systemSymbolName: "note.text", accessibilityDescription: "DeskNote")?
                .withSymbolConfiguration(symbolConfig)
            image?.isTemplate = true
            button.image = image
            button.imagePosition = .imageOnly
            button.toolTip = "DeskNote"
            button.action = #selector(togglePopover(_:))
            button.target = self
        }
        statusItem = item
    }

    private func setupPopover() {
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self

        let rootView = StatusBarPopoverView(
            store: store,
            onCreateNote: { [weak self] in
                self?.closePopover()
                _ = self?.windowManager.createAndOpenNewNote()
            },
            onSelectNote: { [weak self] id in
                self?.closePopover()
                self?.windowManager.openOrFocusNote(id: id, autoFocus: true)
            },
            onTogglePin: { [weak self] note in
                if note.isPinned {
                    self?.windowManager.hideNote(id: note.id)
                } else {
                    self?.windowManager.openOrFocusNote(id: note.id, autoFocus: false)
                }
            },
            onDeleteNote: { [weak self] id in
                self?.windowManager.deleteNote(id: id)
            },
            onHideAll: { [weak self] in
                self?.windowManager.hideAll()
            },
            onQuit: {
                NSApp.terminate(nil)
            }
        )

        let hostingController = NSHostingController(rootView: rootView)
        hostingController.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hostingController
        self.popover = popover
    }

    private func setupGlobalHotKey() {
        let manager = GlobalHotKeyManager { [weak self] in
            self?.closePopover()
            _ = self?.windowManager.createAndOpenNewNote()
        }
        manager.registerNewNoteShortcut()
        hotKeyManager = manager
    }

    @objc private func togglePopover(_ sender: Any?) {
        guard let popover else { return }

        if popover.isShown {
            popover.performClose(sender)
            return
        }

        // Prevent transient-dismiss on mouseDown from immediately reopening on mouseUp.
        if let closedAt = lastClosedByStatusButtonAt, Date().timeIntervalSince(closedAt) < 0.25 {
            lastClosedByStatusButtonAt = nil
            return
        }
        lastClosedByStatusButtonAt = nil

        showPopover()
    }

    private func showPopover() {
        guard let button = statusItem?.button, let popover, !popover.isShown else { return }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    private func closePopover() {
        popover?.performClose(nil)
    }

    // MARK: - NSPopoverDelegate

    func popoverDidShow(_ notification: Notification) {
        installGlobalClickMonitor()
    }

    func popoverDidClose(_ notification: Notification) {
        removeGlobalClickMonitor()

        // Track if the popover was dismissed by clicking the status bar button itself.
        if let buttonWindow = statusItem?.button?.window,
           buttonWindow.frame.contains(NSEvent.mouseLocation) {
            lastClosedByStatusButtonAt = Date()
        } else {
            lastClosedByStatusButtonAt = nil
        }
    }

    private func installGlobalClickMonitor() {
        removeGlobalClickMonitor()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let popover = self.popover, popover.isShown else { return }

                // Do not prematurely dismiss the popover if an NSMenu (e.g. overflow `...` menu) is tracking
                // or if the click actually landed inside our popover / status button window.
                let mouseLocation = NSEvent.mouseLocation
                let hasActivePopupMenu = NSApp.windows.contains {
                    $0.isVisible && $0.level.rawValue >= NSWindow.Level.popUpMenu.rawValue
                }
                if hasActivePopupMenu {
                    return
                }
                if let popoverWindow = popover.contentViewController?.view.window,
                   popoverWindow.frame.contains(mouseLocation) {
                    return
                }
                if let buttonWindow = self.statusItem?.button?.window,
                   buttonWindow.frame.contains(mouseLocation) {
                    return
                }

                popover.performClose(nil)
            }
        }
    }

    private func removeGlobalClickMonitor() {
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
    }
}
