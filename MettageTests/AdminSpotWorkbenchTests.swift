import Foundation
import SwiftData
import XCTest
@testable import Mettage

final class AdminSpotWorkbenchTests: XCTestCase {

    // MARK: - Helpers

    private func makeSpot(
        id: String = "11111111-1111-1111-1111-111111111111",
        name: String = "小院咖啡",
        category: String = "cafe",
        status: String? = "pending",
        verifiedPolicy: SpotVerifiedPolicyDto? = nil,
        verifiedAt: Date? = nil,
        verifiedBy: String? = nil
    ) -> AdminCuratedSpotDto {
        AdminCuratedSpotDto(
            id: id,
            name: name,
            category: category,
            address: "宁波市鄞州区南部商务区",
            city: "Ningbo",
            latitude: 29.8683,
            longitude: 121.5440,
            description: "宠物友好院子",
            source: "community",
            status: status,
            policyTags: ["indoor_ok"],
            verifiedPolicy: verifiedPolicy,
            verifiedAt: verifiedAt,
            verifiedBy: verifiedBy,
            reviewCount: 2,
            averageRating: 4.8,
            createdAt: Date(timeIntervalSince1970: 1_767_000_000)
        )
    }

    // MARK: - 1. UserRoleDto & UserDto Decoding

    func testDecodeUserDtoWithAdminRegularAndLegacyMissingRole() throws {
        let decoder = MettageJSON.makeDecoder()

        let adminJSON = """
        {
          "id": 1,
          "email": "admin@mettage.app",
          "displayName": "Admin",
          "role": { "id": 1, "name": "Admin" }
        }
        """
        let adminUser = try decoder.decode(UserDto.self, from: Data(adminJSON.utf8))
        XCTAssertEqual(adminUser.id, 1)
        XCTAssertEqual(adminUser.role, UserRoleDto(id: 1, name: "Admin"))

        let regularJSON = """
        {
          "id": 42,
          "email": "user@mettage.app",
          "displayName": "Pet Parent",
          "role": { "id": "2", "name": "User" }
        }
        """
        let regularUser = try decoder.decode(UserDto.self, from: Data(regularJSON.utf8))
        XCTAssertEqual(regularUser.role?.id, 2)
        XCTAssertEqual(regularUser.role?.name, "User")

        let legacyJSON = """
        {
          "id": 99,
          "email": "legacy@mettage.app",
          "displayName": "Legacy"
        }
        """
        let legacyUser = try decoder.decode(UserDto.self, from: Data(legacyJSON.utf8))
        XCTAssertNil(legacyUser.role)
    }

    // MARK: - 2. AppSession.isCurrentUserAdmin & Role Isolation

    @MainActor
    func testAppSessionAdminFlagLifecycleAndSignOutReset() throws {
        let schema = Schema([
            UserAccount.self,
            Pet.self,
            Post.self,
            Comment.self,
            LikeRelation.self,
            FollowRelation.self,
        ])
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext
        let localRepo = LocalSwiftDataRepository(context: context)

        let session = AppSession()
        XCTAssertFalse(session.isCurrentUserAdmin)
        let initialRevision = session.roleRevision

        // Updating role while logged out must be rejected and NOT grant admin status
        let adminId = RemoteIDMapper.userUUID(from: 1)
        XCTAssertFalse(session.updateCurrentUserRole(roleId: 1, forAccountId: adminId))
        XCTAssertNil(session.currentUserRoleId)
        XCTAssertNil(session.currentUserRoleAccountId)
        XCTAssertFalse(session.isCurrentUserAdmin)

        // Remote-style admin sign-in binds roleId atomically to account ID
        let adminAccount = UserAccount(id: adminId, displayName: "Admin", handle: "@admin", emailOrPhone: "admin@test.com")
        context.insert(adminAccount)
        session.signIn(account: adminAccount, roleId: 1, repo: localRepo)
        XCTAssertEqual(session.currentUserRoleAccountId, adminId)
        XCTAssertEqual(session.currentUserRoleId, 1)
        XCTAssertTrue(session.isCurrentUserAdmin)
        XCTAssertGreaterThan(session.roleRevision, initialRevision)

        // Signing out must clear roleId, roleAccountId, and increment roleRevision immediately
        let revBeforeSignOut = session.roleRevision
        session.signOut(repo: localRepo)
        XCTAssertNil(session.currentUserId)
        XCTAssertNil(session.currentUserRoleId)
        XCTAssertNil(session.currentUserRoleAccountId)
        XCTAssertFalse(session.isCurrentUserAdmin)
        XCTAssertGreaterThan(session.roleRevision, revBeforeSignOut)

        // Re-sign-in as admin via staged auth role, then switch to another non-admin account -> must clear stale admin role
        session.stageAuthenticatedRole(roleId: 1, forAccountId: adminId)
        XCTAssertFalse(session.isCurrentUserAdmin) // Still logged out before signIn commits
        session.signIn(account: adminAccount, repo: localRepo)
        XCTAssertTrue(session.isCurrentUserAdmin)

        let normalAccount = UserAccount(id: RemoteIDMapper.userUUID(from: 2), displayName: "User", handle: "@user", emailOrPhone: "user@test.com")
        context.insert(normalAccount)
        let revBeforeSwitch = session.roleRevision
        session.signIn(account: normalAccount, repo: localRepo)
        XCTAssertNil(session.currentUserRoleId)
        XCTAssertNil(session.currentUserRoleAccountId)
        XCTAssertFalse(session.isCurrentUserAdmin)
        XCTAssertGreaterThan(session.roleRevision, revBeforeSwitch)

        // Regular roleId == 2 is never admin
        XCTAssertTrue(session.updateCurrentUserRole(roleId: 2, forAccountId: normalAccount.id))
        XCTAssertFalse(session.isCurrentUserAdmin)

        // Attempting to write admin role for another account while signed in as normalAccount must be rejected
        XCTAssertFalse(session.updateCurrentUserRole(roleId: 1, forAccountId: adminId))
        XCTAssertEqual(session.currentUserRoleId, 2)
        XCTAssertEqual(session.currentUserRoleAccountId, normalAccount.id)
        XCTAssertFalse(session.isCurrentUserAdmin)

        // Staging an admin role for account B while account A is still signed in must NOT elevate account A
        session.stageAuthenticatedRole(roleId: 1, forAccountId: adminId)
        XCTAssertEqual(session.currentUserId, normalAccount.id)
        XCTAssertEqual(session.currentUserRoleId, 2)
        XCTAssertEqual(session.currentUserRoleAccountId, normalAccount.id)
        XCTAssertFalse(session.isCurrentUserAdmin)

        // Unrelated UserDto must not overwrite current user's role
        let api = APIClient()
        let remoteRepo = RemoteAPIRepository(context: context, api: api, session: session)
        let otherAdminDto = UserDto(
            id: 1,
            email: "admin@test.com",
            displayName: "Admin",
            handle: "@admin",
            region: nil,
            locale: nil,
            firstName: nil,
            lastName: nil,
            role: UserRoleDto(id: 1, name: "Admin"),
            pets: nil
        )
        XCTAssertFalse(remoteRepo.syncCurrentUserRoleIfMatching(otherAdminDto))
        XCTAssertEqual(session.currentUserRoleId, 2)
        XCTAssertFalse(session.isCurrentUserAdmin)

        // Matching UserDto updates current user's role
        let selfPromotedDto = UserDto(
            id: 2,
            email: "user@test.com",
            displayName: "User",
            handle: "@user",
            region: nil,
            locale: nil,
            firstName: nil,
            lastName: nil,
            role: UserRoleDto(id: 1, name: "Admin"),
            pets: nil
        )
        XCTAssertTrue(remoteRepo.syncCurrentUserRoleIfMatching(selfPromotedDto))
        XCTAssertEqual(session.currentUserRoleId, 1)
        XCTAssertEqual(session.currentUserRoleAccountId, normalAccount.id)
        XCTAssertTrue(session.isCurrentUserAdmin)

        // Explicit clear on 403 revocation increments roleRevision and clears admin state
        let revBeforeRevoke = session.roleRevision
        session.clearCurrentUserRole()
        XCTAssertNil(session.currentUserRoleId)
        XCTAssertNil(session.currentUserRoleAccountId)
        XCTAssertFalse(session.isCurrentUserAdmin)
        XCTAssertGreaterThan(session.roleRevision, revBeforeRevoke)
    }

