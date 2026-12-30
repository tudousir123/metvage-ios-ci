import Foundation
import XCTest
@testable import Mettage

final class ActivityNotificationTests: XCTestCase {
    private func makeItem(
        id: String = UUID().uuidString.lowercased(),
        type: ActivityNotificationType = .postLike,
        category: ActivityNotificationCategory? = nil,
        actorUserId: Int? = 12,
        actorDisplayName: String = "小橘妈妈",
        actorHandle: String? = "@mikan",
        postId: String? = UUID().uuidString.lowercased(),
        petId: String? = UUID().uuidString.lowercased(),
        petNickname: String? = "糯米",
        entityId: String? = nil,
        title: String = "小橘妈妈 赞了你的动态",
        previewText: String? = "今天在东钱湖草坪玩疯了",
        isRead: Bool = false,
        readAt: Date? = nil,
        createdAt: Date = Date(timeIntervalSince1970: 1_767_082_500)
    ) -> ActivityNotificationItemDto {
        ActivityNotificationItemDto(
            id: id,
            type: type,
            category: category,
            actorUserId: actorUserId,
            actorDisplayName: actorDisplayName,
            actorHandle: actorHandle,
            postId: postId,
            petId: petId,
            petNickname: petNickname,
            entityId: entityId,
            title: title,
            previewText: previewText,
            isRead: isRead,
            readAt: readAt,
            createdAt: createdAt
        )
    }

    // MARK: - 1. camelCase & snake_case Dual-Format Decoding

    func testDecodeCamelCaseAndSnakeCaseResponsesWithBothDecoders() throws {
        let camelJSON = """
        {
          "data": [
            {
              "id": "11111111-1111-1111-1111-111111111111",
              "type": "post_like",
              "category": "like",
              "actorUserId": 12,
              "actorDisplayName": "小橘妈妈",
              "actorHandle": "@mikan",
              "postId": "22222222-2222-2222-2222-222222222222",
              "petId": "33333333-3333-3333-3333-333333333333",
              "petNickname": "糯米",
              "entityId": "44444444-4444-4444-4444-444444444444",
              "title": "小橘妈妈 赞了你的动态",
              "previewText": "今天在东钱湖草坪玩疯了",
              "isRead": false,
              "readAt": null,
              "createdAt": "2026-12-30T08:15:00.000Z"
            }
          ],
          "unreadCount": 3,
          "countsByCategory": {
            "comment": 1,
            "like": 1,
            "follow": 0,
            "family": 1
          },
          "nextCursor": "cursor-camel-1",
          "hasMore": true
        }
        """.data(using: .utf8)!

        let snakeJSON = """
        {
          "data": [
            {
              "id": "55555555-5555-5555-5555-555555555555",
              "type": "family_joined",
              "category": "family",
              "actor_user_id": 25,
              "actor_display_name": "爸爸",
              "actor_handle": "@papa",
              "post_id": null,
              "pet_id": "66666666-6666-6666-6666-666666666666",
              "pet_nickname": "豆包",
              "entity_id": "77777777-7777-7777-7777-777777777777",
              "title": "爸爸 加入了豆包的家庭共编相册",
              "preview_text": "已接受家庭相册邀请",
              "is_read": true,
              "read_at": "2026-12-30T08:20:00Z",
              "created_at": "2026-12-30T08:10:00Z"
            }
          ],
          "unread_count": 2,
          "counts_by_category": {
            "comment": 0,
            "like": 1,
            "follow": 1,
            "family": 0
          },
          "next_cursor": "cursor-snake-2",
          "has_more": false
        }
        """.data(using: .utf8)!

        for decoder in [MettageJSON.makeDecoder(), JSONDecoder()] {
            let camelRes = try decoder.decode(ActivityNotificationsResponseDto.self, from: camelJSON)
            XCTAssertEqual(camelRes.unreadCount, 3)
            XCTAssertEqual(camelRes.countsByCategory, ActivityNotificationCountsDto(comment: 1, like: 1, follow: 0, family: 1))
            XCTAssertEqual(camelRes.nextCursor, "cursor-camel-1")
            XCTAssertTrue(camelRes.hasMore)
            XCTAssertEqual(camelRes.data.count, 1)

            let first = camelRes.data[0]
            XCTAssertEqual(first.type, .postLike)
            XCTAssertEqual(first.category, .like)
            XCTAssertEqual(first.actorUserId, 12)
            XCTAssertEqual(first.actorDisplayName, "小橘妈妈")
            XCTAssertEqual(first.actorHandle, "@mikan")
            XCTAssertEqual(first.petNickname, "糯米")
            XCTAssertFalse(first.isRead)
            XCTAssertNil(first.readAt)
            XCTAssertEqual(first.createdAt, ISO8601DateFormatter.parseFlexible("2026-12-30T08:15:00.000Z"))

            let snakeRes = try decoder.decode(ActivityNotificationsResponseDto.self, from: snakeJSON)
            XCTAssertEqual(snakeRes.unreadCount, 2)
            XCTAssertEqual(snakeRes.countsByCategory, ActivityNotificationCountsDto(comment: 0, like: 1, follow: 1, family: 0))
            XCTAssertEqual(snakeRes.nextCursor, "cursor-snake-2")
            XCTAssertFalse(snakeRes.hasMore)

            let snakeItem = snakeRes.data[0]
            XCTAssertEqual(snakeItem.type, .familyJoined)
            XCTAssertEqual(snakeItem.category, .family)
            XCTAssertEqual(snakeItem.actorUserId, 25)
            XCTAssertEqual(snakeItem.actorDisplayName, "爸爸")
            XCTAssertEqual(snakeItem.actorHandle, "@papa")
            XCTAssertNil(snakeItem.postId)
            XCTAssertEqual(snakeItem.petId, "66666666-6666-6666-6666-666666666666")
            XCTAssertEqual(snakeItem.petNickname, "豆包")
            XCTAssertEqual(snakeItem.previewText, "已接受家庭相册邀请")
            XCTAssertTrue(snakeItem.isRead)
            XCTAssertEqual(snakeItem.readAt, ISO8601DateFormatter.parseFlexible("2026-12-30T08:20:00Z"))
            XCTAssertEqual(snakeItem.createdAt, ISO8601DateFormatter.parseFlexible("2026-12-30T08:10:00Z"))
        }

        // Verify camelCase takes precedence when both camelCase and snake_case keys coexist
        let mixedJSON = """
        {
          "id": "88888888-8888-8888-8888-888888888888",
          "type": "pet_follow",
          "actorDisplayName": "驼峰优先",
          "actor_display_name": "下划线兜底",
          "isRead": true,
          "is_read": false,
          "createdAt": "2026-12-30T08:30:00.000Z"
        }
        """.data(using: .utf8)!
        let mixed = try MettageJSON.makeDecoder().decode(ActivityNotificationItemDto.self, from: mixedJSON)
        XCTAssertEqual(mixed.type, .petFollow)
        XCTAssertEqual(mixed.category, .follow)
        XCTAssertEqual(mixed.actorDisplayName, "驼峰优先")
        XCTAssertTrue(mixed.isRead)
    }

