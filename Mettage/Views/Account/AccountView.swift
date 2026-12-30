import SwiftUI
import SwiftData
import UIKit

struct AccountView: View {
    let session: AppSession
    let repo: DataRepository
    let modelContext: ModelContext
    var isPushed: Bool = true

    @State private var showAddPetSheet: Bool = false
    @State private var selectedPet: Pet?
    @State private var showResetConfirm: Bool = false
    @State private var showDeleteStepOneConfirm: Bool = false
    @State private var showDeleteFinalAlert: Bool = false
    @State private var isDeletingAccount: Bool = false
    @State private var showBlockedUsersSheet: Bool = false
    @State private var showAdminWorkbench: Bool = false
    @State private var presentedLegalDocument: LegalDocumentKind?
    @State private var isExportingData: Bool = false
    @State private var exportedDataFile: ExportedComplianceFile?

    var body: some View {
        if isPushed {
            accountContent
        } else {
            NavigationStack {
                accountContent
            }
        }
    }

    @ViewBuilder
    private var accountContent: some View {
        let _ = session.petsVersion
        let currentUser = session.currentUser(in: repo)
        let myPets = session.myPets(in: repo)
        let activePet = session.activePet(in: repo)

        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                // Editorial Olive Green & Warm Cream Account Header
                if let user = currentUser {
                    AccountSignedInHeaderCard(
                        user: user,
                        isChinese: session.isChinese,
                        onSwitchAccount: {
                            session.hapticSelectionCount &+= 1
                            session.showLoginSheet = true
                        },
                        onSignOut: {
                            session.hapticSelectionCount &+= 1
                            session.signOut(repo: repo)
                        }
                    )
                } else {
                    AccountGuestHeaderCard(
                        isChinese: session.isChinese,
                        onSignIn: {
                            session.hapticSelectionCount &+= 1
                            session.showLoginSheet = true
                        }
                    )
                }

                // 4-Language Switcher Card (prominent at top of Settings)
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    HStack(spacing: 6) {
                        Image(systemName: "globe")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.action)
                        Text(session.t(
                            zh: "语言设置",
                            en: "Language",
                            ja: "言語設定",
                            ko: "언어 설정"
                        ))
                            .font(Theme.Typography.title)
                            .foregroundStyle(Theme.inkPrimary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }

                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: Theme.Spacing.sm),
                            GridItem(.flexible(), spacing: Theme.Spacing.sm)
                        ],
                        spacing: Theme.Spacing.sm
                    ) {
                        ForEach(AppLanguage.allCases) { lang in
                            let isSelected = session.language == lang
                            Button {
                                guard session.language != lang else { return }
                                session.hapticSelectionCount &+= 1
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                    session.setLanguage(lang)
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Text("\(lang.flagEmoji) \(lang.nativeDisplayName)")
                                        .font(Theme.Typography.label)
                                        .foregroundStyle(isSelected ? .white : Theme.inkPrimary)
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                    Spacer(minLength: 4)
                                    if isSelected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(.white)
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(isSelected ? Theme.action : Theme.canvas)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(isSelected ? Theme.action : Theme.hairline, lineWidth: 1)
                                )
                            }
                            .buttonStyle(ScaleButtonStyle(scale: 0.97))
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                        }
                    }
                }
                .padding(Theme.Spacing.lg)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                .mettageCardShadow()

                // Admin Spot Verification Workbench Entry (visible strictly to admins)
                if session.isCurrentUserAdmin, repo is RemoteDataRepository {
                    AccountAdminWorkbenchCard(isChinese: session.isChinese) {
                        session.hapticSelectionCount &+= 1
                        showAdminWorkbench = true
                    }
                }

                // My Pets Section
                if session.isLoggedIn {
                    AccountMyPetsCard(
                        pets: myPets,
                        activePetId: activePet?.id,
                        isChinese: session.isChinese,
                        onAddPet: {
                            session.hapticSelectionCount &+= 1
                            showAddPetSheet = true
                        },
                        onSelectPet: { pet in
                            session.hapticSelectionCount &+= 1
                            selectedPet = pet
                        }
                    )
                }

                // Privacy & Compliance Section (prominent for App Store & GDPR review)
                AccountComplianceCard(
                    isChinese: session.isChinese,
                    canExportData: session.isLoggedIn && (repo is RemoteDataRepository),
                    isExportingData: isExportingData,
                    onOpenTerms: {
                        session.hapticSelectionCount &+= 1
                        presentedLegalDocument = .terms
                    },
                    onOpenPrivacy: {
                        session.hapticSelectionCount &+= 1
                        presentedLegalDocument = .privacy
                    },
                    onExportData: {
                        guard let remote = repo as? RemoteDataRepository else { return }
                        session.hapticSelectionCount &+= 1
                        performDataExport(remote: remote)
                    }
                )

                // Settings Section
                VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                    Text(session.t(
                        zh: "偏好与安全",
                        en: "Preferences & Safety",
                        ja: "設定とセキュリティ",
                        ko: "환경설정 및 보안"
                    ))
                        .font(Theme.Typography.title)
                        .foregroundStyle(Theme.inkPrimary)

                    HStack(spacing: Theme.Spacing.md) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(session.t("离线演示模式", "Offline Demo Mode"))
                                .font(Theme.Typography.body)
                                .foregroundStyle(Theme.inkPrimary)
                            Text(session.t("使用本地预置数据，重启应用后生效", "Use bundled seed data; takes effect after relaunch"))
                                .font(Theme.Typography.meta)
                                .foregroundStyle(Theme.inkSecondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { UserDefaults.standard.bool(forKey: AppConfig.offlineDemoModeKey) },
                            set: { UserDefaults.standard.set($0, forKey: AppConfig.offlineDemoModeKey) }
                        ))
                        .labelsHidden()
                        .tint(Theme.action)
                    }
                    .padding(.vertical, 6)

                    if session.isLoggedIn, repo is RemoteDataRepository {
                        Rectangle().fill(Theme.hairline).frame(height: 0.5)

                        Button {
                            session.hapticSelectionCount &+= 1
                            showBlockedUsersSheet = true
                        } label: {
                            HStack {
                                Text(session.t("黑名单管理", "Blocked Users"))
                                    .font(Theme.Typography.body)
                                    .foregroundStyle(Theme.inkPrimary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Theme.inkTertiary)
                            }
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    Rectangle().fill(Theme.hairline).frame(height: 0.5)

                    Button(role: .destructive) {
                        session.hapticSelectionCount &+= 1
                        showResetConfirm = true
                    } label: {
                        HStack {
                            Text(session.t("重置演示数据", "Reset Demo Data"))
                                .font(Theme.Typography.body)
                                .foregroundStyle(Theme.accentHeart)
                            Spacer()
                        }
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if session.isLoggedIn {
                        Rectangle().fill(Theme.hairline).frame(height: 0.5)

                        Button(role: .destructive) {
                            session.hapticSelectionCount &+= 1
                            showDeleteStepOneConfirm = true
                        } label: {
                            HStack {
                                Text(session.t("注销账号", "Delete Account"))
                                    .font(Theme.Typography.body)
                                    .foregroundStyle(Theme.accentHeart)
                                Spacer()
                                if isDeletingAccount {
                                    ProgressView()
                                        .tint(Theme.accentHeart)
                                }
                            }
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isDeletingAccount)
                    }
                }
                .padding(20)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                .mettageCardShadow()

                Text("Mettage V1")
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.inkTertiary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, Theme.Spacing.xs)
            }
            .padding(.horizontal, Theme.Spacing.base)
            .padding(.top, Theme.Spacing.base)
            .padding(.bottom, Theme.Spacing.xl)
        }
        .background(Theme.canvas.ignoresSafeArea())
        .navigationTitle(session.t(
            zh: "设置与账号",
            en: "Settings & Account",
            ja: "設定とアカウント",
            ko: "설정 및 계정"
        ))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .onAppear {
            if isPushed { session.pushDetail() }
        }
        .onDisappear {
            if isPushed { session.popDetail() }
        }
        .navigationDestination(item: $selectedPet) { pet in
            PetProfileView(pet: pet, session: session, repo: repo, isPushedDetail: true)
        }
        .navigationDestination(isPresented: $showAdminWorkbench) {
            if let remote = repo as? RemoteDataRepository {
                AdminSpotVerificationWorkbenchView(session: session, remote: remote)
            }
        }
        .sheet(isPresented: $showAddPetSheet) {
            QuickPetCreateSheet(session: session, repo: repo) { newPet in
                session.selectActivePet(newPet)
            }
        }
        .confirmationDialog(
            session.t("确定重置所有本地演示数据吗？", "Reset all local demo data?"),
            isPresented: $showResetConfirm,
            titleVisibility: .visible
        ) {
            Button(session.t("确认重置", "Reset"), role: .destructive) {
                session.signOut(repo: repo)
                SeedDataService.resetAndReseed(context: modelContext)
                session.notifyDataChanged()
            }
            Button(session.t("取消", "Cancel"), role: .cancel) {}
        }
        .confirmationDialog(
            session.t("确定要注销当前账号吗？", "Delete your account?"),
            isPresented: $showDeleteStepOneConfirm,
            titleVisibility: .visible
        ) {
            Button(session.t("继续注销", "Continue"), role: .destructive) {
                showDeleteFinalAlert = true
            }
            Button(session.t("取消", "Cancel"), role: .cancel) {}
        } message: {
            Text(session.t(
                "注销后你的登录会话将立即失效，账号与关联数据将被停用且无法恢复。",
                "Your session will be revoked immediately and your account cannot be restored."
            ))
        }
        .alert(
            session.t("最后确认：永久注销账号", "Final Confirmation"),
            isPresented: $showDeleteFinalAlert
        ) {
            Button(session.t("永久注销", "Delete Permanently"), role: .destructive) {
                performAccountDeletion()
            }
            Button(session.t("取消", "Cancel"), role: .cancel) {}
        } message: {
            Text(session.t(
                "此操作不可撤销。确定永久注销当前 Mettage 账号吗？",
                "This action cannot be undone. Permanently delete your Mettage account?"
            ))
        }
        .sheet(isPresented: $showBlockedUsersSheet) {
            if let remote = repo as? RemoteDataRepository {
                BlockedUsersSheet(session: session, remote: remote)
            }
        }
        .sheet(item: $presentedLegalDocument) { kind in
            LegalDocumentView(kind: kind, isChinese: session.isChinese)
        }
        .sheet(item: $exportedDataFile) { exported in
            ComplianceShareSheet(activityItems: [exported.url])
        }
    }

    private func performDataExport(remote: RemoteDataRepository) {
        guard !isExportingData else { return }
        isExportingData = true
        Task {
            defer { isExportingData = false }
            do {
                let data = try await remote.exportMyDataRemotely()
                let fileName = "mettage-data-\(Date().shortYMD()).json"
                let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
                try data.write(to: fileURL, options: .atomic)
                exportedDataFile = ExportedComplianceFile(url: fileURL)
            } catch {
                let message = (error as? APIError)?.errorDescription ?? error.localizedDescription
                session.showToast(
                    icon: "exclamationmark.triangle.fill",
                    text: session.t("导出失败：\(message)", "Export failed: \(message)"),
                    tint: Theme.accentHeart
                )
            }
        }
    }

    private func performAccountDeletion() {
        guard !isDeletingAccount else { return }
        isDeletingAccount = true
        Task {
            defer { isDeletingAccount = false }
            do {
                try await session.deleteAccount(repo: repo)
            } catch {
                let message = (error as? APIError)?.errorDescription ?? error.localizedDescription
                session.showToast(
                    icon: "exclamationmark.triangle.fill",
                    text: session.t("注销失败：\(message)", "Deletion failed: \(message)"),
                    tint: Theme.accentHeart
                )
            }
        }
    }
}

