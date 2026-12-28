import Foundation

// MARK: - Constants

private enum MCPConstants {
    static let serverName = "paperie"
    static let serverVersion = "1.0.0"
    static let defaultProtocolVersion = "2024-11-05"
    static let supportedProtocolVersions: Set<String> = [
        "2024-11-05",
        "2025-03-26",
        "2025-06-18",
    ]
    static let notesDidChangeNotification = Notification.Name("com.cellier.DeskNote.notesDidChange")
    static let storagePathEnvKey = "PAPERIE_STORAGE_PATH"
    static let legacyStoragePathEnvKey = "DESKNOTE_STORAGE_PATH"
}

// MARK: - Note Model (Schema-Compatible with DeskNote/Model/Note.swift)

struct NoteFrame: Codable, Equatable, Sendable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double
}

enum DockedEdge: String, CaseIterable, Codable, Sendable {
    case left
    case right
    case top
}

enum NoteTint: String, CaseIterable, Codable, Sendable {
    case neutral
    case warm
    case butter
    case apricot
    case terracotta
    case blush
    case lavender
    case sky
    case cobalt
    case mint
    case sage
    case sand
    case charcoal
    case midnight
    case espresso
    case forest
    case burgundy
    case plum

    static var validValuesDescription: String {
        allCases.map(\.rawValue).joined(separator: ", ")
    }
}

enum PaperPattern: String, CaseIterable, Codable, Sendable {
    case plain
    case lined
    case dotted
    case grid
    case cornell
    case checklist
    case crosshair

    static var validValuesDescription: String {
        allCases.map(\.rawValue).joined(separator: ", ")
    }
}

struct Note: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var content: String
    var isPinned: Bool
    var frame: NoteFrame?
    var tint: NoteTint
    var paperPattern: PaperPattern
    var paperStyle: String?
    var fastener: String?
    var fontStyle: String?
    var restingTiltDegrees: Double?
    var drawingFilename: String?
    var isAlwaysOnTop: Bool
    var dockedEdge: DockedEdge?
    var undockedFrame: NoteFrame?
    let createdAt: Date
    var updatedAt: Date

    private enum CodingKeys: String, CodingKey {
        case id
        case content
        case isPinned
        case frame
        case tint
        case paperPattern
        case paperStyle
        case fastener
        case fontStyle
        case restingTiltDegrees
        case drawingFilename
        case isAlwaysOnTop
        case dockedEdge
        case undockedFrame
        case createdAt
        case updatedAt
    }

    init(
        id: UUID = UUID(),
        content: String = "",
        isPinned: Bool = true,
        frame: NoteFrame? = nil,
        tint: NoteTint = .neutral,
        paperPattern: PaperPattern = .plain,
        paperStyle: String? = nil,
        fastener: String? = nil,
        fontStyle: String? = nil,
        restingTiltDegrees: Double? = nil,
        drawingFilename: String? = nil,
        isAlwaysOnTop: Bool = true,
        dockedEdge: DockedEdge? = nil,
        undockedFrame: NoteFrame? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.content = content
        self.isPinned = isPinned
        self.frame = frame
        self.tint = tint
        self.paperPattern = paperPattern
        self.paperStyle = paperStyle
        self.fastener = fastener
        self.fontStyle = fontStyle
        self.restingTiltDegrees = restingTiltDegrees
        self.drawingFilename = drawingFilename
        self.isAlwaysOnTop = isAlwaysOnTop
        self.dockedEdge = dockedEdge
        self.undockedFrame = undockedFrame
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        content = try container.decode(String.self, forKey: .content)
        isPinned = try container.decodeIfPresent(Bool.self, forKey: .isPinned) ?? true
        frame = try container.decodeIfPresent(NoteFrame.self, forKey: .frame)
        if let rawTint = try container.decodeIfPresent(String.self, forKey: .tint) {
            tint = NoteTint(rawValue: rawTint) ?? .neutral
        } else {
            tint = .neutral
        }
        if let rawPattern = try container.decodeIfPresent(String.self, forKey: .paperPattern) {
            paperPattern = PaperPattern(rawValue: rawPattern) ?? .plain
        } else {
            paperPattern = .plain
        }
        paperStyle = try container.decodeIfPresent(String.self, forKey: .paperStyle)
        fastener = try container.decodeIfPresent(String.self, forKey: .fastener)
        fontStyle = try container.decodeIfPresent(String.self, forKey: .fontStyle)
        restingTiltDegrees = try container.decodeIfPresent(Double.self, forKey: .restingTiltDegrees)
        drawingFilename = try container.decodeIfPresent(String.self, forKey: .drawingFilename)
        isAlwaysOnTop = try container.decodeIfPresent(Bool.self, forKey: .isAlwaysOnTop) ?? true
        if let rawEdge = try container.decodeIfPresent(String.self, forKey: .dockedEdge) {
            dockedEdge = DockedEdge(rawValue: rawEdge)
        } else {
            dockedEdge = nil
        }
        undockedFrame = try container.decodeIfPresent(NoteFrame.self, forKey: .undockedFrame)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
    }

    /// Clean single-line summary extracted from the first non-empty line,
    /// matching DeskNote/Model/Note.swift.
    var titleSummary: String {
        for rawLine in content.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            let cleaned = Self.stripLeadingMarkdown(from: trimmed)
            if !cleaned.isEmpty {
                return cleaned
            }
        }
        return "Untitled note"
    }

    var previewText: String {
        let condensed = content
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        if condensed.count <= 160 {
            return condensed
        }
        let endIndex = condensed.index(condensed.startIndex, offsetBy: 157)
        return String(condensed[..<endIndex]) + "..."
    }

    var lineCount: Int {
        content.isEmpty ? 0 : content.components(separatedBy: "\n").count
    }

    private static func stripLeadingMarkdown(from line: String) -> String {
        var text = line

        if let range = text.range(of: #"^#{1,6}\s+"#, options: .regularExpression) {
            text.removeSubrange(range)
        }

        if let range = text.range(of: #"^[-*+]\s+\[[ xX]\]\s*"#, options: .regularExpression) {
            text.removeSubrange(range)
        } else if let range = text.range(of: #"^[-*+]\s+"#, options: .regularExpression) {
            text.removeSubrange(range)
        } else if let range = text.range(of: #"^\d+\.\s+"#, options: .regularExpression) {
            text.removeSubrange(range)
        }

        return text.trimmingCharacters(in: .whitespaces)
    }
}