    func testDecodeUnreadSummaryAndMarkReadResponseInSnakeCase() throws {
        let summaryJSON = """
        {
          "unread_count": 4,
          "counts_by_category": { "comment": 1, "like": 2, "follow": 1, "family": 0 }
        }
        """.data(using: .utf8)!
        let summary = try MettageJSON.makeDecoder().decode(ActivityUnreadSummaryDto.self, from: summaryJSON)
        XCTAssertEqual(summary.unreadCount, 4)
        XCTAssertEqual(summary.countsByCategory.likesAndFollows, 3)

        let markReadJSON = """
        {
          "updated_count": 2,
          "unread_count": 1,
          "counts_by_category": { "comment": 0, "like": 1, "follow": 0, "family": 0 }
        }
        """.data(using: .utf8)!
        let markRead = try MettageJSON.makeDecoder().decode(MarkNotificationsReadResponseDto.self, from: markReadJSON)
        XCTAssertEqual(markRead.updatedCount, 2)
        XCTAssertEqual(markRead.unreadCount, 1)
        XCTAssertEqual(markRead.countsByCategory.like, 1)
    }

    // MARK: - 2. Unknown Type Graceful Degradation

    func testUnknownNotificationTypeDegradesSafelyWithoutThrowing() throws {
        let json = """
        {
          "id": "99999999-9999-9999-9999-999999999999",
          "type": "future_badge_awarded",
          "category": "unrecognized_bucket",
          "actorDisplayName": "Mettage",
          "title": "你获得了新徽章",
          "isRead": false,
          "createdAt": "2026-12-30T08:40:00Z"
        }
        """.data(using: .utf8)!

        let item = try MettageJSON.makeDecoder().decode(ActivityNotificationItemDto.self, from: json)
        XCTAssertEqual(item.type, .unknown("future_badge_awarded"))
        XCTAssertEqual(item.type.rawValue, "future_badge_awarded")
        XCTAssertEqual(item.category, .all)
        XCTAssertTrue(ActivityNotificationSegment.all.matches(item))
        XCTAssertFalse(ActivityNotificationSegment.comment.matches(item))
    }

    // MARK: - 3. MarkNotificationsReadRequestDto Mutually-Exclusive Factories & Strict UUID Validation

    func testMarkNotificationsReadRequestDtoMutuallyExclusiveFactories() throws {
        let encoder = MettageJSON.makeEncoder()

        // 1. .ids(...) trims, lowercases, deduplicates valid UUIDs, omits category/markAll
        let validUUID1 = "11111111-1111-4111-8111-111111111111"
        let validUUID2 = "22222222-2222-4222-8222-222222222222"
        let idsReq = try XCTUnwrap(
            MarkNotificationsReadRequestDto.ids([
                "  \(validUUID1.uppercased()) ",
                validUUID1,
                validUUID2.uppercased(),
            ])
        )
        XCTAssertTrue(idsReq.isValid)
        let idsData = try encoder.encode(idsReq)
        let idsDict = try XCTUnwrap(JSONSerialization.jsonObject(with: idsData) as? [String: Any])
        XCTAssertEqual(idsDict["notificationIds"] as? [String], [validUUID1, validUUID2])
        XCTAssertNil(idsDict["category"])
        XCTAssertNil(idsDict["markAll"])

        // Rejects empty array, blank entries, malformed UUIDs (e.g. "AAAA-1111"), and mixed valid+invalid arrays
        XCTAssertNil(MarkNotificationsReadRequestDto.ids([]))
        XCTAssertNil(MarkNotificationsReadRequestDto.ids([" ", ""]))
        XCTAssertNil(MarkNotificationsReadRequestDto.ids(["AAAA-1111"]))
        XCTAssertNil(MarkNotificationsReadRequestDto.ids([validUUID1, "AAAA-1111"]))
        XCTAssertNil(MarkNotificationsReadRequestDto.ids([validUUID1, ""]))

        // Exactly 100 unique valid UUIDs (even with duplicate inputs) succeeds
        let exact100Unique = (0..<100).map { _ in UUID().uuidString.uppercased() }
        let withDuplicatesAtLimit = exact100Unique + [exact100Unique[0], exact100Unique[1]]
        let exactReq = try XCTUnwrap(MarkNotificationsReadRequestDto.ids(withDuplicatesAtLimit))
        XCTAssertTrue(exactReq.isValid)
        XCTAssertEqual(exactReq.notificationIds?.count, 100)

        // > 100 unique valid UUIDs is explicitly rejected (never silently truncated)
        let oversized = (0..<101).map { _ in UUID().uuidString }
        XCTAssertNil(MarkNotificationsReadRequestDto.ids(oversized))

        // 2. .category(...) encodes only category
        let catReq = MarkNotificationsReadRequestDto.category(.like)
        XCTAssertTrue(catReq.isValid)
        let catData = try encoder.encode(catReq)
        let catDict = try XCTUnwrap(JSONSerialization.jsonObject(with: catData) as? [String: Any])
        XCTAssertEqual(catDict["category"] as? String, "like")
        XCTAssertNil(catDict["notificationIds"])
        XCTAssertNil(catDict["markAll"])

        // .category(.all) normalizes cleanly to markAll: true (never sends invalid category: "all")
        let catAllReq = MarkNotificationsReadRequestDto.category(.all)
        XCTAssertEqual(catAllReq, .markAll)
        XCTAssertTrue(catAllReq.isValid)
        let catAllData = try encoder.encode(catAllReq)
        let catAllDict = try XCTUnwrap(JSONSerialization.jsonObject(with: catAllData) as? [String: Any])
        XCTAssertEqual(catAllDict["markAll"] as? Bool, true)
        XCTAssertNil(catAllDict["category"])
        XCTAssertNil(catAllDict["notificationIds"])

        // 3. .markAll encodes only markAll: true
        let allReq = MarkNotificationsReadRequestDto.markAll
        XCTAssertTrue(allReq.isValid)
        let allData = try encoder.encode(allReq)
        let allDict = try XCTUnwrap(JSONSerialization.jsonObject(with: allData) as? [String: Any])
        XCTAssertEqual(allDict["markAll"] as? Bool, true)
        XCTAssertNil(allDict["notificationIds"])
        XCTAssertNil(allDict["category"])
    }

    // MARK: - 4. Legacy CommentInbox 404 Fallback Conversion

