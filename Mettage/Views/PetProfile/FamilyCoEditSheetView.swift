import SwiftUI
import PhotosUI
import UIKit

private enum FamilyCoEditTab: String, Identifiable {
    case album
    case members
    case incoming

    var id: String { rawValue }
}

/// Family co-edit album management & private contribution sheet for a pet.
/// Strictly enforces private-only family additions, owner-only member management,
/// immediate revocation purging, and zero cross-account / cross-pet leakage.
struct FamilyCoEditSheetView: View {
    let pet: Pet
    let session: AppSession
    let repo: DataRepository

    @Environment(\.dismiss) private var dismiss

    @State private var state = FamilyCoEditAlbumState()
    @State private var selectedTab: FamilyCoEditTab = .album
    @State private var entriesAccessDenied: Bool = false

    // Owner invite & revoke states
    @State private var inviteIdentifierInput: String = ""
    @State private var isSendingInvite: Bool = false
    @State private var inviteFeedbackError: String? = nil
    @State private var revokingMemberUserId: Int? = nil
    @State private var pendingRevokeInvite: FamilyMemberInviteDto? = nil

    // Incoming invite response state
    @State private var respondingInviteId: String? = nil

    // Private entry composer states
    @State private var draftCaption: String = ""
    @State private var draftMediaItems: [PostMediaItem] = []
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var showManualURLField: Bool = false
    @State private var manualPhotoURLInput: String = ""
    @State private var isUploadingPhotos: Bool = false
    @State private var isSubmittingEntry: Bool = false
    @State private var composerErrorMessage: String? = nil

    // Entry edit / delete states
    @State private var editingEntry: FamilyAlbumEntryDto? = nil
    @State private var editingCaptionText: String = ""
    @State private var isSavingEdit: Bool = false
    @State private var editErrorMessage: String? = nil
    @State private var pendingDeleteEntry: FamilyAlbumEntryDto? = nil
    @State private var deletingEntryId: String? = nil

    private var remoteRepo: RemoteAPIRepository? {
        repo as? RemoteAPIRepository
    }

    private var isPetOwner: Bool {
        if state.viewerRole == .owner {
            return true
        }
        return session.isLoggedIn && session.currentUserId == pet.ownerId
    }

    private var availableTabs: [FamilyCoEditTab] {
        isPetOwner ? [.album, .members, .incoming] : [.album, .incoming]
    }

    private var canContribute: Bool {
        guard session.isLoggedIn, remoteRepo != nil, !entriesAccessDenied else {
            return false
        }
        guard let role = state.viewerRole else {
            return false
        }
        return FamilyCoEditPolicy.canSubmitEntry(
            role: role,
            requestedVisibilityRaw: FamilyCoEditPolicy.requiredVisibility,
            isRevoked: false,
            isBlocked: false
        )
    }