struct NoteSummary: Codable, Sendable {
    let id: UUID
    let title: String
    let preview: String
    let tint: NoteTint
    let paperPattern: PaperPattern
    let isPinned: Bool
    let isAlwaysOnTop: Bool
    let dockedEdge: DockedEdge?
    let lineCount: Int
    let characterCount: Int
    let createdAt: Date
    let updatedAt: Date

    init(note: Note) {
        self.id = note.id
        self.title = note.titleSummary
        self.preview = note.previewText
        self.tint = note.tint
        self.paperPattern = note.paperPattern
        self.isPinned = note.isPinned
        self.isAlwaysOnTop = note.isAlwaysOnTop
        self.dockedEdge = note.dockedEdge
        self.lineCount = note.lineCount
        self.characterCount = note.content.count
        self.createdAt = note.createdAt
        self.updatedAt = note.updatedAt
    }
}

// MARK: - Generic JSON Value

enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int.self) {
            self = .int(value)
        } else if let value = try? container.decode(Double.self) {
            self = .double(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unsupported JSON value"
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null:
            try container.encodeNil()
        case .bool(let value):
            try container.encode(value)
        case .int(let value):
            try container.encode(value)
        case .double(let value):
            try container.encode(value)
        case .string(let value):
            try container.encode(value)
        case .array(let value):
            try container.encode(value)
        case .object(let value):
            try container.encode(value)
        }
    }

    var objectValue: [String: JSONValue]? {
        if case .object(let dict) = self { return dict }
        return nil
    }

    var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    var boolValue: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }

    var intValue: Int? {
        switch self {
        case .int(let value):
            return value
        case .double(let value) where value.isFinite && value.rounded() == value:
            return Int(exactly: value)
        default:
            return nil
        }
    }
}

// MARK: - Storage & Live Sync

enum ToolError: LocalizedError, Sendable {
    case invalidArgument(String)
    case noteNotFound(String)
    case todoToggleFailed(String)
    case storageFailure(String)

    var errorDescription: String? {
        switch self {
        case .invalidArgument(let message),
             .noteNotFound(let message),
             .todoToggleFailed(let message),
             .storageFailure(let message):
            return message
        }
    }
}

struct DeskNoteStorage: Sendable {
    let notesURL: URL
    let attachmentsDirectoryURL: URL

    init(notesURL: URL? = nil) {
        let resolvedURL = notesURL ?? Self.resolveStorageURL()
        self.notesURL = resolvedURL
        self.attachmentsDirectoryURL = resolvedURL
            .deletingLastPathComponent()
            .appendingPathComponent("Attachments", isDirectory: true)
    }

    static func resolveStorageURL() -> URL {
        let env = ProcessInfo.processInfo.environment
        if let rawOverride = env[MCPConstants.storagePathEnvKey] ?? env[MCPConstants.legacyStoragePathEnvKey] {
            let trimmed = rawOverride.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                let expanded = (trimmed as NSString).expandingTildeInPath
                var isDirectory: ObjCBool = false
                if FileManager.default.fileExists(atPath: expanded, isDirectory: &isDirectory),
                   isDirectory.boolValue {
                    return URL(fileURLWithPath: expanded, isDirectory: true)
                        .appendingPathComponent("notes.json", isDirectory: false)
                }
                if expanded.hasSuffix("/") {
                    return URL(fileURLWithPath: expanded, isDirectory: true)
                        .appendingPathComponent("notes.json", isDirectory: false)
                }
                return URL(fileURLWithPath: expanded, isDirectory: false)
            }
        }

        let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Application Support", isDirectory: true)

        let paperieDir = appSupport.appendingPathComponent("Paperie", isDirectory: true)
        let targetNotesURL = paperieDir.appendingPathComponent("notes.json", isDirectory: false)
        let legacyDir = appSupport.appendingPathComponent("DeskNote", isDirectory: true)
        let legacyNotesURL = legacyDir.appendingPathComponent("notes.json", isDirectory: false)
        let fm = FileManager.default
        if !fm.fileExists(atPath: targetNotesURL.path), fm.fileExists(atPath: legacyNotesURL.path) {
            try? fm.createDirectory(at: paperieDir, withIntermediateDirectories: true)
            try? fm.copyItem(at: legacyNotesURL, to: targetNotesURL)
            for subdir in ["Attachments", "Drawings"] {
                let src = legacyDir.appendingPathComponent(subdir, isDirectory: true)
                let dst = paperieDir.appendingPathComponent(subdir, isDirectory: true)
                if fm.fileExists(atPath: src.path), !fm.fileExists(atPath: dst.path) {
                    try? fm.copyItem(at: src, to: dst)
                }
            }
        }

