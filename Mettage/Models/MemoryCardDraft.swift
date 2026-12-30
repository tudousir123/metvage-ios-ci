import Foundation

/// Visual card theme for locally rendered editable memory cards.
enum MemoryCardStyle: String, Codable, CaseIterable, Identifiable, Equatable {
    case warmCream = "warm_cream"
    case oliveClassic = "olive_classic"
    case softMist = "soft_mist"

    var id: String { rawValue }

    func displayName(isChinese: Bool) -> String {
        switch self {
        case .warmCream:
            return isChinese ? "奶油暖纸" : "Warm Cream"
        case .oliveClassic:
            return isChinese ? "橄榄经典" : "Olive Classic"
        case .softMist:
            return isChinese ? "柔雾相纸" : "Soft Mist"
        }
    }

    func displayName(zh: Bool, langCode: String) -> String {
        switch langCode.lowercased() {
        case "ja":
            switch self {
            case .warmCream: return "クリーム紙"
            case .oliveClassic: return "オリーブ定番"
            case .softMist: return "やわらか写真紙"
            }
        case "ko":
            switch self {
            case .warmCream: return "크림 페이퍼"
            case .oliveClassic: return "올리브 클래식"
            case .softMist: return "소프트 포토지"
            }
        default:
            return displayName(isChinese: zh)
        }
    }
}

/// Visibility provenance of a memory card draft.
/// Defaults to `.private` and never auto-publishes or escalates visibility.
enum MemoryCardVisibility: String, Codable, Equatable {
    case `private` = "private"
    case `public` = "public"

    init(rawVisibility: String?) {
        switch rawVisibility?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "public":
            self = .public
        default:
            self = .private
        }
    }
}

enum MemoryCardExportEligibility: Equatable {
    case ready
    case emptyTitle

    var isEligible: Bool {
        self == .ready
    }
}

/// Pure-Swift editable memory card draft.
/// Strictly preserves original visibility (default `.private`) and never auto-publishes.
struct MemoryCardDraft: Identifiable, Equatable {
    static let maxTitleLength: Int = 40
    static let maxNoteLength: Int = 240

    let id: UUID
    let petName: String
    let date: Date
    let taskKey: String?
    let photoReference: String?
    let originalTitle: String
    let originalNote: String
    let originalStyle: MemoryCardStyle
    let originalVisibility: MemoryCardVisibility

    private(set) var title: String
    private(set) var note: String
    private(set) var style: MemoryCardStyle

    /// Memory cards are strictly local-save / user-initiated manual share only.
    let allowsAutoPublish: Bool = false

    init(
        id: UUID = UUID(),
        petName: String,
        date: Date = Date(),
        taskKey: String? = nil,
        title: String,
        note: String = "",
        photoReference: String? = nil,
        originalVisibility: MemoryCardVisibility = .private,
        style: MemoryCardStyle = .warmCream
    ) {
        self.id = id
        self.petName = petName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.date = date
        self.taskKey = taskKey

        let trimmedPhoto = photoReference?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.photoReference = (trimmedPhoto?.isEmpty == false) ? trimmedPhoto : nil

        let normalizedTitle = Self.clampedTitle(title.trimmingCharacters(in: .whitespacesAndNewlines))
        let normalizedNote = Self.clampedNote(note.trimmingCharacters(in: .whitespacesAndNewlines))

        self.originalTitle = normalizedTitle
        self.originalNote = normalizedNote
        self.originalStyle = style
        self.originalVisibility = originalVisibility

        self.title = normalizedTitle
        self.note = normalizedNote
        self.style = style
    }

    /// Always equals `originalVisibility`; drafts never upgrade `.private` to `.public`.
    var visibility: MemoryCardVisibility {
        originalVisibility
    }

    /// Invariant confirming the draft preserves its original visibility and never auto-publishes.
    var preservesOriginalVisibility: Bool {
        visibility == originalVisibility && !allowsAutoPublish
    }

    /// Memory cards always require explicit local save or manual user share.
    var requiresExplicitManualShare: Bool {
        !allowsAutoPublish
    }

    var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var trimmedNote: String {
        note.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var exportEligibility: MemoryCardExportEligibility {
        trimmedTitle.isEmpty ? .emptyTitle : .ready
    }

    var hasUnsavedEdits: Bool {
        trimmedTitle != originalTitle
            || trimmedNote != originalNote
            || style != originalStyle
    }

    var remainingTitleCharacters: Int {
        max(0, Self.maxTitleLength - title.count)
    }

    var remainingNoteCharacters: Int {
        max(0, Self.maxNoteLength - note.count)
    }

    static func clampedTitle(_ raw: String) -> String {
        let singleLine = raw
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
        return String(singleLine.prefix(maxTitleLength))
    }

    static func clampedNote(_ raw: String) -> String {
        String(raw.prefix(maxNoteLength))
    }

    mutating func updateTitle(_ newValue: String) {
        title = Self.clampedTitle(newValue)
    }

    mutating func updateNote(_ newValue: String) {
        note = Self.clampedNote(newValue)
    }

    mutating func selectStyle(_ newStyle: MemoryCardStyle) {
        style = newStyle
    }

    mutating func resetEdits() {
        title = originalTitle
        note = originalNote
        style = originalStyle
    }
}
