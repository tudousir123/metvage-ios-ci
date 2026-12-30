import Foundation
import XCTest
@testable import Mettage

final class FamilyCoEditAlbumTests: XCTestCase {
    private let baseNow = Date(timeIntervalSince1970: 1_798_611_300) // 2026-12-30T06:15:00Z

    private func makeInvite(
        id: String = UUID().uuidString.lowercased(),
        petId: String = UUID().uuidString.lowercased(),
        petName: String = "豆包",
        ownerUserId: Int = 1,
        ownerDisplayName: String = "林小满",
        memberUserId: Int = 2,
        memberDisplayName: String = "妈妈",
        memberHandle: String? = "@family",
        role: FamilyMemberRole = .familyContributor,
        status: FamilyInviteStatus = .pending,
        canPublishPublicly: Bool = false,
        invitedAt: Date? = nil,
        expiresAt: Date? = nil,
        respondedAt: Date? = nil,
        revokedAt: Date? = nil
    ) -> FamilyMemberInviteDto {
        let invited = invitedAt ?? baseNow
        let expires = expiresAt ?? invited.addingTimeInterval(7 * 24 * 3600)
        return FamilyMemberInviteDto(
            id: id,
            petId: petId,
            petName: petName,
            ownerUserId: ownerUserId,
            ownerDisplayName: ownerDisplayName,
            memberUserId: memberUserId,
            memberDisplayName: memberDisplayName,
            memberHandle: memberHandle,
            role: role,
            status: status,
            canPublishPublicly: canPublishPublicly,
            invitedAt: invited,
            expiresAt: expires,
            respondedAt: respondedAt,
            revokedAt: revokedAt
        )
    }

    private func makeEntry(
        id: String = UUID().uuidString.lowercased(),
        petId: String = UUID().uuidString.lowercased(),
        addedByUserId: Int = 2,
        addedByDisplayName: String = "妈妈",
        isOwnerEntry: Bool = false,
        visibility: String = "private",
        caption: String = "今天午睡晒太阳",
        mediaItems: [PostMediaItem] = [
            PostMediaItem(
                id: "media-1",
                kind: .remoteURL,
                value: "https://cdn.example.com/family/nap.jpg"
            )
        ],
        takenAt: Date? = nil,
        createdAt: Date? = nil,
        updatedAt: Date? = nil
    ) -> FamilyAlbumEntryDto {
        let created = createdAt ?? baseNow
        return FamilyAlbumEntryDto(
            id: id,
            petId: petId,
            addedByUserId: addedByUserId,
            addedByDisplayName: addedByDisplayName,
            isOwnerEntry: isOwnerEntry,
            visibility: visibility,
            caption: caption,
            mediaItems: mediaItems,
            takenAt: takenAt,
            createdAt: created,
            updatedAt: updatedAt ?? created
        )
    }

    // MARK: - 1. DTO Decoding & Encoding (Fractional & Plain ISO-8601)

