import Foundation
import XCTest
@testable import Mettage

final class CommentInboxStateTests: XCTestCase {
    private func makeItem(
        commentId: String = UUID().uuidString.lowercased(),
        postId: String = UUID().uuidString.lowercased(),
        preview: String = "今天第一次自己走完了山路...",
        commentContent: String = "我腿短，最后一段台阶多吗？",
        isRead: Bool = false,
        createdAt: Date = Date(timeIntervalSince1970: 1_767_064_500)
    ) -> CommentInboxItemDTO {
        CommentInboxItemDTO(
            commentId: commentId,
            postId: postId,
            postContentPreview: preview,
            postThumbnailUrl: nil,
            postAuthorPetId: UUID().uuidString.lowercased(),
            postAuthorPetName: "豆包",
            postVisibility: "public",
            commenterPetId: UUID().uuidString.lowercased(),
            commenterPetName: "年糕",
            commenterPetAvatarUrl: nil,
            commentContent: commentContent,
            createdAt: createdAt,
            isRead: isRead
        )
    }

    // MARK: - DTO Decoding & Encoding

    func testDecodeCommentInboxResponseWithISO8601AndOptionalFields() throws {
        let json = """
        {
          "data": [
            {
              "commentId": "11111111-1111-1111-1111-111111111111",
              "postId": "22222222-2222-2222-2222-222222222222",
              "postContentPreview": "今天第一次自己走完了山路...",
              "postThumbnailUrl": "https://cdn.example.com/posts/thumb.jpg",
              "postAuthorPetId": "33333333-3333-3333-3333-333333333333",
              "postAuthorPetName": "豆包",
              "postVisibility": "public",
              "commenterPetId": "44444444-4444-4444-4444-444444444444",
              "commenterPetName": "年糕",
              "commenterPetAvatarUrl": null,
              "commentContent": "我腿短，最后一段台阶多吗？",
              "createdAt": "2026-12-30T03:15:00.000Z",
              "isRead": false
            },
            {
              "commentId": "55555555-5555-5555-5555-555555555555",
              "postId": "22222222-2222-2222-2222-222222222222",
              "postThumbnailUrl": null,
              "commentContent": "加油！",
              "createdAt": "2026-12-30T03:10:00Z",
              "isRead": true
            }
          ],
          "unreadCount": 3,
          "nextCursor": "opaque-cursor-1",
          "hasMore": true
        }
        """.data(using: .utf8)!

        for decoder in [MettageJSON.makeDecoder(), JSONDecoder()] {
            let response = try decoder.decode(CommentInboxResponseDTO.self, from: json)
            XCTAssertEqual(response.data.count, 2)
            XCTAssertEqual(response.unreadCount, 3)
            XCTAssertEqual(response.nextCursor, "opaque-cursor-1")
            XCTAssertTrue(response.hasMore)

            let first = response.data[0]
            XCTAssertEqual(first.commentId, "11111111-1111-1111-1111-111111111111")
            XCTAssertEqual(first.postAuthorPetName, "豆包")
            XCTAssertEqual(first.commenterPetName, "年糕")
            XCTAssertEqual(first.postThumbnailUrl, "https://cdn.example.com/posts/thumb.jpg")
            XCTAssertNil(first.commenterPetAvatarUrl)
            XCTAssertFalse(first.isRead)
            XCTAssertEqual(
                first.createdAt,
                ISO8601DateFormatter.parseFlexible("2026-12-30T03:15:00.000Z")
            )

            let second = response.data[1]
            XCTAssertEqual(second.postContentPreview, "")
            XCTAssertEqual(second.postVisibility, "public")
            XCTAssertTrue(second.isRead)
            XCTAssertEqual(
                second.createdAt,
                ISO8601DateFormatter.parseFlexible("2026-12-30T03:10:00Z")
            )
        }
    }

