import SwiftUI
import SwiftData
import Nuke

enum TimelineFilter: String, CaseIterable, Identifiable {
    case all
    case publicOnly
    case privateOnly

    var id: String { rawValue }
}

enum PetTimelineDisplayMode: String, CaseIterable, Identifiable {
    case timeline
    case gallery

    var id: String { rawValue }
}

private struct TimelineMonthGroup: Identifiable {
    let id: String
    let title: String
    let posts: [Post]
}

private struct EditorialPhotoGroup: Identifiable {
    let id: UUID
    let lead: Post
    let pair: [Post]
}

// MARK: - 4th Tab Root ("我的"): Olive Hero + Breakout HeroCorgi + Cream Stats Panel

struct PetsTimelineTabView: View {
    let session: AppSession
    let repo: DataRepository

    @Environment(\.modelContext) private var modelContext
    @Environment(\.isTabActive) private var isTabActive

    @State private var displayMode: PetTimelineDisplayMode = .gallery
    @State private var filter: TimelineFilter = .all
    @State private var showAddPetSheet: Bool = false
    @State private var showEditPetSheet: Bool = false
    @State private var showMoodPickerSheet: Bool = false
    @State private var showAIStickersSheet: Bool = false
    @State private var showAIInteractiveSheet: Bool = false
    @State private var showAccountSettings: Bool = false
    @State private var showGrowthAlbum: Bool = false
    @State private var showPetCareLog: Bool = false
    @State private var familyAccessStatus: PetCareFamilyAccessStatus = .unknown
    @State private var editingPost: Post?
    @State private var selectedPost: Post?
    @State private var selectedOtherPet: Pet?
    @State private var isLoadingMoreTimeline: Bool = false
    @State private var timelineViewportSize: CGSize = .zero
    @State private var heroInteractionTrigger: HeroPetInteractionTrigger? = nil
    @State private var isHeroVisible: Bool = true
    #if DEBUG
    @State private var didHandleAIStickersLaunchHook: Bool = false
    @State private var didHandleAIInteractiveLaunchHook: Bool = false
    #endif

    // Hero geometry: breakout photoreal pet (ears peek above olive card, front paws drape ~14pt onto cream panel)
    private let heroTopReserve: CGFloat = 28
    private let oliveCardHeight: CGFloat = 172
    private let sheetOverlap: CGFloat = 24
    private let photoHeroWidth: CGFloat = 186
    private let photoHeroHeight: CGFloat = 190
    private let riveHeroWidth: CGFloat = 140
    private let riveHeroHeight: CGFloat = 124

    private var heroVisibilityReader: some View {
        GeometryReader { proxy in
            let visible = proxy.frame(in: .named("petsTimelineScroll")).maxY > 0
            Color.clear.onChange(of: visible, initial: true) { _, nowVisible in
                if isHeroVisible != nowVisible { isHeroVisible = nowVisible }
            }
        }
    }

    private var heroPlaybackEligible: Bool {
        let covered = isAnySheetPresented || session.showQuickPetSheet
            || showAccountSettings || showGrowthAlbum || showPetCareLog || selectedPost != nil || selectedOtherPet != nil
        return PetHeroPlayback.isEligible(
            tabActive: isTabActive,
            heroVisible: isHeroVisible,
            sheetPresented: covered,
            detailDepth: session.detailPushDepth
        )
    }

    private var isAnySheetPresented: Bool {
        showAddPetSheet
            || showEditPetSheet
            || showMoodPickerSheet
            || showAIStickersSheet
            || showAIInteractiveSheet
            || editingPost != nil
            || session.showComposerSheet
            || session.showLoginSheet
    }