    func testLegacyCommentInboxConversionProducesValidActivityNotifications() {
        let legacyItem = CommentInboxItemDTO(
            commentId: "c-legacy-1",
            postId: "p-legacy-1",
            postContentPreview: "公园草坪奔跑",
            postThumbnailUrl: nil,
            postAuthorPetId: "pet-author-1",
            postAuthorPetName: "豆包",
            postVisibility: "public",
            commenterPetId: "pet-commenter-1",
            commenterPetName: "年糕",
            commenterPetAvatarUrl: nil,
            commentContent: "好可爱！周末一起遛弯吗？",
            createdAt: Date(timeIntervalSince1970: 1_767_080_000),
            isRead: false
        )
        let legacyResponse = CommentInboxResponseDTO(
            data: [legacyItem],
            unreadCount: 3,
            nextCursor: "legacy-cursor-2",
            hasMore: true
        )

        let converted = ActivityNotificationsResponseDto.fromLegacyCommentInbox(legacyResponse)
        XCTAssertEqual(converted.unreadCount, 3)
        XCTAssertEqual(converted.countsByCategory, ActivityNotificationCountsDto(comment: 3, like: 0, follow: 0, family: 0))
        XCTAssertEqual(converted.nextCursor, "legacy-cursor-2")
        XCTAssertTrue(converted.hasMore)
        XCTAssertEqual(converted.data.count, 1)

        let item = converted.data[0]
        XCTAssertEqual(item.id, "c-legacy-1")
        XCTAssertEqual(item.type, .comment)
        XCTAssertEqual(item.category, .comment)
        XCTAssertEqual(item.postId, "p-legacy-1")
        XCTAssertEqual(item.petId, "pet-commenter-1")
        XCTAssertEqual(item.petNickname, "豆包")
        XCTAssertEqual(item.actorDisplayName, "年糕")
        XCTAssertEqual(item.previewText, "好可爱！周末一起遛弯吗？")
        XCTAssertTrue(item.title.contains("年糕"))
        XCTAssertFalse(item.isRead)

        let summary = ActivityUnreadSummaryDto.fromLegacyCommentInbox(legacyResponse)
        XCTAssertEqual(summary.unreadCount, 3)
        XCTAssertEqual(summary.countsByCategory.comment, 3)

        let markRead = MarkNotificationsReadResponseDto.fromLegacyCommentInboxRead(
            MarkCommentInboxReadResponseDTO(updatedCount: 2, unreadCount: 1)
        )
        XCTAssertEqual(markRead.updatedCount, 2)
        XCTAssertEqual(markRead.unreadCount, 1)
        XCTAssertEqual(markRead.countsByCategory.comment, 1)
    }

    // MARK: - 5. Account Switch & Stale Generation Guard

    func testAccountSwitchAndStaleGenerationResponsesAreRejected() {
        let accountA = UUID()
        let accountB = UUID()
        var state = ActivityNotificationState(accountID: accountA)

        XCTAssertTrue(state.beginLoading(isAppending: false))
        let gen1 = state.requestGeneration

        let itemA = makeItem(id: "a-1", type: .comment, isRead: false)
        XCTAssertTrue(
            state.applyLoadedPage(
                ActivityNotificationsResponseDto(
                    data: [itemA],
                    unreadCount: 2,
                    countsByCategory: ActivityNotificationCountsDto(comment: 2),
                    nextCursor: "cur-a",
                    hasMore: true
                ),
                isAppending: false,
                usedLegacyFallback: true,
                forAccountID: accountA,
                generation: gen1
            )
        )
        XCTAssertEqual(state.items.count, 1)
        XCTAssertEqual(state.unreadCount, 2)
        XCTAssertTrue(state.isUsingLegacyFallback)

        // Switching to Account B wipes items, counts, fallback flag, and increments generation
        state.resetForAccountChange(to: accountB)
        XCTAssertEqual(state.accountID, accountB)
        XCTAssertNotEqual(state.requestGeneration, gen1)
        XCTAssertTrue(state.items.isEmpty)
        XCTAssertEqual(state.unreadCount, 0)
        XCTAssertEqual(state.countsByCategory, .zero)
        XCTAssertNil(state.nextCursor)
        XCTAssertFalse(state.hasMore)
        XCTAssertFalse(state.isUsingLegacyFallback)

        // Delayed response for Account A is rejected
        XCTAssertFalse(
            state.applyLoadedPage(
                ActivityNotificationsResponseDto(data: [itemA], unreadCount: 5),
                isAppending: false,
                forAccountID: accountA,
                generation: gen1
            )
        )
        XCTAssertTrue(state.items.isEmpty)
        XCTAssertEqual(state.unreadCount, 0)

        // Start GET #1 for Account B, then supersede with GET #2
        XCTAssertTrue(state.beginLoading(isAppending: false))
        let staleGenB = state.requestGeneration
        state.invalidateInFlight()
        XCTAssertTrue(state.beginLoading(isAppending: false))
        let freshGenB = state.requestGeneration

        XCTAssertFalse(
            state.applyLoadedPage(
                ActivityNotificationsResponseDto(data: [itemA], unreadCount: 9),
                isAppending: false,
                forAccountID: accountB,
                generation: staleGenB
            )
        )
        XCTAssertFalse(
            state.applyUnreadSummary(
                ActivityUnreadSummaryDto(unreadCount: 9),
                forAccountID: accountB,
                generation: staleGenB
            )
        )
        XCTAssertTrue(
            state.applyLoadedPage(
                ActivityNotificationsResponseDto(data: [], unreadCount: 0),
                isAppending: false,
                forAccountID: accountB,
                generation: freshGenB
            )
        )
        XCTAssertEqual(state.unreadCount, 0)

        // Sign out blocks further loading
        state.resetForAccountChange(to: nil)
        XCTAssertFalse(state.canLoad(isLoggedIn: false, hasRemoteRepository: true))
        XCTAssertFalse(state.beginLoading(isAppending: false))
    }

    // MARK: - 6. Segment, Unread-Only Filter & Pagination

    func testSegmentAndUnreadOnlyFilteringAndPaginationDeduplication() {
        let account = UUID()
        var state = ActivityNotificationState(accountID: account)

        let cUnread = makeItem(id: "n-1", type: .comment, isRead: false)
        let lUnread = makeItem(id: "n-2", type: .postLike, isRead: false)
        let fRead = makeItem(id: "n-3", type: .petFollow, isRead: true)
        let famUnread = makeItem(id: "n-4", type: .familyJoined, isRead: false)

        let counts = ActivityNotificationCountsDto(comment: 1, like: 1, follow: 0, family: 1)
        XCTAssertTrue(state.beginLoading(isAppending: false))
        let gen1 = state.requestGeneration
        XCTAssertTrue(
            state.applyLoadedPage(
                ActivityNotificationsResponseDto(
                    data: [cUnread, lUnread, cUnread],
                    unreadCount: 3,
                    countsByCategory: counts,
                    nextCursor: "cur-2",
                    hasMore: true
                ),
                isAppending: false,
                forAccountID: account,
                generation: gen1
            )
        )
        XCTAssertEqual(state.items.map(\.id), ["n-1", "n-2"])
        XCTAssertTrue(state.hasMore)

        // Paginate page 2 with duplicate ID and nil cursor (hasMore must become false)
        XCTAssertTrue(state.beginLoading(isAppending: true))
        XCTAssertTrue(
            state.applyLoadedPage(
                ActivityNotificationsResponseDto(
                    data: [makeItem(id: "N-2", type: .postLike, isRead: false), fRead, famUnread],
                    unreadCount: 3,
                    countsByCategory: counts,
                    nextCursor: nil,
                    hasMore: true
                ),
                isAppending: true,
                forAccountID: account,
                generation: gen1
            )
        )
        XCTAssertEqual(state.items.map(\.id), ["n-1", "n-2", "n-3", "n-4"])
        XCTAssertFalse(state.hasMore)
        XCTAssertNil(state.nextCursor)

        // Check per-segment unread badges
        XCTAssertEqual(state.unreadCount(for: .all), 3)
        XCTAssertEqual(state.unreadCount(for: .comment), 1)
        XCTAssertEqual(state.unreadCount(for: .likesAndFollows), 1)
        XCTAssertEqual(state.unreadCount(for: .family), 1)

        // Filter: likesAndFollows -> includes both postLike and petFollow
        let genBeforeSegment = state.requestGeneration
        XCTAssertTrue(state.selectSegment(.likesAndFollows))
        XCTAssertNotEqual(state.requestGeneration, genBeforeSegment)
        XCTAssertEqual(state.visibleItems.map(\.id), ["n-2", "n-3"])

        // Filter: unreadOnly -> excludes read petFollow
        XCTAssertTrue(state.setUnreadOnly(true))
        XCTAssertEqual(state.visibleItems.map(\.id), ["n-2"])

        // Filter: family + unreadOnly
        XCTAssertTrue(state.selectSegment(.family))
        XCTAssertEqual(state.visibleItems.map(\.id), ["n-4"])

        // Filter: comment + unreadOnly
        XCTAssertTrue(state.selectSegment(.comment))
        XCTAssertEqual(state.visibleItems.map(\.id), ["n-1"])
    }

