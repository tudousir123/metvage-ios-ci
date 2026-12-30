import SwiftUI
import SwiftData
import PopupView

enum AppTab: Int, Hashable {
    case feed = 0
    case discover = 1
    case map = 2
    case profile = 3

    static func fromLaunchArgument(_ raw: String) -> AppTab? {
        switch raw.lowercased() {
        case "feed", "home":
            return .feed
        case "discover", "explore":
            return .discover
        case "map":
            return .map
        case "profile", "me", "pets", "timeline":
            return .profile
        default:
            return nil
        }
    }
}

struct MainTabView: View {
    let session: AppSession
    let repo: DataRepository
    let modelContext: ModelContext

    @State private var selectedTab: AppTab
    @State private var mountedTabs: Set<AppTab>
    @State private var walkManager = WalkSessionManager()
    @State private var showDebugAccountSheet: Bool = false
    @State private var showDebugPostDetailSheet: Bool = false

    init(session: AppSession, repo: DataRepository, modelContext: ModelContext) {
        self.session = session
        self.repo = repo
        self.modelContext = modelContext
        // One-time initial seed from launch arguments for automated screenshot verification
        let initialTab = Self.tabFromProcessArguments() ?? .feed
        _selectedTab = State(initialValue: initialTab)
        _mountedTabs = State(initialValue: [initialTab])
    }

