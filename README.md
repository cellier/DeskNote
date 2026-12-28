# Paperie

Paperie is a native macOS menu-bar sticky notes app built with SwiftUI, AppKit, SceneKit Metal PBR, and macOS 26/27 Liquid Glass. Notes live directly on the desktop as tactile archival stationery cards and stay in sync in real time with a bundled local Model Context Protocol (MCP) server so local AI agents can read, create, edit, style, and manage your notes.

## Features

- **Tactile Archival Stationery Cards**
  - `16pt` continuous rounded corners with photographic contact shadows and subtle cut-edge highlights.
  - **12 curated archival paper colors** tuned for both Light and Dark appearances: `Ivory` (`neutral`), `Manila` (`warm`), `Buttercup` (`butter`), `Apricot` (`apricot`), `Terracotta` (`terracotta`), `Blush` (`blush`), `Lavender` (`lavender`), `Airmail Blue` (`sky`), `Slate Indigo` (`cobalt`), `Vintage Mint` (`mint`), `Sage` (`sage`), and `Warm Stone` (`sand`).
  - **7 scroll-locked paper patterns** aligned 1:1 with the text baseline: `Plain`, `Lined`, `Dotted`, `Grid`, `Cornell`, `Ledger` (`checklist`), and `Crosshair`.

- **Interactive SceneKit PBR 3D Push-Pin**
  - Protruding 3D lathe-turned brass, titanium, and lacquer push-pins harmonized to each paper color.
  - Click the push-pin to toggle Always-on-Top (`.floating` ↔ `.normal`).
  - Automatically lifts into its unpinned 3D state with exposed steel needle while dragging a note, and stays scoped to the current desktop Space.

- **Direct Dragging, Resizing, and Tear-Off**
  - Wide top header strip and left/right/bottom paper margins for effortless dragging, with spring pick-up scale/tilt and drop settle animations plus subtle haptic feedback.
  - 8-direction resizing along the outer paper edges with zero click-through (`WindowServer`-verified hit shielding).
  - Hover the bottom-right corner to reveal a dog-ear page curl and click it to tear off a new note.

- **Magnetic Screen-Edge Docking**
  - Drag a note flush against the left, right, or top screen edge to tuck it into a slim, color-matched stationery bookmark tab.
  - Hover the docked tab to peek it outward; click or drag it back onto the desktop to restore its previous frame.

- **Live Markdown & Media Editor**
  - Headings (`#`–`###`), bold (`**text**`), italic (`*text*`), unordered/ordered lists, and clickable todo checkboxes (`- [ ]` / `- [x]`).
  - Type `[] ` or `【】 ` (IME-safe) at the start of a line to auto-convert into a live `- [ ] ` todo item.
  - Atomic Backspace removes a full list or checkbox prefix in a single keypress without leaving broken markers.
  - Optical font-matched caret height (tracks heading vs. body font size instead of stretching to the full line height).
  - Automatic clickable browser links (`Option+Click` to edit link text in place).
  - Paste (`⌘V`) or drag-and-drop images directly into notes; images render as rounded inline thumbnails and open full-resolution in Preview on click.
  - Full native Edit menu and shortcuts (`⌘C`, `⌘V`, `⌘X`, `⌘A`, `⌘Z`, `⇧⌘Z`) inside a menu-bar `.accessory` app.

- **Status Bar Popover & Global Shortcut**
  - Menu-bar popover displays miniature stationery thumbnail cards matching each note's color and pattern, with 2-line body excerpts, inline image thumbnail previews, relative timestamps, and macOS 27 Liquid Glass controls.
  - Global `⌥⌘N` hotkey to create a new desktop note from any app, plus optional Launch at Login (`SMAppService`).

- **Bundled Local MCP Server (`DeskNoteMCP`)**
  - Pure-Foundation Swift stdio JSON-RPC 2.0 server bundled at `Paperie.app/Contents/MacOS/DeskNoteMCP`.
  - Every mutation writes `notes.json` atomically and broadcasts a `DistributedNotification` (`com.cellier.DeskNote.notesDidChange`), immediately updating, opening, or closing live notes in the running `Paperie.app`.

## Requirements & Building from Source

