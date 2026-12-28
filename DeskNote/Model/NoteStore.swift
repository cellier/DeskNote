import Foundation
import Observation

@Observable
@MainActor
final class NoteStore {
    static let externalSyncNotificationName = Notification.Name("com.cellier.DeskNote.notesDidChange")

    private(set) var notes: [Note] = []

    /// Fired whenever an external process (e.g. `DeskNoteMCP`) modifies `notes.json` on disk.
    var onExternalSync: (() -> Void)?

    let storageURL: URL
    @ObservationIgnored private var saveWorkItem: DispatchWorkItem?
    @ObservationIgnored private let saveDebounceInterval: TimeInterval

    @ObservationIgnored private var lastPersistedData: Data?
    @ObservationIgnored private var reloadWorkItem: DispatchWorkItem?
    @ObservationIgnored nonisolated(unsafe) private var distributedObserver: NSObjectProtocol?
    @ObservationIgnored nonisolated(unsafe) private var directoryWatcher: DispatchSourceFileSystemObject?

    init(storageURL: URL? = nil, saveDebounceInterval: TimeInterval = 0.3) {
        self.storageURL = storageURL ?? Self.defaultStorageURL()
        self.saveDebounceInterval = saveDebounceInterval
        load()
        startExternalSyncMonitoring()
    }

    deinit {
        if let distributedObserver {
            DistributedNotificationCenter.default().removeObserver(distributedObserver)
        }
        directoryWatcher?.cancel()
    }

    var storageDirectoryURL: URL {
        storageURL.deletingLastPathComponent()
    }

    var sortedNotes: [Note] {
        notes.sorted { lhs, rhs in
            if lhs.updatedAt != rhs.updatedAt {
                return lhs.updatedAt > rhs.updatedAt
            }
            return lhs.createdAt > rhs.createdAt
        }
    }

    var pinnedNotes: [Note] {
        sortedNotes.filter(\.isPinned)
    }

    func note(for id: UUID) -> Note? {
        notes.first { $0.id == id }
    }

    @discardableResult
    func createNote(
        content: String = "",
        frame: NoteFrame? = nil,
        tint: NoteTint = .neutral,
        paperPattern: PaperPattern = .plain,
        paperStyle: PaperStyle = .rounded,
        fastener: NoteFastener = .pin
    ) -> Note {
        let now = Date()
        let recentTilts = Array(notes.prefix(3).map(\.restingTiltDegrees))
        let note = Note(
            content: content,
            isPinned: true,
            frame: frame,
            tint: tint,
            paperPattern: paperPattern,
            paperStyle: paperStyle,
            fastener: fastener,
            restingTiltDegrees: Note.nextVariedRestingTilt(avoiding: recentTilts),
            createdAt: now,
            updatedAt: now
        )
        notes.insert(note, at: 0)
        saveImmediately()
        return note
    }