    var body: some View {
        let _ = session.dailyTasksVersion
        let _ = session.postsVersion
        let _ = session.petsVersion
        let myPets = session.myPets(in: repo)
        let activePet = session.activePet(in: repo)
        let remote = repo as? RemoteDataRepository

        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    ProfileTopHeader(
                        title: session.t("我的毛孩子", "My Pets"),
                        settingsAccessibilityLabel: session.t("设置与账号", "Settings & Account"),
                        onTapSettings: {
                            session.hapticSelectionCount &+= 1
                            showAccountSettings = true
                        }
                    )
                    .padding(.horizontal, Theme.Spacing.base)
                    .padding(.top, Theme.Spacing.sm)

                    if session.isLoggedIn, !myPets.isEmpty, let activePet {
                        ProfilePetSwitcherBar(
                            pets: myPets,
                            activePetId: activePet.id,
                            addAccessibilityLabel: session.t("添加毛孩子", "Add Pet"),
                            onSelectPet: { pet in
                                session.hapticSelectionCount &+= 1
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                    session.selectActivePet(pet)
                                }
                            },
                            onTapAdd: {
                                session.hapticSelectionCount &+= 1
                                showAddPetSheet = true
                            }
                        )
                        .padding(.top, Theme.Spacing.md)
                        .padding(.bottom, 0)

                        activePetHeroAndPanel(pet: activePet, remote: remote)
                    } else {
                        guestOrEmptyHeroAndPanel(isLoggedIn: session.isLoggedIn)
                            .padding(.top, Theme.Spacing.sm)
                    }
                }
                .padding(.bottom, 108)
            }
            .coordinateSpace(name: "petsTimelineScroll")
            .background {
                GeometryReader { proxy in
                    Color.clear.onChange(of: proxy.size, initial: true) { _, size in
                        if timelineViewportSize != size { timelineViewportSize = size }
                    }
                }
            }
            .background(Theme.canvas.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .task(id: activePet?.id) {
                #if DEBUG
                if !didHandleAIStickersLaunchHook,
                   activePet != nil,
                   ProcessInfo.processInfo.arguments.contains("-mettageOpenAIStickers") {
                    didHandleAIStickersLaunchHook = true
                    showAIStickersSheet = true
                }
                if !didHandleAIInteractiveLaunchHook,
                   activePet != nil,
                   ProcessInfo.processInfo.arguments.contains("-mettageOpenAIInteractive") {
                    didHandleAIInteractiveLaunchHook = true
                    showAIInteractiveSheet = true
                }
                #endif
                if let activePet, let remote {
                    await remote.refreshTimeline(
                        for: activePet.id,
                        viewerPetId: activePet.id
                    )
                }
            }
            .sheet(isPresented: $showAddPetSheet) {
                QuickPetCreateSheet(session: session, repo: repo) { newPet in
                    session.selectActivePet(newPet)
                }
                .environment(\.colorScheme, .light)
                .preferredColorScheme(.light)
            }
            .sheet(isPresented: $showEditPetSheet) {
                if let activePet {
                    EditPetSheet(pet: activePet, session: session, repo: repo) {
                        session.notifyPetsChanged()
                    }
                    .environment(\.colorScheme, .light)
                    .preferredColorScheme(.light)
                }
            }
            .sheet(isPresented: $showMoodPickerSheet) {
                if let activePet {
                    PetMoodPickerSheet(pet: activePet, session: session, repo: repo)
                        .presentationDetents([.large])
                        .environment(\.colorScheme, .light)
                        .preferredColorScheme(.light)
                }
            }
            .sheet(isPresented: $showAIStickersSheet) {
                if let activePet {
                    PetAIStickersSheet(pet: activePet, session: session, repo: repo)
                        .presentationDetents([.large])
                        .environment(\.colorScheme, .light)
                        .preferredColorScheme(.light)
                }
            }
            .sheet(isPresented: $showAIInteractiveSheet) {
                if let activePet {
                    PetAIInteractiveSheet(pet: activePet, session: session, repo: repo)
                        .presentationDetents([.large])
                        .environment(\.colorScheme, .light)
                        .preferredColorScheme(.light)
                }
            }
            .sheet(item: $editingPost) { post in
                EditPostSheet(post: post, session: session, repo: repo)
                    .environment(\.colorScheme, .light)
                    .preferredColorScheme(.light)
            }
            .navigationDestination(isPresented: $showAccountSettings) {
                AccountView(
                    session: session,
                    repo: repo,
                    modelContext: modelContext,
                    isPushed: true
                )
            }
            .navigationDestination(isPresented: $showGrowthAlbum) {
                if let activePet {
                    let allPosts = repo.fetchTimelinePosts(for: activePet.id, includePrivate: true)
                    GrowthAlbumView(
                        pet: activePet,
                        posts: allPosts,
                        session: session,
                        repo: repo,
                        isPushedDetail: true
                    )
                }
            }
            .modifier(
                PetCareFamilyAccessGateModifier(
                    pet: activePet,
                    session: session,
                    repo: repo,
                    familyAccessStatus: $familyAccessStatus,
                    showPetCareLog: $showPetCareLog
                )
            )
            .navigationDestination(item: $selectedPost) { post in
                PostDetailView(post: post, session: session, repo: repo) { other in
                    selectedOtherPet = other
                }
            }
            .navigationDestination(item: $selectedOtherPet) { other in
                PetProfileView(pet: other, session: session, repo: repo, isPushedDetail: true)
            }
        }
    }

    // MARK: - Logged-In Active Pet 3-Layer Hero + Cream Stats Panel

    @ViewBuilder
    private func activePetHeroAndPanel(pet: Pet, remote: RemoteDataRepository?) -> some View {
        let allTimelinePosts = repo.fetchTimelinePosts(for: pet.id, includePrivate: true)
        let visiblePosts = PetProfileHelpers.filteredPosts(allTimelinePosts, filter: filter, isOwner: true)
        let followers = repo.followerCount(of: pet.id)
        let following = repo.followingCount(of: pet.id)

        ZStack(alignment: .top) {
            // Layer 0: Soft-glow Olive Hero Card (28pt top corners)
            Theme.heroBackground
                .frame(height: oliveCardHeight)
                .clipShape(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 28,
                        bottomLeadingRadius: 0,
                        bottomTrailingRadius: 0,
                        topTrailingRadius: 28,
                        style: .continuous
                    )
                )
                .padding(.horizontal, Theme.Spacing.base)
                .padding(.top, heroTopReserve)
                .zIndex(0)

            // Layer 1: Transparent Hero Foreground + Overlapping Cream Stats Panel
            VStack(spacing: 0) {
                ProfileHeroForeground(
                    pet: pet,
                    isChinese: session.isChinese,
                    editAccessibilityLabel: session.t("编辑宠物档案", "Edit Pet Profile"),
                    onTapEdit: {
                        session.hapticSelectionCount &+= 1
                        showEditPetSheet = true
                    }
                )
                .frame(height: oliveCardHeight - sheetOverlap, alignment: .topLeading)
                .padding(.top, heroTopReserve)

                // #FFFCF6 Cream Stats & Content Panel overlapping olive bottom by 24pt
                VStack(alignment: .leading, spacing: 14) {
                    PetCompanionBanner(
                        pet: pet,
                        isOwner: true,
                        isChinese: session.isChinese,
                        onTapSetDate: {
                            session.hapticSelectionCount &+= 1
                            showEditPetSheet = true
                        }
                    )

                    PetMoodAndTraitsSection(
                        pet: pet,
                        session: session,
                        repo: repo,
                        isOwner: true,
                        isChinese: session.isChinese,
                        onTapMood: {
                            session.hapticSelectionCount &+= 1
                            showMoodPickerSheet = true
                        },
                        onTapAIStickers: {
                            session.hapticSelectionCount &+= 1
                            showAIStickersSheet = true
                        },
                        onTapAIInteractive: {
                            session.hapticSelectionCount &+= 1
                            showAIInteractiveSheet = true
                        },
                        onSendKudo: { kind in
                            let interaction: HeroPetInteraction
                            switch kind {
                            case .pat: interaction = .pat
                            case .treat: interaction = .treat
                            case .hug: interaction = .hug
                            }
                            heroInteractionTrigger = HeroPetInteractionTrigger(kind: interaction)
                            if session.isLoggedIn, let remote {
                                let petId = pet.id
                                Task {
                                    if (try? await remote.completeDailyTask(
                                        taskKey: "pet_interact",
                                        petId: petId
                                    )) != nil {
                                        session.notifyDailyTasksChanged()
                                    }
                                }
                            }
                        }
                    )

                    DailyMomentsCardView(
                        session: session,
                        repo: repo,
                        activePet: pet
                    )

                    if session.isLoggedIn, session.currentUserId == pet.ownerId {
                        GrowthThrowbackCardView(
                            pet: pet,
                            posts: allTimelinePosts,
                            session: session,
                            onOpenPost: { post in selectedPost = post }
                        )
                    }

                    PetStatsRow(
                        postsCount: allTimelinePosts.count,
                        followingCount: following,
                        followersCount: followers,
                        isChinese: session.isChinese
                    )

                    PetDisplayModeToggle(
                        displayMode: $displayMode,
                        isChinese: session.isChinese,
                        onSelect: { mode in
                            session.hapticSelectionCount &+= 1
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                displayMode = mode
                            }
                        }
                    )

                    PetGrowthAlbumEntryCard(
                        momentCount: allTimelinePosts.count,
                        isChinese: session.isChinese,
                        onTap: {
                            session.hapticSelectionCount &+= 1
                            showGrowthAlbum = true
                        }
                    )

                    PetCareLogEntrySection(
                        canAccess: canAccessCareLog(for: pet),
                        isChinese: session.isChinese,
                        onTap: {
                            session.hapticSelectionCount &+= 1
                            showPetCareLog = true
                        }
                    )

                    if displayMode == .timeline {
                        PetOwnerFilterBar(
                            filter: $filter,
                            isChinese: session.isChinese,
                            onSelect: { item in
                                session.hapticSelectionCount &+= 1
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
                                    filter = item
                                }
                            }
                        )
                    }

                    if visiblePosts.isEmpty {
                        PetEmptyMomentsCard(
                            isOwner: true,
                            isChinese: session.isChinese,
                            onRecordMoment: {
                                session.selectActivePet(pet)
                                session.showComposerSheet = true
                            }
                        )
                    } else if displayMode == .gallery {
                        EditorialMagazinePhotoGrid(
                            posts: visiblePosts,
                            isChinese: session.isChinese,
                            onSelectPost: { post in selectedPost = post }
                        )
                    } else {
                        let monthGroups = PetProfileHelpers.groupByMonth(visiblePosts, isChinese: session.isChinese)
                        PetTimelineSection(
                            monthGroups: monthGroups,
                            pet: pet,
                            isOwner: true,
                            isChinese: session.isChinese,
                            onSelectPost: { post in selectedPost = post },
                            onEditPost: { post in editingPost = post },
                            onUnlinkPost: { post in
                                repo.unlinkPet(pet.id, from: post)
                                session.notifyPostsChanged()
                                session.showToast(
                                    icon: "link.badge.minus",
                                    text: session.t("已从「\(pet.nickname)」时间线移除", "Removed from \(pet.nickname)'s timeline"),
                                    tint: Theme.accentPrivate
                                )
                            },
                            onDeletePost: { post in
                                repo.deletePost(post)
                                session.notifyPostsChanged()
                                session.showToast(
                                    icon: "trash.fill",
                                    text: session.t("已删除该条记录", "Post deleted"),
                                    tint: Theme.accentHeart
                                )
                            }
                        )
                    }

                    if let remote, remote.hasMoreTimeline(for: pet.id) {
                        PetTimelinePaginationFooter(
                            isLoading: isLoadingMoreTimeline,
                            isChinese: session.isChinese,
                            viewportSize: timelineViewportSize,
                            coordinateSpaceName: "petsTimelineScroll",
                            onLoadMore: {
                                await triggerLoadMore(petId: pet.id, remote: remote)
                            }
                        )
                    }
                }
                .padding(.horizontal, Theme.Spacing.base)
                .padding(.top, 24)
                .padding(.bottom, Theme.Spacing.lg)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 32,
                        bottomLeadingRadius: 28,
                        bottomTrailingRadius: 28,
                        topTrailingRadius: 32,
                        style: .continuous
                    )
                    .fill(Theme.card)
                    .mettageCardShadow()
                )
                .padding(.horizontal, Theme.Spacing.base)
            }
            .zIndex(1)

            // Layer 2: Breakout Interactive Pet (paws rest ~14pt on cream top edge)
            HStack {
                Spacer()
                heroInteractivePetView(for: pet, remote: remote)
                    .environment(\.isTabActive, heroPlaybackEligible)
            }
            .padding(.trailing, 20)
            .padding(.top, 0)
            .background(heroVisibilityReader)
            .zIndex(2)
        }
    }

    @ViewBuilder
    private func heroInteractivePetView(for pet: Pet, remote: RemoteDataRepository?) -> some View {
        let onDirectPatAction: () -> Void = {
            guard session.isLoggedIn, let remote else { return }
            let petId = pet.id
            let fromPetId = session.activePetId
            Task {
                _ = try? await remote.sendPetMoodKudo(
                    petId: petId,
                    kind: .pat,
                    fromPetId: fromPetId
                )
                if (try? await remote.completeDailyTask(
                    taskKey: "pet_interact",
                    petId: petId
                )) != nil {
                    session.notifyDailyTasksChanged()
                }
            }
        }

        switch PetHeroRenderPriority.resolve(
            videos: pet.aiInteractiveVideos,
            frames: pet.aiInteractiveFrames
        ) {
        case .cartoonVideo(let videoURLs):
            InteractiveCartoonVideoPetView(
                videoURLs: videoURLs,
                petName: pet.nickname,
                species: pet.species,
                session: session,
                playbackEligible: heroPlaybackEligible,
                externalTrigger: heroInteractionTrigger,
                onDirectPat: onDirectPatAction,
                size: CGSize(width: photoHeroWidth, height: photoHeroHeight)
            )
            .id(pet.id)
        case .photoFrames, .riveFallback:
            InteractivePhotoPetView(
                frameURLs: pet.aiInteractiveFrames?.resolvedFrameURLs(),
                petName: pet.nickname,
                species: pet.species,
                session: session,
                externalTrigger: heroInteractionTrigger,
                onDirectPat: onDirectPatAction,
                size: CGSize(width: photoHeroWidth, height: photoHeroHeight)
            )
        }
    }

    // MARK: - Guest / No-Pet State (Same Signature Olive Hero + HeroCorgi + Community Showcase)

    @ViewBuilder
    private func guestOrEmptyHeroAndPanel(isLoggedIn: Bool) -> some View {
        let showcasePosts = Array(repo.fetchPublicPosts().prefix(6))

        ZStack(alignment: .top) {
            // Layer 0: Olive Hero Card
            Theme.heroBackground
                .frame(height: oliveCardHeight)
                .clipShape(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 28,
                        bottomLeadingRadius: 0,
                        bottomTrailingRadius: 0,
                        topTrailingRadius: 28,
                        style: .continuous
                    )
                )
                .padding(.horizontal, Theme.Spacing.base)
                .padding(.top, heroTopReserve)
                .zIndex(0)

            // Layer 1: Guest Hero Foreground + Cream Panel
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(
                        isLoggedIn
                            ? session.t("开启毛孩子档案", "Create Pet Profile")
                            : session.t("记录成长每一天", "Pet Growth Journal")
                    )
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)

                    Text(
                        isLoggedIn
                            ? session.t("添上昵称，珍藏陪伴时光", "Add a nickname to begin")
                            : session.t("时间线 · 成长相册 · 温暖日常", "Timeline · Album · Memories")
                    )
                    .font(Theme.Typography.labelMedium)
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(2)

                    Image(systemName: "pawprint.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.top, 4)
                }
                .padding(.leading, Theme.Spacing.base + 20)
                .padding(.trailing, riveHeroWidth + 28)
                .padding(.top, 22)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: oliveCardHeight - sheetOverlap, alignment: .topLeading)
                .padding(.top, heroTopReserve)

                VStack(alignment: .leading, spacing: Theme.Spacing.base) {
                    // Warm Companion Teaser Capsule
                    HStack(spacing: Theme.Spacing.sm) {
                        HStack(spacing: 6) {
                            Image(systemName: "heart")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Theme.action)
                            Text(session.t("专属成长时间线", "Growth Timeline"))
                                .font(Theme.Typography.label)
                                .foregroundStyle(Theme.inkPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        .frame(maxWidth: .infinity)

                        Rectangle()
                            .fill(Theme.hairline)
                            .frame(width: 1, height: 18)

                        HStack(spacing: 6) {
                            Image(systemName: "photo.stack")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Theme.action)
                            Text(session.t("成长电子相册", "Growth Album"))
                                .font(Theme.Typography.metaSemibold)
                                .foregroundStyle(Theme.inkSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .padding(.horizontal, Theme.Spacing.md)
                    .padding(.vertical, 12)
                    .background(Theme.tint, in: Capsule())

                    Text(
                        isLoggedIn
                            ? session.t(
                                "为你的猫猫或狗狗创建专属档案，自动整理每一天的公开动态与私密成长日记。",
                                "Create a profile for your cat or dog to organize public moments and private milestones."
                            )
                            : session.t(
                                "登录后管理多只毛孩子档案，记录从到家第一天起的每一个可爱瞬间。",
                                "Sign in to manage multiple pets and capture every joyful milestone from day one."
                            )
                    )
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.inkSecondary)
                    .lineSpacing(4)

                    Button {
                        session.hapticSelectionCount &+= 1
                        if isLoggedIn {
                            showAddPetSheet = true
                        } else {
                            session.showLoginSheet = true
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "pawprint.fill")
                                .font(.system(size: 14, weight: .semibold))
                            Text(
                                isLoggedIn
                                    ? session.t("创建我的毛孩子", "Create My Pet")
                                    : session.t("登录 / 创建我的毛孩子", "Sign In / Create My Pet")
                            )
                            .font(Theme.Typography.label)
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Theme.action, in: Capsule())
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.97))

                    DailyMomentsCardView(
                        session: session,
                        repo: repo,
                        activePet: nil
                    )

                    if !showcasePosts.isEmpty {
                        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                            HStack(spacing: 6) {
                                Text(session.t("社区毛孩子瞬间", "Community Pet Moments"))
                                    .font(Theme.Typography.title)
                                    .foregroundStyle(Theme.inkPrimary)
                                Spacer()
                            }
                            .padding(.top, Theme.Spacing.xs)

                            EditorialMagazinePhotoGrid(
                                posts: showcasePosts,
                                isChinese: session.isChinese,
                                onSelectPost: { post in selectedPost = post }
                            )
                        }
                    }
                }
                .padding(.horizontal, Theme.Spacing.base)
                .padding(.top, 24)
                .padding(.bottom, Theme.Spacing.lg)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 32,
                        bottomLeadingRadius: 28,
                        bottomTrailingRadius: 28,
                        topTrailingRadius: 32,
                        style: .continuous
                    )
                    .fill(Theme.card)
                    .mettageCardShadow()
                )
                .padding(.horizontal, Theme.Spacing.base)
            }
            .zIndex(1)

            // Layer 2: Interactive Rive State-Machine Hero Pet (Guest)
            HStack {
                Spacer()
                RiveHeroPetView(
                    width: riveHeroWidth,
                    height: riveHeroHeight,
                    session: session,
                    externalTrigger: nil,
                    onDirectPat: nil
                )
                .environment(\.isTabActive, heroPlaybackEligible)
            }
            .padding(.trailing, 28)
            .padding(.top, heroTopReserve + 24)
            .background(heroVisibilityReader)
            .zIndex(2)
        }
    }

    private func canAccessCareLog(for pet: Pet) -> Bool {
        PetCareEntryAccessEvaluator.canAccessCareLog(
            isLoggedIn: session.isLoggedIn,
            currentUserId: session.currentUserId,
            petOwnerId: pet.ownerId,
            familyAccess: familyAccessStatus
        )
    }

    private func triggerLoadMore(petId: UUID, remote: RemoteDataRepository) async {
        guard remote.hasMoreTimeline(for: petId), !isLoadingMoreTimeline else { return }
        isLoadingMoreTimeline = true
        defer { isLoadingMoreTimeline = false }
        await remote.loadMoreTimeline(for: petId, viewerPetId: session.activePetId)
    }
}