        return targetNotesURL
    }

    func loadNotes() throws -> [Note] {
        guard FileManager.default.fileExists(atPath: notesURL.path) else {
            return []
        }

        let data: Data
        do {
            data = try Data(contentsOf: notesURL)
        } catch {
            throw ToolError.storageFailure("Failed to read \(notesURL.path): \(error.localizedDescription)")
        }

        if data.isEmpty {
            return []
        }
        if let text = String(data: data, encoding: .utf8),
           text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return []
        }

        let decoder = Self.makeNoteDecoder()
        do {
            return try decoder.decode([Note].self, from: data)
        } catch {
            throw ToolError.storageFailure("Failed to decode \(notesURL.path): \(error.localizedDescription)")
        }
    }

    func saveNotesAndNotify(_ notes: [Note]) throws {
        let directory = notesURL.deletingLastPathComponent()
        do {
            if !FileManager.default.fileExists(atPath: directory.path) {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            }
            let encoder = Self.makeNoteEncoder()
            let data = try encoder.encode(notes)
            try data.write(to: notesURL, options: .atomic)
        } catch {
            throw ToolError.storageFailure("Failed to write \(notesURL.path): \(error.localizedDescription)")
        }

        postNotesDidChangeNotification()
    }

    func postNotesDidChangeNotification() {
        DistributedNotificationCenter.default().postNotificationName(
            MCPConstants.notesDidChangeNotification,
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
    }

    func removeOrphanedAttachments(from deletedNote: Note, remainingNotes: [Note]) -> [String] {
        let deletedRefs = Self.referencedAttachmentFilenames(in: deletedNote.content)
        guard !deletedRefs.isEmpty else { return [] }

        var remainingRefs = Set<String>()
        for note in remainingNotes {
            remainingRefs.formUnion(Self.referencedAttachmentFilenames(in: note.content))
        }

        let orphaned = deletedRefs.subtracting(remainingRefs).sorted()
        var removed: [String] = []

        for rawFilename in orphaned {
            guard let fileURL = safeAttachmentURL(for: rawFilename) else { continue }
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: fileURL.path, isDirectory: &isDirectory),
                  !isDirectory.boolValue else {
                continue
            }
            do {
                try FileManager.default.removeItem(at: fileURL)
                removed.append(fileURL.lastPathComponent)
            } catch {
                logStderr("Warning: failed to remove orphaned attachment \(fileURL.path): \(error.localizedDescription)")
            }
        }

        return removed
    }

    private func safeAttachmentURL(for rawFilename: String) -> URL? {
        let candidates: [String] = {
            if let decoded = rawFilename.removingPercentEncoding, decoded != rawFilename {
                return [rawFilename, decoded]
            }
            return [rawFilename]
        }()

        for candidate in candidates {
            guard Self.isSafeSingleFilename(candidate) else { continue }
            let url = attachmentsDirectoryURL.appendingPathComponent(candidate, isDirectory: false)
            if FileManager.default.fileExists(atPath: url.path) {
                return url
            }
        }
        return nil
    }

    private static func isSafeSingleFilename(_ name: String) -> Bool {
        guard !name.isEmpty,
              name != ".",
              name != "..",
              !name.contains("/"),
              !name.contains("\\"),
              !name.contains("\0") else {
            return false
        }
        return (name as NSString).lastPathComponent == name
    }

    static func referencedAttachmentFilenames(in markdown: String) -> Set<String> {
        let pattern = #"attachment://([^)\s\]>"'`]+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return []
        }
        let range = NSRange(markdown.startIndex..<markdown.endIndex, in: markdown)
        var filenames = Set<String>()
        for match in regex.matches(in: markdown, range: range) {
            guard match.numberOfRanges >= 2,
                  let captureRange = Range(match.range(at: 1), in: markdown) else {
                continue
            }
            let filename = String(markdown[captureRange])
            if !filename.isEmpty {
                filenames.insert(filename)
            }
        }
        return filenames
    }

    static func makeNoteEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    static func makeNoteDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let dateString = try container.decode(String.self)

            let standard = ISO8601DateFormatter()
            standard.formatOptions = [.withInternetDateTime]
            if let date = standard.date(from: dateString) {
                return date
            }

            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = fractional.date(from: dateString) {
                return date
            }

            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid ISO-8601 date string: \(dateString)"
            )
        }
        return decoder
    }
}

// MARK: - Tool Responses

private struct ToggleTodoResult: Codable, Sendable {
    let toggledLineIndex: Int
    let previousLine: String
    let updatedLine: String
    let checked: Bool
    let note: Note
}

private struct DeleteNoteResult: Codable, Sendable {
    let deleted: Bool
    let id: String
    let removedAttachments: [String]
}

// MARK: - MCP Tool Executor

struct DeskNoteToolExecutor: Sendable {
    let storage: DeskNoteStorage