    func testDecodeFamilyMemberInviteAndListResponsesWithFractionalAndPlainISO8601() throws {
        let json = """
        {
          "data": [
            {
              "id": "11111111-1111-1111-1111-111111111111",
              "petId": "22222222-2222-2222-2222-222222222222",
              "petName": "豆包",
              "ownerUserId": 1,
              "ownerDisplayName": "林小满",
              "memberUserId": 2,
              "memberDisplayName": "妈妈",
              "memberHandle": "@family",
              "role": "family_contributor",
              "status": "pending",
              "canPublishPublicly": false,
              "invitedAt": "2026-12-30T06:15:00.123Z",
              "expiresAt": "2027-01-06T06:15:00.000Z",
              "respondedAt": null,
              "revokedAt": null
            },
            {
              "id": "33333333-3333-3333-3333-333333333333",
              "petId": "22222222-2222-2222-2222-222222222222",
              "petName": "豆包",
              "ownerUserId": 1,
              "ownerDisplayName": "林小满",
              "memberUserId": 3,
              "memberDisplayName": "爸爸",
              "memberHandle": null,
              "role": "family_contributor",
              "status": "accepted",
              "canPublishPublicly": true,
              "invitedAt": "2026-12-20T08:00:00Z",
              "expiresAt": "2026-12-27T08:00:00Z",
              "respondedAt": "2026-12-21T09:30:00Z",
              "revokedAt": null
            }
          ],
          "activeContributorCount": 1,
          "pendingInviteCount": 1
        }
        """.data(using: .utf8)!

        for decoder in [MettageJSON.makeDecoder(), JSONDecoder()] {
            let response = try decoder.decode(FamilyMembersListResponseDto.self, from: json)
            XCTAssertEqual(response.data.count, 2)
            XCTAssertEqual(response.activeContributorCount, 1)
            XCTAssertEqual(response.pendingInviteCount, 1)

            let first = response.data[0]
            XCTAssertEqual(first.inviteUUID, UUID(uuidString: "11111111-1111-1111-1111-111111111111"))
            XCTAssertEqual(first.petUUID, UUID(uuidString: "22222222-2222-2222-2222-222222222222"))
            XCTAssertEqual(first.ownerAccountUUID, RemoteIDMapper.userUUID(from: 1))
            XCTAssertEqual(first.memberAccountUUID, RemoteIDMapper.userUUID(from: 2))
            XCTAssertEqual(first.role, .familyContributor)
            XCTAssertEqual(first.status, .pending)
            XCTAssertFalse(first.canPublishPublicly)
            XCTAssertEqual(first.invitedAt, ISO8601DateFormatter.parseFlexible("2026-12-30T06:15:00.123Z"))
            XCTAssertEqual(first.expiresAt, ISO8601DateFormatter.parseFlexible("2027-01-06T06:15:00.000Z"))
            XCTAssertNil(first.respondedAt)
            XCTAssertNil(first.revokedAt)
            XCTAssertFalse(first.isExpired(at: first.invitedAt))
            XCTAssertTrue(first.isExpired(at: first.expiresAt))

            // Even if payload erroneously includes canPublishPublicly: true for a contributor,
            // DTO hard-clamps contributor public publishing to false.
            let second = response.data[1]
            XCTAssertEqual(second.status, .accepted)
            XCTAssertFalse(second.canPublishPublicly)
            XCTAssertEqual(second.invitedAt, ISO8601DateFormatter.parseFlexible("2026-12-20T08:00:00Z"))
            XCTAssertEqual(second.respondedAt, ISO8601DateFormatter.parseFlexible("2026-12-21T09:30:00Z"))
        }
    }

    func testDecodeEntriesAndEncodeRequestsForcePrivateVisibility() throws {
        let entriesJSON = """
        {
          "data": [
            {
              "id": "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
              "petId": "22222222-2222-2222-2222-222222222222",
              "addedByUserId": 2,
              "addedByDisplayName": "妈妈",
              "isOwnerEntry": false,
              "visibility": "private",
              "caption": "今天午睡晒太阳",
              "mediaItems": [
                { "id": "m-1", "kind": "remoteUrl", "value": "https://cdn.example.com/1.jpg" },
                { "id": "m-2", "kind": "remoteURL", "value": "https://cdn.example.com/2.jpg" }
              ],
              "takenAt": "2026-12-30T05:00:00.000Z",
              "createdAt": "2026-12-30T06:20:00.000Z",
              "updatedAt": "2026-12-30T06:20:00Z"
            }
          ],
          "contributorEntryCount": 3,
          "viewerRole": "family_contributor",
          "canPublishPublicly": false,
          "nextCursor": "cursor-next",
          "hasMore": true
        }
        """.data(using: .utf8)!

        for decoder in [MettageJSON.makeDecoder(), JSONDecoder()] {
            let decoded = try decoder.decode(FamilyAlbumEntriesResponseDto.self, from: entriesJSON)
            XCTAssertEqual(decoded.data.count, 1)
            XCTAssertEqual(decoded.contributorEntryCount, 3)
            XCTAssertEqual(decoded.viewerRole, .familyContributor)
            XCTAssertFalse(decoded.canPublishPublicly)
            XCTAssertEqual(decoded.nextCursor, "cursor-next")
            XCTAssertTrue(decoded.hasMore)

            let entry = decoded.data[0]
            XCTAssertEqual(entry.mediaItems.count, 2)
            XCTAssertEqual(entry.mediaItems[0].kind, .remoteURL)
            XCTAssertEqual(entry.mediaItems[1].kind, .remoteURL)
            XCTAssertEqual(entry.takenAt, ISO8601DateFormatter.parseFlexible("2026-12-30T05:00:00.000Z"))
            XCTAssertEqual(entry.updatedAt, ISO8601DateFormatter.parseFlexible("2026-12-30T06:20:00Z"))
        }

        let encoder = MettageJSON.makeEncoder()
        let createBody = CreateFamilyAlbumEntryRequestDto(
            caption: "  家庭日常  ",
            mediaItems: [PostMediaItem(id: "m-1", kind: .remoteURL, value: "https://cdn.example.com/1.jpg")],
            takenAt: baseNow
        )
        let createData = try encoder.encode(createBody)
        let createDict = try XCTUnwrap(JSONSerialization.jsonObject(with: createData) as? [String: Any])
        XCTAssertEqual(createDict["caption"] as? String, "家庭日常")
        XCTAssertEqual(createDict["visibility"] as? String, "private")
        XCTAssertNotNil(createDict["takenAt"] as? String)

        let updateBody = UpdateFamilyAlbumEntryRequestDto(caption: " 新说明 ")
        let updateData = try encoder.encode(updateBody)
        let updateDict = try XCTUnwrap(JSONSerialization.jsonObject(with: updateData) as? [String: Any])
        XCTAssertEqual(updateDict["caption"] as? String, "新说明")
        XCTAssertEqual(updateDict["visibility"] as? String, "private")

        let inviteReq = try encoder.encode(CreateFamilyInviteRequestDto(memberIdentifier: "  @family  "))
        let inviteDict = try XCTUnwrap(JSONSerialization.jsonObject(with: inviteReq) as? [String: Any])
        XCTAssertEqual(inviteDict["memberIdentifier"] as? String, "@family")

        let respondReq = try encoder.encode(RespondFamilyInviteRequestDto(action: .accept))
        let respondDict = try XCTUnwrap(JSONSerialization.jsonObject(with: respondReq) as? [String: Any])
        XCTAssertEqual(respondDict["action"] as? String, "accept")
    }

