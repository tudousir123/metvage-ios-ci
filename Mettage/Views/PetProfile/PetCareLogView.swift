import SwiftUI

private enum PetCareNotebookSegment: String, CaseIterable, Identifiable {
    case care
    case weight

    var id: String { rawValue }
}

/// Private single-pet health care notebook & growth weight curve view.
/// Olive green + warm cream editorial style with strict account/pet/sessionGeneration
/// concurrency guards and immediate 403 revocation cache purging.
struct PetCareLogView: View {
    let pet: Pet
    let session: AppSession
    let repo: DataRepository
    var isPushedDetail: Bool = true

    @Environment(\.dismiss) private var dismiss

    @State private var state = PetCareLogState()
    @State private var liveScopeBox = PetCareLiveScopeBox()
    @State private var selectedSegment: PetCareNotebookSegment = .care
    @State private var careLoadTask: Task<Void, Never>? = nil
    @State private var weightLoadTask: Task<Void, Never>? = nil

    @State private var showCreateCareSheet: Bool = false
    @State private var editingCareRecord: PetCareRecordDto? = nil
    @State private var showCreateWeightSheet: Bool = false

    @State private var pendingDeleteCareRecord: PetCareRecordDto? = nil
    @State private var pendingDeleteWeightRecord: PetWeightRecordDto? = nil
    @State private var deletingCareRecordId: String? = nil
    @State private var deletingWeightRecordId: String? = nil

    private var apiRepo: RemoteAPIRepository? {
        repo as? RemoteAPIRepository
    }

    private var isPetOwner: Bool {
        session.isLoggedIn && session.currentUserId == pet.ownerId
    }

    private var canOperate: Bool {
        session.isLoggedIn && apiRepo != nil && !state.accessDenied
    }