    @MainActor
    func testLateUsersMeAfterForbiddenRevocationCannotRestoreAdminRole() throws {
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
        let api = APIClient()
        let remoteRepo = RemoteAPIRepository(context: context, api: api, session: session)

        let adminId = RemoteIDMapper.userUUID(from: 1)
        let adminAccount = UserAccount(id: adminId, displayName: "Admin", handle: "@admin", emailOrPhone: "admin@test.com")
        context.insert(adminAccount)
        session.signIn(account: adminAccount, roleId: 1, repo: localRepo)
        XCTAssertTrue(session.isCurrentUserAdmin)

        // Capture revision & sessionGeneration as refreshAllUngated does before GET /users/me
        let capturedRevision = session.roleRevision
        let capturedSessionGen = api.sessionGeneration

        // 403 arrives from an admin endpoint -> revokes role and increments roleRevision
        session.clearCurrentUserRole()
        XCTAssertFalse(session.isCurrentUserAdmin)
        XCTAssertGreaterThan(session.roleRevision, capturedRevision)

        // Late /users/me carrying stale roleRevision must NEVER restore admin role
        let staleMeDto = UserDto(
            id: 1,
            email: "admin@test.com",
            displayName: "Admin",
            handle: "@admin",
            region: nil,
            locale: nil,
            firstName: nil,
            lastName: nil,
            role: UserRoleDto(id: 1, name: "Admin"),
            pets: nil
        )
        XCTAssertFalse(
            remoteRepo.syncCurrentUserRoleIfMatching(
                staleMeDto,
                expectedRoleRevision: capturedRevision,
                expectedSessionGeneration: capturedSessionGen
            )
        )
        XCTAssertFalse(
            session.updateCurrentUserRole(
                roleId: 1,
                forAccountId: adminId,
                expectedRoleRevision: capturedRevision
            )
        )
        XCTAssertNil(session.currentUserRoleId)
        XCTAssertFalse(session.isCurrentUserAdmin)

        // Also reject when sessionGeneration has advanced (e.g. token switch/re-auth)
        let currentRevision = session.roleRevision
        api.updateTokens(token: "new-token", refreshToken: "new-refresh")
        XCTAssertNotEqual(api.sessionGeneration, capturedSessionGen)
        XCTAssertFalse(
            remoteRepo.syncCurrentUserRoleIfMatching(
                staleMeDto,
                expectedRoleRevision: currentRevision,
                expectedSessionGeneration: capturedSessionGen
            )
        )
        XCTAssertFalse(session.isCurrentUserAdmin)
    }

    // MARK: - 3. Admin List Response camelCase & snake_case Dual Decoding