// MARK: - Pushed Pet Profile Detail View (For Any Pet)

struct PetProfileView: View {
    let pet: Pet
    let session: AppSession
    let repo: DataRepository
    var isPushedDetail: Bool = false
    var onDeleted: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss

    @State private var filter: TimelineFilter = .all
    @State private var displayMode: PetTimelineDisplayMode = .gallery
    @State private var showEditPetSheet: Bool = false
    @State private var showMoodPickerSheet: Bool = false
    @State private var showAIStickersSheet: Bool = false
    @State private var showAIInteractiveSheet: Bool = false
    @State private var showGrowthAlbum: Bool = false
    @State private var showPetCareLog: Bool = false
    @State private var familyAccessStatus: PetCareFamilyAccessStatus = .unknown
    @State private var editingPost: Post?
    @State private var selectedPost: Post?
    @State private var selectedOtherPet: Pet?
    @State private var isLoadingMoreTimeline: Bool = false
    @State private var timelineViewportSize: CGSize = .zero
    @State private var heroInteractionTrigger: HeroPetInteractionTrigger? = nil
    #if DEBUG
    @State private var didHandleAIStickersLaunchHook: Bool = false
    #endif

    private var canAccessCareLog: Bool {
        PetCareEntryAccessEvaluator.canAccessCareLog(
            isLoggedIn: session.isLoggedIn,
            currentUserId: session.currentUserId,
            petOwnerId: pet.ownerId,
            familyAccess: familyAccessStatus
        )
    }

    var body: some View {
        let _ = session.dailyTasksVersion
        let _ = session.postsVersion
        let _ = session.petsVersion
        let isOwner = session.isLoggedIn && pet.ownerId == session.currentUserId
        let activePet = session.activePet(in: repo)
        let isFollowing = activePet.map { repo.isFollowing(followerPetId: $0.id, targetPetId: pet.id) } ?? false
        let followers = repo.followerCount(of: pet.id)
        let following = repo.followingCount(of: pet.id)
        let allTimelinePosts = repo.fetchTimelinePosts(for: pet.id, includePrivate: isOwner)
        let visiblePosts = PetProfileHelpers.filteredPosts(allTimelinePosts, filter: filter, isOwner: isOwner)
        let remote = repo as? RemoteDataRepository

        ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                pushedOliveHeroBanner(isOwner: isOwner, isFollowing: isFollowing)

                // Overlapping Borderless Warm Cream Panel
                VStack(alignment: .leading, spacing: Theme.Spacing.base) {
                    PetCompanionBanner(
                        pet: pet,
                        isOwner: isOwner,
                        isChinese: session.isChinese,
                        onTapSetDate: {
                            if isOwner {
                                session.hapticSelectionCount &+= 1
                                showEditPetSheet = true
                            }
                        }
                    )

                    PetMoodAndTraitsSection(
                        pet: pet,
                        session: session,
                        repo: repo,
                        isOwner: isOwner,
                        isChinese: session.isChinese,
                        onTapMood: {
                            if isOwner {
                                session.hapticSelectionCount &+= 1
                                showMoodPickerSheet = true
                            }
                        },
                        onTapAIStickers: isOwner ? {
                            session.hapticSelectionCount &+= 1
                            showAIStickersSheet = true
                        } : nil,
                        onTapAIInteractive: isOwner ? {
                            session.hapticSelectionCount &+= 1
                            showAIInteractiveSheet = true
                        } : nil,
                        onSendKudo: { _ in
                            if session.isLoggedIn, let remote {
                                let petId = pet.id
                                Task {
                                    if (try? await remote.completeDailyTask(
                                        taskKey: "pet_interact",
                                        petId: petId
                                    )) != nil {
                                        session.notifyDailyTasksChanged()
                                    }
                                }
                            }
                        }
                    )

                    if !isPushedDetail {
                        DailyMomentsCardView(
                            session: session,
                            repo: repo,
                            activePet: pet
                        )
                    }

                    if isOwner {
                        ownerThrowbackSection(posts: allTimelinePosts)
                    }

                    PetStatsRow(
                        postsCount: allTimelinePosts.count,
                        followingCount: following,
                        followersCount: followers,
                        isChinese: session.isChinese
                    )

                    PetDisplayModeToggle(
                        displayMode: $displayMode,
                        isChinese: session.isChinese,
                        onSelect: { mode in
                            session.hapticSelectionCount &+= 1
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                displayMode = mode
                            }
                        }
                    )

                    PetGrowthAlbumEntryCard(
                        momentCount: allTimelinePosts.count,
                        isChinese: session.isChinese,
                        onTap: {
                            session.hapticSelectionCount &+= 1
                            showGrowthAlbum = true
                        }
                    )

                    PetCareLogEntrySection(
                        canAccess: canAccessCareLog,
                        isChinese: session.isChinese,
                        onTap: {
                            session.hapticSelectionCount &+= 1
                            showPetCareLog = true
                        }
                    )

                    if isOwner && displayMode == .timeline {
                        PetOwnerFilterBar(
                            filter: $filter,
                            isChinese: session.isChinese,
                            onSelect: { item in
                                session.hapticSelectionCount &+= 1
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
                                    filter = item
                                }
                            }
                        )
                    }

                    if visiblePosts.isEmpty {
                        PetEmptyMomentsCard(
                            isOwner: isOwner,
                            isChinese: session.isChinese,
                            onRecordMoment: {
                                session.selectActivePet(pet)
                                session.showComposerSheet = true
                            }
                        )
                    } else if displayMode == .gallery {
                        EditorialMagazinePhotoGrid(
                            posts: visiblePosts,
                            isChinese: session.isChinese,
                            onSelectPost: { post in selectedPost = post }
                        )
                    } else {
                        let monthGroups = PetProfileHelpers.groupByMonth(visiblePosts, isChinese: session.isChinese)
                        PetTimelineSection(
                            monthGroups: monthGroups,
                            pet: pet,
                            isOwner: isOwner,
                            isChinese: session.isChinese,
                            onSelectPost: { post in selectedPost = post },
                            onEditPost: { post in editingPost = post },
                            onUnlinkPost: { post in
                                repo.unlinkPet(pet.id, from: post)
                                session.notifyPostsChanged()
                                session.showToast(
                                    icon: "link.badge.minus",
                                    text: session.t("已从「\(pet.nickname)」时间线移除", "Removed from \(pet.nickname)'s timeline"),
                                    tint: Theme.accentPrivate
                                )
                            },
                            onDeletePost: { post in
                                repo.deletePost(post)
                                session.notifyPostsChanged()
                                session.showToast(
                                    icon: "trash.fill",
                                    text: session.t("已删除该条记录", "Post deleted"),
                                    tint: Theme.accentHeart
                                )
                            }
                        )
                    }

