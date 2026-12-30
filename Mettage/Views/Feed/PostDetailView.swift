import SwiftUI

struct PostDetailView: View {
    let post: Post
    let session: AppSession
    let repo: DataRepository
    var onSelectPet: (Pet) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var showEditSheet: Bool = false
    @State private var showLightbox: Bool = false
    @State private var showReportSheet: Bool = false
    @State private var showBlockConfirm: Bool = false
    @State private var isBlockingAuthor: Bool = false
    @State private var roleCard: PostAuthorRoleCardSnapshot?
    @State private var showingRoleCard = false
    @State private var focusQuestionAfterDismiss = false
    @State private var commentFocusRequest = 0

    var body: some View {
        let _ = session.likesVersion
        let _ = session.postsVersion
        let authorPet = repo.fetchPet(id: post.authorPetId)
        let activePet = session.activePet(in: repo)
        let myPets = session.myPets(in: repo)
        let isOwner = post.authorUserId == session.currentUserId && session.isLoggedIn
        let isLiked = activePet.map { repo.isLiked(postId: post.id, by: $0.id) } ?? false
        let likes = repo.likeCount(postId: post.id)
        let comments = repo.fetchComments(postId: post.id)
        let linkedPets = post.linkedPetIds.compactMap { repo.fetchPet(id: $0) }
        let mediaItems = post.mediaItems

        VStack(spacing: 0) {
            postDetailScrollContent(
                authorPet: authorPet,
                isOwner: isOwner,
                isLiked: isLiked,
                likes: likes,
                comments: comments,
                linkedPets: linkedPets,
                mediaItems: mediaItems
            )

            // Bottom pet-perspective comment bar
            PostDetailCommentInputBar(
                postId: post.id,
                activePet: activePet,
                myPets: myPets,
                session: session,
                repo: repo,
                focusRequest: commentFocusRequest
            )
        }
        .background(Theme.canvas)
        .navigationTitle(session.t("动态详情", "Post Detail"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isOwner {
                ToolbarItem(placement: .primaryAction) {
                    Button(session.t("编辑", "Edit")) {
                        showEditSheet = true
                    }
                    .foregroundStyle(Theme.action)
                }
            } else {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button {
                            session.requireLogin {
                                showReportSheet = true
                            }
                        } label: {
                            Label(session.t("举报动态", "Report Post"), systemImage: "flag")
                        }

                        Button(role: .destructive) {
                            session.requireLogin {
                                showBlockConfirm = true
                            }
                        } label: {
                            Label(session.t("拉黑作者", "Block Author"), systemImage: "hand.raised.slash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(Theme.inkPrimary)
                    }
                    .disabled(isBlockingAuthor)
                }
            }
        }
        .onAppear { session.pushDetail() }
        .task(id: post.id) {
            if let remote = repo as? RemoteDataRepository {
                await remote.refreshComments(postId: post.id)
            }
        }
        .onDisappear { session.popDetail() }
        .sheet(isPresented: $showEditSheet) {
            EditPostSheet(post: post, session: session, repo: repo)
                .environment(\.colorScheme, .light)
                .preferredColorScheme(.light)
        }
        .sheet(isPresented: $showReportSheet) {
            ReportPostSheet(post: post, session: session, repo: repo)
                .environment(\.colorScheme, .light)
                .preferredColorScheme(.light)
        }
        .confirmationDialog(
            session.t("确定拉黑该作者吗？", "Block this author?"),
            isPresented: $showBlockConfirm,
            titleVisibility: .visible
        ) {
            Button(session.t("确认拉黑", "Block"), role: .destructive) {
                blockPostAuthor()
            }
            Button(session.t("取消", "Cancel"), role: .cancel) {}
        } message: {
            Text(session.t(
                "拉黑后将立即隐藏该作者的全部动态与评论，你可以随时在「我的-黑名单管理」中解除。",
                "Their posts and comments will be hidden immediately. You can unblock them anytime in Account > Blocked Users."
            ))
        }
        .fullScreenCover(isPresented: $showLightbox) {
            FullScreenMediaViewer(items: mediaItems, isChinese: session.isChinese, currentIndex: 0)
        }
        .sheet(isPresented: $showingRoleCard) {
            if let card = roleCard {
                roleCardSheet(card: card)
            }
        }
        .onChange(of: showingRoleCard) { _, isShowing in
            guard !isShowing else { return }
            let shouldFocus = focusQuestionAfterDismiss && (roleCard?.matchesPost(post.id) ?? false)
            focusQuestionAfterDismiss = false
            roleCard = nil
            if shouldFocus {
                commentFocusRequest &+= 1
            }
        }
        .onChange(of: post.id) { _, _ in
            showingRoleCard = false
            focusQuestionAfterDismiss = false
            roleCard = nil
        }
    }

    private func postDetailScrollContent(
        authorPet: Pet?,
        isOwner: Bool,
        isLiked: Bool,
        likes: Int,
        comments: [Comment],
        linkedPets: [Pet],
        mediaItems: [PostMediaItem]
    ) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.base) {
                authorHeaderSection(authorPet: authorPet, isOwner: isOwner)
                if !mediaItems.isEmpty {
                    heroMediaSection(mediaItems: mediaItems)
                }
                storyInteractionCard(
                    isLiked: isLiked,
                    likes: likes,
                    commentsCount: comments.count,
                    linkedPets: linkedPets
                )
                commentsSectionCard(comments: comments)
            }
        }
        .background(Theme.canvas)
    }

    private func authorHeaderSection(authorPet: Pet?, isOwner: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(spacing: Theme.Spacing.md) {
                Button {
                    if let authorPet,
                       let snapshot = PostAuthorRoleCardSnapshot.make(
                        postId: post.id,
                        authorNickname: authorPet.nickname,
                        rawMood: authorPet.todayMood,
                        visibilityRawValue: post.visibility.rawValue,
                        postText: post.content,
                        viewerIsOwner: isOwner
                       ) {
                        roleCard = snapshot
                        focusQuestionAfterDismiss = false
                        showingRoleCard = true
                    }
                } label: {
                    HStack(spacing: Theme.Spacing.md) {
                        PetAvatarView(pet: authorPet, size: 44)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(authorPet?.nickname ?? "")
                                    .font(Theme.Typography.label)
                                    .foregroundStyle(Theme.inkPrimary)
                                    .lineLimit(1)

                                if let mood = authorPet?.todayMood.trimmingCharacters(in: .whitespacesAndNewlines),
                                   !mood.isEmpty {
                                    Text(mood)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(Theme.action)
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Theme.tint, in: Capsule())
                                }
                            }
                            Text(post.createdAt.timelineDateLabel(isChinese: session.isChinese))
                                .font(Theme.Typography.meta)
                                .foregroundStyle(Theme.inkSecondary)
                        }
                    }
                }
                .buttonStyle(.plain)

                Spacer()

                if post.visibility == .private {
                    Label(session.t("仅自己可见", "Private"), systemImage: "lock.fill")
                        .font(Theme.Typography.metaSemibold)
                        .foregroundStyle(Theme.hero)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Theme.tint, in: Capsule())
                }
            }

            if let authorPet {
                PetMoodKudosBar(
                    petId: authorPet.id,
                    session: session,
                    repo: repo,
                    compact: true
                )
            }
        }
        .padding(.horizontal, Theme.Spacing.base)
        .padding(.top, Theme.Spacing.sm)
    }

    private func heroMediaSection(mediaItems: [PostMediaItem]) -> some View {
        ZStack(alignment: .bottomTrailing) {
            PostMediaGalleryView(
                items: mediaItems,
                isChinese: session.isChinese,
                height: 370,
                cornerRadius: Theme.Radius.photo,
                imageRole: .detail,
                onTap: { showLightbox = true }
            )

            Button {
                showLightbox = true
            } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Theme.hero.opacity(0.82), in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(session.t("全屏查看图片", "View full screen photo"))
            .padding(Theme.Spacing.sm)
        }
        .padding(.horizontal, Theme.Spacing.base)
    }

    private func storyInteractionCard(
        isLiked: Bool,
        likes: Int,
        commentsCount: Int,
        linkedPets: [Pet]
    ) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.base) {
            if !post.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    Text(post.content)
                        .font(Theme.Typography.body)
                        .foregroundStyle(Theme.inkPrimary)
                        .lineSpacing(6)

                    InlineTranslateView(
                        sourceText: post.content,
                        session: session,
                        repo: repo,
                        autoExpandForDebug: true
                    )
                }
            }

            if !linkedPets.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    Text(session.t("相关宠物时间线", "Featured in Timelines"))
                        .font(Theme.Typography.meta)
                        .foregroundStyle(Theme.inkSecondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Theme.Spacing.sm) {
                            ForEach(linkedPets, id: \.id) { pet in
                                Button {
                                    onSelectPet(pet)
                                } label: {
                                    HStack(spacing: 6) {
                                        PetAvatarView(pet: pet, size: 22)
                                        Text(pet.nickname)
                                            .font(Theme.Typography.labelMedium)
                                            .foregroundStyle(Theme.inkPrimary)
                                            .lineLimit(1)
                                    }
                                    .padding(.horizontal, Theme.Spacing.md)
                                    .padding(.vertical, 6)
                                    .background(Theme.tint, in: Capsule())
                                }
                                .buttonStyle(ScaleButtonStyle(scale: 0.96))
                            }
                        }
                    }
                }
            }

            HStack(spacing: Theme.Spacing.lg) {
                AnimatedLikeButton(isLiked: isLiked, count: likes) {
                    session.requirePetIdentity(in: repo) {
                        guard let currentPet = session.activePet(in: repo) else { return }
                        _ = repo.toggleLike(postId: post.id, by: currentPet.id)
                        if !(repo is RemoteDataRepository) {
                            session.notifyLikesChanged()
                        }
                    }
                }

                HStack(spacing: 6) {
                    Image(systemName: "bubble.right")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Theme.inkSecondary)
                    Text("\(commentsCount)")
                        .font(Theme.Typography.metaSemibold)
                        .monospacedDigit()
                        .foregroundStyle(Theme.inkSecondary)
                }

                Spacer()
            }
        }
        .padding(Theme.Spacing.base)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
        .padding(.horizontal, Theme.Spacing.base)
    }

    private func commentsSectionCard(comments: [Comment]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.base) {
            Text(session.t("评论 \(comments.count)", "Comments (\(comments.count))"))
                .font(Theme.Typography.title)
                .foregroundStyle(Theme.inkPrimary)

            if comments.isEmpty {
                Text(session.t("还没有评论，来和它打个招呼吧", "No comments yet. Say hi as your pet."))
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.inkSecondary)
                    .padding(.vertical, Theme.Spacing.sm)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(Array(comments.enumerated()), id: \.element.id) { index, comment in
                        let commentPet = repo.fetchPet(id: comment.authorPetId)
                        PostDetailCommentRow(
                            comment: comment,
                            commentPet: commentPet,
                            session: session,
                            repo: repo,
                            autoExpandTranslationForDebug: index == 0,
                            showDivider: comment.id != comments.last?.id,
                            onSelectPet: onSelectPet
                        )
                    }
                }
            }
        }
        .padding(Theme.Spacing.base)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
        .padding(.horizontal, Theme.Spacing.base)
        .padding(.bottom, Theme.Spacing.lg)
    }

    private func roleCardSheet(card: PostAuthorRoleCardSnapshot) -> some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                Text(card.authorNickname)
                    .font(Theme.Typography.title)
                    .foregroundStyle(Theme.inkPrimary)
                if let mood = card.mood {
                    Text(mood)
                        .font(Theme.Typography.meta)
                        .foregroundStyle(Theme.action)
                }
                Text(
                    PostVisibility(rawValue: card.visibilityRawValue)?
                        .displayName(isChinese: session.isChinese) ?? card.visibilityRawValue
                )
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.inkSecondary)
                if !card.postText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(card.postText)
                        .font(Theme.Typography.body)
                        .foregroundStyle(Theme.inkPrimary)
                }
                Text(
                    session.t(
                        "返回原帖评论框替当前宠物问一句（不切换发言宠物、不覆盖已有草稿）",
                        "Return to this post's comments to ask a question (keeps your current pet and draft)"
                    )
                )
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.inkSecondary)
                Button(session.t("替它问一句", "Ask a question")) {
                    let effect = card.returnEffect(for: .askOneQuestion, currentPostId: post.id)
                    focusQuestionAfterDismiss = effect.shouldFocusCommentInput
                    showingRoleCard = false
                }
                .accessibilityLabel(session.t("替它问一句", "Ask a question"))
                Button(session.t("暂不", "Not now")) {
                    _ = card.returnEffect(for: .skip, currentPostId: post.id)
                    focusQuestionAfterDismiss = false
                    showingRoleCard = false
                }
                .accessibilityLabel(session.t("暂不", "Not now"))
            }
            .padding(Theme.Spacing.base)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.canvas)
            .navigationTitle(session.t("角色卡", "Role card"))
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
        .environment(\.colorScheme, .light)
        .preferredColorScheme(.light)
    }

    private func blockPostAuthor() {
        guard !isBlockingAuthor else { return }
        guard let remote = repo as? RemoteDataRepository else {
            session.showToast(
                icon: "hand.raised.slash",
                text: session.t("已拉黑该作者", "Author blocked"),
                tint: Theme.sage
            )
            dismiss()
            return
        }
        isBlockingAuthor = true
        Task {
            defer { isBlockingAuthor = false }
            do {
                try await remote.blockUserRemotely(userUUID: post.authorUserId)
                session.showToast(
                    icon: "hand.raised.slash",
                    text: session.t("已拉黑该作者并隐藏其内容", "Author blocked and content hidden"),
                    tint: Theme.sage
                )
                dismiss()
            } catch {
                let message = (error as? APIError)?.errorDescription ?? error.localizedDescription
                session.showToast(
                    icon: "exclamationmark.triangle.fill",
                    text: session.t("拉黑失败：\(message)", "Block failed: \(message)"),
                    tint: Theme.accentHeart
                )
            }
        }
    }
}