    func testDecodeAdminMapSpotsResponseCamelCaseAndSnakeCase() throws {
        let decoder = MettageJSON.makeDecoder()

        let camelJSON = """
        {
          "data": [
            {
              "id": "11111111-1111-1111-1111-111111111111",
              "name": "小院咖啡·宠物友好",
              "category": "cafe",
              "address": "宁波市鄞州区",
              "lat": 29.8683,
              "lng": 121.544,
              "description": "花园可带大狗",
              "source": "community",
              "status": "approved",
              "policyTags": ["indoor_ok"],
              "verifiedPolicy": {
                "acceptedPetSizes": ["small", "medium"],
                "openAreas": ["indoor", "outdoor"],
                "leashPolicy": "required",
                "note": "大型犬可坐户外区"
              },
              "verifiedAt": "2026-12-30T08:00:00.000Z",
              "verifiedBy": "Metvage 运营核实",
              "reviewCount": 3,
              "averageRating": 4.7,
              "createdAt": "2026-12-20T10:00:00.000Z"
            }
          ],
          "summary": {
            "total": 12,
            "pendingCount": 2,
            "approvedCount": 10,
            "verifiedCount": 4
          },
          "nextCursor": "cursor-abc",
          "hasMore": true
        }
        """

        let camelResponse = try decoder.decode(AdminMapSpotsResponseDto.self, from: Data(camelJSON.utf8))
        XCTAssertEqual(camelResponse.summary, AdminMapSpotsSummaryDto(total: 12, pendingCount: 2, approvedCount: 10, verifiedCount: 4))
        XCTAssertEqual(camelResponse.nextCursor, "cursor-abc")
        XCTAssertTrue(camelResponse.hasMore)
        XCTAssertEqual(camelResponse.data.count, 1)

        let camelSpot = camelResponse.data[0]
        XCTAssertEqual(camelSpot.name, "小院咖啡·宠物友好")
        XCTAssertEqual(camelSpot.latitude, 29.8683, accuracy: 0.0001)
        XCTAssertEqual(camelSpot.longitude, 121.544, accuracy: 0.0001)
        XCTAssertEqual(camelSpot.publishStatus, .approved)
        XCTAssertTrue(camelSpot.isOfficiallyVerified)
        XCTAssertEqual(camelSpot.verifiedBy, "Metvage 运营核实")
        XCTAssertEqual(camelSpot.reviewCount, 3)

        let snakeJSON = """
        {
          "data": [
            {
              "id": "22222222-2222-2222-2222-222222222222",
              "name": "东钱湖宠物医院",
              "category": "hospital",
              "address": "宁波市东钱湖",
              "latitude": 29.7801,
              "longitude": 121.6502,
              "pet_friendly_notes": "24小时接诊",
              "status": "pending",
              "policy_tags": ["cat_friendly"],
              "verified_policy": {
                "accepted_pet_sizes": ["small", "large"],
                "open_areas": ["indoor", "private_room"],
                "leash_policy": "carrier_required",
                "clinic_species": ["cat", "dog"],
                "clinic_specialties": ["猫科", "急诊"],
                "clinic_hours": "24小时"
              },
              "verified_at": "2026-12-30T09:00:00Z",
              "verified_by": "运营团队",
              "review_count": 5,
              "average_rating": 4.9,
              "created_at": "2026-12-18T08:00:00Z"
            }
          ],
          "summary": {
            "total": 8,
            "pending_count": 3,
            "approved_count": 5,
            "verified_count": 2
          },
          "next_cursor": "cursor-snake",
          "has_more": false
        }
        """

        let snakeResponse = try decoder.decode(AdminMapSpotsResponseDto.self, from: Data(snakeJSON.utf8))
        XCTAssertEqual(snakeResponse.summary, AdminMapSpotsSummaryDto(total: 8, pendingCount: 3, approvedCount: 5, verifiedCount: 2))
        XCTAssertEqual(snakeResponse.nextCursor, "cursor-snake")
        XCTAssertFalse(snakeResponse.hasMore)

        let snakeSpot = snakeResponse.data[0]
        XCTAssertEqual(snakeSpot.latitude, 29.7801, accuracy: 0.0001)
        XCTAssertEqual(snakeSpot.longitude, 121.6502, accuracy: 0.0001)
        XCTAssertEqual(snakeSpot.description, "24小时接诊")
        XCTAssertEqual(snakeSpot.policyTags, ["cat_friendly"])
        XCTAssertEqual(snakeSpot.publishStatus, .pending)
        XCTAssertTrue(snakeSpot.isHospital)
        XCTAssertTrue(snakeSpot.isOfficiallyVerified)
        XCTAssertEqual(snakeSpot.verifiedPolicy?.parsedClinicSpecies, [.cat, .dog])
        XCTAssertEqual(snakeSpot.verifiedPolicy?.normalizedClinicSpecialties, ["猫科", "急诊"])
        XCTAssertEqual(snakeSpot.verifiedPolicy?.normalizedClinicHours, "24小时")
        XCTAssertEqual(snakeSpot.reviewCount, 5)
    }

    // MARK: - 4. Form Validation & Request Body Construction

    func testFormDraftRejectsEmptyPolicyAndOversizedVerifier() {
        var emptyDraft = AdminSpotVerificationFormDraft(isHospital: false)
        XCTAssertFalse(emptyDraft.hasAnyRuleContent)
        XCTAssertEqual(emptyDraft.validateAndBuildRequest(), .failure(.emptyPolicy))

        // Blank spaces and verifier name alone still count as empty policy
        emptyDraft.note = "   \n  "
        emptyDraft.verifiedBy = "Metvage 运营核实"
        XCTAssertEqual(emptyDraft.validateAndBuildRequest(), .failure(.emptyPolicy))

        // Non-hospital spot ignores stray clinic fields
        var nonHospital = AdminSpotVerificationFormDraft(isHospital: false)
        nonHospital.selectedClinicSpecies = [.cat]
        nonHospital.clinicHours = "24h"
        XCTAssertEqual(nonHospital.validateAndBuildRequest(), .failure(.emptyPolicy))

        // Verifier > 64 chars fails validation
        var longVerifier = AdminSpotVerificationFormDraft(
            selectedPetSizes: [.small],
            verifiedBy: String(repeating: "a", count: 65)
        )
        XCTAssertEqual(
            longVerifier.validateAndBuildRequest(),
            .failure(.verifiedByTooLong(maxLength: 64))
        )
        longVerifier.verifiedBy = String(repeating: "a", count: 64)
        if case .success = longVerifier.validateAndBuildRequest() {
            // expected
        } else {
            XCTFail("Expected 64-character verifier to pass")
        }
    }

    func testFormDraftBuildsValidVerificationAndHospitalPayloadsWithoutEmptyArrays() throws {
        let encoder = MettageJSON.makeEncoder()

        var hospitalDraft = AdminSpotVerificationFormDraft(isHospital: true)
        hospitalDraft.selectedPetSizes = [.large, .small]
        hospitalDraft.selectedOpenAreas = [.indoor, .privateRoom]
        hospitalDraft.leashPolicy = .required
        hospitalDraft.selectedClinicSpecies = [.dog, .cat]
        hospitalDraft.clinicSpecialtiesText = "猫科、 骨科, 猫科，24小时急诊"
        hospitalDraft.clinicHours = " 每日 09:00-21:00 "
        hospitalDraft.note = " 建议提前预约 "
        hospitalDraft.verifiedBy = " Metvage 运营核实 "

        let request = try hospitalDraft.validateAndBuildRequest().get()
        XCTAssertNil(request.clear)
        XCTAssertEqual(request.verifiedBy, "Metvage 运营核实")
        XCTAssertEqual(request.verifiedPolicy?.acceptedPetSizes, ["small", "large"])
        XCTAssertEqual(request.verifiedPolicy?.openAreas, ["indoor", "private_room"])
        XCTAssertEqual(request.verifiedPolicy?.leashPolicy, "required")
        XCTAssertEqual(request.verifiedPolicy?.clinicSpecies, ["cat", "dog"])
        XCTAssertEqual(request.verifiedPolicy?.clinicSpecialties, ["猫科", "骨科", "24小时急诊"])
        XCTAssertEqual(request.verifiedPolicy?.clinicHours, "每日 09:00-21:00")
        XCTAssertEqual(request.verifiedPolicy?.note, "建议提前预约")

        // Minimal non-hospital draft must omit nil/empty arrays on wire
        let minimalDraft = AdminSpotVerificationFormDraft(
            selectedOpenAreas: [.outdoor],
            isHospital: false
        )
        let minimalRequest = try minimalDraft.validateAndBuildRequest().get()
        let encoded = try encoder.encode(minimalRequest)
        let jsonObject = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        XCTAssertNil(jsonObject["clear"])
        XCTAssertNil(jsonObject["verifiedBy"])
        let policyObj = try XCTUnwrap(jsonObject["verifiedPolicy"] as? [String: Any])
        XCTAssertEqual(policyObj["openAreas"] as? [String], ["outdoor"])
        XCTAssertNil(policyObj["acceptedPetSizes"])
        XCTAssertNil(policyObj["clinicSpecies"])
        XCTAssertNil(policyObj["clinicSpecialties"])
    }