    var body: some View {
        ZStack {
            if mountedTabs.contains(.feed) {
                FeedView(session: session, repo: repo)
                    .environment(\.colorScheme, .light)
                    .opacity(selectedTab == .feed ? 1 : 0)
                    .allowsHitTesting(selectedTab == .feed)
                    .accessibilityHidden(selectedTab != .feed)
                    .environment(\.isTabActive, selectedTab == .feed)
                    .zIndex(selectedTab == .feed ? 1 : 0)
            }
            if mountedTabs.contains(.discover) {
                DiscoverView(session: session, repo: repo)
                    .opacity(selectedTab == .discover ? 1 : 0)
                    .allowsHitTesting(selectedTab == .discover)
                    .accessibilityHidden(selectedTab != .discover)
                    .environment(\.isTabActive, selectedTab == .discover)
                    .zIndex(selectedTab == .discover ? 1 : 0)
            }
            if mountedTabs.contains(.map) {
                ExploreMapView(session: session, repo: repo)
                    .opacity(selectedTab == .map ? 1 : 0)
                    .allowsHitTesting(selectedTab == .map)
                    .accessibilityHidden(selectedTab != .map)
                    .environment(\.isTabActive, selectedTab == .map)
                    .zIndex(selectedTab == .map ? 1 : 0)
            }
            if mountedTabs.contains(.profile) {
                PetsTimelineTabView(session: session, repo: repo)
                    .opacity(selectedTab == .profile ? 1 : 0)
                    .allowsHitTesting(selectedTab == .profile)
                    .accessibilityHidden(selectedTab != .profile)
                    .environment(\.isTabActive, selectedTab == .profile)
                    .zIndex(selectedTab == .profile ? 1 : 0)
            }
        }
        .environment(walkManager)
        .preferredColorScheme(selectedTab == .feed ? .dark : .light)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !session.isTabBarHidden {
                MainTabBarView(
                    selectedTab: $selectedTab,
                    session: session,
                    onSelectTab: { tab in
                        guard selectedTab != tab else { return }
                        session.hapticSelectionCount &+= 1
                        withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
                            selectedTab = tab
                        }
                    },
                    onTapCompose: {
                        session.hapticSelectionCount &+= 1
                        session.requirePetIdentity(in: repo) {
                            session.showComposerSheet = true
                        }
                    }
                )
                .environment(\.colorScheme, .light)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.30, dampingFraction: 0.86), value: session.isTabBarHidden)
        .tint(Theme.action)
        .onChange(of: selectedTab) { _, newTab in
            mountedTabs.insert(newTab)
        }
        .onChange(of: session.requestedTab) { _, target in
            guard let target else { return }
            mountedTabs.insert(target)
            withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
                selectedTab = target
            }
            session.requestedTab = nil
        }
        .onAppear {
            handleOnAppear()
        }
        .background {
            MainTabSheetsHostView(
                session: session,
                repo: repo,
                modelContext: modelContext,
                showDebugAccountSheet: $showDebugAccountSheet,
                showDebugPostDetailSheet: $showDebugPostDetailSheet
            )
        }
        .overlay {
            MainTabToastHostView(session: session)
        }
    }

    private func handleOnAppear() {
        if let argTab = Self.tabFromProcessArguments(), argTab != selectedTab {
            mountedTabs.insert(argTab)
            selectedTab = argTab
        }
        #if DEBUG
        let launchArgs = ProcessInfo.processInfo.arguments
        if launchArgs.contains("-mettageOfflineDemoSignIn"),
           !session.isLoggedIn {
            let accounts = (try? modelContext.fetch(FetchDescriptor<UserAccount>())) ?? []
            if let demoAccount = accounts.first(where: { $0.emailOrPhone == "xiaoman@mettage.app" }) ?? accounts.first {
                session.signIn(account: demoAccount, repo: repo)
            }
        }
        if launchArgs.contains("-mettageOpenLogin") {
            session.showLoginSheet = true
        }
        if launchArgs.contains("-mettageOpenAccount") {
            showDebugAccountSheet = true
        }
        if launchArgs.contains("-mettageOpenQuickPet") {
            session.showQuickPetSheet = true
        }
        if launchArgs.contains("-mettageOpenComposerLocation") {
            session.showComposerSheet = true
        }
        if launchArgs.contains("-mettageOpenFirstPostDetail") {
            showDebugPostDetailSheet = true
        }
        if launchArgs.contains("-mettageDemoLogin"),
           !session.isLoggedIn,
           let demoEmail = ProcessInfo.processInfo.environment["METTAGE_DEMO_EMAIL"],
           let demoPassword = ProcessInfo.processInfo.environment["METTAGE_DEMO_PASSWORD"],
           !demoEmail.isEmpty, !demoPassword.isEmpty,
           let remote = repo as? RemoteDataRepository {
            Task {
                if let account = try? await remote.signInRemotely(email: demoEmail, password: demoPassword) {
                    await remote.refreshAll(activePetId: nil)
                    session.signIn(account: account, repo: repo)
                }
            }
        }
        #endif
    }

    private static func tabFromProcessArguments() -> AppTab? {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-mettageTab"),
              args.indices.contains(index + 1) else {
            return nil
        }
        return AppTab.fromLaunchArgument(args[index + 1])
    }
}

/// Isolated sheet presenter so sheet state mutations do not re-evaluate `MainTabView.body`.
private struct MainTabSheetsHostView: View {
    let session: AppSession
    let repo: DataRepository
    let modelContext: ModelContext
    @Binding var showDebugAccountSheet: Bool
    @Binding var showDebugPostDetailSheet: Bool

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .sheet(isPresented: $showDebugAccountSheet) {
                AccountView(session: session, repo: repo, modelContext: modelContext, isPushed: false)
                    .environment(\.colorScheme, .light)
                    .preferredColorScheme(.light)
            }
            .sheet(isPresented: $showDebugPostDetailSheet) {
                let _ = session.postsVersion
                NavigationStack {
                    if let firstPost = repo.fetchPublicPosts().first {
                        PostDetailView(post: firstPost, session: session, repo: repo) { _ in }
                    } else {
                        ProgressView()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Theme.canvas)
                    }
                }
                .environment(\.colorScheme, .light)
                .preferredColorScheme(.light)
            }
            .sheet(isPresented: Binding(
                get: { session.showLoginSheet },
                set: { session.showLoginSheet = $0 }
            )) {
                LoginSheetView(session: session, repo: repo)
                    .environment(\.colorScheme, .light)
                    .preferredColorScheme(.light)
            }
            .sheet(isPresented: Binding(
                get: { session.showQuickPetSheet },
                set: { session.showQuickPetSheet = $0 }
            )) {
                QuickPetCreateSheet(session: session, repo: repo)
                    .environment(\.colorScheme, .light)
                    .preferredColorScheme(.light)
            }
            .sheet(isPresented: Binding(
                get: { session.showComposerSheet },
                set: { session.showComposerSheet = $0 }
            )) {
                ComposerView(session: session, repo: repo)
                    .environment(\.colorScheme, .light)
                    .preferredColorScheme(.light)
            }
    }
}