private struct PostDetailCommentInputBar: View {
    let postId: UUID
    let activePet: Pet?
    let myPets: [Pet]
    let session: AppSession
    let repo: DataRepository
    let focusRequest: Int

    @State private var commentDrafts = PostDetailCommentDrafts()
    @FocusState private var isInputFocused: Bool

    private var effectiveCommentPetId: UUID? {
        guard session.currentUserId != nil,
              let active = session.activePet(in: repo),
              session.myPets(in: repo).contains(where: { $0.id == active.id })
        else { return nil }
        return active.id
    }

    private var commentTextBinding: Binding<String> {
        let handle = commentDrafts.handle(
            ownerId: session.currentUserId,
            postId: postId,
            petId: effectiveCommentPetId
        )
        return Binding(
            get: {
                guard let handle else { return "" }
                return commentDrafts.text(
                    for: handle,
                    ownerId: session.currentUserId,
                    postId: postId,
                    petId: effectiveCommentPetId
                )
            },
            set: { value in
                guard let handle else { return }
                commentDrafts.write(
                    value,
                    for: handle,
                    ownerId: session.currentUserId,
                    postId: postId,
                    petId: effectiveCommentPetId
                )
            }
        )
    }

    var body: some View {
        let trimmedIsEmpty = commentTextBinding.wrappedValue
            .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        VStack(spacing: 0) {
            Rectangle()
                .fill(Theme.hairline)
                .frame(height: 0.5)

            HStack(spacing: Theme.Spacing.sm) {
                if myPets.count > 1 {
                    Menu {
                        Section(session.t("切换回复的宠物身份", "Reply As")) {
                            ForEach(myPets, id: \.id) { pet in
                                Button {
                                    session.selectActivePet(pet)
                                } label: {
                                    Label(
                                        pet.nickname,
                                        systemImage: activePet?.id == pet.id ? "checkmark.circle.fill" : pet.species.symbolName
                                    )
                                }
                            }
                        }
                    } label: {
                        ZStack(alignment: .bottomTrailing) {
                            PetAvatarView(pet: activePet, size: 28)
                            Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.action, .white)
                                .offset(x: 3, y: 3)
                        }
                    }
                    .accessibilityLabel(
                        activePet != nil
                            ? session.t("切换评论宠物身份，当前为 \(activePet!.nickname)", "Switch commenting pet, currently \(activePet!.nickname)")
                            : session.t("切换评论宠物身份", "Switch commenting pet")
                    )
                } else {
                    PetAvatarView(pet: activePet, size: 28)
                }

                TextField(
                    activePet != nil
                        ? session.t("以 \(activePet!.nickname) 的身份评论...", "Comment as \(activePet!.nickname)...")
                        : session.t("登录后评论...", "Sign in to comment..."),
                    text: commentTextBinding
                )
                .focused($isInputFocused)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkPrimary)
                .padding(.horizontal, Theme.Spacing.base)
                .padding(.vertical, 10)
                .background(Theme.surfaceMuted, in: Capsule())

                Button {
                    submitComment()
                } label: {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(
                            trimmedIsEmpty
                                ? Theme.inkTertiary.opacity(0.4)
                                : Theme.action,
                            in: Circle()
                        )
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.94))
                .disabled(trimmedIsEmpty)
                .accessibilityLabel(session.t("发送评论", "Send comment"))
            }
            .padding(.horizontal, Theme.Spacing.base)
            .padding(.vertical, Theme.Spacing.sm)
            .background(Theme.card.ignoresSafeArea(edges: .bottom))
        }
        .onChange(of: session.currentUserId, initial: true) { _, ownerId in
            commentDrafts.scope(ownerId: ownerId, postId: postId)
        }
        .onChange(of: postId) { _, newPostId in
            commentDrafts.scope(ownerId: session.currentUserId, postId: newPostId)
        }
        .onChange(of: focusRequest) { _, newValue in
            guard newValue > 0 else { return }
            isInputFocused = true
        }
        .onDisappear {
            commentDrafts.discard()
        }
    }

    private func submitComment() {
        let ownerId = session.currentUserId
        let petId = effectiveCommentPetId
        guard let handle = commentDrafts.handle(
            ownerId: ownerId,
            postId: postId,
            petId: petId
        ) else { return }
        let text = commentDrafts.text(
            for: handle,
            ownerId: ownerId,
            postId: postId,
            petId: petId
        )
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }

        guard let ownerId,
              let petId,
              let pending = commentDrafts.submission(
                for: handle,
                ownerId: ownerId,
                postId: postId,
                petId: petId
              )
        else {
            session.requirePetIdentity(in: repo) {}
            return
        }

        var acceptingImmediateCallback = true
        session.requirePetIdentity(in: repo) {
            guard acceptingImmediateCallback,
                  session.currentUserId == ownerId,
                  effectiveCommentPetId == petId,
                  postId == handle.postId,
                  commentDrafts.consume(
                    pending,
                    ownerId: session.currentUserId,
                    postId: postId,
                    petId: effectiveCommentPetId
                  )
            else { return }
            _ = repo.addComment(
                postId: postId,
                authorUserId: ownerId,
                authorPetId: petId,
                content: pending.text
            )
            isInputFocused = false
            session.hapticSuccessCount &+= 1
            if !(repo is RemoteDataRepository) {
                session.notifyPostsChanged()
            }
        }
        acceptingImmediateCallback = false
    }
}