    var body: some View {
        VStack(spacing: 0) {
            topNavigationBar

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: Theme.Spacing.base) {
                    PetCarePrivacyBanner(isChinese: session.isChinese)
                    mainContentSection
                }
                .padding(.horizontal, Theme.Spacing.base)
                .padding(.top, Theme.Spacing.sm)
                .padding(.bottom, Theme.Spacing.xl)
            }
            .refreshable {
                await refreshActiveSegment()
            }
        }
        .background(Theme.canvas.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            if isPushedDetail {
                session.pushDetail()
            }
            if !state.accessDenied {
                let currentAccountId = session.isLoggedIn ? session.currentUserId : nil
                liveScopeBox.update(accountId: currentAccountId, petId: pet.id)
            }
        }
        .onDisappear {
            cancelAllLoads()
            liveScopeBox.invalidate()
            if isPushedDetail {
                session.popDetail()
            }
        }
        .onChange(of: session.currentUserId, initial: true) { _, _ in
            syncScopeAndReloadIfNeeded()
        }
        .onChange(of: pet.id, initial: true) { _, _ in
            syncScopeAndReloadIfNeeded()
        }
        .onChange(of: session.isLoggedIn) { _, _ in
            syncScopeAndReloadIfNeeded()
        }
        .modifier(
            PetCareLogPresentationModifier(
                pet: pet,
                session: session,
                apiRepo: apiRepo,
                liveScopeBox: liveScopeBox,
                canOperate: canOperate,
                isPetOwner: isPetOwner,
                initialCareCategory: state.selectedCategory.category ?? .vaccine,
                showCreateCareSheet: $showCreateCareSheet,
                editingCareRecord: $editingCareRecord,
                showCreateWeightSheet: $showCreateWeightSheet,
                pendingDeleteCareRecord: $pendingDeleteCareRecord,
                pendingDeleteWeightRecord: $pendingDeleteWeightRecord,
                onCareSaved: { record, isUpdate, scope in
                    handleCareRecordSaved(record, isUpdate: isUpdate, scope: scope)
                },
                onCareDeleted: { deletedId, scope in
                    handleCareRecordDeleted(id: deletedId, scope: scope)
                },
                onCareDeleteNotFound: { scope in
                    handleCareDeleteNotFound(scope: scope)
                },
                onWeightSaved: { created, scope in
                    handleWeightRecordSaved(created, scope: scope)
                },
                onAccessDenied: { scope in
                    handleForbiddenRevocation(scope: scope)
                },
                onConfirmDeleteCare: { record in
                    guard let scope = captureMutationScope() else { return }
                    Task { await performDeleteCareRecord(record, scope: scope) }
                },
                onConfirmDeleteWeight: { record in
                    guard let scope = captureMutationScope() else { return }
                    Task { await performDeleteWeightRecord(record, scope: scope) }
                }
            )
        )
    }

    // MARK: - Top Navigation Bar

    private var topNavigationBar: some View {
        HStack(spacing: Theme.Spacing.sm) {
            if isPushedDetail {
                Button {
                    session.hapticSelectionCount &+= 1
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.inkPrimary)
                        .frame(width: 40, height: 40)
                        .background(Theme.card, in: Circle())
                        .mettageCardShadow()
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.94))
                .accessibilityLabel(session.t("返回", "Back"))
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(session.t("\(pet.nickname) · 护理本", "\(pet.nickname) · Care Log"))
                    .font(Theme.Typography.title)
                    .foregroundStyle(Theme.inkPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Text(session.t("健康护理与成长体重", "Health care & growth weight"))
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if canOperate {
                Button {
                    session.hapticSelectionCount &+= 1
                    if selectedSegment == .care {
                        showCreateCareSheet = true
                    } else {
                        showCreateWeightSheet = true
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 13, weight: .bold))
                        Text(
                            selectedSegment == .care
                                ? session.t("记护理", "Care")
                                : session.t("记体重", "Weight")
                        )
                        .font(Theme.Typography.metaSemibold)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 9)
                    .background(Theme.action, in: Capsule())
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.96))
            }
        }
        .padding(.horizontal, Theme.Spacing.base)
        .padding(.vertical, Theme.Spacing.sm)
    }

    // MARK: - Main Content Routing

    @ViewBuilder
    private var mainContentSection: some View {
        if !session.isLoggedIn {
            PetCareUnavailableCard(
                icon: "person.crop.circle.badge.exclamationmark",
                title: session.t("登录后查看私密护理本", "Sign In to View Care Log"),
                subtitle: session.t(
                    "宠物疫苗、驱虫与体重记录仅对登录后的主人与授权家庭成员可见。",
                    "Vaccines, deworming, and weight records are private to signed-in owners and authorized family."
                ),
                buttonTitle: session.t("去登录", "Sign In"),
                onTapButton: {
                    session.showLoginSheet = true
                }
            )
        } else if apiRepo == nil {
            PetCareUnavailableCard(
                icon: "icloud.slash",
                title: session.t("当前环境暂不支持云端护理本", "Cloud Care Log Unavailable"),
                subtitle: session.t(
                    "请连接云端账号后管理健康护理与体重记录。",
                    "Connect to your cloud account to manage health care and weight records."
                ),
                buttonTitle: nil,
                onTapButton: nil
            )
        } else if state.accessDenied {
            PetCareUnavailableCard(
                icon: "lock.slash.fill",
                title: session.t("暂无权限查看该护理本", "No Access to Care Log"),
                subtitle: session.t(
                    "仅宠物主人或当前有效授权的家庭成员可查看和编辑健康护理与体重记录。",
                    "Only the pet owner or an actively authorized family member can access these private health records."
                ),
                buttonTitle: isPushedDetail ? session.t("返回上一页", "Go Back") : nil,
                onTapButton: isPushedDetail ? { dismiss() } : nil
            )
        } else {
            authenticatedBody
        }
    }

    @ViewBuilder
    private var authenticatedBody: some View {
        PetCareSegmentToggle(
            selected: $selectedSegment,
            urgentReminderCount: state.upcomingReminders.count,
            isChinese: session.isChinese,
            onSelect: { segment in
                session.hapticSelectionCount &+= 1
                withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                    selectedSegment = segment
                }
                if segment == .weight && !state.hasLoadedWeights && !state.isLoadingWeights {
                    loadWeightsFirstPage(isPullToRefresh: false)
                } else if segment == .care && !state.hasLoadedCare && !state.isLoadingCare {
                    loadCareFirstPage(isPullToRefresh: false)
                }
            }
        )

        if let errorMessage = state.errorMessage, !errorMessage.isEmpty {
            PetCareInlineErrorBanner(
                message: errorMessage,
                isChinese: session.isChinese,
                onRetry: {
                    if selectedSegment == .care {
                        loadCareFirstPage(isPullToRefresh: false)
                    } else {
                        loadWeightsFirstPage(isPullToRefresh: false)
                    }
                }
            )
        }

        if selectedSegment == .care {
            careLogSegmentContent
        } else {
            weightCurveSegmentContent
        }
    }

    // MARK: - Care Log Segment

    @ViewBuilder
    private var careLogSegmentContent: some View {
        if !state.upcomingReminders.isEmpty {
            PetCareUpcomingRemindersCard(
                reminders: state.upcomingReminders,
                isChinese: session.isChinese,
                canEditRecord: { record in
                    PetCareLogState.canModifyOrDelete(
                        createdByUserId: record.createdByUserId,
                        currentUserId: session.currentUserId,
                        isPetOwner: isPetOwner
                    )
                },
                onTapReminder: { record in
                    guard PetCareLogState.canModifyOrDelete(
                        createdByUserId: record.createdByUserId,
                        currentUserId: session.currentUserId,
                        isPetOwner: isPetOwner
                    ) else {
                        return
                    }
                    session.hapticSelectionCount &+= 1
                    editingCareRecord = record
                }
            )
        }

        PetCareCategoryFilterBar(
            selected: state.selectedCategory,
            isChinese: session.isChinese,
            onSelect: { category in
                session.hapticSelectionCount &+= 1
                guard state.selectCategory(category) else { return }
                loadCareFirstPage(isPullToRefresh: false)
            }
        )

        if state.isLoadingCare && state.careRecords.isEmpty {
            PetCareLoadingCard(
                text: session.t("正在加载护理记录…", "Loading care records…")
            )
        } else if state.careRecords.isEmpty && !state.careHasMore && !state.isLoadingMoreCare {
            PetCareEmptyStateCard(
                category: state.selectedCategory,
                isChinese: session.isChinese,
                onAddRecord: {
                    session.hapticSelectionCount &+= 1
                    showCreateCareSheet = true
                }
            )
        } else {
            if !state.careRecords.isEmpty {
                LazyVStack(spacing: Theme.Spacing.md) {
                    ForEach(state.careRecords) { record in
                        let canModify = PetCareLogState.canModifyOrDelete(
                            createdByUserId: record.createdByUserId,
                            currentUserId: session.currentUserId,
                            isPetOwner: isPetOwner
                        )
                        PetCareRecordCard(
                            record: record,
                            canModify: canModify,
                            isDeleting: deletingCareRecordId == record.id,
                            isChinese: session.isChinese,
                            onEdit: {
                                session.hapticSelectionCount &+= 1
                                editingCareRecord = record
                            },
                            onDelete: {
                                session.hapticSelectionCount &+= 1
                                pendingDeleteCareRecord = record
                            }
                        )
                    }
                }
            }

            if state.careHasMore || state.canLoadMoreCare || state.isLoadingMoreCare {
                PetCareLoadMoreButton(
                    isLoading: state.isLoadingMoreCare || state.isLoadingCare,
                    isChinese: session.isChinese,
                    onTap: {
                        startCareLoad(isAppending: true)
                    }
                )
            }
        }
    }

    // MARK: - Weight Curve Segment

    @ViewBuilder
    private var weightCurveSegmentContent: some View {
        if state.isLoadingWeights && state.weightRecords.isEmpty {
            PetCareLoadingCard(
                text: session.t("正在加载体重曲线…", "Loading weight history…")
            )
        } else {
            PetCareWeightChartView(
                points: state.weightChartPoints(limit: 12),
                latestWeightKg: state.latestWeightKg,
                deltaKg: state.deltaKg,
                minWeightKg: state.minWeightKg,
                maxWeightKg: state.maxWeightKg,
                totalCount: state.weightTotalCount,
                isChinese: session.isChinese,
                onAddWeight: {
                    session.hapticSelectionCount &+= 1
                    showCreateWeightSheet = true
                }
            )

            if !state.weightRecords.isEmpty || state.weightHasMore || state.isLoadingMoreWeights {
                weightHistoryListSection
            }
        }
    }

    private var weightHistoryListSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack {
                Text(session.t("历史体重记录", "Weight History"))
                    .font(Theme.Typography.title)
                    .foregroundStyle(Theme.inkPrimary)

                Spacer()

                Button {
                    session.hapticSelectionCount &+= 1
                    showCreateWeightSheet = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 13, weight: .bold))
                        Text(session.t("新增一条", "Add"))
                            .font(Theme.Typography.metaSemibold)
                    }
                    .foregroundStyle(Theme.action)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Theme.tint, in: Capsule())
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.96))
            }

            if !state.weightRecords.isEmpty {
                LazyVStack(spacing: Theme.Spacing.sm) {
                    ForEach(state.weightRecords) { record in
                        let canDelete = PetCareLogState.canModifyOrDelete(
                            createdByUserId: record.createdByUserId,
                            currentUserId: session.currentUserId,
                            isPetOwner: isPetOwner
                        )
                        PetWeightRecordRowCard(
                            record: record,
                            canDelete: canDelete,
                            isDeleting: deletingWeightRecordId == record.id,
                            isChinese: session.isChinese,
                            onDelete: {
                                session.hapticSelectionCount &+= 1
                                pendingDeleteWeightRecord = record
                            }
                        )
                    }
                }
            }

            if state.weightHasMore || state.canLoadMoreWeights || state.isLoadingMoreWeights {
                PetCareLoadMoreButton(
                    isLoading: state.isLoadingMoreWeights || state.isLoadingWeights,
                    isChinese: session.isChinese,
                    onTap: {
                        startWeightLoad(isAppending: true)
                    }
                )
            }
        }
    }

    // MARK: - Concurrency & Scope Management

    private func cancelAllLoads() {
        careLoadTask?.cancel()
        careLoadTask = nil
        weightLoadTask?.cancel()
        weightLoadTask = nil
    }

    private func closeAllTransientModals() {
        showCreateCareSheet = false
        editingCareRecord = nil
        showCreateWeightSheet = false
        pendingDeleteCareRecord = nil
        pendingDeleteWeightRecord = nil
        deletingCareRecordId = nil
        deletingWeightRecordId = nil
    }

    private func syncScopeAndReloadIfNeeded() {
        let currentAccountId = session.isLoggedIn ? session.currentUserId : nil
        let didReset = state.resetForScopeChange(accountId: currentAccountId, petId: pet.id)

        if didReset || !state.accessDenied {
            liveScopeBox.update(accountId: currentAccountId, petId: pet.id)
        }

        guard didReset else {
            return
        }

        cancelAllLoads()
        closeAllTransientModals()

        guard session.isLoggedIn, apiRepo != nil else { return }
        loadCareFirstPage(isPullToRefresh: false)
        loadWeightsFirstPage(isPullToRefresh: false)
    }

    private func loadCareFirstPage(isPullToRefresh: Bool) {
        _ = isPullToRefresh
        startCareLoad(isAppending: false)
    }

    private func loadWeightsFirstPage(isPullToRefresh: Bool) {
        _ = isPullToRefresh
        startWeightLoad(isAppending: false)
    }

    private func refreshActiveSegment() async {
        guard canOperate else { return }
        if selectedSegment == .care {
            loadCareFirstPage(isPullToRefresh: true)
            await careLoadTask?.value
        } else {
            loadWeightsFirstPage(isPullToRefresh: true)
            await weightLoadTask?.value
        }
    }

    private func startCareLoad(isAppending: Bool) {
        guard let apiRepo, session.isLoggedIn, !state.accessDenied else { return }

        if !isAppending {
            careLoadTask?.cancel()
            careLoadTask = nil
        }

        let currentSessionGen = apiRepo.api.sessionGeneration
        let category = state.selectedCategory
        let cursor = isAppending ? state.careNextCursor : nil

        guard let token = state.beginLoadingCare(
            isAppending: isAppending,
            sessionGeneration: currentSessionGen
        ) else {
            return
        }

        let targetPetId = pet.id
        let task = Task {
            await performCareLoad(
                apiRepo: apiRepo,
                petId: targetPetId,
                category: category,
                cursor: cursor,
                isAppending: isAppending,
                token: token
            )
        }
        careLoadTask = task
    }

    private func performCareLoad(
        apiRepo: RemoteAPIRepository,
        petId targetPetId: UUID,
        category: PetCareCategoryFilter,
        cursor: String?,
        isAppending: Bool,
        token: PetCareScopeToken
    ) async {
        do {
            try Task.checkCancellation()
            let response = try await apiRepo.fetchPetCareRecords(
                petId: targetPetId,
                category: category,
                limit: 20,
                cursor: cursor,
                expectedAccountId: token.accountId,
                expectedSessionGen: token.sessionGeneration,
                liveScopeBox: liveScopeBox
            )
            try Task.checkCancellation()
            state.applyCareRecordsResponse(
                response,
                isAppending: isAppending,
                token: token,
                currentSessionGeneration: apiRepo.api.sessionGeneration
            )
        } catch {
            let currentGen = apiRepo.api.sessionGeneration
            if PetCareLogState.isAccessDeniedError(error) {
                if liveScopeBox.matches(token, currentSessionGeneration: currentGen) {
                    handleForbiddenRevocation(token: token)
                }
                return
            }
            if PetCareLogState.isResourceUnavailableOrUnauthorizedError(error) {
                if liveScopeBox.matches(token, currentSessionGeneration: currentGen) {
                    handleResourceUnavailableOrUnauthorized(token: token, error: error)
                }
                return
            }
            if PetCareErrorHelper.isCancellation(error) {
                state.cancelCareLoadingIfCurrent(
                    isAppending: isAppending,
                    token: token,
                    currentSessionGeneration: currentGen
                )
                return
            }
            let message = PetCareErrorHelper.friendlyMessage(error, isChinese: session.isChinese)
            state.applyCareFailure(
                message,
                isAppending: isAppending,
                token: token,
                currentSessionGeneration: currentGen
            )
        }
    }

    private func startWeightLoad(isAppending: Bool) {
        guard let apiRepo, session.isLoggedIn, !state.accessDenied else { return }

        if !isAppending {
            weightLoadTask?.cancel()
            weightLoadTask = nil
        }

        let currentSessionGen = apiRepo.api.sessionGeneration
        let cursor = isAppending ? state.weightNextCursor : nil

        guard let token = state.beginLoadingWeights(
            isAppending: isAppending,
            sessionGeneration: currentSessionGen
        ) else {
            return
        }

        let targetPetId = pet.id
        let task = Task {
            await performWeightLoad(
                apiRepo: apiRepo,
                petId: targetPetId,
                cursor: cursor,
                isAppending: isAppending,
                token: token
            )
        }
        weightLoadTask = task
    }

    private func performWeightLoad(
        apiRepo: RemoteAPIRepository,
        petId targetPetId: UUID,
        cursor: String?,
        isAppending: Bool,
        token: PetCareScopeToken
    ) async {
        do {
            try Task.checkCancellation()
            let response = try await apiRepo.fetchPetWeightRecords(
                petId: targetPetId,
                limit: 30,
                cursor: cursor,
                expectedAccountId: token.accountId,
                expectedSessionGen: token.sessionGeneration,
                liveScopeBox: liveScopeBox
            )
            try Task.checkCancellation()
            state.applyWeightRecordsResponse(
                response,
                isAppending: isAppending,
                token: token,
                currentSessionGeneration: apiRepo.api.sessionGeneration
            )
        } catch {
            let currentGen = apiRepo.api.sessionGeneration
            if PetCareLogState.isAccessDeniedError(error) {
                if liveScopeBox.matches(token, currentSessionGeneration: currentGen) {
                    handleForbiddenRevocation(token: token)
                }
                return
            }
            if PetCareLogState.isResourceUnavailableOrUnauthorizedError(error) {
                if liveScopeBox.matches(token, currentSessionGeneration: currentGen) {
                    handleResourceUnavailableOrUnauthorized(token: token, error: error)
                }
                return
            }
            if PetCareErrorHelper.isCancellation(error) {
                state.cancelWeightLoadingIfCurrent(
                    isAppending: isAppending,
                    token: token,
                    currentSessionGeneration: currentGen
                )
                return
            }
            let message = PetCareErrorHelper.friendlyMessage(error, isChinese: session.isChinese)
            state.applyWeightFailure(
                message,
                isAppending: isAppending,
                token: token,
                currentSessionGeneration: currentGen
            )
        }
    }

    // MARK: - Mutation Handlers

    private func captureMutationScope() -> PetCareMutationScope? {
        guard let apiRepo,
              session.isLoggedIn,
              !state.accessDenied,
              let accountId = session.currentUserId else {
            return nil
        }
        let currentGen = apiRepo.api.sessionGeneration
        guard let scope = liveScopeBox.makeMutationScope(sessionGeneration: currentGen),
              scope.accountId == accountId,
              scope.petId == pet.id,
              liveScopeBox.matches(scope, currentSessionGeneration: currentGen) else {
            return nil
        }
        return scope
    }

    private func handleForbiddenRevocation(token: PetCareScopeToken) {
        cancelAllLoads()
        closeAllTransientModals()
        liveScopeBox.invalidate()
        state.handleAccessDenied(
            for: token,
            errorMessage: session.t("暂无权限查看该宠物的健康护理本", "No permission to access this pet's care log.")
        )
    }

    private func handleForbiddenRevocation(scope: PetCareMutationScope) {
        guard let apiRepo,
              liveScopeBox.matches(scope, currentSessionGeneration: apiRepo.api.sessionGeneration) else {
            return
        }
        cancelAllLoads()
        closeAllTransientModals()
        liveScopeBox.invalidate()
        state.handleAccessDenied(
            for: scope,
            errorMessage: session.t("权限已变更，已退出私密护理本", "Access changed. Private care log closed.")
        )
    }

    private func handleResourceUnavailableOrUnauthorized(token: PetCareScopeToken, error: Error) {
        cancelAllLoads()
        closeAllTransientModals()
        liveScopeBox.invalidate()
        let message = PetCareErrorHelper.friendlyMessage(error, isChinese: session.isChinese)
        state.handleResourceUnavailableOrUnauthorized(
            for: token,
            errorMessage: message
        )
    }

    private func handleResourceUnavailableOrUnauthorized(scope: PetCareMutationScope, error: Error) {
        guard let apiRepo,
              liveScopeBox.matches(scope, currentSessionGeneration: apiRepo.api.sessionGeneration) else {
            return
        }
        cancelAllLoads()
        closeAllTransientModals()
        liveScopeBox.invalidate()
        let message = PetCareErrorHelper.friendlyMessage(error, isChinese: session.isChinese)
        state.handleResourceUnavailableOrUnauthorized(
            for: scope,
            errorMessage: message
        )
    }

    private func handleCareRecordSaved(
        _ record: PetCareRecordDto,
        isUpdate: Bool,
        scope: PetCareMutationScope
    ) {
        guard let apiRepo else { return }
        let currentGen = apiRepo.api.sessionGeneration
        guard liveScopeBox.matches(scope, currentSessionGeneration: currentGen) else { return }
        let applied: Bool
        if isUpdate {
            applied = state.applyUpdatedCareRecord(record, scope: scope, currentSessionGeneration: currentGen)
        } else {
            applied = state.applyCreatedCareRecord(record, scope: scope, currentSessionGeneration: currentGen)
        }
        guard applied else { return }
        session.hapticSuccessCount &+= 1
        session.showToast(
            icon: "checkmark.circle.fill",
            text: isUpdate
                ? session.t("护理记录已更新", "Care record updated")
                : session.t("护理记录已保存", "Care record saved"),
            tint: Theme.action
        )
        if state.needsCareRefreshAfterMutation {
            loadCareFirstPage(isPullToRefresh: false)
        }
    }

    private func handleCareRecordDeleted(id recordId: String, scope: PetCareMutationScope) {
        guard let apiRepo else { return }
        let currentGen = apiRepo.api.sessionGeneration
        guard liveScopeBox.matches(scope, currentSessionGeneration: currentGen) else { return }
        let applied = state.applyDeletedCareRecord(
            id: recordId,
            scope: scope,
            currentSessionGeneration: currentGen
        )
        guard applied else { return }
        session.hapticSuccessCount &+= 1
        session.showToast(
            icon: "trash.fill",
            text: session.t("护理记录已删除", "Care record deleted"),
            tint: Theme.action
        )
        if state.needsCareRefreshAfterMutation {
            loadCareFirstPage(isPullToRefresh: false)
        }
    }

    private func handleCareDeleteNotFound(scope: PetCareMutationScope) {
        guard let apiRepo,
              !state.accessDenied,
              liveScopeBox.matches(scope, currentSessionGeneration: apiRepo.api.sessionGeneration) else {
            return
        }
        loadCareFirstPage(isPullToRefresh: false)
    }

    private func handleWeightRecordSaved(
        _ record: PetWeightRecordDto,
        scope: PetCareMutationScope
    ) {
        guard let apiRepo else { return }
        let currentGen = apiRepo.api.sessionGeneration
        guard liveScopeBox.matches(scope, currentSessionGeneration: currentGen) else { return }
        let applied = state.applyCreatedWeightRecord(
            record,
            scope: scope,
            currentSessionGeneration: currentGen
        )
        guard applied else { return }
        session.hapticSuccessCount &+= 1
        session.showToast(
            icon: "checkmark.circle.fill",
            text: session.t("体重记录已保存", "Weight record saved"),
            tint: Theme.action
        )
        if state.needsWeightRefreshAfterCreation {
            loadWeightsFirstPage(isPullToRefresh: false)
        }
    }

    private func performDeleteCareRecord(
        _ record: PetCareRecordDto,
        scope: PetCareMutationScope
    ) async {
        guard let apiRepo,
              let recordUUID = record.recordUUID,
              deletingCareRecordId == nil,
              liveScopeBox.matches(scope, currentSessionGeneration: apiRepo.api.sessionGeneration) else {
            return
        }

        deletingCareRecordId = record.id
        defer {
            if deletingCareRecordId == record.id {
                deletingCareRecordId = nil
            }
        }

        do {
            let response = try await apiRepo.deletePetCareRecord(
                petId: pet.id,
                recordId: recordUUID,
                expectedAccountId: scope.accountId,
                expectedSessionGen: scope.sessionGeneration,
                liveScopeBox: liveScopeBox
            )
            let currentGen = apiRepo.api.sessionGeneration
            guard liveScopeBox.matches(scope, currentSessionGeneration: currentGen) else { return }
            let deletedId = response.id.isEmpty ? record.id : response.id
            let applied = state.applyDeletedCareRecord(
                id: deletedId,
                scope: scope,
                currentSessionGeneration: currentGen
            )
            guard applied else { return }
            if state.needsCareRefreshAfterMutation {
                loadCareFirstPage(isPullToRefresh: false)
            }
            session.hapticSuccessCount &+= 1
            session.showToast(
                icon: "trash.fill",
                text: session.t("护理记录已删除", "Care record deleted"),
                tint: Theme.action
            )
        } catch {
            let currentGen = apiRepo.api.sessionGeneration
            guard liveScopeBox.matches(scope, currentSessionGeneration: currentGen) else { return }
            if PetCareLogState.isAccessDeniedError(error) {
                handleForbiddenRevocation(scope: scope)
                return
            }
            if PetCareErrorHelper.isUnauthorized(error) {
                handleResourceUnavailableOrUnauthorized(scope: scope, error: error)
                return
            }
            if PetCareErrorHelper.isCancellation(error) {
                return
            }
            if PetCareErrorHelper.isNotFound(error) {
                loadCareFirstPage(isPullToRefresh: false)
            }
            session.showToast(
                icon: "exclamationmark.triangle.fill",
                text: PetCareErrorHelper.friendlyMessage(error, isChinese: session.isChinese),
                tint: Theme.accentHeart
            )
        }
    }

    private func performDeleteWeightRecord(
        _ record: PetWeightRecordDto,
        scope: PetCareMutationScope
    ) async {
        guard let apiRepo,
              let recordUUID = record.recordUUID,
              deletingWeightRecordId == nil,
              liveScopeBox.matches(scope, currentSessionGeneration: apiRepo.api.sessionGeneration) else {
            return
        }

        deletingWeightRecordId = record.id
        defer {
            if deletingWeightRecordId == record.id {
                deletingWeightRecordId = nil
            }
        }

        do {
            let response = try await apiRepo.deletePetWeightRecord(
                petId: pet.id,
                recordId: recordUUID,
                expectedAccountId: scope.accountId,
                expectedSessionGen: scope.sessionGeneration,
                liveScopeBox: liveScopeBox
            )
            let currentGen = apiRepo.api.sessionGeneration
            guard liveScopeBox.matches(scope, currentSessionGeneration: currentGen) else { return }
            let deletedId = response.id.isEmpty ? record.id : response.id
            let deletedRecord = state.weightRecords.first {
                $0.id.caseInsensitiveCompare(deletedId) == .orderedSame
            } ?? record
            let applied = state.applyDeletedWeightRecord(
                id: deletedId,
                scope: scope,
                currentSessionGeneration: currentGen
            )
            guard applied else { return }
            if state.needsWeightRefreshAfterDeletion(deletedRecord: deletedRecord) {
                loadWeightsFirstPage(isPullToRefresh: false)
            }
            session.hapticSuccessCount &+= 1
            session.showToast(
                icon: "trash.fill",
                text: session.t("体重记录已删除", "Weight record deleted"),
                tint: Theme.action
            )
        } catch {
            let currentGen = apiRepo.api.sessionGeneration
            guard liveScopeBox.matches(scope, currentSessionGeneration: currentGen) else { return }
            if PetCareLogState.isAccessDeniedError(error) {
                handleForbiddenRevocation(scope: scope)
                return
            }
            if PetCareErrorHelper.isUnauthorized(error) {
                handleResourceUnavailableOrUnauthorized(scope: scope, error: error)
                return
            }
            if PetCareErrorHelper.isCancellation(error) {
                return
            }
            if PetCareErrorHelper.isNotFound(error) {
                loadWeightsFirstPage(isPullToRefresh: false)
            }
            session.showToast(
                icon: "exclamationmark.triangle.fill",
                text: PetCareErrorHelper.friendlyMessage(error, isChinese: session.isChinese),
                tint: Theme.accentHeart
            )
        }
    }
}