    func testEncodeAndDecodeMarkReadDTOs() throws {
        let encoder = MettageJSON.makeEncoder()
        let decoder = MettageJSON.makeDecoder()

        let byPost = try encoder.encode(MarkCommentInboxReadRequestDTO(postId: "post-1"))
        let byPostDict = try XCTUnwrap(JSONSerialization.jsonObject(with: byPost) as? [String: Any])
        XCTAssertEqual(byPostDict["postId"] as? String, "post-1")
        XCTAssertNil(byPostDict["commentIds"])
        XCTAssertNil(byPostDict["markAll"])

        let byComments = try encoder.encode(MarkCommentInboxReadRequestDTO(commentIds: ["c-1", "c-2"]))
        let byCommentsDict = try XCTUnwrap(JSONSerialization.jsonObject(with: byComments) as? [String: Any])
        XCTAssertEqual(byCommentsDict["commentIds"] as? [String], ["c-1", "c-2"])
        XCTAssertNil(byCommentsDict["postId"])
        XCTAssertNil(byCommentsDict["markAll"])

        let byAll = try encoder.encode(MarkCommentInboxReadRequestDTO(markAll: true))
        let byAllDict = try XCTUnwrap(JSONSerialization.jsonObject(with: byAll) as? [String: Any])
        XCTAssertEqual(byAllDict["markAll"] as? Bool, true)
        XCTAssertNil(byAllDict["postId"])
        XCTAssertNil(byAllDict["commentIds"])

        let responseData = #"{"updatedCount":2,"unreadCount":1}"#.data(using: .utf8)!
        let response = try decoder.decode(MarkCommentInboxReadResponseDTO.self, from: responseData)
        XCTAssertEqual(response.updatedCount, 2)
        XCTAssertEqual(response.unreadCount, 1)
    }

    // MARK: - Pagination & Deduplication

    func testApplyLoadedPageFirstPageAndPaginationDeduplication() {
        let accountA = UUID()
        var state = CommentInboxState(ownerAccountId: accountA)

        let item1 = makeItem(commentId: "c-1", postId: "p-1", isRead: false)
        let item2 = makeItem(commentId: "c-2", postId: "p-2", isRead: false)
        let page1 = CommentInboxResponseDTO(
            data: [item1, item2, item1],
            unreadCount: 4,
            nextCursor: "cursor-2",
            hasMore: true
        )

        XCTAssertTrue(state.applyLoadedPage(page1, isAppending: false, forAccountId: accountA))
        XCTAssertEqual(state.items.map(\.commentId), ["c-1", "c-2"])
        XCTAssertEqual(state.unreadCount, 4)
        XCTAssertEqual(state.nextCursor, "cursor-2")
        XCTAssertTrue(state.hasMore)

        let item2Duplicate = makeItem(commentId: "C-2", postId: "p-2", isRead: false)
        let item3 = makeItem(commentId: "c-3", postId: "p-3", isRead: true)
        let page2 = CommentInboxResponseDTO(
            data: [item2Duplicate, item3],
            unreadCount: 4,
            nextCursor: nil,
            hasMore: true // No cursor -> hasMore must resolve to false
        )

        XCTAssertTrue(state.applyLoadedPage(page2, isAppending: true, forAccountId: accountA))
        XCTAssertEqual(state.items.map(\.commentId), ["c-1", "c-2", "c-3"])
        XCTAssertNil(state.nextCursor)
        XCTAssertFalse(state.hasMore)

        // Fresh pull-to-refresh overwrites old list
        let refreshPage = CommentInboxResponseDTO(
            data: [item3],
            unreadCount: 0,
            nextCursor: nil,
            hasMore: false
        )
        XCTAssertTrue(state.applyLoadedPage(refreshPage, isAppending: false, forAccountId: accountA))
        XCTAssertEqual(state.items.map(\.commentId), ["c-3"])
        XCTAssertEqual(state.unreadCount, 0)
    }

    // MARK: - Marking Read (postId, commentIds, markAll, reconcile)