    // MARK: - 7. Local Bidirectional Block Filtering & Count Deduction

    func testRemoveItemsWhereBlockedDeductsUnreadAndCategoryCountsAndBumpsGeneration() {
        let account = UUID()
        var state = ActivityNotificationState(accountID: account)

        let blockedUnreadLike = makeItem(id: "b-1", type: .postLike, actorUserId: 99, isRead: false)
        let blockedReadComment = makeItem(id: "b-2", type: .comment, actorUserId: 99, isRead: true)
        let blockedUnreadFollow = makeItem(id: "b-3", type: .petFollow, actorUserId: 99, isRead: false)
        let okUnreadFamily = makeItem(id: "ok-1", type: .familyJoined, actorUserId: 42, isRead: false)

        XCTAssertTrue(state.beginLoading(isAppending: false))
        let oldGen = state.requestGeneration
        XCTAssertTrue(
            state.applyLoadedPage(
                ActivityNotificationsResponseDto(
                    data: [blockedUnreadLike, blockedReadComment, blockedUnreadFollow, okUnreadFamily],
                    unreadCount: 3,
                    countsByCategory: ActivityNotificationCountsDto(comment: 0, like: 1, follow: 1, family: 1),
                    nextCursor: nil,
                    hasMore: false
                ),
                isAppending: false,
                forAccountID: account,
                generation: oldGen
            )
        )

        let removed = state.removeItems { $0.actorUserId == 99 }
        XCTAssertEqual(removed, 3)
        XCTAssertEqual(state.items.map(\.id), ["ok-1"])
        XCTAssertEqual(state.unreadCount, 1)
        XCTAssertEqual(state.countsByCategory, ActivityNotificationCountsDto(comment: 0, like: 0, follow: 0, family: 1))
        XCTAssertNotEqual(state.requestGeneration, oldGen)

        // Earlier in-flight response cannot restore blocked items
        XCTAssertFalse(
            state.applyLoadedPage(
                ActivityNotificationsResponseDto(data: [blockedUnreadLike], unreadCount: 3),
                isAppending: false,
                forAccountID: account,
                generation: oldGen
            )
        )
        XCTAssertEqual(state.items.map(\.id), ["ok-1"])
    }

    // MARK: - 8. Local Mark Read (Single / Category / All) & Server Reconciliation

    func testMarkReadLocallySingleCategoryAllAndServerReconcile() {
        let account = UUID()
        let otherAccount = UUID()
        var state = ActivityNotificationState(accountID: account)

        let nComment = makeItem(id: "n-c", type: .comment, isRead: false)
        let nLike1 = makeItem(id: "n-l1", type: .postLike, isRead: false)
        let nLike2 = makeItem(id: "n-l2", type: .postLike, isRead: false)
        let nFamily = makeItem(id: "n-f", type: .familyJoined, isRead: false)

        state.applyLoadedPage(
            ActivityNotificationsResponseDto(
                data: [nComment, nLike1, nLike2, nFamily],
                unreadCount: 5, // includes 1 additional unread item off-page
                countsByCategory: ActivityNotificationCountsDto(comment: 1, like: 2, follow: 1, family: 1),
                nextCursor: nil,
                hasMore: false
            ),
            isAppending: false,
            forAccountID: account
        )

        // Single mark read (case-insensitive)
        let readDate = Date(timeIntervalSince1970: 1_767_090_000)
        XCTAssertTrue(state.markReadLocally(notificationId: "N-C", readAt: readDate))
        XCTAssertTrue(state.items[0].isRead)
        XCTAssertEqual(state.items[0].readAt, readDate)
        XCTAssertEqual(state.unreadCount, 4)
        XCTAssertEqual(state.countsByCategory.comment, 0)

        // Duplicate single mark read is a no-op
        XCTAssertFalse(state.markReadLocally(notificationId: "n-c", readAt: readDate))
        XCTAssertEqual(state.unreadCount, 4)

        // Category mark read (.like)
        let markedLikes = state.markReadLocally(category: .like, readAt: readDate)
        XCTAssertEqual(markedLikes, 2)
        XCTAssertTrue(state.items[1].isRead)
        XCTAssertTrue(state.items[2].isRead)
        XCTAssertEqual(state.countsByCategory.like, 0)
        XCTAssertEqual(state.unreadCount, 2)

        // Reconcile server response: wrong account ignored, right account applied
        let serverRes = MarkNotificationsReadResponseDto(
            updatedCount: 2,
            unreadCount: 1,
            countsByCategory: ActivityNotificationCountsDto(comment: 0, like: 0, follow: 0, family: 1)
        )
        XCTAssertFalse(state.reconcileMarkReadResponse(serverRes, forAccountID: otherAccount))
        XCTAssertEqual(state.unreadCount, 2)

        XCTAssertTrue(state.reconcileMarkReadResponse(serverRes, forAccountID: account))
        XCTAssertEqual(state.unreadCount, 1)
        XCTAssertEqual(state.countsByCategory, ActivityNotificationCountsDto(comment: 0, like: 0, follow: 0, family: 1))

        // Mark all read locally
        let previousUnread = state.markAllReadLocally(readAt: readDate)
        XCTAssertEqual(previousUnread, 1)
        XCTAssertEqual(state.unreadCount, 0)
        XCTAssertEqual(state.countsByCategory, .zero)
        XCTAssertTrue(state.items.allSatisfy(\.isRead))
    }

    // MARK: - 9. P1-04: 404 Fallback Cross-Account Write Guard