                    if let remote, remote.hasMoreTimeline(for: pet.id) {
                        PetTimelinePaginationFooter(
                            isLoading: isLoadingMoreTimeline,
                            isChinese: session.isChinese,
                            viewportSize: timelineViewportSize,
                            coordinateSpaceName: "petProfileTimelineScroll",
                            onLoadMore: {
                                await triggerLoadMore(remote: remote)
                            }
                        )
                    }
                }
                .padding(.horizontal, Theme.Spacing.base)
                .padding(.top, 24)
                .padding(.bottom, isPushedDetail ? Theme.Spacing.xl : 108)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 32,
                        bottomLeadingRadius: 0,
                        bottomTrailingRadius: 0,
                        topTrailingRadius: 32,
                        style: .continuous
                    )
                    .fill(Theme.card)
                    .mettageCardShadow()
                )
                .offset(y: -24)
                .padding(.bottom, -24)
            }
        }
        .coordinateSpace(name: "petProfileTimelineScroll")
        .background {
            GeometryReader { proxy in
                Color.clear.onChange(of: proxy.size, initial: true) { _, size in
                    if timelineViewportSize != size { timelineViewportSize = size }
                }
            }
        }
        .background(
            VStack(spacing: 0) {
                Theme.heroBackground
                    .ignoresSafeArea(edges: .top)
                Theme.canvas
            }
        )
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            if isPushedDetail { session.pushDetail() }
            #if DEBUG
            if !isPushedDetail,
               !didHandleAIStickersLaunchHook,
               ProcessInfo.processInfo.arguments.contains("-mettageOpenAIStickers") {
                didHandleAIStickersLaunchHook = true
                showAIStickersSheet = true
            }
            #endif
        }
        .task(id: pet.id) {
            if let remote = repo as? RemoteDataRepository {
                await remote.refreshTimeline(
                    for: pet.id,
                    viewerPetId: session.activePet(in: repo)?.id
                )
            }
        }
        .onDisappear {
            if isPushedDetail { session.popDetail() }
        }
        .sheet(isPresented: $showEditPetSheet) {
            EditPetSheet(pet: pet, session: session, repo: repo) {
                if isPushedDetail {
                    dismiss()
                }
                onDeleted?()
            }
            .environment(\.colorScheme, .light)
            .preferredColorScheme(.light)
        }
        .sheet(isPresented: $showMoodPickerSheet) {
            PetMoodPickerSheet(pet: pet, session: session, repo: repo)
                .presentationDetents([.large])
                .environment(\.colorScheme, .light)
                .preferredColorScheme(.light)
        }
        .sheet(isPresented: $showAIStickersSheet) {
            PetAIStickersSheet(pet: pet, session: session, repo: repo)
                .presentationDetents([.large])
                .environment(\.colorScheme, .light)
                .preferredColorScheme(.light)
        }
        .sheet(isPresented: $showAIInteractiveSheet) {
            PetAIInteractiveSheet(pet: pet, session: session, repo: repo)
                .presentationDetents([.large])
                .environment(\.colorScheme, .light)
                .preferredColorScheme(.light)
        }
        .sheet(item: $editingPost) { post in
            EditPostSheet(post: post, session: session, repo: repo)
                .environment(\.colorScheme, .light)
                .preferredColorScheme(.light)
        }
        .navigationDestination(isPresented: $showGrowthAlbum) {
            GrowthAlbumView(
                pet: pet,
                posts: allTimelinePosts,
                session: session,
                repo: repo,
                isPushedDetail: true
            )
        }
        .modifier(
            PetCareFamilyAccessGateModifier(
                pet: pet,
                session: session,
                repo: repo,
                familyAccessStatus: $familyAccessStatus,
                showPetCareLog: $showPetCareLog
            )
        )
        .navigationDestination(item: $selectedPost) { post in
            PostDetailView(post: post, session: session, repo: repo) { other in
                selectedOtherPet = other
            }
        }
        .navigationDestination(item: $selectedOtherPet) { other in
            PetProfileView(pet: other, session: session, repo: repo, isPushedDetail: true)
        }
    }

    private func ownerThrowbackSection(posts: [Post]) -> some View {
        GrowthThrowbackCardView(
            pet: pet,
            posts: posts,
            session: session,
            onOpenPost: { post in selectedPost = post }
        )
    }

    private func pushedOliveHeroBanner(isOwner: Bool, isFollowing: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            if isPushedDetail {
                HStack {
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

                    Spacer()

                    heroActionPill(isOwner: isOwner, isFollowing: isFollowing)
                }
            }

            HStack(alignment: .center, spacing: Theme.Spacing.md) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(pet.nickname)
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)

                        if let badge = pet.gender.badgeText {
                            Text(badge)
                                .font(Theme.Typography.title)
                                .foregroundStyle(.white.opacity(0.92))
                        }
                    }

                    let trimmedPersonality = pet.personality.trimmingCharacters(in: .whitespacesAndNewlines)
                    let metaParts: [String] = [
                        pet.breed.isEmpty ? pet.species.displayName(isChinese: session.isChinese) : pet.breed,
                        pet.ageText(isChinese: session.isChinese),
                        trimmedPersonality.isEmpty ? nil : trimmedPersonality
                    ].compactMap { $0 }

                    if !metaParts.isEmpty {
                        Text(metaParts.joined(separator: " · "))
                            .font(Theme.Typography.labelMedium)
                            .foregroundStyle(.white.opacity(0.9))
                            .lineLimit(2)
                    }

                    if !pet.bio.isEmpty {
                        Text(pet.bio)
                            .font(Theme.Typography.meta)
                            .foregroundStyle(.white.opacity(0.86))
                            .lineLimit(2)
                            .lineSpacing(3)
                    } else {
                        Image(systemName: "pawprint.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.86))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                PetAvatarView(pet: pet, size: 86, showRing: true)
            }
        }
        .padding(.horizontal, Theme.Spacing.base)
        .padding(.top, Theme.Spacing.sm)
        .padding(.bottom, 42)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.heroBackground)
    }

    @ViewBuilder
    private func heroActionPill(isOwner: Bool, isFollowing: Bool) -> some View {
        if isOwner {
            Button {
                session.hapticSelectionCount &+= 1
                showEditPetSheet = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "pencil")
                        .font(.system(size: 13, weight: .semibold))
                    Text(session.t("编辑档案", "Edit"))
                        .font(Theme.Typography.label)
                }
                .foregroundStyle(Theme.inkPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(Theme.card, in: Capsule())
                .mettageCardShadow()
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.96))
        } else {
            Button {
                session.hapticSelectionCount &+= 1
                session.requirePetIdentity(in: repo) {
                    guard let current = session.activePet(in: repo) else { return }
                    let nowFollowing = repo.toggleFollow(followerPetId: current.id, targetPetId: pet.id)
                    session.notifyPetsChanged()
                    if nowFollowing {
                        session.showToast(
                            icon: "heart.circle.fill",
                            text: session.t("已关注 \(pet.nickname)", "Followed \(pet.nickname)"),
                            tint: Theme.action
                        )
                    }
                }
            } label: {
                Text(isFollowing ? session.t("已关注", "Following") : session.t("关注", "Follow"))
                    .font(Theme.Typography.label)
                    .foregroundStyle(isFollowing ? Theme.inkSecondary : .white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9)
                    .background(isFollowing ? Theme.card : Theme.action, in: Capsule())
                    .mettageCardShadow()
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.96))
        }
    }

    private func triggerLoadMore(remote: RemoteDataRepository) async {
        guard remote.hasMoreTimeline(for: pet.id), !isLoadingMoreTimeline else { return }
        isLoadingMoreTimeline = true
        defer { isLoadingMoreTimeline = false }
        await remote.loadMoreTimeline(for: pet.id, viewerPetId: session.activePetId)
    }
}

// MARK: - Extracted Subviews (Clean Invalidation Boundaries)

private struct ProfileTopHeader: View {
    let title: String
    let settingsAccessibilityLabel: String
    let onTapSettings: () -> Void

    var body: some View {
        HStack(alignment: .center) {
            HStack(alignment: .top, spacing: 5) {
                Text(title)
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(Theme.action)
                Image(systemName: "pawprint.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.action)
                    .offset(y: -2)
                    .accessibilityHidden(true)
            }

            Spacer()

            Button(action: onTapSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Theme.inkPrimary)
                    .frame(width: 40, height: 40)
                    .background(Theme.card, in: Circle())
                    .mettageCardShadow()
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.94))
            .accessibilityLabel(settingsAccessibilityLabel)
        }
    }
}

private struct ProfilePetSwitcherBar: View {
    let pets: [Pet]
    let activePetId: UUID
    let addAccessibilityLabel: String
    let onSelectPet: (Pet) -> Void
    let onTapAdd: () -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(pets, id: \.id) { pet in
                    let isSelected = pet.id == activePetId
                    Button {
                        onSelectPet(pet)
                    } label: {
                        HStack(spacing: 7) {
                            PetAvatarView(pet: pet, size: 28)
                            Text(pet.nickname)
                                .font(Theme.Typography.label)
                                .foregroundStyle(isSelected ? .white : Theme.inkPrimary)
                                .lineLimit(1)
                        }
                        .padding(.leading, 5)
                        .padding(.trailing, 14)
                        .padding(.vertical, 5)
                        .background(
                            isSelected ? Theme.action : Theme.pillUnselected,
                            in: Capsule()
                        )
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.96))
                    .accessibilityLabel(pet.nickname)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }

                Button(action: onTapAdd) {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.inkPrimary)
                        .frame(width: 38, height: 38)
                        .background(Theme.card, in: Circle())
                        .mettageCardShadow()
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.94))
                .accessibilityLabel(addAccessibilityLabel)
            }
            .padding(.horizontal, Theme.Spacing.base)
            .padding(.vertical, 2)
        }
    }
}