    private var canSubmitDraft: Bool {
        canContribute
            && !isUploadingPhotos
            && !isSubmittingEntry
            && FamilyCoEditPolicy.canSubmitEntryContent(
                caption: draftCaption,
                mediaItems: draftMediaItems
            )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                    FamilyPrivacyNoticeBanner(isChinese: session.isChinese)

                    if !session.isLoggedIn {
                        FamilyCoEditUnavailableCard(
                            isGuest: true,
                            isChinese: session.isChinese,
                            onSignIn: {
                                dismiss()
                                session.showLoginSheet = true
                            }
                        )
                    } else if remoteRepo == nil {
                        FamilyCoEditUnavailableCard(
                            isGuest: false,
                            isChinese: session.isChinese,
                            onSignIn: nil
                        )
                    } else {
                        authenticatedContent
                    }
                }
                .padding(.horizontal, Theme.Spacing.base)
                .padding(.top, Theme.Spacing.md)
                .padding(.bottom, Theme.Spacing.xl)
            }
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle(session.t("\(pet.nickname) · 家人共编", "\(pet.nickname) · Family Co-Edit"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarBackground(Theme.canvas, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text(session.t("关闭", "Close"))
                            .font(Theme.Typography.label)
                            .foregroundStyle(Theme.inkPrimary)
                    }
                }
                if session.isLoggedIn, remoteRepo != nil {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            Task { await loadAll() }
                        } label: {
                            if state.isLoading {
                                ProgressView()
                                    .tint(Theme.action)
                            } else {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Theme.action)
                            }
                        }
                        .disabled(state.isLoading)
                        .accessibilityLabel(session.t("刷新家庭共编", "Refresh family co-edit"))
                    }
                }
            }
            .refreshable {
                await loadAll()
            }
        }
        .onChange(of: session.currentUserId, initial: true) { _, newUserId in
            handleAccountChange(newUserId)
        }
        .onChange(of: pet.id) { _, newPetId in
            handlePetChange(newPetId)
        }
        .onChange(of: session.dataVersion) { _, _ in
            handleExternalDataChange()
        }
        .onChange(of: session.postsVersion) { _, _ in
            handleExternalDataChange()
        }
        .onChange(of: selectedPhotoItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            Task { await uploadPickedPhotos(newItems) }
        }
        .sheet(item: $editingEntry) { entry in
            FamilyEntryEditSheet(
                petName: pet.nickname,
                caption: $editingCaptionText,
                isSaving: isSavingEdit,
                errorMessage: editErrorMessage,
                isChinese: session.isChinese,
                onCancel: {
                    editingEntry = nil
                    editErrorMessage = nil
                },
                onSave: {
                    Task { await saveEditedCaption(for: entry) }
                }
            )
            .presentationDetents([.medium])
        }
        .confirmationDialog(
            session.t("确认撤销协编资格？", "Revoke family access?"),
            isPresented: Binding(
                get: { pendingRevokeInvite != nil },
                set: { if !$0 { pendingRevokeInvite = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let target = pendingRevokeInvite {
                Button(session.t("立即撤销", "Revoke Now"), role: .destructive) {
                    Task { await revokeMember(target) }
                }
            }
            Button(session.t("取消", "Cancel"), role: .cancel) {
                pendingRevokeInvite = nil
            }
        } message: {
            Text(
                session.t(
                    "撤销后，对方将立即失去读取与补充私密家庭相册的权限。",
                    "Once revoked, they immediately lose access to view or add to this private family album."
                )
            )
        }
        .confirmationDialog(
            session.t("确认删除这条家庭记录？", "Delete this family entry?"),
            isPresented: Binding(
                get: { pendingDeleteEntry != nil },
                set: { if !$0 { pendingDeleteEntry = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let target = pendingDeleteEntry {
                Button(session.t("删除", "Delete"), role: .destructive) {
                    Task { await deleteEntry(target) }
                }
            }
            Button(session.t("取消", "Cancel"), role: .cancel) {
                pendingDeleteEntry = nil
            }
        } message: {
            Text(
                session.t(
                    "删除后将从家庭共编相册中移除，无法恢复。",
                    "This entry will be removed from the family co-edit album."
                )
            )
        }
    }

    // MARK: - Authenticated Content

    @ViewBuilder
    private var authenticatedContent: some View {
        FamilyCoEditTabBar(
            tabs: availableTabs,
            selectedTab: $selectedTab,
            entriesCount: state.entries.count,
            membersBadgeCount: state.activeContributorCount + state.pendingInviteCount,
            incomingPendingCount: state.incomingPendingCount,
            isChinese: session.isChinese
        )

        if let errorMessage = state.errorMessage {
            FamilyInlineErrorBanner(
                message: errorMessage,
                retryLabel: session.t("重试", "Retry"),
                onRetry: { Task { await loadAll() } }
            )
        }

        switch selectedTab {
        case .album:
            albumSection
        case .members:
            if isPetOwner {
                membersSection
            } else {
                nonOwnerMembersNotice
            }
        case .incoming:
            incomingInvitesSection
        }
    }

    // MARK: - Section 1: Family Album Entries & Private Composer

    @ViewBuilder
    private var albumSection: some View {
        if canContribute {
            FamilyAlbumComposerCard(
                caption: $draftCaption,
                mediaItems: draftMediaItems,
                selectedPhotoItems: $selectedPhotoItems,
                showManualURLField: $showManualURLField,
                manualPhotoURLInput: $manualPhotoURLInput,
                isUploadingPhotos: isUploadingPhotos,
                isSubmitting: isSubmittingEntry,
                canSubmit: canSubmitDraft,
                errorMessage: composerErrorMessage,
                isChinese: session.isChinese,
                onAddManualURL: addManualPhotoURL,
                onRemoveMedia: removeDraftMedia,
                onSubmit: { Task { await submitNewEntry() } }
            )
        }

        if state.isLoading && state.entries.isEmpty && !entriesAccessDenied {
            loadingCard
        } else if entriesAccessDenied {
            accessDeniedEntriesCard
        } else if state.entries.isEmpty {
            emptyEntriesCard
        } else {
            albumSummaryHeader
            LazyVStack(spacing: Theme.Spacing.md) {
                ForEach(state.entries) { entry in
                    FamilyAlbumEntryCard(
                        entry: entry,
                        canEdit: canEdit(entry),
                        canDelete: canDelete(entry),
                        isDeleting: deletingEntryId == entry.id,
                        isChinese: session.isChinese,
                        onEdit: {
                            editingEntry = entry
                            editingCaptionText = entry.caption
                            editErrorMessage = nil
                        },
                        onDelete: {
                            pendingDeleteEntry = entry
                        }
                    )
                }

                if state.hasMore {
                    loadMoreEntriesButton
                }
            }
        }
    }

    private var albumSummaryHeader: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Label(
                session.t(
                    "共 \(state.entries.count) 条私密记录",
                    "\(state.entries.count) private entries"
                ),
                systemImage: "lock.fill"
            )
            .font(Theme.Typography.metaSemibold)
            .foregroundStyle(Theme.action)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Theme.tint, in: Capsule())

            if state.contributorEntryCount > 0 {
                Text(
                    session.t(
                        "含家人补充 \(state.contributorEntryCount) 条",
                        "\(state.contributorEntryCount) by family"
                    )
                )
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.inkSecondary)
            }
            Spacer()
        }
    }

    private var loadMoreEntriesButton: some View {
        Button {
            Task { await loadMoreEntries() }
        } label: {
            HStack(spacing: Theme.Spacing.sm) {
                if state.isLoadingMore {
                    ProgressView()
                        .tint(Theme.action)
                } else {
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: 14, weight: .semibold))
                }
                Text(
                    state.isLoadingMore
                        ? session.t("正在加载更多…", "Loading more…")
                        : session.t("加载更多记录", "Load More Entries")
                )
                .font(Theme.Typography.label)
            }
            .foregroundStyle(Theme.action)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.98))
        .disabled(state.isLoadingMore)
    }

    private var loadingCard: some View {
        VStack(spacing: Theme.Spacing.md) {
            ProgressView()
                .tint(Theme.action)
            Text(session.t("正在加载家庭共编相册…", "Loading family co-edit album…"))
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.inkSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Theme.Spacing.xl)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }

    private var accessDeniedEntriesCard: some View {
        VStack(spacing: Theme.Spacing.md) {
            Image(systemName: "lock.shield")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(Theme.action)
            Text(session.t("暂无该宠物的家庭共编访问权限", "No access to this private family album"))
                .font(Theme.Typography.title)
                .foregroundStyle(Theme.inkPrimary)
                .multilineTextAlignment(.center)
            Text(
                session.t(
                    "仅宠物主人及已接受邀请且未撤销的家人可查看和补充私密相册。若你收到了邀请，可前往「收到邀请」接受。",
                    "Only the pet owner and active invited family members can view or add private photos. Check Incoming Invites if you have a pending invite."
                )
            )
            .font(Theme.Typography.meta)
            .foregroundStyle(Theme.inkSecondary)
            .multilineTextAlignment(.center)

            if state.incomingPendingCount > 0 {
                Button {
                    selectedTab = .incoming
                } label: {
                    Text(
                        session.t(
                            "查看收到的邀请 (\(state.incomingPendingCount))",
                            "View Incoming Invites (\(state.incomingPendingCount))"
                        )
                    )
                    .font(Theme.Typography.label)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Theme.action, in: Capsule())
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.96))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(Theme.Spacing.lg)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }

    private var emptyEntriesCard: some View {
        VStack(spacing: Theme.Spacing.md) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(Theme.action.opacity(0.8))
            Text(session.t("还没有家庭补充记录", "No family moments yet"))
                .font(Theme.Typography.title)
                .foregroundStyle(Theme.inkPrimary)
            Text(
                session.t(
                    "受邀家人与主人可以在上方补充仅家庭可见的私密照片与说明。",
                    "The owner and accepted family members can add private photos and notes above."
                )
            )
            .font(Theme.Typography.meta)
            .foregroundStyle(Theme.inkSecondary)
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(Theme.Spacing.lg)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }

    // MARK: - Section 2: Owner Members & Invites Management

    @ViewBuilder
    private var membersSection: some View {
        FamilyInviteComposerCard(
            identifier: $inviteIdentifierInput,
            isSending: isSendingInvite,
            errorMessage: inviteFeedbackError,
            activeCount: state.activeContributorCount,
            pendingCount: state.pendingInviteCount,
            isChinese: session.isChinese,
            onSend: { Task { await sendInvite() } }
        )

        if state.isLoading && state.members.isEmpty {
            loadingCard
        } else if state.members.isEmpty {
            VStack(spacing: Theme.Spacing.sm) {
                Image(systemName: "person.2")
                    .font(.system(size: 32, weight: .light))
                    .foregroundStyle(Theme.action.opacity(0.8))
                Text(session.t("还没有邀请家庭成员", "No family members invited yet"))
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.inkPrimary)
                Text(
                    session.t(
                        "输入家人的注册邮箱或 @handle 发起邀请，对方接受后即可补充私密照片。",
                        "Enter a family member's email or @handle to invite them to add private photos."
                    )
                )
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.inkSecondary)
                .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(Theme.Spacing.lg)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .mettageCardShadow()
        } else {
            LazyVStack(spacing: Theme.Spacing.md) {
                ForEach(state.members) { invite in
                    FamilyMemberRowCard(
                        invite: invite,
                        isRevoking: revokingMemberUserId == invite.memberUserId,
                        isChinese: session.isChinese,
                        onRevoke: {
                            pendingRevokeInvite = invite
                        }
                    )
                }
            }
        }
    }

    private var nonOwnerMembersNotice: some View {
        VStack(spacing: Theme.Spacing.sm) {
            Image(systemName: "person.badge.shield.checkmark")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(Theme.action)
            Text(session.t("仅宠物主人可管理家庭成员与邀请", "Only the pet owner can manage family members"))
                .font(Theme.Typography.label)
                .foregroundStyle(Theme.inkPrimary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(Theme.Spacing.lg)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }

    // MARK: - Section 3: Incoming Family Invites

    @ViewBuilder
    private var incomingInvitesSection: some View {
        if state.isLoading && state.incomingInvites.isEmpty {
            loadingCard
        } else if state.incomingInvites.isEmpty {
            VStack(spacing: Theme.Spacing.sm) {
                Image(systemName: "envelope.open")
                    .font(.system(size: 32, weight: .light))
                    .foregroundStyle(Theme.action.opacity(0.8))
                Text(session.t("暂无收到的家庭邀请", "No incoming family invites"))
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.inkPrimary)
                Text(
                    session.t(
                        "当其他宠物主人邀请你加入家庭共编时，会在这里显示并可一键接受或拒绝。",
                        "When a pet owner invites you to co-edit a private album, it will appear here."
                    )
                )
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.inkSecondary)
                .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(Theme.Spacing.lg)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .mettageCardShadow()
        } else {
            LazyVStack(spacing: Theme.Spacing.md) {
                ForEach(state.incomingInvites) { invite in
                    FamilyIncomingInviteCard(
                        invite: invite,
                        viewerUserId: state.viewerServerUserId ?? 0,
                        isResponding: respondingInviteId == invite.id,
                        isChinese: session.isChinese,
                        onAccept: {
                            Task { await respondToInvite(invite, action: .accept) }
                        },
                        onDecline: {
                            Task { await respondToInvite(invite, action: .decline) }
                        }
                    )
                }
            }
        }
    }

    // MARK: - Policy Checks

    private func canEdit(_ entry: FamilyAlbumEntryDto) -> Bool {
        guard let actorId = state.viewerServerUserId else { return false }
        let isRevoked = state.viewerRole == nil && !isPetOwner
        return FamilyCoEditPolicy.canEditEntry(
            entryAuthorUserId: entry.addedByUserId,
            actorUserId: actorId,
            isRevoked: isRevoked,
            isBlocked: false
        )
    }

    private func canDelete(_ entry: FamilyAlbumEntryDto) -> Bool {
        guard let actorId = state.viewerServerUserId else { return false }
        let ownerId = RemoteIDMapper.serverUserId(from: pet.ownerId)
            ?? (state.viewerRole == .owner ? actorId : 0)
        let isRevoked = state.viewerRole == nil && !isPetOwner
        return FamilyCoEditPolicy.canDeleteEntry(
            entryAuthorUserId: entry.addedByUserId,
            ownerUserId: ownerId,
            actorUserId: actorId,
            isRevoked: isRevoked,
            isBlocked: false
        )
    }

    // MARK: - Lifecycle & Scope Reset

    private func clearTransientUIState() {
        entriesAccessDenied = false
        inviteIdentifierInput = ""
        inviteFeedbackError = nil
        isSendingInvite = false
        revokingMemberUserId = nil
        pendingRevokeInvite = nil
        respondingInviteId = nil
        draftCaption = ""
        draftMediaItems = []
        selectedPhotoItems = []
        showManualURLField = false
        manualPhotoURLInput = ""
        isUploadingPhotos = false
        isSubmittingEntry = false
        composerErrorMessage = nil
        editingEntry = nil
        editingCaptionText = ""
        isSavingEdit = false
        editErrorMessage = nil
        pendingDeleteEntry = nil
        deletingEntryId = nil
    }

    private func handleAccountChange(_ newUserId: UUID?) {
        clearTransientUIState()
        state.resetForAccountChange(to: newUserId)
        if newUserId != nil {
            state.resetForPetChange(to: pet.id)
        }
        if !isPetOwner && selectedTab == .members {
            selectedTab = .album
        }
        if state.canLoadPetAlbum(isLoggedIn: session.isLoggedIn, hasRemoteRepository: remoteRepo != nil) {
            Task { await loadAll() }
        }
    }

    private func handlePetChange(_ newPetId: UUID) {
        clearTransientUIState()
        state.resetForPetChange(to: newPetId)
        if !isPetOwner && selectedTab == .members {
            selectedTab = .album
        }
        if state.canLoadPetAlbum(isLoggedIn: session.isLoggedIn, hasRemoteRepository: remoteRepo != nil) {
            Task { await loadAll() }
        }
    }

    private func handleExternalDataChange() {
        entriesAccessDenied = false
        editingEntry = nil
        pendingDeleteEntry = nil
        pendingRevokeInvite = nil
        editErrorMessage = nil
        composerErrorMessage = nil
        inviteFeedbackError = nil

        if let currentUserId = session.currentUserId {
            if state.ownerAccountId != currentUserId {
                state.resetForAccountChange(to: currentUserId)
            } else {
                state.resetForPetChange(to: nil)
            }
            state.resetForPetChange(to: pet.id)
            if !isPetOwner && selectedTab == .members {
                selectedTab = .album
            }
            if state.canLoadPetAlbum(isLoggedIn: session.isLoggedIn, hasRemoteRepository: remoteRepo != nil) {
                Task { await loadAll() }
            }
        } else {
            state.resetForAccountChange(to: nil)
        }
    }

    // MARK: - Networking Actions

    private func loadAll() async {
        guard let remoteRepo,
              let accountId = session.currentUserId else {
            return
        }
        let targetPetId = pet.id
        if state.ownerAccountId != accountId {
            state.resetForAccountChange(to: accountId)
        }
        if state.petId != targetPetId {
            state.resetForPetChange(to: targetPetId)
        }
        guard let generation = state.beginLoading(isAppending: false) else {
            return
        }

        let ownerCheck = isPetOwner

        async let incomingTask = fetchIncomingResult(using: remoteRepo)
        async let membersTask = fetchMembersResult(using: remoteRepo, petId: targetPetId, isOwner: ownerCheck)
        async let entriesTask = fetchEntriesResult(using: remoteRepo, petId: targetPetId)

        let incomingResult = await incomingTask
        let membersResult = await membersTask
        let entriesResult = await entriesTask

        guard state.ownerAccountId == accountId,
              state.petId == targetPetId else {
            return
        }

        // Revocation / access denial always wins even if pagination or another refresh raced ahead.
        let incomingReportsRevocationForPet: Bool = {
            guard !ownerCheck, case .success(let incomingResponse) = incomingResult else {
                return false
            }
            let matching = incomingResponse.data.filter { $0.petUUID == targetPetId }
            guard !matching.isEmpty else { return false }
            let hasAccepted = matching.contains { $0.status == .accepted }
            let hasRevokedOrDeclined = matching.contains { $0.status == .revoked || $0.status == .declined }
            return !hasAccepted && hasRevokedOrDeclined
        }()

        let entriesDenied: Bool = {
            if case .failure(let entriesError) = entriesResult {
                return isAccessDeniedError(entriesError)
            }
            return false
        }()

        if entriesDenied || incomingReportsRevocationForPet {
            purgePrivateEntriesAfterAccessLoss(targetPetId: targetPetId)
            if let cleanGeneration = state.beginLoading(isAppending: false) {
                _ = applySecondaryResults(
                    incomingResult: incomingResult,
                    membersResult: membersResult,
                    accountId: accountId,
                    petId: targetPetId,
                    generation: cleanGeneration
                )
                state.isLoading = false
            }
            return
        }

        guard state.requestGeneration == generation else {
            return
        }

        var firstError: String?

        switch entriesResult {
        case .success(let entriesResponse):
            entriesAccessDenied = false
            state.applyEntries(
                entriesResponse,
                isAppending: false,
                forAccountId: accountId,
                petId: targetPetId,
                generation: generation
            )
        case .failure(let error):
            firstError = friendlyErrorMessage(error)
        }

        if let secondaryError = applySecondaryResults(
            incomingResult: incomingResult,
            membersResult: membersResult,
            accountId: accountId,
            petId: targetPetId,
            generation: generation
        ), firstError == nil {
            firstError = secondaryError
        }

        if let firstError {
            state.applyFailure(
                firstError,
                isAppending: false,
                forAccountId: accountId,
                petId: targetPetId,
                generation: generation
            )
        } else {
            state.isLoading = false
        }
    }

    private func fetchIncomingResult(
        using remoteRepo: RemoteAPIRepository
    ) async -> Result<IncomingFamilyInvitesResponseDto, Error> {
        do {
            return .success(try await remoteRepo.fetchIncomingFamilyInvites())
        } catch {
            return .failure(error)
        }
    }

    private func fetchMembersResult(
        using remoteRepo: RemoteAPIRepository,
        petId: UUID,
        isOwner: Bool
    ) async -> Result<FamilyMembersListResponseDto, Error>? {
        guard isOwner else { return nil }
        do {
            return .success(try await remoteRepo.fetchFamilyMembers(petId: petId))
        } catch {
            return .failure(error)
        }
    }

    private func fetchEntriesResult(
        using remoteRepo: RemoteAPIRepository,
        petId: UUID
    ) async -> Result<FamilyAlbumEntriesResponseDto, Error> {
        do {
            return .success(
                try await remoteRepo.fetchFamilyAlbumEntries(petId: petId, limit: 20, cursor: nil)
            )
        } catch {
            return .failure(error)
        }
    }

    @discardableResult
    private func applySecondaryResults(
        incomingResult: Result<IncomingFamilyInvitesResponseDto, Error>,
        membersResult: Result<FamilyMembersListResponseDto, Error>?,
        accountId: UUID,
        petId targetPetId: UUID,
        generation: UInt64
    ) -> String? {
        var firstError: String?

        switch incomingResult {
        case .success(let incomingResponse):
            state.applyIncomingInvites(
                incomingResponse,
                forAccountId: accountId,
                petId: targetPetId,
                generation: generation
            )
        case .failure(let error):
            firstError = friendlyErrorMessage(error)
        }

        if let membersResult {
            switch membersResult {
            case .success(let membersResponse):
                state.applyMembers(
                    membersResponse,
                    forAccountId: accountId,
                    petId: targetPetId,
                    generation: generation
                )
            case .failure(let error):
                if !isAccessDeniedError(error), firstError == nil {
                    firstError = friendlyErrorMessage(error)
                }
            }
        }

        return firstError
    }

    private func loadMoreEntries() async {
        guard let remoteRepo,
              let accountId = session.currentUserId,
              let cursor = state.nextCursor,
              let generation = state.beginLoading(isAppending: true) else {
            return
        }
        let targetPetId = pet.id
        do {
            let response = try await remoteRepo.fetchFamilyAlbumEntries(
                petId: targetPetId,
                limit: 20,
                cursor: cursor
            )
            state.applyEntries(
                response,
                isAppending: true,
                forAccountId: accountId,
                petId: targetPetId,
                generation: generation
            )
        } catch {
            if isAccessDeniedError(error) {
                purgePrivateEntriesAfterAccessLoss(targetPetId: targetPetId)
                return
            }
            state.applyFailure(
                friendlyErrorMessage(error),
                isAppending: true,
                forAccountId: accountId,
                petId: targetPetId,
                generation: generation
            )
        }
    }

    private func sendInvite() async {
        guard let remoteRepo, isPetOwner, !isSendingInvite else { return }
        let trimmed = inviteIdentifierInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            inviteFeedbackError = session.t(
                "请输入家人的邮箱或 @handle",
                "Please enter a family member's email or @handle"
            )
            return
        }

        let scopeAccountId = session.currentUserId
        let scopePetId = pet.id
        isSendingInvite = true
        inviteFeedbackError = nil
        defer { isSendingInvite = false }

        do {
            let created = try await remoteRepo.createFamilyInvite(
                petId: scopePetId,
                memberIdentifier: trimmed
            )
            guard session.currentUserId == scopeAccountId, pet.id == scopePetId else { return }
            state.upsertInvite(created)
            inviteIdentifierInput = ""
            session.hapticSuccessCount &+= 1
            session.showToast(
                icon: "person.badge.plus",
                text: session.t("已发送家庭共编邀请", "Family invite sent"),
                tint: Theme.action
            )
        } catch {
            guard session.currentUserId == scopeAccountId, pet.id == scopePetId else { return }
            inviteFeedbackError = friendlyErrorMessage(error)
        }
    }

    private func revokeMember(_ invite: FamilyMemberInviteDto) async {
        guard let remoteRepo, isPetOwner, revokingMemberUserId == nil else { return }
        let scopeAccountId = session.currentUserId
        let scopePetId = pet.id
        pendingRevokeInvite = nil
        revokingMemberUserId = invite.memberUserId
        defer { revokingMemberUserId = nil }

        do {
            _ = try await remoteRepo.revokeFamilyMember(
                petId: scopePetId,
                memberUserId: invite.memberUserId
            )
            guard session.currentUserId == scopeAccountId, pet.id == scopePetId else { return }
            state.applyRevokedMember(memberUserId: invite.memberUserId)
            session.hapticSuccessCount &+= 1
            session.showToast(
                icon: "person.fill.xmark",
                text: session.t("已撤销协编资格", "Family access revoked"),
                tint: Theme.action
            )
        } catch {
            guard session.currentUserId == scopeAccountId, pet.id == scopePetId else { return }
            session.showToast(
                icon: "exclamationmark.triangle.fill",
                text: friendlyErrorMessage(error),
                tint: Theme.accentHeart
            )
        }
    }

    private func respondToInvite(_ invite: FamilyMemberInviteDto, action: FamilyInviteRespondAction) async {
        guard let remoteRepo, respondingInviteId == nil else { return }
        let viewerId = state.viewerServerUserId ?? 0
        guard FamilyCoEditPolicy.canRespondInvite(
            invite: invite,
            actorUserId: viewerId,
            action: action,
            isBlocked: false
        ) else {
            session.showToast(
                icon: "clock.badge.exclamationmark",
                text: session.t("该邀请已失效或无法操作", "This invite is expired or unavailable"),
                tint: Theme.accentHeart
            )
            return
        }

        let scopeAccountId = session.currentUserId
        let scopePetId = pet.id
        respondingInviteId = invite.id
        defer { respondingInviteId = nil }

        do {
            let updated = try await remoteRepo.respondFamilyInvite(
                inviteId: invite.id,
                action: action
            )
            guard session.currentUserId == scopeAccountId else { return }
            state.upsertInvite(updated)
            session.hapticSuccessCount &+= 1
            session.showToast(
                icon: action == .accept ? "checkmark.circle.fill" : "xmark.circle.fill",
                text: action == .accept
                    ? session.t("已加入私密家庭共编", "Joined private family album")
                    : session.t("已拒绝家庭邀请", "Family invite declined"),
                tint: Theme.action
            )
            if action == .accept && updated.petId.lowercased() == scopePetId.uuidString.lowercased() {
                entriesAccessDenied = false
                await loadAll()
            }
        } catch {
            guard session.currentUserId == scopeAccountId else { return }
            session.showToast(
                icon: "exclamationmark.triangle.fill",
                text: friendlyErrorMessage(error),
                tint: Theme.accentHeart
            )
            await loadAll()
        }
    }

    private func uploadPickedPhotos(_ items: [PhotosPickerItem]) async {
        let remainingSlots = max(0, FamilyCoEditPolicy.maxMediaItemsPerEntry - draftMediaItems.count)
        guard remainingSlots > 0 else {
            selectedPhotoItems = []
            return
        }

        let scopeAccountId = session.currentUserId
        let scopePetId = pet.id
        let scopeGeneration = state.requestGeneration

        isUploadingPhotos = true
        composerErrorMessage = nil
        defer {
            isUploadingPhotos = false
            selectedPhotoItems = []
        }

        var uploaded: [PostMediaItem] = []
        var uploadFailedCount = 0

        for item in items.prefix(remainingSlots) {
            guard session.currentUserId == scopeAccountId,
                  pet.id == scopePetId,
                  !entriesAccessDenied,
                  state.requestGeneration == scopeGeneration else {
                return
            }
            guard let data = try? await item.loadTransferable(type: Data.self) else {
                uploadFailedCount += 1
                continue
            }
            guard session.currentUserId == scopeAccountId,
                  pet.id == scopePetId,
                  !entriesAccessDenied,
                  state.requestGeneration == scopeGeneration else {
                return
            }
            do {
                let media = try await session.mediaUploader.uploadImageData(data)
                uploaded.append(media)
            } catch {
                uploadFailedCount += 1
            }
        }

        guard session.currentUserId == scopeAccountId,
              pet.id == scopePetId,
              state.requestGeneration == scopeGeneration else {
            return
        }

        if !uploaded.isEmpty {
            let maxCount = FamilyCoEditPolicy.maxMediaItemsPerEntry
            let available = max(0, maxCount - draftMediaItems.count)
            draftMediaItems.append(contentsOf: uploaded.prefix(available))
        }
        if uploadFailedCount > 0 {
            composerErrorMessage = session.t(
                "有 \(uploadFailedCount) 张照片上传失败，请重试",
                "\(uploadFailedCount) photo(s) failed to upload. Please try again."
            )
        }
    }

    private func addManualPhotoURL() {
        let trimmed = manualPhotoURLInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard draftMediaItems.count < FamilyCoEditPolicy.maxMediaItemsPerEntry else {
            composerErrorMessage = session.t(
                "单条记录最多添加 \(FamilyCoEditPolicy.maxMediaItemsPerEntry) 张照片",
                "Up to \(FamilyCoEditPolicy.maxMediaItemsPerEntry) photos per entry"
            )
            return
        }
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else {
            composerErrorMessage = session.t(
                "请输入有效的 http(s) 图片链接",
                "Please enter a valid http(s) image URL"
            )
            return
        }

        draftMediaItems.append(.remoteURL(trimmed))
        manualPhotoURLInput = ""
        composerErrorMessage = nil
    }

    private func removeDraftMedia(_ id: String) {
        draftMediaItems.removeAll { $0.id == id }
    }

    private func submitNewEntry() async {
        guard let remoteRepo, canSubmitDraft else { return }
        let scopeAccountId = session.currentUserId
        let scopePetId = pet.id
        let writeGeneration = state.requestGeneration

        isSubmittingEntry = true
        composerErrorMessage = nil
        defer { isSubmittingEntry = false }

        do {
            let created = try await remoteRepo.createFamilyAlbumEntry(
                petId: scopePetId,
                caption: draftCaption,
                mediaItems: draftMediaItems,
                takenAt: Date()
            )
            guard session.currentUserId == scopeAccountId,
                  pet.id == scopePetId,
                  !entriesAccessDenied,
                  state.requestGeneration == writeGeneration else { return }
            state.upsertEntry(created)
            draftCaption = ""
            draftMediaItems = []
            manualPhotoURLInput = ""
            showManualURLField = false
            session.hapticSuccessCount &+= 1
            session.showToast(
                icon: "lock.fill",
                text: session.t("已补充仅家庭可见记录", "Private family entry added"),
                tint: Theme.action
            )
        } catch {
            guard session.currentUserId == scopeAccountId, pet.id == scopePetId else { return }
            if isAccessDeniedError(error) && !isPetOwner {
                purgePrivateEntriesAfterAccessLoss(targetPetId: scopePetId)
            }
            composerErrorMessage = friendlyErrorMessage(error)
        }
    }

    private func saveEditedCaption(for entry: FamilyAlbumEntryDto) async {
        guard let remoteRepo, !isSavingEdit else { return }
        let trimmed = editingCaptionText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty && entry.mediaItems.isEmpty {
            editErrorMessage = session.t("纯文字记录的说明不能为空", "Caption cannot be empty without photos")
            return
        }

        let scopeAccountId = session.currentUserId
        let scopePetId = pet.id
        let writeGeneration = state.requestGeneration
        isSavingEdit = true
        editErrorMessage = nil
        defer { isSavingEdit = false }

        do {
            let updated = try await remoteRepo.updateFamilyAlbumEntry(
                petId: scopePetId,
                entryId: entry.id,
                caption: trimmed
            )
            guard session.currentUserId == scopeAccountId,
                  pet.id == scopePetId,
                  !entriesAccessDenied,
                  state.requestGeneration == writeGeneration else { return }
            state.upsertEntry(updated)
            editingEntry = nil
            session.hapticSuccessCount &+= 1
            session.showToast(
                icon: "checkmark.circle.fill",
                text: session.t("已更新私密说明", "Private caption updated"),
                tint: Theme.action
            )
        } catch {
            guard session.currentUserId == scopeAccountId, pet.id == scopePetId else { return }
            if isAccessDeniedError(error) && !isPetOwner {
                editingEntry = nil
                purgePrivateEntriesAfterAccessLoss(targetPetId: scopePetId)
                session.showToast(
                    icon: "lock.slash.fill",
                    text: friendlyErrorMessage(error),
                    tint: Theme.accentHeart
                )
            } else {
                editErrorMessage = friendlyErrorMessage(error)
            }
        }
    }

    private func deleteEntry(_ entry: FamilyAlbumEntryDto) async {
        guard let remoteRepo, deletingEntryId == nil else { return }
        let scopeAccountId = session.currentUserId
        let scopePetId = pet.id
        pendingDeleteEntry = nil
        deletingEntryId = entry.id
        defer { deletingEntryId = nil }

        do {
            try await remoteRepo.deleteFamilyAlbumEntry(
                petId: scopePetId,
                entryId: entry.id
            )
            guard session.currentUserId == scopeAccountId, pet.id == scopePetId else { return }
            state.removeEntry(entryId: entry.id)
            session.hapticSuccessCount &+= 1
            session.showToast(
                icon: "trash.fill",
                text: session.t("已删除家庭记录", "Family entry deleted"),
                tint: Theme.action
            )
        } catch {
            guard session.currentUserId == scopeAccountId, pet.id == scopePetId else { return }
            if isAccessDeniedError(error) && !isPetOwner {
                purgePrivateEntriesAfterAccessLoss(targetPetId: scopePetId)
            }
            session.showToast(
                icon: "exclamationmark.triangle.fill",
                text: friendlyErrorMessage(error),
                tint: Theme.accentHeart
            )
        }
    }

    private func purgePrivateEntriesAfterAccessLoss(targetPetId: UUID) {
        entriesAccessDenied = true
        draftMediaItems = []
        draftCaption = ""
        manualPhotoURLInput = ""
        editingEntry = nil
        state.resetForPetChange(to: nil)
        state.resetForPetChange(to: targetPetId)
        AuthorizedImagePipeline.invalidateCache()
    }

    private func isAccessDeniedError(_ error: Error) -> Bool {
        if case let APIError.server(status, _) = error {
            return status == 403 || status == 404
        }
        return false
    }

    private func friendlyErrorMessage(_ error: Error) -> String {
        if let apiError = error as? APIError {
            switch apiError {
            case .unauthorized:
                return session.t("登录状态已过期，请重新登录", "Session expired. Please sign in again.")
            case .server(_, let message) where !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty:
                return message
            default:
                return apiError.localizedDescription
            }
        }
        return error.localizedDescription
    }
}