    func toolDefinitions() -> [JSONValue] {
        let tintEnum = NoteTint.allCases.map { JSONValue.string($0.rawValue) }
        let patternEnum = PaperPattern.allCases.map { JSONValue.string($0.rawValue) }

        return [
            .object([
                "name": .string("list_notes"),
                "description": .string(
                    "List Paperie desktop notes sorted by most recently updated first. Optionally filter to only notes currently pinned to the desktop."
                ),
                "inputSchema": .object([
                    "type": .string("object"),
                    "properties": .object([
                        "pinned_only": .object([
                            "type": .string("boolean"),
                            "description": .string("If true, return only notes currently pinned on the desktop. Defaults to false."),
                        ]),
                    ]),
                ]),
            ]),
            .object([
                "name": .string("get_note"),
                "description": .string("Retrieve the full content and metadata of a single Paperie note by its UUID."),
                "inputSchema": .object([
                    "type": .string("object"),
                    "properties": .object([
                        "id": .object([
                            "type": .string("string"),
                            "description": .string("The UUID of the note to retrieve."),
                        ]),
                    ]),
                    "required": .array([.string("id")]),
                ]),
            ]),
            .object([
                "name": .string("create_note"),
                "description": .string(
                    "Create a new live desktop note in Paperie, save it atomically, and immediately notify Paperie.app to display it."
                ),
                "inputSchema": .object([
                    "type": .string("object"),
                    "properties": .object([
                        "content": .object([
                            "type": .string("string"),
                            "description": .string("Markdown or plain-text content for the new note."),
                        ]),
                        "tint": .object([
                            "type": .string("string"),
                            "enum": .array(tintEnum),
                            "description": .string("Archival paper color tint. Defaults to 'neutral'."),
                        ]),
                        "paper_pattern": .object([
                            "type": .string("string"),
                            "enum": .array(patternEnum),
                            "description": .string("Stationery paper pattern style. Defaults to 'plain'."),
                        ]),
                        "is_pinned": .object([
                            "type": .string("boolean"),
                            "description": .string("Whether the note is pinned open on the desktop. Defaults to true."),
                        ]),
                        "is_always_on_top": .object([
                            "type": .string("boolean"),
                            "description": .string("Whether the note floats above other windows. Defaults to true."),
                        ]),
                    ]),
                    "required": .array([.string("content")]),
                ]),
            ]),
            .object([
                "name": .string("update_note"),
                "description": .string(
                    "Update specified fields on an existing Paperie note, bump updatedAt, save atomically, and notify Paperie.app live."
                ),
                "inputSchema": .object([
                    "type": .string("object"),
                    "properties": .object([
                        "id": .object([
                            "type": .string("string"),
                            "description": .string("The UUID of the note to update."),
                        ]),
                        "content": .object([
                            "type": .string("string"),
                            "description": .string("New full Markdown content for the note."),
                        ]),
                        "tint": .object([
                            "type": .string("string"),
                            "enum": .array(tintEnum),
                            "description": .string("New archival paper color tint."),
                        ]),
                        "paper_pattern": .object([
                            "type": .string("string"),
                            "enum": .array(patternEnum),
                            "description": .string("New stationery paper pattern style."),
                        ]),
                        "is_pinned": .object([
                            "type": .string("boolean"),
                            "description": .string("Whether the note is pinned open on the desktop."),
                        ]),
                        "is_always_on_top": .object([
                            "type": .string("boolean"),
                            "description": .string("Whether the note floats above other windows."),
                        ]),
                    ]),
                    "required": .array([.string("id")]),
                ]),
            ]),
            .object([
                "name": .string("append_to_note"),
                "description": .string(
                    "Append text cleanly on a new line at the end of an existing Paperie note, save atomically, and notify Paperie.app live."
                ),
                "inputSchema": .object([
                    "type": .string("object"),
                    "properties": .object([
                        "id": .object([
                            "type": .string("string"),
                            "description": .string("The UUID of the note to append to."),
                        ]),
                        "text": .object([
                            "type": .string("string"),
                            "description": .string("Text to append on a new line."),
                        ]),
                    ]),
                    "required": .array([.string("id"), .string("text")]),
                ]),
            ]),
            .object([
                "name": .string("toggle_todo"),
                "description": .string(
                    "Toggle a Markdown todo checkbox (- [ ] <-> - [x]) on a matching line in a Paperie note by 0-based line_index and/or case-insensitive match_text, save atomically, and notify Paperie.app live."
                ),
                "inputSchema": .object([
                    "type": .string("object"),
                    "properties": .object([
                        "id": .object([
                            "type": .string("string"),
                            "description": .string("The UUID of the note containing the todo item."),
                        ]),
                        "line_index": .object([
                            "type": .string("integer"),
                            "minimum": .int(0),
                            "description": .string("0-based line index of the todo line to toggle."),
                        ]),
                        "match_text": .object([
                            "type": .string("string"),
                            "description": .string("Case-insensitive substring matching the todo line to toggle."),
                        ]),
                    ]),
                    "required": .array([.string("id")]),
                ]),
            ]),
            .object([
                "name": .string("delete_note"),
                "description": .string(
                    "Permanently delete a Paperie note by UUID, remove any unreferenced attachment:// files, save atomically, and notify Paperie.app live."
                ),
                "inputSchema": .object([
                    "type": .string("object"),
                    "properties": .object([
                        "id": .object([
                            "type": .string("string"),
                            "description": .string("The UUID of the note to delete."),
                        ]),
                    ]),
                    "required": .array([.string("id")]),
                ]),
            ]),
        ]
    }