// MARK: - Extracted Presentation Modifier (Sheets & Confirmations)

private struct PetCareLogPresentationModifier: ViewModifier {
    let pet: Pet
    let session: AppSession
    let apiRepo: RemoteAPIRepository?
    let liveScopeBox: PetCareLiveScopeBox
    let canOperate: Bool
    let isPetOwner: Bool
    let initialCareCategory: PetCareCategory

    @Binding var showCreateCareSheet: Bool
    @Binding var editingCareRecord: PetCareRecordDto?
    @Binding var showCreateWeightSheet: Bool
    @Binding var pendingDeleteCareRecord: PetCareRecordDto?
    @Binding var pendingDeleteWeightRecord: PetWeightRecordDto?

    let onCareSaved: (PetCareRecordDto, Bool, PetCareMutationScope) -> Void
    let onCareDeleted: (String, PetCareMutationScope) -> Void
    let onCareDeleteNotFound: (PetCareMutationScope) -> Void
    let onWeightSaved: (PetWeightRecordDto, PetCareMutationScope) -> Void
    let onAccessDenied: (PetCareMutationScope) -> Void
    let onConfirmDeleteCare: (PetCareRecordDto) -> Void
    let onConfirmDeleteWeight: (PetWeightRecordDto) -> Void

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $showCreateCareSheet) {
                if let apiRepo, canOperate {
                    PetCareRecordEditorSheet(
                        pet: pet,
                        session: session,
                        apiRepo: apiRepo,
                        liveScopeBox: liveScopeBox,
                        initialCategory: initialCareCategory,
                        editingRecord: nil,
                        canDelete: false,
                        onSaved: { record, _, scope in
                            onCareSaved(record, false, scope)
                        },
                        onAccessDenied: onAccessDenied
                    )
                    .environment(\.colorScheme, .light)
                    .preferredColorScheme(.light)
                }
            }
            .sheet(item: $editingCareRecord) { record in
                if let apiRepo, canOperate {
                    PetCareRecordEditorSheet(
                        pet: pet,
                        session: session,
                        apiRepo: apiRepo,
                        liveScopeBox: liveScopeBox,
                        editingRecord: record,
                        canDelete: PetCareLogState.canModifyOrDelete(
                            createdByUserId: record.createdByUserId,
                            currentUserId: session.currentUserId,
                            isPetOwner: isPetOwner
                        ),
                        onSaved: { updated, _, scope in
                            onCareSaved(updated, true, scope)
                        },
                        onDeleted: onCareDeleted,
                        onDeleteNotFound: onCareDeleteNotFound,
                        onAccessDenied: onAccessDenied
                    )
                    .environment(\.colorScheme, .light)
                    .preferredColorScheme(.light)
                }
            }
            .sheet(isPresented: $showCreateWeightSheet) {
                if let apiRepo, canOperate {
                    PetWeightEditorSheet(
                        pet: pet,
                        session: session,
                        apiRepo: apiRepo,
                        liveScopeBox: liveScopeBox,
                        onSaved: onWeightSaved,
                        onAccessDenied: onAccessDenied
                    )
                    .environment(\.colorScheme, .light)
                    .preferredColorScheme(.light)
                }
            }
            .confirmationDialog(
                session.t("确认删除这条护理记录吗？", "Delete this care record?"),
                isPresented: Binding(
                    get: { pendingDeleteCareRecord != nil },
                    set: { if !$0 { pendingDeleteCareRecord = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button(session.t("确认删除", "Delete"), role: .destructive) {
                    guard let record = pendingDeleteCareRecord else { return }
                    pendingDeleteCareRecord = nil
                    onConfirmDeleteCare(record)
                }
                Button(session.t("取消", "Cancel"), role: .cancel) {
                    pendingDeleteCareRecord = nil
                }
            } message: {
                Text(session.t("删除后无法恢复。", "This action cannot be undone."))
            }
            .confirmationDialog(
                session.t("确认删除这条体重记录吗？", "Delete this weight record?"),
                isPresented: Binding(
                    get: { pendingDeleteWeightRecord != nil },
                    set: { if !$0 { pendingDeleteWeightRecord = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button(session.t("确认删除", "Delete"), role: .destructive) {
                    guard let record = pendingDeleteWeightRecord else { return }
                    pendingDeleteWeightRecord = nil
                    onConfirmDeleteWeight(record)
                }
                Button(session.t("取消", "Cancel"), role: .cancel) {
                    pendingDeleteWeightRecord = nil
                }
            } message: {
                Text(session.t("删除后体重趋势曲线将自动更新。", "The weight curve will update automatically."))
            }
    }
}

// MARK: - Modular Subviews (Fast Xcode Type-Checking)

private struct PetCarePrivacyBanner: View {
    let isChinese: Bool

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.action)
                .frame(width: 30, height: 30)
                .background(Theme.card, in: Circle())

            Text(
                isChinese
                    ? "私密健康档案 · 仅主人与授权家庭成员可见"
                    : "Private Health Log · Visible only to owner & authorized family"
            )
            .font(Theme.Typography.metaSemibold)
            .foregroundStyle(Theme.inkPrimary)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tint, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
    }
}

private struct PetCareSegmentToggle: View {
    @Binding var selected: PetCareNotebookSegment
    let urgentReminderCount: Int
    let isChinese: Bool
    let onSelect: (PetCareNotebookSegment) -> Void

    var body: some View {
        HStack(spacing: 10) {
            segmentPill(
                segment: .care,
                title: isChinese ? "健康护理" : "Care Log",
                symbol: "cross.case.fill",
                badgeCount: urgentReminderCount
            )
            segmentPill(
                segment: .weight,
                title: isChinese ? "体重曲线" : "Weight Curve",
                symbol: "chart.xyaxis.line",
                badgeCount: 0
            )
        }
    }

    private func segmentPill(
        segment: PetCareNotebookSegment,
        title: String,
        symbol: String,
        badgeCount: Int
    ) -> some View {
        let isSelected = selected == segment
        return Button {
            onSelect(segment)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                Text(title)
                    .font(Theme.Typography.label)
                    .lineLimit(1)
                if badgeCount > 0 {
                    Text("\(badgeCount)")
                        .font(Theme.Typography.metaSemibold)
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? Theme.action : .white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            isSelected ? Theme.card : Theme.accentHeart,
                            in: Capsule()
                        )
                }
            }
            .foregroundStyle(isSelected ? .white : Theme.inkPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(
                isSelected ? Theme.action : Theme.pillUnselected,
                in: Capsule()
            )
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.97))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct PetCareUpcomingRemindersCard: View {
    let reminders: [PetCareRecordDto]
    let isChinese: Bool
    let canEditRecord: (PetCareRecordDto) -> Bool
    let onTapReminder: (PetCareRecordDto) -> Void

    private var hasOverdue: Bool {
        reminders.contains { $0.dueStatus == .overdue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(spacing: 6) {
                Image(systemName: hasOverdue ? "bell.badge.fill" : "clock.badge.exclamationmark.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(hasOverdue ? Theme.accentHeart : Theme.honey)

                Text(isChinese ? "到期提醒" : "Upcoming Reminders")
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.inkPrimary)

                Spacer()

                Text(isChinese ? "\(reminders.count) 项待关注" : "\(reminders.count) pending")
                    .font(Theme.Typography.metaSemibold)
                    .foregroundStyle(hasOverdue ? Theme.accentHeart : Theme.honey)
            }

            VStack(spacing: 8) {
                ForEach(reminders) { item in
                    let isOverdue = item.dueStatus == .overdue
                    let accent = isOverdue ? Theme.accentHeart : Theme.honey
                    let editable = canEditRecord(item)

                    Button {
                        onTapReminder(item)
                    } label: {
                        HStack(spacing: Theme.Spacing.sm) {
                            Image(systemName: item.category.sfSymbol)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(accent)
                                .frame(width: 30, height: 30)
                                .background(accent.opacity(0.14), in: Circle())

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(Theme.Typography.labelMedium)
                                    .foregroundStyle(Theme.inkPrimary)
                                    .lineLimit(1)

                                if let nextDueAt = item.nextDueAt {
                                    Text(
                                        isChinese
                                            ? "提醒日期 \(nextDueAt.dotYMD())"
                                            : "Due \(nextDueAt.dotYMD())"
                                    )
                                    .font(Theme.Typography.meta)
                                    .monospacedDigit()
                                    .foregroundStyle(Theme.inkSecondary)
                                }
                            }

                            Spacer(minLength: 4)

                            PetCareDueStatusBadge(status: item.dueStatus, isChinese: isChinese)

                            if editable {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Theme.inkTertiary)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(
                            accent.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(!editable)
                }
            }
        }
        .padding(Theme.Spacing.base)
        .frame(maxWidth: .infinity, alignment: .leading)
        .mettageCardSurface(cornerRadius: Theme.Radius.card, fill: Theme.card)
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(
                    (hasOverdue ? Theme.accentHeart : Theme.honey).opacity(0.32),
                    lineWidth: 1
                )
        )
    }
}

private struct PetCareCategoryFilterBar: View {
    let selected: PetCareCategoryFilter
    let isChinese: Bool
    let onSelect: (PetCareCategoryFilter) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Spacing.sm) {
                ForEach(PetCareCategoryFilter.allCases) { item in
                    let isSelected = selected == item
                    Button {
                        onSelect(item)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: item.sfSymbol)
                                .font(.system(size: 13, weight: .semibold))
                            Text(item.label(isChinese: isChinese))
                                .font(Theme.Typography.metaSemibold)
                        }
                        .foregroundStyle(isSelected ? .white : Theme.inkSecondary)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                        .background(
                            isSelected ? Theme.action : Theme.pillUnselected,
                            in: Capsule()
                        )
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.96))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.vertical, 2)
        }
    }
}