    func testLegacy404FallbackGuardRejectsAccountSwitchAndSessionRotation() {
        let accountA = UUID()
        let accountB = UUID()

        // Same account & same session generation -> allowed
        XCTAssertTrue(
            ActivityNotificationFallbackGuard.canProceed(
                capturedSessionGen: 7,
                currentSessionGen: 7,
                capturedAccountId: accountA,
                currentAccountId: accountA
            )
        )

        // Account A -> Account B switch -> strictly rejected
        XCTAssertFalse(
            ActivityNotificationFallbackGuard.canProceed(
                capturedSessionGen: 7,
                currentSessionGen: 8,
                capturedAccountId: accountA,
                currentAccountId: accountB
            )
        )
        XCTAssertFalse(
            ActivityNotificationFallbackGuard.canProceed(
                capturedSessionGen: 7,
                currentSessionGen: 7,
                capturedAccountId: accountA,
                currentAccountId: accountB
            )
        )

        // Same account re-login (session generation rotated) -> strictly rejected
        XCTAssertFalse(
            ActivityNotificationFallbackGuard.canProceed(
                capturedSessionGen: 7,
                currentSessionGen: 8,
                capturedAccountId: accountA,
                currentAccountId: accountA
            )
        )

        // Signed out or missing account -> strictly rejected
        XCTAssertFalse(
            ActivityNotificationFallbackGuard.canProceed(
                capturedSessionGen: 7,
                currentSessionGen: 8,
                capturedAccountId: accountA,
                currentAccountId: nil
            )
        )
        XCTAssertFalse(
            ActivityNotificationFallbackGuard.canProceed(
                capturedSessionGen: 7,
                currentSessionGen: 7,
                capturedAccountId: nil,
                currentAccountId: nil
            )
        )
    }

    @MainActor
    func testAccountAMarkAllReadSwitchedToAccountBRefusesLegacy404WriteFallback() async throws {
        let accountA = UUID()
        let accountB = UUID()
        var currentSessionGen: UInt64 = 10
        var currentAccountId: UUID? = accountA
        var legacyWriteCalls = 0

        // Simulate Account A tapping Mark All Read -> while primary POST /notifications/read is in flight,
        // user switches to Account B -> primary returns HTTP 404.
        do {
            let _: MarkNotificationsReadResponseDto = try await ActivityNotificationFallbackGuard.executeWithFallback(
                sessionGenProvider: { currentSessionGen },
                accountIdProvider: { currentAccountId },
                isNotFoundError: { error in
                    if case .server(let status, _) = error as? APIError {
                        return status == 404
                    }
                    return false
                },
                primary: {
                    currentSessionGen &+= 1
                    currentAccountId = accountB
                    throw APIError.server(status: 404, message: "Not Found")
                },
                fallback: {
                    legacyWriteCalls += 1
                    return MarkNotificationsReadResponseDto(updatedCount: 5, unreadCount: 0)
                }
            )
            XCTFail("Expected CancellationError when account switched before 404 fallback write")
        } catch is CancellationError {
            XCTAssertEqual(legacyWriteCalls, 0, "Legacy markCommentInboxRead write must NEVER run for Account B")
        }

        // Control case: same account and same session generation on 404 -> legacy fallback proceeds
        let controlRes: MarkNotificationsReadResponseDto = try await ActivityNotificationFallbackGuard.executeWithFallback(
            sessionGenProvider: { currentSessionGen },
            accountIdProvider: { currentAccountId },
            isNotFoundError: { error in
                if case .server(let status, _) = error as? APIError {
                    return status == 404
                }
                return false
            },
            primary: {
                throw APIError.server(status: 404, message: "Not Found")
            },
            fallback: {
                legacyWriteCalls += 1
                return MarkNotificationsReadResponseDto(updatedCount: 2, unreadCount: 0)
            }
        )
        XCTAssertEqual(legacyWriteCalls, 1)
        XCTAssertEqual(controlRes.updatedCount, 2)
    }

    // MARK: - 10. P1-05: Empty Visible Page With hasMore Continues Pagination

    func testLikesAndFollowsPaginationContinuesWhenFirst20AreCommentsAnd21stIsLike() {
        let account = UUID()
        var state = ActivityNotificationState(accountID: account)
        XCTAssertTrue(state.selectSegment(.likesAndFollows))

        let first20Comments = (1...20).map { idx in
            makeItem(id: "c-\(idx)", type: .comment, isRead: false)
        }
        let like21 = makeItem(id: "like-21", type: .postLike, isRead: false)

        // Page 1: 20 comments, hasMore = true
        XCTAssertTrue(state.beginLoading(isAppending: false))
        let gen = state.requestGeneration
        XCTAssertTrue(
            state.applyLoadedPage(
                ActivityNotificationsResponseDto(
                    data: first20Comments,
                    unreadCount: 21,
                    countsByCategory: ActivityNotificationCountsDto(comment: 20, like: 1, follow: 0, family: 0),
                    nextCursor: "cursor-page-2",
                    hasMore: true
                ),
                isAppending: false,
                forAccountID: account,
                generation: gen
            )
        )

        // visibleItems is empty for .likesAndFollows, yet pagination MUST stay unlocked & auto-continue
        XCTAssertTrue(state.visibleItems.isEmpty)
        XCTAssertTrue(state.hasMore)
        XCTAssertTrue(state.canLoadMore)
        XCTAssertTrue(state.shouldAutoContinuePagination(autoPagesLoaded: 0))

        // Auto-pagination stops at the safety cap (4 pages), while manual load-more stays available
        XCTAssertFalse(
            state.shouldAutoContinuePagination(
                autoPagesLoaded: ActivityNotificationState.maxAutoLoadMorePagesWhenEmpty
            )
        )
        XCTAssertTrue(state.canLoadMore)

        // Page 2 delivers the 21st notification (postLike)
        XCTAssertTrue(state.beginLoading(isAppending: true))
        XCTAssertTrue(
            state.applyLoadedPage(
                ActivityNotificationsResponseDto(
                    data: [like21],
                    unreadCount: 21,
                    countsByCategory: ActivityNotificationCountsDto(comment: 20, like: 1, follow: 0, family: 0),
                    nextCursor: nil,
                    hasMore: false
                ),
                isAppending: true,
                forAccountID: account,
                generation: gen
            )
        )

        XCTAssertEqual(state.visibleItems.map(\.id), ["like-21"])
        XCTAssertFalse(state.hasMore)
        XCTAssertFalse(state.shouldAutoContinuePagination(autoPagesLoaded: 1))
    }

    // MARK: - 11. P2-05: Mark-All-Read Interleaved With Refresh Rejects Stale Generation

