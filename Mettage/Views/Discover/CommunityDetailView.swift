import SwiftUI

/// Full-screen Global Pet Community detail view pushed inside `NavigationStack`.
/// Displays an olive hero banner with join toggle, upcoming community events, and community posts masonry.
struct CommunityDetailView: View {
    let initialCommunity: CommunityDto
    let session: AppSession
    let repo: DataRepository
    var onMembershipChanged: ((Bool, Int) -> Void)?

    @State private var community: CommunityDto
    @State private var featuredEvents: [CommunityEventDto]
    @State private var posts: [Post] = []
    @State private var isJoined: Bool
    @State private var memberCount: Int
    @State private var isLoading: Bool = false
    @State private var isTogglingMembership: Bool = false
    @State private var membershipErrorMessage: String?
    @State private var showComposerSheet: Bool = false
    @State private var composerDidPublish = false
    @State private var selectedPost: Post?
    @State private var selectedPet: Pet?

    init(
        initialCommunity: CommunityDto,
        session: AppSession,
        repo: DataRepository,
        onMembershipChanged: ((Bool, Int) -> Void)? = nil
    ) {
        self.initialCommunity = initialCommunity
        self.session = session
        self.repo = repo
        self.onMembershipChanged = onMembershipChanged
        _community = State(initialValue: initialCommunity)
        _featuredEvents = State(initialValue: initialCommunity.featuredEvents ?? [])
        _isJoined = State(initialValue: initialCommunity.isJoined)
        _memberCount = State(initialValue: initialCommunity.memberCount)
    }

    init(
        community: CommunityDto,
        session: AppSession,
        repo: DataRepository,
        onMembershipChanged: ((Bool, Int) -> Void)? = nil
    ) {
        self.init(
            initialCommunity: community,
            session: session,
            repo: repo,
            onMembershipChanged: onMembershipChanged
        )
    }

    private var communityTitle: String {
        session.isChinese ? community.nameZh : community.nameEn
    }

    private var secondaryTitle: String {
        let other = session.isChinese ? community.nameEn : community.nameZh
        return other.trimmingCharacters(in: .whitespacesAndNewlines) == communityTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            ? ""
            : other
    }

    private var communityDescription: String {
        session.isChinese ? community.descriptionZh : community.descriptionEn
    }

    private var countryLabel: String {
        session.isChinese ? community.countryNameZh : community.countryNameEn
    }