// MARK: - Subviews (Small Modular Structs for Fast SwiftUI Type-Checking)

private struct FamilyPrivacyNoticeBanner: View {
    let isChinese: Bool

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.md) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.action)
                .padding(8)
                .background(Theme.card, in: Circle())

            VStack(alignment: .leading, spacing: 4) {
                Text(isChinese ? "仅家庭私密可见 · 绝不默认公开" : "Family Private Only · Never Public by Default")
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.inkPrimary)
                Text(
                    isChinese
                        ? "家庭共编仅限受邀家人补充私密/家庭可见照片与说明，不默认授予公开权限，主人可随时撤销。"
                        : "Family co-edit only allows invited family members to add private/family-visible photos and captions. Public posting is never granted by default, and the owner can revoke access anytime."
                )
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Theme.Spacing.base)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tint, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.action.opacity(0.22), lineWidth: 1)
        )
    }
}

private struct FamilyCoEditTabBar: View {
    let tabs: [FamilyCoEditTab]
    @Binding var selectedTab: FamilyCoEditTab
    let entriesCount: Int
    let membersBadgeCount: Int
    let incomingPendingCount: Int
    let isChinese: Bool

    var body: some View {
        HStack(spacing: 4) {
            ForEach(tabs) { tab in
                let isSelected = selectedTab == tab
                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                        selectedTab = tab
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(tabTitle(tab))
                            .font(Theme.Typography.metaSemibold)
                            .lineLimit(1)
                        if let badge = badgeCount(for: tab), badge > 0 {
                            Text("\(badge)")
                                .font(.system(size: 11, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(isSelected ? Theme.action : .white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(isSelected ? Color.white : Theme.action, in: Capsule())
                        }
                    }
                    .foregroundStyle(isSelected ? .white : Theme.inkSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .padding(.horizontal, 8)
                    .background(isSelected ? Theme.action : Color.clear, in: Capsule())
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.97))
            }
        }
        .padding(4)
        .background(Theme.surfaceMuted, in: Capsule())
    }

    private func tabTitle(_ tab: FamilyCoEditTab) -> String {
        switch tab {
        case .album:
            return isChinese ? "共编相册" : "Album"
        case .members:
            return isChinese ? "家庭成员" : "Members"
        case .incoming:
            return isChinese ? "收到邀请" : "Invites"
        }
    }

    private func badgeCount(for tab: FamilyCoEditTab) -> Int? {
        switch tab {
        case .album:
            return entriesCount > 0 ? entriesCount : nil
        case .members:
            return membersBadgeCount > 0 ? membersBadgeCount : nil
        case .incoming:
            return incomingPendingCount > 0 ? incomingPendingCount : nil
        }
    }
}

private struct FamilyCoEditUnavailableCard: View {
    let isGuest: Bool
    let isChinese: Bool
    let onSignIn: (() -> Void)?