    func testClearVerificationAndStatusRequestEncoding() throws {
        let encoder = MettageJSON.makeEncoder()

        let clearData = try encoder.encode(UpdateSpotVerificationRequestDto.clearVerification)
        let clearDict = try XCTUnwrap(JSONSerialization.jsonObject(with: clearData) as? [String: Any])
        XCTAssertEqual(clearDict["clear"] as? Bool, true)
        XCTAssertNil(clearDict["verifiedPolicy"])
        XCTAssertNil(clearDict["verifiedBy"])

        let approveData = try encoder.encode(UpdateSpotStatusRequestDto(status: .approved))
        let approveDict = try XCTUnwrap(JSONSerialization.jsonObject(with: approveData) as? [String: Any])
        XCTAssertEqual(approveDict["status"] as? String, "approved")

        let pendingData = try encoder.encode(UpdateSpotStatusRequestDto(status: .pending))
        let pendingDict = try XCTUnwrap(JSONSerialization.jsonObject(with: pendingData) as? [String: Any])
        XCTAssertEqual(pendingDict["status"] as? String, "pending")
    }

    // MARK: - 5. Account Switch & Request Generation Race Guard

    func testWorkbenchStateRejectsStaleGenerationAndSwitchedAccountResponses() throws {
        var state = AdminSpotWorkbenchState()
        let accountA = UUID()
        let accountB = UUID()

        let token1 = try XCTUnwrap(state.beginLoad(reset: true, accountId: accountA))
        // User switches filter before token1 resolves -> generation increments
        state.statusFilter = .pending
        let token2 = try XCTUnwrap(state.beginLoad(reset: true, accountId: accountA))
        XCTAssertNotEqual(token1.generation, token2.generation)

        let staleResponse = AdminMapSpotsResponseDto(
            data: [makeSpot(id: "stale-spot", name: "旧筛选结果")],
            summary: AdminMapSpotsSummaryDto(total: 99, pendingCount: 50, approvedCount: 49, verifiedCount: 10)
        )
        XCTAssertFalse(state.applyPage(staleResponse, reset: true, token: token1))
        XCTAssertTrue(state.spots.isEmpty)

        // Fresh response for token2 succeeds
        let freshResponse = AdminMapSpotsResponseDto(
            data: [makeSpot(id: "fresh-spot", name: "新筛选结果")],
            summary: AdminMapSpotsSummaryDto(total: 5, pendingCount: 2, approvedCount: 3, verifiedCount: 1),
            nextCursor: "next-1",
            hasMore: true
        )
        XCTAssertTrue(state.applyPage(freshResponse, reset: true, token: token2))
        XCTAssertEqual(state.spots.map(\.id), ["fresh-spot"])

        // Start pagination on accountA, then switch to accountB before it returns
        let pageToken = try XCTUnwrap(state.beginLoad(reset: false, accountId: accountA))
        state.resetForAccountChange(to: accountB)
        XCTAssertTrue(state.spots.isEmpty)
        XCTAssertEqual(state.summary, .empty)

        let latePage = AdminMapSpotsResponseDto(
            data: [makeSpot(id: "account-a-page2", name: "账号A第2页")],
            summary: AdminMapSpotsSummaryDto(total: 5, pendingCount: 2, approvedCount: 3, verifiedCount: 1)
        )
        XCTAssertFalse(state.applyPage(latePage, reset: false, token: pageToken))
        XCTAssertTrue(state.spots.isEmpty)
        XCTAssertEqual(
            state.applyError(APIError.server(status: 403, message: "Forbidden"), token: pageToken, isChinese: true),
            .ignored
        )
        XCTAssertFalse(state.accessRevoked)
    }

    // MARK: - 6. In-Place Update & Summary Reconciliation

    func testApplyUpdatedSpotReconcilesSummaryAndPreservesMissingStatus() throws {
        var state = AdminSpotWorkbenchState()
        let adminId = UUID()
        let spotId = "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"

        let initialSpot = makeSpot(id: spotId, status: "pending", verifiedPolicy: nil, verifiedAt: nil)
        let token = try XCTUnwrap(state.beginLoad(reset: true, accountId: adminId))
        state.applyPage(
            AdminMapSpotsResponseDto(
                data: [initialSpot],
                summary: AdminMapSpotsSummaryDto(total: 4, pendingCount: 2, approvedCount: 2, verifiedCount: 1)
            ),
            reset: true,
            token: token
        )

        // 1. Approve spot status (must NOT touch verifiedCount)
        let approvedSpot = makeSpot(id: spotId, status: "approved", verifiedPolicy: nil, verifiedAt: nil)
        XCTAssertTrue(state.applyUpdatedSpot(approvedSpot, accountId: adminId))
        XCTAssertEqual(state.spots.first?.publishStatus, .approved)
        XCTAssertEqual(
            state.summary,
            AdminMapSpotsSummaryDto(total: 4, pendingCount: 1, approvedCount: 3, verifiedCount: 1)
        )

        // 2. Save official verification where response omits `status` -> preserves `.approved` and increments `verifiedCount`
        let verifiedSpotWithoutStatus = makeSpot(
            id: spotId,
            status: nil,
            verifiedPolicy: SpotVerifiedPolicyDto.typed(sizes: [.small], areas: [.indoor]),
            verifiedAt: Date(timeIntervalSince1970: 1_767_100_000),
            verifiedBy: "Metvage 运营核实"
        )
        XCTAssertTrue(state.applyUpdatedSpot(verifiedSpotWithoutStatus, accountId: adminId))
        XCTAssertEqual(state.spots.first?.publishStatus, .approved)
        XCTAssertTrue(state.spots.first?.isOfficiallyVerified == true)
        XCTAssertEqual(
            state.summary,
            AdminMapSpotsSummaryDto(total: 4, pendingCount: 1, approvedCount: 3, verifiedCount: 2)
        )

        // 3. Revoke verification -> decrements `verifiedCount` while preserving `.approved`
        let clearedSpot = makeSpot(id: spotId, status: "approved", verifiedPolicy: nil, verifiedAt: nil, verifiedBy: nil)
        XCTAssertTrue(state.applyUpdatedSpot(clearedSpot, accountId: adminId))
        XCTAssertFalse(state.spots.first?.isOfficiallyVerified == true)
        XCTAssertEqual(
            state.summary,
            AdminMapSpotsSummaryDto(total: 4, pendingCount: 1, approvedCount: 3, verifiedCount: 1)
        )
    }