    func testMarkAllReadInterleavedWithRefreshDoesNotClobberNewUnreadNotifications() {
        let account = UUID()
        var state = ActivityNotificationState(accountID: account)

        let oldItem = makeItem(id: UUID().uuidString.lowercased(), type: .comment, isRead: false)
        XCTAssertTrue(state.beginLoading(isAppending: false))
        let gen1 = state.requestGeneration
        XCTAssertTrue(
            state.applyLoadedPage(
                ActivityNotificationsResponseDto(
                    data: [oldItem],
                    unreadCount: 1,
                    countsByCategory: ActivityNotificationCountsDto(comment: 1)
                ),
                isAppending: false,
                forAccountID: account,
                generation: gen1
            )
        )

        // User starts mark-all-read at gen1, then immediately pulls to refresh -> gen2 loads a brand-new unread like
        let capturedMarkAllGen = state.requestGeneration
        XCTAssertTrue(state.beginLoading(isAppending: false))
        let gen2 = state.requestGeneration
        XCTAssertNotEqual(capturedMarkAllGen, gen2)

        let newUnreadLike = makeItem(id: UUID().uuidString.lowercased(), type: .postLike, isRead: false)
        XCTAssertTrue(
            state.applyLoadedPage(
                ActivityNotificationsResponseDto(
                    data: [newUnreadLike],
                    unreadCount: 1,
                    countsByCategory: ActivityNotificationCountsDto(like: 1)
                ),
                isAppending: false,
                forAccountID: account,
                generation: gen2
            )
        )

        // Stale mark-all-read response from gen1 arrives -> MUST be rejected cleanly
        let staleApplied = state.applyMarkAllReadIfCurrent(
            MarkNotificationsReadResponseDto(updatedCount: 1, unreadCount: 0, countsByCategory: .zero),
            forAccountID: account,
            generation: capturedMarkAllGen
        )
        XCTAssertFalse(staleApplied)
        XCTAssertEqual(state.unreadCount, 1)
        XCTAssertEqual(state.countsByCategory.like, 1)
        XCTAssertFalse(state.items[0].isRead, "Fresh notification from newer refresh must stay unread")

        // Current-generation mark-all-read response commits atomically
        let currentApplied = state.applyMarkAllReadIfCurrent(
            MarkNotificationsReadResponseDto(updatedCount: 1, unreadCount: 0, countsByCategory: .zero),
            forAccountID: account,
            generation: gen2
        )
        XCTAssertTrue(currentApplied)
        XCTAssertEqual(state.unreadCount, 0)
        XCTAssertEqual(state.countsByCategory, .zero)
        XCTAssertTrue(state.items[0].isRead)
    }

    // MARK: - 12. P2-06: Single Mark-Read Failure Rollback

    func testSingleMarkReadFailureRollsBackLocalReadStateAndCounts() {
        let account = UUID()
        let otherAccount = UUID()
        var state = ActivityNotificationState(accountID: account)

        let targetId = UUID().uuidString.lowercased()
        let item = makeItem(id: targetId, type: .postLike, isRead: false, readAt: nil)
        state.applyLoadedPage(
            ActivityNotificationsResponseDto(
                data: [item],
                unreadCount: 2,
                countsByCategory: ActivityNotificationCountsDto(comment: 1, like: 1)
            ),
            isAppending: false,
            forAccountID: account
        )

        XCTAssertTrue(state.markReadLocally(notificationId: targetId))
        let gen = state.requestGeneration
        XCTAssertTrue(state.items[0].isRead)
        XCTAssertEqual(state.unreadCount, 1)
        XCTAssertEqual(state.countsByCategory.like, 0)

        // Wrong account or stale generation cannot roll back
        XCTAssertFalse(
            state.rollbackMarkReadLocally(
                notificationId: targetId,
                previousReadAt: nil,
                forAccountID: otherAccount,
                generation: gen
            )
        )
        XCTAssertFalse(
            state.rollbackMarkReadLocally(
                notificationId: targetId,
                previousReadAt: nil,
                forAccountID: account,
                generation: gen &+ 1
            )
        )

        // Matching account & generation restores unread dot and counts so user can retry
        XCTAssertTrue(
            state.rollbackMarkReadLocally(
                notificationId: targetId,
                previousReadAt: nil,
                forAccountID: account,
                generation: gen
            )
        )
        XCTAssertFalse(state.items[0].isRead)
        XCTAssertNil(state.items[0].readAt)
        XCTAssertEqual(state.unreadCount, 2)
        XCTAssertEqual(state.countsByCategory.like, 1)
    }

    // MARK: - 13. P2-07: Target Navigation Failure Classification Preserves Notifications on Transient Errors

    func testTargetNavigationFailureClassificationDistinguishesInaccessibleVsTransient() {
        // Definitive denial / deletion -> inaccessible (safe to remove notifications)
        XCTAssertEqual(
            ActivityNotificationTargetFailureKind.classify(error: APIError.server(status: 403, message: "Forbidden")),
            .inaccessible
        )
        XCTAssertEqual(
            ActivityNotificationTargetFailureKind.classify(error: APIError.server(status: 404, message: "Not Found")),
            .inaccessible
        )
        XCTAssertEqual(
            ActivityNotificationTargetFailureKind.classify(error: APIError.server(status: 410, message: "Gone")),
            .inaccessible
        )

        // Transient transport / 5xx errors -> MUST NOT remove notifications
        XCTAssertEqual(
            ActivityNotificationTargetFailureKind.classify(error: APIError.server(status: 500, message: "Internal Error")),
            .transient
        )
        XCTAssertEqual(
            ActivityNotificationTargetFailureKind.classify(error: APIError.server(status: 503, message: "Unavailable")),
            .transient
        )
        XCTAssertEqual(
            ActivityNotificationTargetFailureKind.classify(error: APIError.network(URLError(.timedOut))),
            .transient
        )
        XCTAssertEqual(
            ActivityNotificationTargetFailureKind.classify(error: APIError.network(URLError(.notConnectedToInternet))),
            .transient
        )
        XCTAssertEqual(
            ActivityNotificationTargetFailureKind.classify(error: APIError.unauthorized(nil)),
            .transient
        )

        // Cancellation -> silent no-op
        XCTAssertEqual(
            ActivityNotificationTargetFailureKind.classify(error: CancellationError()),
            .cancelled
        )
        XCTAssertEqual(
            ActivityNotificationTargetFailureKind.classify(error: URLError(.cancelled)),
            .cancelled
        )
    }

    // MARK: - 14. P2-08 & P2-09: Loading Guards, Removal Flag Recovery & Persistent Local Block Accounting

    func testPaginationGuardBlocksWhileInitialLoadingAndRemovalClearsLoadingFlags() {
        let account = UUID()
        var state = ActivityNotificationState(accountID: account)

        let postId = UUID().uuidString.lowercased()
        let petId = UUID().uuidString.lowercased()
        let item1 = makeItem(id: "i-1", type: .comment, postId: postId, petId: petId, isRead: false)
        let item2 = makeItem(id: "i-2", type: .petFollow, postId: nil, petId: petId, isRead: false)

        state.applyLoadedPage(
            ActivityNotificationsResponseDto(
                data: [item1, item2],
                unreadCount: 2,
                countsByCategory: ActivityNotificationCountsDto(comment: 1, follow: 1),
                nextCursor: "cur-2",
                hasMore: true
            ),
            isAppending: false,
            forAccountID: account
        )

        // While initial/refresh load is in flight (`isLoading == true`), pagination MUST be refused
        XCTAssertTrue(state.beginLoading(isAppending: false))
        XCTAssertTrue(state.isLoading)
        XCTAssertFalse(state.beginLoading(isAppending: true))

        // Removing items for a post bumps generation AND clears loading flags so spinner cannot stick
        let genDuringLoad = state.requestGeneration
        _ = state.removeItems(forPostId: postId)
        XCTAssertNotEqual(state.requestGeneration, genDuringLoad)
        XCTAssertFalse(state.isLoading)
        XCTAssertFalse(state.isLoadingMore)
        XCTAssertEqual(state.items.map(\.id), ["i-2"])

        // Same when pagination is in flight (`isLoadingMore == true`) and a block/pet removal fires
        XCTAssertTrue(state.beginLoading(isAppending: true))
        XCTAssertTrue(state.isLoadingMore)
        _ = state.removeItems(forPetId: petId)
        XCTAssertFalse(state.isLoading)
        XCTAssertFalse(state.isLoadingMore)
    }

