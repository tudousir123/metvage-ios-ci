import Foundation

// MARK: - Permissions

/// Fine-grained capability flags for the family co-edit album.
/// Contributors are always restricted to private additions and can never publish publicly
/// or manage members / delete owner photos.
struct FamilyCoEditPermissions: Equatable, Sendable {
    let role: FamilyMemberRole
    let canAddPrivatePhotos: Bool
    let canEditOwnCaptions: Bool
    let canPublishPublicly: Bool
    let canChangeVisibilityToPublic: Bool
    let canDeleteOwnerPhotos: Bool
    let canManageMembers: Bool

    init(
        role: FamilyMemberRole,
        canAddPrivatePhotos: Bool = true,
        canEditOwnCaptions: Bool = true,
        canPublishPublicly: Bool = false,
        canChangeVisibilityToPublic: Bool = false,
        canDeleteOwnerPhotos: Bool = false,
        canManageMembers: Bool? = nil
    ) {
        self.role = role
        self.canAddPrivatePhotos = canAddPrivatePhotos
        self.canEditOwnCaptions = canEditOwnCaptions
        if role == .owner {
            self.canPublishPublicly = canPublishPublicly
            self.canChangeVisibilityToPublic = canChangeVisibilityToPublic
            self.canDeleteOwnerPhotos = canDeleteOwnerPhotos
            self.canManageMembers = canManageMembers ?? true
        } else {
            self.canPublishPublicly = false
            self.canChangeVisibilityToPublic = false
            self.canDeleteOwnerPhotos = false
            self.canManageMembers = false
        }
    }

    static let ownerDefault = FamilyCoEditPermissions(
        role: .owner,
        canAddPrivatePhotos: true,
        canEditOwnCaptions: true,
        canPublishPublicly: false,
        canChangeVisibilityToPublic: false,
        canDeleteOwnerPhotos: true,
        canManageMembers: true
    )

    static let familyContributorDefault = FamilyCoEditPermissions(
        role: .familyContributor,
        canAddPrivatePhotos: true,
        canEditOwnCaptions: true,
        canPublishPublicly: false,
        canChangeVisibilityToPublic: false,
        canDeleteOwnerPhotos: false,
        canManageMembers: false
    )

    static let revoked = FamilyCoEditPermissions(
        role: .familyContributor,
        canAddPrivatePhotos: false,
        canEditOwnCaptions: false,
        canPublishPublicly: false,
        canChangeVisibilityToPublic: false,
        canDeleteOwnerPhotos: false,
        canManageMembers: false
    )

    static func forRole(
        _ role: FamilyMemberRole,
        isRevoked: Bool = false,
        isBlocked: Bool = false
    ) -> FamilyCoEditPermissions {
        guard !isRevoked, !isBlocked else {
            return .revoked
        }
        switch role {
        case .owner:
            return .ownerDefault
        case .familyContributor:
            return .familyContributorDefault
        }
    }
}

// MARK: - Pure Policy Guards

enum FamilyCoEditPolicy {
    static let requiredVisibility = PostVisibility.private.rawValue
    static let maxMediaItemsPerEntry = 6

    static func isPrivateVisibility(_ raw: String) -> Bool {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == requiredVisibility
    }

    /// Only the pet owner may invite another non-blocked user (and never themselves).
    static func canCreateInvite(
        actorUserId: Int,
        ownerUserId: Int,
        targetUserId: Int,
        isBlocked: Bool
    ) -> Bool {
        guard actorUserId > 0, ownerUserId > 0, targetUserId > 0 else {
            return false
        }
        guard !isBlocked else {
            return false
        }
        guard actorUserId == ownerUserId else {
            return false
        }
        guard targetUserId != ownerUserId else {
            return false
        }
        return true
    }

    /// Only the invited member may respond to a `pending` invite while not blocked.
    /// Accepting additionally requires `invite.expiresAt > now`.
    static func canRespondInvite(
        invite: FamilyMemberInviteDto,
        actorUserId: Int,
        action: String,
        now: Date = Date(),
        isBlocked: Bool
    ) -> Bool {
        guard actorUserId > 0, !isBlocked else {
            return false
        }
        guard invite.memberUserId == actorUserId else {
            return false
        }
        guard invite.status == .pending else {
            return false
        }
        let normalizedAction = action.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch normalizedAction {
        case FamilyInviteRespondAction.accept.rawValue:
            return invite.expiresAt > now
        case FamilyInviteRespondAction.decline.rawValue:
            return true
        default:
            return false
        }
    }

    static func canRespondInvite(
        invite: FamilyMemberInviteDto,
        actorUserId: Int,
        action: FamilyInviteRespondAction,
        now: Date = Date(),
        isBlocked: Bool
    ) -> Bool {
        canRespondInvite(
            invite: invite,
            actorUserId: actorUserId,
            action: action.rawValue,
            now: now,
            isBlocked: isBlocked
        )
    }

