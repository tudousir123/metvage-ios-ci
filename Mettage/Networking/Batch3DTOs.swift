import Foundation

// MARK: - Daily Moments / Tasks

struct DailyTaskTitleDto: Decodable, Equatable {
    let key: String
    let zh: String
    let en: String
    let ja: String
    let ko: String

    func localized(for lang: AppLanguage) -> String {
        switch lang {
        case .zhHans: return zh
        case .en: return en
        case .ja: return ja
        case .ko: return ko
        }
    }
}

struct DailyTaskItemDto: Decodable, Identifiable, Equatable {
    let taskKey: String
    let energy: Int
    let status: String
    let completed: Bool
    let completedAt: Date?
    let skipped: Bool
    let skippedAt: Date?

    var id: String { taskKey }

    var isPending: Bool {
        !completed && !skipped
    }

    init(
        taskKey: String,
        energy: Int,
        status: String? = nil,
        completed: Bool,
        completedAt: Date?,
        skipped: Bool = false,
        skippedAt: Date? = nil
    ) {
        let normalizedStatus = status?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let resolvedCompleted = completed || normalizedStatus == "completed"
        let resolvedSkipped = !resolvedCompleted && (skipped || normalizedStatus == "skipped")

        self.taskKey = taskKey
        self.energy = energy
        self.completed = resolvedCompleted
        self.completedAt = resolvedCompleted ? completedAt : nil
        self.skipped = resolvedSkipped
        self.skippedAt = resolvedSkipped ? skippedAt : nil

        if resolvedCompleted {
            self.status = "completed"
        } else if resolvedSkipped {
            self.status = "skipped"
        } else if let normalizedStatus, !normalizedStatus.isEmpty {
            self.status = normalizedStatus
        } else {
            self.status = "pending"
        }
    }

    private enum CodingKeys: String, CodingKey {
        case taskKey
        case energy
        case status
        case completed
        case completedAt
        case skipped
        case skippedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let taskKey = try container.decode(String.self, forKey: .taskKey)
        let energy = try container.decode(Int.self, forKey: .energy)
        let rawStatus = try container.decodeIfPresent(String.self, forKey: .status)
        let normalizedStatus = rawStatus?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let completed = try container.decodeIfPresent(Bool.self, forKey: .completed)
            ?? (normalizedStatus == "completed")
        let completedAt = try container.decodeIfPresent(Date.self, forKey: .completedAt)
        let skipped = try container.decodeIfPresent(Bool.self, forKey: .skipped)
            ?? (normalizedStatus == "skipped")
        let skippedAt = try container.decodeIfPresent(Date.self, forKey: .skippedAt)

        self.init(
            taskKey: taskKey,
            energy: energy,
            status: rawStatus,
            completed: completed,
            completedAt: completedAt,
            skipped: skipped,
            skippedAt: skippedAt
        )
    }
}

struct DailyTasksTodayDto: Decodable, Equatable {
    let dateKey: String
    let petId: String?
    let totalEnergy: Int
    let totalCareDays: Int
    let title: DailyTaskTitleDto
    let nextTitleEnergy: Int?
    let items: [DailyTaskItemDto]

    init(
        dateKey: String,
        petId: String? = nil,
        totalEnergy: Int,
        totalCareDays: Int,
        title: DailyTaskTitleDto,
        nextTitleEnergy: Int?,
        items: [DailyTaskItemDto]
    ) {
        self.dateKey = dateKey
        let trimmedPetId = petId?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.petId = (trimmedPetId?.isEmpty == false) ? trimmedPetId?.lowercased() : nil
        self.totalEnergy = totalEnergy
        self.totalCareDays = totalCareDays
        self.title = title
        self.nextTitleEnergy = nextTitleEnergy
        self.items = items
    }

    private enum CodingKeys: String, CodingKey {
        case dateKey
        case petId
        case totalEnergy
        case totalCareDays
        case title
        case nextTitleEnergy
        case items
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let dateKey = try container.decode(String.self, forKey: .dateKey)
        let petId = try container.decodeIfPresent(String.self, forKey: .petId)
        let totalEnergy = try container.decode(Int.self, forKey: .totalEnergy)
        let totalCareDays = try container.decode(Int.self, forKey: .totalCareDays)
        let title = try container.decode(DailyTaskTitleDto.self, forKey: .title)
        let nextTitleEnergy = try container.decodeIfPresent(Int.self, forKey: .nextTitleEnergy)
        let items = try container.decode([DailyTaskItemDto].self, forKey: .items)

        self.init(
            dateKey: dateKey,
            petId: petId,
            totalEnergy: totalEnergy,
            totalCareDays: totalCareDays,
            title: title,
            nextTitleEnergy: nextTitleEnergy,
            items: items
        )
    }
}

struct CompleteDailyTaskRequestDto: Encodable, Equatable {
    let petId: String?

    init(petId: String? = nil) {
        let trimmed = petId?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.petId = (trimmed?.isEmpty == false) ? trimmed?.lowercased() : nil
    }
}

struct SkipDailyTaskRequestDto: Encodable, Equatable {
    let petId: String?

    init(petId: String? = nil) {
        let trimmed = petId?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.petId = (trimmed?.isEmpty == false) ? trimmed?.lowercased() : nil
    }
}

// MARK: - AI Pet Mood Stickers

struct GenerateAIStickersRequestDto: Encodable {
    let sourceImageUrl: String?
    let style: String?
}

struct GenerateAIStickersResponseDto: Decodable, Equatable {
    let petId: String
    let style: String
    let stickers: PetAIMoodStickers
    let generatedAt: Date?
}

// MARK: - Inline Translation

struct TranslateRequestDto: Encodable {
    let text: String
    let targetLang: String
}

struct TranslateResponseDto: Decodable, Equatable {
    let translatedText: String
    let targetLang: String
    let cached: Bool?
    let provider: String?
}

// MARK: - Offline Fallback Data

enum Batch3FallbackData {
    static var todayTasks: DailyTasksTodayDto {
        todayTasks(petId: nil)
    }

    static func todayTasks(petId: UUID?) -> DailyTasksTodayDto {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let dateKey = formatter.string(from: Date())

        return DailyTasksTodayDto(
            dateKey: dateKey,
            petId: petId?.uuidString.lowercased(),
            totalEnergy: petId == nil ? 120 : 0,
            totalCareDays: petId == nil ? 5 : 0,
            title: DailyTaskTitleDto(
                key: petId == nil ? "park_regular" : "new_companion",
                zh: petId == nil ? "公园常客" : "初识伙伴",
                en: petId == nil ? "Park Regular" : "New Companion",
                ja: petId == nil ? "公園の常連" : "はじめまして",
                ko: petId == nil ? "공원 단골" : "새로운 친구"
            ),
            nextTitleEnergy: petId == nil ? 200 : 50,
            items: [
                DailyTaskItemDto(
                    taskKey: "mood_checkin",
                    energy: 15,
                    completed: petId == nil,
                    completedAt: petId == nil ? Date() : nil
                ),
                DailyTaskItemDto(
                    taskKey: "share_or_walk",
                    energy: 25,
                    completed: false,
                    completedAt: nil
                ),
                DailyTaskItemDto(
                    taskKey: "pet_interact",
                    energy: 20,
                    completed: false,
                    completedAt: nil
                )
            ]
        )
    }
}
