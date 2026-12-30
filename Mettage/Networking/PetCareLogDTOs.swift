import Foundation

// MARK: - Pet Care Category & Filter

/// Care log category constrained by backend CHECK:
/// `'vaccine' | 'deworming' | 'checkup' | 'grooming' | 'medication'`.
enum PetCareCategory: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case vaccine
    case deworming
    case checkup
    case grooming
    case medication

    var id: String { rawValue }

    var zhLabel: String {
        switch self {
        case .vaccine:
            return "疫苗"
        case .deworming:
            return "驱虫"
        case .checkup:
            return "体检"
        case .grooming:
            return "洗护"
        case .medication:
            return "用药"
        }
    }

    var enLabel: String {
        switch self {
        case .vaccine:
            return "Vaccine"
        case .deworming:
            return "Deworming"
        case .checkup:
            return "Checkup"
        case .grooming:
            return "Grooming"
        case .medication:
            return "Medication"
        }
    }

    func label(isChinese: Bool) -> String {
        isChinese ? zhLabel : enLabel
    }

    var sfSymbol: String {
        switch self {
        case .vaccine:
            return "syringe"
        case .deworming:
            return "shield.lefthalf.filled"
        case .checkup:
            return "stethoscope"
        case .grooming:
            return "scissors"
        case .medication:
            return "pills"
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard let parsed = PetCareCategory(rawValue: raw) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unknown PetCareCategory: \(raw)"
            )
        }
        self = parsed
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// Filter value for `GET /api/v1/pets/:petId/care-records?category=...`.
enum PetCareCategoryFilter: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case all
    case vaccine
    case deworming
    case checkup
    case grooming
    case medication

    var id: String { rawValue }

    var category: PetCareCategory? {
        switch self {
        case .all:
            return nil
        case .vaccine:
            return .vaccine
        case .deworming:
            return .deworming
        case .checkup:
            return .checkup
        case .grooming:
            return .grooming
        case .medication:
            return .medication
        }
    }

    init(category: PetCareCategory?) {
        guard let category else {
            self = .all
            return
        }
        switch category {
        case .vaccine:
            self = .vaccine
        case .deworming:
            self = .deworming
        case .checkup:
            self = .checkup
        case .grooming:
            self = .grooming
        case .medication:
            self = .medication
        }
    }

    var zhLabel: String {
        switch self {
        case .all:
            return "全部"
        default:
            return category?.zhLabel ?? "全部"
        }
    }

    var enLabel: String {
        switch self {
        case .all:
            return "All"
        default:
            return category?.enLabel ?? "All"
        }
    }

    func label(isChinese: Bool) -> String {
        isChinese ? zhLabel : enLabel
    }

    var sfSymbol: String {
        switch self {
        case .all:
            return "square.grid.2x2"
        default:
            return category?.sfSymbol ?? "square.grid.2x2"
        }
    }

    func matches(_ careCategory: PetCareCategory) -> Bool {
        guard let target = category else { return true }
        return target == careCategory
    }

    func matches(_ record: PetCareRecordDto) -> Bool {
        matches(record.category)
    }
}

// MARK: - Pet Care Due Status

/// Reminder status matching contract §2.1:
/// - `nextDueAt == nil` -> `.none`
/// - `nextDueAt < referenceDate` -> `.overdue`
/// - `nextDueAt <= referenceDate + 7 days` -> `.dueSoon`
/// - otherwise -> `.upcoming`
enum PetCareDueStatus: String, CaseIterable, Codable, Hashable, Sendable {
    case overdue
    case dueSoon = "due_soon"
    case upcoming
    case none

    static let dueSoonWindowSeconds: TimeInterval = 7 * 24 * 60 * 60

    static func compute(nextDueAt: Date?, referenceDate: Date = Date()) -> PetCareDueStatus {
        guard let nextDueAt else { return .none }
        if nextDueAt < referenceDate {
            return .overdue
        }
        if nextDueAt <= referenceDate.addingTimeInterval(dueSoonWindowSeconds) {
            return .dueSoon
        }
        return .upcoming
    }

    var isReminderUrgent: Bool {
        self == .overdue || self == .dueSoon
    }

    var zhLabel: String {
        switch self {
        case .overdue:
            return "已逾期"
        case .dueSoon:
            return "即将到期"
        case .upcoming:
            return "待到期"
        case .none:
            return "无提醒"
        }
    }

    var enLabel: String {
        switch self {
        case .overdue:
            return "Overdue"
        case .dueSoon:
            return "Due Soon"
        case .upcoming:
            return "Upcoming"
        case .none:
            return "No Reminder"
        }
    }