private struct PetCareDueStatusBadge: View {
    let status: PetCareDueStatus
    let isChinese: Bool

    var body: some View {
        let style = badgeStyle
        Text(status.label(isChinese: isChinese))
            .font(Theme.Typography.metaSemibold)
            .foregroundStyle(style.foreground)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(style.background, in: Capsule())
    }

    private var badgeStyle: (foreground: Color, background: Color) {
        switch status {
        case .overdue:
            return (Theme.accentHeart, Theme.accentHeart.opacity(0.14))
        case .dueSoon:
            return (Color(hex: "#9E6E1B"), Theme.honey.opacity(0.22))
        case .upcoming:
            return (Theme.action, Theme.tint)
        case .none:
            return (Theme.inkSecondary, Theme.surfaceMuted)
        }
    }
}

private struct PetCareRecordCard: View {
    let record: PetCareRecordDto
    let canModify: Bool
    let isDeleting: Bool
    let isChinese: Bool
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            // Top header row: icon + category pill + title + due status
            HStack(alignment: .top, spacing: Theme.Spacing.md) {
                Image(systemName: record.category.sfSymbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.action)
                    .frame(width: 38, height: 38)
                    .background(Theme.tint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(record.category.label(isChinese: isChinese))
                            .font(Theme.Typography.metaSemibold)
                            .foregroundStyle(Theme.action)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Theme.tint, in: Capsule())

                        if record.nextDueAt != nil && record.dueStatus != .none {
                            PetCareDueStatusBadge(status: record.dueStatus, isChinese: isChinese)
                        }
                    }

