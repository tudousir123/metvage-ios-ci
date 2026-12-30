import SwiftUI

enum FeedSegment: String, CaseIterable, Identifiable {
    case recommended
    case following

    var id: String { rawValue }
}

struct FeedView: View {
    let session: AppSession
    let repo: DataRepository

    @State private var segment: FeedSegment = .recommended
    @State private var speciesFilter: SpeciesFilter = .all
    @State private var selectedPet: Pet?
    @State private var selectedPost: Post?
    @State private var showPetSwitcher: Bool = false
    @State private var showAddPetSheet: Bool = false
    @State private var isLoadingMore: Bool = false
    @State private var recommendedAppearGate = PaginationAppearGate()
    @State private var feedViewportSize: CGSize = .zero
    @State private var hasRequestedFollowing = false
    @State private var notificationState = ActivityNotificationState()
    @State private var showActivityNotifications = false

    private let heroHeight: CGFloat = 256
    private let recommendedViewportSpace = "recommendedViewport"

    var body: some View {
        let _ = session.postsVersion
        let _ = session.petsVersion
        let posts = currentPosts()
        let activePet = session.activePet(in: repo)
        let myPets = session.myPets(in: repo)
        let remote = repo as? RemoteDataRepository

        NavigationStack {
            ZStack(alignment: .top) {
                // Behind-scroll-bounce background: olive at top for pull-to-refresh, cream below
                VStack(spacing: 0) {
                    Theme.heroBackground
                        .ignoresSafeArea(edges: .top)
                    Theme.canvas
                }

                ScrollView(showsIndicators: false) {
                    ZStack(alignment: .top) {
                        // Layer 0: Olive Soft-Glow Backdrop extending behind status bar & 36pt sheet corners
                        Theme.heroBackground
                            .frame(height: heroHeight + 52)
                            .ignoresSafeArea(edges: .top)
                            .zIndex(0)

                        // Layer 1: Transparent Hero Controls + 36pt Rounded Warm Cream Content Sheet (#FAF7EF)
                        VStack(spacing: 0) {
                            FeedHeroView(
                                heroHeight: heroHeight,
                                activePet: activePet,
                                isChinese: session.isChinese,
                                showInboxButton: session.isLoggedIn && (repo is RemoteAPIRepository),
                                unreadInboxCount: notificationState.unreadCount,
                                onTapAvatar: {
                                    session.hapticSelectionCount &+= 1
                                    if !session.isLoggedIn {
                                        session.showLoginSheet = true
                                    } else if myPets.isEmpty {
                                        showAddPetSheet = true
                                    } else {
                                        showPetSwitcher = true
                                    }
                                },
                                onTapInbox: {
                                    session.hapticSelectionCount &+= 1
                                    showActivityNotifications = true
                                },
                                onTapPetToday: {
                                    session.hapticSelectionCount &+= 1
                                    if let activePet {
                                        selectedPet = activePet
                                    } else {
                                        session.showLoginSheet = true
                                    }
                                }
                            )

                            // 36pt Rounded Warm Cream Content Sheet (#FAF7EF)
                            VStack(alignment: .leading, spacing: 14) {
                                FeedFilterBar(
                                    segment: $segment,
                                    speciesFilter: $speciesFilter,
                                    isChinese: session.isChinese,
                                    onSelectionChanged: {
                                        session.hapticSelectionCount &+= 1
                                    }
                                )

                                if posts.isEmpty {
                                    FeedEmptyStateView(
                                        segment: segment,
                                        isLoggedIn: session.isLoggedIn,
                                        isChinese: session.isChinese,
                                        onSignIn: { session.showLoginSheet = true },
                                        onExploreAll: {
                                            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                                segment = .recommended
                                                speciesFilter = .all
                                            }
                                        }
                                    )
                                } else {
                                    MasonryPostGrid(
                                        posts: posts,
                                        session: session,
                                        repo: repo,
                                        onSelectPet: { pet in selectedPet = pet },
                                        onOpenDetail: { post in selectedPost = post }
                                    )
                                }

                                // Infinite Scroll Cursor Pagination Footer
                                if segment == .recommended, let remote, remote.hasMoreRecommended {
                                    HStack {
                                        Spacer()
                                        ProgressView()
                                            .tint(Theme.action)
                                        Spacer()
                                    }
                                    .padding(.vertical, Theme.Spacing.base)
                                    .background {
                                        GeometryReader { proxy in
                                            let visible = PaginationAppearGate.isFooterVisible(
                                                proxy.frame(in: .named(recommendedViewportSpace)),
                                                in: feedViewportSize
                                            )
                                            Color.clear
                                                .onChange(of: visible, initial: true) { _, nowVisible in
                                                    loadMoreRecommendedIfNeeded(
                                                        visible: nowVisible,
                                                        remote: remote
                                                    )
                                                }
                                                .onChange(of: isLoadingMore) { _, loading in
                                                    if !loading {
                                                        loadMoreRecommendedIfNeeded(
                                                            visible: visible,
                                                            remote: remote
                                                        )
                                                    }
                                                }
                                        }
                                    }
                                    .onDisappear {
                                        _ = recommendedAppearGate.setVisible(false)
                                    }
                                }
                            }
                            .padding(.horizontal, Theme.Spacing.base)
                            .padding(.top, 24)
                            .padding(.bottom, 108)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                UnevenRoundedRectangle(
                                    topLeadingRadius: 36,
                                    bottomLeadingRadius: 0,
                                    bottomTrailingRadius: 0,
                                    topTrailingRadius: 36,
                                    style: .continuous
                                )
                                .fill(Theme.canvas)
                            )
                        }
                        .zIndex(1)

                        // Layer 2: Breakout HeroCorgi Overlay with paws draping ~14pt over the cream sheet
                        HStack {
                            Spacer()
                            Image("HeroCorgi")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 138)
                                .shadow(color: Color(hex: "#273024").opacity(0.14), radius: 7, x: 0, y: 4)
                        }
                        .padding(.trailing, 46)
                        .padding(.top, heroHeight - 202)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .zIndex(2)
                    }
                }
                .coordinateSpace(name: recommendedViewportSpace)
                .background {
                    GeometryReader { proxy in
                        Color.clear.onChange(of: proxy.size, initial: true) { _, size in
                            if feedViewportSize != size { feedViewportSize = size }
                        }
                    }
                }
                .refreshable {
                    if let remote {
                        await remote.refreshAll(activePetId: session.activePetId)
                        if segment == .following, let apiRepo = repo as? RemoteAPIRepository {
                            await apiRepo.refreshFollowing(activePetId: session.activePetId)
                        }
                        await refreshNotificationUnreadSummary()
                        session.hapticSelectionCount &+= 1
                    } else {
                        try? await Task.sleep(for: .milliseconds(300))
                        session.hapticSelectionCount &+= 1
                        session.notifyDataChanged()
                    }
                }
                .onChange(of: segment, initial: true) { _, _ in
                    requestFollowingFeedIfNeeded()
                }
                .onChange(of: session.activePetId) { _, _ in
                    requestFollowingFeedIfNeeded()
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .modifier(
                FeedNotificationLifecycleModifier(
                    session: session,
                    repo: repo,
                    notificationState: $notificationState,
                    showActivityNotifications: $showActivityNotifications,
                    onRefreshSummary: { await refreshNotificationUnreadSummary() }
                )
            )
            .navigationDestination(item: $selectedPost) { post in
                PostDetailView(post: post, session: session, repo: repo) { pet in
                    selectedPet = pet
                }
            }
            .navigationDestination(item: $selectedPet) { pet in
                PetProfileView(pet: pet, session: session, repo: repo, isPushedDetail: true)
            }
            .sheet(isPresented: $showAddPetSheet) {
                QuickPetCreateSheet(session: session, repo: repo) { newPet in
                    session.selectActivePet(newPet)
                }
            }
            .sheet(isPresented: $showPetSwitcher) {
                FeedPetSwitcherSheet(
                    pets: myPets,
                    activePetId: activePet?.id,
                    isChinese: session.isChinese,
                    onSelect: { pet in
                        showPetSwitcher = false
                        session.selectActivePet(pet)
                    },
                    onAddPet: {
                        showPetSwitcher = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                            showAddPetSheet = true
                        }
                    }
                )
            }
        }
    }

    private func requestFollowingFeedIfNeeded() {
        guard segment == .following,
              !hasRequestedFollowing,
              let activePet = session.activePet(in: repo),
              let remote = repo as? RemoteAPIRepository else { return }
        hasRequestedFollowing = true
        Task { await remote.refreshFollowing(activePetId: activePet.id) }
    }

    private func refreshNotificationUnreadSummary() async {
        guard session.isLoggedIn,
              let accountId = session.currentUserId,
              let apiRepo = repo as? RemoteAPIRepository else {
            notificationState.resetForAccountChange(to: session.currentUserId)
            return
        }
        notificationState.resetForAccountChange(to: accountId)
        let generation = notificationState.requestGeneration
        do {
            let result = try await apiRepo.fetchActivityUnreadSummary()
            guard !Task.isCancelled, session.currentUserId == accountId else { return }
            _ = notificationState.applyUnreadSummary(
                result.summary,
                usedLegacyFallback: result.usedLegacyFallback,
                forAccountID: accountId,
                generation: generation
            )
        } catch {
            // Silent summary failure: keep existing state without fabricating counts.
        }
    }

    private func loadMoreRecommendedIfNeeded(visible: Bool, remote: RemoteDataRepository) {
        guard recommendedAppearGate.shouldLoad(visible: visible, isLoading: isLoadingMore),
              remote.hasMoreRecommended else { return }
        isLoadingMore = true
        Task {
            await remote.loadMoreRecommended(activePetId: session.activePetId)
            isLoadingMore = false
        }
    }

    private func currentPosts() -> [Post] {
        let base: [Post] = {
            switch segment {
            case .recommended:
                return repo.fetchPublicPosts()
            case .following:
                guard let activePet = session.activePet(in: repo) else { return [] }
                return repo.fetchFollowingPosts(followerPetId: activePet.id)
            }
        }()

        guard speciesFilter != .all else { return base }
        return base.filter { post in
            let pet = repo.fetchPet(id: post.authorPetId)
            switch speciesFilter {
            case .all: return true
            case .cat: return pet?.species == .cat
            case .dog: return pet?.species == .dog
            case .daily: return !post.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !post.mediaItems.isEmpty
            }
        }
    }
}