    func label(isChinese: Bool) -> String {
        isChinese ? zhLabel : enLabel
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""
        switch raw {
        case "overdue":
            self = .overdue
        case "due_soon", "duesoon":
            self = .dueSoon
        case "upcoming":
            self = .upcoming
        case "none", "":
            self = .none
        default:
            self = .none
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

// MARK: - Explicit Nullable Patch Field

/// Tri-state patch wrapper for PATCH requests so untouched fields are omitted from JSON,
/// whereas explicitly cleared nullable fields encode as JSON `null`.
enum OptionalNullablePatch<Value: Equatable & Sendable>: Equatable, Sendable {
    case unchanged
    case set(Value)
    case clear

    var isModified: Bool {
        if case .unchanged = self {
            return false
        }
        return true
    }

    static func replacing(with value: Value?) -> OptionalNullablePatch<Value> {
        if let value {
            return .set(value)
        }
        return .clear
    }
}

// MARK: - Microsecond-Precision ISO-8601 Timestamp Parser

/// Lossless ISO-8601 UTC / offset timestamp parser that extracts microsecond-precision
/// Unix epoch integers (`Int64`) alongside Foundation `Date`, avoiding millisecond truncation
/// in `ISO8601DateFormatter` when tie-breaking records created within the same millisecond.
enum PetCareTimestampParser {
    struct ParsedTimestamp: Equatable, Sendable {
        let date: Date
        let epochMicros: Int64
    }

    /// Parses ISO-8601 timestamps with 0–6+ fractional digits (right-padded to 6 when shorter,
    /// truncated to microseconds when longer) and `Z` / `±HH:MM` / `±HHMM` / `±HH` offsets.
    static func parse(_ raw: String) -> ParsedTimestamp? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let bytes = Array(trimmed.utf8)
        guard bytes.count >= 20 else { return nil }

        // YYYY-MM-DD(T|t| )HH:MM:SS
        guard bytes[4] == 0x2D, // '-'
              bytes[7] == 0x2D, // '-'
              bytes[10] == 0x54 || bytes[10] == 0x74 || bytes[10] == 0x20, // 'T', 't', ' '
              bytes[13] == 0x3A, // ':'
              bytes[16] == 0x3A  // ':'
        else {
            return nil
        }

        guard let year = readDigits(bytes, start: 0, count: 4),
              let month = readDigits(bytes, start: 5, count: 2),
              let day = readDigits(bytes, start: 8, count: 2),
              let hour = readDigits(bytes, start: 11, count: 2),
              let minute = readDigits(bytes, start: 14, count: 2),
              let second = readDigits(bytes, start: 17, count: 2)
        else {
            return nil
        }

        guard (1...9999).contains(year),
              (1...12).contains(month),
              (1...daysInMonth(year: year, month: month)).contains(day),
              (0...23).contains(hour),
              (0...59).contains(minute),
              (0...59).contains(second)
        else {
            return nil
        }

        var index = 19
        var micros: Int64 = 0
        if index < bytes.count, bytes[index] == 0x2E { // '.'
            index += 1
            var fracCount = 0
            while index < bytes.count, bytes[index] >= 0x30, bytes[index] <= 0x39 {
                if fracCount < 6 {
                    micros = micros * 10 + Int64(bytes[index] - 0x30)
                }
                fracCount += 1
                index += 1
            }
            guard fracCount > 0 else { return nil }
            if fracCount < 6 {
                for _ in fracCount..<6 {
                    micros *= 10
                }
            }
        }

        guard index < bytes.count else { return nil }
        let offsetSeconds: Int64
        if bytes[index] == 0x5A || bytes[index] == 0x7A { // 'Z' or 'z'
            index += 1
            guard index == bytes.count else { return nil }
            offsetSeconds = 0
        } else if bytes[index] == 0x2B || bytes[index] == 0x2D { // '+' or '-'
            let sign: Int64 = bytes[index] == 0x2B ? 1 : -1
            index += 1
            guard let tzHour = readDigits(bytes, start: index, count: 2),
                  (0...23).contains(tzHour)
            else {
                return nil
            }
            index += 2
            var tzMinute = 0
            if index < bytes.count {
                if bytes[index] == 0x3A { // ':'
                    index += 1
                }
                guard let parsedMinute = readDigits(bytes, start: index, count: 2),
                      (0...59).contains(parsedMinute)
                else {
                    return nil
                }
                tzMinute = parsedMinute
                index += 2
            }
            guard index == bytes.count else { return nil }
            offsetSeconds = sign * (Int64(tzHour) * 3_600 + Int64(tzMinute) * 60)
        } else {
            return nil
        }

        let days = daysFromCivil(year: year, month: month, day: day)
        let utcSeconds = days * 86_400
            + Int64(hour) * 3_600
            + Int64(minute) * 60
            + Int64(second)
            - offsetSeconds

        let (secMicros, mulOverflow) = utcSeconds.multipliedReportingOverflow(by: 1_000_000)
        guard !mulOverflow else { return nil }
        let (epochMicros, addOverflow) = secMicros.addingReportingOverflow(micros)
        guard !addOverflow else { return nil }

        let date = Date(timeIntervalSince1970: Double(utcSeconds) + Double(micros) / 1_000_000.0)
        return ParsedTimestamp(date: date, epochMicros: epochMicros)
    }

    static func epochMicros(from date: Date) -> Int64 {
        let seconds = date.timeIntervalSince1970
        guard seconds.isFinite else { return 0 }
        let scaled = (seconds * 1_000_000.0).rounded()
        if scaled >= Double(Int64.max) { return Int64.max }
        if scaled <= Double(Int64.min) { return Int64.min }
        return Int64(scaled)
    }

    private static func readDigits(_ bytes: [UInt8], start: Int, count: Int) -> Int? {
        guard start + count <= bytes.count else { return nil }
        var value = 0
        for offset in 0..<count {
            let byte = bytes[start + offset]
            guard byte >= 0x30, byte <= 0x39 else { return nil }
            value = value * 10 + Int(byte - 0x30)
        }
        return value
    }

    private static func isLeapYear(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
    }

    private static func daysInMonth(year: Int, month: Int) -> Int {
        switch month {
        case 1, 3, 5, 7, 8, 10, 12:
            return 31
        case 4, 6, 9, 11:
            return 30
        case 2:
            return isLeapYear(year) ? 29 : 28
        default:
            return 0
        }
    }

    /// Howard Hinnant's proleptic Gregorian civil-to-days algorithm (days since 1970-01-01).
    private static func daysFromCivil(year: Int, month: Int, day: Int) -> Int64 {
        let y = Int64(month <= 2 ? year - 1 : year)
        let era: Int64 = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let m = Int64(month)
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + Int64(day) - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }
}

// MARK: - Shared Coding Helpers

private enum PetCareCodingHelper {
    static func decodeRequiredTimestamp<CamelKey: CodingKey, SnakeKey: CodingKey>(
        camel: KeyedDecodingContainer<CamelKey>,
        camelKey: CamelKey,
        snake: KeyedDecodingContainer<SnakeKey>,
        snakeKey: SnakeKey
    ) throws -> PetCareTimestampParser.ParsedTimestamp {
        if let parsed = decodeOptionalTimestamp(
            camel: camel,
            camelKey: camelKey,
            snake: snake,
            snakeKey: snakeKey
        ) {
            return parsed
        }
        throw DecodingError.keyNotFound(
            camelKey,
            DecodingError.Context(
                codingPath: camel.codingPath,
                debugDescription: "Missing or unparseable required ISO-8601 date for key \(camelKey.stringValue)"
            )
        )
    }

    static func decodeOptionalTimestamp<CamelKey: CodingKey, SnakeKey: CodingKey>(
        camel: KeyedDecodingContainer<CamelKey>,
        camelKey: CamelKey,
        snake: KeyedDecodingContainer<SnakeKey>,
        snakeKey: SnakeKey
    ) -> PetCareTimestampParser.ParsedTimestamp? {
        if camel.contains(camelKey) {
            return decodeOptionalTimestampValue(from: camel, forKey: camelKey)
        }
        if snake.contains(snakeKey) {
            return decodeOptionalTimestampValue(from: snake, forKey: snakeKey)
        }
        return nil
    }

    private static func decodeOptionalTimestampValue<K: CodingKey>(
        from container: KeyedDecodingContainer<K>,
        forKey key: K
    ) -> PetCareTimestampParser.ParsedTimestamp? {
        if (try? container.decodeNil(forKey: key)) == true {
            return nil
        }
        if let raw = try? container.decode(String.self, forKey: key) {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return nil }
            if let exact = PetCareTimestampParser.parse(trimmed) {
                return exact
            }
            if let fallback = ISO8601DateFormatter.parseFlexible(trimmed) {
                return PetCareTimestampParser.ParsedTimestamp(
                    date: fallback,
                    epochMicros: PetCareTimestampParser.epochMicros(from: fallback)
                )
            }
            return nil
        }
        if let date = try? container.decode(Date.self, forKey: key) {
            return PetCareTimestampParser.ParsedTimestamp(
                date: date,
                epochMicros: PetCareTimestampParser.epochMicros(from: date)
            )
        }
        return nil
    }

    static func decodeString<CamelKey: CodingKey, SnakeKey: CodingKey>(
        camel: KeyedDecodingContainer<CamelKey>,
        camelKey: CamelKey,
        snake: KeyedDecodingContainer<SnakeKey>,
        snakeKey: SnakeKey
    ) throws -> String? {
        if camel.contains(camelKey) {
            return try camel.decodeIfPresent(String.self, forKey: camelKey)
        }
        return try snake.decodeIfPresent(String.self, forKey: snakeKey)
    }

    static func decodeInt<CamelKey: CodingKey, SnakeKey: CodingKey>(
        camel: KeyedDecodingContainer<CamelKey>,
        camelKey: CamelKey,
        snake: KeyedDecodingContainer<SnakeKey>,
        snakeKey: SnakeKey
    ) throws -> Int? {
        if camel.contains(camelKey) {
            return try camel.decodeIfPresent(Int.self, forKey: camelKey)
        }
        return try snake.decodeIfPresent(Int.self, forKey: snakeKey)
    }

    static func decodeBool<CamelKey: CodingKey, SnakeKey: CodingKey>(
        camel: KeyedDecodingContainer<CamelKey>,
        camelKey: CamelKey,
        snake: KeyedDecodingContainer<SnakeKey>,
        snakeKey: SnakeKey
    ) throws -> Bool? {
        if camel.contains(camelKey) {
            return try camel.decodeIfPresent(Bool.self, forKey: camelKey)
        }
        return try snake.decodeIfPresent(Bool.self, forKey: snakeKey)
    }

    static func decodeDouble<CamelKey: CodingKey, SnakeKey: CodingKey>(
        camel: KeyedDecodingContainer<CamelKey>,
        camelKey: CamelKey,
        snake: KeyedDecodingContainer<SnakeKey>,
        snakeKey: SnakeKey
    ) -> Double? {
        if camel.contains(camelKey) {
            return decodeOptionalDoubleValue(from: camel, forKey: camelKey)
        }
        if snake.contains(snakeKey) {
            return decodeOptionalDoubleValue(from: snake, forKey: snakeKey)
        }
        return nil
    }

    private static func decodeOptionalDoubleValue<K: CodingKey>(
        from container: KeyedDecodingContainer<K>,
        forKey key: K
    ) -> Double? {
        if (try? container.decodeNil(forKey: key)) == true {
            return nil
        }
        if let value = try? container.decode(Double.self, forKey: key) {
            return value.isFinite ? value : nil
        }
        if let intValue = try? container.decode(Int.self, forKey: key) {
            return Double(intValue)
        }
        if let strValue = try? container.decode(String.self, forKey: key) {
            let trimmed = strValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if let parsed = Double(trimmed), parsed.isFinite {
                return parsed
            }
        }
        return nil
    }

    static func encodeISO8601(_ date: Date) -> String {
        ISO8601DateFormatter.withFractional.string(from: date)
    }

    static func normalizeOptionalText(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    static func roundTwoDecimals(_ value: Double) -> Double {
        guard value.isFinite else { return value }
        return (value * 100.0).rounded() / 100.0
    }
}

// MARK: - Pet Care Record DTOs

struct PetCareRecordDto: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let petId: String
    let category: PetCareCategory
    let title: String
    let performedAt: Date
    let performedAtMicros: Int64
    let nextDueAt: Date?
    let nextDueAtMicros: Int64?
    let dueStatus: PetCareDueStatus
    let clinicName: String?
    let note: String?
    let createdByUserId: Int
    let createdByDisplayName: String
    let createdAt: Date
    let createdAtMicros: Int64
    let updatedAt: Date
    let updatedAtMicros: Int64

    var recordUUID: UUID? {
        UUID(uuidString: id.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var petUUID: UUID? {
        UUID(uuidString: petId.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var createdByUserUUID: UUID? {
        guard createdByUserId > 0 else { return nil }
        return RemoteIDMapper.userUUID(from: createdByUserId)
    }

    func computedDueStatus(referenceDate: Date = Date()) -> PetCareDueStatus {
        PetCareDueStatus.compute(nextDueAt: nextDueAt, referenceDate: referenceDate)
    }

    init(
        id: String,
        petId: String,
        category: PetCareCategory,
        title: String,
        performedAt: Date,
        nextDueAt: Date? = nil,
        dueStatus: PetCareDueStatus? = nil,
        clinicName: String? = nil,
        note: String? = nil,
        createdByUserId: Int = 0,
        createdByDisplayName: String = "",
        createdAt: Date = Date(timeIntervalSince1970: 0),
        updatedAt: Date = Date(timeIntervalSince1970: 0),
        performedAtMicros: Int64? = nil,
        createdAtMicros: Int64? = nil,
        nextDueAtMicros: Int64? = nil,
        updatedAtMicros: Int64? = nil
    ) {
        self.id = id
        self.petId = petId
        self.category = category
        self.title = title
        self.performedAt = performedAt
        self.performedAtMicros = performedAtMicros ?? PetCareTimestampParser.epochMicros(from: performedAt)
        self.nextDueAt = nextDueAt
        self.nextDueAtMicros = nextDueAt.map { nextDueAtMicros ?? PetCareTimestampParser.epochMicros(from: $0) }
        self.dueStatus = dueStatus ?? PetCareDueStatus.compute(nextDueAt: nextDueAt)
        self.clinicName = PetCareCodingHelper.normalizeOptionalText(clinicName)
        self.note = PetCareCodingHelper.normalizeOptionalText(note)
        self.createdByUserId = createdByUserId
        self.createdByDisplayName = createdByDisplayName
        self.createdAt = createdAt
        self.createdAtMicros = createdAtMicros ?? PetCareTimestampParser.epochMicros(from: createdAt)
        self.updatedAt = updatedAt
        self.updatedAtMicros = updatedAtMicros ?? PetCareTimestampParser.epochMicros(from: updatedAt)
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case petId
        case category
        case title
        case performedAt
        case nextDueAt
        case dueStatus
        case clinicName
        case note
        case createdByUserId
        case createdByDisplayName
        case createdAt
        case updatedAt
    }

    private enum SnakeCodingKeys: String, CodingKey {
        case petId = "pet_id"
        case performedAt = "performed_at"
        case nextDueAt = "next_due_at"
        case dueStatus = "due_status"
        case clinicName = "clinic_name"
        case createdByUserId = "created_by_user_id"
        case createdByDisplayName = "created_by_display_name"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    init(from decoder: Decoder) throws {
        let camel = try decoder.container(keyedBy: CodingKeys.self)
        let snake = try decoder.container(keyedBy: SnakeCodingKeys.self)

        id = try camel.decode(String.self, forKey: .id)
        petId = try PetCareCodingHelper.decodeString(
            camel: camel,
            camelKey: .petId,
            snake: snake,
            snakeKey: .petId
        ) ?? ""
        category = try camel.decode(PetCareCategory.self, forKey: .category)
        title = try camel.decode(String.self, forKey: .title)
        let parsedPerformed = try PetCareCodingHelper.decodeRequiredTimestamp(
            camel: camel,
            camelKey: .performedAt,
            snake: snake,
            snakeKey: .performedAt
        )
        performedAt = parsedPerformed.date
        performedAtMicros = parsedPerformed.epochMicros

        let parsedNextDue = PetCareCodingHelper.decodeOptionalTimestamp(
            camel: camel,
            camelKey: .nextDueAt,
            snake: snake,
            snakeKey: .nextDueAt
        )
        nextDueAt = parsedNextDue?.date
        nextDueAtMicros = parsedNextDue?.epochMicros

        if camel.contains(.dueStatus),
           let decodedStatus = try camel.decodeIfPresent(PetCareDueStatus.self, forKey: .dueStatus) {
            dueStatus = decodedStatus
        } else if snake.contains(.dueStatus),
                  let decodedStatus = try snake.decodeIfPresent(PetCareDueStatus.self, forKey: .dueStatus) {
            dueStatus = decodedStatus
        } else {
            dueStatus = PetCareDueStatus.compute(nextDueAt: nextDueAt)
        }

        clinicName = PetCareCodingHelper.normalizeOptionalText(
            try PetCareCodingHelper.decodeString(
                camel: camel,
                camelKey: .clinicName,
                snake: snake,
                snakeKey: .clinicName
            )
        )
        note = PetCareCodingHelper.normalizeOptionalText(
            try camel.decodeIfPresent(String.self, forKey: .note)
        )
        createdByUserId = try PetCareCodingHelper.decodeInt(
            camel: camel,
            camelKey: .createdByUserId,
            snake: snake,
            snakeKey: .createdByUserId
        ) ?? 0
        createdByDisplayName = try PetCareCodingHelper.decodeString(
            camel: camel,
            camelKey: .createdByDisplayName,
            snake: snake,
            snakeKey: .createdByDisplayName
        ) ?? ""
        let parsedCreated = PetCareCodingHelper.decodeOptionalTimestamp(
            camel: camel,
            camelKey: .createdAt,
            snake: snake,
            snakeKey: .createdAt
        ) ?? parsedPerformed
        createdAt = parsedCreated.date
        createdAtMicros = parsedCreated.epochMicros

        let parsedUpdated = PetCareCodingHelper.decodeOptionalTimestamp(
            camel: camel,
            camelKey: .updatedAt,
            snake: snake,
            snakeKey: .updatedAt
        ) ?? parsedCreated
        updatedAt = parsedUpdated.date
        updatedAtMicros = parsedUpdated.epochMicros
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(petId, forKey: .petId)
        try container.encode(category, forKey: .category)
        try container.encode(title, forKey: .title)
        try container.encode(PetCareCodingHelper.encodeISO8601(performedAt), forKey: .performedAt)
        if let nextDueAt {
            try container.encode(PetCareCodingHelper.encodeISO8601(nextDueAt), forKey: .nextDueAt)
        } else {
            try container.encodeNil(forKey: .nextDueAt)
        }
        try container.encode(dueStatus, forKey: .dueStatus)
        try container.encodeIfPresent(clinicName, forKey: .clinicName)
        try container.encodeIfPresent(note, forKey: .note)
        try container.encode(createdByUserId, forKey: .createdByUserId)
        try container.encode(createdByDisplayName, forKey: .createdByDisplayName)
        try container.encode(PetCareCodingHelper.encodeISO8601(createdAt), forKey: .createdAt)
        try container.encode(PetCareCodingHelper.encodeISO8601(updatedAt), forKey: .updatedAt)
    }
}

struct PetCareSummaryDto: Codable, Equatable, Sendable {
    var total: Int
    var overdueCount: Int
    var dueSoonCount: Int

    static let zero = PetCareSummaryDto()

    init(
        total: Int = 0,
        overdueCount: Int = 0,
        dueSoonCount: Int = 0
    ) {
        self.total = max(0, total)
        self.overdueCount = max(0, overdueCount)
        self.dueSoonCount = max(0, dueSoonCount)
    }

    private enum CodingKeys: String, CodingKey {
        case total
        case overdueCount
        case dueSoonCount
    }

    private enum SnakeCodingKeys: String, CodingKey {
        case overdueCount = "overdue_count"
        case dueSoonCount = "due_soon_count"
    }

    init(from decoder: Decoder) throws {
        let camel = try decoder.container(keyedBy: CodingKeys.self)
        let snake = try decoder.container(keyedBy: SnakeCodingKeys.self)

        total = max(0, try camel.decodeIfPresent(Int.self, forKey: .total) ?? 0)
        overdueCount = max(
            0,
            try PetCareCodingHelper.decodeInt(
                camel: camel,
                camelKey: .overdueCount,
                snake: snake,
                snakeKey: .overdueCount
            ) ?? 0
        )
        dueSoonCount = max(
            0,
            try PetCareCodingHelper.decodeInt(
                camel: camel,
                camelKey: .dueSoonCount,
                snake: snake,
                snakeKey: .dueSoonCount
            ) ?? 0
        )
    }
}

struct PetCareRecordsResponseDto: Decodable, Equatable, Sendable {
    let data: [PetCareRecordDto]
    let upcomingReminders: [PetCareRecordDto]
    let summary: PetCareSummaryDto
    let nextCursor: String?
    let hasMore: Bool

    init(
        data: [PetCareRecordDto] = [],
        upcomingReminders: [PetCareRecordDto] = [],
        summary: PetCareSummaryDto = .zero,
        nextCursor: String? = nil,
        hasMore: Bool = false
    ) {
        self.data = data
        self.upcomingReminders = upcomingReminders
        self.summary = summary
        self.nextCursor = PetCareCodingHelper.normalizeOptionalText(nextCursor)
        self.hasMore = hasMore
    }

    private enum CodingKeys: String, CodingKey {
        case data
        case upcomingReminders
        case summary
        case nextCursor
        case hasMore
    }

    private enum SnakeCodingKeys: String, CodingKey {
        case upcomingReminders = "upcoming_reminders"
        case nextCursor = "next_cursor"
        case hasMore = "has_more"
    }

    init(from decoder: Decoder) throws {
        let camel = try decoder.container(keyedBy: CodingKeys.self)
        let snake = try decoder.container(keyedBy: SnakeCodingKeys.self)

        data = try camel.decodeIfPresent([PetCareRecordDto].self, forKey: .data) ?? []
        if camel.contains(.upcomingReminders) {
            upcomingReminders = try camel.decodeIfPresent([PetCareRecordDto].self, forKey: .upcomingReminders) ?? []
        } else {
            upcomingReminders = try snake.decodeIfPresent([PetCareRecordDto].self, forKey: .upcomingReminders) ?? []
        }
        summary = try camel.decodeIfPresent(PetCareSummaryDto.self, forKey: .summary) ?? .zero
        nextCursor = PetCareCodingHelper.normalizeOptionalText(
            try PetCareCodingHelper.decodeString(
                camel: camel,
                camelKey: .nextCursor,
                snake: snake,
                snakeKey: .nextCursor
            )
        )
        hasMore = try PetCareCodingHelper.decodeBool(
            camel: camel,
            camelKey: .hasMore,
            snake: snake,
            snakeKey: .hasMore
        ) ?? false
    }
}

struct CreatePetCareRecordRequestDto: Encodable, Equatable, Sendable {
    let category: PetCareCategory
    let title: String
    let performedAt: Date
    let nextDueAt: Date?
    let clinicName: String?
    let note: String?

    init(
        category: PetCareCategory,
        title: String,
        performedAt: Date,
        nextDueAt: Date? = nil,
        clinicName: String? = nil,
        note: String? = nil
    ) {
        self.category = category
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.performedAt = performedAt
        self.nextDueAt = nextDueAt
        self.clinicName = PetCareCodingHelper.normalizeOptionalText(clinicName)
        self.note = PetCareCodingHelper.normalizeOptionalText(note)
    }

    private enum CodingKeys: String, CodingKey {
        case category
        case title
        case performedAt
        case nextDueAt
        case clinicName
        case note
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(category, forKey: .category)
        try container.encode(title, forKey: .title)
        try container.encode(PetCareCodingHelper.encodeISO8601(performedAt), forKey: .performedAt)
        if let nextDueAt {
            try container.encode(PetCareCodingHelper.encodeISO8601(nextDueAt), forKey: .nextDueAt)
        }
        try container.encodeIfPresent(clinicName, forKey: .clinicName)
        try container.encodeIfPresent(note, forKey: .note)
    }
}

/// Partial update payload for `PATCH /api/v1/pets/:petId/care-records/:recordId`.
/// Uses `OptionalNullablePatch` for `nextDueAt`, `clinicName`, and `note` so untouched fields
/// are omitted while explicitly cleared fields serialize as JSON `null`.
struct UpdatePetCareRecordRequestDto: Encodable, Equatable, Sendable {
    var category: PetCareCategory?
    var title: String?
    var performedAt: Date?
    var nextDueAt: OptionalNullablePatch<Date>
    var clinicName: OptionalNullablePatch<String>
    var note: OptionalNullablePatch<String>

    init(
        category: PetCareCategory? = nil,
        title: String? = nil,
        performedAt: Date? = nil,
        nextDueAt: OptionalNullablePatch<Date> = .unchanged,
        clinicName: OptionalNullablePatch<String> = .unchanged,
        note: OptionalNullablePatch<String> = .unchanged
    ) {
        self.category = category
        self.title = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.performedAt = performedAt
        self.nextDueAt = nextDueAt
        if case .set(let rawClinic) = clinicName {
            if let normalized = PetCareCodingHelper.normalizeOptionalText(rawClinic) {
                self.clinicName = .set(normalized)
            } else {
                self.clinicName = .clear
            }
        } else {
            self.clinicName = clinicName
        }
        if case .set(let rawNote) = note {
            if let normalized = PetCareCodingHelper.normalizeOptionalText(rawNote) {
                self.note = .set(normalized)
            } else {
                self.note = .clear
            }
        } else {
            self.note = note
        }
    }

    var hasAnyChange: Bool {
        category != nil
            || title != nil
            || performedAt != nil
            || nextDueAt.isModified
            || clinicName.isModified
            || note.isModified
    }

    private enum CodingKeys: String, CodingKey {
        case category
        case title
        case performedAt
        case nextDueAt
        case clinicName
        case note
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let category {
            try container.encode(category, forKey: .category)
        }
        if let title {
            try container.encode(title, forKey: .title)
        }
        if let performedAt {
            try container.encode(PetCareCodingHelper.encodeISO8601(performedAt), forKey: .performedAt)
        }
        switch nextDueAt {
        case .unchanged:
            break
        case .set(let date):
            try container.encode(PetCareCodingHelper.encodeISO8601(date), forKey: .nextDueAt)
        case .clear:
            try container.encodeNil(forKey: .nextDueAt)
        }
        switch clinicName {
        case .unchanged:
            break
        case .set(let value):
            try container.encode(value, forKey: .clinicName)
        case .clear:
            try container.encodeNil(forKey: .clinicName)
        }
        switch note {
        case .unchanged:
            break
        case .set(let value):
            try container.encode(value, forKey: .note)
        case .clear:
            try container.encodeNil(forKey: .note)
        }
    }
}

struct DeletePetCareRecordResponseDto: Decodable, Equatable, Sendable {
    let deleted: Bool
    let id: String

    init(deleted: Bool = true, id: String) {
        self.deleted = deleted
        self.id = id
    }

    private enum CodingKeys: String, CodingKey {
        case deleted
        case id
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        deleted = try container.decodeIfPresent(Bool.self, forKey: .deleted) ?? false
        id = try container.decode(String.self, forKey: .id)
    }
}

// MARK: - Pet Weight Record DTOs

struct PetWeightRecordDto: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let petId: String
    let weightKg: Double
    let recordedAt: Date
    let recordedAtMicros: Int64
    let note: String?
    let createdByUserId: Int
    let createdByDisplayName: String
    let createdAt: Date
    let createdAtMicros: Int64

    var recordUUID: UUID? {
        UUID(uuidString: id.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var petUUID: UUID? {
        UUID(uuidString: petId.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var createdByUserUUID: UUID? {
        guard createdByUserId > 0 else { return nil }
        return RemoteIDMapper.userUUID(from: createdByUserId)
    }

    init(
        id: String,
        petId: String,
        weightKg: Double,
        recordedAt: Date,
        note: String? = nil,
        createdByUserId: Int = 0,
        createdByDisplayName: String = "",
        createdAt: Date = Date(timeIntervalSince1970: 0),
        recordedAtMicros: Int64? = nil,
        createdAtMicros: Int64? = nil
    ) {
        self.id = id
        self.petId = petId
        self.weightKg = weightKg
        self.recordedAt = recordedAt
        self.recordedAtMicros = recordedAtMicros ?? PetCareTimestampParser.epochMicros(from: recordedAt)
        self.note = PetCareCodingHelper.normalizeOptionalText(note)
        self.createdByUserId = createdByUserId
        self.createdByDisplayName = createdByDisplayName
        self.createdAt = createdAt
        self.createdAtMicros = createdAtMicros ?? PetCareTimestampParser.epochMicros(from: createdAt)
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case petId
        case weightKg
        case recordedAt
        case note
        case createdByUserId
        case createdByDisplayName
        case createdAt
    }

    private enum SnakeCodingKeys: String, CodingKey {
        case petId = "pet_id"
        case weightKg = "weight_kg"
        case recordedAt = "recorded_at"
        case createdByUserId = "created_by_user_id"
        case createdByDisplayName = "created_by_display_name"
        case createdAt = "created_at"
    }

    init(from decoder: Decoder) throws {
        let camel = try decoder.container(keyedBy: CodingKeys.self)
        let snake = try decoder.container(keyedBy: SnakeCodingKeys.self)

        id = try camel.decode(String.self, forKey: .id)
        petId = try PetCareCodingHelper.decodeString(
            camel: camel,
            camelKey: .petId,
            snake: snake,
            snakeKey: .petId
        ) ?? ""
        guard let decodedWeight = PetCareCodingHelper.decodeDouble(
            camel: camel,
            camelKey: .weightKg,
            snake: snake,
            snakeKey: .weightKg
        ) else {
            throw DecodingError.keyNotFound(
                CodingKeys.weightKg,
                DecodingError.Context(
                    codingPath: camel.codingPath,
                    debugDescription: "Missing or invalid weightKg"
                )
            )
        }
        weightKg = decodedWeight
        let parsedRecorded = try PetCareCodingHelper.decodeRequiredTimestamp(
            camel: camel,
            camelKey: .recordedAt,
            snake: snake,
            snakeKey: .recordedAt
        )
        recordedAt = parsedRecorded.date
        recordedAtMicros = parsedRecorded.epochMicros
        note = PetCareCodingHelper.normalizeOptionalText(
            try camel.decodeIfPresent(String.self, forKey: .note)
        )
        createdByUserId = try PetCareCodingHelper.decodeInt(
            camel: camel,
            camelKey: .createdByUserId,
            snake: snake,
            snakeKey: .createdByUserId
        ) ?? 0
        createdByDisplayName = try PetCareCodingHelper.decodeString(
            camel: camel,
            camelKey: .createdByDisplayName,
            snake: snake,
            snakeKey: .createdByDisplayName
        ) ?? ""
        let parsedCreated = PetCareCodingHelper.decodeOptionalTimestamp(
            camel: camel,
            camelKey: .createdAt,
            snake: snake,
            snakeKey: .createdAt
        ) ?? parsedRecorded
        createdAt = parsedCreated.date
        createdAtMicros = parsedCreated.epochMicros
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(petId, forKey: .petId)
        try container.encode(weightKg, forKey: .weightKg)
        try container.encode(PetCareCodingHelper.encodeISO8601(recordedAt), forKey: .recordedAt)
        try container.encodeIfPresent(note, forKey: .note)
        try container.encode(createdByUserId, forKey: .createdByUserId)
        try container.encode(createdByDisplayName, forKey: .createdByDisplayName)
        try container.encode(PetCareCodingHelper.encodeISO8601(createdAt), forKey: .createdAt)
    }
}

struct PetWeightRecordsResponseDto: Decodable, Equatable, Sendable {
    let data: [PetWeightRecordDto]
    let latestWeightKg: Double?
    let previousWeightKg: Double?
    let deltaKg: Double?
    let minWeightKg: Double?
    let maxWeightKg: Double?
    let totalCount: Int
    let nextCursor: String?
    let hasMore: Bool

    init(
        data: [PetWeightRecordDto] = [],
        latestWeightKg: Double? = nil,
        previousWeightKg: Double? = nil,
        deltaKg: Double? = nil,
        minWeightKg: Double? = nil,
        maxWeightKg: Double? = nil,
        totalCount: Int = 0,
        nextCursor: String? = nil,
        hasMore: Bool = false
    ) {
        self.data = data
        self.latestWeightKg = latestWeightKg.map(PetCareCodingHelper.roundTwoDecimals)
        self.previousWeightKg = previousWeightKg.map(PetCareCodingHelper.roundTwoDecimals)
        self.deltaKg = deltaKg.map(PetCareCodingHelper.roundTwoDecimals)
        self.minWeightKg = minWeightKg.map(PetCareCodingHelper.roundTwoDecimals)
        self.maxWeightKg = maxWeightKg.map(PetCareCodingHelper.roundTwoDecimals)
        self.totalCount = max(0, totalCount)
        self.nextCursor = PetCareCodingHelper.normalizeOptionalText(nextCursor)
        self.hasMore = hasMore
    }

    private enum CodingKeys: String, CodingKey {
        case data
        case latestWeightKg
        case previousWeightKg
        case deltaKg
        case minWeightKg
        case maxWeightKg
        case totalCount
        case nextCursor
        case hasMore
    }

    private enum SnakeCodingKeys: String, CodingKey {
        case latestWeightKg = "latest_weight_kg"
        case previousWeightKg = "previous_weight_kg"
        case deltaKg = "delta_kg"
        case minWeightKg = "min_weight_kg"
        case maxWeightKg = "max_weight_kg"
        case totalCount = "total_count"
        case nextCursor = "next_cursor"
        case hasMore = "has_more"
    }

    init(from decoder: Decoder) throws {
        let camel = try decoder.container(keyedBy: CodingKeys.self)
        let snake = try decoder.container(keyedBy: SnakeCodingKeys.self)

        data = try camel.decodeIfPresent([PetWeightRecordDto].self, forKey: .data) ?? []
        latestWeightKg = PetCareCodingHelper.decodeDouble(
            camel: camel,
            camelKey: .latestWeightKg,
            snake: snake,
            snakeKey: .latestWeightKg
        ).map(PetCareCodingHelper.roundTwoDecimals)
        previousWeightKg = PetCareCodingHelper.decodeDouble(
            camel: camel,
            camelKey: .previousWeightKg,
            snake: snake,
            snakeKey: .previousWeightKg
        ).map(PetCareCodingHelper.roundTwoDecimals)
        deltaKg = PetCareCodingHelper.decodeDouble(
            camel: camel,
            camelKey: .deltaKg,
            snake: snake,
            snakeKey: .deltaKg
        ).map(PetCareCodingHelper.roundTwoDecimals)
        minWeightKg = PetCareCodingHelper.decodeDouble(
            camel: camel,
            camelKey: .minWeightKg,
            snake: snake,
            snakeKey: .minWeightKg
        ).map(PetCareCodingHelper.roundTwoDecimals)
        maxWeightKg = PetCareCodingHelper.decodeDouble(
            camel: camel,
            camelKey: .maxWeightKg,
            snake: snake,
            snakeKey: .maxWeightKg
        ).map(PetCareCodingHelper.roundTwoDecimals)
        totalCount = max(
            0,
            try PetCareCodingHelper.decodeInt(
                camel: camel,
                camelKey: .totalCount,
                snake: snake,
                snakeKey: .totalCount
            ) ?? data.count
        )
        nextCursor = PetCareCodingHelper.normalizeOptionalText(
            try PetCareCodingHelper.decodeString(
                camel: camel,
                camelKey: .nextCursor,
                snake: snake,
                snakeKey: .nextCursor
            )
        )
        hasMore = try PetCareCodingHelper.decodeBool(
            camel: camel,
            camelKey: .hasMore,
            snake: snake,
            snakeKey: .hasMore
        ) ?? false
    }
}

struct CreatePetWeightRecordRequestDto: Encodable, Equatable, Sendable {
    let weightKg: Double
    let recordedAt: Date
    let note: String?

    init(
        weightKg: Double,
        recordedAt: Date,
        note: String? = nil
    ) {
        self.weightKg = weightKg
        self.recordedAt = recordedAt
        self.note = PetCareCodingHelper.normalizeOptionalText(note)
    }

    private enum CodingKeys: String, CodingKey {
        case weightKg
        case recordedAt
        case note
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(weightKg, forKey: .weightKg)
        try container.encode(PetCareCodingHelper.encodeISO8601(recordedAt), forKey: .recordedAt)
        try container.encodeIfPresent(note, forKey: .note)
    }
}

struct DeletePetWeightRecordResponseDto: Decodable, Equatable, Sendable {
    let deleted: Bool
    let id: String

    init(deleted: Bool = true, id: String) {
        self.deleted = deleted
        self.id = id
    }

    private enum CodingKeys: String, CodingKey {
        case deleted
        case id
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        deleted = try container.decodeIfPresent(Bool.self, forKey: .deleted) ?? false
        id = try container.decode(String.self, forKey: .id)
    }
}

// MARK: - Form Drafts & Pure Validators

/// Pure form draft and validator for creating or editing a care record.
struct PetCareRecordFormDraft: Equatable, Sendable {
    static let maxTitleLength = 80
    static let maxClinicNameLength = 80
    static let maxNoteLength = 500

    enum ValidationError: Error, Equatable, Sendable, LocalizedError {
        case emptyTitle
        case titleTooLong(max: Int)
        case nextDueBeforePerformed
        case clinicNameTooLong(max: Int)
        case noteTooLong(max: Int)
        case noChangesToUpdate

        var errorDescription: String? {
            let isChinese = Locale.preferredLanguages.first?.hasPrefix("zh") ?? true
            switch self {
            case .emptyTitle:
                return isChinese ? "请填写护理事项标题" : "Please enter a care record title."
            case .titleTooLong(let max):
                return isChinese ? "标题不能超过 \(max) 个字" : "Title cannot exceed \(max) characters."
            case .nextDueBeforePerformed:
                return isChinese ? "下次提醒时间不能早于执行时间" : "Next reminder cannot be earlier than performed time."
            case .clinicNameTooLong(let max):
                return isChinese ? "医院/门店名称不能超过 \(max) 个字" : "Clinic name cannot exceed \(max) characters."
            case .noteTooLong(let max):
                return isChinese ? "备注不能超过 \(max) 个字" : "Note cannot exceed \(max) characters."
            case .noChangesToUpdate:
                return isChinese ? "暂无需要保存的修改" : "No changes to save."
            }
        }
    }

    var category: PetCareCategory
    var title: String
    var performedAt: Date
    var nextDueAt: Date?
    var clinicName: String
    var note: String

    init(
        category: PetCareCategory = .vaccine,
        title: String = "",
        performedAt: Date = Date(),
        nextDueAt: Date? = nil,
        clinicName: String = "",
        note: String = ""
    ) {
        self.category = category
        self.title = title
        self.performedAt = performedAt
        self.nextDueAt = nextDueAt
        self.clinicName = clinicName
        self.note = note
    }

    init(editing record: PetCareRecordDto) {
        self.category = record.category
        self.title = record.title
        self.performedAt = record.performedAt
        self.nextDueAt = record.nextDueAt
        self.clinicName = record.clinicName ?? ""
        self.note = record.note ?? ""
    }

    func validateFields() throws -> (
        title: String,
        performedAt: Date,
        nextDueAt: Date?,
        clinicName: String?,
        note: String?
    ) {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            throw ValidationError.emptyTitle
        }
        guard trimmedTitle.count <= Self.maxTitleLength else {
            throw ValidationError.titleTooLong(max: Self.maxTitleLength)
        }
        if let nextDueAt, nextDueAt < performedAt {
            throw ValidationError.nextDueBeforePerformed
        }
        let normalizedClinic = PetCareCodingHelper.normalizeOptionalText(clinicName)
        if let normalizedClinic, normalizedClinic.count > Self.maxClinicNameLength {
            throw ValidationError.clinicNameTooLong(max: Self.maxClinicNameLength)
        }
        let normalizedNote = PetCareCodingHelper.normalizeOptionalText(note)
        if let normalizedNote, normalizedNote.count > Self.maxNoteLength {
            throw ValidationError.noteTooLong(max: Self.maxNoteLength)
        }
        return (
            title: trimmedTitle,
            performedAt: performedAt,
            nextDueAt: nextDueAt,
            clinicName: normalizedClinic,
            note: normalizedNote
        )
    }

    func validatedCreateRequest() throws -> CreatePetCareRecordRequestDto {
        let validated = try validateFields()
        return CreatePetCareRecordRequestDto(
            category: category,
            title: validated.title,
            performedAt: validated.performedAt,
            nextDueAt: validated.nextDueAt,
            clinicName: validated.clinicName,
            note: validated.note
        )
    }

    /// Computes a minimal PATCH payload relative to `original`, emitting explicit `null` only
    /// for nullable fields that were cleared while omitting untouched fields.
    func validatedUpdateRequest(from original: PetCareRecordDto) throws -> UpdatePetCareRecordRequestDto {
        let validated = try validateFields()

        let categoryPatch: PetCareCategory? = (category != original.category) ? category : nil
        let titlePatch: String? = (validated.title != original.title) ? validated.title : nil
        let performedAtChanged = abs(validated.performedAt.timeIntervalSince(original.performedAt)) >= 0.001
        let performedAtPatch: Date? = performedAtChanged ? validated.performedAt : nil

        let nextDuePatch: OptionalNullablePatch<Date> = {
            switch (original.nextDueAt, validated.nextDueAt) {
            case (nil, nil):
                return .unchanged
            case (.some, nil):
                return .clear
            case (nil, .some(let newDate)):
                return .set(newDate)
            case (.some(let oldDate), .some(let newDate)):
                return abs(newDate.timeIntervalSince(oldDate)) >= 0.001 ? .set(newDate) : .unchanged
            }
        }()

        let clinicPatch: OptionalNullablePatch<String> = {
            let oldClinic = PetCareCodingHelper.normalizeOptionalText(original.clinicName)
            switch (oldClinic, validated.clinicName) {
            case (nil, nil):
                return .unchanged
            case (.some, nil):
                return .clear
            case (let old?, let new?) where old == new:
                return .unchanged
            case (_, .some(let new)):
                return .set(new)
            }
        }()

        let notePatch: OptionalNullablePatch<String> = {
            let oldNote = PetCareCodingHelper.normalizeOptionalText(original.note)
            switch (oldNote, validated.note) {
            case (nil, nil):
                return .unchanged
            case (.some, nil):
                return .clear
            case (let old?, let new?) where old == new:
                return .unchanged
            case (_, .some(let new)):
                return .set(new)
            }
        }()

        let patch = UpdatePetCareRecordRequestDto(
            category: categoryPatch,
            title: titlePatch,
            performedAt: performedAtPatch,
            nextDueAt: nextDuePatch,
            clinicName: clinicPatch,
            note: notePatch
        )
        guard patch.hasAnyChange else {
            throw ValidationError.noChangesToUpdate
        }
        return patch
    }
}

/// Pure form draft and validator for recording a pet's weight.
struct PetWeightFormDraft: Equatable, Sendable {
    static let minWeightKg: Double = 0.05
    static let maxWeightKg: Double = 150.00
    static let maxNoteLength: Int = 200

    enum ValidationError: Error, Equatable, Sendable, LocalizedError {
        case emptyWeight
        case invalidWeightFormat
        case weightOutOfRange(min: Double, max: Double)
        case noteTooLong(max: Int)

        var errorDescription: String? {
            let isChinese = Locale.preferredLanguages.first?.hasPrefix("zh") ?? true
            switch self {
            case .emptyWeight:
                return isChinese ? "请输入宠物体重" : "Please enter a weight value."
            case .invalidWeightFormat:
                return isChinese ? "请输入有效的数字体重（单位 kg）" : "Please enter a valid numeric weight in kg."
            case .weightOutOfRange(let min, let max):
                return isChinese
                    ? String(format: "体重范围需在 %.2f–%.2f kg 之间", min, max)
                    : String(format: "Weight must be between %.2f and %.2f kg.", min, max)
            case .noteTooLong(let max):
                return isChinese ? "备注不能超过 \(max) 个字" : "Note cannot exceed \(max) characters."
            }
        }
    }

    var weightInput: String
    var recordedAt: Date
    var note: String

    init(
        weightInput: String = "",
        recordedAt: Date = Date(),
        note: String = ""
    ) {
        self.weightInput = weightInput
        self.recordedAt = recordedAt
        self.note = note
    }

    private static let posixLocale = Locale(identifier: "en_US_POSIX")
    private static let minWeightDecimal = Decimal(string: "0.05", locale: posixLocale)!
    private static let maxWeightDecimal = Decimal(string: "150.00", locale: posixLocale)!

    /// Parses a strictly positive decimal string using base-10 `Decimal`, validates `[0.05, 150.00]`,
    /// and rounds to two decimal places via `NSDecimalRound(..., 2, .plain)` (matching backend `NUMERIC(5,2)`).
    static func parseAndRoundWeightKg(_ raw: String) throws -> Double {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ValidationError.emptyWeight
        }

        // Strict ASCII decimal check (rejects NaN, inf, scientific notation, signs, units, commas).
        var dotCount = 0
        var digitCount = 0
        for scalar in trimmed.unicodeScalars {
            if scalar >= "0" && scalar <= "9" {
                digitCount += 1
            } else if scalar == "." {
                dotCount += 1
                if dotCount > 1 {
                    throw ValidationError.invalidWeightFormat
                }
            } else {
                throw ValidationError.invalidWeightFormat
            }
        }
        guard digitCount > 0,
              let parsedDecimal = Decimal(string: trimmed, locale: posixLocale),
              !parsedDecimal.isNaN,
              NSDecimalNumber(decimal: parsedDecimal).doubleValue.isFinite else {
            throw ValidationError.invalidWeightFormat
        }
        guard parsedDecimal >= minWeightDecimal && parsedDecimal <= maxWeightDecimal else {
            throw ValidationError.weightOutOfRange(min: minWeightKg, max: maxWeightKg)
        }

        var source = parsedDecimal
        var roundedDecimal = Decimal()
        NSDecimalRound(&roundedDecimal, &source, 2, .plain)
        guard !roundedDecimal.isNaN else {
            throw ValidationError.invalidWeightFormat
        }
        guard roundedDecimal >= minWeightDecimal && roundedDecimal <= maxWeightDecimal else {
            throw ValidationError.weightOutOfRange(min: minWeightKg, max: maxWeightKg)
        }

        let resultString = NSDecimalString(&roundedDecimal, posixLocale)
        guard let result = Double(resultString),
              result.isFinite,
              result >= minWeightKg,
              result <= maxWeightKg else {
            throw ValidationError.weightOutOfRange(min: minWeightKg, max: maxWeightKg)
        }
        return result
    }

    func validatedCreateRequest() throws -> CreatePetWeightRecordRequestDto {
        let roundedWeight = try Self.parseAndRoundWeightKg(weightInput)
        let normalizedNote = PetCareCodingHelper.normalizeOptionalText(note)
        if let normalizedNote, normalizedNote.count > Self.maxNoteLength {
            throw ValidationError.noteTooLong(max: Self.maxNoteLength)
        }
        return CreatePetWeightRecordRequestDto(
            weightKg: roundedWeight,
            recordedAt: recordedAt,
            note: normalizedNote
        )
    }
}