    func testMarkReadLocallyByPostIdCommentIdsAndMarkAll() {
        let accountA = UUID()
        var state = CommentInboxState(ownerAccountId: accountA)
        let postA = UUID().uuidString.lowercased()
        let postB = UUID().uuidString.lowercased()

        let c1 = makeItem(commentId: "c-1", postId: postA, isRead: false)
        let c2 = makeItem(commentId: "c-2", postId: postA, isRead: false)
        let c3 = makeItem(commentId: "c-3", postId: postB, isRead: false)
        let c4 = makeItem(commentId: "c-4", postId: postB, isRead: false)

        state.applyLoadedPage(
            CommentInboxResponseDTO(data: [c1, c2, c3, c4], unreadCount: 5, nextCursor: nil, hasMore: false),
            isAppending: false,
            forAccountId: accountA
        )

        // Mark by postId (uppercase UUID string matches lowercase DTO postId)
        let markedForPostA = state.markReadLocally(postId: postA.uppercased())
        XCTAssertEqual(markedForPostA, ["c-1", "c-2"])
        XCTAssertEqual(state.unreadCount, 3)
        XCTAssertTrue(state.items[0].isRead)
        XCTAssertTrue(state.items[1].isRead)
        XCTAssertFalse(state.items[2].isRead)

        // Re-marking the same postId does not double-decrement
        XCTAssertTrue(state.markReadLocally(postId: postA).isEmpty)
        XCTAssertEqual(state.unreadCount, 3)

        // Mark specific commentIds
        let newlyMarked = state.markReadLocally(commentIds: ["C-3", "c-1"])
        XCTAssertEqual(newlyMarked, 1)
        XCTAssertEqual(state.unreadCount, 2)
        XCTAssertTrue(state.items[2].isRead)
        XCTAssertFalse(state.items[3].isRead)

        // Reconcile authoritative server unread count (and ignore mismatched account)
        let otherAccount = UUID()
        state.reconcileServerUnreadCount(99, forAccountId: otherAccount)
        XCTAssertEqual(state.unreadCount, 2)
        state.reconcileServerUnreadCount(1, forAccountId: accountA)
        XCTAssertEqual(state.unreadCount, 1)

        // Mark all read
        let previousUnread = state.markAllReadLocally()
        XCTAssertEqual(previousUnread, 1)
        XCTAssertEqual(state.unreadCount, 0)
        XCTAssertTrue(state.items.allSatisfy(\.isRead))
    }

    // MARK: - Account Switch & Logout Isolation

    func testAccountSwitchAndSignOutImmediatelyClearResidualPreviews() {
        let accountA = UUID()
        let accountB = UUID()
        var state = CommentInboxState(ownerAccountId: accountA)

        let sensitiveItem = makeItem(
            commentId: "secret-c1",
            postId: "secret-p1",
            preview: "私密日记预览：豆包今天去了医院",
            commentContent: "辛苦啦！",
            isRead: false
        )
        state.applyLoadedPage(
            CommentInboxResponseDTO(data: [sensitiveItem], unreadCount: 2, nextCursor: "cur-a", hasMore: true),
            isAppending: false,
            forAccountId: accountA
        )
        XCTAssertEqual(state.items.count, 1)
        XCTAssertEqual(state.unreadCount, 2)

        // Switching to Account B immediately clears all Account A previews & cursor
        state.resetForAccountChange(to: accountB)
        XCTAssertEqual(state.ownerAccountId, accountB)
        XCTAssertTrue(state.items.isEmpty)
        XCTAssertEqual(state.unreadCount, 0)
        XCTAssertNil(state.nextCursor)
        XCTAssertFalse(state.hasMore)
        XCTAssertNil(state.errorMessage)

        // Late in-flight response for Account A must be rejected
        let staleApplied = state.applyLoadedPage(
            CommentInboxResponseDTO(data: [sensitiveItem], unreadCount: 2, nextCursor: nil, hasMore: false),
            isAppending: false,
            forAccountId: accountA
        )
        XCTAssertFalse(staleApplied)
        XCTAssertTrue(state.items.isEmpty)
        XCTAssertEqual(state.unreadCount, 0)

        // Load Account B data, then sign out -> cleared immediately
        let accountBItem = makeItem(commentId: "b-c1", postId: "b-p1", preview: "B 的帖子", isRead: false)
        XCTAssertTrue(
            state.applyLoadedPage(
                CommentInboxResponseDTO(data: [accountBItem], unreadCount: 1, nextCursor: nil, hasMore: false),
                isAppending: false,
                forAccountId: accountB
            )
        )
        XCTAssertEqual(state.items.count, 1)

        state.resetForAccountChange(to: nil)
        XCTAssertNil(state.ownerAccountId)
        XCTAssertTrue(state.items.isEmpty)
        XCTAssertEqual(state.unreadCount, 0)
        XCTAssertNil(state.nextCursor)
        XCTAssertFalse(state.hasMore)
    }