// MARK: - Extracted Subviews (Invalidation Boundaries)

/// Lightweight modifier isolating activity-notification account/version sync and navigation
/// destination so `FeedView.body` stays flat and fast to type-check.
private struct FeedNotificationLifecycleModifier: ViewModifier {
    let session: AppSession
    let repo: DataRepository
    @Binding var notificationState: ActivityNotificationState
    @Binding var showActivityNotifications: Bool
    let onRefreshSummary: () async -> Void

    func body(content: Content) -> some View {
        content
            .onChange(of: session.currentUserId, initial: true) { _, newUserId in
                notificationState.resetForAccountChange(to: newUserId)
                if newUserId != nil {
                    Task { await onRefreshSummary() }
                } else {
                    showActivityNotifications = false
                }
            }
            .onChange(of: session.dataVersion) { _, _ in
                guard session.isLoggedIn, session.currentUserId != nil, !showActivityNotifications else { return }
                notificationState.purgeCachedItemsAndInvalidate()
                Task { await onRefreshSummary() }
            }
            .onChange(of: session.postsVersion) { _, _ in
                guard session.isLoggedIn, session.currentUserId != nil, !showActivityNotifications else { return }
                notificationState.purgeCachedItemsAndInvalidate()
                Task { await onRefreshSummary() }
            }
            .navigationDestination(isPresented: $showActivityNotifications) {
                ActivityNotificationsView(
                    session: session,
                    repo: repo,
                    state: $notificationState
                )
            }
    }
}