    // MARK: - 2. Policy: Invite Creation (Owner-Only, No Self-Invite, Block Guard)

    func testPolicyCreateInvitePreventsSelfInviteNonOwnerAndBlockedUser() {
        XCTAssertTrue(
            FamilyCoEditPolicy.canCreateInvite(
                actorUserId: 1,
                ownerUserId: 1,
                targetUserId: 2,
                isBlocked: false
            )
        )
        // Cannot invite self
        XCTAssertFalse(
            FamilyCoEditPolicy.canCreateInvite(
                actorUserId: 1,
                ownerUserId: 1,
                targetUserId: 1,
                isBlocked: false
            )
        )
        // Non-owner cannot invite
        XCTAssertFalse(
            FamilyCoEditPolicy.canCreateInvite(
                actorUserId: 2,
                ownerUserId: 1,
                targetUserId: 3,
                isBlocked: false
            )
        )
        // Blocked pair cannot invite
        XCTAssertFalse(
            FamilyCoEditPolicy.canCreateInvite(
                actorUserId: 1,
                ownerUserId: 1,
                targetUserId: 2,
                isBlocked: true
            )
        )
    }

    // MARK: - 3. Policy: Respond Invite (Accept/Decline, Expiry, Status, Invitee, Block)

    func testPolicyRespondInviteEnforcesInviteeStatusExpiryAndBlock() {
        let pendingInvite = makeInvite(
            ownerUserId: 1,
            memberUserId: 2,
            status: .pending,
            invitedAt: baseNow,
            expiresAt: baseNow.addingTimeInterval(3600)
        )

        // Valid invitee can accept or decline before expiry
        XCTAssertTrue(
            FamilyCoEditPolicy.canRespondInvite(
                invite: pendingInvite,
                actorUserId: 2,
                action: "accept",
                now: baseNow.addingTimeInterval(60),
                isBlocked: false
            )
        )
        XCTAssertTrue(
            FamilyCoEditPolicy.canRespondInvite(
                invite: pendingInvite,
                actorUserId: 2,
                action: "decline",
                now: baseNow.addingTimeInterval(60),
                isBlocked: false
            )
        )

        // Expired invite (expiresAt <= now) cannot be accepted
        XCTAssertFalse(
            FamilyCoEditPolicy.canRespondInvite(
                invite: pendingInvite,
                actorUserId: 2,
                action: "accept",
                now: pendingInvite.expiresAt,
                isBlocked: false
            )
        )
        XCTAssertFalse(
            FamilyCoEditPolicy.canRespondInvite(
                invite: pendingInvite,
                actorUserId: 2,
                action: "accept",
                now: pendingInvite.expiresAt.addingTimeInterval(1),
                isBlocked: false
            )
        )

        // Non-invitee (including pet owner) cannot respond
        XCTAssertFalse(
            FamilyCoEditPolicy.canRespondInvite(
                invite: pendingInvite,
                actorUserId: 1,
                action: "accept",
                now: baseNow,
                isBlocked: false
            )
        )

        // Blocked user cannot respond
        XCTAssertFalse(
            FamilyCoEditPolicy.canRespondInvite(
                invite: pendingInvite,
                actorUserId: 2,
                action: "accept",
                now: baseNow,
                isBlocked: true
            )
        )

        // Non-pending status cannot be responded to again
        for terminalStatus in [FamilyInviteStatus.accepted, .declined, .revoked] {
            let invite = makeInvite(memberUserId: 2, status: terminalStatus)
            XCTAssertFalse(
                FamilyCoEditPolicy.canRespondInvite(
                    invite: invite,
                    actorUserId: 2,
                    action: "accept",
                    now: baseNow,
                    isBlocked: false
                )
            )
        }

        // Unknown action is rejected
        XCTAssertFalse(
            FamilyCoEditPolicy.canRespondInvite(
                invite: pendingInvite,
                actorUserId: 2,
                action: "publish",
                now: baseNow,
                isBlocked: false
            )
        )
    }

