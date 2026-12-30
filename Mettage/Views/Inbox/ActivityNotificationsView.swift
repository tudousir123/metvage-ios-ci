import SwiftUI

/// Lightweight activity notification center covering comments, likes, pet follows, and family joins.
/// Features an olive-green & warm-cream aesthetic, 4 segment tabs with unread badges, unread-only
/// filter, immediate local read marking with server sync, and smooth navigation to post/pet details.
struct ActivityNotificationsView: View {
    let session: AppSession
    let repo: DataRepository
    @Binding var state: ActivityNotificationState

    @State private var selectedPost: Post?
    @State private var selectedPet: Pet?
    @State private var openingNotificationId: String?
    @State private var isMarkingAllRead: Bool = false

    private var remoteRepo: RemoteAPIRepository? {
        repo as? RemoteAPIRepository
    }

    var body: some View {
        ScrollView {
            mainScrollContent
        }
        .background(Theme.canvas.ignoresSafeArea())
        .navigationTitle(session.t("互动通知", "Activity"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarBackground(Theme.canvas, for: .navigationBar)
        .toolbarColorScheme(.light, for: .navigationBar)
        .toolbar {
            toolbarMarkAllItem
        }
        .refreshable {
            await loadFirstPage(isPullToRefresh: true)
        }
        .onAppear {
            session.pushDetail()
        }
        .onDisappear {
            session.popDetail()
        }
        .onChange(of: session.currentUserId, initial: true) { _, newUserId in
            handleAccountChange(to: newUserId)
        }
        .onChange(of: session.postsVersion) { _, _ in
            purgeBlockedAndRefresh()
        }
        .onChange(of: session.dataVersion) { _, _ in
            purgeBlockedAndRefresh()
        }
        .navigationDestination(item: $selectedPost) { post in
            PostDetailView(post: post, session: session, repo: repo) { pet in
                selectedPet = pet
            }
        }
        .navigationDestination(item: $selectedPet) { pet in
            PetProfileView(pet: pet, session: session, repo: repo, isPushedDetail: true)
        }
    }

    // MARK: - Main Content Sections (Small ViewBuilders for Fast Type-Checking)

    @ViewBuilder
    private var mainScrollContent: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            if !session.isLoggedIn {
                signedOutCard
            } else if remoteRepo == nil {
                offlineUnavailableCard
            } else {
                filterHeader
                contentSection
            }
        }
        .padding(.horizontal, Theme.Spacing.base)
        .padding(.top, Theme.Spacing.md)
        .padding(.bottom, Theme.Spacing.xl)
    }

