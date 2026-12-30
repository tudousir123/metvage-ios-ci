import Foundation
import SwiftData
import XCTest
@testable import Mettage

final class PetCareLogTests: XCTestCase {
    private let baseTime = Date(timeIntervalSince1970: 1_767_081_600) // 2025-12-30T08:00:00Z

    private func makeCareRecord(
        id: String = UUID().uuidString.lowercased(),
        petId: String = UUID().uuidString.lowercased(),
        category: PetCareCategory = .deworming,
        title: String = "体内外驱虫",
        performedAt: Date? = nil,
        nextDueAt: Date? = nil,
        dueStatus: PetCareDueStatus? = nil,
        clinicName: String? = "宁波萌宠医院",
        note: String? = "滴在肩胛骨处",
        createdByUserId: Int = 1,
        createdByDisplayName: String = "小橘家长",
        createdAt: Date? = nil,
        updatedAt: Date? = nil
    ) -> PetCareRecordDto {
        let performed = performedAt ?? baseTime
        let created = createdAt ?? performed.addingTimeInterval(60)
        return PetCareRecordDto(
            id: id,
            petId: petId,
            category: category,
            title: title,
            performedAt: performed,
            nextDueAt: nextDueAt,
            dueStatus: dueStatus,
            clinicName: clinicName,
            note: note,
            createdByUserId: createdByUserId,
            createdByDisplayName: createdByDisplayName,
            createdAt: created,
            updatedAt: updatedAt ?? created
        )
    }

    private func makeWeightRecord(
        id: String = UUID().uuidString.lowercased(),
        petId: String = UUID().uuidString.lowercased(),
        weightKg: Double = 4.35,
        recordedAt: Date? = nil,
        note: String? = "换粮满两周",
        createdByUserId: Int = 1,
        createdByDisplayName: String = "小橘家长",
        createdAt: Date? = nil
    ) -> PetWeightRecordDto {
        let recorded = recordedAt ?? baseTime
        return PetWeightRecordDto(
            id: id,
            petId: petId,
            weightKg: weightKg,
            recordedAt: recorded,
            note: note,
            createdByUserId: createdByUserId,
            createdByDisplayName: createdByDisplayName,
            createdAt: createdAt ?? recorded.addingTimeInterval(60)
        )
    }

    // MARK: - 1. camelCase & snake_case Dual-Format Decoding

    func testDecodeCareRecordsCamelCaseAndSnakeCaseWithBothDateFormats() throws {
        let camelJSON = """
        {
          "data": [
            {
              "id": "11111111-1111-1111-1111-111111111111",
              "petId": "22222222-2222-2222-2222-222222222222",
              "category": "deworming",
              "title": "体内外驱虫（大宠爱）",
              "performedAt": "2026-12-01T08:00:00.000Z",
              "nextDueAt": "2027-01-01T08:00:00.000Z",
              "dueStatus": "due_soon",
              "clinicName": "宁波萌宠医院",
              "note": "滴在肩胛骨处，48小时不洗澡",
              "createdByUserId": 1,
              "createdByDisplayName": "小橘家长",
              "createdAt": "2026-12-01T08:05:00.000Z",
              "updatedAt": "2026-12-01T08:06:00.000Z"
            }
          ],
          "upcomingReminders": [
            {
              "id": "11111111-1111-1111-1111-111111111111",
              "petId": "22222222-2222-2222-2222-222222222222",
              "category": "deworming",
              "title": "体内外驱虫（大宠爱）",
              "performedAt": "2026-12-01T08:00:00.000Z",
              "nextDueAt": "2027-01-01T08:00:00.000Z",
              "dueStatus": "due_soon",
              "clinicName": "宁波萌宠医院",
              "note": "滴在肩胛骨处，48小时不洗澡",
              "createdByUserId": 1,
              "createdByDisplayName": "小橘家长",
              "createdAt": "2026-12-01T08:05:00.000Z",
              "updatedAt": "2026-12-01T08:06:00.000Z"
            }
          ],
          "summary": {
            "total": 6,
            "overdueCount": 1,
            "dueSoonCount": 2
          },
          "nextCursor": "cursor-care-1",
          "hasMore": true
        }
        """.data(using: .utf8)!

        let snakeJSON = """
        {
          "data": [
            {
              "id": "33333333-3333-3333-3333-333333333333",
              "pet_id": "44444444-4444-4444-4444-444444444444",
              "category": "vaccine",
              "title": "猫三联加强针",
              "performed_at": "2026-12-30T08:00:00Z",
              "next_due_at": null,
              "due_status": "none",
              "clinic_name": "宁波爱宠动物医院",
              "note": null,
              "created_by_user_id": 7,
              "created_by_display_name": "爸爸",
              "created_at": "2026-12-30T08:05:00Z",
              "updated_at": "2026-12-30T08:05:00Z"
            }
          ],
          "upcoming_reminders": [],
          "summary": {
            "total": 1,
            "overdue_count": 0,
            "due_soon_count": 0
          },
          "next_cursor": null,
          "has_more": false
        }
        """.data(using: .utf8)!

        for decoder in [JSONDecoder(), MettageJSON.makeDecoder()] {
            let camel = try decoder.decode(PetCareRecordsResponseDto.self, from: camelJSON)
            XCTAssertEqual(camel.data.count, 1)
            XCTAssertEqual(camel.data[0].petId, "22222222-2222-2222-2222-222222222222")
            XCTAssertEqual(camel.data[0].category, .deworming)
            XCTAssertEqual(camel.data[0].dueStatus, .dueSoon)
            XCTAssertEqual(camel.data[0].clinicName, "宁波萌宠医院")
            XCTAssertEqual(camel.data[0].createdByUserId, 1)
            XCTAssertEqual(camel.data[0].createdByDisplayName, "小橘家长")
            XCTAssertEqual(camel.upcomingReminders.count, 1)
            XCTAssertEqual(camel.summary, PetCareSummaryDto(total: 6, overdueCount: 1, dueSoonCount: 2))
            XCTAssertEqual(camel.nextCursor, "cursor-care-1")
            XCTAssertTrue(camel.hasMore)

            let snake = try decoder.decode(PetCareRecordsResponseDto.self, from: snakeJSON)
            XCTAssertEqual(snake.data.count, 1)
            XCTAssertEqual(snake.data[0].petId, "44444444-4444-4444-4444-444444444444")
            XCTAssertEqual(snake.data[0].category, .vaccine)
            XCTAssertNil(snake.data[0].nextDueAt)
            XCTAssertEqual(snake.data[0].dueStatus, .none)
            XCTAssertEqual(snake.data[0].clinicName, "宁波爱宠动物医院")
            XCTAssertNil(snake.data[0].note)
            XCTAssertEqual(snake.data[0].createdByUserId, 7)
            XCTAssertEqual(snake.data[0].createdByDisplayName, "爸爸")
            XCTAssertEqual(snake.summary, PetCareSummaryDto(total: 1, overdueCount: 0, dueSoonCount: 0))
            XCTAssertNil(snake.nextCursor)
            XCTAssertFalse(snake.hasMore)
        }
    }

    func testDecodeWeightRecordsCamelCaseAndSnakeCase() throws {
        let camelJSON = """
        {
          "data": [
            {
              "id": "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
              "petId": "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb",
              "weightKg": 4.35,
              "recordedAt": "2026-12-30T08:00:00.000Z",
              "note": "换粮满两周",
              "createdByUserId": 1,
              "createdByDisplayName": "小橘家长",
              "createdAt": "2026-12-30T08:01:00.000Z"
            }
          ],
          "latestWeightKg": 4.35,
          "previousWeightKg": 4.10,
          "deltaKg": 0.25,
          "minWeightKg": 3.80,
          "maxWeightKg": 4.35,
          "totalCount": 5,
          "nextCursor": "cursor-weight-1",
          "hasMore": true
        }
        """.data(using: .utf8)!

        let snakeJSON = """
        {
          "data": [
            {
              "id": "cccccccc-cccc-cccc-cccc-cccccccccccc",
              "pet_id": "dddddddd-dddd-dddd-dddd-dddddddddddd",
              "weight_kg": "3.90",
              "recorded_at": "2026-12-20T08:00:00Z",
              "note": null,
              "created_by_user_id": 2,
              "created_by_display_name": "妈妈",
              "created_at": "2026-12-20T08:01:00Z"
            }
          ],
          "latest_weight_kg": 3.9,
          "previous_weight_kg": null,
          "delta_kg": null,
          "min_weight_kg": 3.9,
          "max_weight_kg": 3.9,
          "total_count": 1,
          "next_cursor": null,
          "has_more": false
        }
        """.data(using: .utf8)!

        for decoder in [JSONDecoder(), MettageJSON.makeDecoder()] {
            let camel = try decoder.decode(PetWeightRecordsResponseDto.self, from: camelJSON)
            XCTAssertEqual(camel.data.count, 1)
            XCTAssertEqual(camel.data[0].weightKg, 4.35, accuracy: 0.0001)
            XCTAssertEqual(camel.latestWeightKg ?? 0, 4.35, accuracy: 0.0001)
            XCTAssertEqual(camel.previousWeightKg ?? 0, 4.10, accuracy: 0.0001)
            XCTAssertEqual(camel.deltaKg ?? 0, 0.25, accuracy: 0.0001)
            XCTAssertEqual(camel.minWeightKg ?? 0, 3.80, accuracy: 0.0001)
            XCTAssertEqual(camel.maxWeightKg ?? 0, 4.35, accuracy: 0.0001)
            XCTAssertEqual(camel.totalCount, 5)
            XCTAssertEqual(camel.nextCursor, "cursor-weight-1")
            XCTAssertTrue(camel.hasMore)

            let snake = try decoder.decode(PetWeightRecordsResponseDto.self, from: snakeJSON)
            XCTAssertEqual(snake.data.count, 1)
            XCTAssertEqual(snake.data[0].petId, "dddddddd-dddd-dddd-dddd-dddddddddddd")
            XCTAssertEqual(snake.data[0].weightKg, 3.90, accuracy: 0.0001)
            XCTAssertEqual(snake.data[0].createdByUserId, 2)
            XCTAssertEqual(snake.data[0].createdByDisplayName, "妈妈")
            XCTAssertNil(snake.previousWeightKg)
            XCTAssertNil(snake.deltaKg)
            XCTAssertEqual(snake.totalCount, 1)
            XCTAssertFalse(snake.hasMore)
        }
    }

    // MARK: - 2. PetCareDueStatus.compute Boundaries

    func testDueStatusComputeBoundaries() {
        let now = baseTime
        let sevenDays: TimeInterval = 7 * 24 * 60 * 60

        XCTAssertEqual(PetCareDueStatus.compute(nextDueAt: nil, referenceDate: now), .none)
        XCTAssertEqual(PetCareDueStatus.compute(nextDueAt: now.addingTimeInterval(-1), referenceDate: now), .overdue)
        XCTAssertEqual(PetCareDueStatus.compute(nextDueAt: now, referenceDate: now), .dueSoon)
        XCTAssertEqual(PetCareDueStatus.compute(nextDueAt: now.addingTimeInterval(sevenDays), referenceDate: now), .dueSoon)
        XCTAssertEqual(PetCareDueStatus.compute(nextDueAt: now.addingTimeInterval(sevenDays + 1), referenceDate: now), .upcoming)
    }

    // MARK: - 3. Form Draft Validators & Explicit Null Patch Encoding