// MARK: - Extracted Account Subviews

private struct AccountSignedInHeaderCard: View {
    let user: UserAccount
    let isChinese: Bool
    let onSwitchAccount: () -> Void
    let onSignOut: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.base) {
            HStack(spacing: Theme.Spacing.base) {
                Circle()
                    .fill(Theme.card)
                    .frame(width: 58, height: 58)
                    .overlay(
                        Text(String(user.displayName.prefix(1)))
                            .font(Theme.Typography.display)
                            .foregroundStyle(Theme.action)
                    )

                VStack(alignment: .leading, spacing: 4) {
                    Text(user.displayName)
                        .font(Theme.Typography.title)
                        .foregroundStyle(.white)
                    Text("\(user.handle) · \(user.regionTag)")
                        .font(Theme.Typography.meta)
                        .foregroundStyle(.white.opacity(0.86))
                }

                Spacer()
            }

            HStack(spacing: Theme.Spacing.sm) {
                Button(action: onSwitchAccount) {
                    Text(isChinese ? "切换账号" : "Switch Account")
                        .font(Theme.Typography.label)
                        .foregroundStyle(Theme.inkPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .padding(.horizontal, Theme.Spacing.base)
                        .padding(.vertical, 9)
                        .background(Theme.card, in: Capsule())
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.96))

                Button(role: .destructive, action: onSignOut) {
                    Text(isChinese ? "退出登录" : "Sign Out")
                        .font(Theme.Typography.label)
                        .foregroundStyle(Theme.accentHeart)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .padding(.horizontal, Theme.Spacing.base)
                        .padding(.vertical, 9)
                        .background(Theme.card.opacity(0.95), in: Capsule())
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.96))
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Theme.heroBackground
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        )
        .mettageCardShadow()
    }
}