/// Transparent foreground for the soft-glow olive hero: top controls, editorial title, and pet CTA.
private struct FeedHeroView: View {
    let heroHeight: CGFloat
    let activePet: Pet?
    let isChinese: Bool
    let showInboxButton: Bool
    let unreadInboxCount: Int
    let onTapAvatar: () -> Void
    let onTapInbox: () -> Void
    let onTapPetToday: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Top bar safely below Dynamic Island / status bar
            HStack {
                Button(action: onTapAvatar) {
                    Group {
                        if let activePet {
                            PetAvatarView(pet: activePet, size: 40, showRing: false)
                                .overlay(Circle().strokeBorder(.white.opacity(0.85), lineWidth: 1.5))
                                .shadow(color: .black.opacity(0.10), radius: 5, x: 0, y: 2)
                        } else if UIImage(named: "corgi_beach") != nil {
                            Image("corgi_beach")
                                .resizable()
                                .scaledToFill()
                                .frame(width: 40, height: 40)
                                .clipShape(Circle())
                                .overlay(Circle().strokeBorder(.white.opacity(0.85), lineWidth: 1.5))
                                .shadow(color: .black.opacity(0.10), radius: 5, x: 0, y: 2)
                        } else {
                            Circle()
                                .fill(Theme.card)
                                .frame(width: 40, height: 40)
                                .overlay(
                                    Image(systemName: "pawprint.fill")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(Theme.action)
                                )
                                .overlay(Circle().strokeBorder(.white.opacity(0.85), lineWidth: 1.5))
                                .shadow(color: .black.opacity(0.10), radius: 5, x: 0, y: 2)
                        }
                    }
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.94))
                .accessibilityLabel(
                    activePet.map { isChinese ? "切换宠物，当前\($0.nickname)" : "Switch pet, current \($0.nickname)" }
                        ?? (isChinese ? "登录或添加宠物" : "Sign in or add pet")
                )