- **OS:** macOS 26.0 or later
- **Toolchain:** Xcode 27 / macOS 27 SDK (Swift 5/6)
- **Dependencies:** None (pure Apple frameworks: SwiftUI, AppKit, SceneKit, Carbon, ServiceManagement, Foundation)
- **Signing:** Configured for local ad-hoc signing (`CODE_SIGN_IDENTITY = "-"`, `DEVELOPMENT_TEAM = ""`) — builds and runs cleanly with zero keychain prompts.

### Run the Test Suite (47 tests)

```bash
xcodebuild -project DeskNote.xcodeproj -scheme DeskNote -configuration Debug test
```

### Build the Release App (includes `DeskNoteMCP`)

```bash
xcodebuild -project DeskNote.xcodeproj -scheme DeskNote -configuration Release -derivedDataPath build build
```

The built app bundle is output to:

```text
build/Build/Products/Release/Paperie.app
```

with the MCP server executable bundled at:

```text
build/Build/Products/Release/Paperie.app/Contents/MacOS/DeskNoteMCP
```

To launch the built app:

```bash
open build/Build/Products/Release/Paperie.app
```

You can also move `Paperie.app` into `/Applications/Paperie.app`.

## Keyboard Shortcuts

| Shortcut | Action |
| --- | --- |
| `⌥⌘N` | Create a new desktop note from anywhere (global hotkey) |
| `⌘N` | Create a new desktop note (when Paperie is active) |
| `⌘W` | Hide (unpin) the focused note |
| `⌘B` | Toggle bold (`**...**`) |
| `⌘I` | Toggle italic (`*...*`) |
| `⌘⇧T` | Toggle todo checkbox on the current line |
| `Tab` / `⇧Tab` | Indent / outdent list or todo lines |
| `[] ` or `【】 ` | Auto-convert line start into `- [ ] ` todo checkbox |
| `⌘V` | Paste plain text, clickable links, or inline images |
| `Option + Click` | Place caret inside a link to edit its text |
| `⌘C` / `⌘X` / `⌘A` / `⌘Z` / `⇧⌘Z` | Standard Copy, Cut, Select All, Undo, Redo |

## Local MCP Server Setup

`DeskNoteMCP` speaks standard MCP JSON-RPC 2.0 over stdin/stdout and works with Antigravity, Cursor, Claude Desktop, Codex, and any other MCP-compatible client.

Add `paperie` to your MCP client configuration (for example, `mcp_config.json` or `claude_desktop_config.json`), pointing `command` to the bundled `DeskNoteMCP` binary:

```json
{
  "mcpServers": {
    "paperie": {
      "command": "/Applications/Paperie.app/Contents/MacOS/DeskNoteMCP"
    }
  }
}
```

> If you run Paperie directly from the repository build folder instead of `/Applications`, point `command` to `/path/to/DeskNote/build/Build/Products/Release/Paperie.app/Contents/MacOS/DeskNoteMCP`.

You can inspect the binary directly from a terminal:

```bash
/Applications/Paperie.app/Contents/MacOS/DeskNoteMCP --help
/Applications/Paperie.app/Contents/MacOS/DeskNoteMCP --version
```

### Live Sync Behavior

- `DeskNoteMCP` reads `notes.json` fresh on every tool call, writes changes atomically, and posts `DistributedNotificationCenter` notification `com.cellier.DeskNote.notesDidChange`.
- The running `Paperie.app` observes both that notification and file-system changes to `~/Library/Application Support/Paperie/`, immediately opening new pinned notes, updating content/tint/pattern/pin state on existing desktop panels, or closing deleted/unpinned notes.
- Set `PAPERIE_STORAGE_PATH=/path/to/temp/notes.json` (or legacy `DESKNOTE_STORAGE_PATH`) to run `DeskNoteMCP` against an isolated test store.

### MCP Tools

