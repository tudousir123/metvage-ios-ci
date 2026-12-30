import SwiftUI
import SwiftData

@main
struct MettageApp: App {
    let container: ModelContainer
    @State private var session: AppSession
    private let apiClient = APIClient()
    private let mediaTokenStore = MediaAuthTokenStore.shared
    private let offlineDemoMode: Bool
    @State private var repo: DataRepository

    init() {
        let schema = Schema([
            UserAccount.self,
            Pet.self,
            Post.self,
            Comment.self,
            FollowRelation.self,
            LikeRelation.self
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            container = try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("Failed to initialize Mettage SwiftData container: \(error)")
        }

        let demoMode = UserDefaults.standard.bool(forKey: AppConfig.offlineDemoModeKey)
        offlineDemoMode = demoMode
        if demoMode {
            SeedDataService.seedIfNeeded(context: container.mainContext)
        }

        let keychain = KeychainStore()
        let tokenStore = mediaTokenStore
        tokenStore.setToken(keychain.readString(forKey: KeychainStore.Key.token))
        MediaCacheInvalidationPolicy.shared.bootstrap(
            userId: keychain.readString(forKey: KeychainStore.Key.userId)
        )

        AuthorizedImagePipeline.installShared(apiBaseURL: AppConfig.apiBaseURL, tokenStore: tokenStore)
        apiClient.onTokenChanged = { newToken in
            tokenStore.setToken(newToken)
        }

        let launchSession = AppSession()
        let initialRepo: DataRepository
        switch MettageLaunchRepository.kind(offlineDemoMode: offlineDemoMode) {
        case .localDemo:
            initialRepo = LocalSwiftDataRepository(context: container.mainContext)
        case .remote:
            initialRepo = RemoteAPIRepository(
                context: container.mainContext,
                api: apiClient,
                session: launchSession
            )
            launchSession.mediaUploader = OSSMediaUploader(api: apiClient)
        }
        _session = State(initialValue: launchSession)
        _repo = State(initialValue: initialRepo)
    }

    var body: some Scene {
        WindowGroup {
            MainTabView(
                session: session,
                repo: repo,
                modelContext: container.mainContext
            )
            .task {
                if !offlineDemoMode, repo is RemoteDataRepository {
                    await session.bootstrapRemote(api: apiClient, repo: repo)
                }
            }
            .modelContainer(container)
        }
    }
}