private struct ProfileHeroForeground: View {
    let pet: Pet
    let isChinese: Bool
    let editAccessibilityLabel: String
    let onTapEdit: () -> Void

    var body: some View {
        let trimmedPersonality = pet.personality.trimmingCharacters(in: .whitespacesAndNewlines)
        let metaParts: [String] = [
            pet.breed.isEmpty ? pet.species.displayName(isChinese: isChinese) : pet.breed,
            pet.ageText(isChinese: isChinese),
            trimmedPersonality.isEmpty ? nil : trimmedPersonality
        ].compactMap { $0 }

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(pet.nickname)
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Button(action: onTapEdit) {
                    Image(systemName: "pencil")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.white.opacity(0.92))
                        .frame(width: 30, height: 30)
                        .contentShape(Circle())
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.9))
                .accessibilityLabel(editAccessibilityLabel)
            }

            if !metaParts.isEmpty {
                Text(metaParts.joined(separator: " · "))
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(2)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Image(systemName: "pawprint.fill")
                .font(.system(size: 13.5))
                .foregroundStyle(.white.opacity(0.88))
                .padding(.top, 2)
                .accessibilityHidden(true)
        }
        .padding(.leading, Theme.Spacing.base + 20)
        .padding(.trailing, 198)
        .padding(.top, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct PetCompanionBanner: View {
    let pet: Pet
    let isOwner: Bool
    let isChinese: Bool
    let onTapSetDate: () -> Void

    var body: some View {
        let referenceDate = pet.birthday ?? pet.createdAt
        let companionDays = max(1, Calendar.current.dateComponents([.day], from: referenceDate, to: Date()).day ?? 1)
        let dateText: String = {
            if let birthday = pet.birthday {
                return isChinese ? "到家日期 \(birthday.dotYMD())" : "Home \(birthday.dotYMD())"
            }
            if isOwner {
                return isChinese ? "设置到家日期" : "Set Home Date"
            }
            return isChinese ? "建档 \(pet.createdAt.dotYMD())" : "Joined \(pet.createdAt.dotYMD())"
        }()

        HStack(spacing: Theme.Spacing.sm) {
            HStack(spacing: 6) {
                Image(systemName: "heart")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.action)
                Text(isChinese ? "一起长大 \(companionDays) 天" : "\(companionDays) days together")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(Theme.inkPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity)

            Rectangle()
                .fill(Theme.hairline)
                .frame(width: 1, height: 18)

            if isOwner && pet.birthday == nil {
                Button(action: onTapSetDate) {
                    rightDateLabel(dateText)
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.96))
                .frame(maxWidth: .infinity)
            } else {
                rightDateLabel(dateText)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Theme.tint, in: Capsule())
    }

    private func rightDateLabel(_ text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "calendar")
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(Theme.action)
            Text(text)
                .font(Theme.Typography.metaSemibold)
                .foregroundStyle(Theme.inkSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}

private struct PetStatsRow: View {
    let postsCount: Int
    let followingCount: Int
    let followersCount: Int
    let isChinese: Bool

    var body: some View {
        HStack(spacing: 0) {
            statColumn(count: postsCount, label: isChinese ? "动态" : "Posts")
            Rectangle()
                .fill(Theme.hairline)
                .frame(width: 0.8, height: 28)
            statColumn(count: followingCount, label: isChinese ? "关注" : "Following")
            Rectangle()
                .fill(Theme.hairline)
                .frame(width: 0.8, height: 28)
            statColumn(count: followersCount, label: isChinese ? "粉丝" : "Followers")
        }
        .padding(.vertical, 4)
    }

    private func statColumn(count: Int, label: String) -> some View {
        VStack(spacing: 4) {
            Text("\(count)")
                .font(.system(size: 19, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(Theme.inkPrimary)
            Text(label)
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.inkSecondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

private struct PetDisplayModeToggle: View {
    @Binding var displayMode: PetTimelineDisplayMode
    let isChinese: Bool
    let onSelect: (PetTimelineDisplayMode) -> Void

    var body: some View {
        HStack(spacing: 10) {
            togglePill(
                mode: .timeline,
                title: isChinese ? "成长时间线" : "Timeline"
            )
            togglePill(
                mode: .gallery,
                title: isChinese ? "全部动态" : "All Posts"
            )
        }
    }

    private func togglePill(mode: PetTimelineDisplayMode, title: String) -> some View {
        let isSelected = displayMode == mode
        return Button {
            onSelect(mode)
        } label: {
            Text(title)
                .font(Theme.Typography.label)
                .foregroundStyle(isSelected ? .white : Theme.inkPrimary)
                .lineLimit(1)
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

private struct PetGrowthAlbumEntryCard: View {
    let momentCount: Int
    let isChinese: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: "photo.stack.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Theme.action, in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(isChinese ? "成长电子相册" : "Growth Album")
                        .font(Theme.Typography.label)
                        .foregroundStyle(Theme.inkPrimary)
                    Text(
                        isChinese
                            ? "按月度与年度翻阅 · \(momentCount) 个瞬间"
                            : "Monthly & yearly keepsake · \(momentCount) moments"
                    )
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(1)
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.action)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(
                Theme.tint.opacity(0.65),
                in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
            )
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.98))
    }
}

private struct PetCareLogEntrySection: View {
    let canAccess: Bool
    let isChinese: Bool
    let onTap: () -> Void

    var body: some View {
        if canAccess {
            PetCareLogEntryCard(
                isChinese: isChinese,
                onTap: onTap
            )
        }
    }
}

private enum PetCareFamilyAccessResolver {
    static func resolve(
        invites: [FamilyMemberInviteDto],
        forPetId petId: UUID,
        memberAccountId: UUID
    ) -> PetCareFamilyAccessStatus {
        let matching = invites.filter { invite in
            let matchesPet = invite.petUUID == petId
                || invite.petId.caseInsensitiveCompare(petId.uuidString) == .orderedSame
            return matchesPet && invite.memberAccountUUID == memberAccountId
        }
        if matching.contains(where: { $0.status == .accepted }) {
            return .activeMember
        }
        if matching.contains(where: { $0.status == .pending }) {
            return .pendingInvite
        }
        if matching.contains(where: { $0.status == .revoked }) {
            return .revoked
        }
        return .none
    }
}

private struct PetCareFamilyAccessGateModifier: ViewModifier {
    let pet: Pet?
    let session: AppSession
    let repo: DataRepository
    @Binding var familyAccessStatus: PetCareFamilyAccessStatus
    @Binding var showPetCareLog: Bool

    private var canAccessCareLog: Bool {
        guard let pet else { return false }
        return PetCareEntryAccessEvaluator.canAccessCareLog(
            isLoggedIn: session.isLoggedIn,
            currentUserId: session.currentUserId,
            petOwnerId: pet.ownerId,
            familyAccess: familyAccessStatus
        )
    }

    private var accessTaskId: String {
        "\(session.currentUserId?.uuidString ?? "guest")-\(pet?.id.uuidString ?? "none")"
    }

    func body(content: Content) -> some View {
        content
            .navigationDestination(isPresented: $showPetCareLog) {
                if let pet, canAccessCareLog {
                    PetCareLogView(
                        pet: pet,
                        session: session,
                        repo: repo,
                        isPushedDetail: true
                    )
                }
            }
            .onChange(of: session.currentUserId) { _, _ in
                familyAccessStatus = .unknown
                showPetCareLog = false
            }
            .onChange(of: session.isLoggedIn) { _, isLoggedIn in
                if !isLoggedIn {
                    familyAccessStatus = .unknown
                    showPetCareLog = false
                }
            }
            .onChange(of: pet?.id) { _, _ in
                familyAccessStatus = .unknown
                showPetCareLog = false
            }
            .task(id: accessTaskId) {
                await resolveFamilyAccess()
            }
    }

    @MainActor
    private func resolveFamilyAccess() async {
        familyAccessStatus = .unknown

        guard session.isLoggedIn,
              let capturedAccountId = session.currentUserId,
              let targetPet = pet,
              capturedAccountId != targetPet.ownerId,
              let apiRepo = repo as? RemoteAPIRepository else {
            return
        }

        let capturedPetId = targetPet.id
        let capturedSessionGen = apiRepo.api.sessionGeneration

        do {
            try Task.checkCancellation()
            let response = try await apiRepo.fetchIncomingFamilyInvites()
            guard !Task.isCancelled,
                  session.isLoggedIn,
                  session.currentUserId == capturedAccountId,
                  pet?.id == capturedPetId,
                  apiRepo.api.sessionGeneration == capturedSessionGen else {
                return
            }
            familyAccessStatus = PetCareFamilyAccessResolver.resolve(
                invites: response.data,
                forPetId: capturedPetId,
                memberAccountId: capturedAccountId
            )
        } catch {
            guard session.isLoggedIn,
                  session.currentUserId == capturedAccountId,
                  pet?.id == capturedPetId,
                  apiRepo.api.sessionGeneration == capturedSessionGen else {
                return
            }
            if PetCareLogState.isAccessDeniedError(error) {
                familyAccessStatus = .revoked
                return
            }
            if PetCareErrorHelper.isCancellation(error) {
                return
            }
            familyAccessStatus = .none
        }
    }
}

private struct PetCareLogEntryCard: View {
    let isChinese: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: "heart.text.square.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.action)
                    .frame(width: 36, height: 36)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(isChinese ? "健康护理本" : "Health & Care Log")
                            .font(Theme.Typography.label)
                            .foregroundStyle(Theme.inkPrimary)
                        Text(isChinese ? "私密" : "Private")
                            .font(Theme.Typography.metaSemibold)
                            .foregroundStyle(Theme.action)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Theme.card, in: Capsule())
                    }
                    Text(
                        isChinese
                            ? "疫苗驱虫提醒 · 成长体重曲线"
                            : "Vaccine reminders · Weight growth curve"
                    )
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(1)
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.action)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(
                Theme.tint.opacity(0.45),
                in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
            )
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.98))
    }
}