private struct AccountGuestHeaderCard: View {
    let isChinese: Bool
    let onSignIn: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.sm) {
                ZStack {
                    Circle()
                        .fill(Theme.tint)
                        .frame(width: 44, height: 44)
                    Image(systemName: "pawprint.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Theme.hero)
                }
                Text(isChinese ? "欢迎来到 Mettage" : "Welcome to Mettage")
                    .font(Theme.Typography.display)
                    .foregroundStyle(Theme.inkPrimary)
            }

            Text(isChinese ? "登录后管理你的毛孩子档案，记录每一刻温暖日常。" : "Sign in to manage your pets and capture their daily moments.")
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkSecondary)
                .lineSpacing(4)

            Button(action: onSignIn) {
                Text(isChinese ? "立即登录" : "Sign In")
                    .font(Theme.Typography.label)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.horizontal, Theme.Spacing.lg)
                    .padding(.vertical, Theme.Spacing.md)
                    .background(Theme.action, in: Capsule())
            }
            .buttonStyle(ScaleButtonStyle())
            .padding(.top, Theme.Spacing.xs)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }
}

private struct AccountMyPetsCard: View {
    let pets: [Pet]
    let activePetId: UUID?
    let isChinese: Bool
    let onAddPet: () -> Void
    let onSelectPet: (Pet) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack {
                Text(isChinese ? "我的毛孩子 (\(pets.count))" : "My Pets (\(pets.count))")
                    .font(Theme.Typography.title)
                    .foregroundStyle(Theme.inkPrimary)
                Spacer()
                Button(action: onAddPet) {
                    Label(isChinese ? "添加" : "Add", systemImage: "plus")
                        .font(Theme.Typography.label)
                        .foregroundStyle(Theme.action)
                        .lineLimit(1)
                        .padding(.horizontal, Theme.Spacing.md)
                        .padding(.vertical, 6)
                        .background(Theme.tint, in: Capsule())
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.96))
            }

            if pets.isEmpty {
                Text(isChinese ? "还没有宠物档案，点击右上角添加你的第一位毛孩子吧。" : "No pet profiles yet. Tap Add to create your first companion.")
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.inkSecondary)
                    .padding(.vertical, Theme.Spacing.xs)
            } else {
                VStack(spacing: 0) {
                    ForEach(pets, id: \.id) { pet in
                        Button {
                            onSelectPet(pet)
                        } label: {
                            HStack(spacing: Theme.Spacing.md) {
                                PetAvatarView(pet: pet, size: 44)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: Theme.Spacing.sm) {
                                        Text(pet.nickname)
                                            .font(Theme.Typography.label)
                                            .foregroundStyle(Theme.inkPrimary)
                                        if activePetId == pet.id {
                                            Text(isChinese ? "当前" : "Active")
                                                .font(Theme.Typography.metaSemibold)
                                                .foregroundStyle(Theme.action)
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 2)
                                                .background(Theme.tint, in: Capsule())
                                        }
                                    }
                                    Text(pet.breed.isEmpty ? pet.species.displayName(isChinese: isChinese) : pet.breed)
                                        .font(Theme.Typography.meta)
                                        .foregroundStyle(Theme.inkSecondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Theme.inkTertiary)
                            }
                            .padding(.vertical, Theme.Spacing.md)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if pet.id != pets.last?.id {
                            Rectangle().fill(Theme.hairline).frame(height: 0.5)
                        }
                    }
                }
            }
        }
        .padding(20)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }
}