    var body: some View {
        VStack(spacing: Theme.Spacing.md) {
            Image(systemName: isGuest ? "person.crop.circle.badge.exclamationmark" : "icloud.slash")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(Theme.action)

            Text(
                isGuest
                    ? (isChinese ? "登录后使用家庭共编相册" : "Sign in to use Family Co-Edit")
                    : (isChinese ? "本地演示模式暂不支持家庭共编" : "Family Co-Edit requires server sync")
            )
            .font(Theme.Typography.title)
            .foregroundStyle(Theme.inkPrimary)
            .multilineTextAlignment(.center)

            Text(
                isGuest
                    ? (isChinese
                        ? "家庭邀请、成员权限管理与私密照片共编需要登录服务端账号后同步使用。"
                        : "Inviting family members, managing access, and adding private family photos require signing in to your account.")
                    : (isChinese
                        ? "当前处于离线/本地演示模式，连接服务端账号后即可邀请真实家人共同补充私密相册。"
                        : "You are currently in offline/local demo mode. Connect to the server with your account to invite family members and share private entries.")
            )
            .font(Theme.Typography.meta)
            .foregroundStyle(Theme.inkSecondary)
            .multilineTextAlignment(.center)

            if isGuest, let onSignIn {
                Button(action: onSignIn) {
                    Text(isChinese ? "立即登录" : "Sign In")
                        .font(Theme.Typography.label)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 10)
                        .background(Theme.action, in: Capsule())
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.96))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(Theme.Spacing.lg)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }
}

private struct FamilyInlineErrorBanner: View {
    let message: String
    let retryLabel: String
    let onRetry: () -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.accentHeart)
            Text(message)
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.inkPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(retryLabel, action: onRetry)
                .font(Theme.Typography.metaSemibold)
                .foregroundStyle(Theme.action)
        }
        .padding(Theme.Spacing.md)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
                .strokeBorder(Theme.accentHeart.opacity(0.28), lineWidth: 1)
        )
    }
}