    // MARK: - Offline / Guest / Inaccessible Post Guards

    func testOfflineAndGuestModesNeverFabricateFakeComments() {
        var guestState = CommentInboxState(ownerAccountId: nil)
        XCTAssertFalse(guestState.canLoad(isLoggedIn: false, hasRemoteRepository: true))
        XCTAssertFalse(guestState.beginLoading(isAppending: false))

        let item = makeItem(commentId: "c-guest", postId: "p-guest", isRead: false)
        let applied = guestState.applyLoadedPage(
            CommentInboxResponseDTO(data: [item], unreadCount: 1, nextCursor: nil, hasMore: false),
            isAppending: false
        )
        XCTAssertFalse(applied)
        XCTAssertTrue(guestState.items.isEmpty)
        XCTAssertEqual(guestState.unreadCount, 0)

        // Logged-in user with local-only repository cannot load remote inbox
        let accountA = UUID()
        var offlineState = CommentInboxState(ownerAccountId: accountA)
        XCTAssertFalse(offlineState.canLoad(isLoggedIn: true, hasRemoteRepository: false))
        XCTAssertTrue(offlineState.canLoad(isLoggedIn: true, hasRemoteRepository: true))

        // Network failure keeps list empty (zero demo rows) and records error message
        XCTAssertTrue(offlineState.beginLoading(isAppending: false))
        offlineState.applyFailure("当前无网络连接，请检查网络设置", isAppending: false, forAccountId: accountA)
        XCTAssertFalse(offlineState.isLoading)
        XCTAssertEqual(offlineState.errorMessage, "当前无网络连接，请检查网络设置")
        XCTAssertTrue(offlineState.items.isEmpty)
        XCTAssertEqual(offlineState.unreadCount, 0)
    }

    func testRemoveItemsForInaccessiblePostPurgesPreviewsAndAdjustsUnreadCount() {
        let accountA = UUID()
        var state = CommentInboxState(ownerAccountId: accountA)
        let blockedPostId = UUID().uuidString.lowercased()
        let okPostId = UUID().uuidString.lowercased()

        let c1 = makeItem(commentId: "c-1", postId: blockedPostId, preview: "已私密敏感预览", isRead: false)
        let c2 = makeItem(commentId: "c-2", postId: blockedPostId, preview: "已私密敏感预览", isRead: true)
        let c3 = makeItem(commentId: "c-3", postId: okPostId, preview: "正常公开帖子", isRead: false)

        state.applyLoadedPage(
            CommentInboxResponseDTO(data: [c1, c2, c3], unreadCount: 2, nextCursor: nil, hasMore: false),
            isAppending: false,
            forAccountId: accountA
        )

        let removed = state.removeItems(forPostId: blockedPostId.uppercased())
        XCTAssertEqual(removed, 2)
        XCTAssertEqual(state.items.map(\.commentId), ["c-3"])
        XCTAssertEqual(state.unreadCount, 1)
    }