    @ToolbarContentBuilder
    private var toolbarMarkAllItem: some ToolbarContent {
        if session.isLoggedIn, remoteRepo != nil, state.unreadCount > 0 {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    markAllRead()
                } label: {
                    if isMarkingAllRead {
                        ProgressView()
                            .tint(Theme.action)
                    } else {
                        Text(session.t("全部已读", "Mark All Read"))
                            .font(Theme.Typography.label)
                            .foregroundStyle(Theme.action)
                    }
                }
                .disabled(isMarkingAllRead)
                .accessibilityLabel(session.t("全部标记为已读", "Mark all notifications as read"))
            }
        }
    }

    @ViewBuilder
    private var filterHeader: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            segmentBar
            summaryAndUnreadToggleRow
        }
    }

    private var segmentBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Spacing.sm) {
                ForEach(ActivityNotificationSegment.allCases) { segment in
                    ActivitySegmentPill(
                        title: segment.title(isChinese: session.isChinese),
                        badgeCount: state.unreadCount(for: segment),
                        isSelected: state.selectedSegment == segment
                    ) {
                        selectSegment(segment)
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var summaryAndUnreadToggleRow: some View {
        HStack(spacing: Theme.Spacing.sm) {
            summaryPill

            if state.isUsingLegacyFallback {
                Text(session.t("兼容模式", "Comments only"))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.inkSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Theme.surfaceMuted, in: Capsule())
            }

            Spacer(minLength: 4)

            unreadOnlyToggleButton
        }
    }

    @ViewBuilder
    private var summaryPill: some View {
        if state.unreadCount > 0 {
            Label(
                session.t("\(state.unreadCount) 条未读", "\(state.unreadCount) unread"),
                systemImage: "bell.badge.fill"
            )
            .font(Theme.Typography.metaSemibold)
            .foregroundStyle(Theme.action)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(Theme.tint, in: Capsule())
        } else {
            Label(
                session.t("已全部阅读", "All caught up"),
                systemImage: "checkmark.circle.fill"
            )
            .font(Theme.Typography.meta)
            .foregroundStyle(Theme.inkSecondary)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(Theme.surfaceMuted, in: Capsule())
        }
    }

    private var unreadOnlyToggleButton: some View {
        Button {
            toggleUnreadOnly()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: state.unreadOnly ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13, weight: .semibold))
                Text(session.t("仅看未读", "Unread only"))
                    .font(Theme.Typography.metaSemibold)
            }
            .foregroundStyle(state.unreadOnly ? .white : Theme.inkSecondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                state.unreadOnly ? Theme.action : Theme.pillUnselected,
                in: Capsule()
            )
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.96))
        .accessibilityAddTraits(state.unreadOnly ? .isSelected : [])
    }

    @ViewBuilder
    private var contentSection: some View {
        let visible = state.visibleItems

        if (state.isLoading || state.isLoadingMore) && visible.isEmpty {
            loadingStateView
        } else if let errorMessage = state.errorMessage, visible.isEmpty {
            errorStateCard(message: errorMessage)
        } else if visible.isEmpty {
            emptyStateSection
        } else {
            if let errorMessage = state.errorMessage {
                inlineErrorBanner(message: errorMessage)
            }
            notificationListSection(items: visible)
        }
    }

    private func notificationListSection(items: [ActivityNotificationItemDto]) -> some View {
        LazyVStack(spacing: Theme.Spacing.md) {
            ForEach(items) { item in
                ActivityNotificationRowCard(
                    item: item,
                    isOpening: openingNotificationId == item.id,
                    isChinese: session.isChinese
                ) {
                    handleTap(on: item)
                }
            }

            if state.hasMore {
                paginationFooter
            }
        }
    }

    // MARK: - State Cards

    private func inlineErrorBanner(message: String) -> some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.accentHeart)
            Text(message)
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.inkPrimary)
                .lineLimit(2)
            Spacer()
            Button(session.t("重试", "Retry")) {
                Task { await loadFirstPage(isPullToRefresh: true) }
            }
            .font(Theme.Typography.metaSemibold)
            .foregroundStyle(Theme.action)
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, 10)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
        .mettageCardShadow()
    }

    private var loadingStateView: some View {
        VStack(spacing: Theme.Spacing.md) {
            ProgressView()
                .tint(Theme.action)
            Text(
                state.isLoadingMore
                    ? session.t("正在继续加载更早通知...", "Loading earlier notifications...")
                    : session.t("正在加载互动通知...", "Loading notifications...")
            )
            .font(Theme.Typography.meta)
            .foregroundStyle(Theme.inkSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 64)
    }

    private var signedOutCard: some View {
        VStack(spacing: Theme.Spacing.base) {
            Image(systemName: "bell.slash")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(Theme.hero)
            Text(session.t("登录后查看互动通知", "Sign in to view activity"))
                .font(Theme.Typography.title)
                .foregroundStyle(Theme.inkPrimary)
            Text(session.t("评论、点赞、新增关注与家庭相册动态都会汇总在这里，随时直达原帖或宠物主页。", "Comments, likes, new followers, and family album updates appear here."))
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkSecondary)
                .multilineTextAlignment(.center)
            Button {
                session.showLoginSheet = true
            } label: {
                Text(session.t("立即登录", "Sign In"))
                    .font(Theme.Typography.label)
                    .foregroundStyle(.white)
                    .padding(.horizontal, Theme.Spacing.lg)
                    .padding(.vertical, Theme.Spacing.md)
                    .background(Theme.action, in: Capsule())
            }
            .buttonStyle(ScaleButtonStyle())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .padding(.horizontal, Theme.Spacing.lg)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }

    private var offlineUnavailableCard: some View {
        VStack(spacing: Theme.Spacing.base) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(Theme.hero)
            Text(session.t("暂无法获取在线通知", "Activity is offline"))
                .font(Theme.Typography.title)
                .foregroundStyle(Theme.inkPrimary)
            Text(session.t("当前处于本地离线模式，连接在线服务后即可查看实时互动通知。", "You're currently in local offline mode. Connect to view live activity notifications."))
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .padding(.horizontal, Theme.Spacing.lg)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }

    private func errorStateCard(message: String) -> some View {
        VStack(spacing: Theme.Spacing.base) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(Theme.accentHeart)
            Text(session.t("通知加载失败", "Couldn't load notifications"))
                .font(Theme.Typography.title)
                .foregroundStyle(Theme.inkPrimary)
            Text(message)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkSecondary)
                .multilineTextAlignment(.center)
            Button {
                Task { await loadFirstPage(isPullToRefresh: false) }
            } label: {
                Text(session.t("重新加载", "Try Again"))
                    .font(Theme.Typography.label)
                    .foregroundStyle(.white)
                    .padding(.horizontal, Theme.Spacing.lg)
                    .padding(.vertical, Theme.Spacing.md)
                    .background(Theme.action, in: Capsule())
            }
            .buttonStyle(ScaleButtonStyle())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .padding(.horizontal, Theme.Spacing.lg)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }

    @ViewBuilder
    private var emptyStateSection: some View {
        VStack(spacing: Theme.Spacing.md) {
            emptyStateCard

            if state.hasMore {
                Button {
                    Task { await loadMoreWhenEmpty() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 14, weight: .semibold))
                        Text(session.t("继续加载更早通知", "Load earlier notifications"))
                            .font(Theme.Typography.label)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, Theme.Spacing.lg)
                    .padding(.vertical, Theme.Spacing.md)
                    .background(Theme.action, in: Capsule())
                }
                .buttonStyle(ScaleButtonStyle())
                .disabled(state.isLoading || state.isLoadingMore)
            }
        }
    }

    private var emptyStateCard: some View {
        VStack(spacing: Theme.Spacing.base) {
            Image(systemName: emptyStateSymbol)
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(Theme.hero)
            Text(emptyStateTitle)
                .font(Theme.Typography.title)
                .foregroundStyle(Theme.inkPrimary)
            Text(emptyStateSubtitle)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkSecondary)
                .multilineTextAlignment(.center)

            if state.unreadOnly {
                Button {
                    toggleUnreadOnly()
                } label: {
                    Text(session.t("查看全部通知", "Show all notifications"))
                        .font(Theme.Typography.label)
                        .foregroundStyle(Theme.action)
                        .padding(.horizontal, Theme.Spacing.base)
                        .padding(.vertical, Theme.Spacing.sm)
                        .background(Theme.tint, in: Capsule())
                }
                .buttonStyle(ScaleButtonStyle())
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 52)
        .padding(.horizontal, Theme.Spacing.lg)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }

    private var emptyStateSymbol: String {
        switch state.selectedSegment {
        case .all:
            return state.unreadOnly ? "checkmark.seal" : "bell.and.waves.left.and.right"
        case .comment:
            return "bubble.left.and.bubble.right"
        case .likesAndFollows:
            return "heart.circle"
        case .family:
            return "person.2.crop.square.stack"
        }
    }

    private var emptyStateTitle: String {
        if state.unreadOnly {
            return session.t("暂无未读通知", "No unread notifications")
        }
        switch state.selectedSegment {
        case .all:
            return session.t("还没有收到互动通知", "No activity yet")
        case .comment:
            return session.t("还没有新的评论通知", "No comment notifications")
        case .likesAndFollows:
            return session.t("还没有新的赞与关注", "No likes or follows yet")
        case .family:
            return session.t("还没有家庭相册通知", "No family updates yet")
        }
    }

    private var emptyStateSubtitle: String {
        if state.unreadOnly {
            return session.t("当前筛选下的通知都已阅读完毕。", "You're all caught up for this filter.")
        }
        switch state.selectedSegment {
        case .all:
            return session.t("当有人评论、点赞、关注毛孩子或加入家庭共编相册时，会第一时间出现在这里。", "Comments, likes, follows, and family joins will show up here.")
        case .comment:
            return session.t("其他毛孩子在你动态下的新留言会汇总在这里。", "New comments on your posts will appear here.")
        case .likesAndFollows:
            return session.t("收到暖心点赞或新的毛孩子关注时会提醒你。", "Post likes and new pet followers will appear here.")
        case .family:
            return session.t("家人接受邀请加入宠物共编相册后会通知你。", "You'll be notified when family members join a shared pet album.")
        }
    }

    private var paginationFooter: some View {
        HStack {
            Spacer()
            if state.isLoadingMore {
                ProgressView()
                    .tint(Theme.action)
            } else {
                Button {
                    Task { await loadNextPage() }
                } label: {
                    Text(session.t("加载更多通知", "Load more"))
                        .font(Theme.Typography.label)
                        .foregroundStyle(Theme.action)
                        .padding(.horizontal, Theme.Spacing.base)
                        .padding(.vertical, Theme.Spacing.sm)
                        .background(Theme.tint, in: Capsule())
                }
                .buttonStyle(ScaleButtonStyle())
            }
            Spacer()
        }
        .padding(.vertical, Theme.Spacing.sm)
        .onAppear {
            guard state.hasMore, !state.isLoadingMore, !state.isLoading else { return }
            Task { await loadNextPage() }
        }
    }

    // MARK: - Actions & Async Loads

    private func handleAccountChange(to newUserId: UUID?) {
        state.resetForAccountChange(to: newUserId)
        selectedPost = nil
        selectedPet = nil
        openingNotificationId = nil
        if newUserId != nil, remoteRepo != nil {
            Task {
                await loadFirstPage(isPullToRefresh: false)
            }
        }
    }

    private func selectSegment(_ segment: ActivityNotificationSegment) {
        guard state.selectSegment(segment) else { return }
        session.hapticSelectionCount &+= 1
        Task {
            await loadFirstPage(isPullToRefresh: true)
        }
    }

    private func toggleUnreadOnly() {
        guard state.setUnreadOnly(!state.unreadOnly) else { return }
        session.hapticSelectionCount &+= 1
        Task {
            await loadFirstPage(isPullToRefresh: true)
        }
    }

    private func purgeBlockedAndRefresh() {
        guard remoteRepo != nil, session.isLoggedIn, session.currentUserId != nil else { return }
        state.purgeCachedItemsAndInvalidate()
        Task {
            await loadFirstPage(isPullToRefresh: true)
        }
    }

    private static func isCancellationError(_ error: Error) -> Bool {
        if error is CancellationError {
            return true
        }
        if let urlError = error as? URLError, urlError.code == .cancelled {
            return true
        }
        if case .network(let underlying) = error as? APIError,
           let urlError = underlying as? URLError,
           urlError.code == .cancelled {
            return true
        }
        return false
    }

    private func loadFirstPage(isPullToRefresh: Bool) async {
        guard let apiRepo = remoteRepo,
              let accountId = session.currentUserId,
              session.isLoggedIn else { return }
        if !isPullToRefresh, state.isLoading { return }

        state.resetForAccountChange(to: accountId)
        guard state.beginLoading(isAppending: false) else { return }
        let generation = state.requestGeneration
        let capturedSessionGen = apiRepo.api.sessionGeneration
        let category = state.selectedSegment.apiQueryCategory
        let unreadOnly = state.unreadOnly

        do {
            let result = try await apiRepo.fetchActivityNotifications(
                category: category,
                unreadOnly: unreadOnly,
                limit: 20,
                cursor: nil,
                expectedAccountId: accountId,
                expectedSessionGen: capturedSessionGen
            )
            guard !Task.isCancelled,
                  session.currentUserId == accountId,
                  apiRepo.api.sessionGeneration == capturedSessionGen else {
                state.cancelLoadingIfCurrent(isAppending: false, forAccountID: accountId, generation: generation)
                return
            }
            let applied = state.applyLoadedPage(
                result.response,
                isAppending: false,
                usedLegacyFallback: result.usedLegacyFallback,
                forAccountID: accountId,
                generation: generation,
                isBlocked: { apiRepo.isActivityNotificationBlocked($0) }
            )
            if applied {
                await autoContinuePaginationIfEmpty(
                    apiRepo: apiRepo,
                    accountId: accountId,
                    expectedGeneration: generation
                )
            }
        } catch {
            if Self.isCancellationError(error) || Task.isCancelled {
                state.cancelLoadingIfCurrent(isAppending: false, forAccountID: accountId, generation: generation)
                return
            }
            guard session.currentUserId == accountId,
                  apiRepo.api.sessionGeneration == capturedSessionGen else {
                state.cancelLoadingIfCurrent(isAppending: false, forAccountID: accountId, generation: generation)
                return
            }
            let message = (error as? APIError)?.errorDescription ?? error.localizedDescription
            state.applyFailure(message, isAppending: false, forAccountID: accountId, generation: generation)
        }
    }

    private func autoContinuePaginationIfEmpty(
        apiRepo: RemoteAPIRepository,
        accountId: UUID,
        expectedGeneration: UInt64
    ) async {
        var autoPagesLoaded = 0
        while !Task.isCancelled,
              session.currentUserId == accountId,
              state.requestGeneration == expectedGeneration,
              state.shouldAutoContinuePagination(autoPagesLoaded: autoPagesLoaded) {
            let didApply = await loadNextPage(expectedGeneration: expectedGeneration)
            guard didApply else { break }
            autoPagesLoaded += 1
        }
    }

    private func loadMoreWhenEmpty() async {
        guard let apiRepo = remoteRepo,
              let accountId = session.currentUserId,
              session.isLoggedIn else { return }
        let generation = state.requestGeneration
        await autoContinuePaginationIfEmpty(
            apiRepo: apiRepo,
            accountId: accountId,
            expectedGeneration: generation
        )
    }

    @discardableResult
    private func loadNextPage(expectedGeneration: UInt64? = nil) async -> Bool {
        guard let apiRepo = remoteRepo,
              let accountId = session.currentUserId,
              session.isLoggedIn else { return false }
        if let expectedGeneration, state.requestGeneration != expectedGeneration {
            return false
        }
        guard let cursor = state.nextCursor,
              state.beginLoading(isAppending: true) else { return false }
        let generation = expectedGeneration ?? state.requestGeneration
        let capturedSessionGen = apiRepo.api.sessionGeneration
        let category = state.selectedSegment.apiQueryCategory
        let unreadOnly = state.unreadOnly

        do {
            let result = try await apiRepo.fetchActivityNotifications(
                category: category,
                unreadOnly: unreadOnly,
                limit: 20,
                cursor: cursor,
                expectedAccountId: accountId,
                expectedSessionGen: capturedSessionGen
            )
            guard !Task.isCancelled,
                  session.currentUserId == accountId,
                  apiRepo.api.sessionGeneration == capturedSessionGen else {
                state.cancelLoadingIfCurrent(isAppending: true, forAccountID: accountId, generation: generation)
                return false
            }
            return state.applyLoadedPage(
                result.response,
                isAppending: true,
                usedLegacyFallback: result.usedLegacyFallback,
                forAccountID: accountId,
                generation: generation,
                isBlocked: { apiRepo.isActivityNotificationBlocked($0) }
            )
        } catch {
            if Self.isCancellationError(error) || Task.isCancelled {
                state.cancelLoadingIfCurrent(isAppending: true, forAccountID: accountId, generation: generation)
                return false
            }
            guard session.currentUserId == accountId,
                  apiRepo.api.sessionGeneration == capturedSessionGen else {
                state.cancelLoadingIfCurrent(isAppending: true, forAccountID: accountId, generation: generation)
                return false
            }
            let message = (error as? APIError)?.errorDescription ?? error.localizedDescription
            state.applyFailure(message, isAppending: true, forAccountID: accountId, generation: generation)
            return false
        }
    }

    private func refreshUnreadSummarySilently(
        apiRepo: RemoteAPIRepository,
        accountId: UUID,
        capturedSessionGen: UInt64
    ) async {
        let generation = state.requestGeneration
        do {
            let result = try await apiRepo.fetchActivityUnreadSummary(
                expectedAccountId: accountId,
                expectedSessionGen: capturedSessionGen
            )
            guard !Task.isCancelled,
                  session.currentUserId == accountId,
                  apiRepo.api.sessionGeneration == capturedSessionGen else { return }
            _ = state.applyUnreadSummary(
                result.summary,
                usedLegacyFallback: result.usedLegacyFallback,
                forAccountID: accountId,
                generation: generation
            )
        } catch {
            // Silent resync: leave existing UI intact on error.
        }
    }

    private func handleTap(on item: ActivityNotificationItemDto) {
        guard openingNotificationId == nil,
              session.isLoggedIn,
              let capturedAccountId = session.currentUserId,
              let apiRepo = remoteRepo else { return }

        session.hapticSelectionCount &+= 1
        let capturedSessionGen = apiRepo.api.sessionGeneration

        let previousReadAt = item.readAt
        let didMarkLocally = state.markReadLocally(notificationId: item.id)
        let shouldSyncRead = didMarkLocally || !item.isRead
        let readSyncGeneration = state.requestGeneration

        if shouldSyncRead {
            Task {
                guard let request = MarkNotificationsReadRequestDto.ids([item.id]) else {
                    if didMarkLocally,
                       session.currentUserId == capturedAccountId,
                       apiRepo.api.sessionGeneration == capturedSessionGen {
                        _ = state.rollbackMarkReadLocally(
                            notificationId: item.id,
                            previousReadAt: previousReadAt,
                            forAccountID: capturedAccountId,
                            generation: readSyncGeneration
                        )
                    }
                    return
                }
                do {
                    let response = try await apiRepo.markActivityNotificationsRead(
                        request,
                        expectedAccountId: capturedAccountId,
                        expectedSessionGen: capturedSessionGen
                    )
                    guard !Task.isCancelled,
                          session.currentUserId == capturedAccountId,
                          apiRepo.api.sessionGeneration == capturedSessionGen else { return }
                    _ = state.reconcileMarkReadResponse(
                        response,
                        forAccountID: capturedAccountId,
                        generation: readSyncGeneration
                    )
                } catch {
                    guard session.currentUserId == capturedAccountId,
                          apiRepo.api.sessionGeneration == capturedSessionGen else { return }
                    if didMarkLocally {
                        let rolledBack = state.rollbackMarkReadLocally(
                            notificationId: item.id,
                            previousReadAt: previousReadAt,
                            forAccountID: capturedAccountId,
                            generation: readSyncGeneration
                        )
                        if !rolledBack, !Self.isCancellationError(error), !Task.isCancelled {
                            await refreshUnreadSummarySilently(
                                apiRepo: apiRepo,
                                accountId: capturedAccountId,
                                capturedSessionGen: capturedSessionGen
                            )
                        }
                    } else if !Self.isCancellationError(error), !Task.isCancelled {
                        await refreshUnreadSummarySilently(
                            apiRepo: apiRepo,
                            accountId: capturedAccountId,
                            capturedSessionGen: capturedSessionGen
                        )
                    }
                }
            }
        }

        if let postId = item.postId?.trimmingCharacters(in: .whitespacesAndNewlines),
           !postId.isEmpty {
            openingNotificationId = item.id
            Task {
                let resolution = await apiRepo.resolvePostForNotification(
                    postIdString: postId,
                    viewerPetId: session.activePetId
                )
                if openingNotificationId == item.id {
                    openingNotificationId = nil
                }

                guard session.currentUserId == capturedAccountId,
                      apiRepo.api.sessionGeneration == capturedSessionGen else { return }
                switch resolution {
                case .resolved(let post):
                    selectedPost = post
                case .inaccessible:
                    _ = state.removeItems(forPostId: postId)
                    session.showToast(
                        icon: "lock.slash",
                        text: session.t("原帖已不可访问", "Original post is no longer accessible"),
                        tint: Theme.accentHeart
                    )
                case .transientFailure:
                    session.showToast(
                        icon: "wifi.exclamationmark",
                        text: session.t("加载失败，请稍后重试", "Failed to load. Please try again later."),
                        tint: Theme.accentHeart
                    )
                case .cancelled:
                    break
                }
            }
            return
        }

        if let petUUID = item.petUUID {
            openingNotificationId = item.id
            Task {
                let resolution = await apiRepo.resolvePetForNotification(petId: petUUID)
                if openingNotificationId == item.id {
                    openingNotificationId = nil
                }

                guard session.currentUserId == capturedAccountId,
                      apiRepo.api.sessionGeneration == capturedSessionGen else { return }
                switch resolution {
                case .resolved(let pet):
                    selectedPet = pet
                case .inaccessible:
                    _ = state.removeItems(forPetId: petUUID.uuidString.lowercased())
                    session.showToast(
                        icon: "pawprint.slash",
                        text: session.t("该宠物主页暂不可访问", "Pet profile is no longer accessible"),
                        tint: Theme.accentHeart
                    )
                case .transientFailure:
                    session.showToast(
                        icon: "wifi.exclamationmark",
                        text: session.t("加载失败，请稍后重试", "Failed to load. Please try again later."),
                        tint: Theme.accentHeart
                    )
                case .cancelled:
                    break
                }
            }
        }
    }

    private func markAllRead() {
        guard !isMarkingAllRead,
              state.unreadCount > 0,
              session.isLoggedIn,
              let capturedAccountId = session.currentUserId,
              let apiRepo = remoteRepo else { return }

        isMarkingAllRead = true
        session.hapticSelectionCount &+= 1
        let capturedGeneration = state.requestGeneration
        let capturedSessionGen = apiRepo.api.sessionGeneration

        Task {
            defer { isMarkingAllRead = false }
            do {
                let response = try await apiRepo.markActivityNotificationsRead(
                    .markAll,
                    expectedAccountId: capturedAccountId,
                    expectedSessionGen: capturedSessionGen
                )
                guard !Task.isCancelled,
                      session.currentUserId == capturedAccountId,
                      apiRepo.api.sessionGeneration == capturedSessionGen else { return }
                let applied = state.applyMarkAllReadIfCurrent(
                    response,
                    forAccountID: capturedAccountId,
                    generation: capturedGeneration
                )
                if applied {
                    session.hapticSuccessCount &+= 1
                    session.showToast(
                        icon: "checkmark.circle.fill",
                        text: session.t("已全部标记为已读", "Marked all as read"),
                        tint: Theme.action
                    )
                }
            } catch {
                guard !Self.isCancellationError(error),
                      !Task.isCancelled,
                      session.currentUserId == capturedAccountId,
                      apiRepo.api.sessionGeneration == capturedSessionGen else { return }
                let message = (error as? APIError)?.errorDescription ?? error.localizedDescription
                session.showToast(
                    icon: "exclamationmark.triangle.fill",
                    text: session.t("操作失败：\(message)", "Failed: \(message)"),
                    tint: Theme.accentHeart
                )
            }
        }
    }
}

