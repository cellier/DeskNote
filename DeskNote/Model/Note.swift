import CoreGraphics
import Foundation
import Observation

@Observable
@MainActor
final class PanelInteractionState {
    var isDragging: Bool = false
    var dragTiltDegrees: Double = 0
}

struct NoteFrame: Codable, Equatable, Sendable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    init(_ rect: CGRect) {
        self.x = rect.origin.x
        self.y = rect.origin.y
        self.width = rect.size.width
        self.height = rect.size.height
    }

    var cgRect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }
}

enum DockedEdge: String, Codable, Sendable {
    case left
    case right
    case top
}

struct Note: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var content: String
    var isPinned: Bool
    var frame: NoteFrame?
    var tint: NoteTint
    var paperPattern: PaperPattern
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
        tint = try container.decodeIfPresent(NoteTint.self, forKey: .tint) ?? .neutral
        paperPattern = try container.decodeIfPresent(PaperPattern.self, forKey: .paperPattern) ?? .plain
        isAlwaysOnTop = try container.decodeIfPresent(Bool.self, forKey: .isAlwaysOnTop) ?? true
        dockedEdge = try container.decodeIfPresent(DockedEdge.self, forKey: .dockedEdge)
        undockedFrame = try container.decodeIfPresent(NoteFrame.self, forKey: .undockedFrame)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
    }

    /// Clean single-line summary extracted from the first non-empty line,
    /// stripping leading Markdown markers so list rows stay scannable.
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

    private static func stripLeadingMarkdown(from line: String) -> String {
        var text = line

        // Headings: #, ##, ###
        if let range = text.range(of: #"^#{1,6}\s+"#, options: .regularExpression) {
            text.removeSubrange(range)
        }

        // Todo checkboxes: - [ ] / - [x] / * [ ]
        if let range = text.range(of: #"^[-*+]\s+\[[ xX]\]\s*"#, options: .regularExpression) {
            text.removeSubrange(range)
        } else if let range = text.range(of: #"^[-*+]\s+"#, options: .regularExpression) {
            // Unordered list bullet
            text.removeSubrange(range)
        } else if let range = text.range(of: #"^\d+\.\s+"#, options: .regularExpression) {
            // Ordered list number
            text.removeSubrange(range)
        }

        return text.trimmingCharacters(in: .whitespaces)
    }
}