    func updateContent(id: UUID, content: String) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        guard notes[index].content != content else { return }
        notes[index].content = content
        notes[index].updatedAt = Date()
        scheduleSave()
    }

    func updateFrame(id: UUID, frame: NoteFrame) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        guard notes[index].frame != frame else { return }
        notes[index].frame = frame
        scheduleSave()
    }

    func setPinned(id: UUID, isPinned: Bool) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        guard notes[index].isPinned != isPinned else { return }
        notes[index].isPinned = isPinned
        if isPinned {
            notes[index].updatedAt = Date()
        }
        saveImmediately()
    }

    func updateTint(id: UUID, tint: NoteTint) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        guard notes[index].tint != tint else { return }
        notes[index].tint = tint
        saveImmediately()
    }

    func updatePaperPattern(id: UUID, pattern: PaperPattern) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        guard notes[index].paperPattern != pattern else { return }
        notes[index].paperPattern = pattern
        saveImmediately()
    }

    func updatePaperStyle(id: UUID, style: PaperStyle) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        guard notes[index].paperStyle != style else { return }
        notes[index].paperStyle = style
        saveImmediately()
    }

    func updateFastener(id: UUID, fastener: NoteFastener) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        guard notes[index].fastener != fastener else { return }
        notes[index].fastener = fastener
        saveImmediately()
    }

    func updateFontStyle(id: UUID, fontStyle: NoteFontStyle) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        guard notes[index].fontStyle != fontStyle else { return }
        notes[index].fontStyle = fontStyle
        saveImmediately()
    }

    func updateDrawingFilename(id: UUID, filename: String?) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        guard notes[index].drawingFilename != filename else { return }
        notes[index].drawingFilename = filename
        notes[index].updatedAt = Date()
        saveImmediately()
    }

    func setAlwaysOnTop(id: UUID, isAlwaysOnTop: Bool) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        guard notes[index].isAlwaysOnTop != isAlwaysOnTop else { return }
        notes[index].isAlwaysOnTop = isAlwaysOnTop
        saveImmediately()
    }

    func setDockedEdge(id: UUID, edge: DockedEdge?, undockedFrame: NoteFrame?) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        guard notes[index].dockedEdge != edge || notes[index].undockedFrame != undockedFrame else { return }
        notes[index].dockedEdge = edge
        notes[index].undockedFrame = undockedFrame
        saveImmediately()
    }

    func deleteNote(id: UUID) {
        guard let removedNote = notes.first(where: { $0.id == id }) else { return }
        notes.removeAll { $0.id == id }
        saveImmediately()
        cleanupOrphanedAttachments(from: removedNote.content)
        cleanupDrawing(filename: removedNote.drawingFilename)
    }

    func unpinAll() {
        var changed = false
        for index in notes.indices where notes[index].isPinned {
            notes[index].isPinned = false
            changed = true
        }
        if changed {
            saveImmediately()
        }
    }

    func flushSave() {
        saveWorkItem?.cancel()
        saveWorkItem = nil
        persistToDisk()
    }

    /// Explicitly reloads from disk if another process modified `notes.json`,
    /// firing `onExternalSync` when note state actually changed.
    @discardableResult
    func reloadFromDiskIfChanged() -> Bool {
        guard FileManager.default.fileExists(atPath: storageURL.path) else {
            guard !notes.isEmpty else { return false }
            notes = []
            lastPersistedData = nil
            onExternalSync?()
            return true
        }

        do {
            let data = try Data(contentsOf: storageURL)
            if data == lastPersistedData {
                return false
            }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let decoded = try decoder.decode([Note].self, from: data)
            lastPersistedData = data
            guard decoded != notes else {
                return false
            }
            notes = decoded
            onExternalSync?()
            return true
        } catch {
            // Ignore transient partial-read errors; next atomic write or notification will sync.
            return false
        }
    }

    // MARK: - External Live Sync Monitoring (Local MCP Server)

    private func startExternalSyncMonitoring() {
        distributedObserver = DistributedNotificationCenter.default().addObserver(
            forName: Self.externalSyncNotificationName,
            object: nil,
            queue: .main,
            using: { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.reloadFromDiskIfChanged()
                }
            }
        )

        setupDirectoryWatcher()
    }

    private func setupDirectoryWatcher() {
        directoryWatcher?.cancel()
        directoryWatcher = nil

        let directory = storageDirectoryURL
        if !FileManager.default.fileExists(atPath: directory.path) {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        let fd = open(directory.path, O_EVTONLY)
        guard fd >= 0 else { return }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .attrib],
            queue: DispatchQueue.global(qos: .utility)
        )
        source.setEventHandler { [weak self] in
            Task { @MainActor [weak self] in
                self?.scheduleExternalReload()
            }
        }
        source.setCancelHandler {
            close(fd)
        }
        source.resume()
        directoryWatcher = source
    }

    private func scheduleExternalReload() {
        reloadWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                self?.reloadFromDiskIfChanged()
            }
        }
        reloadWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: item)
    }

    // MARK: - Attachment Cleanup

    private func cleanupOrphanedAttachments(from deletedContent: String) {
        let deletedRefs = Self.referencedAttachmentFilenames(in: deletedContent)
        guard !deletedRefs.isEmpty else { return }

        var remainingRefs = Set<String>()
        for note in notes {
            remainingRefs.formUnion(Self.referencedAttachmentFilenames(in: note.content))
        }

        let orphans = deletedRefs.subtracting(remainingRefs)
        guard !orphans.isEmpty else { return }

        let attachmentsDir = storageDirectoryURL.appendingPathComponent("Attachments", isDirectory: true)
        for filename in orphans {
            let safeName = (filename as NSString).lastPathComponent
            guard !safeName.isEmpty, safeName != ".", safeName != ".." else { continue }
            let fileURL = attachmentsDir.appendingPathComponent(safeName, isDirectory: false)
            try? FileManager.default.removeItem(at: fileURL)
        }
    }

    private func cleanupDrawing(filename: String?) {
        guard let filename else { return }
        let safeName = (filename as NSString).lastPathComponent
        guard !safeName.isEmpty, safeName != ".", safeName != ".." else { return }
        // Keep file if another note references it
        if notes.contains(where: { $0.drawingFilename == safeName }) { return }
        let drawingsDir = storageDirectoryURL.appendingPathComponent("Drawings", isDirectory: true)
        let fileURL = drawingsDir.appendingPathComponent(safeName, isDirectory: false)
        try? FileManager.default.removeItem(at: fileURL)
    }

    static func referencedAttachmentFilenames(in markdown: String) -> Set<String> {
        let pattern = #"attachment://([^)\s"'>]+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let nsText = markdown as NSString
        let matches = regex.matches(in: markdown, range: NSRange(location: 0, length: nsText.length))
        var result = Set<String>()
        for match in matches where match.numberOfRanges >= 2 {
            let raw = nsText.substring(with: match.range(at: 1))
            let safeName = (raw as NSString).lastPathComponent
            if !safeName.isEmpty {
                result.insert(safeName)
            }
        }
        return result
    }

    // MARK: - Persistence

    private func load() {
        guard FileManager.default.fileExists(atPath: storageURL.path) else {
            notes = []
            lastPersistedData = nil
            return
        }
        do {
            let data = try Data(contentsOf: storageURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            notes = try decoder.decode([Note].self, from: data)
            lastPersistedData = data
        } catch {
            notes = []
            lastPersistedData = nil
        }
    }

    private func scheduleSave() {
        saveWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                self?.persistToDisk()
            }
        }
        saveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + saveDebounceInterval, execute: item)
    }

    private func saveImmediately() {
        saveWorkItem?.cancel()
        saveWorkItem = nil
        persistToDisk()
    }

    private func persistToDisk() {
        do {
            let directory = storageDirectoryURL
            if !FileManager.default.fileExists(atPath: directory.path) {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(notes)
            lastPersistedData = data
            try data.write(to: storageURL, options: .atomic)
            if directoryWatcher == nil {
                setupDirectoryWatcher()
            }
        } catch {
            // Silently ignore transient write errors; next edit will retry.
        }
    }

    static func defaultStorageURL() -> URL {
        let env = ProcessInfo.processInfo.environment
        if let customPath = (env["PAPERIE_STORAGE_PATH"] ?? env["DESKNOTE_STORAGE_PATH"])?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !customPath.isEmpty {
            return URL(fileURLWithPath: (customPath as NSString).expandingTildeInPath)
        }
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let paperieDir = appSupport.appendingPathComponent("Paperie", isDirectory: true)
        migrateLegacyDeskNoteStorageIfNeeded(in: appSupport, to: paperieDir)
        return paperieDir.appendingPathComponent("notes.json", isDirectory: false)
    }

    /// One-time zero-data-loss migration from legacy `Application Support/DeskNote/` into `Paperie/`.
    /// Copies `notes.json`, `Attachments/`, and `Drawings/` if `Paperie/notes.json` does not exist yet
    /// and `DeskNote/notes.json` exists, keeping the original folder intact as a safety backup.
    static func migrateLegacyDeskNoteStorageIfNeeded(in appSupport: URL, to paperieDir: URL) {
        let fm = FileManager.default
        let targetNotesURL = paperieDir.appendingPathComponent("notes.json", isDirectory: false)
        let legacyDir = appSupport.appendingPathComponent("DeskNote", isDirectory: true)
        let legacyNotesURL = legacyDir.appendingPathComponent("notes.json", isDirectory: false)

        guard !fm.fileExists(atPath: targetNotesURL.path),
              fm.fileExists(atPath: legacyNotesURL.path) else {
            return
        }

        do {
            if !fm.fileExists(atPath: paperieDir.path) {
                try fm.createDirectory(at: paperieDir, withIntermediateDirectories: true)
            }
            try fm.copyItem(at: legacyNotesURL, to: targetNotesURL)

            for subdir in ["Attachments", "Drawings"] {
                let legacySubdir = legacyDir.appendingPathComponent(subdir, isDirectory: true)
                let targetSubdir = paperieDir.appendingPathComponent(subdir, isDirectory: true)
                if fm.fileExists(atPath: legacySubdir.path), !fm.fileExists(atPath: targetSubdir.path) {
                    try? fm.copyItem(at: legacySubdir, to: targetSubdir)
                }
            }
        } catch {
            // Non-fatal: if migration cannot copy, normal startup proceeds cleanly.
        }
    }
}