// MARK: - Extracted Subviews

private struct ActivitySegmentPill: View {
    let title: String
    let badgeCount: Int
    let isSelected: Bool
    let onTap: () -> Void

    private var badgeLabel: String {
        badgeCount > 99 ? "99+" : "\(badgeCount)"
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(isSelected ? .white : Theme.inkPrimary)

                if badgeCount > 0 {
                    Text(badgeLabel)
                        .font(.system(size: 11, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? Theme.action : .white)
                        .padding(.horizontal, badgeCount > 9 ? 5 : 4)
                        .frame(minWidth: 18, minHeight: 18)
                        .background(
                            isSelected ? Color.white.opacity(0.92) : Theme.accentHeart,
                            in: Capsule()
                        )
                }
            }
            .padding(.horizontal, 14)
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

private struct ActivityNotificationRowCard: View {
    let item: ActivityNotificationItemDto
    let isOpening: Bool
    let isChinese: Bool
    let onTap: () -> Void

    private var iconSpec: (symbol: String, foreground: Color, background: Color) {
        switch item.type {
        case .comment:
            return ("bubble.left.fill", Theme.action, Theme.tint)
        case .postLike:
            return ("heart.fill", Theme.accentHeart, Theme.accentHeart.opacity(0.14))
        case .petFollow:
            return ("pawprint.fill", Theme.hero, Theme.tint)
        case .familyJoined:
            return ("person.2.fill", Theme.honey, Theme.honey.opacity(0.16))
        case .unknown:
            return ("bell.fill", Theme.inkSecondary, Theme.surfaceMuted)
        }
    }

    private var resolvedTitle: String {
        let trimmed = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        let actor = item.actorDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let speaker = actor.isEmpty ? (isChinese ? "有用户" : "Someone") : actor
        switch item.type {
        case .comment:
            return isChinese ? "\(speaker) 评论了你的动态" : "\(speaker) commented on your post"
        case .postLike:
            return isChinese ? "\(speaker) 赞了你的动态" : "\(speaker) liked your post"
        case .petFollow:
            return isChinese ? "\(speaker) 关注了你的宠物" : "\(speaker) followed your pet"
        case .familyJoined:
            return isChinese ? "\(speaker) 加入了家庭共编相册" : "\(speaker) joined your family album"
        case .unknown:
            return isChinese ? "\(speaker) 发来一条新通知" : "New activity from \(speaker)"
        }
    }

    private var destinationCue: String? {
        if item.postUUID != nil {
            return isChinese ? "查看动态" : "View post"
        }
        if item.petUUID != nil {
            return isChinese ? "查看宠物主页" : "View pet profile"
        }
        return nil
    }

    private var cleanedPreviewText: String? {
        guard let trimmed = item.previewText?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private var cleanedPetNickname: String? {
        guard let trimmed = item.petNickname?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private var cleanedActorHandle: String? {
        guard let trimmed = item.actorHandle?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .top, spacing: Theme.Spacing.md) {
                typeBadgeView
                textBodyColumn
            }
            .padding(Theme.Spacing.base)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .strokeBorder(
                        item.isRead ? Color.clear : Theme.action.opacity(0.24),
                        lineWidth: 1
                    )
            )
            .mettageCardShadow()
            .contentShape(Rectangle())
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.985))
        .disabled(isOpening)
        .accessibilityElement(children: .combine)
    }