private struct PostDetailCommentRow: View {
    let comment: Comment
    let commentPet: Pet?
    let session: AppSession
    let repo: DataRepository
    let autoExpandTranslationForDebug: Bool
    let showDivider: Bool
    let onSelectPet: (Pet) -> Void

    private var isChinese: Bool {
        session.isChinese
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: Theme.Spacing.md) {
                Button {
                    if let commentPet { onSelectPet(commentPet) }
                } label: {
                    PetAvatarView(pet: commentPet, size: 34)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(commentPet?.nickname ?? (isChinese ? "查看宠物主页" : "View pet profile"))

                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    HStack(spacing: 6) {
                        Button {
                            if let commentPet { onSelectPet(commentPet) }
                        } label: {
                            Text(commentPet?.nickname ?? (isChinese ? "毛孩子" : "Pet"))
                                .font(Theme.Typography.label)
                                .foregroundStyle(Theme.inkPrimary)
                                .lineLimit(1)
                        }
                        .buttonStyle(.plain)

                        Spacer()
                        Text(comment.createdAt.relativeLabel(isChinese: isChinese))
                            .font(Theme.Typography.meta)
                            .foregroundStyle(Theme.inkTertiary)
                    }
                    Text(comment.content)
                        .font(Theme.Typography.body)
                        .foregroundStyle(Theme.inkPrimary)
                        .lineSpacing(4)

                    if !comment.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        InlineTranslateView(
                            sourceText: comment.content,
                            session: session,
                            repo: repo,
                            autoExpandForDebug: autoExpandTranslationForDebug
                        )
                        .padding(.top, 2)
                    }
                }
            }
            .padding(.vertical, Theme.Spacing.md)

            if showDivider {
                Rectangle()
                    .fill(Theme.hairline)
                    .frame(height: 0.5)
                    .padding(.leading, 46)
            }
        }
    }
}