private struct FamilyInviteComposerCard: View {
    @Binding var identifier: String
    let isSending: Bool
    let errorMessage: String?
    let activeCount: Int
    let pendingCount: Int
    let isChinese: Bool
    let onSend: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack {
                Text(isChinese ? "邀请家庭成员" : "Invite Family Member")
                    .font(Theme.Typography.title)
                    .foregroundStyle(Theme.inkPrimary)
                Spacer()
                Text(
                    isChinese
                        ? "已加入 \(activeCount) · 待接受 \(pendingCount)"
                        : "\(activeCount) active · \(pendingCount) pending"
                )
                .font(Theme.Typography.meta)
                .monospacedDigit()
                .foregroundStyle(Theme.inkSecondary)
            }

            HStack(spacing: Theme.Spacing.sm) {
                TextField(
                    isChinese ? "输入家人邮箱或 @handle" : "Family email or @handle",
                    text: $identifier
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(Theme.Typography.body)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))

                Button(action: onSend) {
                    Group {
                        if isSending {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Text(isChinese ? "邀请" : "Invite")
                                .font(Theme.Typography.label)
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(minWidth: 68)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Theme.action, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.96))
                .disabled(isSending || identifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.accentHeart)
            }

            Label(
                isChinese
                    ? "受邀家人默认仅获「私密补充」权限，无法公开发布或删除主人照片。"
                    : "Invited family members only receive private addition permissions—never public posting.",
                systemImage: "lock.fill"
            )
            .font(Theme.Typography.meta)
            .foregroundStyle(Theme.inkSecondary)
        }
        .padding(Theme.Spacing.base)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }
}