private struct BlockedUsersSheet: View {
    let session: AppSession
    let remote: RemoteDataRepository

    @Environment(\.dismiss) private var dismiss
    @State private var blocks: [UserBlockDto] = []
    @State private var isLoading: Bool = true
    @State private var unblockingIds: Set<Int> = []

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if blocks.isEmpty {
                    VStack(spacing: Theme.Spacing.sm) {
                        Image(systemName: "hand.raised.slash")
                            .font(.system(size: 32))
                            .foregroundStyle(Theme.inkTertiary)
                        Text(session.t("暂无拉黑用户", "No Blocked Users"))
                            .font(Theme.Typography.title)
                            .foregroundStyle(Theme.inkPrimary)
                        Text(session.t("拉黑后的作者将不会出现在你的动态流中。", "Blocked authors are hidden from your feeds."))
                            .font(Theme.Typography.body)
                            .foregroundStyle(Theme.inkSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(Theme.Spacing.xl)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: Theme.Spacing.md) {
                            ForEach(blocks) { item in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(session.t("用户 #\(item.blockedUserId)", "User #\(item.blockedUserId)"))
                                            .font(Theme.Typography.label)
                                            .foregroundStyle(Theme.inkPrimary)
                                        if let createdAt = item.createdAt {
                                            Text(createdAt.timelineDateLabel(isChinese: session.isChinese))
                                                .font(Theme.Typography.meta)
                                                .foregroundStyle(Theme.inkSecondary)
                                        }
                                    }
                                    Spacer()
                                    Button {
                                        unblock(item)
                                    } label: {
                                        if unblockingIds.contains(item.blockedUserId) {
                                            ProgressView()
                                                .tint(Theme.action)
                                        } else {
                                            Text(session.t("解除拉黑", "Unblock"))
                                                .font(Theme.Typography.metaSemibold)
                                                .foregroundStyle(Theme.action)
                                                .lineLimit(1)
                                                .padding(.horizontal, Theme.Spacing.md)
                                                .padding(.vertical, 7)
                                                .background(Theme.tint, in: Capsule())
                                        }
                                    }
                                    .buttonStyle(ScaleButtonStyle(scale: 0.96))
                                    .disabled(unblockingIds.contains(item.blockedUserId))
                                }
                                .padding(Theme.Spacing.base)
                                .mettageCardSurface(cornerRadius: Theme.Radius.card, fill: Theme.card)
                            }
                        }
                        .padding(Theme.Spacing.base)
                    }
                }
            }
            .background(Theme.canvas)
            .navigationTitle(session.t("黑名单管理", "Blocked Users"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(session.t("完成", "Done")) {
                        dismiss()
                    }
                    .foregroundStyle(Theme.action)
                }
            }
            .task {
                await loadBlocks()
            }
        }
    }

    private func loadBlocks() async {
        isLoading = true
        defer { isLoading = false }
        do {
            blocks = try await remote.fetchBlockedUsersRemotely()
        } catch {
            let message = (error as? APIError)?.errorDescription ?? error.localizedDescription
            session.showToast(
                icon: "exclamationmark.triangle.fill",
                text: session.t("加载黑名单失败：\(message)", "Failed to load blocks: \(message)"),
                tint: Theme.accentHeart
            )
        }
    }

    private func unblock(_ item: UserBlockDto) {
        guard !unblockingIds.contains(item.blockedUserId) else { return }
        unblockingIds.insert(item.blockedUserId)
        Task {
            defer { unblockingIds.remove(item.blockedUserId) }
            do {
                let uuid = RemoteIDMapper.userUUID(from: item.blockedUserId)
                try await remote.unblockUserRemotely(userUUID: uuid)
                blocks.removeAll { $0.blockedUserId == item.blockedUserId }
                session.showToast(
                    icon: "checkmark.circle.fill",
                    text: session.t("已解除拉黑", "User unblocked"),
                    tint: Theme.sage
                )
            } catch {
                let message = (error as? APIError)?.errorDescription ?? error.localizedDescription
                session.showToast(
                    icon: "exclamationmark.triangle.fill",
                    text: session.t("解除拉黑失败：\(message)", "Unblock failed: \(message)"),
                    tint: Theme.accentHeart
                )
            }
        }
    }
}