    // MARK: - 4. Policy & Permissions: Strictly Private Co-Edit Submissions

    func testFamilyContributorForcedPrivateAndPublicVisibilityAlwaysRejected() {
        let contributorPerms = FamilyCoEditPermissions.forRole(.familyContributor)
        XCTAssertTrue(contributorPerms.canAddPrivatePhotos)
        XCTAssertTrue(contributorPerms.canEditOwnCaptions)
        XCTAssertFalse(contributorPerms.canPublishPublicly)
        XCTAssertFalse(contributorPerms.canChangeVisibilityToPublic)
        XCTAssertFalse(contributorPerms.canDeleteOwnerPhotos)
        XCTAssertFalse(contributorPerms.canManageMembers)

        // Even attempting to initialize contributor permissions with elevated flags stays locked down
        let clampedPerms = FamilyCoEditPermissions(
            role: .familyContributor,
            canPublishPublicly: true,
            canChangeVisibilityToPublic: true,
            canDeleteOwnerPhotos: true,
            canManageMembers: true
        )
        XCTAssertFalse(clampedPerms.canPublishPublicly)
        XCTAssertFalse(clampedPerms.canChangeVisibilityToPublic)
        XCTAssertFalse(clampedPerms.canDeleteOwnerPhotos)
        XCTAssertFalse(clampedPerms.canManageMembers)

        let ownerPerms = FamilyCoEditPermissions.forRole(.owner)
        XCTAssertTrue(ownerPerms.canManageMembers)
        XCTAssertFalse(ownerPerms.canPublishPublicly)
        XCTAssertFalse(ownerPerms.canChangeVisibilityToPublic)

        // Submit policy allows only "private" and rejects "public", empty, revoked, or blocked
        XCTAssertTrue(
            FamilyCoEditPolicy.canSubmitEntry(
                role: .familyContributor,
                requestedVisibilityRaw: "private",
                isRevoked: false,
                isBlocked: false
            )
        )
        XCTAssertFalse(
            FamilyCoEditPolicy.canSubmitEntry(
                role: .familyContributor,
                requestedVisibilityRaw: "public",
                isRevoked: false,
                isBlocked: false
            )
        )
        XCTAssertFalse(
            FamilyCoEditPolicy.canSubmitEntry(
                role: .owner,
                requestedVisibilityRaw: "public",
                isRevoked: false,
                isBlocked: false
            )
        )
        XCTAssertFalse(
            FamilyCoEditPolicy.canSubmitEntry(
                role: .familyContributor,
                requestedVisibilityRaw: "private",
                isRevoked: true,
                isBlocked: false
            )
        )
        XCTAssertFalse(
            FamilyCoEditPolicy.canSubmitEntry(
                role: .familyContributor,
                requestedVisibilityRaw: "private",
                isRevoked: false,
                isBlocked: true
            )
        )
    }

    // MARK: - 5. Policy: Entry Edit & Delete Boundaries