private struct FamilyMemberRowCard: View {
    let invite: FamilyMemberInviteDto
    let isRevoking: Bool
    let isChinese: Bool
    let onRevoke: () -> Void

    private var isExpiredPending: Bool {
        invite.status == .pending && invite.isExpired()
    }

    private var canRevoke: Bool {
        invite.status == .accepted || invite.status == .pending
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(alignment: .center, spacing: Theme.Spacing.md) {
                Circle()
                    .fill(Theme.tint)
                    .frame(width: 40, height: 40)
                    .overlay(
                        Text(String(displayTitle.prefix(1)).uppercased())
                            .font(Theme.Typography.label)
                            .foregroundStyle(Theme.action)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(displayTitle)
                            .font(Theme.Typography.label)
                            .foregroundStyle(Theme.inkPrimary)
                            .lineLimit(1)
                        FamilyInviteStatusBadge(
                            status: invite.status,
                            isExpired: isExpiredPending,
                            isChinese: isChinese
                        )
                    }
                    if let handle = invite.memberHandle, !handle.isEmpty {
                        Text(handle.hasPrefix("@") ? handle : "@\(handle)")
                            .font(Theme.Typography.meta)
                            .foregroundStyle(Theme.inkSecondary)
                    }
                }

                Spacer()

                if canRevoke {
                    Button(action: onRevoke) {
                        Group {
                            if isRevoking {
                                ProgressView()
                                    .tint(Theme.accentHeart)
                            } else {
                                Text(isChinese ? "撤销" : "Revoke")
                                    .font(Theme.Typography.metaSemibold)
                            }
                        }
                        .foregroundStyle(Theme.accentHeart)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Theme.accentHeart.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.95))
                    .disabled(isRevoking)
                }
            }

            HStack(spacing: Theme.Spacing.sm) {
                Label(
                    isChinese ? "仅私密补充 · 无公开权限" : "Private only · No public access",
                    systemImage: "lock.fill"
                )
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.inkSecondary)

                Spacer()

                if invite.status == .pending {
                    Text(
                        isExpiredPending
                            ? (isChinese ? "已过期" : "Expired")
                            : (isChinese
                                ? "有效期至 \(invite.expiresAt.shortYMD())"
                                : "Expires \(invite.expiresAt.shortYMD())")
                    )
                    .font(Theme.Typography.meta)
                    .monospacedDigit()
                    .foregroundStyle(isExpiredPending ? Theme.accentHeart : Theme.inkTertiary)
                } else {
                    Text(invite.invitedAt.shortYMD())
                        .font(Theme.Typography.meta)
                        .monospacedDigit()
                        .foregroundStyle(Theme.inkTertiary)
                }
            }
        }
        .padding(Theme.Spacing.base)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }

    private var displayTitle: String {
        let trimmed = invite.memberDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        if let handle = invite.memberHandle, !handle.isEmpty { return handle }
        return isChinese ? "家庭成员 #\(invite.memberUserId)" : "Family #\(invite.memberUserId)"
    }
}