    func execute(toolName: String, arguments: [String: JSONValue]) throws -> String? {
        switch toolName {
        case "list_notes":
            return try handleListNotes(arguments)
        case "get_note":
            return try handleGetNote(arguments)
        case "create_note":
            return try handleCreateNote(arguments)
        case "update_note":
            return try handleUpdateNote(arguments)
        case "append_to_note":
            return try handleAppendToNote(arguments)
        case "toggle_todo":
            return try handleToggleTodo(arguments)
        case "delete_note":
            return try handleDeleteNote(arguments)
        default:
            return nil
        }
    }

    // MARK: - Tool Implementations

    private func handleListNotes(_ args: [String: JSONValue]) throws -> String {
        let pinnedOnly = try optionalBool(args, key: "pinned_only") ?? false
        let notes = try storage.loadNotes()
        let sorted = notes.sorted { lhs, rhs in
            if lhs.updatedAt != rhs.updatedAt {
                return lhs.updatedAt > rhs.updatedAt
            }
            return lhs.createdAt > rhs.createdAt
        }
        let filtered = pinnedOnly ? sorted.filter(\.isPinned) : sorted
        let summaries = filtered.map(NoteSummary.init(note:))
        return try encodePrettyJSON(summaries)
    }

    private func handleGetNote(_ args: [String: JSONValue]) throws -> String {
        let id = try requireUUID(args, key: "id")
        let notes = try storage.loadNotes()
        guard let note = notes.first(where: { $0.id == id }) else {
            throw ToolError.noteNotFound("Note not found: \(id.uuidString)")
        }
        return try encodePrettyJSON(note)
    }

    private func handleCreateNote(_ args: [String: JSONValue]) throws -> String {
        let content = try requireString(args, key: "content")
        let tint = try optionalTint(args, key: "tint") ?? .neutral
        let paperPattern = try optionalPaperPattern(args, key: "paper_pattern") ?? .plain
        let isPinned = try optionalBool(args, key: "is_pinned") ?? true
        let isAlwaysOnTop = try optionalBool(args, key: "is_always_on_top") ?? true

        var notes = try storage.loadNotes()
        let now = Date()
        let note = Note(
            content: content,
            isPinned: isPinned,
            frame: nil,
            tint: tint,
            paperPattern: paperPattern,
            isAlwaysOnTop: isAlwaysOnTop,
            dockedEdge: nil,
            undockedFrame: nil,
            createdAt: now,
            updatedAt: now
        )
        notes.insert(note, at: 0)
        try storage.saveNotesAndNotify(notes)
        return try encodePrettyJSON(note)
    }

    private func handleUpdateNote(_ args: [String: JSONValue]) throws -> String {
        let id = try requireUUID(args, key: "id")
        let content = try optionalString(args, key: "content")
        let tint = try optionalTint(args, key: "tint")
        let paperPattern = try optionalPaperPattern(args, key: "paper_pattern")
        let isPinned = try optionalBool(args, key: "is_pinned")
        let isAlwaysOnTop = try optionalBool(args, key: "is_always_on_top")

        var notes = try storage.loadNotes()
        guard let index = notes.firstIndex(where: { $0.id == id }) else {
            throw ToolError.noteNotFound("Note not found: \(id.uuidString)")
        }

        if let content { notes[index].content = content }
        if let tint { notes[index].tint = tint }
        if let paperPattern { notes[index].paperPattern = paperPattern }
        if let isPinned { notes[index].isPinned = isPinned }
        if let isAlwaysOnTop { notes[index].isAlwaysOnTop = isAlwaysOnTop }
        notes[index].updatedAt = Date()

        let updated = notes[index]
        try storage.saveNotesAndNotify(notes)
        return try encodePrettyJSON(updated)
    }

    private func handleAppendToNote(_ args: [String: JSONValue]) throws -> String {
        let id = try requireUUID(args, key: "id")
        let text = try requireString(args, key: "text")

        var notes = try storage.loadNotes()
        guard let index = notes.firstIndex(where: { $0.id == id }) else {
            throw ToolError.noteNotFound("Note not found: \(id.uuidString)")
        }

        let existing = notes[index].content
        if existing.isEmpty {
            notes[index].content = text
        } else if existing.hasSuffix("\n") {
            notes[index].content = existing + text
        } else {
            notes[index].content = existing + "\n" + text
        }
        notes[index].updatedAt = Date()

        let updated = notes[index]
        try storage.saveNotesAndNotify(notes)
        return try encodePrettyJSON(updated)
    }

    private func handleToggleTodo(_ args: [String: JSONValue]) throws -> String {
        let id = try requireUUID(args, key: "id")
        let lineIndex = try optionalInt(args, key: "line_index")
        let matchText = try optionalString(args, key: "match_text")

        if lineIndex == nil && matchText == nil {
            throw ToolError.invalidArgument(
                "Provide at least one of 'line_index' (0-based integer) or 'match_text' (non-empty string)."
            )
        }
        if let matchText, matchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw ToolError.invalidArgument("'match_text' must not be empty.")
        }