    func testContributorCannotEditOrDeleteOwnerEntryWhileOwnerCanDeleteAnyEntry() {
        let ownerId = 1
        let contributorA = 2
        let contributorB = 3

        // Edit: only own entry, and never after revocation/block
        XCTAssertTrue(
            FamilyCoEditPolicy.canEditEntry(
                entryAuthorUserId: contributorA,
                actorUserId: contributorA,
                isRevoked: false,
                isBlocked: false
            )
        )
        XCTAssertFalse(
            FamilyCoEditPolicy.canEditEntry(
                entryAuthorUserId: ownerId,
                actorUserId: contributorA,
                isRevoked: false,
                isBlocked: false
            )
        )
        XCTAssertFalse(
            FamilyCoEditPolicy.canEditEntry(
                entryAuthorUserId: contributorA,
                actorUserId: ownerId,
                isRevoked: false,
                isBlocked: false
            )
        )
        XCTAssertFalse(
            FamilyCoEditPolicy.canEditEntry(
                entryAuthorUserId: contributorA,
                actorUserId: contributorA,
                isRevoked: true,
                isBlocked: false
            )
        )

        // Delete: contributor can delete only their own, NOT owner's or another member's
        XCTAssertTrue(
            FamilyCoEditPolicy.canDeleteEntry(
                entryAuthorUserId: contributorA,
                ownerUserId: ownerId,
                actorUserId: contributorA,
                isRevoked: false,
                isBlocked: false
            )
        )
        XCTAssertFalse(
            FamilyCoEditPolicy.canDeleteEntry(
                entryAuthorUserId: ownerId,
                ownerUserId: ownerId,
                actorUserId: contributorA,
                isRevoked: false,
                isBlocked: false
            )
        )
        XCTAssertFalse(
            FamilyCoEditPolicy.canDeleteEntry(
                entryAuthorUserId: contributorB,
                ownerUserId: ownerId,
                actorUserId: contributorA,
                isRevoked: false,
                isBlocked: false
            )
        )

        // Owner can delete both their own and any contributor's entry
        XCTAssertTrue(
            FamilyCoEditPolicy.canDeleteEntry(
                entryAuthorUserId: ownerId,
                ownerUserId: ownerId,
                actorUserId: ownerId,
                isRevoked: false,
                isBlocked: false
            )
        )
        XCTAssertTrue(
            FamilyCoEditPolicy.canDeleteEntry(
                entryAuthorUserId: contributorA,
                ownerUserId: ownerId,
                actorUserId: ownerId,
                isRevoked: false,
                isBlocked: false
            )
        )
    }

    // MARK: - 6. Revocation Immediately Updates Counts & Clears Revoked Viewer Previews

    func testRevocationUpdatesOwnerCountsAndPurgesRevokedViewerPrivateEntries() throws {
        let petId = UUID()
        let ownerAccount = RemoteIDMapper.userUUID(from: 1)
        let memberAccount = RemoteIDMapper.userUUID(from: 2)

        // Owner view: revoking member #2 updates status, counts, and bumps requestGeneration
        var ownerState = FamilyCoEditAlbumState(ownerAccountId: ownerAccount, petId: petId)
        let ownerGen = try XCTUnwrap(ownerState.beginLoading())
        let activeInvite = makeInvite(
            id: "inv-active",
            petId: petId.uuidString.lowercased(),
            ownerUserId: 1,
            memberUserId: 2,
            status: .accepted
        )
        let pendingInvite = makeInvite(
            id: "inv-pending",
            petId: petId.uuidString.lowercased(),
            ownerUserId: 1,
            memberUserId: 3,
            status: .pending,
            invitedAt: baseNow,
            expiresAt: baseNow.addingTimeInterval(3600)
        )
        XCTAssertTrue(
            ownerState.applyMembers(
                FamilyMembersListResponseDto(
                    data: [activeInvite, pendingInvite],
                    activeContributorCount: 1,
                    pendingInviteCount: 1
                ),
                forAccountId: ownerAccount,
                petId: petId,
                generation: ownerGen
            )
        )
        XCTAssertEqual(ownerState.activeContributorCount, 1)
        XCTAssertEqual(ownerState.pendingInviteCount, 1)

        ownerState.applyRevokedMember(memberUserId: 2, now: baseNow)
        XCTAssertEqual(ownerState.members.first(where: { $0.memberUserId == 2 })?.status, .revoked)
        XCTAssertEqual(ownerState.activeContributorCount, 0)
        XCTAssertEqual(ownerState.pendingInviteCount, 1)
        XCTAssertGreaterThan(ownerState.requestGeneration, ownerGen)

        // Revoked contributor view: private entries are purged immediately on revocation
        var memberState = FamilyCoEditAlbumState(ownerAccountId: memberAccount, petId: petId)
        let memberGen = try XCTUnwrap(memberState.beginLoading())
        let privateEntry = makeEntry(
            id: "entry-secret",
            petId: petId.uuidString.lowercased(),
            addedByUserId: 1,
            isOwnerEntry: true,
            caption: "私密家庭合照"
        )
        XCTAssertTrue(
            memberState.applyEntries(
                FamilyAlbumEntriesResponseDto(
                    data: [privateEntry],
                    contributorEntryCount: 0,
                    viewerRole: .familyContributor,
                    canPublishPublicly: false,
                    nextCursor: "c-1",
                    hasMore: true
                ),
                isAppending: false,
                forAccountId: memberAccount,
                petId: petId,
                generation: memberGen
            )
        )
        XCTAssertEqual(memberState.entries.count, 1)
        XCTAssertEqual(memberState.viewerRole, .familyContributor)

        // Revoking member #2 while viewing as member #2 purges all cached private previews
        memberState.applyRevokedMember(memberUserId: 2, now: baseNow)
        XCTAssertTrue(memberState.entries.isEmpty)
        XCTAssertNil(memberState.viewerRole)
        XCTAssertNil(memberState.nextCursor)
        XCTAssertFalse(memberState.hasMore)
        XCTAssertFalse(memberState.canPublishPublicly)

        // Delayed response from before revocation cannot resurrect purged private entries
        XCTAssertFalse(
            memberState.applyEntries(
                FamilyAlbumEntriesResponseDto(
                    data: [privateEntry],
                    contributorEntryCount: 1,
                    viewerRole: .familyContributor,
                    canPublishPublicly: false,
                    nextCursor: nil,
                    hasMore: false
                ),
                isAppending: false,
                forAccountId: memberAccount,
                petId: petId,
                generation: memberGen
            )
        )
        XCTAssertTrue(memberState.entries.isEmpty)
    }

