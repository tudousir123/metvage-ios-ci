import SwiftUI
import Observation
#if canImport(UIKit)
import UIKit
#endif

@MainActor
enum Haptics {
    #if canImport(UIKit)
    private static let selectionGenerator = UISelectionFeedbackGenerator()
    private static let notificationGenerator = UINotificationFeedbackGenerator()
    #endif

    static func selection() {
        #if canImport(UIKit)
        selectionGenerator.selectionChanged()
        #endif
    }

    static func success() {
        #if canImport(UIKit)
        notificationGenerator.notificationOccurred(.success)
        #endif
    }
}

private struct TabActiveEnvironmentKey: EnvironmentKey {
    static let defaultValue: Bool = true
}

extension EnvironmentValues {
    var isTabActive: Bool {
        get { self[TabActiveEnvironmentKey.self] }
        set { self[TabActiveEnvironmentKey.self] = newValue }
    }
}

struct MapFocusTarget: Equatable {
    let latitude: Double
    let longitude: Double
    let title: String
    let destination: String?
    let distanceKm: Double?
    let routePoints: [WalkRoutePointDto]

    init(
        latitude: Double,
        longitude: Double,
        title: String,
        destination: String? = nil,
        distanceKm: Double? = nil,
        routePoints: [WalkRoutePointDto] = []
    ) {
        self.latitude = latitude
        self.longitude = longitude
        self.title = title
        self.destination = destination
        self.distanceKm = distanceKm
        self.routePoints = routePoints
    }
}

struct ToastMessage: Equatable, Identifiable {
    let id = UUID()
    let icon: String
    let text: String
    let tint: Color

    static func == (lhs: ToastMessage, rhs: ToastMessage) -> Bool {
        lhs.id == rhs.id
    }
}

@MainActor
@Observable
final class AppSession {
    private static let languageDefaultsKey = "mettage.appLanguage"