    func testStaleInFlightResponseCannotRestoreRevokedPreviewsOrUnreadCount() {
        let accountA = UUID()
        var state = CommentInboxState(ownerAccountId: accountA)
        let deletedPostId = UUID().uuidString.lowercased()

        // Start GET #1
        XCTAssertTrue(state.beginLoading(isAppending: false))
        let staleGeneration = state.requestGeneration

        // User deletes post or blocks commenter -> invalidates GET #1 and starts GET #2
        state.invalidateInFlight()
        XCTAssertTrue(state.beginLoading(isAppending: false))
        let freshGeneration = state.requestGeneration
        XCTAssertNotEqual(staleGeneration, freshGeneration)

        // GET #2 completes first with empty inbox
        XCTAssertTrue(
            state.applyLoadedPage(
                CommentInboxResponseDTO(data: [], unreadCount: 0, nextCursor: nil, hasMore: false),
                isAppending: false,
                forAccountId: accountA,
                generation: freshGeneration
            )
        )
        XCTAssertTrue(state.items.isEmpty)
        XCTAssertEqual(state.unreadCount, 0)

        // Delayed GET #1 returns old revoked comment -> must be rejected
        let revokedItem = makeItem(commentId: "revoked-c1", postId: deletedPostId, preview: "已删除私密帖", isRead: false)
        XCTAssertFalse(
            state.applyLoadedPage(
                CommentInboxResponseDTO(data: [revokedItem], unreadCount: 1, nextCursor: nil, hasMore: false),
                isAppending: false,
                forAccountId: accountA,
                generation: staleGeneration
            )
        )
        XCTAssertTrue(state.items.isEmpty)
        XCTAssertEqual(state.unreadCount, 0)

        // Stale unread reconciliation is also ignored
        state.reconcileServerUnreadCount(5, forAccountId: accountA, generation: staleGeneration)
        XCTAssertEqual(state.unreadCount, 0)
    }

    func testRemoveItemsWhereBlockedCommenterPurgesImmediately() {
        let accountA = UUID()
        var state = CommentInboxState(ownerAccountId: accountA)

        let blockedItem = makeItem(commentId: "c-blk", postId: "p-1", isRead: false)
        let okItem = makeItem(commentId: "c-ok", postId: "p-1", isRead: false)
        state.applyLoadedPage(
            CommentInboxResponseDTO(data: [blockedItem, okItem], unreadCount: 2, nextCursor: nil, hasMore: false),
            isAppending: false,
            forAccountId: accountA
        )

        let removed = state.removeItems { $0.commentId == "c-blk" }
        XCTAssertEqual(removed, 1)
        XCTAssertEqual(state.items.map(\.commentId), ["c-ok"])
        XCTAssertEqual(state.unreadCount, 1)
    }

    func testPurgeCachedItemsAndInvalidateBlocksUncachedBlockedCommenterAndStaleGET() {
        let accountA = UUID()
        var state = CommentInboxState(ownerAccountId: accountA)
        XCTAssertTrue(state.beginLoading(isAppending: false))
        let oldGen = state.requestGeneration

        let item = makeItem(commentId: "c-uncached-blk", postId: "p-1", isRead: false)
        XCTAssertTrue(
            state.applyLoadedPage(
                CommentInboxResponseDTO(data: [item], unreadCount: 1, nextCursor: nil, hasMore: false),
                isAppending: false,
                forAccountId: accountA,
                generation: oldGen
            )
        )
        XCTAssertEqual(state.items.count, 1)

        // Block/delete mutation fires even when commenter pet isn't cached locally
        state.purgeCachedItemsAndInvalidate()
        XCTAssertEqual(state.ownerAccountId, accountA)
        XCTAssertTrue(state.items.isEmpty)
        XCTAssertEqual(state.unreadCount, 0)

        // Earlier in-flight response cannot resurrect purged preview
        XCTAssertFalse(
            state.applyLoadedPage(
                CommentInboxResponseDTO(data: [item], unreadCount: 1, nextCursor: nil, hasMore: false),
                isAppending: false,
                forAccountId: accountA,
                generation: oldGen
            )
        )
        XCTAssertTrue(state.items.isEmpty)
    }
}