                    Text(record.title)
                        .font(Theme.Typography.title)
                        .foregroundStyle(Theme.inkPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Dates row
            HStack(spacing: Theme.Spacing.md) {
                Label(
                    isChinese
                        ? "发生 \(record.performedAt.dotYMD())"
                        : "Done \(record.performedAt.dotYMD())",
                    systemImage: "calendar"
                )
                .font(Theme.Typography.meta)
                .monospacedDigit()
                .foregroundStyle(Theme.inkSecondary)

                if let nextDueAt = record.nextDueAt {
                    Label(
                        isChinese
                            ? "下次 \(nextDueAt.dotYMD())"
                            : "Next \(nextDueAt.dotYMD())",
                        systemImage: "bell"
                    )
                    .font(Theme.Typography.metaSemibold)
                    .monospacedDigit()
                    .foregroundStyle(
                        record.dueStatus == .overdue
                            ? Theme.accentHeart
                            : (record.dueStatus == .dueSoon ? Color(hex: "#9E6E1B") : Theme.action)
                    )
                }
            }

            if let clinicName = record.clinicName, !clinicName.isEmpty {
                Label(clinicName, systemImage: "cross.case")
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(2)
            }

            if let note = record.note, !note.isEmpty {
                Text(note)
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.inkPrimary)
                    .lineSpacing(3)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        Theme.surfaceMuted.opacity(0.65),
                        in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                    )
            }

            // Footer: recorder & conditional edit/delete controls
            HStack(spacing: Theme.Spacing.sm) {
                if !record.createdByDisplayName.isEmpty {
                    Label(
                        isChinese
                            ? "记录人：\(record.createdByDisplayName)"
                            : "By \(record.createdByDisplayName)",
                        systemImage: "person.crop.circle"
                    )
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.inkTertiary)
                    .lineLimit(1)
                }

                Spacer(minLength: 4)

                if canModify {
                    Button(action: onEdit) {
                        HStack(spacing: 4) {
                            Image(systemName: "pencil")
                                .font(.system(size: 13, weight: .semibold))
                            Text(isChinese ? "编辑" : "Edit")
                                .font(Theme.Typography.metaSemibold)
                        }
                        .foregroundStyle(Theme.action)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(Theme.tint, in: Capsule())
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.95))
                    .disabled(isDeleting)

                    Button(action: onDelete) {
                        HStack(spacing: 4) {
                            if isDeleting {
                                ProgressView()
                                    .scaleEffect(0.75)
                                    .tint(Theme.accentHeart)
                            } else {
                                Image(systemName: "trash")
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            Text(isChinese ? "删除" : "Delete")
                                .font(Theme.Typography.metaSemibold)
                        }
                        .foregroundStyle(Theme.accentHeart)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(Theme.accentHeart.opacity(0.10), in: Capsule())
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.95))
                    .disabled(isDeleting)
                }
            }
            .padding(.top, 2)
        }
        .padding(Theme.Spacing.base)
        .frame(maxWidth: .infinity, alignment: .leading)
        .mettageCardSurface(cornerRadius: Theme.Radius.card, fill: Theme.card)
    }
}