    var currentUserId: UUID? {
        didSet {
            if oldValue != currentUserId {
                roleRevision &+= 1
                if currentUserRoleAccountId != currentUserId {
                    currentUserRoleId = nil
                    currentUserRoleAccountId = nil
                }
                if let newUserId = currentUserId,
                   let pending = pendingAuthenticatedRole,
                   pending.accountId == newUserId {
                    currentUserRoleId = pending.roleId
                    currentUserRoleAccountId = newUserId
                }
                pendingAuthenticatedRole = nil
            }
        }
    }
    private(set) var currentUserRoleId: Int? = nil
    private(set) var currentUserRoleAccountId: UUID? = nil
    private(set) var roleRevision: Int = 0
    @ObservationIgnored
    private var pendingAuthenticatedRole: (accountId: UUID, roleId: Int?)? = nil
    var activePetId: UUID?
    var language: AppLanguage = .zhHans {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: Self.languageDefaultsKey)
        }
    }

    init() {
        if let savedRaw = UserDefaults.standard.string(forKey: Self.languageDefaultsKey),
           let savedLang = AppLanguage(rawValue: savedRaw) ?? AppLanguage.fromCode(savedRaw) {
            self.language = savedLang
        }
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let idx = args.firstIndex(of: "-mettageLang"), idx + 1 < args.count,
           let overrideLang = AppLanguage.fromCode(args[idx + 1]) {
            self.language = overrideLang
        }
        #endif
    }

    /// Uploader used by the composer & avatar picker; the composition root swaps
    /// in `OSSMediaUploader` when the app runs against the real backend.
    var mediaUploader: MediaUploader = LocalMediaUploader()

    /// Drives the login sheet spinner during remote sign-in.
    var isAuthenticating: Bool = false

    /// Incremented whenever underlying SwiftData mutates so views refresh cleanly.
    var dataVersion: Int = 0
    /// Domain-specific version counters for targeted view invalidation.
    var postsVersion: Int = 0
    var petsVersion: Int = 0
    var likesVersion: Int = 0
    var dailyTasksVersion: Int = 0

    /// Global sheet triggers for auth & quick pet onboarding gates.
    var showLoginSheet: Bool = false
    var showQuickPetSheet: Bool = false
    var showComposerSheet: Bool = false

    /// Global floating toast (rendered by exyte/PopupView in MainTabView)
    var toast: ToastMessage?

    /// Cross-tab navigation triggers (e.g. "Follow along to walk" from TravelGuideDetailView)
    var pendingMapFocusTarget: MapFocusTarget? = nil
    var requestedTab: AppTab? = nil

    /// Tracks pushed detail views so the floating tab bar smoothly hides on secondary screens.
    var detailPushDepth: Int = 0
    var isGuestBannerDismissed: Bool = false

    /// Imperative haptic triggers (non-observable so tapping never invalidates views).
    @ObservationIgnored
    private var _hapticSelectionCount: Int = 0

    @ObservationIgnored
    var hapticSelectionCount: Int {
        get { _hapticSelectionCount }
        set {
            _hapticSelectionCount = newValue
            Haptics.selection()
        }
    }

    @ObservationIgnored
    private var _hapticSuccessCount: Int = 0

    @ObservationIgnored
    var hapticSuccessCount: Int {
        get { _hapticSuccessCount }
        set {
            _hapticSuccessCount = newValue
            Haptics.success()
        }
    }

    var isTabBarHidden: Bool {
        detailPushDepth > 0
    }

    func pushDetail() {
        detailPushDepth += 1
    }

    func popDetail() {
        detailPushDepth = max(0, detailPushDepth - 1)
    }

    private var pendingActionAfterAuth: (() -> Void)?
    private var pendingRequiresPet: Bool = false

    var isLoggedIn: Bool {
        currentUserId != nil
    }

    var isCurrentUserAdmin: Bool {
        guard let currentUserId else { return false }
        return currentUserRoleAccountId == currentUserId && currentUserRoleId == 1
    }

    /// Updates the active account's role strictly when `accountId` matches `currentUserId`
    /// and (when supplied) `expectedRoleRevision` still equals `roleRevision`.
    @discardableResult
    func updateCurrentUserRole(
        roleId: Int?,
        forAccountId accountId: UUID,
        expectedRoleRevision: Int? = nil
    ) -> Bool {
        if let expectedRoleRevision, expectedRoleRevision != roleRevision {
            return false
        }
        guard currentUserId == accountId else {
            return false
        }
        currentUserRoleId = roleId
        currentUserRoleAccountId = accountId
        pendingAuthenticatedRole = nil
        return true
    }

    /// Stages a role returned by an auth response for `accountId` without mutating a
    /// different currently active account. Takes effect atomically when `currentUserId`
    /// transitions to `accountId` (or immediately if `currentUserId` is already `accountId`).
    func stageAuthenticatedRole(roleId: Int?, forAccountId accountId: UUID) {
        if currentUserId == accountId {
            currentUserRoleId = roleId
            currentUserRoleAccountId = accountId
            pendingAuthenticatedRole = nil
        } else {
            pendingAuthenticatedRole = (accountId: accountId, roleId: roleId)
        }
    }

    func clearCurrentUserRole() {
        roleRevision &+= 1
        currentUserRoleId = nil
        currentUserRoleAccountId = nil
        pendingAuthenticatedRole = nil
    }

    var isChinese: Bool {
        language.isChinese
    }

    func setLanguage(_ newLanguage: AppLanguage) {
        language = newLanguage
        UserDefaults.standard.set(newLanguage.rawValue, forKey: Self.languageDefaultsKey)
    }

    func t(_ zh: String, _ en: String) -> String {
        isChinese ? zh : en
    }

    func t(zh: String, en: String, ja: String, ko: String) -> String {
        switch language {
        case .zhHans: return zh
        case .en: return en
        case .ja: return ja
        case .ko: return ko
        }
    }

    func notifyDataChanged() {
        dataVersion &+= 1
        postsVersion &+= 1
        petsVersion &+= 1
        likesVersion &+= 1
        dailyTasksVersion &+= 1
    }

    func notifyPostsChanged() {
        postsVersion &+= 1
    }

    func notifyPetsChanged() {
        petsVersion &+= 1
    }

    func notifyLikesChanged() {
        likesVersion &+= 1
    }

    func notifyDailyTasksChanged() {
        dailyTasksVersion &+= 1
    }

    func showToast(icon: String = "pawprint.fill", text: String, tint: Color = Theme.accent) {
        toast = ToastMessage(icon: icon, text: text, tint: tint)
    }

    func currentUser(in repo: DataRepository) -> UserAccount? {
        guard let currentUserId else { return nil }
        return repo.fetchAccount(id: currentUserId)
    }

    func myPets(in repo: DataRepository) -> [Pet] {
        guard let currentUserId else { return [] }
        return repo.fetchPets(ownerId: currentUserId)
    }

    func activePet(in repo: DataRepository) -> Pet? {
        let pets = myPets(in: repo)
        if let activePetId, let found = pets.first(where: { $0.id == activePetId }) {
            return found
        }
        return pets.first
    }

    func signIn(account: UserAccount, roleId: Int?, repo: DataRepository) {
        pendingAuthenticatedRole = (accountId: account.id, roleId: roleId)
        signIn(account: account, repo: repo)
        if currentUserId == account.id {
            currentUserRoleId = roleId
            currentUserRoleAccountId = account.id
            pendingAuthenticatedRole = nil
        }
    }

    func signIn(account: UserAccount, repo: DataRepository) {
        if currentUserId == account.id {
            if let pending = pendingAuthenticatedRole, pending.accountId == account.id {
                currentUserRoleId = pending.roleId
                currentUserRoleAccountId = account.id
                pendingAuthenticatedRole = nil
            } else if currentUserRoleAccountId != account.id {
                currentUserRoleId = nil
                currentUserRoleAccountId = nil
            }
        } else {
            currentUserId = account.id
        }
        let pets = repo.fetchPets(ownerId: account.id)
        activePetId = pets.first?.id
        showLoginSheet = false
        notifyDataChanged()

        if let firstPet = pets.first {
            showToast(
                icon: firstPet.species.symbolName,
                text: t("欢迎回来，当前身份：\(firstPet.nickname)", "Welcome back! Speaking as \(firstPet.nickname)"),
                tint: Theme.accent
            )
        } else {
            showToast(
                icon: "checkmark.circle.fill",
                text: t("已登录：\(account.displayName)", "Signed in as \(account.displayName)"),
                tint: Theme.sage
            )
        }

        if let pending = pendingActionAfterAuth {
            if pendingRequiresPet && activePetId == nil {
                showQuickPetSheet = true
            } else {
                pendingActionAfterAuth = nil
                pendingRequiresPet = false
                pending()
            }
        }
    }

    func signOut(repo: DataRepository? = nil) {
        if let remote = repo as? RemoteDataRepository {
            let api = remote.api
            if let existingToken = api.token {
                // Capture the token before clearing so /auth/logout still authenticates,
                // while local tokens & caches clear immediately.
                let logoutURL = AppConfig.apiBaseURL.appendingPathComponent("auth/logout")
                var request = URLRequest(url: logoutURL)
                request.httpMethod = HTTPMethod.post.rawValue
                request.setValue("Bearer \(existingToken)", forHTTPHeaderField: "Authorization")
                Task {
                    _ = try? await URLSession.shared.data(for: request)
                }
            }
            api.updateTokens(token: nil, refreshToken: nil)
            KeychainStore().deleteAll()
            remote.clearSessionScopedCache()
        } else {
            MediaCacheInvalidationPolicy.shared.handleSessionEnded()
        }
        clearCurrentUserRole()
        currentUserId = nil
        activePetId = nil
        pendingActionAfterAuth = nil
        pendingRequiresPet = false
        notifyDataChanged()
        showToast(
            icon: "hand.wave.fill",
            text: t("已切换到游客浏览模式", "Switched to Guest Mode"),
            tint: Theme.sage
        )
    }

    func deleteAccount(repo: DataRepository) async throws {
        if let remote = repo as? RemoteDataRepository {
            try await remote.deleteAccountRemotely()
            clearCurrentUserRole()
            currentUserId = nil
            activePetId = nil
            pendingActionAfterAuth = nil
            pendingRequiresPet = false
            notifyDataChanged()
            showToast(
                icon: "checkmark.circle.fill",
                text: t("账号已永久注销", "Account permanently deleted"),
                tint: Theme.sage
            )
            await remote.refreshAll(activePetId: nil)
        } else {
            signOut(repo: repo)
        }
    }

    // MARK: - Remote auth (backend mode)

    /// Cold start: restore tokens from Keychain, then pull fresh data.
    func bootstrapRemote(api: APIClient, repo: DataRepository) async {
        api.onSessionExpired = { [weak self] in
            guard let self else { return }
            KeychainStore().deleteAll()
            if let remote = repo as? RemoteDataRepository {
                remote.clearSessionScopedCache()
            } else {
                MediaCacheInvalidationPolicy.shared.handleSessionEnded()
            }
            self.clearCurrentUserRole()
            self.currentUserId = nil
            self.activePetId = nil
            self.notifyDataChanged()
        }

        guard let remote = repo as? RemoteDataRepository else { return }

        let capturedUserId = currentUserId
        let capturedRoleRevision = roleRevision
        if let account = try? await remote.restoreRemoteSession() {
            guard applyRestoredRemoteSession(
                account,
                capturedUserId: capturedUserId,
                capturedRoleRevision: capturedRoleRevision,
                repo: repo
            ) else {
                return
            }
        } else if currentUserId != capturedUserId || roleRevision != capturedRoleRevision {
            return
        }
        await remote.refreshAll(activePetId: activePetId)
    }

    @discardableResult
    func applyRestoredRemoteSession(
        _ account: UserAccount,
        capturedUserId: UUID?,
        capturedRoleRevision: Int,
        repo: DataRepository
    ) -> Bool {
        guard currentUserId == capturedUserId,
              roleRevision == capturedRoleRevision else {
            return false
        }
        if currentUserId == account.id {
            if let pending = pendingAuthenticatedRole, pending.accountId == account.id {
                currentUserRoleId = pending.roleId
                currentUserRoleAccountId = account.id
                pendingAuthenticatedRole = nil
            } else if currentUserRoleAccountId != account.id {
                currentUserRoleId = nil
                currentUserRoleAccountId = nil
            }
        } else {
            currentUserId = account.id
        }
        let pets = repo.fetchPets(ownerId: account.id)
        activePetId = pets.first?.id
        return true
    }

    func signInRemote(email: String, password: String, repo: DataRepository) async throws {
        guard let remote = repo as? RemoteDataRepository else { return }
        isAuthenticating = true
        defer { isAuthenticating = false }

        let account = try await remote.signInRemotely(email: email, password: password)
        await remote.refreshAll(activePetId: repo.fetchPets(ownerId: account.id).first?.id)
        signIn(account: account, repo: repo)
    }

    func registerRemote(email: String, password: String, displayName: String, repo: DataRepository) async throws {
        guard let remote = repo as? RemoteDataRepository else { return }
        isAuthenticating = true
        defer { isAuthenticating = false }
        try await remote.registerRemotely(email: email, password: password, displayName: displayName)
        do {
            let account = try await remote.signInRemotely(email: email, password: password)
            await remote.refreshAll(activePetId: repo.fetchPets(ownerId: account.id).first?.id)
            signIn(account: account, repo: repo)
        } catch let apiError as APIError where Self.isPendingEmailConfirmationError(apiError) {
            showToast(
                icon: "envelope.badge.fill",
                text: t("确认邮件已发送，验证后即可登录", "Confirmation email sent — verify, then sign in"),
                tint: Theme.sage
            )
        }
    }

    private static func isPendingEmailConfirmationError(_ error: APIError) -> Bool {
        switch error {
        case .server(let status, let message):
            if status == 422 || status == 403 {
                return true
            }
            let lower = message.lowercased()
            return lower.contains("inactive") || lower.contains("confirm") || lower.contains("verify") || lower.contains("active")
        case .unauthorized(let message):
            let lower = (message ?? "").lowercased()
            return lower.contains("inactive") || lower.contains("confirm") || lower.contains("verify") || lower.contains("active")
        default:
            return false
        }
    }

    func selectActivePet(_ pet: Pet) {
        activePetId = pet.id
        hapticSelectionCount &+= 1
        notifyPetsChanged()
        showToast(
            icon: pet.species.symbolName,
            text: t("已切换发言身份：\(pet.nickname)", "Now speaking as \(pet.nickname)"),
            tint: Color(hex: pet.avatarColorHex)
        )
    }

    func finishQuickPetCreation(with pet: Pet) {
        activePetId = pet.id
        showQuickPetSheet = false
        notifyPetsChanged()
        showToast(
            icon: "sparkles",
            text: t("已为「\(pet.nickname)」建档！", "Created profile for \(pet.nickname)!"),
            tint: Theme.accent
        )
        if let pending = pendingActionAfterAuth {
            pendingActionAfterAuth = nil
            pendingRequiresPet = false
            pending()
        }
    }

    func cancelPendingAuth() {
        pendingActionAfterAuth = nil
        pendingRequiresPet = false
        showLoginSheet = false
        showQuickPetSheet = false
    }

    func requirePetIdentity(in repo: DataRepository, action: @escaping () -> Void) {
        if !isLoggedIn {
            pendingActionAfterAuth = action
            pendingRequiresPet = true
            showLoginSheet = true
            return
        }
        if activePet(in: repo) == nil {
            pendingActionAfterAuth = action
            pendingRequiresPet = true
            showQuickPetSheet = true
            return
        }
        action()
    }

    func requireLogin(action: @escaping () -> Void) {
        if !isLoggedIn {
            pendingActionAfterAuth = action
            pendingRequiresPet = false
            showLoginSheet = true
            return
        }
        action()
    }
}