private struct ExportedComplianceFile: Identifiable {
    let id = UUID()
    let url: URL
}

private struct ComplianceShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

private struct AccountComplianceCard: View {
    let isChinese: Bool
    let canExportData: Bool
    let isExportingData: Bool
    let onOpenTerms: () -> Void
    let onOpenPrivacy: () -> Void
    let onExportData: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text(isChinese ? "隐私与合规" : "Privacy & Compliance")
                .font(Theme.Typography.title)
                .foregroundStyle(Theme.inkPrimary)

            Button(action: onOpenTerms) {
                HStack(spacing: Theme.Spacing.md) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Theme.action)
                        .frame(width: 22)
                    Text(isChinese ? "用户协议" : "Terms of Service")
                        .font(Theme.Typography.body)
                        .foregroundStyle(Theme.inkPrimary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.inkTertiary)
                }
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isChinese ? "查看用户协议" : "Read Terms of Service")

            Rectangle().fill(Theme.hairline).frame(height: 0.5)

            Button(action: onOpenPrivacy) {
                HStack(spacing: Theme.Spacing.md) {
                    Image(systemName: "hand.raised")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Theme.action)
                        .frame(width: 22)
                    Text(isChinese ? "隐私政策" : "Privacy Policy")
                        .font(Theme.Typography.body)
                        .foregroundStyle(Theme.inkPrimary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.inkTertiary)
                }
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isChinese ? "查看隐私政策" : "Read Privacy Policy")

            if canExportData {
                Rectangle().fill(Theme.hairline).frame(height: 0.5)

                Button(action: onExportData) {
                    HStack(spacing: Theme.Spacing.md) {
                        Image(systemName: "arrow.down.doc")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(Theme.action)
                            .frame(width: 22)
                        Text(isChinese ? "导出我的数据（GDPR）" : "Export My Data (GDPR)")
                            .font(Theme.Typography.body)
                            .foregroundStyle(Theme.inkPrimary)
                        Spacer()
                        if isExportingData {
                            ProgressView()
                                .tint(Theme.action)
                        } else {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Theme.inkTertiary)
                        }
                    }
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isExportingData)
                .accessibilityLabel(isChinese ? "导出我的个人数据（GDPR）" : "Export My Personal Data (GDPR)")
            }
        }
        .padding(20)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }
}

private struct AccountAdminWorkbenchCard: View {
    let isChinese: Bool
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: Theme.Spacing.md) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Theme.tint)
                        .frame(width: 46, height: 46)
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Theme.action)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(isChinese ? "管理员工作台 · 门店核实管理" : "Admin Workbench · Spot Verification")
                        .font(Theme.Typography.label)
                        .foregroundStyle(Theme.inkPrimary)
                        .multilineTextAlignment(.leading)
                    Text(isChinese ? "审核社区门店公开状态与官方接待规则" : "Review curated venues & official pet policies")
                        .font(Theme.Typography.meta)
                        .foregroundStyle(Theme.inkSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 6)

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.action)
            }
            .padding(Theme.Spacing.base)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                Theme.card,
                in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .strokeBorder(Theme.hero.opacity(0.28), lineWidth: 1)
            )
            .mettageCardShadow()
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.98))
        .accessibilityLabel(isChinese ? "进入管理员工作台门店核实管理" : "Open Admin Spot Verification Workbench")
    }
}