private struct PetWeightRecordRowCard: View {
    let record: PetWeightRecordDto
    let canDelete: Bool
    let isDeleting: Bool
    let isChinese: Bool
    let onDelete: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.md) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(String(format: "%.2f", record.weightKg))
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Theme.inkPrimary)
                    Text("kg")
                        .font(Theme.Typography.metaSemibold)
                        .foregroundStyle(Theme.inkSecondary)
                }

                HStack(spacing: 6) {
                    Text(record.recordedAt.dotYMD())
                        .font(Theme.Typography.meta)
                        .monospacedDigit()
                        .foregroundStyle(Theme.inkSecondary)

                    if !record.createdByDisplayName.isEmpty {
                        Text("·")
                            .foregroundStyle(Theme.inkTertiary)
                        Text(record.createdByDisplayName)
                            .font(Theme.Typography.meta)
                            .foregroundStyle(Theme.inkTertiary)
                            .lineLimit(1)
                    }
                }

                if let note = record.note, !note.isEmpty {
                    Text(note)
                        .font(Theme.Typography.meta)
                        .foregroundStyle(Theme.inkSecondary)
                        .lineLimit(2)
                        .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if canDelete {
                Button(action: onDelete) {
                    Group {
                        if isDeleting {
                            ProgressView()
                                .scaleEffect(0.8)
                                .tint(Theme.accentHeart)
                        } else {
                            Image(systemName: "trash")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.accentHeart)
                        }
                    }
                    .frame(width: 34, height: 34)
                    .background(Theme.accentHeart.opacity(0.10), in: Circle())
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.94))
                .disabled(isDeleting)
                .accessibilityLabel(isChinese ? "删除体重记录" : "Delete weight record")
            }
        }
        .padding(.horizontal, Theme.Spacing.base)
        .padding(.vertical, 13)
        .mettageCardSurface(cornerRadius: Theme.Radius.md, fill: Theme.card)
    }
}