                Spacer()

                if showInboxButton {
                    Button(action: onTapInbox) {
                        ZStack(alignment: .topTrailing) {
                            Circle()
                                .fill(.white.opacity(0.18))
                                .frame(width: 40, height: 40)
                                .overlay(
                                    Image(systemName: unreadInboxCount > 0 ? "bell.badge.fill" : "bell.fill")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(.white)
                                )
                                .overlay(Circle().strokeBorder(.white.opacity(0.55), lineWidth: 1))
                                .shadow(color: .black.opacity(0.10), radius: 5, x: 0, y: 2)

                            if unreadInboxCount > 0 {
                                Text(unreadInboxCount > 99 ? "99+" : "\(unreadInboxCount)")
                                    .font(.system(size: 11, weight: .bold))
                                    .monospacedDigit()
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, unreadInboxCount > 9 ? 5 : 0)
                                    .frame(minWidth: 18, minHeight: 18)
                                    .background(Theme.accentHeart, in: Capsule())
                                    .overlay(Capsule().strokeBorder(.white, lineWidth: 1.5))
                                    .offset(x: 4, y: -4)
                            }
                        }
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.94))
                    .accessibilityLabel(
                        unreadInboxCount > 0
                            ? (isChinese ? "互动通知，\(unreadInboxCount)条未读" : "Activity notifications, \(unreadInboxCount) unread")
                            : (isChinese ? "互动通知" : "Activity notifications")
                    )
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 6)
            .zIndex(10)

            Spacer(minLength: 8)

            // Left editorial title, paw flourish, and cream capsule CTA
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .center, spacing: 7) {
                        Text(isChinese ? "和毛孩子" : "With Your Pet")
                            .font(.system(size: 27, weight: .bold))
                            .foregroundStyle(.white)
                        Image(systemName: "heart")
                            .font(.system(size: 22, weight: .light))
                            .foregroundStyle(.white.opacity(0.92))
                    }

                    Text(isChinese ? "收藏每一天" : "Collect Every Day")
                        .font(.system(size: 27, weight: .bold))
                        .foregroundStyle(.white)
                }

                Image(systemName: "pawprint.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.95))
                    .padding(.top, 8)

                Button(action: onTapPetToday) {
                    HStack(spacing: 6) {
                        Image(systemName: "pawprint.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.action)
                        Text(
                            activePet.map {
                                isChinese ? "\($0.nickname)的今天" : "\($0.nickname)'s Day"
                            } ?? (isChinese ? "开启毛孩子日记" : "Start Pet Journal")
                        )
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.inkPrimary)
                        .lineLimit(1)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.inkSecondary)
                    }
                    .padding(.horizontal, 15)
                    .padding(.vertical, 9)
                    .background(Color(hex: "#F5F2E8"), in: Capsule())
                    .shadow(color: Color.black.opacity(0.08), radius: 8, x: 0, y: 3)
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.96))
                .padding(.top, 12)
                .accessibilityLabel(
                    activePet.map {
                        isChinese ? "查看\($0.nickname)的今天" : "View \($0.nickname)'s Day"
                    } ?? (isChinese ? "开启毛孩子日记" : "Start Pet Journal")
                )
            }
            .padding(.leading, 20)
            .padding(.bottom, 22)
        }
        .frame(maxWidth: .infinity, minHeight: heroHeight, maxHeight: heroHeight, alignment: .topLeading)
    }
}