        var notes = try storage.loadNotes()
        guard let noteIndex = notes.firstIndex(where: { $0.id == id }) else {
            throw ToolError.noteNotFound("Note not found: \(id.uuidString)")
        }

        var lines = notes[noteIndex].content.components(separatedBy: "\n")
        let targetIndex: Int

        if let requestedIndex = lineIndex {
            guard requestedIndex >= 0 && requestedIndex < lines.count else {
                throw ToolError.todoToggleFailed(
                    "line_index \(requestedIndex) is out of bounds (note has \(lines.count) line(s))."
                )
            }
            let candidate = stripTrailingCR(lines[requestedIndex])
            guard Self.isTodoLine(candidate) else {
                throw ToolError.todoToggleFailed(
                    "Line \(requestedIndex) is not a Markdown todo item (- [ ] / - [x]): \"\(candidate)\""
                )
            }
            if let matchText,
               candidate.range(of: matchText, options: .caseInsensitive) == nil {
                throw ToolError.todoToggleFailed(
                    "Line \(requestedIndex) does not match '\(matchText)': \"\(candidate)\""
                )
            }
            targetIndex = requestedIndex
        } else if let matchText {
            guard let foundIndex = lines.indices.first(where: { idx in
                let candidate = stripTrailingCR(lines[idx])
                return Self.isTodoLine(candidate)
                    && candidate.range(of: matchText, options: .caseInsensitive) != nil
            }) else {
                throw ToolError.todoToggleFailed("No Markdown todo line matching '\(matchText)' found.")
            }
            targetIndex = foundIndex
        } else {
            throw ToolError.invalidArgument("Provide 'line_index' or 'match_text'.")
        }

        let originalRaw = lines[targetIndex]
        let hasCR = originalRaw.hasSuffix("\r")
        let cleanOriginal = stripTrailingCR(originalRaw)

        guard let (toggledClean, nowChecked) = Self.toggledTodoLine(cleanOriginal) else {
            throw ToolError.todoToggleFailed("Line \(targetIndex) is not a valid Markdown todo item.")
        }

        lines[targetIndex] = hasCR ? (toggledClean + "\r") : toggledClean
        notes[noteIndex].content = lines.joined(separator: "\n")
        notes[noteIndex].updatedAt = Date()

        let updatedNote = notes[noteIndex]
        try storage.saveNotesAndNotify(notes)

        let result = ToggleTodoResult(
            toggledLineIndex: targetIndex,
            previousLine: cleanOriginal,
            updatedLine: toggledClean,
            checked: nowChecked,
            note: updatedNote
        )
        return try encodePrettyJSON(result)
    }

    private func handleDeleteNote(_ args: [String: JSONValue]) throws -> String {
        let id = try requireUUID(args, key: "id")
        var notes = try storage.loadNotes()
        guard let index = notes.firstIndex(where: { $0.id == id }) else {
            throw ToolError.noteNotFound("Note not found: \(id.uuidString)")
        }

        let removedNote = notes.remove(at: index)
        try storage.saveNotesAndNotify(notes)
        let removedAttachments = storage.removeOrphanedAttachments(
            from: removedNote,
            remainingNotes: notes
        )

        let result = DeleteNoteResult(
            deleted: true,
            id: removedNote.id.uuidString,
            removedAttachments: removedAttachments
        )
        return try encodePrettyJSON(result)
    }

    // MARK: - Argument Parsing Helpers

    private func requireString(_ args: [String: JSONValue], key: String) throws -> String {
        guard let value = args[key] else {
            throw ToolError.invalidArgument("Missing required parameter '\(key)'.")
        }
        guard let string = value.stringValue else {
            throw ToolError.invalidArgument("Parameter '\(key)' must be a string.")
        }
        return string
    }

    private func optionalString(_ args: [String: JSONValue], key: String) throws -> String? {
        guard let value = args[key], value != .null else { return nil }
        guard let string = value.stringValue else {
            throw ToolError.invalidArgument("Parameter '\(key)' must be a string.")
        }
        return string
    }

    private func optionalBool(_ args: [String: JSONValue], key: String) throws -> Bool? {
        guard let value = args[key], value != .null else { return nil }
        guard let flag = value.boolValue else {
            throw ToolError.invalidArgument("Parameter '\(key)' must be a boolean.")
        }
        return flag
    }

    private func optionalInt(_ args: [String: JSONValue], key: String) throws -> Int? {
        guard let value = args[key], value != .null else { return nil }
        guard let number = value.intValue else {
            throw ToolError.invalidArgument("Parameter '\(key)' must be an integer.")
        }
        return number
    }

    private func requireUUID(_ args: [String: JSONValue], key: String) throws -> UUID {
        let raw = try requireString(args, key: key).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let uuid = UUID(uuidString: raw) else {
            throw ToolError.invalidArgument("Parameter '\(key)' must be a valid UUID string (got '\(raw)').")
        }
        return uuid
    }

    private func optionalTint(_ args: [String: JSONValue], key: String) throws -> NoteTint? {
        guard let raw = try optionalString(args, key: key) else { return nil }
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let tint = NoteTint(rawValue: normalized) else {
            throw ToolError.invalidArgument(
                "Invalid '\(key)' value '\(raw)'. Valid values: \(NoteTint.validValuesDescription)."
            )
        }
        return tint
    }

    private func optionalPaperPattern(_ args: [String: JSONValue], key: String) throws -> PaperPattern? {
        guard let raw = try optionalString(args, key: key) else { return nil }
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let pattern = PaperPattern(rawValue: normalized) else {
            throw ToolError.invalidArgument(
                "Invalid '\(key)' value '\(raw)'. Valid values: \(PaperPattern.validValuesDescription)."
            )
        }
        return pattern
    }

    // MARK: - Todo Parsing Helpers

    private func stripTrailingCR(_ line: String) -> String {
        line.hasSuffix("\r") ? String(line.dropLast()) : line
    }

    private static let todoRegexPattern = #"^(\s*[-*+]\s+\[)([ xX])(\](?:$|\s.*))$"#

    private static func isTodoLine(_ line: String) -> Bool {
        toggledTodoLine(line) != nil
    }

    private static func toggledTodoLine(_ line: String) -> (String, Bool)? {
        guard let regex = try? NSRegularExpression(pattern: todoRegexPattern) else {
            return nil
        }
        let range = NSRange(line.startIndex..<line.endIndex, in: line)
        guard let match = regex.firstMatch(in: line, range: range),
              match.numberOfRanges == 4,
              let prefixRange = Range(match.range(at: 1), in: line),
              let stateRange = Range(match.range(at: 2), in: line),
              let suffixRange = Range(match.range(at: 3), in: line) else {
            return nil
        }

        let state = line[stateRange]
        let nowChecked = (state == " ")
        let replacementState = nowChecked ? "x" : " "
        let updated = String(line[prefixRange]) + replacementState + String(line[suffixRange])
        return (updated, nowChecked)
    }

    private func encodePrettyJSON<T: Encodable>(_ value: T) throws -> String {
        let encoder = DeskNoteStorage.makeNoteEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(value)
        guard let text = String(data: data, encoding: .utf8) else {
            throw ToolError.storageFailure("Failed to encode response as UTF-8 JSON.")
        }
        return text
    }
}