    // MARK: - 7. Account Switch & Sign-Out Isolation

    func testAccountSwitchAndSignOutImmediatelyClearCachesAndRejectStaleResponses() throws {
        let accountA = RemoteIDMapper.userUUID(from: 1)
        let accountB = RemoteIDMapper.userUUID(from: 2)
        let petA = UUID()

        var state = FamilyCoEditAlbumState(ownerAccountId: accountA, petId: petA)
        let genA = try XCTUnwrap(state.beginLoading())
        let secretEntry = makeEntry(id: "e-a", petId: petA.uuidString.lowercased(), caption: "A 的私密相册")
        let inviteA = makeInvite(id: "i-a", petId: petA.uuidString.lowercased(), ownerUserId: 1, memberUserId: 2)

        XCTAssertTrue(
            state.applyMembers(
                FamilyMembersListResponseDto(data: [inviteA], activeContributorCount: 0, pendingInviteCount: 1),
                forAccountId: accountA,
                petId: petA,
                generation: genA
            )
        )
        XCTAssertTrue(
            state.applyIncomingInvites(
                IncomingFamilyInvitesResponseDto(data: [inviteA], pendingCount: 1),
                forAccountId: accountA,
                generation: genA
            )
        )
        XCTAssertTrue(
            state.applyEntries(
                FamilyAlbumEntriesResponseDto(
                    data: [secretEntry],
                    contributorEntryCount: 1,
                    viewerRole: .owner,
                    canPublishPublicly: false,
                    nextCursor: "cur-a",
                    hasMore: true
                ),
                forAccountId: accountA,
                petId: petA,
                generation: genA
            )
        )

        // Switch to Account B -> all Account A caches cleared immediately
        state.resetForAccountChange(to: accountB)
        XCTAssertEqual(state.ownerAccountId, accountB)
        XCTAssertNil(state.petId)
        XCTAssertTrue(state.members.isEmpty)
        XCTAssertTrue(state.incomingInvites.isEmpty)
        XCTAssertTrue(state.entries.isEmpty)
        XCTAssertEqual(state.activeContributorCount, 0)
        XCTAssertEqual(state.pendingInviteCount, 0)
        XCTAssertEqual(state.contributorEntryCount, 0)
        XCTAssertNil(state.nextCursor)
        XCTAssertFalse(state.hasMore)

        // Late responses from Account A are rejected
        XCTAssertFalse(
            state.applyEntries(
                FamilyAlbumEntriesResponseDto(data: [secretEntry], contributorEntryCount: 1, viewerRole: .owner),
                forAccountId: accountA,
                petId: petA,
                generation: genA
            )
        )
        XCTAssertFalse(
            state.applyIncomingInvites(
                IncomingFamilyInvitesResponseDto(data: [inviteA], pendingCount: 1),
                forAccountId: accountA,
                generation: genA
            )
        )
        XCTAssertTrue(state.entries.isEmpty)
        XCTAssertTrue(state.incomingInvites.isEmpty)

        // Sign out clears everything and prevents further loads
        state.resetForAccountChange(to: nil)
        XCTAssertNil(state.ownerAccountId)
        XCTAssertNil(state.beginLoading())
    }

    // MARK: - 8. Pet Switch Isolation