private struct PetCareEmptyStateCard: View {
    let category: PetCareCategoryFilter
    let isChinese: Bool
    let onAddRecord: () -> Void

    var body: some View {
        VStack(spacing: Theme.Spacing.md) {
            ZStack {
                Circle()
                    .fill(Theme.tint)
                    .frame(width: 56, height: 56)
                Image(systemName: category == .all ? "heart.text.square.fill" : category.sfSymbol)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Theme.action)
            }

            VStack(spacing: 5) {
                Text(
                    category == .all
                        ? (isChinese ? "还没有健康护理记录" : "No Care Records Yet")
                        : (isChinese ? "暂无「\(category.zhLabel)」记录" : "No \(category.enLabel) Records")
                )
                .font(Theme.Typography.title)
                .foregroundStyle(Theme.inkPrimary)

                Text(
                    isChinese
                        ? "随手记录疫苗、驱虫、体检、洗护与用药，重要提醒不再遗漏。"
                        : "Track vaccines, deworming, checkups, grooming, and medications in one private place."
                )
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.inkSecondary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
            }

            Button(action: onAddRecord) {
                HStack(spacing: 6) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                    Text(isChinese ? "记录第一条护理" : "Add First Care Record")
                        .font(Theme.Typography.label)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(Theme.action, in: Capsule())
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.96))
        }
        .padding(.horizontal, Theme.Spacing.lg)
        .padding(.vertical, Theme.Spacing.lg)
        .frame(maxWidth: .infinity)
        .mettageCardSurface(cornerRadius: Theme.Radius.card, fill: Theme.card)
    }
}