// MARK: - MCP JSON-RPC 2.0 Server

struct MCPServer: Sendable {
    let executor: DeskNoteToolExecutor

    func run() {
        while let rawLine = readLine(strippingNewline: true) {
            let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                continue
            }

            if let response = handleMessageLine(trimmed) {
                writeResponse(response)
            }
        }
    }

    func handleMessageLine(_ line: String) -> JSONValue? {
        let data = Data(line.utf8)
        let decoded: JSONValue
        do {
            decoded = try JSONDecoder().decode(JSONValue.self, from: data)
        } catch {
            return makeErrorResponse(
                id: .null,
                code: -32700,
                message: "Parse error: \(error.localizedDescription)"
            )
        }

        guard let request = decoded.objectValue else {
            return makeErrorResponse(
                id: .null,
                code: -32600,
                message: "Invalid Request: expected JSON object."
            )
        }

        let hasID = request.keys.contains("id")
        let requestID = request["id"] ?? .null

        if let jsonrpc = request["jsonrpc"], jsonrpc != .string("2.0") {
            return hasID
                ? makeErrorResponse(id: requestID, code: -32600, message: "Invalid Request: jsonrpc must be '2.0'.")
                : nil
        }

        guard let method = request["method"]?.stringValue, !method.isEmpty else {
            return hasID
                ? makeErrorResponse(id: requestID, code: -32600, message: "Invalid Request: missing string 'method'.")
                : nil
        }

        let params: [String: JSONValue]
        if let rawParams = request["params"], rawParams != .null {
            guard let objectParams = rawParams.objectValue else {
                return hasID
                    ? makeErrorResponse(id: requestID, code: -32602, message: "Invalid params: expected JSON object.")
                    : nil
            }
            params = objectParams
        } else {
            params = [:]
        }

        // Notifications have no "id" member and MUST NOT receive a response.
        if !hasID {
            handleNotification(method: method, params: params)
            return nil
        }

        return handleRequest(id: requestID, method: method, params: params)
    }

    private func handleNotification(method: String, params _: [String: JSONValue]) {
        switch method {
        case "notifications/initialized", "notifications/cancelled":
            return
        default:
            logStderr("Ignoring unknown notification: \(method)")
        }
    }

    private func handleRequest(id: JSONValue, method: String, params: [String: JSONValue]) -> JSONValue {
        switch method {
        case "initialize":
            let requestedVersion = params["protocolVersion"]?.stringValue
            let negotiatedVersion: String
            if let requestedVersion, MCPConstants.supportedProtocolVersions.contains(requestedVersion) {
                negotiatedVersion = requestedVersion
            } else {
                negotiatedVersion = MCPConstants.defaultProtocolVersion
            }

            let result: JSONValue = .object([
                "protocolVersion": .string(negotiatedVersion),
                "capabilities": .object([
                    "tools": .object([:]),
                ]),
                "serverInfo": .object([
                    "name": .string(MCPConstants.serverName),
                    "version": .string(MCPConstants.serverVersion),
                ]),
                "instructions": .string(
                    "Read, create, update, append, toggle todos, and delete live macOS desktop notes in DeskNote. Every mutation persists atomically and syncs live to DeskNote.app."
                ),
            ])
            return makeSuccessResponse(id: id, result: result)

        case "ping":
            return makeSuccessResponse(id: id, result: .object([:]))

        case "tools/list":
            let result: JSONValue = .object([
                "tools": .array(executor.toolDefinitions()),
            ])
            return makeSuccessResponse(id: id, result: result)

        case "tools/call":
            guard let toolName = params["name"]?.stringValue, !toolName.isEmpty else {
                return makeErrorResponse(id: id, code: -32602, message: "Invalid params: missing tool 'name'.")
            }

            let arguments: [String: JSONValue]
            if let rawArgs = params["arguments"], rawArgs != .null {
                guard let objectArgs = rawArgs.objectValue else {
                    return makeErrorResponse(
                        id: id,
                        code: -32602,
                        message: "Invalid params: 'arguments' must be a JSON object."
                    )
                }
                arguments = objectArgs
            } else {
                arguments = [:]
            }

            do {
                guard let outputText = try executor.execute(toolName: toolName, arguments: arguments) else {
                    return makeErrorResponse(id: id, code: -32602, message: "Unknown tool: \(toolName)")
                }
                let result: JSONValue = .object([
                    "content": .array([
                        .object([
                            "type": .string("text"),
                            "text": .string(outputText),
                        ]),
                    ]),
                ])
                return makeSuccessResponse(id: id, result: result)
            } catch let error as ToolError {
                let result: JSONValue = .object([
                    "content": .array([
                        .object([
                            "type": .string("text"),
                            "text": .string(error.localizedDescription),
                        ]),
                    ]),
                    "isError": .bool(true),
                ])
                return makeSuccessResponse(id: id, result: result)
            } catch {
                return makeErrorResponse(
                    id: id,
                    code: -32603,
                    message: "Internal error: \(error.localizedDescription)"
                )
            }

        default:
            return makeErrorResponse(id: id, code: -32601, message: "Method not found: \(method)")
        }
    }

    private func makeSuccessResponse(id: JSONValue, result: JSONValue) -> JSONValue {
        .object([
            "jsonrpc": .string("2.0"),
            "id": id,
            "result": result,
        ])
    }

    private func makeErrorResponse(id: JSONValue, code: Int, message: String) -> JSONValue {
        .object([
            "jsonrpc": .string("2.0"),
            "id": id,
            "error": .object([
                "code": .int(code),
                "message": .string(message),
            ]),
        ])
    }

    private func writeResponse(_ response: JSONValue) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        do {
            var data = try encoder.encode(response)
            data.append(0x0A) // newline
            writeAll(fd: STDOUT_FILENO, data: data)
        } catch {
            logStderr("Failed to serialize JSON-RPC response: \(error.localizedDescription)")
        }
    }
}