    func testPetSwitchClearsCachesAndRejectsPreviousPetResponses() throws {
        let accountA = RemoteIDMapper.userUUID(from: 1)
        let petA = UUID()
        let petB = UUID()

        var state = FamilyCoEditAlbumState(ownerAccountId: accountA, petId: petA)
        let genA = try XCTUnwrap(state.beginLoading())
        let entryA = makeEntry(id: "entry-pet-a", petId: petA.uuidString.lowercased(), caption: "豆包私密照片")

        XCTAssertTrue(
            state.applyEntries(
                FamilyAlbumEntriesResponseDto(
                    data: [entryA],
                    contributorEntryCount: 1,
                    viewerRole: .owner,
                    canPublishPublicly: false,
                    nextCursor: nil,
                    hasMore: false
                ),
                forAccountId: accountA,
                petId: petA,
                generation: genA
            )
        )
        XCTAssertEqual(state.entries.count, 1)

        // Switch pet -> immediately clears Pet A cache & bumps generation
        state.resetForPetChange(to: petB)
        XCTAssertEqual(state.ownerAccountId, accountA)
        XCTAssertEqual(state.petId, petB)
        XCTAssertTrue(state.entries.isEmpty)
        XCTAssertTrue(state.members.isEmpty)
        XCTAssertNil(state.viewerRole)
        XCTAssertGreaterThan(state.requestGeneration, genA)

        // Late Pet A response cannot pollute Pet B even if caller passes current generation
        let genB = try XCTUnwrap(state.beginLoading())
        XCTAssertFalse(
            state.applyEntries(
                FamilyAlbumEntriesResponseDto(data: [entryA], contributorEntryCount: 1, viewerRole: .owner),
                forAccountId: accountA,
                petId: petA,
                generation: genB
            )
        )
        XCTAssertTrue(state.entries.isEmpty)
    }

    // MARK: - 9. Monotonic requestGeneration Guard

    func testMonotonicRequestGenerationRejectsDelayedEarlierGET() throws {
        let accountA = RemoteIDMapper.userUUID(from: 1)
        let petId = UUID()
        var state = FamilyCoEditAlbumState(ownerAccountId: accountA, petId: petId)

        let gen1 = try XCTUnwrap(state.beginLoading())
        let gen2 = try XCTUnwrap(state.beginLoading())
        XCTAssertGreaterThan(gen2, gen1)

        let freshEntry = makeEntry(id: "fresh-entry", petId: petId.uuidString.lowercased(), caption: "最新")
        let staleEntry = makeEntry(id: "stale-entry", petId: petId.uuidString.lowercased(), caption: "迟到旧数据")

        XCTAssertTrue(
            state.applyEntries(
                FamilyAlbumEntriesResponseDto(data: [freshEntry], contributorEntryCount: 1, viewerRole: .owner),
                forAccountId: accountA,
                petId: petId,
                generation: gen2
            )
        )
        XCTAssertEqual(state.entries.map(\.id), ["fresh-entry"])

        // Delayed gen1 response must be rejected
        XCTAssertFalse(
            state.applyEntries(
                FamilyAlbumEntriesResponseDto(data: [staleEntry], contributorEntryCount: 9, viewerRole: .owner),
                forAccountId: accountA,
                petId: petId,
                generation: gen1
            )
        )
        XCTAssertEqual(state.entries.map(\.id), ["fresh-entry"])
        XCTAssertEqual(state.contributorEntryCount, 1)

        // Delayed gen1 failure must not overwrite current state with stale error
        state.applyFailure("stale network timeout", forAccountId: accountA, petId: petId, generation: gen1)
        XCTAssertNil(state.errorMessage)
    }

    // MARK: - 10. Pagination & Case-Insensitive Deduplication

    func testPaginationAppendingDeduplicatesEntriesAndHandlesCursorNormalization() throws {
        let accountA = RemoteIDMapper.userUUID(from: 1)
        let petId = UUID()
        var state = FamilyCoEditAlbumState(ownerAccountId: accountA, petId: petId)

        let e1 = makeEntry(id: "entry-1", petId: petId.uuidString.lowercased())
        let e2 = makeEntry(id: "entry-2", petId: petId.uuidString.lowercased())
        let gen1 = try XCTUnwrap(state.beginLoading(isAppending: false))

        XCTAssertTrue(
            state.applyEntries(
                FamilyAlbumEntriesResponseDto(
                    data: [e1, e2, e1],
                    contributorEntryCount: 3,
                    viewerRole: .owner,
                    canPublishPublicly: false,
                    nextCursor: "cursor-page-2",
                    hasMore: true
                ),
                isAppending: false,
                forAccountId: accountA,
                petId: petId,
                generation: gen1
            )
        )
        XCTAssertEqual(state.entries.map(\.id), ["entry-1", "entry-2"])
        XCTAssertEqual(state.nextCursor, "cursor-page-2")
        XCTAssertTrue(state.hasMore)

        let e2UpperDuplicate = makeEntry(id: "ENTRY-2", petId: petId.uuidString.lowercased())
        let e3 = makeEntry(id: "entry-3", petId: petId.uuidString.lowercased())
        let gen2 = try XCTUnwrap(state.beginLoading(isAppending: true))
        XCTAssertGreaterThan(gen2, gen1)

        XCTAssertTrue(
            state.applyEntries(
                FamilyAlbumEntriesResponseDto(
                    data: [e2UpperDuplicate, e3],
                    contributorEntryCount: 3,
                    viewerRole: .owner,
                    canPublishPublicly: false,
                    nextCursor: "   ",
                    hasMore: true // Whitespace-only cursor must normalize hasMore -> false
                ),
                isAppending: true,
                forAccountId: accountA,
                petId: petId,
                generation: gen2
            )
        )
        XCTAssertEqual(state.entries.map(\.id), ["entry-1", "entry-2", "entry-3"])
        XCTAssertNil(state.nextCursor)
        XCTAssertFalse(state.hasMore)
        XCTAssertNil(state.beginLoading(isAppending: true))
    }

