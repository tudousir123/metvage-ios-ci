import SwiftUI

/// In-app inbox listing comments received from other pets on the current user's posts.
/// Tapping an item opens the original `PostDetailView` to read context and reply, and
/// marks comments on that post as read.
struct CommentInboxView: View {
    let session: AppSession
    let repo: DataRepository
    @Binding var state: CommentInboxState

    @State private var selectedPost: Post?
    @State private var selectedPet: Pet?
    @State private var openingCommentId: String?
    @State private var isMarkingAllRead: Bool = false

    private var remoteRepo: RemoteAPIRepository? {
        repo as? RemoteAPIRepository
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                if !session.isLoggedIn {
                    signedOutCard
                } else if remoteRepo == nil {
                    offlineUnavailableCard
                } else if state.isLoading && state.items.isEmpty {
                    loadingStateView
                } else if let errorMessage = state.errorMessage, state.items.isEmpty {
                    errorStateCard(message: errorMessage)
                } else if state.items.isEmpty {
                    emptyStateCard
                } else {
                    summaryBar

                    if let errorMessage = state.errorMessage {
                        inlineErrorBanner(message: errorMessage)
                    }

                    LazyVStack(spacing: Theme.Spacing.md) {
                        ForEach(state.items) { item in
                            CommentInboxRowCard(
                                item: item,
                                cachedCommenterPet: item.commenterPetUUID.flatMap { repo.fetchPet(id: $0) },
                                isOpening: openingCommentId == item.commentId,
                                isChinese: session.isChinese
                            ) {
                                openOriginalPost(for: item)
                            }
                        }

                        if state.hasMore {
                            paginationFooter
                        }
                    }
                }
            }
            .padding(.horizontal, Theme.Spacing.base)
            .padding(.top, Theme.Spacing.md)
            .padding(.bottom, Theme.Spacing.xl)
        }
        .background(Theme.canvas.ignoresSafeArea())
        .navigationTitle(session.t("新留言", "Comment Inbox"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarBackground(Theme.canvas, for: .navigationBar)
        .toolbarColorScheme(.light, for: .navigationBar)
        .toolbar {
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
                    .accessibilityLabel(session.t("全部标记为已读", "Mark all comments as read"))
                }
            }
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
            state.resetForAccountChange(to: newUserId)
            selectedPost = nil
            selectedPet = nil
            openingCommentId = nil
            if newUserId != nil, remoteRepo != nil {
                Task {
                    await loadFirstPage(isPullToRefresh: false)
                }
            }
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

    // MARK: - Summary & State Cards

    private var summaryBar: some View {
        HStack(spacing: Theme.Spacing.sm) {
            if state.unreadCount > 0 {
                Label(
                    session.t("\(state.unreadCount) 条未读留言", "\(state.unreadCount) unread"),
                    systemImage: "bell.badge.fill"
                )
                .font(Theme.Typography.metaSemibold)
                .foregroundStyle(Theme.action)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Theme.tint, in: Capsule())
            } else {
                Label(
                    session.t("已全部阅读", "All caught up"),
                    systemImage: "checkmark.circle.fill"
                )
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.inkSecondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Theme.surfaceMuted, in: Capsule())
            }
            Spacer()
        }
    }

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
            Text(session.t("正在加载新留言...", "Loading comments..."))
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
            Text(session.t("登录后查看新留言", "Sign in to view your comment inbox"))
                .font(Theme.Typography.title)
                .foregroundStyle(Theme.inkPrimary)
            Text(session.t("其他毛孩子在你动态下的新留言会汇总在这里，方便随时回原帖作答。", "Comments from other pets on your posts appear here so you can jump back and reply."))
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
            Text(session.t("暂无法获取在线留言", "Comment inbox is offline"))
                .font(Theme.Typography.title)
                .foregroundStyle(Theme.inkPrimary)
            Text(session.t("当前处于本地离线模式，连接在线服务后即可查看真实收到的新留言。", "You're currently in local offline mode. Connect to the server to view real comments on your posts."))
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
            Text(session.t("新留言加载失败", "Couldn't load comment inbox"))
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

    private var emptyStateCard: some View {
        VStack(spacing: Theme.Spacing.base) {
            Image(systemName: "bubble.left.and.bubble.right")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(Theme.hero)
            Text(session.t("还没有收到新留言", "No new comments yet"))
                .font(Theme.Typography.title)
                .foregroundStyle(Theme.inkPrimary)
            Text(session.t("当其他毛孩子在你的动态下提问或打招呼时，会第一时间出现在这里。", "When other pets leave a comment or question on your posts, you'll see it here."))
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 52)
        .padding(.horizontal, Theme.Spacing.lg)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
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
                    Text(session.t("加载更多留言", "Load more comments"))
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

    // MARK: - Actions

    private func purgeBlockedAndRefresh() {
        guard remoteRepo != nil, session.isLoggedIn, session.currentUserId != nil else { return }
        state.purgeCachedItemsAndInvalidate()
        Task {
            await loadFirstPage(isPullToRefresh: true)
        }
    }

    private func loadFirstPage(isPullToRefresh: Bool) async {
        guard let apiRepo = remoteRepo,
              let accountId = session.currentUserId,
              session.isLoggedIn else { return }
        if !isPullToRefresh, state.isLoading { return }
        state.resetForAccountChange(to: accountId)
        guard state.beginLoading(isAppending: false) else { return }
        let generation = state.requestGeneration

        do {
            let response = try await apiRepo.fetchCommentInbox(limit: 20, cursor: nil, unreadOnly: false)
            _ = state.applyLoadedPage(
                response,
                isAppending: false,
                forAccountId: accountId,
                generation: generation
            )
            _ = state.removeItems { apiRepo.isCommentInboxItemBlocked($0) }
        } catch {
            let message = (error as? APIError)?.errorDescription ?? error.localizedDescription
            state.applyFailure(message, isAppending: false, forAccountId: accountId, generation: generation)
        }
    }

    private func loadNextPage() async {
        guard let apiRepo = remoteRepo,
              let accountId = session.currentUserId,
              session.isLoggedIn,
              let cursor = state.nextCursor,
              state.beginLoading(isAppending: true) else { return }
        let generation = state.requestGeneration

        do {
            let response = try await apiRepo.fetchCommentInbox(limit: 20, cursor: cursor, unreadOnly: false)
            _ = state.applyLoadedPage(
                response,
                isAppending: true,
                forAccountId: accountId,
                generation: generation
            )
            _ = state.removeItems { apiRepo.isCommentInboxItemBlocked($0) }
        } catch {
            let message = (error as? APIError)?.errorDescription ?? error.localizedDescription
            state.applyFailure(message, isAppending: true, forAccountId: accountId, generation: generation)
        }
    }

    private func openOriginalPost(for item: CommentInboxItemDTO) {
        guard openingCommentId == nil,
              session.isLoggedIn,
              let accountId = session.currentUserId,
              let apiRepo = remoteRepo else { return }

        session.hapticSelectionCount &+= 1
        openingCommentId = item.commentId

        Task {
            let resolvedPost = await apiRepo.ensurePostForCommentInbox(
                postIdString: item.postId,
                viewerPetId: session.activePetId,
                showUnavailableToast: true
            )
            openingCommentId = nil

            guard session.currentUserId == accountId else { return }
            guard let post = resolvedPost else {
                // Purge stale preview so inaccessible / deleted / private posts leave no trace.
                _ = state.removeItems(forPostId: item.postId)
                return
            }

            let newlyReadIds = state.markReadLocally(postId: item.postId)
            let shouldSyncRead = !newlyReadIds.isEmpty || !item.isRead
            selectedPost = post

            if shouldSyncRead {
                Task {
                    if let res = try? await apiRepo.markCommentInboxRead(postId: item.postId) {
                        state.reconcileServerUnreadCount(res.unreadCount, forAccountId: accountId)
                    }
                }
            }
        }
    }

    private func markAllRead() {
        guard !isMarkingAllRead,
              state.unreadCount > 0,
              session.isLoggedIn,
              let accountId = session.currentUserId,
              let apiRepo = remoteRepo else { return }

        isMarkingAllRead = true
        session.hapticSelectionCount &+= 1

        Task {
            defer { isMarkingAllRead = false }
            do {
                let response = try await apiRepo.markCommentInboxRead(markAll: true)
                guard session.currentUserId == accountId else { return }
                _ = state.markAllReadLocally()
                state.reconcileServerUnreadCount(response.unreadCount, forAccountId: accountId)
                session.hapticSuccessCount &+= 1
                session.showToast(
                    icon: "checkmark.circle.fill",
                    text: session.t("已全部标记为已读", "Marked all as read"),
                    tint: Theme.action
                )
            } catch {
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

// MARK: - Inbox Row Card

private struct CommentInboxRowCard: View {
    let item: CommentInboxItemDTO
    let cachedCommenterPet: Pet?
    let isOpening: Bool
    let isChinese: Bool
    let onTap: () -> Void

    private var commenterDisplayName: String {
        let trimmed = item.commenterPetName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        if let cached = cachedCommenterPet?.nickname, !cached.isEmpty { return cached }
        return isChinese ? "毛孩子" : "Pet"
    }

    private var postContextTitle: String {
        let authorName = item.postAuthorPetName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !authorName.isEmpty {
            return isChinese ? "留言了 \(authorName) 的动态" : "Commented on \(authorName)'s post"
        }
        return isChinese ? "留言了你的动态" : "Commented on your post"
    }

    private var postPreviewText: String {
        let trimmed = item.postContentPreview.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        if let thumb = item.postThumbnailUrl?.trimmingCharacters(in: .whitespacesAndNewlines), !thumb.isEmpty {
            return isChinese ? "[图片动态]" : "[Photo post]"
        }
        return isChinese ? "点击查看原帖" : "Tap to view post"
    }

    private var hasThumbnail: Bool {
        guard let url = item.postThumbnailUrl?.trimmingCharacters(in: .whitespacesAndNewlines) else {
            return false
        }
        return !url.isEmpty
    }

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .top, spacing: Theme.Spacing.md) {
                commenterAvatar

                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .center, spacing: 6) {
                        if !item.isRead {
                            Circle()
                                .fill(Theme.accentHeart)
                                .frame(width: 8, height: 8)
                                .accessibilityHidden(true)
                        }

                        Text(commenterDisplayName)
                            .font(Theme.Typography.label)
                            .foregroundStyle(Theme.inkPrimary)
                            .lineLimit(1)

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

                    Text(item.commentContent)
                        .font(Theme.Typography.body)
                        .foregroundStyle(Theme.inkPrimary)
                        .lineSpacing(3)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)

                    // Original post summary chip
                    HStack(alignment: .center, spacing: Theme.Spacing.sm) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(postContextTitle)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Theme.action)
                                    .lineLimit(1)

                                if item.postVisibility.lowercased() == PostVisibility.private.rawValue {
                                    Image(systemName: "lock.fill")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(Theme.hero)
                                }
                            }

                            Text(postPreviewText)
                                .font(Theme.Typography.meta)
                                .foregroundStyle(Theme.inkSecondary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }

                        Spacer(minLength: 0)

                        if hasThumbnail, let thumbUrl = item.postThumbnailUrl {
                            MettageRemoteImage(
                                source: thumbUrl,
                                role: .thumbnail,
                                contentMode: .fill
                            )
                            .frame(width: 48, height: 48)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                    .padding(10)
                    .background(
                        item.isRead ? Theme.surfaceMuted.opacity(0.75) : Theme.tint.opacity(0.55),
                        in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                    )

                    HStack(spacing: 4) {
                        Image(systemName: "arrowshape.turn.up.left")
                            .font(.system(size: 11, weight: .semibold))
                        Text(isChinese ? "回原帖作答" : "Reply on post")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(Theme.action)
                    .padding(.top, 2)
                }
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

    @ViewBuilder
    private var commenterAvatar: some View {
        if let avatarUrl = item.commenterPetAvatarUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
           !avatarUrl.isEmpty {
            MettageRemoteImage(
                source: avatarUrl,
                role: .avatarSmall,
                contentMode: .fill
            ) {
                avatarFallback
            } failure: {
                avatarFallback
            }
            .frame(width: 42, height: 42)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.8), lineWidth: 1.5))
        } else {
            avatarFallback
        }
    }

    @ViewBuilder
    private var avatarFallback: some View {
        if let cachedCommenterPet {
            PetAvatarView(pet: cachedCommenterPet, size: 42, showRing: false)
        } else {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [Theme.hero.opacity(0.85), Theme.action],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 42, height: 42)
                .overlay(
                    Image(systemName: "pawprint.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                )
        }
    }
}