private struct ReportReason: Identifiable {
    let key: String
    let zh: String
    let en: String

    var id: String { key }
}

private struct ReportPostSheet: View {
    let post: Post
    let session: AppSession
    let repo: DataRepository

    @Environment(\.dismiss) private var dismiss
    @State private var selectedReason: String = "spam"
    @State private var details: String = ""
    @State private var isSubmitting: Bool = false

    private let reasons: [ReportReason] = [
        ReportReason(key: "spam", zh: "垃圾广告或营销", en: "Spam or commercial ads"),
        ReportReason(key: "inappropriate", zh: "不当或违规内容", en: "Inappropriate content"),
        ReportReason(key: "harassment", zh: "骚扰、辱骂或仇恨", en: "Harassment or hate speech"),
        ReportReason(key: "misinformation", zh: "虚假或误导信息", en: "Misinformation"),
        ReportReason(key: "other", zh: "其他原因", en: "Other"),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        Text(session.t("选择举报原因", "Select a reason"))
                            .font(Theme.Typography.title)
                            .foregroundStyle(Theme.inkPrimary)

                        VStack(spacing: 0) {
                            ForEach(reasons) { reason in
                                Button {
                                    selectedReason = reason.key
                                } label: {
                                    HStack {
                                        Text(session.t(reason.zh, reason.en))
                                            .font(Theme.Typography.body)
                                            .foregroundStyle(Theme.inkPrimary)
                                        Spacer()
                                        Image(systemName: selectedReason == reason.key ? "checkmark.circle.fill" : "circle")
                                            .font(.system(size: 20))
                                            .foregroundStyle(selectedReason == reason.key ? Theme.action : Theme.inkTertiary)
                                    }
                                    .padding(.vertical, Theme.Spacing.md)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if reason.id != reasons.last?.id {
                                    Rectangle().fill(Theme.hairline).frame(height: 0.5)
                                }
                            }
                        }
                    }
                    .padding(Theme.Spacing.base)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                    .mettageCardShadow()

                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        Text(session.t("补充说明（选填）", "Additional details (optional)"))
                            .font(Theme.Typography.label)
                            .foregroundStyle(Theme.inkSecondary)

                        TextField(
                            session.t("请描述具体问题...", "Describe the issue..."),
                            text: $details,
                            axis: .vertical
                        )
                        .lineLimit(3...6)
                        .font(Theme.Typography.body)
                        .foregroundStyle(Theme.inkPrimary)
                        .padding(Theme.Spacing.md)
                        .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
                    }
                    .padding(Theme.Spacing.base)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                    .mettageCardShadow()