    // MARK: - 11. Offline & Guest Zero-Fabrication Guard

    func testOfflineAndGuestModeNeverFabricateMembersOrEntries() throws {
        var guestState = FamilyCoEditAlbumState(ownerAccountId: nil, petId: UUID())
        XCTAssertFalse(guestState.canLoad(isLoggedIn: false, hasRemoteRepository: true))
        XCTAssertFalse(guestState.canLoadPetAlbum(isLoggedIn: false, hasRemoteRepository: true))
        XCTAssertNil(guestState.beginLoading())
        XCTAssertTrue(guestState.members.isEmpty)
        XCTAssertTrue(guestState.incomingInvites.isEmpty)
        XCTAssertTrue(guestState.entries.isEmpty)

        let accountA = RemoteIDMapper.userUUID(from: 1)
        let petId = UUID()
        var offlineState = FamilyCoEditAlbumState(ownerAccountId: accountA, petId: petId)
        XCTAssertFalse(offlineState.canLoad(isLoggedIn: true, hasRemoteRepository: false))
        XCTAssertTrue(offlineState.canLoad(isLoggedIn: true, hasRemoteRepository: true))

        // On network failure, state surfaces error without fabricating any mock family data
        let gen = try XCTUnwrap(offlineState.beginLoading())
        offlineState.applyFailure(
            "当前无网络连接，请检查网络设置",
            forAccountId: accountA,
            petId: petId,
            generation: gen
        )
        XCTAssertFalse(offlineState.isLoading)
        XCTAssertEqual(offlineState.errorMessage, "当前无网络连接，请检查网络设置")
        XCTAssertTrue(offlineState.members.isEmpty)
        XCTAssertTrue(offlineState.incomingInvites.isEmpty)
        XCTAssertTrue(offlineState.entries.isEmpty)
        XCTAssertEqual(offlineState.activeContributorCount, 0)
        XCTAssertEqual(offlineState.contributorEntryCount, 0)
    }

    // MARK: - 12. Content Bounds & Local Entry Removal

    func testEntryContentBoundsAndLocalEntryRemovalInvalidatesStaleLoads() throws {
        XCTAssertFalse(FamilyCoEditPolicy.canSubmitEntryContent(caption: "   ", mediaItems: []))
        XCTAssertTrue(FamilyCoEditPolicy.canSubmitEntryContent(caption: "只写说明也可以", mediaItems: []))

        let sixPhotos = (1...6).map { PostMediaItem.remoteURL("https://cdn.example.com/\($0).jpg") }
        let sevenPhotos = (1...7).map { PostMediaItem.remoteURL("https://cdn.example.com/\($0).jpg") }
        XCTAssertTrue(FamilyCoEditPolicy.canSubmitEntryContent(caption: "", mediaItems: sixPhotos))
        XCTAssertFalse(FamilyCoEditPolicy.canSubmitEntryContent(caption: "超限", mediaItems: sevenPhotos))

        let accountA = RemoteIDMapper.userUUID(from: 1)
        let petId = UUID()
        var state = FamilyCoEditAlbumState(ownerAccountId: accountA, petId: petId)
        let gen = try XCTUnwrap(state.beginLoading())
        let contributorEntry = makeEntry(id: "c-entry-1", petId: petId.uuidString.lowercased(), isOwnerEntry: false)

        XCTAssertTrue(
            state.applyEntries(
                FamilyAlbumEntriesResponseDto(data: [contributorEntry], contributorEntryCount: 1, viewerRole: .owner),
                forAccountId: accountA,
                petId: petId,
                generation: gen
            )
        )
        XCTAssertTrue(state.removeEntry(entryId: "C-ENTRY-1"))
        XCTAssertTrue(state.entries.isEmpty)
        XCTAssertEqual(state.contributorEntryCount, 0)
        XCTAssertGreaterThan(state.requestGeneration, gen)
    }
}