// MARK: - Low-Level I/O Helpers

private func writeAll(fd: Int32, data: Data) {
    data.withUnsafeBytes { rawBuffer in
        guard let base = rawBuffer.baseAddress else { return }
        var offset = 0
        while offset < rawBuffer.count {
            let written = Darwin.write(fd, base.advanced(by: offset), rawBuffer.count - offset)
            if written > 0 {
                offset += written
            } else if written < 0 && errno == EINTR {
                continue
            } else {
                break
            }
        }
    }
}

private func writeStdoutText(_ text: String) {
    writeAll(fd: STDOUT_FILENO, data: Data(text.utf8))
}

private func logStderr(_ message: String) {
    writeAll(fd: STDERR_FILENO, data: Data("[DeskNoteMCP] \(message)\n".utf8))
}

// MARK: - CLI Entry Point

private enum DeskNoteMCPCLI {
    static func run() -> Int32 {
        setbuf(stdout, nil)

        let args = Array(CommandLine.arguments.dropFirst())
        if let firstArg = args.first {
            switch firstArg {
            case "--help", "-h":
                printHelp()
                return 0
            case "--version", "-v":
                writeStdoutText("\(MCPConstants.serverName) \(MCPConstants.serverVersion)\n")
                return 0
            default:
                logStderr("Unknown argument: \(firstArg). Run with --help for usage.")
                return 2
            }
        }

        let storage = DeskNoteStorage()
        let executor = DeskNoteToolExecutor(storage: storage)
        let server = MCPServer(executor: executor)
        server.run()
        return 0
    }

    private static func printHelp() {
        let storagePath = DeskNoteStorage.resolveStorageURL().path
        let help = """
        PaperieMCP (\(MCPConstants.serverName) \(MCPConstants.serverVersion))
        Local Model Context Protocol (MCP) stdio server for Paperie.

        USAGE:
          DeskNoteMCP                 Start the JSON-RPC 2.0 MCP server on stdin/stdout
          DeskNoteMCP --help, -h      Show this help message
          DeskNoteMCP --version, -v   Print server version

        ENVIRONMENT:
          \(MCPConstants.storagePathEnvKey)    Override path to notes.json (fallback: \(MCPConstants.legacyStoragePathEnvKey))
                                 (active: \(storagePath))

        TOOLS:
          list_notes       List notes sorted by updatedAt desc (optional pinned_only)
          get_note         Read full note JSON by UUID
          create_note      Create a live desktop note (tint, paper_pattern, is_pinned, is_always_on_top)
          update_note      Update fields on an existing note and sync live
          append_to_note   Append text on a new line to an existing note
          toggle_todo      Toggle - [ ] <-> - [x] by line_index or match_text
          delete_note      Delete a note and clean up orphaned attachments

        """
        writeStdoutText(help)
    }
}

exit(DeskNoteMCPCLI.run())