    func testLocalBlockMemoryPrunesAcrossPaginationAndResetsOnAccountSwitch() {
        let accountA = UUID()
        let accountB = UUID()
        var state = ActivityNotificationState(accountID: accountA)

        let blockedActor = 99
        var newlyBlockedActor: Int? = nil

        let blockedLike = makeItem(id: "blk-like", type: .postLike, actorUserId: blockedActor, isRead: false)
        let normalComment = makeItem(id: "norm-comment", type: .comment, actorUserId: 42, isRead: false)
        let page2Follow = makeItem(id: "ok-follow", type: .petFollow, actorUserId: 55, isRead: false)

        // Page 1: server still includes blockedLike in response.data and counts (3 total)
        XCTAssertTrue(state.beginLoading(isAppending: false))
        let gen = state.requestGeneration
        XCTAssertTrue(
            state.applyLoadedPage(
                ActivityNotificationsResponseDto(
                    data: [blockedLike, normalComment],
                    unreadCount: 3,
                    countsByCategory: ActivityNotificationCountsDto(comment: 1, like: 1, follow: 1, family: 0),
                    nextCursor: "cur-2",
                    hasMore: true
                ),
                isAppending: false,
                forAccountID: accountA,
                generation: gen,
                isBlocked: { $0.actorUserId == blockedActor }
            )
        )
        XCTAssertEqual(state.items.map(\.id), ["norm-comment"])
        XCTAssertEqual(state.locallyBlockedItemIds, ["blk-like"])
        XCTAssertEqual(state.unreadCount, 2)
        XCTAssertEqual(state.countsByCategory, ActivityNotificationCountsDto(comment: 1, like: 0, follow: 1, family: 0))

        // User blocks actor 42 mid-pagination -> appending Page 2 prunes norm-comment from Page 1 too,
        // and only deducts blockedLike because blockedLike actually appeared in Page 2's response.data.
        newlyBlockedActor = 42
        XCTAssertTrue(state.beginLoading(isAppending: true))
        XCTAssertTrue(
            state.applyLoadedPage(
                ActivityNotificationsResponseDto(
                    data: [blockedLike, page2Follow],
                    unreadCount: 2,
                    countsByCategory: ActivityNotificationCountsDto(comment: 0, like: 1, follow: 1, family: 0),
                    nextCursor: nil,
                    hasMore: false
                ),
                isAppending: true,
                forAccountID: accountA,
                generation: gen,
                isBlocked: { $0.actorUserId == blockedActor || $0.actorUserId == newlyBlockedActor }
            )
        )
        XCTAssertEqual(state.items.map(\.id), ["ok-follow"])
        XCTAssertEqual(state.locallyBlockedItemIds, ["blk-like", "norm-comment"])
        XCTAssertEqual(state.unreadCount, 1)
        XCTAssertEqual(state.countsByCategory, ActivityNotificationCountsDto(comment: 0, like: 0, follow: 1, family: 0))

        // Switching to Account B clears local block suppression memory completely
        state.resetForAccountChange(to: accountB)
        XCTAssertTrue(state.locallyBlockedItemIds.isEmpty)
        XCTAssertTrue(
            state.applyUnreadSummary(
                ActivityUnreadSummaryDto(
                    unreadCount: 2,
                    countsByCategory: ActivityNotificationCountsDto(comment: 1, like: 1)
                ),
                forAccountID: accountB
            )
        )
        XCTAssertEqual(state.unreadCount, 2)
    }

    // MARK: - 15. Regression 1 (P1-B): Account Switch Before Task First Send Blocks Write With 0 Requests

    @MainActor
    func testMarkAllReadAccountSwitchBeforeFirstSendBlocksWriteWithZeroRequests() async throws {
        let accountA = UUID()
        let accountB = UUID()
        var currentSessionGen: UInt64 = 20
        var currentAccountId: UUID? = accountA
        var primaryWriteCalls = 0
        var fallbackWriteCalls = 0

        // Capture identity synchronously at tap time (before Task starts executing)
        let capturedAccountId = accountA
        let capturedSessionGen = currentSessionGen

        // Account switches from A to B in the gap before the Task sends the primary write
        currentSessionGen &+= 1
        currentAccountId = accountB

        do {
            let _: MarkNotificationsReadResponseDto = try await ActivityNotificationFallbackGuard.executeWithFallback(
                expectedSessionGen: capturedSessionGen,
                expectedAccountId: capturedAccountId,
                sessionGenProvider: { currentSessionGen },
                accountIdProvider: { currentAccountId },
                isNotFoundError: { error in
                    if case .server(let status, _) = error as? APIError {
                        return status == 404
                    }
                    return false
                },
                primary: {
                    primaryWriteCalls += 1
                    return MarkNotificationsReadResponseDto(updatedCount: 3, unreadCount: 0)
                },
                fallback: {
                    fallbackWriteCalls += 1
                    return MarkNotificationsReadResponseDto(updatedCount: 3, unreadCount: 0)
                }
            )
            XCTFail("Expected CancellationError when account switched before first send")
        } catch is CancellationError {
            XCTAssertEqual(primaryWriteCalls, 0, "Primary POST /notifications/read must NOT fire after account switch")
            XCTAssertEqual(fallbackWriteCalls, 0, "Legacy fallback write must NOT fire after account switch")
        }

        // Same-account session rotation before first send is also blocked with 0 requests
        let capturedAccountB = accountB
        let capturedGenB = currentSessionGen
        currentSessionGen &+= 1
        do {
            let _: MarkNotificationsReadResponseDto = try await ActivityNotificationFallbackGuard.executeWithFallback(
                expectedSessionGen: capturedGenB,
                expectedAccountId: capturedAccountB,
                sessionGenProvider: { currentSessionGen },
                accountIdProvider: { currentAccountId },
                isNotFoundError: { _ in false },
                primary: {
                    primaryWriteCalls += 1
                    return MarkNotificationsReadResponseDto(updatedCount: 1, unreadCount: 0)
                },
                fallback: {
                    fallbackWriteCalls += 1
                    return MarkNotificationsReadResponseDto(updatedCount: 1, unreadCount: 0)
                }
            )
            XCTFail("Expected CancellationError when session generation rotated before first send")
        } catch is CancellationError {
            XCTAssertEqual(primaryWriteCalls, 0)
            XCTAssertEqual(fallbackWriteCalls, 0)
        }
    }

    // MARK: - 16. Regression 2 (P1-C): No Double Deduction on Authoritative Server Counts & Unblock Recovery

