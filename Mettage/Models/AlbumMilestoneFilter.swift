import Foundation

/// Pure-Swift milestone filter for the yearly/monthly Growth Album.
/// Preserves input order and original post visibility without mutation.
enum AlbumMilestoneFilter: String, CaseIterable, Identifiable, Equatable {
    case all
    case birthday
    case gotchaDay
    case firstOuting

    var id: String { rawValue }

    struct Candidate: Equatable {
        let id: UUID
        let createdAt: Date
        let content: String
        let locationTag: String
        let visibilityRawValue: String
    }

    var symbolName: String {
        switch self {
        case .all: return "sparkles"
        case .birthday: return "birthday.cake.fill"
        case .gotchaDay: return "house.fill"
        case .firstOuting: return "figure.walk"
        }
    }

    func title(isChinese: Bool) -> String {
        switch self {
        case .all:
            return isChinese ? "全部" : "All"
        case .birthday:
            return isChinese ? "生日纪念" : "Birthday"
        case .gotchaDay:
            return isChinese ? "到家纪念" : "Gotcha Day"
        case .firstOuting:
            return isChinese ? "出游纪念" : "Outings"
        }
    }

    private static let birthdayKeywords: [String] = [
        "生日", "周岁", "破壳日", "过生", "蛋糕", "蜡烛",
        "birthday", "bday", "b-day", "born day", "birthday cake"
    ]

    private static let gotchaKeywords: [String] = [
        "到家", "回家", "接回家", "领养", "收养", "初遇", "第一天",
        "陪伴", "纪念日", "周年", "满月",
        "gotcha", "adopt", "adopted", "adoption", "welcome home",
        "brought home", "first day", "anniversary"
    ]

    private static let outingKeywords: [String] = [
        "出游", "遛", "散步", "公园", "郊游", "露营", "海边", "沙滩",
        "旅行", "旅游", "自驾", "外出", "出门", "户外", "草坪", "爬山", "踏青", "咖啡馆",
        "outing", "walk", "walking", "park", "beach", "trip", "travel",
        "camp", "camping", "hike", "hiking", "outdoor", "stroll", "picnic", "cafe", "café"
    ]

    func filter(
        _ candidates: [Candidate],
        petBirthday: Date? = nil,
        petCreatedAt: Date? = nil,
        calendar: Calendar = .current
    ) -> [Candidate] {
        guard !candidates.isEmpty else { return [] }
        switch self {
        case .all:
            return candidates
        case .birthday:
            return candidates.filter { matchesBirthday($0, petBirthday: petBirthday, calendar: calendar) }
        case .gotchaDay:
            let earliestId = candidates.min { lhs, rhs in
                if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
                return lhs.id.uuidString < rhs.id.uuidString
            }?.id
            return candidates.filter {
                matchesGotchaDay(
                    $0,
                    earliestCandidateId: earliestId,
                    petCreatedAt: petCreatedAt,
                    calendar: calendar
                )
            }
        case .firstOuting:
            return candidates.filter { matchesFirstOuting($0) }
        }
    }

    func matchingIds(
        from candidates: [Candidate],
        petBirthday: Date? = nil,
        petCreatedAt: Date? = nil,
        calendar: Calendar = .current
    ) -> Set<UUID> {
        Set(
            filter(
                candidates,
                petBirthday: petBirthday,
                petCreatedAt: petCreatedAt,
                calendar: calendar
            ).map(\.id)
        )
    }

    // MARK: - Matchers

    private func matchesBirthday(
        _ candidate: Candidate,
        petBirthday: Date?,
        calendar: Calendar
    ) -> Bool {
        if containsKeyword(candidate.content, keywords: Self.birthdayKeywords) {
            return true
        }
        guard let petBirthday else { return false }
        return isWithinBirthdayWindow(
            candidateDate: candidate.createdAt,
            birthday: petBirthday,
            windowDays: 3,
            calendar: calendar
        )
    }

    private func matchesGotchaDay(
        _ candidate: Candidate,
        earliestCandidateId: UUID?,
        petCreatedAt: Date?,
        calendar: Calendar
    ) -> Bool {
        if containsKeyword(candidate.content, keywords: Self.gotchaKeywords) {
            return true
        }
        if let petCreatedAt {
            let anchorStart = calendar.startOfDay(for: petCreatedAt)
            let postStart = calendar.startOfDay(for: candidate.createdAt)
            if let days = calendar.dateComponents([.day], from: anchorStart, to: postStart).day,
               (-1...30).contains(days) {
                return true
            }
            return false
        }
        return candidate.id == earliestCandidateId
    }

    private func matchesFirstOuting(_ candidate: Candidate) -> Bool {
        if !candidate.locationTag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return true
        }
        return containsKeyword(candidate.content, keywords: Self.outingKeywords)
    }

    private func containsKeyword(_ text: String, keywords: [String]) -> Bool {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return false }
        return keywords.contains { normalized.contains($0) }
    }

    private func isWithinBirthdayWindow(
        candidateDate: Date,
        birthday: Date,
        windowDays: Int,
        calendar: Calendar
    ) -> Bool {
        let candidateStart = calendar.startOfDay(for: candidateDate)
        let candidateYear = calendar.component(.year, from: candidateStart)
        let bdayComps = calendar.dateComponents([.month, .day], from: birthday)
        guard let bdayMonth = bdayComps.month, let bdayDay = bdayComps.day else {
            return false
        }

        // Check adjacent years as well to support year-boundary birthdays (e.g. Dec 31 / Jan 1).
        for year in (candidateYear - 1)...(candidateYear + 1) {
            var comps = DateComponents()
            comps.year = year
            comps.month = bdayMonth
            comps.day = bdayDay

            let anniversaryDate: Date?
            if let exact = calendar.date(from: comps),
               calendar.component(.month, from: exact) == bdayMonth,
               calendar.component(.day, from: exact) == bdayDay {
                anniversaryDate = exact
            } else if bdayMonth == 2 && bdayDay == 29 {
                // Non-leap year fallback for Feb 29 birthdays: Feb 28.
                comps.day = 28
                anniversaryDate = calendar.date(from: comps)
            } else {
                anniversaryDate = nil
            }

            guard let anniversaryDate else { continue }
            let anniversaryStart = calendar.startOfDay(for: anniversaryDate)
            if let diff = calendar.dateComponents([.day], from: anniversaryStart, to: candidateStart).day,
               abs(diff) <= windowDays {
                return true
            }
        }
        return false
    }
}