private struct FamilyIncomingInviteCard: View {
    let invite: FamilyMemberInviteDto
    let viewerUserId: Int
    let isResponding: Bool
    let isChinese: Bool
    let onAccept: () -> Void
    let onDecline: () -> Void

    private var isExpiredPending: Bool {
        invite.status == .pending && invite.isExpired()
    }

    private var canAccept: Bool {
        FamilyCoEditPolicy.canRespondInvite(
            invite: invite,
            actorUserId: viewerUserId,
            action: .accept,
            isBlocked: false
        )
    }

    private var canDecline: Bool {
        FamilyCoEditPolicy.canRespondInvite(
            invite: invite,
            actorUserId: viewerUserId,
            action: .decline,
            isBlocked: false
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(alignment: .top, spacing: Theme.Spacing.sm) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(
                        invite.petName.isEmpty
                            ? (isChinese ? "宠物家庭相册邀请" : "Family Album Invite")
                            : (isChinese ? "「\(invite.petName)」家庭共编邀请" : "\(invite.petName) · Family Invite")
                    )
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.inkPrimary)

                    Text(
                        isChinese
                            ? "来自 \(ownerLabel) · 有效期至 \(invite.expiresAt.shortYMD())"
                            : "From \(ownerLabel) · Expires \(invite.expiresAt.shortYMD())"
                    )
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.inkSecondary)
                }

                Spacer()

                FamilyInviteStatusBadge(
                    status: invite.status,
                    isExpired: isExpiredPending,
                    isChinese: isChinese
                )
            }

            Label(
                isChinese
                    ? "接受后仅可补充该宠物的私密家庭照片与说明，不获得公开权限。"
                    : "Accepting allows adding private family-only photos and notes—never public posting.",
                systemImage: "lock.fill"
            )
            .font(Theme.Typography.meta)
            .foregroundStyle(Theme.inkSecondary)

            if invite.status == .pending {
                if isExpiredPending {
                    Text(
                        isChinese
                            ? "该邀请已过期，请联系主人重新发起邀请。"
                            : "This invite has expired. Ask the owner to send a new one."
                    )
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.accentHeart)
                }

                HStack(spacing: Theme.Spacing.sm) {
                    Button(action: onAccept) {
                        Group {
                            if isResponding {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Text(isChinese ? "接受邀请" : "Accept")
                                    .font(Theme.Typography.label)
                            }
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            canAccept ? Theme.action : Theme.inkTertiary,
                            in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                        )
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.97))
                    .disabled(!canAccept || isResponding)

                    Button(action: onDecline) {
                        Text(isChinese ? "拒绝" : "Decline")
                            .font(Theme.Typography.label)
                            .foregroundStyle(Theme.inkPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(
                                Theme.surfaceMuted,
                                in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                            )
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.97))
                    .disabled(!canDecline || isResponding)
                }
            }
        }
        .padding(Theme.Spacing.base)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }

    private var ownerLabel: String {
        let trimmed = invite.ownerDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? (isChinese ? "宠物主人" : "Owner") : trimmed
    }
}

private struct FamilyInviteStatusBadge: View {
    let status: FamilyInviteStatus
    let isExpired: Bool
    let isChinese: Bool

    var body: some View {
        Text(label)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(background, in: Capsule())
    }

    private var label: String {
        if isExpired {
            return isChinese ? "已过期" : "Expired"
        }
        switch status {
        case .accepted:
            return isChinese ? "已加入" : "Active"
        case .pending:
            return isChinese ? "待接受" : "Pending"
        case .declined:
            return isChinese ? "已拒绝" : "Declined"
        case .revoked:
            return isChinese ? "已撤销" : "Revoked"
        }
    }

    private var foreground: Color {
        if isExpired { return Theme.accentHeart }
        switch status {
        case .accepted: return Theme.action
        case .pending: return Theme.honey
        case .declined: return Theme.inkSecondary
        case .revoked: return Theme.accentHeart
        }
    }

    private var background: Color {
        if isExpired { return Theme.accentHeart.opacity(0.12) }
        switch status {
        case .accepted: return Theme.tint
        case .pending: return Theme.honey.opacity(0.16)
        case .declined: return Theme.surfaceMuted
        case .revoked: return Theme.accentHeart.opacity(0.12)
        }
    }
}

private struct FamilyAlbumComposerCard: View {
    @Binding var caption: String
    let mediaItems: [PostMediaItem]
    @Binding var selectedPhotoItems: [PhotosPickerItem]
    @Binding var showManualURLField: Bool
    @Binding var manualPhotoURLInput: String
    let isUploadingPhotos: Bool
    let isSubmitting: Bool
    let canSubmit: Bool
    let errorMessage: String?
    let isChinese: Bool
    let onAddManualURL: () -> Void
    let onRemoveMedia: (String) -> Void
    let onSubmit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack {
                Text(isChinese ? "补充家庭私密瞬间" : "Add Private Family Moment")
                    .font(Theme.Typography.title)
                    .foregroundStyle(Theme.inkPrimary)
                Spacer()
                Label(
                    isChinese ? "仅家庭可见" : "Family Private",
                    systemImage: "lock.fill"
                )
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.action)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Theme.tint, in: Capsule())
            }

            TextField(
                isChinese ? "写一句给家人看的小说明（不会公开发布）…" : "Write a private family note (never public)…",
                text: $caption,
                axis: .vertical
            )
            .lineLimit(2...4)
            .font(Theme.Typography.body)
            .padding(12)
            .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))

            mediaPickerStrip

            if showManualURLField {
                HStack(spacing: Theme.Spacing.sm) {
                    TextField(
                        isChinese ? "粘贴已上传照片链接 https://…" : "Paste uploaded photo URL https://…",
                        text: $manualPhotoURLInput
                    )
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .font(Theme.Typography.meta)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))

                    Button(isChinese ? "添加" : "Add", action: onAddManualURL)
                        .font(Theme.Typography.metaSemibold)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Theme.action, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
                        .disabled(manualPhotoURLInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.accentHeart)
            }

            HStack {
                Button {
                    showManualURLField.toggle()
                } label: {
                    Label(
                        isChinese ? "粘贴图片链接" : "Photo URL",
                        systemImage: "link"
                    )
                    .font(Theme.Typography.metaSemibold)
                    .foregroundStyle(Theme.inkSecondary)
                }

                Spacer()

                Button(action: onSubmit) {
                    HStack(spacing: 6) {
                        if isSubmitting {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        Text(isChinese ? "添加私密记录" : "Add Private Entry")
                            .font(Theme.Typography.label)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(
                        canSubmit ? Theme.action : Theme.inkTertiary,
                        in: Capsule()
                    )
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.96))
                .disabled(!canSubmit)
            }
        }
        .padding(Theme.Spacing.base)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }

    private var mediaPickerStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Spacing.sm) {
                if mediaItems.count < FamilyCoEditPolicy.maxMediaItemsPerEntry {
                    PhotosPicker(
                        selection: $selectedPhotoItems,
                        maxSelectionCount: max(1, FamilyCoEditPolicy.maxMediaItemsPerEntry - mediaItems.count),
                        matching: .images
                    ) {
                        VStack(spacing: 5) {
                            if isUploadingPhotos {
                                ProgressView()
                                    .tint(Theme.action)
                            } else {
                                Image(systemName: "photo.badge.plus")
                                    .font(.system(size: 20, weight: .medium))
                            }
                            Text(
                                isChinese
                                    ? "选图 (\(mediaItems.count)/\(FamilyCoEditPolicy.maxMediaItemsPerEntry))"
                                    : "Photos (\(mediaItems.count)/\(FamilyCoEditPolicy.maxMediaItemsPerEntry))"
                            )
                            .font(.system(size: 12, weight: .semibold))
                            .monospacedDigit()
                        }
                        .foregroundStyle(Theme.action)
                        .frame(width: 82, height: 82)
                        .background(Theme.tint, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
                    }
                    .disabled(isUploadingPhotos)
                }

                ForEach(mediaItems) { item in
                    ZStack(alignment: .topTrailing) {
                        FamilyMediaTile(media: item)
                            .frame(width: 82, height: 82)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))

                        Button {
                            onRemoveMedia(item.id)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 18))
                                .foregroundStyle(.white, Theme.inkPrimary.opacity(0.75))
                        }
                        .offset(x: 4, y: -4)
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }
}