    func testCareRecordFormDraftValidationAndExplicitClearPatchEncoding() throws {
        // Empty / whitespace title rejected
        let emptyDraft = PetCareRecordFormDraft(category: .vaccine, title: "   \n ", performedAt: baseTime)
        XCTAssertThrowsError(try emptyDraft.validatedCreateRequest()) { error in
            XCTAssertEqual(error as? PetCareRecordFormDraft.ValidationError, .emptyTitle)
        }

        // Overlong title (> 80 chars) rejected
        let longTitleDraft = PetCareRecordFormDraft(
            category: .vaccine,
            title: String(repeating: "苗", count: 81),
            performedAt: baseTime
        )
        XCTAssertThrowsError(try longTitleDraft.validatedCreateRequest()) { error in
            XCTAssertEqual(error as? PetCareRecordFormDraft.ValidationError, .titleTooLong(max: 80))
        }

        // nextDueAt < performedAt rejected
        let badDueDraft = PetCareRecordFormDraft(
            category: .checkup,
            title: "年度体检",
            performedAt: baseTime,
            nextDueAt: baseTime.addingTimeInterval(-60)
        )
        XCTAssertThrowsError(try badDueDraft.validatedCreateRequest()) { error in
            XCTAssertEqual(error as? PetCareRecordFormDraft.ValidationError, .nextDueBeforePerformed)
        }

        // clinicName > 80 and note > 500 rejected
        let longClinicDraft = PetCareRecordFormDraft(
            category: .checkup,
            title: "年度体检",
            performedAt: baseTime,
            clinicName: String(repeating: "院", count: 81)
        )
        XCTAssertThrowsError(try longClinicDraft.validatedCreateRequest()) { error in
            XCTAssertEqual(error as? PetCareRecordFormDraft.ValidationError, .clinicNameTooLong(max: 80))
        }

        let longNoteDraft = PetCareRecordFormDraft(
            category: .checkup,
            title: "年度体检",
            performedAt: baseTime,
            note: String(repeating: "备", count: 501)
        )
        XCTAssertThrowsError(try longNoteDraft.validatedCreateRequest()) { error in
            XCTAssertEqual(error as? PetCareRecordFormDraft.ValidationError, .noteTooLong(max: 500))
        }

        // PATCH diff: clear nextDueAt & clinicName while leaving note and category untouched
        let original = makeCareRecord(
            category: .deworming,
            title: "大宠爱驱虫",
            performedAt: baseTime,
            nextDueAt: baseTime.addingTimeInterval(3 * 86_400),
            dueStatus: .dueSoon,
            clinicName: "宁波萌宠医院",
            note: "滴在肩胛骨"
        )
        var editDraft = PetCareRecordFormDraft(editing: original)
        XCTAssertThrowsError(try editDraft.validatedUpdateRequest(from: original)) { error in
            XCTAssertEqual(error as? PetCareRecordFormDraft.ValidationError, .noChangesToUpdate)
        }

        editDraft.nextDueAt = nil
        editDraft.clinicName = "   " // whitespace -> explicit clear to null
        let patch = try editDraft.validatedUpdateRequest(from: original)
        XCTAssertEqual(patch.nextDueAt, .clear)
        XCTAssertEqual(patch.clinicName, .clear)
        XCTAssertEqual(patch.note, .unchanged)
        XCTAssertNil(patch.category)
        XCTAssertNil(patch.title)
        XCTAssertNil(patch.performedAt)

        let data = try MettageJSON.makeEncoder().encode(patch)
        let jsonObject = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(jsonObject.keys), Set(["nextDueAt", "clinicName"]))
        XCTAssertTrue(jsonObject["nextDueAt"] is NSNull)
        XCTAssertTrue(jsonObject["clinicName"] is NSNull)
        XCTAssertNil(jsonObject["note"])
        XCTAssertNil(jsonObject["title"])
    }

    func testWeightFormDraftValidationAndRounding() throws {
        // 0.04 rejected
        XCTAssertThrowsError(try PetWeightFormDraft(weightInput: "0.04", recordedAt: baseTime).validatedCreateRequest()) { error in
            XCTAssertEqual(error as? PetWeightFormDraft.ValidationError, .weightOutOfRange(min: 0.05, max: 150.00))
        }

        // 150.01 rejected
        XCTAssertThrowsError(try PetWeightFormDraft(weightInput: "150.01", recordedAt: baseTime).validatedCreateRequest()) { error in
            XCTAssertEqual(error as? PetWeightFormDraft.ValidationError, .weightOutOfRange(min: 0.05, max: 150.00))
        }

        // Non-numeric / NaN / inf / negative rejected
        for badInput in ["abc", "NaN", "inf", "-4.2", "4.3.2", "1e2", "4,5"] {
            XCTAssertThrowsError(try PetWeightFormDraft(weightInput: badInput, recordedAt: baseTime).validatedCreateRequest()) { error in
                XCTAssertEqual(error as? PetWeightFormDraft.ValidationError, .invalidWeightFormat)
            }
        }

        // Empty rejected
        XCTAssertThrowsError(try PetWeightFormDraft(weightInput: "  ", recordedAt: baseTime).validatedCreateRequest()) { error in
            XCTAssertEqual(error as? PetWeightFormDraft.ValidationError, .emptyWeight)
        }

        // Note > 200 rejected
        let longNoteDraft = PetWeightFormDraft(
            weightInput: "4.35",
            recordedAt: baseTime,
            note: String(repeating: "重", count: 201)
        )
        XCTAssertThrowsError(try longNoteDraft.validatedCreateRequest()) { error in
            XCTAssertEqual(error as? PetWeightFormDraft.ValidationError, .noteTooLong(max: 200))
        }

        // 4.356 rounds to 4.36
        let roundedRequest = try PetWeightFormDraft(weightInput: " 4.356 ", recordedAt: baseTime, note: "  称重  ").validatedCreateRequest()
        XCTAssertEqual(roundedRequest.weightKg, 4.36, accuracy: 0.0001)
        XCTAssertEqual(roundedRequest.note, "称重")

        // Boundaries 0.05 and 150.00 accepted
        let minReq = try PetWeightFormDraft(weightInput: "0.05", recordedAt: baseTime).validatedCreateRequest()
        XCTAssertEqual(minReq.weightKg, 0.05, accuracy: 0.0001)
        let maxReq = try PetWeightFormDraft(weightInput: "150.00", recordedAt: baseTime).validatedCreateRequest()
        XCTAssertEqual(maxReq.weightKg, 150.00, accuracy: 0.0001)
    }

    // MARK: - 4. Scope Switching Clears Private Data & Rejects Stale Tokens

    func testScopeSwitchClearsPrivateDataAndBlocksStaleResponses() throws {
        let accountA = UUID()
        let accountB = UUID()
        let pet1 = UUID()
        let pet2 = UUID()

        var state = PetCareLogState(accountId: accountA, petId: pet1)
        let careToken = try XCTUnwrap(state.beginLoadingCare(isAppending: false, sessionGeneration: 1))
        let weightToken = try XCTUnwrap(state.beginLoadingWeights(isAppending: false, sessionGeneration: 1))

        let careResp = PetCareRecordsResponseDto(
            data: [makeCareRecord(petId: pet1.uuidString.lowercased(), dueStatus: .overdue)],
            upcomingReminders: [makeCareRecord(petId: pet1.uuidString.lowercased(), nextDueAt: baseTime.addingTimeInterval(-3600), dueStatus: .overdue)],
            summary: PetCareSummaryDto(total: 1, overdueCount: 1, dueSoonCount: 0),
            nextCursor: "c1",
            hasMore: true
        )
        let weightResp = PetWeightRecordsResponseDto(
            data: [makeWeightRecord(petId: pet1.uuidString.lowercased(), weightKg: 4.35)],
            latestWeightKg: 4.35,
            previousWeightKg: nil,
            deltaKg: nil,
            minWeightKg: 4.35,
            maxWeightKg: 4.35,
            totalCount: 1,
            nextCursor: "w1",
            hasMore: true
        )

        XCTAssertTrue(state.applyCareRecordsResponse(careResp, isAppending: false, token: careToken, currentSessionGeneration: 1))
        XCTAssertTrue(state.applyWeightRecordsResponse(weightResp, isAppending: false, token: weightToken, currentSessionGeneration: 1))
        XCTAssertEqual(state.careRecords.count, 1)
        XCTAssertEqual(state.weightRecords.count, 1)

        // Start in-flight loads before switching pet
        let staleCareToken = try XCTUnwrap(state.beginLoadingCare(isAppending: false, sessionGeneration: 1))
        let staleWeightToken = try XCTUnwrap(state.beginLoadingWeights(isAppending: false, sessionGeneration: 1))

        // Switch pet -> wipes all private data immediately
        XCTAssertTrue(state.resetForScopeChange(accountId: accountA, petId: pet2))
        XCTAssertTrue(state.careRecords.isEmpty)
        XCTAssertTrue(state.upcomingReminders.isEmpty)
        XCTAssertEqual(state.careSummary, .zero)
        XCTAssertNil(state.careNextCursor)
        XCTAssertFalse(state.careHasMore)
        XCTAssertTrue(state.weightRecords.isEmpty)
        XCTAssertNil(state.latestWeightKg)
        XCTAssertEqual(state.weightTotalCount, 0)

        // Stale pet1 responses are rejected
        XCTAssertFalse(state.applyCareRecordsResponse(careResp, isAppending: false, token: staleCareToken, currentSessionGeneration: 1))
        XCTAssertFalse(state.applyWeightRecordsResponse(weightResp, isAppending: false, token: staleWeightToken, currentSessionGeneration: 1))
        XCTAssertTrue(state.careRecords.isEmpty)
        XCTAssertTrue(state.weightRecords.isEmpty)

        // Switch account -> also wipes and blocks stale session responses
        let pet2Token = try XCTUnwrap(state.beginLoadingCare(isAppending: false, sessionGeneration: 1))
        XCTAssertTrue(state.resetForScopeChange(accountId: accountB, petId: pet2))
        XCTAssertFalse(state.applyCareRecordsResponse(careResp, isAppending: false, token: pet2Token, currentSessionGeneration: 2))
    }

    // MARK: - 5. 403 Revocation Priority vs Cross-Scope Ignored 403

    func testSameScopeStale403RevokesAndPurgesWhileCrossScope403IsIgnored() throws {
        let accountA = UUID()
        let accountB = UUID()
        let pet1 = UUID()
        let pet2 = UUID()

        var state = PetCareLogState(accountId: accountA, petId: pet1)
        let firstToken = try XCTUnwrap(state.beginLoadingCare(isAppending: false, sessionGeneration: 1))
        let careResp = PetCareRecordsResponseDto(
            data: [makeCareRecord(petId: pet1.uuidString.lowercased(), nextDueAt: baseTime.addingTimeInterval(3600), dueStatus: .dueSoon)],
            upcomingReminders: [makeCareRecord(petId: pet1.uuidString.lowercased(), nextDueAt: baseTime.addingTimeInterval(3600), dueStatus: .dueSoon)],
            summary: PetCareSummaryDto(total: 1, overdueCount: 0, dueSoonCount: 1),
            nextCursor: nil,
            hasMore: false
        )
        XCTAssertTrue(state.applyCareRecordsResponse(careResp, isAppending: false, token: firstToken, currentSessionGeneration: 1))

        let weightToken = try XCTUnwrap(state.beginLoadingWeights(isAppending: false, sessionGeneration: 1))
        XCTAssertTrue(
            state.applyWeightRecordsResponse(
                PetWeightRecordsResponseDto(
                    data: [makeWeightRecord(petId: pet1.uuidString.lowercased(), weightKg: 5.0)],
                    latestWeightKg: 5.0,
                    minWeightKg: 5.0,
                    maxWeightKg: 5.0,
                    totalCount: 1
                ),
                isAppending: false,
                token: weightToken,
                currentSessionGeneration: 1
            )
        )

        // User switches category -> bumps careGeneration and clears stale cursor
        let oldFilterToken = try XCTUnwrap(state.beginLoadingCare(isAppending: false, sessionGeneration: 1))
        XCTAssertTrue(state.selectCategory(.vaccine))
        XCTAssertNil(state.careNextCursor)
        XCTAssertFalse(state.careHasMore)
        let newFilterToken = try XCTUnwrap(state.beginLoadingCare(isAppending: false, sessionGeneration: 1))

        // Late 403 from another account or another pet must be ignored
        XCTAssertFalse(state.handleAccessDenied(forAccountId: accountB, petId: pet1))
        XCTAssertFalse(state.handleAccessDenied(forAccountId: accountA, petId: pet2))
        XCTAssertFalse(state.accessDenied)
        XCTAssertEqual(state.weightRecords.count, 1)

        // Late 403 from OLD generation of SAME (accountA, pet1) MUST still revoke & purge everything
        let careGenBefore = state.careGeneration
        let weightGenBefore = state.weightGeneration
        XCTAssertTrue(state.handleAccessDenied(for: oldFilterToken, errorMessage: "暂无访问权限"))
        XCTAssertTrue(state.accessDenied)
        XCTAssertEqual(state.careGeneration, careGenBefore + 1)
        XCTAssertEqual(state.weightGeneration, weightGenBefore + 1)
        XCTAssertTrue(state.careRecords.isEmpty)
        XCTAssertTrue(state.upcomingReminders.isEmpty)
        XCTAssertEqual(state.careSummary, .zero)
        XCTAssertTrue(state.weightRecords.isEmpty)
        XCTAssertNil(state.latestWeightKg)
        XCTAssertFalse(state.isLoadingCare)
        XCTAssertFalse(state.isLoadingWeights)

        // Subsequent late 200 from newFilterToken is rejected because accessDenied == true & generation bumped
        XCTAssertFalse(state.applyCareRecordsResponse(careResp, isAppending: false, token: newFilterToken, currentSessionGeneration: 1))
    }

    // MARK: - 6. Write Mutations Bump Generation & Update In Place + Request Guard

    func testCareAndWeightMutationsBumpGenerationAndBlockStaleGets() throws {
        let account = UUID()
        let pet = UUID()
        let petStr = pet.uuidString.lowercased()

        var state = PetCareLogState(accountId: account, petId: pet)
        let inFlightCareGet = try XCTUnwrap(state.beginLoadingCare(isAppending: false, sessionGeneration: 5))
        let mutationScope = state.makeMutationScope(sessionGeneration: 5)

        // Create care record (dueSoon)
        let createdCare = makeCareRecord(
            id: "11111111-1111-1111-1111-111111111111",
            petId: petStr,
            category: .vaccine,
            title: "狂犬疫苗",
            performedAt: baseTime,
            nextDueAt: baseTime.addingTimeInterval(2 * 86_400),
            dueStatus: .dueSoon
        )
        XCTAssertTrue(state.applyCreatedCareRecord(createdCare, scope: mutationScope, currentSessionGeneration: 5))
        XCTAssertEqual(state.careRecords.count, 1)
        XCTAssertEqual(state.upcomingReminders.count, 1)
        XCTAssertEqual(state.careSummary, PetCareSummaryDto(total: 1, overdueCount: 0, dueSoonCount: 1))

        // Earlier in-flight GET must be rejected because create bumped careGeneration
        let staleCareResponse = PetCareRecordsResponseDto(data: [], upcomingReminders: [], summary: .zero)
        XCTAssertFalse(state.applyCareRecordsResponse(staleCareResponse, isAppending: false, token: inFlightCareGet, currentSessionGeneration: 5))
        XCTAssertEqual(state.careRecords.count, 1)

        // Edit care record: clear reminder -> dueStatus becomes .none
        let updatedCare = makeCareRecord(
            id: createdCare.id,
            petId: petStr,
            category: .vaccine,
            title: "狂犬疫苗（已完成）",
            performedAt: baseTime,
            nextDueAt: nil,
            dueStatus: PetCareDueStatus.none
        )
        XCTAssertTrue(state.applyUpdatedCareRecord(updatedCare, scope: mutationScope, currentSessionGeneration: 5))
        XCTAssertEqual(state.careRecords.first?.title, "狂犬疫苗（已完成）")
        XCTAssertTrue(state.upcomingReminders.isEmpty)
        XCTAssertEqual(state.careSummary, PetCareSummaryDto(total: 1, overdueCount: 0, dueSoonCount: 0))

        // Delete care record
        XCTAssertTrue(state.applyDeletedCareRecord(id: createdCare.id, scope: mutationScope, currentSessionGeneration: 5))
        XCTAssertTrue(state.careRecords.isEmpty)
        XCTAssertEqual(state.careSummary, .zero)

        // Weight mutations + stale GET rejection
        let inFlightWeightGet = try XCTUnwrap(state.beginLoadingWeights(isAppending: false, sessionGeneration: 5))
        let w1 = makeWeightRecord(id: "aaaa1111-1111-1111-1111-111111111111", petId: petStr, weightKg: 4.10, recordedAt: baseTime)
        let w2 = makeWeightRecord(id: "aaaa2222-2222-2222-2222-222222222222", petId: petStr, weightKg: 4.35, recordedAt: baseTime.addingTimeInterval(86_400))

        XCTAssertTrue(state.applyCreatedWeightRecord(w1, scope: mutationScope, currentSessionGeneration: 5))
        XCTAssertTrue(state.applyCreatedWeightRecord(w2, scope: mutationScope, currentSessionGeneration: 5))
        XCTAssertEqual(state.weightRecords.map(\.id), [w2.id, w1.id])
        XCTAssertEqual(state.latestWeightKg ?? 0, 4.35, accuracy: 0.0001)
        XCTAssertEqual(state.previousWeightKg ?? 0, 4.10, accuracy: 0.0001)
        XCTAssertEqual(state.deltaKg ?? 0, 0.25, accuracy: 0.0001)
        XCTAssertEqual(state.minWeightKg ?? 0, 4.10, accuracy: 0.0001)
        XCTAssertEqual(state.maxWeightKg ?? 0, 4.35, accuracy: 0.0001)
        XCTAssertEqual(state.weightTotalCount, 2)

        // Stale weight GET blocked
        XCTAssertFalse(
            state.applyWeightRecordsResponse(
                PetWeightRecordsResponseDto(data: [], totalCount: 0),
                isAppending: false,
                token: inFlightWeightGet,
                currentSessionGeneration: 5
            )
        )
        XCTAssertEqual(state.weightRecords.count, 2)

        // Delete latest weight -> reverts to w1 with nil previous/delta
        XCTAssertTrue(state.applyDeletedWeightRecord(id: w2.id, scope: mutationScope, currentSessionGeneration: 5))
        XCTAssertEqual(state.latestWeightKg ?? 0, 4.10, accuracy: 0.0001)
        XCTAssertNil(state.previousWeightKg)
        XCTAssertNil(state.deltaKg)
        XCTAssertEqual(state.weightTotalCount, 1)
    }

    func testPetCareRequestGuardBlocksPreDispatchOnAccountOrSessionChange() async throws {
        let accountA = UUID()
        let accountB = UUID()

        // Valid match -> executes once
        var sendCount = 0
        let value = try await PetCareRequestGuard.executeGuarded(
            expectedAccountId: accountA,
            expectedSessionGen: 3,
            accountIdProvider: { accountA },
            sessionGenProvider: { 3 },
            operation: {
                sendCount += 1
                return "ok"
            }
        )
        XCTAssertEqual(value, "ok")
        XCTAssertEqual(sendCount, 1)

        // Account switched before dispatch -> throws CancellationError and sends 0 requests
        var switchedSendCount = 0
        do {
            _ = try await PetCareRequestGuard.executeGuarded(
                expectedAccountId: accountA,
                expectedSessionGen: 3,
                accountIdProvider: { accountB },
                sessionGenProvider: { 3 },
                operation: {
                    switchedSendCount += 1
                    return "never"
                }
            )
            XCTFail("Expected CancellationError on account switch")
        } catch is CancellationError {
            XCTAssertEqual(switchedSendCount, 0)
        }

        // Session generation rotated before dispatch -> throws CancellationError and sends 0 requests
        var rotatedSendCount = 0
        do {
            _ = try await PetCareRequestGuard.executeGuarded(
                expectedAccountId: accountA,
                expectedSessionGen: 3,
                accountIdProvider: { accountA },
                sessionGenProvider: { 4 },
                operation: {
                    rotatedSendCount += 1
                    return "never"
                }
            )
            XCTFail("Expected CancellationError on session rotation")
        } catch is CancellationError {
            XCTAssertEqual(rotatedSendCount, 0)
        }

        // Signed out (currentAccountId == nil) -> throws CancellationError
        XCTAssertThrowsError(
            try PetCareRequestGuard.ensureCanProceed(
                expectedAccountId: accountA,
                currentAccountId: nil,
                expectedSessionGen: 3,
                currentSessionGen: 3
            )
        ) { error in
            XCTAssertTrue(error is CancellationError)
        }
    }

    // MARK: - 7. Weight Trend Chart Points Projection & Delta

    func testWeightChartPointsAscendingNormalizationAndZeroSpanSafety() throws {
        let account = UUID()
        let pet = UUID()
        var state = PetCareLogState(accountId: account, petId: pet)
        let scope = state.makeMutationScope(sessionGeneration: 1)

        // Single point -> normalizedY == 0.5 (no divide-by-zero)
        let p1 = makeWeightRecord(id: "w1", weightKg: 4.00, recordedAt: baseTime)
        XCTAssertTrue(state.applyCreatedWeightRecord(p1, scope: scope, currentSessionGeneration: 1))
        let singlePoints = state.weightChartPoints()
        XCTAssertEqual(singlePoints.count, 1)
        XCTAssertEqual(singlePoints[0].normalizedY, 0.5, accuracy: 0.0001)

        // All equal weights -> all normalizedY == 0.5 (no divide-by-zero)
        let p2 = makeWeightRecord(id: "w2", weightKg: 4.00, recordedAt: baseTime.addingTimeInterval(86_400))
        XCTAssertTrue(state.applyCreatedWeightRecord(p2, scope: scope, currentSessionGeneration: 1))
        let flatPoints = state.weightChartPoints()
        XCTAssertEqual(flatPoints.map(\.id), ["w1", "w2"])
        XCTAssertEqual(flatPoints[0].normalizedY, 0.5, accuracy: 0.0001)
        XCTAssertEqual(flatPoints[1].normalizedY, 0.5, accuracy: 0.0001)
        XCTAssertEqual(state.deltaKg ?? 99, 0.0, accuracy: 0.0001)

        // Distinct weights with decrease -> ascending order, normalized [0...1], negative delta
        let p3 = makeWeightRecord(id: "w3", weightKg: 5.00, recordedAt: baseTime.addingTimeInterval(2 * 86_400))
        let p4 = makeWeightRecord(id: "w4", weightKg: 4.50, recordedAt: baseTime.addingTimeInterval(3 * 86_400))
        XCTAssertTrue(state.applyCreatedWeightRecord(p3, scope: scope, currentSessionGeneration: 1))
        XCTAssertTrue(state.applyCreatedWeightRecord(p4, scope: scope, currentSessionGeneration: 1))

        XCTAssertEqual(state.deltaKg ?? 0, -0.50, accuracy: 0.0001)

        // Limit = 3 keeps latest 3 points (w2, w3, w4) in ascending chronological order
        let limitedPoints = state.weightChartPoints(limit: 3)
        XCTAssertEqual(limitedPoints.map(\.id), ["w2", "w3", "w4"])
        XCTAssertEqual(limitedPoints[0].normalizedY, 0.0, accuracy: 0.0001) // 4.00
        XCTAssertEqual(limitedPoints[1].normalizedY, 1.0, accuracy: 0.0001) // 5.00
        XCTAssertEqual(limitedPoints[2].normalizedY, 0.5, accuracy: 0.0001) // 4.50
    }

    // MARK: - 8. Permission Matrix (Owner vs Family Member)

    func testCanModifyOrDeletePermissionMatrix() {
        let user10UUID = RemoteIDMapper.userUUID(from: 10)
        let user20UUID = RemoteIDMapper.userUUID(from: 20)

        // Owner can modify/delete anyone's record
        XCTAssertTrue(PetCareLogState.canModifyOrDelete(createdByUserId: 20, currentUserId: user10UUID, isPetOwner: true))
        XCTAssertTrue(PetCareLogState.canModifyOrDelete(createdByUserId: 10, currentUserId: user10UUID, isPetOwner: true))
        XCTAssertTrue(PetCareLogState.canModifyOrDelete(createdByUserId: 0, currentUserId: nil, isPetOwner: true))

        // Family member can modify/delete only their own created records
        XCTAssertTrue(PetCareLogState.canModifyOrDelete(createdByUserId: 20, currentUserId: user20UUID, isPetOwner: false))
        XCTAssertFalse(PetCareLogState.canModifyOrDelete(createdByUserId: 10, currentUserId: user20UUID, isPetOwner: false))
        XCTAssertFalse(PetCareLogState.canModifyOrDelete(createdByUserId: 20, currentUserId: nil, isPetOwner: false))
        XCTAssertFalse(PetCareLogState.canModifyOrDelete(createdByUserId: 0, currentUserId: user20UUID, isPetOwner: false))
    }

    // MARK: - 9. Regression: 403 Under Task Cancellation & 404/401 Cache Purge

    func testCancelledTask403StillPrioritizesRevocationAnd404Or401PurgesCaches() async throws {
        let accountA = UUID()
        let accountB = UUID()
        let pet1 = UUID()
        let pet2 = UUID()

        var state = PetCareLogState(accountId: accountA, petId: pet1)
        let initCareToken = try XCTUnwrap(state.beginLoadingCare(isAppending: false, sessionGeneration: 1))
        let careResp = PetCareRecordsResponseDto(
            data: [makeCareRecord(petId: pet1.uuidString.lowercased(), nextDueAt: baseTime.addingTimeInterval(3600), dueStatus: .dueSoon)],
            upcomingReminders: [makeCareRecord(petId: pet1.uuidString.lowercased(), nextDueAt: baseTime.addingTimeInterval(3600), dueStatus: .dueSoon)],
            summary: PetCareSummaryDto(total: 1, overdueCount: 0, dueSoonCount: 1)
        )
        XCTAssertTrue(state.applyCareRecordsResponse(careResp, isAppending: false, token: initCareToken, currentSessionGeneration: 1))

        let initWeightToken = try XCTUnwrap(state.beginLoadingWeights(isAppending: false, sessionGeneration: 1))
        XCTAssertTrue(
            state.applyWeightRecordsResponse(
                PetWeightRecordsResponseDto(
                    data: [makeWeightRecord(petId: pet1.uuidString.lowercased(), weightKg: 4.50)],
                    latestWeightKg: 4.50,
                    minWeightKg: 4.50,
                    maxWeightKg: 4.50,
                    totalCount: 1
                ),
                isAppending: false,
                token: initWeightToken,
                currentSessionGeneration: 1
            )
        )

        // Launch an older filter request, then switch filter & start a newer request
        let oldFilterToken = try XCTUnwrap(state.beginLoadingCare(isAppending: false, sessionGeneration: 1))
        XCTAssertTrue(state.selectCategory(.deworming))
        let newFilterToken = try XCTUnwrap(state.beginLoadingCare(isAppending: false, sessionGeneration: 1))

        // Simulate a cancelled task whose HTTP response still surfaces APIError.server(403)
        let requestReceived = DispatchSemaphore(value: 0)
        let release403 = DispatchSemaphore(value: 0)
        let task = Task<(wasCancelled: Bool, error: Error), Never> {
            requestReceived.signal()
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                DispatchQueue.global().async {
                    _ = release403.wait(timeout: .now() + 5)
                    continuation.resume()
                }
            }
            return (Task.isCancelled, APIError.server(status: 403, message: "Forbidden"))
        }

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.global().async {
                _ = requestReceived.wait(timeout: .now() + 5)
                continuation.resume()
            }
        }
        task.cancel()
        release403.signal()

        let outcome = await task.value
        XCTAssertTrue(outcome.wasCancelled, "Task must be cancelled before 403 arrives")
        XCTAssertTrue(PetCareLogState.isAccessDeniedError(outcome.error))

        // 403 must be handled BEFORE any `if Task.isCancelled { return }` early exit
        let careGenBefore = state.careGeneration
        let weightGenBefore = state.weightGeneration
        XCTAssertTrue(state.handleAccessDenied(for: oldFilterToken, errorMessage: "暂无权限"))
        XCTAssertTrue(state.accessDenied)
        XCTAssertEqual(state.careGeneration, careGenBefore + 1)
        XCTAssertEqual(state.weightGeneration, weightGenBefore + 1)
        XCTAssertTrue(state.careRecords.isEmpty)
        XCTAssertTrue(state.upcomingReminders.isEmpty)
        XCTAssertEqual(state.careSummary, .zero)
        XCTAssertTrue(state.weightRecords.isEmpty)
        XCTAssertNil(state.latestWeightKg)
        XCTAssertFalse(state.applyCareRecordsResponse(careResp, isAppending: false, token: newFilterToken, currentSessionGeneration: 1))

        // Verify 404 / 401 cache purge helper clears caches & bumps both generations without setting accessDenied
        var state2 = PetCareLogState(accountId: accountA, petId: pet1)
        let token2 = try XCTUnwrap(state2.beginLoadingCare(isAppending: false, sessionGeneration: 2))
        XCTAssertTrue(state2.applyCareRecordsResponse(careResp, isAppending: false, token: token2, currentSessionGeneration: 2))
        let wToken2 = try XCTUnwrap(state2.beginLoadingWeights(isAppending: false, sessionGeneration: 2))
        XCTAssertTrue(
            state2.applyWeightRecordsResponse(
                PetWeightRecordsResponseDto(data: [makeWeightRecord(weightKg: 4.2)], latestWeightKg: 4.2, totalCount: 1),
                isAppending: false,
                token: wToken2,
                currentSessionGeneration: 2
            )
        )

        XCTAssertTrue(PetCareLogState.isResourceUnavailableOrUnauthorizedError(APIError.server(status: 404, message: "Not Found")))
        XCTAssertTrue(PetCareLogState.isResourceUnavailableOrUnauthorizedError(APIError.server(status: 401, message: "Unauthorized")))
        XCTAssertTrue(PetCareLogState.isResourceUnavailableOrUnauthorizedError(APIError.unauthorized(nil)))
        XCTAssertFalse(PetCareLogState.isResourceUnavailableOrUnauthorizedError(APIError.server(status: 500, message: "Internal")))

        // Cross-scope 404/401 ignored
        XCTAssertFalse(state2.handleResourceUnavailableOrUnauthorized(forAccountId: accountB, petId: pet1, errorMessage: "gone"))
        XCTAssertFalse(state2.handleResourceUnavailableOrUnauthorized(forAccountId: accountA, petId: pet2, errorMessage: "gone"))
        XCTAssertEqual(state2.careRecords.count, 1)

        // Same-scope 404/401 purges private caches, sets accessDenied = true, and bumps both generations
        let cGen = state2.careGeneration
        let wGen = state2.weightGeneration
        XCTAssertTrue(state2.handleResourceUnavailableOrUnauthorized(forAccountId: accountA, petId: pet1, errorMessage: "宠物已删除"))
        XCTAssertTrue(state2.accessDenied)
        XCTAssertEqual(state2.errorMessage, "宠物已删除")
        XCTAssertEqual(state2.careGeneration, cGen + 1)
        XCTAssertEqual(state2.weightGeneration, wGen + 1)
        XCTAssertTrue(state2.careRecords.isEmpty)
        XCTAssertTrue(state2.upcomingReminders.isEmpty)
        XCTAssertTrue(state2.weightRecords.isEmpty)
        XCTAssertFalse(state2.hasLoadedCare)
        XCTAssertFalse(state2.hasLoadedWeights)
        XCTAssertFalse(state2.pendingAuthoritativeCareRefresh)
        XCTAssertFalse(state2.pendingAuthoritativeWeightRefresh)
    }

    // MARK: - 10. Regression: Entry Access Evaluator Permission Matrix

    func testEntryAccessEvaluatorFullPermissionMatrix() {
        let ownerId = UUID()
        let memberId = UUID()

        // Logged-in owner always has access regardless of familyAccess state
        for status in PetCareFamilyAccessStatus.allCases {
            XCTAssertTrue(
                PetCareEntryAccessEvaluator.canAccessCareLog(
                    isLoggedIn: true,
                    currentUserId: ownerId,
                    petOwnerId: ownerId,
                    familyAccess: status
                ),
                "Owner must have access even when familyAccess=\(status)"
            )
        }

        // Logged-in active family member has access
        XCTAssertTrue(
            PetCareEntryAccessEvaluator.canAccessCareLog(
                isLoggedIn: true,
                currentUserId: memberId,
                petOwnerId: ownerId,
                familyAccess: .activeMember
            )
        )

        // All non-active statuses fail closed for non-owners
        for deniedStatus in [
            PetCareFamilyAccessStatus.pendingInvite,
            .revoked,
            .blocked,
            .unknown,
            .none,
        ] {
            XCTAssertFalse(
                PetCareEntryAccessEvaluator.canAccessCareLog(
                    isLoggedIn: true,
                    currentUserId: memberId,
                    petOwnerId: ownerId,
                    familyAccess: deniedStatus
                ),
                "Non-owner with familyAccess=\(deniedStatus) must be denied"
            )
        }

        // Logged-out user always fails closed (even if UUID or familyAccess looks valid)
        XCTAssertFalse(
            PetCareEntryAccessEvaluator.canAccessCareLog(
                isLoggedIn: false,
                currentUserId: nil,
                petOwnerId: ownerId,
                familyAccess: .none
            )
        )
        XCTAssertFalse(
            PetCareEntryAccessEvaluator.canAccessCareLog(
                isLoggedIn: false,
                currentUserId: ownerId,
                petOwnerId: ownerId,
                familyAccess: .activeMember
            )
        )
        XCTAssertFalse(
            PetCareEntryAccessEvaluator.canAccessCareLog(
                isLoggedIn: false,
                currentUserId: memberId,
                petOwnerId: ownerId,
                familyAccess: .activeMember
            )
        )
        // Broken logged-in state without currentUserId fails closed
        XCTAssertFalse(
            PetCareEntryAccessEvaluator.canAccessCareLog(
                isLoggedIn: true,
                currentUserId: nil,
                petOwnerId: ownerId,
                familyAccess: .activeMember
            )
        )
    }

    // MARK: - 11. Regression: PetCareLiveScopeBox Pet Switch Invalidation

    @MainActor
    func testLiveScopeBoxInvalidatesOldMutationScopeImmediatelyOnPetSwitch() throws {
        let accountA = UUID()
        let accountB = UUID()
        let pet1 = UUID()
        let pet2 = UUID()

        let scopeBox = PetCareLiveScopeBox(accountId: accountA, petId: pet1)
        let capturedPetId = pet1
        let oldScope = try XCTUnwrap(scopeBox.makeMutationScope(sessionGeneration: 7))
        XCTAssertEqual(oldScope.petId, capturedPetId)
        XCTAssertTrue(scopeBox.isActive)

        // Closure captures old pet1 value alongside the shared live scope box
        let validateStaleClosure: (UInt64) -> Bool = { currentGen in
            XCTAssertEqual(capturedPetId, pet1)
            return scopeBox.matches(oldScope, currentSessionGeneration: currentGen)
        }

        XCTAssertTrue(validateStaleClosure(7))

        // Switch pet in host container -> old scope is immediately rejected even with same account & sessionGen
        scopeBox.update(accountId: accountA, petId: pet2)
        XCTAssertFalse(validateStaleClosure(7))

        // New pet2 scope matches live box
        let pet2Scope = try XCTUnwrap(scopeBox.makeMutationScope(sessionGeneration: 7))
        XCTAssertTrue(scopeBox.matches(pet2Scope, currentSessionGeneration: 7))

        // Session generation bump invalidates pet2Scope
        XCTAssertFalse(scopeBox.matches(pet2Scope, currentSessionGeneration: 8))

        // Account switch invalidates pet2Scope
        scopeBox.update(accountId: accountB, petId: pet2)
        XCTAssertFalse(scopeBox.matches(pet2Scope, currentSessionGeneration: 7))

        // Signed out (nil scope) never matches
        scopeBox.update(accountId: nil, petId: nil)
        XCTAssertFalse(scopeBox.isActive)
        XCTAssertNil(scopeBox.makeMutationScope(sessionGeneration: 7))
        let nilScope = PetCareMutationScope(accountId: nil, petId: nil, sessionGeneration: 7)
        XCTAssertFalse(scopeBox.matches(nilScope, currentSessionGeneration: 7))
    }

    // MARK: - 12. Regression: Post-Mutation Authoritative Refresh Policy (Initial GET In-Flight)

    func testPostMutationBeforeInitialGetTriggersAuthoritativeRefresh() throws {
        let account = UUID()
        let pet = UUID()
        let petStr = pet.uuidString.lowercased()

        var state = PetCareLogState(accountId: account, petId: pet)
        let scope = state.makeMutationScope(sessionGeneration: 1)

        // Initial GETs started but not yet finished
        _ = try XCTUnwrap(state.beginLoadingCare(isAppending: false, sessionGeneration: 1))
        _ = try XCTUnwrap(state.beginLoadingWeights(isAppending: false, sessionGeneration: 1))
        XCTAssertFalse(state.hasLoadedCare)
        XCTAssertFalse(state.hasLoadedWeights)

        // POST care succeeds while initial GET never completed
        let careRecord = makeCareRecord(petId: petStr, dueStatus: .dueSoon)
        XCTAssertTrue(state.applyCreatedCareRecord(careRecord, scope: scope, currentSessionGeneration: 1))
        XCTAssertFalse(state.hasLoadedCare)
        XCTAssertTrue(state.needsCareRefreshAfterMutation)

        // POST weight succeeds while initial GET never completed
        let weightRecord = makeWeightRecord(petId: petStr, weightKg: 4.25)
        XCTAssertTrue(state.applyCreatedWeightRecord(weightRecord, scope: scope, currentSessionGeneration: 1))
        XCTAssertFalse(state.hasLoadedWeights)
        XCTAssertTrue(state.needsWeightRefreshAfterCreation)

        // Once authoritative first page finishes (without hasMore and < 10 reminders), refresh no longer needed
        let careRefreshToken = try XCTUnwrap(state.beginLoadingCare(isAppending: false, sessionGeneration: 1))
        XCTAssertTrue(
            state.applyCareRecordsResponse(
                PetCareRecordsResponseDto(
                    data: [careRecord],
                    upcomingReminders: [careRecord],
                    summary: PetCareSummaryDto(total: 1, overdueCount: 0, dueSoonCount: 1),
                    nextCursor: nil,
                    hasMore: false
                ),
                isAppending: false,
                token: careRefreshToken,
                currentSessionGeneration: 1
            )
        )
        XCTAssertFalse(state.needsCareRefreshAfterMutation)

        let weightRefreshToken = try XCTUnwrap(state.beginLoadingWeights(isAppending: false, sessionGeneration: 1))
        XCTAssertTrue(
            state.applyWeightRecordsResponse(
                PetWeightRecordsResponseDto(
                    data: [weightRecord],
                    latestWeightKg: 4.25,
                    minWeightKg: 4.25,
                    maxWeightKg: 4.25,
                    totalCount: 1,
                    nextCursor: nil,
                    hasMore: false
                ),
                isAppending: false,
                token: weightRefreshToken,
                currentSessionGeneration: 1
            )
        )
        XCTAssertFalse(state.needsWeightRefreshAfterCreation)

        // Care reminders at cap (10) also require refresh after mutation
        let tenReminders = (0..<10).map { idx in
            makeCareRecord(
                id: String(format: "00000000-0000-0000-0000-%012d", idx + 1),
                petId: petStr,
                nextDueAt: baseTime.addingTimeInterval(TimeInterval((idx + 1) * 3600)),
                dueStatus: .dueSoon
            )
        }
        let cappedToken = try XCTUnwrap(state.beginLoadingCare(isAppending: false, sessionGeneration: 1))
        XCTAssertTrue(
            state.applyCareRecordsResponse(
                PetCareRecordsResponseDto(
                    data: tenReminders,
                    upcomingReminders: tenReminders,
                    summary: PetCareSummaryDto(total: 10, overdueCount: 0, dueSoonCount: 10),
                    nextCursor: nil,
                    hasMore: false
                ),
                isAppending: false,
                token: cappedToken,
                currentSessionGeneration: 1
            )
        )
        XCTAssertTrue(state.needsCareRefreshAfterMutation)
    }

    // MARK: - 13. Regression: 31 Weight Records Deletion Refresh Policy

    func testWeightDeletionWith31RecordsOrEmptyPageTriggersAuthoritativeRefresh() throws {
        let account = UUID()
        let pet = UUID()
        let petStr = pet.uuidString.lowercased()

        // 31 total weight records -> page 1 holds 30 records with weightHasMore == true
        var page1Records: [PetWeightRecordDto] = []
        for idx in 0..<30 {
            let weight: Double
            switch idx {
            case 0: weight = 5.50 // latest
            case 10: weight = 6.80 // global max
            case 20: weight = 3.10 // global min
            default: weight = 4.50
            }
            page1Records.append(
                makeWeightRecord(
                    id: String(format: "10000000-0000-0000-0000-%012d", idx + 1),
                    petId: petStr,
                    weightKg: weight,
                    recordedAt: baseTime.addingTimeInterval(TimeInterval(-idx * 86_400))
                )
            )
        }

        var state = PetCareLogState(accountId: account, petId: pet)
        let loadToken = try XCTUnwrap(state.beginLoadingWeights(isAppending: false, sessionGeneration: 1))
        XCTAssertTrue(
            state.applyWeightRecordsResponse(
                PetWeightRecordsResponseDto(
                    data: page1Records,
                    latestWeightKg: 5.50,
                    previousWeightKg: 4.50,
                    deltaKg: 1.00,
                    minWeightKg: 3.10,
                    maxWeightKg: 6.80,
                    totalCount: 31,
                    nextCursor: "weight-page-2",
                    hasMore: true
                ),
                isAppending: false,
                token: loadToken,
                currentSessionGeneration: 1
            )
        )
        XCTAssertTrue(state.weightHasMore)

        let scope = state.makeMutationScope(sessionGeneration: 1)

        // Delete global max -> must trigger authoritative refresh
        let maxRecord = page1Records[10]
        XCTAssertTrue(state.applyDeletedWeightRecord(id: maxRecord.id, scope: scope, currentSessionGeneration: 1))
        XCTAssertTrue(state.needsWeightRefreshAfterDeletion(deletedRecord: maxRecord))

        // Delete global min -> must trigger authoritative refresh
        let minRecord = page1Records[20]
        XCTAssertTrue(state.applyDeletedWeightRecord(id: minRecord.id, scope: scope, currentSessionGeneration: 1))
        XCTAssertTrue(state.needsWeightRefreshAfterDeletion(deletedRecord: minRecord))

        // Fully loaded 2-record page: deleting 1 leaves 1 -> no refresh needed; deleting last -> empty -> refresh needed
        var smallState = PetCareLogState(accountId: account, petId: pet)
        let smallToken = try XCTUnwrap(smallState.beginLoadingWeights(isAppending: false, sessionGeneration: 1))
        let r1 = makeWeightRecord(id: "20000000-0000-0000-0000-000000000001", petId: petStr, weightKg: 4.20, recordedAt: baseTime)
        let r2 = makeWeightRecord(id: "20000000-0000-0000-0000-000000000002", petId: petStr, weightKg: 4.50, recordedAt: baseTime.addingTimeInterval(86_400))
        XCTAssertTrue(
            smallState.applyWeightRecordsResponse(
                PetWeightRecordsResponseDto(
                    data: [r2, r1],
                    latestWeightKg: 4.50,
                    previousWeightKg: 4.20,
                    deltaKg: 0.30,
                    minWeightKg: 4.20,
                    maxWeightKg: 4.50,
                    totalCount: 2,
                    nextCursor: nil,
                    hasMore: false
                ),
                isAppending: false,
                token: smallToken,
                currentSessionGeneration: 1
            )
        )
        let smallScope = smallState.makeMutationScope(sessionGeneration: 1)
        XCTAssertTrue(smallState.applyDeletedWeightRecord(id: r2.id, scope: smallScope, currentSessionGeneration: 1))
        XCTAssertFalse(smallState.needsWeightRefreshAfterDeletion(deletedRecord: r2))

        XCTAssertTrue(smallState.applyDeletedWeightRecord(id: r1.id, scope: smallScope, currentSessionGeneration: 1))
        XCTAssertTrue(smallState.weightRecords.isEmpty)
        XCTAssertTrue(smallState.needsWeightRefreshAfterDeletion(deletedRecord: r1))
    }

    // MARK: - 14. Regression: Microsecond ISO-8601 Parsing & Tie-Break Ordering (P1-06)

    func testMicrosecondTimestampParsingAndSameMillisecondOrdering() throws {
        // Direct parser verification: 0, 1, 3, 6, 9 fractional digits & timezone offsets
        let tsEarlier = try XCTUnwrap(PetCareTimestampParser.parse("2026-12-30T08:00:00.123001Z"))
        let tsLater = try XCTUnwrap(PetCareTimestampParser.parse("2026-12-30T08:00:00.123900Z"))
        XCTAssertEqual(tsLater.epochMicros - tsEarlier.epochMicros, 899)

        let tsZeroFrac = try XCTUnwrap(PetCareTimestampParser.parse("2026-12-30T08:00:00Z"))
        let tsOneDigit = try XCTUnwrap(PetCareTimestampParser.parse("2026-12-30T08:00:00.5Z"))
        let tsThreeDigits = try XCTUnwrap(PetCareTimestampParser.parse("2026-12-30T08:00:00.123Z"))
        let tsNineDigits = try XCTUnwrap(PetCareTimestampParser.parse("2026-12-30T08:00:00.123456999Z"))
        let tsOffsetPlus8 = try XCTUnwrap(PetCareTimestampParser.parse("2026-12-30T16:00:00.123900+08:00"))
        let tsOffsetMinus530 = try XCTUnwrap(PetCareTimestampParser.parse("2026-12-30T02:30:00.123900-05:30"))

        XCTAssertEqual(tsOneDigit.epochMicros - tsZeroFrac.epochMicros, 500_000)
        XCTAssertEqual(tsThreeDigits.epochMicros - tsZeroFrac.epochMicros, 123_000)
        XCTAssertEqual(tsNineDigits.epochMicros - tsZeroFrac.epochMicros, 123_456)
        XCTAssertEqual(tsOffsetPlus8.epochMicros, tsLater.epochMicros)
        XCTAssertEqual(tsOffsetMinus530.epochMicros, tsLater.epochMicros)
        XCTAssertNil(PetCareTimestampParser.parse("2026-02-29T00:00:00Z"))
        XCTAssertNil(PetCareTimestampParser.parse("2026-12-30T08:00:00.Z"))
        XCTAssertNil(PetCareTimestampParser.parse("not-a-timestamp"))

        // Decode two care records in the SAME millisecond (.123001Z vs .123900Z) with REVERSED IDs:
        // "zzzz..." is earlier (.123001Z), "aaaa..." is later (.123900Z).
        // If milliseconds were truncated, `id DESC` would wrongly put "zzzz..." first!
        let careJSON = """
        {
          "data": [
            {
              "id": "zzzzzzzz-1111-1111-1111-111111111111",
              "petId": "22222222-2222-2222-2222-222222222222",
              "category": "vaccine",
              "title": "较早微秒记录",
              "performedAt": "2026-12-30T08:00:00.123001Z",
              "nextDueAt": null,
              "dueStatus": "none",
              "createdByUserId": 1,
              "createdByDisplayName": "小橘家长",
              "createdAt": "2026-12-30T08:00:00.123001Z",
              "updatedAt": "2026-12-30T08:00:00.123001Z"
            },
            {
              "id": "aaaaaaaa-1111-1111-1111-111111111111",
              "petId": "22222222-2222-2222-2222-222222222222",
              "category": "vaccine",
              "title": "较晚微秒记录",
              "performedAt": "2026-12-30T08:00:00.123900Z",
              "nextDueAt": null,
              "dueStatus": "none",
              "createdByUserId": 1,
              "createdByDisplayName": "小橘家长",
              "createdAt": "2026-12-30T08:00:00.123900Z",
              "updatedAt": "2026-12-30T08:00:00.123900Z"
            }
          ],
          "upcomingReminders": [],
          "summary": { "total": 2, "overdueCount": 0, "dueSoonCount": 0 },
          "nextCursor": null,
          "hasMore": false
        }
        """.data(using: .utf8)!

        let decodedCare = try MettageJSON.makeDecoder().decode(PetCareRecordsResponseDto.self, from: careJSON)
        let earlierCare = decodedCare.data[0]
        let laterCare = decodedCare.data[1]
        XCTAssertEqual(laterCare.performedAtMicros - earlierCare.performedAtMicros, 899)

        let account = UUID()
        let pet = UUID()
        var state = PetCareLogState(accountId: account, petId: pet)
        let scope = state.makeMutationScope(sessionGeneration: 1)
        XCTAssertTrue(state.applyCreatedCareRecord(earlierCare, scope: scope, currentSessionGeneration: 1))
        XCTAssertTrue(state.applyCreatedCareRecord(laterCare, scope: scope, currentSessionGeneration: 1))
        XCTAssertEqual(state.careRecords.map(\.id), [laterCare.id, earlierCare.id])

        // Same-millisecond microsecond ordering for weight records + ascending chart projection
        let weightJSON = """
        {
          "data": [
            {
              "id": "zzzzzzzz-2222-2222-2222-222222222222",
              "petId": "22222222-2222-2222-2222-222222222222",
              "weightKg": 4.10,
              "recordedAt": "2026-12-30T08:00:00.123001Z",
              "createdByUserId": 1,
              "createdByDisplayName": "小橘家长",
              "createdAt": "2026-12-30T08:00:00.123001Z"
            },
            {
              "id": "aaaaaaaa-2222-2222-2222-222222222222",
              "petId": "22222222-2222-2222-2222-222222222222",
              "weightKg": 4.30,
              "recordedAt": "2026-12-30T08:00:00.123900Z",
              "createdByUserId": 1,
              "createdByDisplayName": "小橘家长",
              "createdAt": "2026-12-30T08:00:00.123900Z"
            }
          ],
          "latestWeightKg": 4.30,
          "previousWeightKg": 4.10,
          "deltaKg": 0.20,
          "minWeightKg": 4.10,
          "maxWeightKg": 4.30,
          "totalCount": 2,
          "nextCursor": null,
          "hasMore": false
        }
        """.data(using: .utf8)!

        let decodedWeights = try MettageJSON.makeDecoder().decode(PetWeightRecordsResponseDto.self, from: weightJSON)
        let earlierWeight = decodedWeights.data[0]
        let laterWeight = decodedWeights.data[1]
        XCTAssertEqual(laterWeight.recordedAtMicros - earlierWeight.recordedAtMicros, 899)

        let weightToken = try XCTUnwrap(state.beginLoadingWeights(isAppending: false, sessionGeneration: 1))
        XCTAssertTrue(state.applyWeightRecordsResponse(decodedWeights, isAppending: false, token: weightToken, currentSessionGeneration: 1))
        XCTAssertEqual(state.weightRecords.map(\.id), [laterWeight.id, earlierWeight.id])
        XCTAssertEqual(state.weightChartPoints().map(\.id), [earlierWeight.id, laterWeight.id])
    }

    // MARK: - 15. Regression: Decimal Half-Up Rounding Boundaries (P2-01)

    func testDecimalWeightRoundingBoundaries() throws {
        // Binary Double `(4.015 * 100).rounded() / 100` would yield 4.01; Decimal `.plain` yields 4.02
        let rounded4015 = try PetWeightFormDraft.parseAndRoundWeightKg("4.015")
        XCTAssertEqual(rounded4015, 4.02, accuracy: 0.0000001)

        // Binary Double `(1.005 * 100).rounded() / 100` would yield 1.00; Decimal `.plain` yields 1.01
        let rounded1005 = try PetWeightFormDraft.parseAndRoundWeightKg("1.005")
        XCTAssertEqual(rounded1005, 1.01, accuracy: 0.0000001)

        // End-to-end through validatedCreateRequest()
        let req1 = try PetWeightFormDraft(weightInput: "4.015", recordedAt: baseTime).validatedCreateRequest()
        XCTAssertEqual(req1.weightKg, 4.02, accuracy: 0.0000001)
        let req2 = try PetWeightFormDraft(weightInput: "1.005", recordedAt: baseTime).validatedCreateRequest()
        XCTAssertEqual(req2.weightKg, 1.01, accuracy: 0.0000001)

        // Out-of-range decimal boundaries rejected before rounding
        XCTAssertThrowsError(try PetWeightFormDraft.parseAndRoundWeightKg("0.049")) { error in
            XCTAssertEqual(error as? PetWeightFormDraft.ValidationError, .weightOutOfRange(min: 0.05, max: 150.00))
        }
        XCTAssertThrowsError(try PetWeightFormDraft.parseAndRoundWeightKg("150.001")) { error in
            XCTAssertEqual(error as? PetWeightFormDraft.ValidationError, .weightOutOfRange(min: 0.05, max: 150.00))
        }
    }

    // MARK: - 16. Regression: Abnormal Weight Filtering & Real RemoteAPIRepository Zero-Request Guard

    func testWeightChartFiltersZeroPointsAndAbnormalServerWeights() throws {
        let account = UUID()
        let pet = UUID()
        var state = PetCareLogState(accountId: account, petId: pet)

        // 0 points -> empty chart
        XCTAssertTrue(state.weightChartPoints().isEmpty)

        // Mix of invalid server weights (negative, zero, > 150, NaN, +Inf) and valid points
        let badNeg = makeWeightRecord(id: "bad-neg", weightKg: -3.5, recordedAt: baseTime.addingTimeInterval(10))
        let badZero = makeWeightRecord(id: "bad-zero", weightKg: 0.0, recordedAt: baseTime.addingTimeInterval(20))
        let badHigh = makeWeightRecord(id: "bad-high", weightKg: 150.01, recordedAt: baseTime.addingTimeInterval(30))
        let badExtreme = makeWeightRecord(id: "bad-999", weightKg: 999.0, recordedAt: baseTime.addingTimeInterval(40))
        let badNaN = makeWeightRecord(id: "bad-nan", weightKg: .nan, recordedAt: baseTime.addingTimeInterval(50))
        let badInf = makeWeightRecord(id: "bad-inf", weightKg: .infinity, recordedAt: baseTime.addingTimeInterval(60))

        let valid1 = makeWeightRecord(id: "valid-1", weightKg: 4.00, recordedAt: baseTime.addingTimeInterval(100))
        let valid2 = makeWeightRecord(id: "valid-2", weightKg: 4.50, recordedAt: baseTime.addingTimeInterval(200))
        let valid3 = makeWeightRecord(id: "valid-3", weightKg: 5.00, recordedAt: baseTime.addingTimeInterval(300))

        let token = try XCTUnwrap(state.beginLoadingWeights(isAppending: false, sessionGeneration: 1))
        XCTAssertTrue(
            state.applyWeightRecordsResponse(
                PetWeightRecordsResponseDto(
                    data: [valid3, valid2, valid1, badInf, badNaN, badExtreme, badHigh, badZero, badNeg],
                    latestWeightKg: 5.00,
                    minWeightKg: 4.00,
                    maxWeightKg: 5.00,
                    totalCount: 9
                ),
                isAppending: false,
                token: token,
                currentSessionGeneration: 1
            )
        )

        let points = state.weightChartPoints(limit: 12)
        XCTAssertEqual(points.map(\.id), ["valid-1", "valid-2", "valid-3"])
        XCTAssertEqual(points[0].normalizedY, 0.0, accuracy: 0.0001)
        XCTAssertEqual(points[1].normalizedY, 0.5, accuracy: 0.0001)
        XCTAssertEqual(points[2].normalizedY, 1.0, accuracy: 0.0001)

        // All-invalid dataset -> empty chart (never divides by zero or produces NaN)
        var allBadState = PetCareLogState(accountId: account, petId: pet)
        let badToken = try XCTUnwrap(allBadState.beginLoadingWeights(isAppending: false, sessionGeneration: 1))
        XCTAssertTrue(
            allBadState.applyWeightRecordsResponse(
                PetWeightRecordsResponseDto(data: [badNeg, badZero, badHigh, badNaN, badInf], totalCount: 5),
                isAppending: false,
                token: badToken,
                currentSessionGeneration: 1
            )
        )
        XCTAssertTrue(allBadState.weightChartPoints().isEmpty)
    }

    @MainActor
    func testRemoteRepositoryPetCareGuardBlocksStaleRequestsBeforeURLProtocolDispatch() async throws {
        PetCareStubURLProtocol.reset()
        defer { PetCareStubURLProtocol.reset() }

        let schema = Schema([
            UserAccount.self,
            Pet.self,
            Post.self,
            Comment.self,
            LikeRelation.self,
            FollowRelation.self,
        ])
        let container = try ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]
        )
        let context = container.mainContext
        let localRepo = LocalSwiftDataRepository(context: context)
        let session = AppSession()

        let stubConfig = URLSessionConfiguration.ephemeral
        stubConfig.protocolClasses = [PetCareStubURLProtocol.self]
        let stubSession = URLSession(configuration: stubConfig)
        let api = APIClient(baseURL: URL(string: "https://example.test/api/v1")!, urlSession: stubSession)
        let remoteRepo = RemoteAPIRepository(context: context, api: api, session: session)

        let accountAId = RemoteIDMapper.userUUID(from: 101)
        let accountBId = RemoteIDMapper.userUUID(from: 202)
        let accountA = UserAccount(id: accountAId, displayName: "Account A", handle: "@a", emailOrPhone: "a@mettage.app")
        let accountB = UserAccount(id: accountBId, displayName: "Account B", handle: "@b", emailOrPhone: "b@mettage.app")
        context.insert(accountA)
        context.insert(accountB)

        api.updateTokens(token: "token-a", refreshToken: "refresh-a")
        session.signIn(account: accountA, roleId: 2, repo: localRepo)
        let sessionGenA = api.sessionGeneration

        let pet1 = UUID()
        let pet2 = UUID()
        let emptyCareJSON = """
        {
          "data": [],
          "upcomingReminders": [],
          "summary": { "total": 0, "overdueCount": 0, "dueSoonCount": 0 },
          "nextCursor": null,
          "hasMore": false
        }
        """
        PetCareStubURLProtocol.setHandler { request in
            let url = request.url ?? URL(string: "https://example.test/api/v1/pets/\(pet1.uuidString.lowercased())/care-records")!
            let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, Data(emptyCareJSON.utf8))
        }

        // 1. Valid account & session dispatches exactly 1 HTTP request
        let fetched = try await remoteRepo.fetchPetCareRecords(
            petId: pet1,
            expectedAccountId: accountAId,
            expectedSessionGen: sessionGenA
        )
        XCTAssertTrue(fetched.data.isEmpty)
        XCTAssertEqual(PetCareStubURLProtocol.requestCount, 1)

        // 2. Switch to Account B -> stale Account A fetch & create must throw CancellationError with ZERO new requests
        api.updateTokens(token: "token-b", refreshToken: "refresh-b")
        session.signIn(account: accountB, roleId: 2, repo: localRepo)

        do {
            _ = try await remoteRepo.fetchPetCareRecords(
                petId: pet1,
                expectedAccountId: accountAId,
                expectedSessionGen: sessionGenA
            )
            XCTFail("Expected CancellationError when account/session changed before fetchPetCareRecords")
        } catch is CancellationError {
            XCTAssertEqual(PetCareStubURLProtocol.requestCount, 1)
        }

        let createReq = CreatePetCareRecordRequestDto(
            category: .vaccine,
            title: "猫三联",
            performedAt: baseTime
        )
        do {
            _ = try await remoteRepo.createPetCareRecord(
                petId: pet1,
                request: createReq,
                expectedAccountId: accountAId,
                expectedSessionGen: sessionGenA
            )
            XCTFail("Expected CancellationError when account/session changed before createPetCareRecord")
        } catch is CancellationError {
            XCTAssertEqual(PetCareStubURLProtocol.requestCount, 1)
        }

        // 3. Same account B, but liveScopeBox switched from pet1 -> pet2 -> ZERO requests dispatched for pet1
        let sessionGenB = api.sessionGeneration
        let liveScopeBox = PetCareLiveScopeBox(accountId: accountBId, petId: pet2)
        do {
            _ = try await remoteRepo.createPetCareRecord(
                petId: pet1,
                request: createReq,
                expectedAccountId: accountBId,
                expectedSessionGen: sessionGenB,
                liveScopeBox: liveScopeBox
            )
            XCTFail("Expected CancellationError when liveScopeBox switched away from pet1")
        } catch is CancellationError {
            XCTAssertEqual(PetCareStubURLProtocol.requestCount, 1)
        }
    }

    // MARK: - 17. Regression (P1-03): Page Exit Invalidate & List 404 Purge Block Late Writes

    @MainActor
    func testPageExitInvalidateAndList404PurgeRejectLateWriteResponses() throws {
        let account = UUID()
        let pet = UUID()
        let petStr = pet.uuidString.lowercased()

        // 1. Page exit (`liveScopeBox.invalidate()`) invalidates captured mutation scope even after re-entering same pet
        let scopeBox = PetCareLiveScopeBox()
        XCTAssertFalse(scopeBox.isActive)
        XCTAssertNil(scopeBox.makeMutationScope(sessionGeneration: 10))

        scopeBox.update(accountId: account, petId: pet)
        XCTAssertTrue(scopeBox.isActive)
        let revBeforeExit = scopeBox.scopeRevision
        let beforeExitScope = try XCTUnwrap(scopeBox.makeMutationScope(sessionGeneration: 10))
        XCTAssertEqual(beforeExitScope.scopeRevision, revBeforeExit)
        XCTAssertTrue(scopeBox.matches(beforeExitScope, currentSessionGeneration: 10))

        // Simulate `.onDisappear`
        scopeBox.invalidate()
        XCTAssertFalse(scopeBox.isActive)
        XCTAssertGreaterThan(scopeBox.scopeRevision, revBeforeExit)
        XCTAssertFalse(scopeBox.matches(beforeExitScope, currentSessionGeneration: 10))
        XCTAssertNil(scopeBox.makeMutationScope(sessionGeneration: 10))

        // Re-enter same `(account, pet)` with same `sessionGeneration` -> reactivates with a NEW scopeRevision,
        // so the stale pre-exit write scope MUST remain rejected.
        let revWhileInactive = scopeBox.scopeRevision
        scopeBox.update(accountId: account, petId: pet)
        XCTAssertTrue(scopeBox.isActive)
        XCTAssertGreaterThan(scopeBox.scopeRevision, revWhileInactive)
        XCTAssertFalse(scopeBox.matches(beforeExitScope, currentSessionGeneration: 10))

        let freshScope = try XCTUnwrap(scopeBox.makeMutationScope(sessionGeneration: 10))
        XCTAssertTrue(scopeBox.matches(freshScope, currentSessionGeneration: 10))

        // 2. List 404 purge sets `accessDenied = true` and blocks late same-session write responses from repopulating data
        var state = PetCareLogState(accountId: account, petId: pet)
        let careToken = try XCTUnwrap(state.beginLoadingCare(isAppending: false, sessionGeneration: 10))
        let existingCare = makeCareRecord(id: "30000000-0000-0000-0000-000000000001", petId: petStr, dueStatus: .dueSoon)
        XCTAssertTrue(
            state.applyCareRecordsResponse(
                PetCareRecordsResponseDto(
                    data: [existingCare],
                    upcomingReminders: [existingCare],
                    summary: PetCareSummaryDto(total: 1, overdueCount: 0, dueSoonCount: 1)
                ),
                isAppending: false,
                token: careToken,
                currentSessionGeneration: 10
            )
        )

        let lateWriteScope = state.makeMutationScope(sessionGeneration: 10)
        XCTAssertTrue(state.handleResourceUnavailableOrUnauthorized(for: careToken, errorMessage: "宠物不存在或已删除"))
        XCTAssertTrue(state.accessDenied)
        XCTAssertTrue(state.careRecords.isEmpty)
        XCTAssertTrue(state.upcomingReminders.isEmpty)
        XCTAssertTrue(state.weightRecords.isEmpty)

        let lateCare = makeCareRecord(id: "30000000-0000-0000-0000-000000000002", petId: petStr, title: "迟到写入护理", dueStatus: .overdue)
        let lateWeight = makeWeightRecord(id: "30000000-0000-0000-0000-000000000003", petId: petStr, weightKg: 4.88)

        XCTAssertFalse(state.applyCreatedCareRecord(lateCare, scope: lateWriteScope, currentSessionGeneration: 10))
        XCTAssertFalse(state.applyUpdatedCareRecord(lateCare, scope: lateWriteScope, currentSessionGeneration: 10))
        XCTAssertFalse(state.applyDeletedCareRecord(id: existingCare.id, scope: lateWriteScope, currentSessionGeneration: 10))
        XCTAssertFalse(state.applyCreatedWeightRecord(lateWeight, scope: lateWriteScope, currentSessionGeneration: 10))
        XCTAssertFalse(state.applyDeletedWeightRecord(id: lateWeight.id, scope: lateWriteScope, currentSessionGeneration: 10))
        XCTAssertTrue(state.careRecords.isEmpty)
        XCTAssertTrue(state.upcomingReminders.isEmpty)
        XCTAssertTrue(state.weightRecords.isEmpty)
        XCTAssertNil(state.latestWeightKg)
    }

    // MARK: - 18. Regression (P1-04): Category Switch Resets hasLoadedCare & In-Flight Create Triggers Refresh

    func testCategorySwitchResetsHasLoadedCareAndInFlightCreateFlagsAuthoritativeRefresh() throws {
        let account = UUID()
        let pet = UUID()
        let petStr = pet.uuidString.lowercased()

        var state = PetCareLogState(accountId: account, petId: pet)
        let allToken = try XCTUnwrap(state.beginLoadingCare(isAppending: false, sessionGeneration: 1))
        let existing = makeCareRecord(id: "40000000-0000-0000-0000-000000000001", petId: petStr, category: .deworming, title: "驱虫")
        XCTAssertTrue(
            state.applyCareRecordsResponse(
                PetCareRecordsResponseDto(
                    data: [existing],
                    upcomingReminders: [],
                    summary: PetCareSummaryDto(total: 1, overdueCount: 0, dueSoonCount: 0),
                    nextCursor: nil,
                    hasMore: false
                ),
                isAppending: false,
                token: allToken,
                currentSessionGeneration: 1
            )
        )
        XCTAssertTrue(state.hasLoadedCare)
        XCTAssertFalse(state.pendingAuthoritativeCareRefresh)
        XCTAssertFalse(state.needsCareRefreshAfterMutation)

        // Switch to `.vaccine` -> immediately resets `hasLoadedCare = false` and clears cursor/rows
        XCTAssertTrue(state.selectCategory(.vaccine))
        XCTAssertFalse(state.hasLoadedCare)
        XCTAssertNil(state.careNextCursor)
        XCTAssertFalse(state.careHasMore)
        XCTAssertTrue(state.careRecords.isEmpty)

        // New `.vaccine` GET is in flight
        let inFlightVaccineToken = try XCTUnwrap(state.beginLoadingCare(isAppending: false, sessionGeneration: 1))
        XCTAssertTrue(state.isLoadingCare)

        // Create a vaccine record before the `.vaccine` GET returns
        let scope = state.makeMutationScope(sessionGeneration: 1)
        let newVaccine = makeCareRecord(id: "40000000-0000-0000-0000-000000000002", petId: petStr, category: .vaccine, title: "狂犬疫苗")
        XCTAssertTrue(state.applyCreatedCareRecord(newVaccine, scope: scope, currentSessionGeneration: 1))
        XCTAssertFalse(state.hasLoadedCare)
        XCTAssertTrue(state.pendingAuthoritativeCareRefresh)
        XCTAssertTrue(state.needsCareRefreshAfterMutation)

        // Earlier in-flight `.vaccine` GET is rejected by bumped `careGeneration`, flag stays true
        XCTAssertFalse(
            state.applyCareRecordsResponse(
                PetCareRecordsResponseDto(data: [], upcomingReminders: [], summary: .zero),
                isAppending: false,
                token: inFlightVaccineToken,
                currentSessionGeneration: 1
            )
        )
        XCTAssertTrue(state.pendingAuthoritativeCareRefresh)
        XCTAssertTrue(state.needsCareRefreshAfterMutation)

        // Authoritative first-page refresh clears `pendingAuthoritativeCareRefresh`
        let refreshToken = try XCTUnwrap(state.beginLoadingCare(isAppending: false, sessionGeneration: 1))
        XCTAssertTrue(
            state.applyCareRecordsResponse(
                PetCareRecordsResponseDto(
                    data: [newVaccine],
                    upcomingReminders: [],
                    summary: PetCareSummaryDto(total: 2, overdueCount: 0, dueSoonCount: 0),
                    nextCursor: nil,
                    hasMore: false
                ),
                isAppending: false,
                token: refreshToken,
                currentSessionGeneration: 1
            )
        )
        XCTAssertTrue(state.hasLoadedCare)
        XCTAssertFalse(state.pendingAuthoritativeCareRefresh)
        XCTAssertFalse(state.needsCareRefreshAfterMutation)
    }

    // MARK: - 19. Regression (P1-05): Persistent Pending Weight Refresh Survives Subsequent Create

    func testWeightDeleteExtremePendingRefreshSurvivesSubsequentCreateUntilAuthoritativeFirstPage() throws {
        let account = UUID()
        let pet = UUID()
        let petStr = pet.uuidString.lowercased()

        // 31 total weight records -> page 1 holds 30 records with max 6.80 and weightHasMore == true
        var page1Records: [PetWeightRecordDto] = []
        for idx in 0..<30 {
            let weight: Double
            switch idx {
            case 0: weight = 5.20
            case 5: weight = 6.80 // global max to delete
            case 15: weight = 3.10 // global min
            default: weight = 4.50
            }
            page1Records.append(
                makeWeightRecord(
                    id: String(format: "50000000-0000-0000-0000-%012d", idx + 1),
                    petId: petStr,
                    weightKg: weight,
                    recordedAt: baseTime.addingTimeInterval(TimeInterval(-idx * 86_400))
                )
            )
        }

        var state = PetCareLogState(accountId: account, petId: pet)
        let initToken = try XCTUnwrap(state.beginLoadingWeights(isAppending: false, sessionGeneration: 1))
        XCTAssertTrue(
            state.applyWeightRecordsResponse(
                PetWeightRecordsResponseDto(
                    data: page1Records,
                    latestWeightKg: 5.20,
                    previousWeightKg: 4.50,
                    deltaKg: 0.70,
                    minWeightKg: 3.10,
                    maxWeightKg: 6.80,
                    totalCount: 31,
                    nextCursor: "weight-cursor-2",
                    hasMore: true
                ),
                isAppending: false,
                token: initToken,
                currentSessionGeneration: 1
            )
        )
        XCTAssertFalse(state.pendingAuthoritativeWeightRefresh)

        let scope = state.makeMutationScope(sessionGeneration: 1)
        let maxRecord = page1Records[5]

        // 1. Delete max (6.80) -> sets persistent `pendingAuthoritativeWeightRefresh = true`
        XCTAssertTrue(state.applyDeletedWeightRecord(id: maxRecord.id, scope: scope, currentSessionGeneration: 1))
        XCTAssertTrue(state.pendingAuthoritativeWeightRefresh)
        XCTAssertTrue(state.needsWeightRefreshAfterDeletion(deletedRecord: maxRecord))

        // Start refresh GET #1, still in flight
        let refreshToken1 = try XCTUnwrap(state.beginLoadingWeights(isAppending: false, sessionGeneration: 1))

        // 2. Before refresh GET #1 returns, user creates a new weight (4.00) -> POST succeeds first!
        //    `pendingAuthoritativeWeightRefresh` MUST remain `true` so `needsWeightRefreshAfterCreation`
        //    forces a fresh authoritative page-1 refresh instead of forgetting the extreme deletion.
        let createdMidWeight = makeWeightRecord(
            id: "50000000-0000-0000-0000-999999999999",
            petId: petStr,
            weightKg: 4.00,
            recordedAt: baseTime.addingTimeInterval(3600)
        )
        XCTAssertTrue(state.applyCreatedWeightRecord(createdMidWeight, scope: scope, currentSessionGeneration: 1))
        XCTAssertTrue(state.pendingAuthoritativeWeightRefresh)
        XCTAssertTrue(state.needsWeightRefreshAfterCreation)

        // Late refresh GET #1 is rejected by bumped `weightGeneration`; pending flag remains true
        XCTAssertFalse(
            state.applyWeightRecordsResponse(
                PetWeightRecordsResponseDto(data: [], totalCount: 0),
                isAppending: false,
                token: refreshToken1,
                currentSessionGeneration: 1
            )
        )
        XCTAssertTrue(state.pendingAuthoritativeWeightRefresh)

        // Appending page 2 does NOT clear `pendingAuthoritativeWeightRefresh`
        let appendToken = try XCTUnwrap(state.beginLoadingWeights(isAppending: true, sessionGeneration: 1))
        let offPageRecord = makeWeightRecord(
            id: "50000000-0000-0000-0000-000000000031",
            petId: petStr,
            weightKg: 6.40,
            recordedAt: baseTime.addingTimeInterval(-31 * 86_400)
        )
        XCTAssertTrue(
            state.applyWeightRecordsResponse(
                PetWeightRecordsResponseDto(
                    data: [offPageRecord],
                    latestWeightKg: 4.00,
                    previousWeightKg: 5.20,
                    deltaKg: -1.20,
                    minWeightKg: 3.10,
                    maxWeightKg: 6.40,
                    totalCount: 31,
                    nextCursor: nil,
                    hasMore: false
                ),
                isAppending: true,
                token: appendToken,
                currentSessionGeneration: 1
            )
        )
        XCTAssertTrue(state.pendingAuthoritativeWeightRefresh)
        XCTAssertTrue(state.needsWeightRefreshAfterCreation)

        // 3. Authoritative page-1 GET #2 succeeds -> clears `pendingAuthoritativeWeightRefresh`
        let refreshToken2 = try XCTUnwrap(state.beginLoadingWeights(isAppending: false, sessionGeneration: 1))
        XCTAssertTrue(
            state.applyWeightRecordsResponse(
                PetWeightRecordsResponseDto(
                    data: [createdMidWeight, offPageRecord],
                    latestWeightKg: 4.00,
                    previousWeightKg: 6.40,
                    deltaKg: -2.40,
                    minWeightKg: 4.00,
                    maxWeightKg: 6.40,
                    totalCount: 2,
                    nextCursor: nil,
                    hasMore: false
                ),
                isAppending: false,
                token: refreshToken2,
                currentSessionGeneration: 1
            )
        )
        XCTAssertFalse(state.pendingAuthoritativeWeightRefresh)
        XCTAssertFalse(state.needsWeightRefreshAfterCreation)
    }

    // MARK: - 20. Regression (P1-04): Deleting 1 of 10 Urgent Reminders Still Triggers Backfill Refresh

    func testTenUrgentRemindersDeleteAndEditFlagAuthoritativeCareRefreshForEleventh() throws {
        let account = UUID()
        let pet = UUID()
        let petStr = pet.uuidString.lowercased()

        let tenReminders: [PetCareRecordDto] = (0..<10).map { idx -> PetCareRecordDto in
            let idStr = String(format: "60000000-0000-0000-0000-%012d", idx + 1)
            let title = "紧急提醒 \(idx + 1)"
            let performed = baseTime.addingTimeInterval(Double(-idx) * 3600.0)
            let nextDue = baseTime.addingTimeInterval(Double(idx + 1) * 3600.0)
            return makeCareRecord(
                id: idStr,
                petId: petStr,
                title: title,
                performedAt: performed,
                nextDueAt: nextDue,
                dueStatus: .dueSoon
            )
        }
        let eleventhReminder = makeCareRecord(
            id: "60000000-0000-0000-0000-000000000011",
            petId: petStr,
            title: "第 11 条提醒",
            performedAt: baseTime.addingTimeInterval(-11 * 3600),
            nextDueAt: baseTime.addingTimeInterval(11 * 3600),
            dueStatus: .dueSoon
        )

        var state = PetCareLogState(accountId: account, petId: pet)
        let initToken = try XCTUnwrap(state.beginLoadingCare(isAppending: false, sessionGeneration: 1))
        XCTAssertTrue(
            state.applyCareRecordsResponse(
                PetCareRecordsResponseDto(
                    data: tenReminders,
                    upcomingReminders: tenReminders,
                    summary: PetCareSummaryDto(total: 11, overdueCount: 0, dueSoonCount: 11),
                    nextCursor: nil,
                    hasMore: false
                ),
                isAppending: false,
                token: initToken,
                currentSessionGeneration: 1
            )
        )
        XCTAssertEqual(state.upcomingReminders.count, 10)
        XCTAssertFalse(state.pendingAuthoritativeCareRefresh)

        // Delete 1 of the 10 capped reminders -> only 9 left locally, but pre-mutation count was 10,
        // so `pendingAuthoritativeCareRefresh` MUST become true to backfill the 11th reminder.
        let scope = state.makeMutationScope(sessionGeneration: 1)
        XCTAssertTrue(state.applyDeletedCareRecord(id: tenReminders[0].id, scope: scope, currentSessionGeneration: 1))
        XCTAssertEqual(state.upcomingReminders.count, 9)
        XCTAssertTrue(state.pendingAuthoritativeCareRefresh)
        XCTAssertTrue(state.needsCareRefreshAfterMutation)

        // Authoritative page-1 backfill brings in the 11th reminder and clears the pending flag
        let backfillToken = try XCTUnwrap(state.beginLoadingCare(isAppending: false, sessionGeneration: 1))
        let backfilledReminders = Array(tenReminders.dropFirst()) + [eleventhReminder]
        XCTAssertTrue(
            state.applyCareRecordsResponse(
                PetCareRecordsResponseDto(
                    data: backfilledReminders,
                    upcomingReminders: backfilledReminders,
                    summary: PetCareSummaryDto(total: 10, overdueCount: 0, dueSoonCount: 10),
                    nextCursor: nil,
                    hasMore: false
                ),
                isAppending: false,
                token: backfillToken,
                currentSessionGeneration: 1
            )
        )
        XCTAssertFalse(state.pendingAuthoritativeCareRefresh)
        XCTAssertEqual(state.upcomingReminders.count, 10)
        XCTAssertTrue(state.upcomingReminders.contains { $0.id == eleventhReminder.id })

        // Editing one of the 10 capped reminders to clear its due date (10 -> 9) also flags refresh
        let clearedReminder = makeCareRecord(
            id: backfilledReminders[0].id,
            petId: petStr,
            title: backfilledReminders[0].title,
            performedAt: backfilledReminders[0].performedAt,
            nextDueAt: nil,
            dueStatus: PetCareDueStatus.none
        )
        XCTAssertTrue(state.applyUpdatedCareRecord(clearedReminder, scope: scope, currentSessionGeneration: 1))
        XCTAssertEqual(state.upcomingReminders.count, 9)
        XCTAssertTrue(state.pendingAuthoritativeCareRefresh)
        XCTAssertTrue(state.needsCareRefreshAfterMutation)
    }

    // MARK: - 21. Regression: Real Pagination Append Dedup, Empty Page With Cursor & 0.01-0.04 Chart Filter

    func testPaginationAppendingDeduplicationEmptyPageWithCursorAndSubMinWeightChartFiltering() throws {
        let account = UUID()
        let pet = UUID()
        let petStr = pet.uuidString.lowercased()

        var state = PetCareLogState(accountId: account, petId: pet)

        // 1. Care pagination: page 1 -> empty page with cursor -> page 3 with duplicate + new record
        let c1 = makeCareRecord(id: "70000000-0000-0000-0000-000000000001", petId: petStr, title: "护理1", performedAt: baseTime)
        let c2 = makeCareRecord(id: "70000000-0000-0000-0000-000000000002", petId: petStr, title: "护理2", performedAt: baseTime.addingTimeInterval(-86_400))

        let careP1Token = try XCTUnwrap(state.beginLoadingCare(isAppending: false, sessionGeneration: 1))
        XCTAssertTrue(
            state.applyCareRecordsResponse(
                PetCareRecordsResponseDto(
                    data: [c1],
                    upcomingReminders: [],
                    summary: PetCareSummaryDto(total: 2, overdueCount: 0, dueSoonCount: 0),
                    nextCursor: "care-cursor-empty",
                    hasMore: true
                ),
                isAppending: false,
                token: careP1Token,
                currentSessionGeneration: 1
            )
        )
        XCTAssertTrue(state.canLoadMoreCare)

        // Empty page that still returns `hasMore: true` + `nextCursor` must allow continuing pagination
        let careEmptyToken = try XCTUnwrap(state.beginLoadingCare(isAppending: true, sessionGeneration: 1))
        XCTAssertTrue(
            state.applyCareRecordsResponse(
                PetCareRecordsResponseDto(
                    data: [],
                    upcomingReminders: [],
                    summary: PetCareSummaryDto(total: 2, overdueCount: 0, dueSoonCount: 0),
                    nextCursor: "care-cursor-page3",
                    hasMore: true
                ),
                isAppending: true,
                token: careEmptyToken,
                currentSessionGeneration: 1
            )
        )
        XCTAssertEqual(state.careRecords.map(\.id), [c1.id])
        XCTAssertTrue(state.careHasMore)
        XCTAssertEqual(state.careNextCursor, "care-cursor-page3")
        XCTAssertTrue(state.canLoadMoreCare)

        // Appending page containing uppercase duplicate of c1 + new c2 deduplicates cleanly
        let c1DuplicateUpper = makeCareRecord(id: c1.id.uppercased(), petId: petStr, title: "护理1重复", performedAt: baseTime)
        let careP3Token = try XCTUnwrap(state.beginLoadingCare(isAppending: true, sessionGeneration: 1))
        XCTAssertTrue(
            state.applyCareRecordsResponse(
                PetCareRecordsResponseDto(
                    data: [c1DuplicateUpper, c2],
                    upcomingReminders: [],
                    summary: PetCareSummaryDto(total: 2, overdueCount: 0, dueSoonCount: 0),
                    nextCursor: nil,
                    hasMore: false
                ),
                isAppending: true,
                token: careP3Token,
                currentSessionGeneration: 1
            )
        )
        XCTAssertEqual(state.careRecords.map(\.id), [c1.id, c2.id])
        XCTAssertFalse(state.careHasMore)
        XCTAssertFalse(state.canLoadMoreCare)

        // 2. Weight pagination: page 1 -> empty page with cursor -> page 3 append dedup + sub-0.05 chart filtering
        let wValidHigh = makeWeightRecord(id: "80000000-0000-0000-0000-000000000001", petId: petStr, weightKg: 150.00, recordedAt: baseTime)
        let wSubMin01 = makeWeightRecord(id: "80000000-0000-0000-0000-000000000002", petId: petStr, weightKg: 0.01, recordedAt: baseTime.addingTimeInterval(-1000))
        let wSubMin02 = makeWeightRecord(id: "80000000-0000-0000-0000-000000000003", petId: petStr, weightKg: 0.02, recordedAt: baseTime.addingTimeInterval(-2000))
        let wSubMin04 = makeWeightRecord(id: "80000000-0000-0000-0000-000000000004", petId: petStr, weightKg: 0.04, recordedAt: baseTime.addingTimeInterval(-3000))
        let wSubMin049 = makeWeightRecord(id: "80000000-0000-0000-0000-000000000005", petId: petStr, weightKg: 0.049, recordedAt: baseTime.addingTimeInterval(-4000))
        let wValidMin = makeWeightRecord(id: "80000000-0000-0000-0000-000000000006", petId: petStr, weightKg: 0.05, recordedAt: baseTime.addingTimeInterval(-5000))

        let wP1Token = try XCTUnwrap(state.beginLoadingWeights(isAppending: false, sessionGeneration: 1))
        XCTAssertTrue(
            state.applyWeightRecordsResponse(
                PetWeightRecordsResponseDto(
                    data: [wValidHigh, wSubMin01, wSubMin02],
                    latestWeightKg: 150.00,
                    minWeightKg: 0.01,
                    maxWeightKg: 150.00,
                    totalCount: 6,
                    nextCursor: "weight-cursor-empty",
                    hasMore: true
                ),
                isAppending: false,
                token: wP1Token,
                currentSessionGeneration: 1
            )
        )
        XCTAssertTrue(state.canLoadMoreWeights)

        let wEmptyToken = try XCTUnwrap(state.beginLoadingWeights(isAppending: true, sessionGeneration: 1))
        XCTAssertTrue(
            state.applyWeightRecordsResponse(
                PetWeightRecordsResponseDto(
                    data: [],
                    latestWeightKg: 150.00,
                    minWeightKg: 0.01,
                    maxWeightKg: 150.00,
                    totalCount: 6,
                    nextCursor: "weight-cursor-page3",
                    hasMore: true
                ),
                isAppending: true,
                token: wEmptyToken,
                currentSessionGeneration: 1
            )
        )
        XCTAssertTrue(state.weightHasMore)
        XCTAssertTrue(state.canLoadMoreWeights)

        let wValidHighDupUpper = makeWeightRecord(id: wValidHigh.id.uppercased(), petId: petStr, weightKg: 150.00, recordedAt: baseTime)
        let wP3Token = try XCTUnwrap(state.beginLoadingWeights(isAppending: true, sessionGeneration: 1))
        XCTAssertTrue(
            state.applyWeightRecordsResponse(
                PetWeightRecordsResponseDto(
                    data: [wValidHighDupUpper, wSubMin04, wSubMin049, wValidMin],
                    latestWeightKg: 150.00,
                    minWeightKg: 0.01,
                    maxWeightKg: 150.00,
                    totalCount: 6,
                    nextCursor: nil,
                    hasMore: false
                ),
                isAppending: true,
                token: wP3Token,
                currentSessionGeneration: 1
            )
        )
        XCTAssertEqual(state.weightRecords.count, 6)
        XCTAssertFalse(state.weightHasMore)
        XCTAssertFalse(state.canLoadMoreWeights)

        // Chart projection strictly filters out 0.01, 0.02, 0.04, 0.049 while preserving contract bounds [0.05, 150.00]
        let chartPoints = state.weightChartPoints(limit: 12)
        XCTAssertEqual(chartPoints.map(\.id), [wValidMin.id, wValidHigh.id])
        XCTAssertEqual(chartPoints[0].normalizedY, 0.0, accuracy: 0.0001)
        XCTAssertEqual(chartPoints[1].normalizedY, 1.0, accuracy: 0.0001)
    }
}

// MARK: - Isolated URLProtocol Stub

private final class PetCareStubURLProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
    private static var _requestCount: Int = 0

    static var requestCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return _requestCount
    }

    static func setHandler(_ block: @escaping (URLRequest) throws -> (HTTPURLResponse, Data)) {
        lock.lock()
        handler = block
        lock.unlock()
    }

    static func reset() {
        lock.lock()
        handler = nil
        _requestCount = 0
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        Self.lock.lock()
        Self._requestCount += 1
        let currentHandler = Self.handler
        Self.lock.unlock()

        guard let currentHandler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        do {
            let (response, data) = try currentHandler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