private struct PetOwnerFilterBar: View {
    @Binding var filter: TimelineFilter
    let isChinese: Bool
    let onSelect: (TimelineFilter) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Spacing.sm) {
                filterPill(.all, title: isChinese ? "全部" : "All")
                filterPill(.publicOnly, title: isChinese ? "公开" : "Public")
                filterPill(.privateOnly, title: isChinese ? "仅自己" : "Private")
            }
        }
    }

    private func filterPill(_ item: TimelineFilter, title: String) -> some View {
        let isSelected = filter == item
        return Button {
            onSelect(item)
        } label: {
            Text(title)
                .font(Theme.Typography.metaSemibold)
                .foregroundStyle(isSelected ? Theme.action : Theme.inkSecondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(isSelected ? Theme.tint : Theme.pillUnselected, in: Capsule())
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.96))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Editorial Magazine Photo Grid (1 Wide 16:9 + 2 Side-by-Side 1:1)

private struct EditorialMagazinePhotoGrid: View {
    let posts: [Post]
    let isChinese: Bool
    let onSelectPost: (Post) -> Void

    @State private var prefetcher = ImagePrefetcher(pipeline: .shared)

    var body: some View {
        let groups = buildGroups(from: posts)

        LazyVStack(spacing: 10) {
            ForEach(Array(groups.enumerated()), id: \.element.id) { groupIndex, group in
                VStack(spacing: 10) {
                    EditorialPhotoTile(
                        post: group.lead,
                        aspectRatio: 16.0 / 9.0,
                        cornerRadius: 20,
                        imageRole: .feedCard,
                        isChinese: isChinese,
                        onTap: { onSelectPost(group.lead) }
                    )

                    if !group.pair.isEmpty {
                        HStack(spacing: 10) {
                            ForEach(group.pair, id: \.id) { post in
                                EditorialPhotoTile(
                                    post: post,
                                    aspectRatio: 1.0,
                                    cornerRadius: 18,
                                    imageRole: .gridTile,
                                    isChinese: isChinese,
                                    onTap: { onSelectPost(post) }
                                )
                            }

                            if group.pair.count == 1 {
                                Color.clear
                                    .aspectRatio(1.0, contentMode: .fit)
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                }
                .onAppear {
                    prefetchUpcoming(groups: groups, from: groupIndex)
                }
            }
        }
        .onDisappear {
            prefetcher.stopPrefetching()
        }
    }

    private func prefetchUpcoming(groups: [EditorialPhotoGroup], from groupIndex: Int) {
        let start = groupIndex + 1
        let end = min(groups.count, groupIndex + 4)
        guard start < end else { return }

        var requests: [ImageRequest] = []
        requests.reserveCapacity((end - start) * 3)
        for idx in start..<end {
            let group = groups[idx]
            if let request = prefetchRequest(for: group.lead, role: .feedCard) {
                requests.append(request)
            }
            for post in group.pair {
                if let request = prefetchRequest(for: post, role: .gridTile) {
                    requests.append(request)
                }
            }
        }

        if !requests.isEmpty {
            prefetcher.startPrefetching(with: requests)
        }
    }

    private func prefetchRequest(for post: Post, role: MettageImageRole) -> ImageRequest? {
        guard let first = post.mediaItems.first else { return nil }
        switch first.kind {
        case .localFile:
            return MettageImageRequestBuilder.request(for: first.value, role: role)
        case .remoteURL:
            let resolvedSource = MediaURLResolver.resolve(first.value)?.absoluteString ?? first.value
            return MettageImageRequestBuilder.request(for: resolvedSource, role: role)
        case .preset:
            return nil
        }
    }

    private func buildGroups(from posts: [Post]) -> [EditorialPhotoGroup] {
        var result: [EditorialPhotoGroup] = []
        var idx = 0
        while idx < posts.count {
            let lead = posts[idx]
            let pairStart = idx + 1
            let pairEnd = min(idx + 3, posts.count)
            let pair = pairStart < pairEnd ? Array(posts[pairStart..<pairEnd]) : []
            result.append(EditorialPhotoGroup(id: lead.id, lead: lead, pair: pair))
            idx += 3
        }
        return result
    }
}

private struct EditorialPhotoTile: View {
    let post: Post
    let aspectRatio: CGFloat
    let cornerRadius: CGFloat
    var imageRole: MettageImageRole = .gridTile
    let isChinese: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            ZStack(alignment: .topTrailing) {
                Color.clear
                    .aspectRatio(aspectRatio, contentMode: .fit)
                    .overlay(tileContent)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))

                if post.visibility == .private || post.mediaItems.count > 1 {
                    HStack(spacing: 5) {
                        if post.visibility == .private {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(6)
                                .background(.black.opacity(0.42), in: Circle())
                        }
                        if post.mediaItems.count > 1 {
                            Image(systemName: "square.on.square.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(6)
                                .background(.black.opacity(0.42), in: Circle())
                        }
                    }
                    .padding(8)
                }
            }
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.98))
        .accessibilityLabel(post.content.isEmpty ? (isChinese ? "查看动态详情" : "View Post") : post.content)
    }

    @ViewBuilder
    private var tileContent: some View {
        if let first = post.mediaItems.first {
            switch first.kind {
            case .localFile:
                MettageRemoteImage(
                    source: first.value,
                    role: imageRole,
                    contentMode: .fill
                ) {
                    Theme.surfaceMuted
                }
            case .remoteURL:
                let resolvedSource = MediaURLResolver.resolve(first.value)?.absoluteString ?? first.value
                MettageRemoteImage(
                    source: resolvedSource,
                    role: imageRole,
                    contentMode: .fill
                ) {
                    Theme.surfaceMuted
                }
            case .preset:
                if UIImage(named: first.value) != nil {
                    Image(first.value)
                        .resizable()
                        .scaledToFill()
                } else {
                    let theme = PresetPhotoTheme.find(first.value)
                    ZStack {
                        LinearGradient(
                            colors: theme.gradientHex.map { Color(hex: $0) },
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        Image(systemName: theme.symbol)
                            .font(.system(size: 32))
                            .foregroundStyle(.white.opacity(0.42))
                    }
                }
            }
        } else {
            ZStack(alignment: .bottomLeading) {
                Theme.tint
                Text(post.content)
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.inkPrimary)
                    .lineLimit(3)
                    .padding(14)
            }
        }
    }
}

// MARK: - Airy Borderless Vertical Olive Timeline

private struct PetTimelineSection: View {
    let monthGroups: [TimelineMonthGroup]
    let pet: Pet
    let isOwner: Bool
    let isChinese: Bool
    let onSelectPost: (Post) -> Void
    let onEditPost: (Post) -> Void
    let onUnlinkPost: (Post) -> Void
    let onDeletePost: (Post) -> Void

    var body: some View {
        LazyVStack(alignment: .leading, spacing: Theme.Spacing.lg) {
            ForEach(monthGroups) { group in
                LazyVStack(alignment: .leading, spacing: Theme.Spacing.base) {
                    HStack(spacing: Theme.Spacing.sm) {
                        Text(group.title)
                            .font(Theme.Typography.label)
                            .foregroundStyle(.white)
                        Text("· \(group.posts.count)")
                            .font(Theme.Typography.metaSemibold)
                            .monospacedDigit()
                            .foregroundStyle(.white.opacity(0.88))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Theme.hero, in: Capsule())

                    ForEach(group.posts, id: \.id) { post in
                        PetTimelineRow(
                            post: post,
                            isOwner: isOwner,
                            isChinese: isChinese,
                            onSelect: { onSelectPost(post) },
                            onEdit: { onEditPost(post) },
                            onUnlink: { onUnlinkPost(post) },
                            onDelete: { onDeletePost(post) }
                        )
                    }
                }
            }
        }
    }
}

private struct PetTimelineRow: View {
    let post: Post
    let isOwner: Bool
    let isChinese: Bool
    let onSelect: () -> Void
    let onEdit: () -> Void
    let onUnlink: () -> Void
    let onDelete: () -> Void