private struct PetCareLoadingCard: View {
    let text: String

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            ProgressView()
                .tint(Theme.action)
            Text(text)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Theme.Spacing.xl)
        .mettageCardSurface(cornerRadius: Theme.Radius.card, fill: Theme.card)
    }
}

private struct PetCareInlineErrorBanner: View {
    let message: String
    let isChinese: Bool
    let onRetry: () -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.accentHeart)

            Text(message)
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.inkPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: onRetry) {
                Text(isChinese ? "重试" : "Retry")
                    .font(Theme.Typography.metaSemibold)
                    .foregroundStyle(Theme.action)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(Theme.card, in: Capsule())
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.95))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(
            Theme.accentHeart.opacity(0.10),
            in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
        )
    }
}

private struct PetCareLoadMoreButton: View {
    let isLoading: Bool
    let isChinese: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 8) {
                if isLoading {
                    ProgressView()
                        .tint(Theme.action)
                }
                Text(
                    isLoading
                        ? (isChinese ? "正在加载更多…" : "Loading more…")
                        : (isChinese ? "加载更多" : "Load More")
                )
                .font(Theme.Typography.label)
                .foregroundStyle(Theme.action)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(Theme.tint, in: Capsule())
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.98))
        .disabled(isLoading)
    }
}

private struct PetCareUnavailableCard: View {
    let icon: String
    let title: String
    let subtitle: String
    let buttonTitle: String?
    let onTapButton: (() -> Void)?

    var body: some View {
        VStack(spacing: Theme.Spacing.md) {
            ZStack {
                Circle()
                    .fill(Theme.tint)
                    .frame(width: 58, height: 58)
                Image(systemName: icon)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Theme.action)
            }

            VStack(spacing: 6) {
                Text(title)
                    .font(Theme.Typography.title)
                    .foregroundStyle(Theme.inkPrimary)
                    .multilineTextAlignment(.center)

                Text(subtitle)
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.inkSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
            }

            if let buttonTitle, let onTapButton {
                Button(action: onTapButton) {
                    Text(buttonTitle)
                        .font(Theme.Typography.label)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 11)
                        .background(Theme.action, in: Capsule())
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.96))
            }
        }
        .padding(.horizontal, Theme.Spacing.lg)
        .padding(.vertical, Theme.Spacing.xl)
        .frame(maxWidth: .infinity)
        .mettageCardSurface(cornerRadius: Theme.Radius.card, fill: Theme.card)
    }
}