    /// Family co-edit entries must always remain strictly `"private"`.
    /// Any non-private visibility, revoked membership, or block immediately denies submission.
    static func canSubmitEntry(
        role: FamilyMemberRole,
        requestedVisibilityRaw: String,
        isRevoked: Bool,
        isBlocked: Bool
    ) -> Bool {
        guard !isRevoked, !isBlocked else {
            return false
        }
        guard isPrivateVisibility(requestedVisibilityRaw) else {
            return false
        }
        switch role {
        case .owner, .familyContributor:
            return true
        }
    }

    /// Validates contract payload bounds: caption and mediaItems cannot both be empty,
    /// and mediaItems cannot exceed 6 items.
    static func canSubmitEntryContent(
        caption: String,
        mediaItems: [PostMediaItem]
    ) -> Bool {
        guard mediaItems.count <= maxMediaItemsPerEntry else {
            return false
        }
        let trimmedCaption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmedCaption.isEmpty || !mediaItems.isEmpty
    }

    /// Only the entry's own author may edit its caption, provided they remain active and unblocked.
    static func canEditEntry(
        entryAuthorUserId: Int,
        actorUserId: Int,
        isRevoked: Bool,
        isBlocked: Bool
    ) -> Bool {
        guard actorUserId > 0, entryAuthorUserId > 0, !isRevoked, !isBlocked else {
            return false
        }
        return entryAuthorUserId == actorUserId
    }

    /// The pet owner may delete any entry under their pet; a family contributor may only delete their own.
    static func canDeleteEntry(
        entryAuthorUserId: Int,
        ownerUserId: Int,
        actorUserId: Int,
        isRevoked: Bool,
        isBlocked: Bool
    ) -> Bool {
        guard actorUserId > 0, ownerUserId > 0, !isRevoked, !isBlocked else {
            return false
        }
        if actorUserId == ownerUserId {
            return true
        }
        return entryAuthorUserId == actorUserId
    }
}

// MARK: - Account & Pet Scoped State Machine

/// Pure-Swift state machine for the family co-edit album scoped by `(ownerAccountId, petId)`.
/// Guarantees zero cross-account / cross-pet leakage, rejects stale in-flight responses via
/// monotonic `requestGeneration`, purges private previews immediately on revocation, and never
/// fabricates offline / guest placeholder members or photos.
struct FamilyCoEditAlbumState: Equatable, Sendable {
    private(set) var ownerAccountId: UUID? = nil
    private(set) var petId: UUID? = nil

    private(set) var members: [FamilyMemberInviteDto] = []
    private(set) var incomingInvites: [FamilyMemberInviteDto] = []
    private(set) var entries: [FamilyAlbumEntryDto] = []

    private(set) var activeContributorCount: Int = 0
    private(set) var pendingInviteCount: Int = 0
    private(set) var incomingPendingCount: Int = 0
    private(set) var contributorEntryCount: Int = 0

    private(set) var viewerRole: FamilyMemberRole? = nil
    private(set) var canPublishPublicly: Bool = false

    private(set) var nextCursor: String? = nil
    private(set) var hasMore: Bool = false

    var isLoading: Bool = false
    var isLoadingMore: Bool = false
    var errorMessage: String? = nil

    private(set) var requestGeneration: UInt64 = 0

    init(ownerAccountId: UUID? = nil, petId: UUID? = nil) {
        self.ownerAccountId = ownerAccountId
        self.petId = petId
    }

    var viewerServerUserId: Int? {
        ownerAccountId.flatMap { RemoteIDMapper.serverUserId(from: $0) }
    }

    var permissions: FamilyCoEditPermissions {
        guard let viewerRole else {
            return .revoked
        }
        return FamilyCoEditPermissions.forRole(viewerRole)
    }

    /// True only for authenticated sessions backed by a remote repository.
    /// Offline / guest modes must never fabricate fake family members or entries.
    func canLoad(isLoggedIn: Bool, hasRemoteRepository: Bool) -> Bool {
        isLoggedIn && hasRemoteRepository && ownerAccountId != nil
    }

    func canLoadPetAlbum(isLoggedIn: Bool, hasRemoteRepository: Bool) -> Bool {
        canLoad(isLoggedIn: isLoggedIn, hasRemoteRepository: hasRemoteRepository) && petId != nil
    }