    var body: some View {
        let isPrivate = post.visibility == .private

        HStack(alignment: .top, spacing: Theme.Spacing.md) {
            // Vertical Olive Spine + Date Badge Node
            VStack(spacing: 6) {
                VStack(spacing: 0) {
                    Text(post.createdAt.timelineDayNumber())
                        .font(.system(size: 14, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.action)
                    Text(post.createdAt.timelineMonthShort(isChinese: isChinese))
                        .font(Theme.Typography.meta)
                        .foregroundStyle(Theme.inkSecondary)
                }
                .frame(width: 36, height: 36)
                .background(Theme.tint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                Rectangle()
                    .fill(Theme.hero.opacity(0.24))
                    .frame(width: 1.5)
                    .frame(maxHeight: .infinity)
            }
            .frame(width: 36)

            // Borderless Warm Card
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                HStack(spacing: Theme.Spacing.sm) {
                    Text(post.createdAt.timelineDateLabel(isChinese: isChinese))
                        .font(Theme.Typography.metaSemibold)
                        .foregroundStyle(Theme.inkSecondary)

                    if isPrivate {
                        Label(
                            post.visibility.shortLabel(isChinese: isChinese),
                            systemImage: "lock.fill"
                        )
                        .font(Theme.Typography.metaSemibold)
                        .foregroundStyle(Theme.action)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Theme.tint, in: Capsule())
                    }

                    Spacer()

                    if isOwner {
                        Menu {
                            Button(action: onEdit) {
                                Label(isChinese ? "编辑记录" : "Edit Post", systemImage: "pencil")
                            }

                            Button(role: .destructive, action: onUnlink) {
                                Label(isChinese ? "从此时间线移除" : "Remove from Timeline", systemImage: "link.badge.minus")
                            }

                            Button(role: .destructive, action: onDelete) {
                                Label(isChinese ? "删除记录" : "Delete", systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(Theme.inkSecondary)
                                .frame(width: 32, height: 28)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel(isChinese ? "更多操作" : "More Options")
                    }
                }

                if !post.mediaItems.isEmpty {
                    PetTimelineMediaGallery(
                        items: post.mediaItems,
                        isChinese: isChinese,
                        height: 196,
                        cornerRadius: Theme.Radius.md,
                        onTap: onSelect
                    )
                }

                if !post.content.isEmpty {
                    Button(action: onSelect) {
                        Text(post.content)
                            .font(Theme.Typography.body)
                            .foregroundStyle(Theme.inkPrimary)
                            .lineSpacing(4)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(Theme.Spacing.md)
            .mettageCardSurface(cornerRadius: Theme.Radius.md, fill: Theme.canvas)
            .padding(.bottom, Theme.Spacing.xs)
        }
    }
}

enum PetTimelineMediaGalleryHelper {
    static func clampedIndex(_ index: Int, itemCount: Int) -> Int {
        guard itemCount > 0 else { return 0 }
        return min(max(0, index), itemCount - 1)
    }
}

private struct PetTimelineMediaGallery: View {
    let items: [PostMediaItem]
    let isChinese: Bool
    let height: CGFloat
    let cornerRadius: CGFloat
    let onTap: () -> Void

    @State private var currentIndex: Int = 0

    private var safeCurrentIndex: Int {
        PetTimelineMediaGalleryHelper.clampedIndex(currentIndex, itemCount: items.count)
    }

    var body: some View {
        Group {
            if items.isEmpty {
                EmptyView()
            } else {
                Group {
                    if items.count == 1 {
                        mediaTile(items[0], role: .feedCard)
                            .frame(height: height)
                            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    } else {
                        ZStack(alignment: .topTrailing) {
                            TabView(selection: $currentIndex) {
                                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                    mediaTile(item, role: .gridTile)
                                        .tag(index)
                                }
                            }
                            .tabViewStyle(.page(indexDisplayMode: .automatic))
                            .frame(height: height)
                            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))

                            Text("\(safeCurrentIndex + 1)/\(items.count)")
                                .font(Theme.Typography.metaSemibold)
                                .monospacedDigit()
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(.black.opacity(0.45), in: Capsule())
                                .padding(12)
                        }
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    onTap()
                }
            }
        }
        .onChange(of: items.map(\.id)) { _, newIDs in
            let clamped = PetTimelineMediaGalleryHelper.clampedIndex(currentIndex, itemCount: newIDs.count)
            if currentIndex != clamped {
                currentIndex = clamped
            }
        }
    }

    @ViewBuilder
    private func mediaTile(_ item: PostMediaItem, role: MettageImageRole) -> some View {
        switch item.kind {
        case .localFile:
            Color.clear
                .overlay(
                    MettageRemoteImage(
                        source: item.value,
                        role: role,
                        contentMode: .fill,
                        placeholder: {
                            ZStack {
                                Theme.warmBackground
                                ProgressView()
                            }
                        },
                        failure: {
                            fallbackTile
                        }
                    )
                )
                .clipped()
        case .remoteURL:
            let resolvedSource = MediaURLResolver.resolve(item.value)?.absoluteString ?? item.value
            Color.clear
                .overlay(
                    MettageRemoteImage(
                        source: resolvedSource,
                        role: role,
                        contentMode: .fill,
                        placeholder: {
                            ZStack {
                                Theme.warmBackground
                                ProgressView()
                            }
                        },
                        failure: {
                            fallbackTile
                        }
                    )
                )
                .clipped()
        case .preset:
            if UIImage(named: item.value) != nil {
                Color.clear
                    .overlay(
                        Image(item.value)
                            .resizable()
                            .scaledToFill()
                    )
                    .clipped()
            } else {
                let theme = PresetPhotoTheme.find(item.value)
                ZStack(alignment: .bottomLeading) {
                    LinearGradient(
                        colors: theme.gradientHex.map { Color(hex: $0) },
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )

                    Circle()
                        .fill(.white.opacity(0.14))
                        .frame(width: 190, height: 190)
                        .offset(x: 110, y: -70)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)

                    Image(systemName: theme.symbol)
                        .font(.system(size: 88, weight: .regular))
                        .foregroundStyle(.white.opacity(0.24))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(24)

                    LinearGradient(
                        colors: [.clear, .black.opacity(0.28)],
                        startPoint: .center,
                        endPoint: .bottom
                    )

                    VStack(alignment: .leading, spacing: 6) {
                        Text(isChinese ? theme.titleZh : theme.titleEn)
                            .font(Theme.Typography.title)
                            .foregroundStyle(.white)
                        Text(isChinese ? theme.subtitleZh : theme.subtitleEn)
                            .font(Theme.Typography.labelMedium)
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    .padding(Theme.Spacing.base)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var fallbackTile: some View {
        ZStack {
            Theme.surfaceMuted
            Image(systemName: "photo")
                .font(.largeTitle)
                .foregroundStyle(Theme.inkTertiary)
        }
    }
}

private struct PetEmptyMomentsCard: View {
    let isOwner: Bool
    let isChinese: Bool
    let onRecordMoment: () -> Void

    var body: some View {
        VStack(spacing: Theme.Spacing.base) {
            Image(systemName: "book.pages")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(Theme.action.opacity(0.8))

            Text(isChinese ? "还没有成长记录" : "No memories yet")
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkSecondary)

            if isOwner {
                Button(action: onRecordMoment) {
                    Label(isChinese ? "记录新的瞬间" : "Record a Moment", systemImage: "plus")
                        .font(Theme.Typography.label)
                        .foregroundStyle(.white)
                        .padding(.horizontal, Theme.Spacing.lg)
                        .padding(.vertical, Theme.Spacing.md)
                        .background(Theme.action, in: Capsule())
                }
                .buttonStyle(ScaleButtonStyle())
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .background(Theme.canvas, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
    }
}

private struct PetTimelinePaginationFooter: View {
    let isLoading: Bool
    let isChinese: Bool
    let viewportSize: CGSize
    let coordinateSpaceName: String
    let onLoadMore: () async -> Void
    @State private var appearGate = PaginationAppearGate()

    var body: some View {
        HStack {
            Spacer()
            if isLoading {
                ProgressView()
                    .tint(Theme.action)
            } else {
                Button {
                    Task { await onLoadMore() }
                } label: {
                    Text(isChinese ? "加载更多" : "Load More")
                        .font(Theme.Typography.label)
                        .foregroundStyle(Theme.action)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 9)
                        .background(Theme.tint, in: Capsule())
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.96))
            }
            Spacer()
        }
        .padding(.vertical, Theme.Spacing.sm)
        .background {
            GeometryReader { proxy in
                let visible = PaginationAppearGate.isFooterVisible(
                    proxy.frame(in: .named(coordinateSpaceName)),
                    in: viewportSize
                )
                Color.clear
                    .onChange(of: visible, initial: true) { _, nowVisible in
                        loadMoreIfNeeded(visible: nowVisible)
                    }
                    .onChange(of: isLoading) { _, loading in
                        if !loading { loadMoreIfNeeded(visible: visible) }
                    }
            }
        }
        .onDisappear {
            _ = appearGate.setVisible(false)
        }
    }

    private func loadMoreIfNeeded(visible: Bool) {
        guard appearGate.shouldLoad(visible: visible, isLoading: isLoading) else { return }
        Task { await onLoadMore() }
    }
}

// MARK: - Today's Mood, Personality, Social Status & Tags

private struct PetMoodAndTraitsSection: View {
    let pet: Pet
    let session: AppSession
    let repo: DataRepository
    let isOwner: Bool
    let isChinese: Bool
    let onTapMood: () -> Void
    var onTapAIStickers: (() -> Void)? = nil
    var onTapAIInteractive: (() -> Void)? = nil
    var onSendKudo: ((PetMoodKudoKind) -> Void)? = nil

    private var trimmedMood: String {
        pet.todayMood.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedPersonality: String {
        pet.personality.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasExtraTraits: Bool {
        pet.socialStatus != nil || !pet.tags.isEmpty
    }

    var body: some View {
        let shouldShowMood = !trimmedMood.isEmpty || isOwner
        let shouldShowStudioMenu = isOwner && (onTapAIInteractive != nil || onTapAIStickers != nil)

        VStack(alignment: .leading, spacing: 10) {
            if shouldShowMood || shouldShowStudioMenu {
                moodAndStudioRow(showMood: shouldShowMood, showStudioMenu: shouldShowStudioMenu)
            }

            PetMoodKudosBar(
                petId: pet.id,
                session: session,
                repo: repo,
                species: pet.species,
                compact: false,
                onSendKudo: onSendKudo
            )

            if hasExtraTraits {
                PetChipFlowLayout(spacing: 6, lineSpacing: 6) {
                    if let status = pet.socialStatus {
                        HStack(spacing: 4) {
                            Image(systemName: status.symbolName)
                                .font(.system(size: 13, weight: .semibold))
                            Text(status.shortLabel(isChinese: isChinese))
                                .font(Theme.Typography.metaSemibold)
                                .lineLimit(1)
                        }
                        .foregroundStyle(Theme.action)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4.5)
                        .background(Theme.tint.opacity(0.75), in: Capsule())
                    }

                    ForEach(pet.tags, id: \.self) { tag in
                        Text("#\(tag)")
                            .font(Theme.Typography.meta)
                            .foregroundStyle(Theme.inkSecondary)
                            .lineLimit(1)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4.5)
                            .background(Theme.canvas, in: Capsule())
                            .overlay(
                                Capsule()
                                    .stroke(Theme.hairline, lineWidth: 0.8)
                            )
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func moodAndStudioRow(showMood: Bool, showStudioMenu: Bool) -> some View {
        let labelText = trimmedMood.isEmpty
            ? session.t(
                zh: "设置今日心情",
                en: "Set Today's Mood",
                ja: "今日のきぶん",
                ko: "오늘의 기분 설정"
            )
            : trimmedMood

        HStack(alignment: .center, spacing: 8) {
            if showMood {
                if let stickers = pet.aiMoodStickers,
                   let stickerURL = MediaURLResolver.resolve(stickers.urlString(forMood: pet.todayMood))
                       ?? URL(string: stickers.urlString(forMood: pet.todayMood)) {
                    Button {
                        onTapAIStickers?()
                    } label: {
                        MettageRemoteImage(
                            url: stickerURL,
                            role: .thumbnail,
                            contentMode: .fit
                        ) {
                            Theme.tint
                        }
                        .frame(width: 34, height: 34)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(Theme.hero.opacity(0.22), lineWidth: 1)
                        )
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.94))
                    .disabled(onTapAIStickers == nil)
                    .accessibilityLabel(
                        session.t(
                            zh: "AI 心情贴纸",
                            en: "AI Mood Sticker",
                            ja: "AI きぶんスタンプ",
                            ko: "AI 기분 스티커"
                        )
                    )
                }

                if isOwner {
                    Button(action: onTapMood) {
                        HStack(spacing: 5) {
                            if trimmedMood.isEmpty {
                                Image(systemName: "sun.max.fill")
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            Text(labelText)
                                .font(Theme.Typography.metaSemibold)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                            Image(systemName: "pencil")
                                .font(.system(size: 13, weight: .semibold))
                                .opacity(0.7)
                        }
                        .foregroundStyle(Theme.action)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(Theme.tint.opacity(0.72), in: Capsule())
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.96))
                    .accessibilityLabel(isChinese ? "设置今日心情：\(labelText)" : "Set today's mood: \(labelText)")
                } else if !trimmedMood.isEmpty {
                    Text(labelText)
                        .font(Theme.Typography.metaSemibold)
                        .foregroundStyle(Theme.action)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(Theme.tint.opacity(0.72), in: Capsule())
                }
            }

            Spacer(minLength: 6)

            if showStudioMenu {
                Menu {
                    if let onTapAIInteractive {
                        Button(action: onTapAIInteractive) {
                            Label(
                                pet.hasCompleteAIInteractiveVideos
                                    ? session.t(
                                        zh: "更换 3D 卡通互动宠",
                                        en: "Change 3D Cartoon Pet",
                                        ja: "3D アニメペット変更",
                                        ko: "3D 카툰 펫 변경"
                                    )
                                    : session.t(
                                        zh: "生成 3D 卡通互动宠",
                                        en: "Create 3D Cartoon Pet",
                                        ja: "3D アニメペット作成",
                                        ko: "3D 카툰 펫 만들기"
                                    ),
                                systemImage: "pawprint.circle"
                            )
                        }
                    }

                    if let onTapAIStickers {
                        Button(action: onTapAIStickers) {
                            Label(
                                session.t(
                                    zh: "AI 心情贴纸",
                                    en: "AI Mood Stickers",
                                    ja: "AI スタンプ",
                                    ko: "AI 기분 스티커"
                                ),
                                systemImage: "sparkles"
                            )
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 13, weight: .medium))
                        Text(
                            session.t(
                                zh: "装扮",
                                en: "Studio",
                                ja: "カスタム",
                                ko: "꾸미기"
                            )
                        )
                        .font(Theme.Typography.meta)
                        .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 13, weight: .semibold))
                            .opacity(0.65)
                    }
                    .foregroundStyle(Theme.inkSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Theme.canvas, in: Capsule())
                    .overlay(
                        Capsule()
                            .stroke(Theme.hairline, lineWidth: 0.8)
                    )
                }
                .accessibilityLabel(
                    session.t(
                        zh: "实拍宠与 AI 贴纸设置",
                        en: "Photoreal pet and AI stickers",
                        ja: "実写ペットとAIスタンプ設定",
                        ko: "실사 펫 및 AI 스티커 설정"
                    )
                )
            }
        }
    }
}

private struct PetMoodPickerSheet: View {
    let pet: Pet
    let session: AppSession
    let repo: DataRepository

    @Environment(\.dismiss) private var dismiss
    @State private var moodText: String
    @State private var isSaving: Bool = false
    @State private var errorMessage: String? = nil

    init(pet: Pet, session: AppSession, repo: DataRepository) {
        self.pet = pet
        self.session = session
        self.repo = repo
        _moodText = State(initialValue: pet.todayMood)
    }

    var body: some View {
        let presets = PetProfilePresets.moods(isChinese: session.isChinese)

        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                        HStack(spacing: Theme.Spacing.sm) {
                            PetAvatarView(pet: pet, size: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(session.t("\(pet.nickname) 今日心情", "\(pet.nickname)'s Mood Today"))
                                    .font(Theme.Typography.title)
                                    .foregroundStyle(Theme.inkPrimary)
                                Text(session.t("选一个心情状态，让大家看到它的今天", "Pick a mood so friends can see how they're feeling"))
                                    .font(Theme.Typography.meta)
                                    .foregroundStyle(Theme.inkSecondary)
                            }
                        }

                        PetChipFlowLayout(spacing: 8, lineSpacing: 8) {
                            ForEach(presets, id: \.self) { preset in
                                let isSelected = moodText.trimmingCharacters(in: .whitespacesAndNewlines) == preset
                                Button {
                                    session.hapticSelectionCount &+= 1
                                    errorMessage = nil
                                    moodText = isSelected ? "" : preset
                                } label: {
                                    Text(preset)
                                        .font(Theme.Typography.metaSemibold)
                                        .foregroundStyle(isSelected ? .white : Theme.inkPrimary)
                                        .padding(.horizontal, 13)
                                        .padding(.vertical, 9)
                                        .background(isSelected ? Theme.action : Theme.surfaceMuted, in: Capsule())
                                }
                                .buttonStyle(ScaleButtonStyle(scale: 0.96))
                                .disabled(isSaving)
                                .accessibilityAddTraits(isSelected ? .isSelected : [])
                            }
                        }

                        TextField(
                            session.t("自定义今日心情（最多 24 字）", "Custom mood (up to 24 chars)"),
                            text: $moodText
                        )
                        .font(Theme.Typography.body)
                        .foregroundStyle(Theme.inkPrimary)
                        .padding(.horizontal, Theme.Spacing.base)
                        .padding(.vertical, 12)
                        .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
                        .disabled(isSaving)
                        .onChange(of: moodText) { _, _ in
                            errorMessage = nil
                        }
                    }
                    .padding(Theme.Spacing.base)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                    .mettageCardShadow()

                    if let errorMessage {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.accentHeart)
                            Text(errorMessage)
                                .font(Theme.Typography.meta)
                                .foregroundStyle(Theme.accentHeart)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Theme.Spacing.base)
                        .padding(.vertical, 10)
                        .background(
                            Theme.accentHeart.opacity(0.1),
                            in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
                        )
                    }

                    Button {
                        saveMood(String(moodText.trimmingCharacters(in: .whitespacesAndNewlines).prefix(24)))
                    } label: {
                        HStack(spacing: 8) {
                            if isSaving {
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(.white)
                            }
                            Text(
                                isSaving
                                    ? session.t("保存中…", "Saving…")
                                    : session.t("保存今日心情", "Save Today's Mood")
                            )
                            .font(.system(size: 16, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(isSaving ? Theme.action.opacity(0.65) : Theme.action, in: Capsule())
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.98))
                    .disabled(isSaving)

                    if !pet.todayMood.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button {
                            saveMood("")
                        } label: {
                            Text(session.t("清空今日心情", "Clear Mood"))
                                .font(Theme.Typography.label)
                                .foregroundStyle(Theme.inkSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.plain)
                        .disabled(isSaving)
                        .opacity(isSaving ? 0.5 : 1)
                    }
                }
                .padding(Theme.Spacing.base)
            }
            .background(Theme.canvas)
            .navigationTitle(session.t("今日心情", "Today's Mood"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(session.t("取消", "Cancel")) {
                        dismiss()
                    }
                    .foregroundStyle(Theme.inkSecondary)
                    .disabled(isSaving)
                }
            }
        }
        .interactiveDismissDisabled(isSaving)
        .presentationDetents([.large])
        .environment(\.colorScheme, .light)
        .preferredColorScheme(.light)
    }

    private func saveMood(_ trimmedMood: String) {
        guard !isSaving else { return }
        errorMessage = nil

        if let remote = repo as? RemoteDataRepository {
            isSaving = true
            let targetPet = pet
            let targetSession = session
            Task { @MainActor in
                defer { isSaving = false }
                do {
                    try await remote.updatePetMoodRemotely(targetPet, mood: trimmedMood)
                    targetSession.hapticSuccessCount &+= 1
                    dismiss()
                } catch {
                    let message = (error as? APIError)?.errorDescription ?? error.localizedDescription
                    let displayMessage = targetSession.t(
                        "心情更新失败：\(message)",
                        "Mood update failed: \(message)"
                    )
                    errorMessage = displayMessage
                    targetSession.showToast(
                        icon: "wifi.exclamationmark",
                        text: displayMessage,
                        tint: Theme.accentHeart
                    )
                }
            }
        } else {
            repo.updatePet(
                pet,
                nickname: pet.nickname,
                species: pet.species,
                breed: pet.breed,
                gender: pet.gender,
                birthday: pet.birthday,
                bio: pet.bio,
                avatarColorHex: pet.avatarColorHex,
                avatarPhotoFilename: pet.avatarPhotoFilename,
                avatarUrl: pet.avatarUrl,
                tags: pet.tags,
                personality: pet.personality,
                socialStatus: pet.socialStatus,
                todayMood: trimmedMood
            )
            session.hapticSuccessCount &+= 1
            session.notifyPetsChanged()
            dismiss()
        }
    }
}

// MARK: - Pure Data Helpers

private enum PetProfileHelpers {
    private static let monthTitleZhFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年 M月"
        return formatter
    }()

    private static let monthTitleEnFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateFormat = "MMM yyyy"
        return formatter
    }()

    private static let monthKeyFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM"
        return formatter
    }()

    static func filteredPosts(_ posts: [Post], filter: TimelineFilter, isOwner: Bool) -> [Post] {
        guard isOwner else { return posts }
        switch filter {
        case .all:
            return posts
        case .publicOnly:
            return posts.filter { $0.visibility == .public }
        case .privateOnly:
            return posts.filter { $0.visibility == .private }
        }
    }

    static func groupByMonth(_ posts: [Post], isChinese: Bool) -> [TimelineMonthGroup] {
        let formatter = isChinese ? monthTitleZhFormatter : monthTitleEnFormatter
        let keyFormatter = monthKeyFormatter

        var grouped: [String: (title: String, posts: [Post])] = [:]
        var orderedKeys: [String] = []
        for post in posts {
            let key = keyFormatter.string(from: post.createdAt)
            if grouped[key] == nil {
                orderedKeys.append(key)
                grouped[key] = (formatter.string(from: post.createdAt), [post])
            } else {
                grouped[key]?.posts.append(post)
            }
        }
        return orderedKeys.compactMap { key in
            guard let item = grouped[key] else { return nil }
            return TimelineMonthGroup(id: key, title: item.title, posts: item.posts)
        }
    }
}