/// Isolated toast host so `session.toast` updates do not re-evaluate `MainTabView.body`.
private struct MainTabToastHostView: View {
    let session: AppSession

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .popup(item: Binding(
                get: { session.toast },
                set: { session.toast = $0 }
            )) { toast in
                ToastPillView(message: toast)
            } customize: {
                $0
                    .type(.floater(verticalPadding: 8, horizontalPadding: 16, useSafeAreaInset: true))
                    .position(.top)
                    .animation(.spring(response: 0.36, dampingFraction: 0.78))
                    .autohideIn(2.2)
                    .dragToDismiss(true)
            }
    }
}

/// Symmetric 5-slot warm cream docked bar with a centered Xiaohongshu-style olive compose button.
private struct MainTabBarView: View {
    @Binding var selectedTab: AppTab
    let session: AppSession
    let onSelectTab: (AppTab) -> Void
    let onTapCompose: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            tabButton(
                tab: .feed,
                activeIcon: "house.fill",
                inactiveIcon: "house",
                title: session.t(zh: "首页", en: "Home", ja: "ホーム", ko: "홈")
            )

            tabButton(
                tab: .discover,
                activeIcon: "safari.fill",
                inactiveIcon: "safari",
                title: session.t(zh: "探索", en: "Explore", ja: "探索", ko: "탐색")
            )

            composeButton

            tabButton(
                tab: .map,
                activeIcon: "map.fill",
                inactiveIcon: "map",
                title: session.t(zh: "地图", en: "Map", ja: "マップ", ko: "지도")
            )

            tabButton(
                tab: .profile,
                activeIcon: "person.fill",
                inactiveIcon: "person",
                title: session.t(zh: "我的", en: "Me", ja: "マイ", ko: "마이")
            )
        }
        .padding(.top, 10)
        .padding(.bottom, 6)
        .padding(.horizontal, Theme.Spacing.sm)
        .background(
            Theme.card
                .shadow(color: Color.black.opacity(0.045), radius: 12, x: 0, y: -4)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    private var composeButton: some View {
        Button(action: onTapCompose) {
            Image(systemName: "plus")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 46, height: 34)
                .background(
                    Theme.action,
                    in: RoundedRectangle(cornerRadius: 11.5, style: .continuous)
                )
                .shadow(color: Theme.action.opacity(0.28), radius: 8, x: 0, y: 3)
                .frame(maxWidth: .infinity, minHeight: 46)
                .contentShape(Rectangle())
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.92))
        .accessibilityLabel(session.t(zh: "发布动态", en: "New post", ja: "投稿を作成", ko: "새 게시물"))
    }

    private func tabButton(
        tab: AppTab,
        activeIcon: String,
        inactiveIcon: String,
        title: String
    ) -> some View {
        let isSelected = selectedTab == tab
        return Button {
            onSelectTab(tab)
        } label: {
            VStack(spacing: 4) {
                Image(systemName: isSelected ? activeIcon : inactiveIcon)
                    .font(.system(size: 21, weight: isSelected ? .semibold : .regular))
                    .frame(height: 24)
                Text(title)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(isSelected ? Theme.action : Theme.inkSecondary)
            .frame(maxWidth: .infinity, minHeight: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.95))
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