private struct FamilyAlbumEntryCard: View {
    let entry: FamilyAlbumEntryDto
    let canEdit: Bool
    let canDelete: Bool
    let isDeleting: Bool
    let isChinese: Bool
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            entryHeader

            if !entry.mediaItems.isEmpty {
                FamilyEntryMediaGrid(mediaItems: entry.mediaItems)
            }

            if !entry.caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(entry.caption)
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Text((entry.takenAt ?? entry.createdAt).timelineDateLabel(isChinese: isChinese))
                    .font(Theme.Typography.meta)
                    .monospacedDigit()
                    .foregroundStyle(Theme.inkTertiary)
                Spacer()
                Label(
                    isChinese ? "仅家庭可见" : "Family Private",
                    systemImage: "lock.fill"
                )
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.inkSecondary)
            }
        }
        .padding(Theme.Spacing.base)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 0.5)
        )
        .mettageCardShadow()
    }

    private var entryHeader: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Circle()
                .fill(entry.isOwnerEntry ? Theme.tint : Theme.honey.opacity(0.18))
                .frame(width: 34, height: 34)
                .overlay(
                    Text(String(authorName.prefix(1)).uppercased())
                        .font(Theme.Typography.metaSemibold)
                        .foregroundStyle(entry.isOwnerEntry ? Theme.action : Theme.honey)
                )

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(authorName)
                        .font(Theme.Typography.label)
                        .foregroundStyle(Theme.inkPrimary)
                        .lineLimit(1)

                    Text(
                        entry.isOwnerEntry
                            ? (isChinese ? "主人" : "Owner")
                            : (isChinese ? "家人协编" : "Family")
                    )
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(entry.isOwnerEntry ? Theme.action : Theme.inkPrimary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(
                        entry.isOwnerEntry ? Theme.tint : Theme.honey.opacity(0.22),
                        in: Capsule()
                    )
                }

                Text(
                    isChinese
                        ? "由 \(authorName) 补充"
                        : "Added by \(authorName)"
                )
                .font(.system(size: 12))
                .foregroundStyle(Theme.inkSecondary)
            }

            Spacer()

            if isDeleting {
                ProgressView()
                    .tint(Theme.accentHeart)
            } else if canEdit || canDelete {
                HStack(spacing: 6) {
                    if canEdit {
                        Button(action: onEdit) {
                            Image(systemName: "pencil")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.action)
                                .frame(width: 30, height: 30)
                                .background(Theme.tint, in: Circle())
                        }
                        .buttonStyle(ScaleButtonStyle(scale: 0.94))
                        .accessibilityLabel(isChinese ? "编辑说明" : "Edit caption")
                    }
                    if canDelete {
                        Button(action: onDelete) {
                            Image(systemName: "trash")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.accentHeart)
                                .frame(width: 30, height: 30)
                                .background(Theme.accentHeart.opacity(0.12), in: Circle())
                        }
                        .buttonStyle(ScaleButtonStyle(scale: 0.94))
                        .accessibilityLabel(isChinese ? "删除记录" : "Delete entry")
                    }
                }
            }
        }
    }

    private var authorName: String {
        let trimmed = entry.addedByDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return entry.isOwnerEntry
            ? (isChinese ? "主人" : "Owner")
            : (isChinese ? "家人" : "Family")
    }
}

private struct FamilyEntryMediaGrid: View {
    let mediaItems: [PostMediaItem]

    var body: some View {
        switch mediaItems.count {
        case 1:
            FamilyMediaTile(media: mediaItems[0])
                .frame(maxWidth: .infinity)
                .aspectRatio(1.35, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
        case 2:
            HStack(spacing: Theme.Spacing.sm) {
                ForEach(mediaItems) { item in
                    FamilyMediaTile(media: item)
                        .frame(maxWidth: .infinity)
                        .aspectRatio(1.0, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
                }
            }
        default:
            let columns = Array(repeating: GridItem(.flexible(), spacing: Theme.Spacing.sm), count: 3)
            LazyVGrid(columns: columns, spacing: Theme.Spacing.sm) {
                ForEach(mediaItems) { item in
                    FamilyMediaTile(media: item)
                        .aspectRatio(1.0, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
                }
            }
        }
    }
}

private struct FamilyMediaTile: View {
    let media: PostMediaItem

    var body: some View {
        switch media.kind {
        case .localFile:
            Color.clear
                .overlay(
                    MettageRemoteImage(
                        source: media.value,
                        role: .gridTile,
                        contentMode: .fill,
                        placeholder: { loadingPlaceholder },
                        failure: { failurePlaceholder }
                    )
                )
                .clipped()

        case .remoteURL:
            let resolvedSource = MediaURLResolver.resolve(media.value)?.absoluteString ?? media.value
            Color.clear
                .overlay(
                    MettageRemoteImage(
                        source: resolvedSource,
                        role: .gridTile,
                        contentMode: .fill,
                        placeholder: { loadingPlaceholder },
                        failure: { failurePlaceholder }
                    )
                )
                .clipped()

        case .preset:
            if UIImage(named: media.value) != nil {
                Color.clear
                    .overlay(
                        Image(media.value)
                            .resizable()
                            .scaledToFill()
                    )
                    .clipped()
            } else {
                failurePlaceholder
            }
        }
    }

    private var loadingPlaceholder: some View {
        ZStack {
            Theme.surfaceMuted
            ProgressView().tint(Theme.action)
        }
    }

    private var failurePlaceholder: some View {
        ZStack {
            Theme.surfaceMuted
            Image(systemName: "photo")
                .font(.title3)
                .foregroundStyle(Theme.inkTertiary)
        }
    }
}

private struct FamilyEntryEditSheet: View {
    let petName: String
    @Binding var caption: String
    let isSaving: Bool
    let errorMessage: String?
    let isChinese: Bool
    let onCancel: () -> Void
    let onSave: () -> Void

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                Label(
                    isChinese
                        ? "\(petName) · 仅家庭私密可见（保存后仍不公开）"
                        : "\(petName) · Family Private (stays private)",
                    systemImage: "lock.fill"
                )
                .font(Theme.Typography.metaSemibold)
                .foregroundStyle(Theme.action)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Theme.tint, in: Capsule())

                TextField(
                    isChinese ? "编辑说明…" : "Edit caption…",
                    text: $caption,
                    axis: .vertical
                )
                .lineLimit(3...6)
                .font(Theme.Typography.body)
                .padding(12)
                .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))

                if let errorMessage {
                    Text(errorMessage)
                        .font(Theme.Typography.meta)
                        .foregroundStyle(Theme.accentHeart)
                }

                Spacer()
            }
            .padding(Theme.Spacing.base)
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle(isChinese ? "编辑家庭说明" : "Edit Caption")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(isChinese ? "取消" : "Cancel", action: onCancel)
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: onSave) {
                        if isSaving {
                            ProgressView().tint(Theme.action)
                        } else {
                            Text(isChinese ? "保存" : "Save")
                                .font(Theme.Typography.label)
                                .foregroundStyle(Theme.action)
                        }
                    }
                    .disabled(isSaving)
                }
            }
        }
    }
}