    private var continentLabel: String {
        community.continentEnum?.label(isChinese: session.isChinese) ?? community.continent
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                heroCard

                if let membershipErrorMessage {
                    Text(membershipErrorMessage)
                        .font(Theme.Typography.meta)
                        .foregroundStyle(Theme.accentHeart)
                        .padding(.horizontal, 4)
                }

                eventsSection

                postsSection
            }
            .padding(.horizontal, Theme.Spacing.base)
            .padding(.top, Theme.Spacing.sm)
            .padding(.bottom, 48)
        }
        .background(Theme.canvas.ignoresSafeArea())
        .environment(\.colorScheme, .light)
        .navigationTitle(communityTitle)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await loadDetail()
        }
        .task {
            await loadDetail()
        }
        .sheet(isPresented: $showComposerSheet, onDismiss: {
            let didPublish = composerDidPublish
            composerDidPublish = false
            if CommunityComposerRefresh.shouldReload(didPublish: didPublish) {
                Task {
                    await loadDetail()
                }
            }
        }) {
            ComposerView(
                session: session,
                repo: repo,
                communityId: community.id,
                communityName: communityTitle,
                onPublished: { composerDidPublish = true }
            )
            .presentationDetents([.large])
            .environment(\.colorScheme, .light)
            .preferredColorScheme(.light)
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

    // MARK: - Olive Hero Card

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.sm) {
                Text(community.flagEmoji)
                    .font(.system(size: 24))
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                HStack(spacing: 6) {
                    Text(countryLabel)
                        .font(Theme.Typography.metaSemibold)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)

                    Text("·")
                        .font(Theme.Typography.meta)
                        .foregroundStyle(.white.opacity(0.7))

                    Text(continentLabel)
                        .font(Theme.Typography.meta)
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(.white.opacity(0.16), in: Capsule())

                Spacer(minLength: 4)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(communityTitle)
                    .font(Theme.Typography.display)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.leading)

                if !secondaryTitle.isEmpty {
                    Text(secondaryTitle)
                        .font(Theme.Typography.meta)
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(1)
                }

                if !communityDescription.isEmpty {
                    Text(communityDescription)
                        .font(Theme.Typography.body)
                        .foregroundStyle(.white.opacity(0.92))
                        .lineSpacing(3)
                        .padding(.top, 2)
                }
            }

            HStack(spacing: Theme.Spacing.md) {
                HStack(spacing: 6) {
                    Image(systemName: "person.2.fill")
                        .font(.system(size: 13, weight: .semibold))
                    Text(
                        session.isChinese
                            ? "\(memberCount) 位宠友"
                            : "\(memberCount) members"
                    )
                    .font(Theme.Typography.label)
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.white.opacity(0.16), in: Capsule())

                Spacer(minLength: 8)

                Button {
                    handleToggleMembership()
                } label: {
                    Text(
                        isJoined
                            ? session.t("已加入 ✓", "Joined ✓")
                            : session.t("加入社区", "Join Community")
                    )
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(isJoined ? .white : Theme.action)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(
                        Capsule()
                            .fill(isJoined ? Color.white.opacity(0.22) : Color.white)
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.white.opacity(isJoined ? 0.45 : 0), lineWidth: 1)
                    )
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.96))
            }
            .padding(.top, 4)
        }
        .padding(Theme.Spacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.heroBackground)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous))
        .mettageCardShadow()
    }

    // MARK: - Section 1: Upcoming Community Events

    private var eventsSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: 8) {
                Text(session.t("近期社区活动", "Upcoming Events"))
                    .font(Theme.Typography.title)
                    .foregroundStyle(Theme.inkPrimary)

                if !featuredEvents.isEmpty {
                    Text("\(featuredEvents.count)")
                        .font(Theme.Typography.metaSemibold)
                        .monospacedDigit()
                        .foregroundStyle(Theme.action)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Theme.tint, in: Capsule())
                }

                Spacer()
            }

            if featuredEvents.isEmpty {
                HStack(spacing: Theme.Spacing.md) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 20))
                        .foregroundStyle(Theme.hero)
                    Text(session.t("近期暂无线下聚会安排，欢迎在社区发起新活动", "No upcoming meetups scheduled yet."))
                        .font(Theme.Typography.meta)
                        .foregroundStyle(Theme.inkSecondary)
                    Spacer()
                }
                .padding(Theme.Spacing.base)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
                .mettageCardShadow()
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Theme.Spacing.md) {
                        ForEach(featuredEvents) { event in
                            CommunityEventCard(event: event, isChinese: session.isChinese)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    // MARK: - Section 2: Community Posts

    private var postsSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.sm) {
                Text(session.t("社区精选动态", "Community Moments"))
                    .font(Theme.Typography.title)
                    .foregroundStyle(Theme.inkPrimary)

                Spacer(minLength: 8)

                Button {
                    openCommunityComposer()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .bold))
                        Text(session.t("在社区发帖", "Post Here"))
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Theme.action, in: Capsule())
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.96))
            }

            if isLoading && posts.isEmpty {
                VStack(spacing: Theme.Spacing.sm) {
                    ProgressView()
                        .tint(Theme.action)
                    Text(session.t("正在加载社区动态…", "Loading community posts…"))
                        .font(Theme.Typography.meta)
                        .foregroundStyle(Theme.inkSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                .mettageCardShadow()
            } else if posts.isEmpty {
                VStack(spacing: Theme.Spacing.md) {
                    Image(systemName: "pawprint.circle.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(Theme.hero.opacity(0.75))

                    Text(session.t("还没有社区动态", "No moments in this community yet"))
                        .font(Theme.Typography.title)
                        .foregroundStyle(Theme.inkPrimary)

                    Text(session.t("晒出你和毛孩子在这座城市的日常，成为社区第一位分享者吧", "Share your pet's moments here and kick off the conversation."))
                        .font(Theme.Typography.meta)
                        .foregroundStyle(Theme.inkSecondary)
                        .multilineTextAlignment(.center)

                    Button {
                        openCommunityComposer()
                    } label: {
                        Text(session.t("+ 在社区发帖", "+ Post in Community"))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .background(Theme.action, in: Capsule())
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.96))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 32)
                .padding(.horizontal, Theme.Spacing.lg)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                .mettageCardShadow()
            } else {
                MasonryPostGrid(
                    posts: posts,
                    session: session,
                    repo: repo,
                    onSelectPet: { selectedPet = $0 },
                    onOpenDetail: { selectedPost = $0 }
                )
            }
        }
    }

    // MARK: - Actions & Networking

    private func openCommunityComposer() {
        session.hapticSelectionCount &+= 1
        session.requirePetIdentity(in: repo) {
            showComposerSheet = true
        }
    }

    @MainActor
    private func loadDetail() async {
        guard let remote = repo as? RemoteDataRepository else { return }
        isLoading = true
        defer { isLoading = false }

        do {
            let result = try await remote.fetchCommunityDetail(idOrSlug: initialCommunity.id)
            community = result.detail.community
            featuredEvents = result.detail.featuredEvents
            posts = result.posts
            isJoined = result.detail.isJoined
            memberCount = result.detail.community.memberCount
        } catch {
            // Keep existing community header and fallback events if offline or request fails.
            if posts.isEmpty {
                posts = Array(repo.fetchPublicPosts().prefix(4))
            }
        }
    }

    @MainActor
    private func handleToggleMembership() {
        guard !isTogglingMembership else { return }
        session.hapticSelectionCount &+= 1
        membershipErrorMessage = nil

        guard session.isLoggedIn else {
            session.showLoginSheet = true
            return
        }

        let previousJoined = isJoined
        let previousMemberCount = memberCount
        let targetJoined = !isJoined
        let optimisticCount = max(0, memberCount + (targetJoined ? 1 : -1))

        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
            isJoined = targetJoined
            memberCount = optimisticCount
        }
        onMembershipChanged?(targetJoined, optimisticCount)

        guard let remote = repo as? RemoteDataRepository else {
            return
        }

        let communityId = community.id
        isTogglingMembership = true
        Task {
            defer { isTogglingMembership = false }
            do {
                let response = try await remote.toggleCommunityMembership(
                    communityId: communityId,
                    joined: targetJoined
                )
                isJoined = response.isJoined
                memberCount = response.memberCount
                onMembershipChanged?(response.isJoined, response.memberCount)
            } catch {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                    isJoined = previousJoined
                    memberCount = previousMemberCount
                }
                onMembershipChanged?(previousJoined, previousMemberCount)
                let errorText = session.t("操作失败，请稍后重试", "Could not update membership. Please try again.")
                membershipErrorMessage = errorText
                session.showToast(
                    icon: "wifi.exclamationmark",
                    text: errorText,
                    tint: Theme.accentHeart
                )
            }
        }
    }
}

// MARK: - Event Card

private struct CommunityEventCard: View {
    let event: CommunityEventDto
    let isChinese: Bool

    private var eventTitle: String {
        isChinese ? event.titleZh : event.titleEn
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(spacing: 6) {
                Image(systemName: "calendar")
                    .font(.system(size: 11, weight: .semibold))
                Text(event.dateLabel)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(Theme.action)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Theme.tint, in: Capsule())

            Text(eventTitle)
                .font(Theme.Typography.label)
                .foregroundStyle(Theme.inkPrimary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            Spacer(minLength: 4)

            HStack(spacing: 4) {
                Image(systemName: "mappin.and.ellipse")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.inkTertiary)
                Text(event.locationLabel)
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(1)
            }

            HStack(spacing: 4) {
                Image(systemName: "person.2.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.hero)
                Text(
                    isChinese
                        ? "\(event.attendeesCount) 人参加"
                        : "\(event.attendeesCount) going"
                )
                .font(Theme.Typography.metaSemibold)
                .monospacedDigit()
                .foregroundStyle(Theme.inkPrimary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(Theme.Spacing.base)
        .frame(width: 248, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
        .mettageCardShadow()
    }
}