    // MARK: - 7. 403 Forbidden Revocation Handling

    func testForbiddenErrorMarksAccessRevokedAndClearsState() throws {
        var state = AdminSpotWorkbenchState()
        let adminId = UUID()

        let initialToken = try XCTUnwrap(state.beginLoad(reset: true, accountId: adminId))
        state.applyPage(
            AdminMapSpotsResponseDto(
                data: [makeSpot()],
                summary: AdminMapSpotsSummaryDto(total: 3, pendingCount: 1, approvedCount: 2, verifiedCount: 1),
                nextCursor: "c1",
                hasMore: true
            ),
            reset: true,
            token: initialToken
        )

        let loadMoreToken = try XCTUnwrap(state.beginLoad(reset: false, accountId: adminId))
        let outcome = state.applyError(
            APIError.server(status: 403, message: "Forbidden"),
            token: loadMoreToken,
            isChinese: true
        )
        XCTAssertEqual(outcome, .accessRevoked)
        XCTAssertTrue(state.accessRevoked)
        XCTAssertTrue(state.spots.isEmpty)
        XCTAssertEqual(state.summary, .empty)
        XCTAssertNil(state.nextCursor)
        XCTAssertFalse(state.hasMore)
        XCTAssertFalse(state.isLoading)
        XCTAssertFalse(state.isLoadingMore)

        // Subsequent loads or updates are blocked while revoked
        XCTAssertNil(state.beginLoad(reset: true, accountId: adminId))
        XCTAssertFalse(state.applyUpdatedSpot(makeSpot(status: "approved"), accountId: adminId))
    }

    // MARK: - 8. Same-Account Stale Filter 403 Prioritizes Revocation (P1-02)

    func testSameAccountStaleFilter403StillRevokesAndClearsSpots() throws {
        var state = AdminSpotWorkbenchState()
        let adminId = UUID()

        // Initial load populates spots
        let initToken = try XCTUnwrap(state.beginLoad(reset: true, accountId: adminId))
        state.applyPage(
            AdminMapSpotsResponseDto(
                data: [makeSpot(id: "spot-1", name: "初始门店")],
                summary: AdminMapSpotsSummaryDto(total: 5, pendingCount: 2, approvedCount: 3, verifiedCount: 1),
                nextCursor: "cursor-1",
                hasMore: true
            ),
            reset: true,
            token: initToken
        )

        // Start filter request 1, then immediately switch filter to start request 2 (superseding token1)
        state.statusFilter = .pending
        let staleToken = try XCTUnwrap(state.beginLoad(reset: true, accountId: adminId))
        state.statusFilter = .approved
        let latestToken = try XCTUnwrap(state.beginLoad(reset: true, accountId: adminId))
        XCTAssertNotEqual(staleToken.generation, latestToken.generation)

        // Non-403 error from staleToken is ignored
        XCTAssertEqual(
            state.applyError(token: staleToken, isForbidden: false, message: "Network timeout"),
            .ignored
        )
        XCTAssertFalse(state.accessRevoked)
        XCTAssertNil(state.errorMessage)

        // 403 from staleToken (same account, even though generation is older) MUST revoke immediately
        let generationBefore403 = state.requestGeneration
        let outcome = state.applyError(token: staleToken, isForbidden: true, message: "Forbidden")
        XCTAssertEqual(outcome, .accessRevoked)
        XCTAssertTrue(state.accessRevoked)
        XCTAssertGreaterThan(state.requestGeneration, generationBefore403)
        XCTAssertTrue(state.spots.isEmpty)
        XCTAssertEqual(state.summary, .empty)
        XCTAssertNil(state.nextCursor)
        XCTAssertFalse(state.hasMore)
        XCTAssertFalse(state.isLoading)
        XCTAssertFalse(state.isLoadingMore)

        // Latest token arriving afterward is also blocked because generation moved & accessRevoked == true
        XCTAssertFalse(
            state.applyPage(
                AdminMapSpotsResponseDto(
                    data: [makeSpot(id: "late-spot")],
                    summary: AdminMapSpotsSummaryDto(total: 1, pendingCount: 0, approvedCount: 1, verifiedCount: 0)
                ),
                reset: true,
                token: latestToken
            )
        )
        XCTAssertTrue(state.spots.isEmpty)
    }

    // MARK: - 9. Cross-Account Editor PATCH Isolation (P1-03)