    /// Starts a load or pagination request and returns the new monotonic `requestGeneration`
    /// token to pass into `applyMembers` / `applyIncomingInvites` / `applyEntries` / `applyFailure`.
    /// Returns `nil` when unauthenticated (guest) or when pagination has no next page.
    @discardableResult
    mutating func beginLoading(isAppending: Bool = false) -> UInt64? {
        guard ownerAccountId != nil else {
            isLoading = false
            isLoadingMore = false
            return nil
        }

        if isAppending {
            guard petId != nil, hasMore, !isLoading, !isLoadingMore, nextCursor != nil else {
                return nil
            }
            requestGeneration &+= 1
            isLoadingMore = true
            errorMessage = nil
            return requestGeneration
        }

        requestGeneration &+= 1
        isLoading = true
        isLoadingMore = false
        errorMessage = nil
        return requestGeneration
    }

    /// Invalidates any in-flight GET responses without changing ownership or pet scope.
    mutating func invalidateInFlight() {
        requestGeneration &+= 1
        isLoading = false
        isLoadingMore = false
    }

    @discardableResult
    mutating func applyMembers(
        _ response: FamilyMembersListResponseDto,
        forAccountId accountId: UUID,
        petId targetPetId: UUID,
        generation: UInt64
    ) -> Bool {
        guard ownerAccountId == accountId,
              self.petId == targetPetId,
              requestGeneration == generation else {
            return false
        }

        members = Self.deduplicateInvites(response.data)
        activeContributorCount = max(0, response.activeContributorCount)
        pendingInviteCount = max(0, response.pendingInviteCount)
        isLoading = false
        errorMessage = nil
        return true
    }

    @discardableResult
    mutating func applyIncomingInvites(
        _ response: IncomingFamilyInvitesResponseDto,
        forAccountId accountId: UUID,
        petId targetPetId: UUID? = nil,
        generation: UInt64
    ) -> Bool {
        guard ownerAccountId == accountId,
              requestGeneration == generation else {
            return false
        }
        if let targetPetId, self.petId != targetPetId {
            return false
        }

        incomingInvites = Self.deduplicateInvites(response.data)
        incomingPendingCount = max(0, response.pendingCount)
        isLoading = false
        errorMessage = nil
        return true
    }

    @discardableResult
    mutating func applyEntries(
        _ response: FamilyAlbumEntriesResponseDto,
        isAppending: Bool = false,
        forAccountId accountId: UUID,
        petId targetPetId: UUID,
        generation: UInt64
    ) -> Bool {
        guard ownerAccountId == accountId,
              self.petId == targetPetId,
              requestGeneration == generation else {
            return false
        }

        if isAppending {
            var seenIds = Set(entries.map { $0.id.lowercased() })
            for entry in response.data {
                let normalizedId = entry.id.lowercased()
                if seenIds.insert(normalizedId).inserted {
                    entries.append(entry)
                }
            }
        } else {
            var seenIds = Set<String>()
            var deduplicated: [FamilyAlbumEntryDto] = []
            deduplicated.reserveCapacity(response.data.count)
            for entry in response.data {
                let normalizedId = entry.id.lowercased()
                if seenIds.insert(normalizedId).inserted {
                    deduplicated.append(entry)
                }
            }
            entries = deduplicated
        }

        contributorEntryCount = max(0, response.contributorEntryCount)
        viewerRole = response.viewerRole
        canPublishPublicly = response.viewerRole == .owner ? response.canPublishPublicly : false

        let trimmedCursor = response.nextCursor?.trimmingCharacters(in: .whitespacesAndNewlines)
        nextCursor = (trimmedCursor?.isEmpty == false) ? trimmedCursor : nil
        hasMore = response.hasMore && nextCursor != nil
        isLoading = false
        isLoadingMore = false
        errorMessage = nil
        return true
    }

    /// Records a network or authorization error without fabricating placeholder data.
    mutating func applyFailure(
        _ message: String,
        isAppending: Bool = false,
        forAccountId accountId: UUID,
        petId targetPetId: UUID? = nil,
        generation: UInt64
    ) {
        guard ownerAccountId == accountId,
              requestGeneration == generation else {
            return
        }
        if let targetPetId, self.petId != targetPetId {
            return
        }
        if isAppending {
            isLoadingMore = false
        } else {
            isLoading = false
        }
        errorMessage = message
    }

    /// Immediately marks the revoked member in local state, recalculates counts,
    /// bumps `requestGeneration` to reject stale in-flight GETs, and purges all cached
    /// private album entries if the active viewer is the revoked member.
    mutating func applyRevokedMember(memberUserId: Int, now: Date = Date()) {
        requestGeneration &+= 1
        isLoading = false
        isLoadingMore = false

        for index in members.indices where members[index].memberUserId == memberUserId {
            if members[index].status == .pending || members[index].status == .accepted {
                members[index].status = .revoked
                members[index].revokedAt = now
            }
        }

        let currentPetKey = petId?.uuidString.lowercased()
        for index in incomingInvites.indices where incomingInvites[index].memberUserId == memberUserId {
            let matchesPet = currentPetKey == nil || incomingInvites[index].petId.lowercased() == currentPetKey
            if matchesPet, incomingInvites[index].status == .pending || incomingInvites[index].status == .accepted {
                incomingInvites[index].status = .revoked
                incomingInvites[index].revokedAt = now
            }
        }

        recalculateMemberCounts(at: now)

        let revokedAccountUUID = RemoteIDMapper.userUUID(from: memberUserId)
        if let ownerAccountId, ownerAccountId == revokedAccountUUID {
            entries = []
            contributorEntryCount = 0
            viewerRole = nil
            canPublishPublicly = false
            nextCursor = nil
            hasMore = false
        }
    }