| Tool | Arguments | Description |
| --- | --- | --- |
| `list_notes` | `pinned_only?` (bool) | Returns JSON summaries of all notes sorted by `updatedAt` descending. |
| `get_note` | `id` (UUID string) | Returns the full JSON object for a single note. |
| `create_note` | `content` (string), `tint?`, `paper_pattern?`, `is_pinned?` (default `true`), `is_always_on_top?` (default `true`) | Creates a note, saves atomically, notifies `Paperie.app`, and returns the created note JSON. |
| `update_note` | `id` (UUID string), `content?`, `tint?`, `paper_pattern?`, `is_pinned?`, `is_always_on_top?` | Updates specified fields, bumps `updatedAt`, saves atomically, and notifies `Paperie.app`. |
| `append_to_note` | `id` (UUID string), `text` (string) | Appends `text` cleanly on a new line, bumps `updatedAt`, saves, and notifies `Paperie.app`. |
| `toggle_todo` | `id` (UUID string), `line_index?` (0-based int), `match_text?` (string) | Toggles `- [ ]` ↔ `- [x]` on the matching todo line, saves, and notifies `Paperie.app`. |
| `delete_note` | `id` (UUID string) | Deletes the note, removes any unreferenced `attachment://<filename>` files, saves, and notifies `Paperie.app`. |

## Data Storage & Project Structure

### Data Storage

All user data is stored locally in plain files under Application Support:

- `~/Library/Application Support/Paperie/notes.json` — Pretty-printed, sorted-key JSON array of `Note` objects with ISO-8601 timestamps (existing data in `~/Library/Application Support/DeskNote/` is automatically migrated on first launch).
- `~/Library/Application Support/Paperie/Attachments/` — PNG files referenced in Markdown via `attachment://<filename>`. Orphaned attachments are cleaned up automatically when deleting notes.
- `~/Library/Application Support/Paperie/Drawings/` — JSON stroke documents for native sketches.

### Project Structure

```text
DeskNote/
├── DeskNote.xcodeproj/         # Xcode project (DeskNote app, DeskNoteMCP CLI, DeskNoteTests)
├── DeskNote/
│   ├── App/
│   │   ├── DeskNoteApp.swift           # SwiftUI app entry point
│   │   ├── AppDelegate.swift           # Status bar item, popover, Edit menu, global hotkey
│   │   └── GlobalHotKeyManager.swift   # Carbon global ⌥⌘N shortcut registration
│   ├── Model/
│   │   ├── Note.swift                  # Note schema, DockedEdge, PanelInteractionState
│   │   ├── NoteAppearance.swift        # 12 archival tints, 7 paper patterns, PBR pin specs
│   │   └── NoteStore.swift             # Atomic JSON persistence, live MCP sync, orphan cleanup
│   ├── Editor/
│   │   ├── AttachmentManager.swift     # Inline image persistence, thumbnail cache, link parser
│   │   ├── MarkdownStyler.swift        # Live Markdown styling, todo auto-convert, link hit rules
│   │   ├── MarkdownTextView.swift      # NSTextView subclass (caret height, image paste/drop, shortcuts)
│   │   └── StickyMarkdownEditor.swift  # SwiftUI bridge & scroll offset synchronization
│   ├── Views/
│   │   ├── StickyNoteView.swift        # Card layout, hover controls, page-curl tear-off, docked tab
│   │   ├── PaperPatternView.swift      # Scroll-locked canvas renderers for all 7 paper styles
│   │   ├── PushPinView.swift           # SceneKit Metal PBR 3D push-pin renderer
│   │   ├── StatusBarPopoverView.swift  # macOS 27 Liquid Glass status bar popover
│   │   └── NoteRowView.swift           # Miniature stationery thumbnail card rows with timestamps
│   ├── Windows/
│   │   ├── StickyNotePanel.swift       # Borderless NSPanel, drag/resize/pin hit-testing & animations
│   │   └── StickyNoteWindowManager.swift # Window lifecycle, cascading, magnetic edge docking, live sync
│   ├── Assets.xcassets/
│   ├── DeskNote.entitlements
│   └── Info.plist
├── DeskNoteMCP/
│   └── main.swift                      # Pure-Foundation local MCP stdio server (7 tools)
└── DeskNoteTests/
    ├── MarkdownStylerTests.swift       # Editor, todo conversion, caret, attachment, card formatter tests
    └── NoteStoreTests.swift            # Persistence, live sync, WindowServer hit-testing & dock tests
```