    @MainActor
    func testEditorPatchSuccessAnd403FromAccountADoNotAffectAccountB() throws {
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
        let api = APIClient()

        let accountAId = RemoteIDMapper.userUUID(from: 10)
        let accountBId = RemoteIDMapper.userUUID(from: 20)
        let accountA = UserAccount(id: accountAId, displayName: "Admin A", handle: "@adminA", emailOrPhone: "a@test.com")
        let accountB = UserAccount(id: accountBId, displayName: "Admin B", handle: "@adminB", emailOrPhone: "b@test.com")
        context.insert(accountA)
        context.insert(accountB)

        // Account A signs in and starts a PATCH
        api.updateTokens(token: "token-A", refreshToken: "refresh-A")
        session.signIn(account: accountA, roleId: 1, repo: localRepo)
        let scopeA = AdminSpotMutationScope(
            accountId: accountAId,
            sessionGeneration: api.sessionGeneration
        )

        // Before A's PATCH resolves, user switches to Admin B
        api.updateTokens(token: "token-B", refreshToken: "refresh-B")
        session.signIn(account: accountB, roleId: 1, repo: localRepo)
        XCTAssertTrue(session.isCurrentUserAdmin)

        var state = AdminSpotWorkbenchState()
        let spotB = makeSpot(id: "shared-spot-id", name: "门店 B", status: "pending", verifiedPolicy: nil, verifiedAt: nil)
        let tokenB = try XCTUnwrap(state.beginLoad(reset: true, accountId: accountBId))
        state.applyPage(
            AdminMapSpotsResponseDto(
                data: [spotB],
                summary: AdminMapSpotsSummaryDto(total: 1, pendingCount: 1, approvedCount: 0, verifiedCount: 0)
            ),
            reset: true,
            token: tokenB
        )

        // Account A's PATCH success arrives late -> MUST be ignored and NOT mutate B's spot/summary
        let updatedByA = makeSpot(id: "shared-spot-id", name: "门店 B", status: "approved", verifiedPolicy: nil, verifiedAt: nil)
        XCTAssertFalse(
            state.applySpotMutation(
                updatedByA,
                scope: scopeA,
                currentAccountId: session.currentUserId,
                currentSessionGeneration: api.sessionGeneration
            )
        )
        XCTAssertEqual(state.spots.first?.publishStatus, .pending)
        XCTAssertEqual(state.summary.pendingCount, 1)

        // Account A's PATCH 403 arrives late -> MUST be ignored and NOT revoke B's workbench or admin role
        let errOutcome = state.applyMutationError(
            isForbidden: true,
            scope: scopeA,
            currentAccountId: session.currentUserId,
            currentSessionGeneration: api.sessionGeneration
        )
        XCTAssertEqual(errOutcome, .ignored)
        XCTAssertFalse(state.accessRevoked)
        XCTAssertEqual(state.spots.count, 1)
        XCTAssertTrue(session.isCurrentUserAdmin)

        // Same account B but stale sessionGeneration -> also ignored
        let staleScopeB = AdminSpotMutationScope(
            accountId: accountBId,
            sessionGeneration: scopeA.sessionGeneration
        )
        XCTAssertFalse(
            state.applySpotMutation(
                updatedByA,
                scope: staleScopeB,
                currentAccountId: session.currentUserId,
                currentSessionGeneration: api.sessionGeneration
            )
        )
        XCTAssertEqual(
            state.applyMutationError(
                isForbidden: true,
                scope: staleScopeB,
                currentAccountId: session.currentUserId,
                currentSessionGeneration: api.sessionGeneration
            ),
            .ignored
        )
        XCTAssertFalse(state.accessRevoked)
    }

    // MARK: - 10. Search Draft Isolation, Mutation Invalidates Old GET & Filter Sync (P2-01, P2-02)

    func testSearchDraftSeparatesFromCommittedQueryForPagination() {
        var state = AdminSpotWorkbenchState()
        state.searchDraft = "  小院咖啡  "
        // Typing without submitting must NOT alter committedSearchQuery
        XCTAssertNil(state.trimmedCommittedSearchQuery)

        state.commitSearchDraft()
        XCTAssertEqual(state.trimmedCommittedSearchQuery, "小院咖啡")

        // Typing a new draft before paginating keeps committedSearchQuery locked to the cursor's query
        state.searchDraft = "宠物医院"
        XCTAssertEqual(state.trimmedCommittedSearchQuery, "小院咖啡")

        state.clearSearch()
        XCTAssertEqual(state.searchDraft, "")
        XCTAssertNil(state.trimmedCommittedSearchQuery)
    }

    func testRevokeVerificationInvalidatesInFlightGetAndRemovesFromVerifiedFilter() throws {
        var state = AdminSpotWorkbenchState()
        let adminId = UUID()
        let spotId = "verified-spot-1"
        let verifiedSpot = makeSpot(
            id: spotId,
            name: "已核实咖啡馆",
            status: "approved",
            verifiedPolicy: SpotVerifiedPolicyDto.typed(sizes: [.small], areas: [.indoor]),
            verifiedAt: Date(timeIntervalSince1970: 1_767_200_000),
            verifiedBy: "Metvage 运营核实"
        )

        state.verifiedFilter = .verified
        let loadToken = try XCTUnwrap(state.beginLoad(reset: true, accountId: adminId))
        state.applyPage(
            AdminMapSpotsResponseDto(
                data: [verifiedSpot],
                summary: AdminMapSpotsSummaryDto(total: 3, pendingCount: 0, approvedCount: 3, verifiedCount: 1)
            ),
            reset: true,
            token: loadToken
        )
        XCTAssertEqual(state.spots.count, 1)

        // An earlier GET refresh starts while the spot is still verified on server
        let staleGetToken = try XCTUnwrap(state.beginLoad(reset: true, accountId: adminId))

        // Before that GET returns, admin revokes verification
        let revokedSpot = makeSpot(
            id: spotId,
            name: "已核实咖啡馆",
            status: "approved",
            verifiedPolicy: nil,
            verifiedAt: nil,
            verifiedBy: nil
        )
        let scope = AdminSpotMutationScope(accountId: adminId, sessionGeneration: 1)
        XCTAssertTrue(
            state.applySpotMutation(
                revokedSpot,
                scope: scope,
                currentAccountId: adminId,
                currentSessionGeneration: 1
            )
        )
        // Immediately removed from "Verified" filter and summary updated
        XCTAssertTrue(state.spots.isEmpty)
        XCTAssertEqual(state.summary.verifiedCount, 0)

        // Late in-flight GET returns old verified snapshot -> MUST be rejected and NEVER restore verified spot
        let staleApplied = state.applyPage(
            AdminMapSpotsResponseDto(
                data: [verifiedSpot],
                summary: AdminMapSpotsSummaryDto(total: 3, pendingCount: 0, approvedCount: 3, verifiedCount: 1)
            ),
            reset: true,
            token: staleGetToken
        )
        XCTAssertFalse(staleApplied)
        XCTAssertTrue(state.spots.isEmpty)
        XCTAssertEqual(state.summary.verifiedCount, 0)

        // Approving a pending spot while viewing "Pending" filter removes it immediately
        state.verifiedFilter = .all
        state.statusFilter = .pending
        let pendingSpot = makeSpot(id: "pending-spot-1", name: "待审门店", status: "pending")
        let pendingToken = try XCTUnwrap(state.beginLoad(reset: true, accountId: adminId))
        state.applyPage(
            AdminMapSpotsResponseDto(
                data: [pendingSpot],
                summary: AdminMapSpotsSummaryDto(total: 2, pendingCount: 1, approvedCount: 1, verifiedCount: 0)
            ),
            reset: true,
            token: pendingToken
        )
        let approvedSpot = makeSpot(id: "pending-spot-1", name: "待审门店", status: "approved")
        XCTAssertTrue(state.applyUpdatedSpot(approvedSpot, accountId: adminId))
        XCTAssertTrue(state.spots.isEmpty)
        XCTAssertEqual(state.summary.pendingCount, 0)
        XCTAssertEqual(state.summary.approvedCount, 2)
    }