    /// Immediately clears all cached members, invites, and private album entries on
    /// account switch or sign-out and increments `requestGeneration`.
    mutating func resetForAccountChange(to newAccountId: UUID?) {
        if let newAccountId, newAccountId == ownerAccountId {
            return
        }
        clearAllCachedData()
        ownerAccountId = newAccountId
        petId = nil
        requestGeneration &+= 1
    }

    /// Immediately clears all cached members, invites, and private album entries when
    /// switching the active pet and increments `requestGeneration`.
    mutating func resetForPetChange(to newPetId: UUID?) {
        if let newPetId, newPetId == petId {
            return
        }
        clearAllCachedData()
        petId = newPetId
        requestGeneration &+= 1
    }

    /// Upserts a newly created or edited invite into local lists and updates counts.
    mutating func upsertInvite(_ invite: FamilyMemberInviteDto, now: Date = Date()) {
        let normalizedInviteId = invite.id.lowercased()
        if let currentPetId = petId, invite.petId.lowercased() == currentPetId.uuidString.lowercased() {
            if let existingIdx = members.firstIndex(where: { $0.id.lowercased() == normalizedInviteId }) {
                members[existingIdx] = invite
            } else {
                members.insert(invite, at: 0)
            }
        }
        if let ownerAccountId, invite.memberAccountUUID == ownerAccountId {
            if let existingIdx = incomingInvites.firstIndex(where: { $0.id.lowercased() == normalizedInviteId }) {
                incomingInvites[existingIdx] = invite
            } else {
                incomingInvites.insert(invite, at: 0)
            }
        }
        recalculateMemberCounts(at: now)
    }

    /// Upserts a created or updated private entry for the currently selected pet.
    mutating func upsertEntry(_ entry: FamilyAlbumEntryDto) {
        if let currentPetId = petId, entry.petId.lowercased() != currentPetId.uuidString.lowercased() {
            return
        }
        let normalizedId = entry.id.lowercased()
        if let existingIdx = entries.firstIndex(where: { $0.id.lowercased() == normalizedId }) {
            entries[existingIdx] = entry
        } else {
            entries.insert(entry, at: 0)
            if !entry.isOwnerEntry {
                contributorEntryCount += 1
            }
        }
    }

    /// Removes a deleted entry immediately and bumps `requestGeneration` so stale GETs cannot restore it.
    @discardableResult
    mutating func removeEntry(entryId: String) -> Bool {
        let target = entryId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !target.isEmpty else { return false }

        var removedContributorEntry = false
        var removedAny = false
        entries.removeAll { entry in
            let matches = entry.id.lowercased() == target
            if matches {
                removedAny = true
                if !entry.isOwnerEntry {
                    removedContributorEntry = true
                }
            }
            return matches
        }
        if removedAny {
            requestGeneration &+= 1
            if removedContributorEntry {
                contributorEntryCount = max(0, contributorEntryCount - 1)
            }
        }
        return removedAny
    }

    // MARK: - Private Helpers

    private mutating func clearAllCachedData() {
        members = []
        incomingInvites = []
        entries = []
        activeContributorCount = 0
        pendingInviteCount = 0
        incomingPendingCount = 0
        contributorEntryCount = 0
        viewerRole = nil
        canPublishPublicly = false
        nextCursor = nil
        hasMore = false
        isLoading = false
        isLoadingMore = false
        errorMessage = nil
    }

    private mutating func recalculateMemberCounts(at now: Date) {
        activeContributorCount = members.filter { $0.status == .accepted }.count
        pendingInviteCount = members.filter { $0.isActivePending(at: now) }.count
        incomingPendingCount = incomingInvites.filter { $0.isActivePending(at: now) }.count
    }

    private static func deduplicateInvites(_ raw: [FamilyMemberInviteDto]) -> [FamilyMemberInviteDto] {
        var seenIds = Set<String>()
        var result: [FamilyMemberInviteDto] = []
        result.reserveCapacity(raw.count)
        for invite in raw {
            let normalizedId = invite.id.lowercased()
            if seenIds.insert(normalizedId).inserted {
                result.append(invite)
            }
        }
        return result
    }
}