                    Button {
                        submitReport()
                    } label: {
                        HStack(spacing: Theme.Spacing.sm) {
                            if isSubmitting {
                                ProgressView()
                                    .tint(.white)
                            }
                            Text(session.t("提交举报", "Submit Report"))
                                .font(.system(size: 16, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(isSubmitting ? Theme.action.opacity(0.45) : Theme.action, in: Capsule())
                    }
                    .buttonStyle(ScaleButtonStyle())
                    .disabled(isSubmitting)
                }
                .padding(Theme.Spacing.base)
            }
            .background(Theme.canvas)
            .navigationTitle(session.t("举报动态", "Report Post"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(session.t("取消", "Cancel")) {
                        dismiss()
                    }
                    .foregroundStyle(Theme.inkSecondary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        submitReport()
                    } label: {
                        if isSubmitting {
                            ProgressView()
                                .tint(Theme.action)
                        } else {
                            Text(session.t("提交", "Submit"))
                                .fontWeight(.semibold)
                                .foregroundStyle(Theme.action)
                        }
                    }
                    .disabled(isSubmitting)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func submitReport() {
        guard !isSubmitting else { return }
        guard let remote = repo as? RemoteDataRepository else {
            session.showToast(
                icon: "checkmark.circle.fill",
                text: session.t("感谢反馈，已收到你的举报", "Report submitted. Thank you."),
                tint: Theme.sage
            )
            dismiss()
            return
        }
        isSubmitting = true
        Task {
            defer { isSubmitting = false }
            do {
                try await remote.reportContentRemotely(
                    targetType: .post,
                    targetId: post.id.uuidString,
                    reason: selectedReason,
                    details: details
                )
                session.showToast(
                    icon: "checkmark.circle.fill",
                    text: session.t("感谢反馈，已收到你的举报", "Report submitted. Thank you."),
                    tint: Theme.sage
                )
                dismiss()
            } catch {
                let message = (error as? APIError)?.errorDescription ?? error.localizedDescription
                session.showToast(
                    icon: "exclamationmark.triangle.fill",
                    text: session.t("举报提交失败：\(message)", "Report failed: \(message)"),
                    tint: Theme.accentHeart
                )
            }
        }
    }
}