    // MARK: - 11. Untouched Clinic Specialties Preserves Original Array (P2-03)

    func testUntouchedClinicSpecialtiesPreservesOriginalArrayElements() throws {
        let originalSpecialties = ["内科、外科", "Cat, Dog ER", "眼科; 牙科"]
        let hospitalSpot = makeSpot(
            id: "hospital-1",
            name: "星光宠物医院",
            category: "hospital",
            status: "approved",
            verifiedPolicy: SpotVerifiedPolicyDto(
                acceptedPetSizes: ["small"],
                openAreas: ["indoor"],
                leashPolicy: "carrier_required",
                clinicSpecies: ["cat", "dog"],
                clinicSpecialties: originalSpecialties,
                clinicHours: "24小时",
                note: "旧备注"
            ),
            verifiedAt: Date(timeIntervalSince1970: 1_767_200_000),
            verifiedBy: "Metvage 运营核实"
        )

        var draft = AdminSpotVerificationFormDraft(spot: hospitalSpot)
        // Edit an unrelated field without touching clinicSpecialtiesText
        draft.note = "更新后的备注"
        let untouchedRequest = try draft.validateAndBuildRequest().get()
        XCTAssertEqual(untouchedRequest.verifiedPolicy?.clinicSpecialties, originalSpecialties)

        // Once the user edits clinicSpecialtiesText, re-split & deduplicate normally
        draft.clinicSpecialtiesText = "猫科、骨科, 猫科，急诊"
        let editedRequest = try draft.validateAndBuildRequest().get()
        XCTAssertEqual(editedRequest.verifiedPolicy?.clinicSpecialties, ["猫科", "骨科", "急诊"])
    }

    // MARK: - 12. Cold-Start /auth/me Restore Guard Against Account Switch (P1-A)

    @MainActor
    func testColdStartRestoreSessionDiscardsAccountAWhenAccountBSignsIn() async throws {
        AdminSpotWorkbenchStubURLProtocol.reset()
        defer { AdminSpotWorkbenchStubURLProtocol.reset() }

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
        stubConfig.protocolClasses = [AdminSpotWorkbenchStubURLProtocol.self]
        let stubSession = URLSession(configuration: stubConfig)
        let api = APIClient(baseURL: URL(string: "https://example.test/api/v1")!, urlSession: stubSession)
        let remoteRepo = RemoteAPIRepository(context: context, api: api, session: session)

        let requestStarted = DispatchSemaphore(value: 0)
        let allowResponse = DispatchSemaphore(value: 0)

        let adminAJSON = """
        {
          "id": 101,
          "email": "admin-a@mettage.app",
          "displayName": "Admin A",
          "handle": "@adminA",
          "role": { "id": 1, "name": "Admin" }
        }
        """
        AdminSpotWorkbenchStubURLProtocol.setHandler { request in
            requestStarted.signal()
            _ = allowResponse.wait(timeout: .now() + 5)
            let url = request.url ?? URL(string: "https://example.test/api/v1/auth/me")!
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
            return (response, Data(adminAJSON.utf8))
        }

        let initialCapturedUserId = session.currentUserId
        let initialCapturedRoleRevision = session.roleRevision

        let restoreTask = Task {
            try await remoteRepo.restoreRemoteSession(token: "token-a", refreshToken: "refresh-a")
        }

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.global().async {
                _ = requestStarted.wait(timeout: .now() + 5)
                continuation.resume()
            }
        }

        // Before Account A's /auth/me completes, Account B actively signs in as a regular user
        let accountBId = RemoteIDMapper.userUUID(from: 202)
        let accountB = UserAccount(id: accountBId, displayName: "User B", handle: "@userB", emailOrPhone: "b@mettage.app")
        context.insert(accountB)
        api.updateTokens(token: "token-b", refreshToken: "refresh-b")
        session.signIn(account: accountB, roleId: 2, repo: localRepo)

        allowResponse.signal()

        let restored = try await restoreTask.value
        XCTAssertNil(restored)
        XCTAssertNil(remoteRepo.fetchAccount(id: RemoteIDMapper.userUUID(from: 101)))
        XCTAssertEqual(session.currentUserId, accountBId)
        XCTAssertEqual(session.currentUserRoleId, 2)
        XCTAssertEqual(session.currentUserRoleAccountId, accountBId)
        XCTAssertFalse(session.isCurrentUserAdmin)