    func testServerFilteredBlockedNotificationDoesNotDoubleDeductAndUnblockRecoversAfterPurge() {
        let account = UUID()
        var state = ActivityNotificationState(accountID: account)

        let blockedActor = 99
        let blockedLike = makeItem(id: "blk-like-1", type: .postLike, actorUserId: blockedActor, isRead: false)
        let normalLike = makeItem(id: "norm-like-2", type: .postLike, actorUserId: 42, isRead: false)

        // Step 1: Server hasn't synced block yet -> returns blockedLike in response.data with unreadCount=1, like=1.
        // Client filters it via isBlocked and deducts ONLY for this response.
        XCTAssertTrue(state.beginLoading(isAppending: false))
        let gen1 = state.requestGeneration
        XCTAssertTrue(
            state.applyLoadedPage(
                ActivityNotificationsResponseDto(
                    data: [blockedLike],
                    unreadCount: 1,
                    countsByCategory: ActivityNotificationCountsDto(comment: 0, like: 1, follow: 0, family: 0)
                ),
                isAppending: false,
                forAccountID: account,
                generation: gen1,
                isBlocked: { $0.actorUserId == blockedActor }
            )
        )
        XCTAssertTrue(state.items.isEmpty)
        XCTAssertEqual(state.locallyBlockedItemIds, ["blk-like-1"])
        XCTAssertEqual(state.unreadCount, 0)
        XCTAssertEqual(state.countsByCategory.like, 0)

        // Step 2: Server has now filtered blockedLike and returns another normal unread like (unreadCount=1, like=1).
        // Client MUST NOT subtract historical blockedLike again (must stay 1, NOT 0).
        XCTAssertTrue(state.beginLoading(isAppending: false))
        let gen2 = state.requestGeneration
        XCTAssertTrue(
            state.applyLoadedPage(
                ActivityNotificationsResponseDto(
                    data: [normalLike],
                    unreadCount: 1,
                    countsByCategory: ActivityNotificationCountsDto(comment: 0, like: 1, follow: 0, family: 0)
                ),
                isAppending: false,
                forAccountID: account,
                generation: gen2,
                isBlocked: { $0.actorUserId == blockedActor }
            )
        )
        XCTAssertEqual(state.items.map(\.id), ["norm-like-2"])
        XCTAssertEqual(state.unreadCount, 1)
        XCTAssertEqual(state.countsByCategory.like, 1)

        // Authoritative unread summary & mark-read reconcile MUST also use server counts directly (no double deduction)
        XCTAssertTrue(
            state.applyUnreadSummary(
                ActivityUnreadSummaryDto(
                    unreadCount: 1,
                    countsByCategory: ActivityNotificationCountsDto(comment: 0, like: 1, follow: 0, family: 0)
                ),
                forAccountID: account,
                generation: gen2
            )
        )
        XCTAssertEqual(state.unreadCount, 1)
        XCTAssertEqual(state.countsByCategory.like, 1)

        XCTAssertTrue(
            state.reconcileMarkReadResponse(
                MarkNotificationsReadResponseDto(
                    updatedCount: 0,
                    unreadCount: 1,
                    countsByCategory: ActivityNotificationCountsDto(comment: 0, like: 1, follow: 0, family: 0)
                ),
                forAccountID: account,
                generation: gen2
            )
        )
        XCTAssertEqual(state.unreadCount, 1)
        XCTAssertEqual(state.countsByCategory.like, 1)

        // Step 3: User unblocks actor 99 -> purgeCachedItemsAndInvalidate clears locallyBlockedItemIds
        // so the previously blocked notification becomes visible again on refresh.
        state.purgeCachedItemsAndInvalidate()
        XCTAssertTrue(state.locallyBlockedItemIds.isEmpty)

        XCTAssertTrue(state.beginLoading(isAppending: false))
        let gen3 = state.requestGeneration
        XCTAssertTrue(
            state.applyLoadedPage(
                ActivityNotificationsResponseDto(
                    data: [blockedLike, normalLike],
                    unreadCount: 2,
                    countsByCategory: ActivityNotificationCountsDto(comment: 0, like: 2, follow: 0, family: 0)
                ),
                isAppending: false,
                forAccountID: account,
                generation: gen3,
                isBlocked: { _ in false }
            )
        )
        XCTAssertEqual(state.items.map(\.id), ["blk-like-1", "norm-like-2"])
        XCTAssertEqual(state.unreadCount, 2)
        XCTAssertEqual(state.countsByCategory.like, 2)
    }

    // MARK: - 17. Regression 3: Mark-All-Read Success Invalidates Earlier In-Flight GET & Cancellation Resets Loading

    func testMarkAllReadSuccessInvalidatesEarlierSameGenerationGetAndPreventsUnreadResurrection() {
        let account = UUID()
        var state = ActivityNotificationState(accountID: account)

        let unreadComment = makeItem(id: "c-unread-1", type: .comment, isRead: false)
        XCTAssertTrue(state.beginLoading(isAppending: false))
        let initialGen = state.requestGeneration
        XCTAssertTrue(
            state.applyLoadedPage(
                ActivityNotificationsResponseDto(
                    data: [unreadComment],
                    unreadCount: 1,
                    countsByCategory: ActivityNotificationCountsDto(comment: 1)
                ),
                isAppending: false,
                forAccountID: account,
                generation: initialGen
            )
        )

        // Step 1: Start a GET request (generation = inFlightGetGen)
        XCTAssertTrue(state.beginLoading(isAppending: false))
        let inFlightGetGen = state.requestGeneration
        XCTAssertTrue(state.isLoading)

        // Step 2: While GET is in flight, user taps Mark All Read (capturing the same generation)
        // and Mark All Read succeeds BEFORE the GET returns.
        let markAllCommitted = state.applyMarkAllReadIfCurrent(
            MarkNotificationsReadResponseDto(updatedCount: 1, unreadCount: 0, countsByCategory: .zero),
            forAccountID: account,
            generation: inFlightGetGen
        )
        XCTAssertTrue(markAllCommitted)
        XCTAssertEqual(state.unreadCount, 0)
        XCTAssertEqual(state.countsByCategory, .zero)
        XCTAssertTrue(state.items.allSatisfy(\.isRead))
        XCTAssertFalse(state.isLoading)
        XCTAssertFalse(state.isLoadingMore)
        XCTAssertNotEqual(state.requestGeneration, inFlightGetGen, "Mark-all-read must bump generation")

        // Step 3: Late GET arrives carrying the old generation with unread data -> MUST be rejected
        let lateGetApplied = state.applyLoadedPage(
            ActivityNotificationsResponseDto(
                data: [unreadComment],
                unreadCount: 1,
                countsByCategory: ActivityNotificationCountsDto(comment: 1)
            ),
            isAppending: false,
            forAccountID: account,
            generation: inFlightGetGen
        )
        XCTAssertFalse(lateGetApplied, "Late GET from before mark-all-read must be rejected")
        XCTAssertEqual(state.unreadCount, 0)
        XCTAssertEqual(state.countsByCategory, .zero)
        XCTAssertTrue(state.items[0].isRead, "Unread state must NEVER be resurrected by late GET")

        // Step 4: Cancellation helper clears matching loading flag without clobbering newer requests
        XCTAssertTrue(state.beginLoading(isAppending: false))
        let cancelGen = state.requestGeneration
        XCTAssertTrue(state.isLoading)
        state.cancelLoadingIfCurrent(isAppending: false, forAccountID: account, generation: cancelGen &+ 1)
        XCTAssertTrue(state.isLoading, "Stale generation must not clear active loading spinner")
        state.cancelLoadingIfCurrent(isAppending: false, forAccountID: account, generation: cancelGen)
        XCTAssertFalse(state.isLoading, "Matching cancelled request must clear loading spinner")
    }
}