/// Two-row minimalist capsule filter bar (Recommend/Following + All/Cats/Dogs).
private struct FeedFilterBar: View {
    @Binding var segment: FeedSegment
    @Binding var speciesFilter: SpeciesFilter
    let isChinese: Bool
    let onSelectionChanged: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Row 1: Primary segment pills
            HStack(spacing: 10) {
                segmentPill(.recommended, title: isChinese ? "推荐" : "For You")
                segmentPill(.following, title: isChinese ? "关注" : "Following")
            }

            // Row 2: Species filter pills
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    speciesPill(.all, title: isChinese ? "全部" : "All")
                    speciesPill(.cat, title: isChinese ? "猫咪" : "Cats")
                    speciesPill(.dog, title: isChinese ? "狗狗" : "Dogs")
                }
            }
        }
    }

    private func segmentPill(_ item: FeedSegment, title: String) -> some View {
        let isSelected = segment == item
        return Button {
            guard segment != item else { return }
            onSelectionChanged()
            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                segment = item
            }
        } label: {
            Text(title)
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(isSelected ? .white : Theme.inkPrimary)
                .padding(.horizontal, 20)
                .padding(.vertical, 9)
                .background(isSelected ? Theme.action : Theme.pillUnselected, in: Capsule())
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.96))
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func speciesPill(_ item: SpeciesFilter, title: String) -> some View {
        let isSelected = speciesFilter == item
        return Button {
            guard speciesFilter != item else { return }
            onSelectionChanged()
            withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
                speciesFilter = item
            }
        } label: {
            Text(title)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(isSelected ? .white : Theme.inkPrimary)
                .padding(.horizontal, 16)
                .padding(.vertical, 7)
                .background(isSelected ? Theme.action : Theme.pillUnselected, in: Capsule())
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.96))
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct FeedEmptyStateView: View {
    let segment: FeedSegment
    let isLoggedIn: Bool
    let isChinese: Bool
    let onSignIn: () -> Void
    let onExploreAll: () -> Void

    var body: some View {
        VStack(spacing: Theme.Spacing.base) {
            Image(systemName: segment == .following ? "heart.text.square" : "pawprint")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(Theme.hero)

            if segment == .following && !isLoggedIn {
                Text(isChinese ? "登录后查看关注动态" : "Sign in to see your following feed")
                    .font(Theme.Typography.title)
                    .foregroundStyle(Theme.inkPrimary)
                Text(isChinese ? "关注喜欢的毛孩子，不错过它们的每一刻成长。" : "Follow pets you love to keep up with their daily moments.")
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.inkSecondary)
                    .multilineTextAlignment(.center)
                Button(action: onSignIn) {
                    Text(isChinese ? "立即登录" : "Sign In")
                        .font(Theme.Typography.label)
                        .foregroundStyle(.white)
                        .padding(.horizontal, Theme.Spacing.lg)
                        .padding(.vertical, Theme.Spacing.md)
                        .background(Theme.action, in: Capsule())
                }
                .buttonStyle(ScaleButtonStyle())
            } else {
                Text(isChinese ? "还没有相关动态" : "No moments here yet")
                    .font(Theme.Typography.title)
                    .foregroundStyle(Theme.inkPrimary)
                Text(isChinese ? "切换筛选或去推荐流发现更多可爱的猫猫狗狗吧。" : "Try another filter or explore more pet moments.")
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.inkSecondary)
                    .multilineTextAlignment(.center)
                Button(action: onExploreAll) {
                    Text(isChinese ? "查看全部推荐" : "Explore All")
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
        .padding(.vertical, 48)
        .padding(.horizontal, Theme.Spacing.lg)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }
}

/// Compact bottom sheet for switching active pet when tapping the top-left 40pt avatar.
private struct FeedPetSwitcherSheet: View {
    let pets: [Pet]
    let activePetId: UUID?
    let isChinese: Bool
    let onSelect: (Pet) -> Void
    let onAddPet: () -> Void

    private var sheetHeight: CGFloat {
        let rowCount = max(1, min(pets.count, 5))
        return CGFloat(132 + rowCount * 68)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.base) {
            Text(isChinese ? "切换当前宠物" : "Switch Active Pet")
                .font(Theme.Typography.title)
                .foregroundStyle(Theme.inkPrimary)
                .padding(.horizontal, Theme.Spacing.base)
                .padding(.top, Theme.Spacing.lg)

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(pets, id: \.id) { pet in
                        let isSelected = pet.id == activePetId
                        Button {
                            onSelect(pet)
                        } label: {
                            HStack(spacing: Theme.Spacing.md) {
                                PetAvatarView(pet: pet, size: 44, showRing: isSelected)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(pet.nickname)
                                        .font(Theme.Typography.label)
                                        .foregroundStyle(Theme.inkPrimary)
                                    Text(pet.breed.isEmpty ? pet.species.displayName(isChinese: isChinese) : pet.breed)
                                        .font(Theme.Typography.meta)
                                        .foregroundStyle(Theme.inkSecondary)
                                }
                                Spacer()
                                if isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 22))
                                        .foregroundStyle(Theme.action)
                                }
                            }
                            .padding(.horizontal, Theme.Spacing.base)
                            .padding(.vertical, Theme.Spacing.md)
                            .background(isSelected ? Theme.tint : Color.clear)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(ScaleButtonStyle(scale: 0.98))
                    }

                    Button(action: onAddPet) {
                        HStack(spacing: Theme.Spacing.md) {
                            Circle()
                                .fill(Theme.pillUnselected)
                                .frame(width: 44, height: 44)
                                .overlay(
                                    Image(systemName: "plus")
                                        .font(.system(size: 18, weight: .semibold))
                                        .foregroundStyle(Theme.action)
                                )
                            Text(isChinese ? "添加毛孩子" : "Add Pet")
                                .font(Theme.Typography.label)
                                .foregroundStyle(Theme.action)
                            Spacer()
                        }
                        .padding(.horizontal, Theme.Spacing.base)
                        .padding(.vertical, Theme.Spacing.md)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.98))
                }
            }
        }
        .background(Theme.canvas)
        .presentationDetents([.height(sheetHeight)])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(Theme.Radius.lg)
    }
}