        // AppSession bootstrap guard also refuses to apply a stale restored account
        let staleAdminA = UserAccount(
            id: RemoteIDMapper.userUUID(from: 101),
            displayName: "Admin A",
            handle: "@adminA",
            emailOrPhone: "admin-a@mettage.app"
        )
        context.insert(staleAdminA)
        XCTAssertFalse(
            session.applyRestoredRemoteSession(
                staleAdminA,
                capturedUserId: initialCapturedUserId,
                capturedRoleRevision: initialCapturedRoleRevision,
                repo: localRepo
            )
        )
        XCTAssertEqual(session.currentUserId, accountBId)
        XCTAssertEqual(session.currentUserRoleId, 2)
        XCTAssertFalse(session.isCurrentUserAdmin)
    }

    // MARK: - 13. Cold-Start /auth/me Guard Against 403 Revocation (P1-A)

    @MainActor
    func testColdStartRestoreSessionDiscardsAdminRoleAfterForbiddenRevocation() async throws {
        AdminSpotWorkbenchStubURLProtocol.reset()
        defer { AdminSpotWorkbenchStubURLProtocol.reset() }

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
        stubConfig.protocolClasses = [AdminSpotWorkbenchStubURLProtocol.self]
        let stubSession = URLSession(configuration: stubConfig)
        let api = APIClient(baseURL: URL(string: "https://example.test/api/v1")!, urlSession: stubSession)
        let remoteRepo = RemoteAPIRepository(context: context, api: api, session: session)

        let adminId = RemoteIDMapper.userUUID(from: 105)
        let adminAccount = UserAccount(id: adminId, displayName: "Admin", handle: "@admin", emailOrPhone: "admin@mettage.app")
        context.insert(adminAccount)
        session.signIn(account: adminAccount, roleId: 1, repo: localRepo)
        XCTAssertTrue(session.isCurrentUserAdmin)

        let capturedUserId = session.currentUserId
        let capturedRoleRevision = session.roleRevision

        let requestStarted = DispatchSemaphore(value: 0)
        let allowResponse = DispatchSemaphore(value: 0)
        let staleAdminJSON = """
        {
          "id": 105,
          "email": "admin@mettage.app",
          "displayName": "Admin",
          "handle": "@admin",
          "role": { "id": 1, "name": "Admin" }
        }
        """
        AdminSpotWorkbenchStubURLProtocol.setHandler { request in
            requestStarted.signal()
            _ = allowResponse.wait(timeout: .now() + 5)
            let url = request.url ?? URL(string: "https://example.test/api/v1/auth/me")!
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
            return (response, Data(staleAdminJSON.utf8))
        }

        let restoreTask = Task {
            try await remoteRepo.restoreRemoteSession(token: "token-admin", refreshToken: "refresh-admin")
        }

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.global().async {
                _ = requestStarted.wait(timeout: .now() + 5)
                continuation.resume()
            }
        }

        // 403 arrives and revokes admin role while /auth/me is still in-flight
        session.clearCurrentUserRole()
        XCTAssertFalse(session.isCurrentUserAdmin)
        XCTAssertGreaterThan(session.roleRevision, capturedRoleRevision)

        allowResponse.signal()

        let restored = try await restoreTask.value
        XCTAssertNil(restored)
        XCTAssertNil(session.currentUserRoleId)
        XCTAssertFalse(session.isCurrentUserAdmin)

        // Bootstrap commit guard also rejects applying restored session after 403 incremented roleRevision
        XCTAssertFalse(
            session.applyRestoredRemoteSession(
                adminAccount,
                capturedUserId: capturedUserId,
                capturedRoleRevision: capturedRoleRevision,
                repo: localRepo
            )
        )
        XCTAssertNil(session.currentUserRoleId)
        XCTAssertFalse(session.isCurrentUserAdmin)
    }

    // MARK: - 14. Synchronous Scope Capture Blocks PATCH Before Task Runs (P1-B) & Filter Cursor Reset

    @MainActor
    func testSynchronousMutationScopeBlocksPatchBeforeTaskRunsOnAccountOrGenerationChange() async throws {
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
        let api = APIClient()

        let accountAId = RemoteIDMapper.userUUID(from: 301)
        let accountBId = RemoteIDMapper.userUUID(from: 302)
        let accountA = UserAccount(id: accountAId, displayName: "Admin A", handle: "@a", emailOrPhone: "a@test.com")
        let accountB = UserAccount(id: accountBId, displayName: "Admin B", handle: "@b", emailOrPhone: "b@test.com")
        context.insert(accountA)
        context.insert(accountB)

        api.updateTokens(token: "token-a", refreshToken: "refresh-a")
        session.signIn(account: accountA, roleId: 1, repo: localRepo)

        // 1. Synchronously capture scope on button tap before spawning Task
        let capturedScopeA = AdminSpotMutationScope(
            accountId: accountAId,
            sessionGeneration: api.sessionGeneration
        )
        var patchDispatchCount = 0

        let patchTaskAfterAccountSwitch = Task { @MainActor in
            guard capturedScopeA.isStillValid(
                currentAccountId: session.currentUserId,
                currentSessionGeneration: api.sessionGeneration
            ) else {
                return
            }
            patchDispatchCount += 1
        }

        // Before the queued Task executes, user switches to Account B
        api.updateTokens(token: "token-b", refreshToken: "refresh-b")
        session.signIn(account: accountB, roleId: 1, repo: localRepo)

        XCTAssertFalse(
            capturedScopeA.isStillValid(
                currentAccountId: session.currentUserId,
                currentSessionGeneration: api.sessionGeneration
            )
        )
        await patchTaskAfterAccountSwitch.value
        XCTAssertEqual(patchDispatchCount, 0)

        // 2. Same account B, but sessionGeneration advances before Task executes -> also blocked
        let capturedScopeB = AdminSpotMutationScope(
            accountId: accountBId,
            sessionGeneration: api.sessionGeneration
        )
        let patchTaskAfterGenChange = Task { @MainActor in
            guard capturedScopeB.isStillValid(
                currentAccountId: session.currentUserId,
                currentSessionGeneration: api.sessionGeneration
            ) else {
                return
            }
            patchDispatchCount += 1
        }
        api.updateTokens(token: "token-b-reauth", refreshToken: "refresh-b-reauth")
        XCTAssertFalse(
            capturedScopeB.isStillValid(
                currentAccountId: session.currentUserId,
                currentSessionGeneration: api.sessionGeneration
            )
        )
        await patchTaskAfterGenChange.value
        XCTAssertEqual(patchDispatchCount, 0)

        // 3. Filter switch clears stale cursor so a failed first-page reload cannot paginate with old cursor
        var state = AdminSpotWorkbenchState()
        let loadToken = try XCTUnwrap(state.beginLoad(reset: true, accountId: accountBId))
        state.applyPage(
            AdminMapSpotsResponseDto(
                data: [makeSpot(id: "spot-all-1", status: "approved")],
                summary: AdminMapSpotsSummaryDto(total: 3, pendingCount: 1, approvedCount: 2, verifiedCount: 0),
                nextCursor: "cursor-all-page-2",
                hasMore: true
            ),
            reset: true,
            token: loadToken
        )
        XCTAssertEqual(state.nextCursor, "cursor-all-page-2")
        XCTAssertTrue(state.hasMore)

        state.statusFilter = .pending
        XCTAssertNil(state.nextCursor)
        XCTAssertFalse(state.hasMore)
        let pendingToken = try XCTUnwrap(state.beginLoad(reset: true, accountId: accountBId))
        _ = state.applyError(token: pendingToken, isForbidden: false, message: "Network error")
        XCTAssertNil(state.beginLoad(reset: false, accountId: accountBId))
    }
}

private final class AdminSpotWorkbenchStubURLProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    static func setHandler(_ block: @escaping (URLRequest) throws -> (HTTPURLResponse, Data)) {
        lock.lock()
        handler = block
        lock.unlock()
    }

    static func reset() {
        lock.lock()
        handler = nil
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