    private var typeBadgeView: some View {
        let spec = iconSpec
        return ZStack(alignment: .topTrailing) {
            Circle()
                .fill(spec.background)
                .frame(width: 42, height: 42)
                .overlay(
                    Image(systemName: spec.symbol)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(spec.foreground)
                )

            if !item.isRead {
                Circle()
                    .fill(Theme.accentHeart)
                    .frame(width: 9, height: 9)
                    .overlay(Circle().strokeBorder(Theme.card, lineWidth: 1.5))
                    .offset(x: 1, y: -1)
                    .accessibilityHidden(true)
            }
        }
    }

    private var textBodyColumn: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 6) {
                Text(resolvedTitle)
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.inkPrimary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)

                Spacer(minLength: 4)

                if isOpening {
                    ProgressView()
                        .scaleEffect(0.75)
                        .tint(Theme.action)
                } else {
                    Text(item.createdAt.relativeLabel(isChinese: isChinese))
                        .font(Theme.Typography.meta)
                        .foregroundStyle(Theme.inkTertiary)
                        .lineLimit(1)
                }
            }

            if cleanedPetNickname != nil || cleanedActorHandle != nil {
                metaTagRow
            }

            if let preview = cleanedPreviewText {
                Text(preview)
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.inkSecondary)
                    .lineSpacing(2.5)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(
                        item.isRead ? Theme.surfaceMuted.opacity(0.75) : Theme.tint.opacity(0.55),
                        in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                    )
            }

            if let cue = destinationCue {
                HStack(spacing: 4) {
                    Text(cue)
                        .font(.system(size: 12, weight: .semibold))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundStyle(Theme.action)
                .padding(.top, 1)
            }
        }
    }

    private var metaTagRow: some View {
        HStack(spacing: 6) {
            if let petNickname = cleanedPetNickname {
                HStack(spacing: 3) {
                    Image(systemName: "pawprint.fill")
                        .font(.system(size: 10, weight: .semibold))
                    Text(petNickname)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(Theme.action)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Theme.tint.opacity(0.7), in: Capsule())
            }

            if let handle = cleanedActorHandle {
                Text(handle)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(Theme.inkTertiary)
                    .lineLimit(1)
            }
        }
    }
}
