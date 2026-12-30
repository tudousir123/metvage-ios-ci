import SwiftUI
import AuthenticationServices

struct LoginSheetView: View {
    let session: AppSession
    let repo: DataRepository

    @Environment(\.colorScheme) private var colorScheme

    @State private var email: String = ""
    @State private var password: String = ""
    @State private var displayName: String = ""
    @State private var isRegisterMode: Bool = false
    @State private var errorMessage: String?

    // Mandatory legal consent state
    @State private var agreedToLegal: Bool = false
    @State private var showAgreementWarning: Bool = false
    @State private var activeLegalDoc: LegalDocumentKind?

    // Forgot password sheet trigger
    @State private var showForgotPasswordSheet: Bool = false

    // Local demo-mode fields (offline fallback)
    @State private var demoDisplayName: String = ""
    @State private var demoEmailOrPhone: String = ""

    private var remote: RemoteDataRepository? {
        repo as? RemoteDataRepository
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                    header

                    if remote != nil {
                        remoteLoginForm
                    } else {
                        localDemoContent
                    }

                    legalConsentSection
                }
                .padding(Theme.Spacing.base)
                .padding(.bottom, Theme.Spacing.xl)
            }
            .background(Theme.canvas)
            .navigationTitle(session.t("登录 Mettage", "Sign In"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(session.t("先逛逛", "Browse as Guest")) {
                        session.cancelPendingAuth()
                    }
                    .foregroundStyle(Theme.inkSecondary)
                }
            }
            .sheet(item: $activeLegalDoc) { kind in
                LegalDocumentView(kind: kind, isChinese: session.isChinese)
                    .environment(\.colorScheme, .light)
                    .preferredColorScheme(.light)
            }
            .sheet(isPresented: $showForgotPasswordSheet) {
                ForgotPasswordSheet(
                    session: session,
                    remote: remote,
                    initialEmail: email
                )
                .environment(\.colorScheme, .light)
                .preferredColorScheme(.light)
            }
        }
    }

    private var header: some View {
        HStack(spacing: Theme.Spacing.md) {
            ZStack {
                Circle()
                    .fill(Theme.hero)
                    .frame(width: 52, height: 52)
                Image(systemName: "pawprint.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("Mettage")
                    .font(Theme.Typography.display)
                    .foregroundStyle(Theme.inkPrimary)
                Text(session.t("以毛孩子的视角，记录一生美好", "Record & share life through your pet's eyes"))
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.inkSecondary)
            }
        }
        .padding(Theme.Spacing.base)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }

    // MARK: - Remote (backend) login & register

    private var remoteLoginForm: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.base) {
            // Mode Switcher Pills
            HStack(spacing: Theme.Spacing.xs) {
                modePill(title: session.t("登录", "Sign In"), isActive: !isRegisterMode) {
                    isRegisterMode = false
                    errorMessage = nil
                }
                modePill(title: session.t("注册", "Register"), isActive: isRegisterMode) {
                    isRegisterMode = true
                    errorMessage = nil
                }
            }
            .padding(4)
            .background(Theme.surfaceMuted, in: Capsule())

            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                if isRegisterMode {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        Text(session.t("铲屎官昵称", "Pet Parent Nickname"))
                            .font(Theme.Typography.label)
                            .foregroundStyle(Theme.inkSecondary)

                        TextField(
                            session.t("铲屎官昵称（你的称呼，非宠物名字）", "Pet parent nickname (not your pet's name)"),
                            text: $displayName
                        )
                        .font(Theme.Typography.body)
                        .foregroundStyle(Theme.inkPrimary)
                        .textInputAutocapitalization(.words)
                        .padding(.horizontal, Theme.Spacing.base)
                        .padding(.vertical, 12)
                        .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
                    }
                }

                TextField(session.t("邮箱", "Email"), text: $email)
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.inkPrimary)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, Theme.Spacing.base)
                    .padding(.vertical, 12)
                    .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))

                SecureField(session.t("密码", "Password"), text: $password)
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.inkPrimary)
                    .padding(.horizontal, Theme.Spacing.base)
                    .padding(.vertical, 12)
                    .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))

                if !isRegisterMode {
                    HStack {
                        Spacer()
                        Button {
                            showForgotPasswordSheet = true
                        } label: {
                            Text(session.t("忘记密码？", "Forgot password?"))
                                .font(Theme.Typography.metaSemibold)
                                .foregroundStyle(Theme.action)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(session.t("忘记密码", "Forgot password"))
                    }
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(Theme.Typography.meta)
                        .foregroundStyle(Theme.accentHeart)
                }

                Button {
                    submitRemote()
                } label: {
                    HStack(spacing: Theme.Spacing.sm) {
                        if session.isAuthenticating {
                            ProgressView()
                                .tint(.white)
                        }
                        Text(
                            isRegisterMode
                                ? session.t("注册并登录", "Sign Up")
                                : session.t("登录", "Sign In")
                        )
                        .font(.system(size: 16, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(
                        canSubmit ? Theme.action : Theme.action.opacity(0.45),
                        in: Capsule()
                    )
                }
                .disabled(!canSubmit || session.isAuthenticating)
                .buttonStyle(ScaleButtonStyle())
                .padding(.top, Theme.Spacing.xs)

                HStack(spacing: Theme.Spacing.md) {
                    Rectangle().fill(Theme.hairline).frame(height: 0.5)
                    Text(session.t("或", "or"))
                        .font(Theme.Typography.meta)
                        .foregroundStyle(Theme.inkTertiary)
                    Rectangle().fill(Theme.hairline).frame(height: 0.5)
                }
                .padding(.vertical, Theme.Spacing.xs)

                ZStack {
                    SignInWithAppleButton(.continue) { request in
                        request.requestedScopes = [.fullName, .email]
                    } onCompletion: { result in
                        handleAppleSignIn(result)
                    }
                    .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                    .frame(height: 50)
                    .clipShape(Capsule())
                    .disabled(session.isAuthenticating)
                    .allowsHitTesting(agreedToLegal && !session.isAuthenticating)

                    if !agreedToLegal {
                        Button {
                            _ = ensureLegalConsent()
                        } label: {
                            Color.clear
                                .frame(maxWidth: .infinity)
                                .frame(height: 50)
                                .contentShape(Capsule())
                        }
                        .accessibilityLabel(session.t("通过 Apple 登录", "Continue with Apple"))
                    }
                }
            }
            .padding(Theme.Spacing.base)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .mettageCardShadow()

            HStack(alignment: .center, spacing: Theme.Spacing.md) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(session.t("内测账号提示", "Beta account"))
                        .font(Theme.Typography.metaSemibold)
                        .foregroundStyle(Theme.hero)
                    Text(session.t(
                        "请使用内测分发的邮箱与口令登录，或直接注册新账号。",
                        "Sign in with your beta email & password, or register a new account."
                    ))
                        .font(Theme.Typography.meta)
                        .foregroundStyle(Theme.inkSecondary)
                }
                Spacer(minLength: 0)
            }
            .padding(Theme.Spacing.base)
            .background(Theme.tint, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
        }
    }

    private func modePill(title: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Theme.Typography.label)
                .foregroundStyle(isActive ? .white : Theme.inkSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, 9)
                .background(isActive ? Theme.action : Color.clear, in: Capsule())
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.97))
    }

    private var canSubmit: Bool {
        !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && password.count >= 6
    }

    private func ensureLegalConsent() -> Bool {
        if agreedToLegal {
            showAgreementWarning = false
            return true
        }
        withAnimation(.easeInOut(duration: 0.2)) {
            showAgreementWarning = true
        }
        session.showToast(
            icon: "exclamationmark.triangle.fill",
            text: session.t(
                "请先阅读并勾选同意《用户协议》和《隐私政策》",
                "Please read and agree to the Terms of Service and Privacy Policy first"
            ),
            tint: Theme.accentHeart
        )
        return false
    }

    private func submitRemote() {
        guard ensureLegalConsent() else { return }
        errorMessage = nil
        guard let remote else { return }
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let currentPassword = password
        let currentDisplayName = displayName
        let registering = isRegisterMode

        Task {
            session.isAuthenticating = true
            defer { session.isAuthenticating = false }
            do {
                if registering {
                    try await remote.registerRemotely(
                        email: trimmedEmail,
                        password: currentPassword,
                        displayName: currentDisplayName
                    )
                    isRegisterMode = false
                    do {
                        let account = try await remote.signInRemotely(
                            email: trimmedEmail,
                            password: currentPassword
                        )
                        completeAuthenticationAndSyncInBackground(account: account, remote: remote)
                    } catch let apiError as APIError where Self.isPendingEmailConfirmationError(apiError) {
                        session.showToast(
                            icon: "envelope.badge.fill",
                            text: session.t("确认邮件已发送，验证后即可登录", "Confirmation email sent — verify, then sign in"),
                            tint: Theme.sage
                        )
                    }
                } else {
                    let account = try await remote.signInRemotely(
                        email: trimmedEmail,
                        password: currentPassword
                    )
                    completeAuthenticationAndSyncInBackground(account: account, remote: remote)
                }
            } catch {
                errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    @MainActor
    private func completeAuthenticationAndSyncInBackground(
        account: UserAccount,
        remote: RemoteDataRepository
    ) {
        session.signIn(account: account, repo: repo)
        let activePetId = session.activePetId ?? repo.fetchPets(ownerId: account.id).first?.id
        Task {
            await remote.refreshAll(activePetId: activePetId)
        }
    }

    static func isPendingEmailConfirmationError(_ error: APIError) -> Bool {
        let rawMessage: String
        switch error {
        case .server(_, let message):
            rawMessage = message
        case .unauthorized(let message):
            rawMessage = message ?? ""
        default:
            return false
        }

        let trimmed = rawMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        let lower = trimmed.lowercased()
        let compactCode = lower
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: "-", with: "")

        let exactErrorCodes: [String] = [
            "emailnotconfirmed",
            "emailunverified",
            "emailnotverified",
            "pendingemailconfirmation",
            "pendingemailverification",
        ]
        if exactErrorCodes.contains(where: { compactCode.contains($0) }) {
            return true
        }

        let explicitPhrases: [String] = [
            "email not confirmed",
            "email is not confirmed",
            "email not verified",
            "email is not verified",
            "confirm your email",
            "verify your email",
            "confirmation email",
            "pending email confirmation",
            "pending email verification",
            "unconfirmed email",
            "unverified email",
            "邮箱未验证",
            "邮箱尚未验证",
            "邮箱未确认",
            "邮箱尚未确认",
            "请先验证邮箱",
            "请先确认邮箱",
        ]
        return explicitPhrases.contains(where: { lower.contains($0) })
    }

    private func handleAppleSignIn(_ result: Result<ASAuthorization, Error>) {
        guard ensureLegalConsent() else { return }
        errorMessage = nil

        switch result {
        case .failure(let error):
            if let authError = error as? ASAuthorizationError {
                if authError.code == .canceled {
                    return
                }
                switch authError.code {
                case .unknown, .failed, .invalidResponse, .notHandled, .notInteractive:
                    errorMessage = session.t(
                        "当前模拟器未配置 Apple ID 或真机签名证书，请使用邮箱登录或体验演示账号",
                        "Apple Sign-In requires a signed-in Apple ID on device; please use email login or demo account in Simulator"
                    )
                default:
                    errorMessage = authError.localizedDescription
                }
            } else {
                errorMessage = error.localizedDescription
            }

        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let idToken = String(data: tokenData, encoding: .utf8),
                  !idToken.isEmpty else {
                errorMessage = session.t(
                    "无法获取 Apple 授权凭证，请稍后重试或使用邮箱登录",
                    "Unable to read Apple identity token. Please try again or use email login."
                )
                return
            }
            guard let remote else {
                errorMessage = session.t(
                    "当前处于离线演示模式，请使用演示账号登录",
                    "Currently in offline demo mode. Please sign in with a demo account."
                )
                return
            }

            let firstName = credential.fullName?.givenName
            let lastName = credential.fullName?.familyName

            Task {
                session.isAuthenticating = true
                defer { session.isAuthenticating = false }
                do {
                    let account = try await remote.signInWithAppleRemotely(
                        idToken: idToken,
                        firstName: firstName,
                        lastName: lastName
                    )
                    completeAuthenticationAndSyncInBackground(account: account, remote: remote)
                } catch {
                    errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
                }
            }
        }
    }

    // MARK: - Mandatory Legal Consent Section

    private var legalConsentSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(alignment: .top, spacing: Theme.Spacing.sm) {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        agreedToLegal.toggle()
                        if agreedToLegal {
                            showAgreementWarning = false
                        }
                    }
                    session.hapticSelectionCount &+= 1
                } label: {
                    Image(systemName: agreedToLegal ? "checkmark.square.fill" : "square")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(
                            agreedToLegal
                                ? Theme.action
                                : (showAgreementWarning ? Theme.accentHeart : Theme.inkTertiary)
                        )
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(session.t("同意用户协议和隐私政策", "Agree to Terms of Service and Privacy Policy"))
                .accessibilityValue(agreedToLegal ? session.t("已勾选", "Checked") : session.t("未勾选", "Unchecked"))

                if session.isChinese {
                    HStack(spacing: 2) {
                        Text("我已阅读并同意")
                            .font(Theme.Typography.meta)
                            .foregroundStyle(Theme.inkSecondary)
                        Button {
                            activeLegalDoc = .terms
                        } label: {
                            Text("《用户协议》")
                                .font(Theme.Typography.metaSemibold)
                                .foregroundStyle(Theme.action)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("查看用户协议")

                        Text("和")
                            .font(Theme.Typography.meta)
                            .foregroundStyle(Theme.inkSecondary)

                        Button {
                            activeLegalDoc = .privacy
                        } label: {
                            Text("《隐私政策》")
                                .font(Theme.Typography.metaSemibold)
                                .foregroundStyle(Theme.action)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("查看隐私政策")
                    }
                    .padding(.top, 3)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("I have read and agree to the")
                            .font(Theme.Typography.meta)
                            .foregroundStyle(Theme.inkSecondary)
                        HStack(spacing: 4) {
                            Button {
                                activeLegalDoc = .terms
                            } label: {
                                Text("Terms of Service")
                                    .font(Theme.Typography.metaSemibold)
                                    .foregroundStyle(Theme.action)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("View Terms of Service")

                            Text("and")
                                .font(Theme.Typography.meta)
                                .foregroundStyle(Theme.inkSecondary)

                            Button {
                                activeLegalDoc = .privacy
                            } label: {
                                Text("Privacy Policy")
                                    .font(Theme.Typography.metaSemibold)
                                    .foregroundStyle(Theme.action)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("View Privacy Policy")
                        }
                    }
                    .padding(.top, 2)
                }
            }

            if showAgreementWarning {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 13))
                    Text(session.t(
                        "请先阅读并勾选同意《用户协议》和《隐私政策》",
                        "Please read and agree to the Terms of Service and Privacy Policy first"
                    ))
                    .font(Theme.Typography.meta)
                }
                .foregroundStyle(Theme.accentHeart)
                .padding(.leading, 32)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(Theme.Spacing.base)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
        .mettageCardShadow()
    }

    // MARK: - Local demo content (offline mode fallback)

    private var localDemoContent: some View {
        let demoAccounts = repo.fetchAllAccounts()

        return VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                Text(session.t("一键体验演示账号", "Quick Demo Accounts"))
                    .font(Theme.Typography.title)
                    .foregroundStyle(Theme.inkPrimary)

                ForEach(demoAccounts, id: \.id) { account in
                    let pets = repo.fetchPets(ownerId: account.id)
                    Button {
                        guard ensureLegalConsent() else { return }
                        session.signIn(account: account, repo: repo)
                    } label: {
                        HStack(spacing: Theme.Spacing.md) {
                            Circle()
                                .fill(Theme.tint)
                                .frame(width: 44, height: 44)
                                .overlay(
                                    Text(String(account.displayName.prefix(1)))
                                        .font(Theme.Typography.title)
                                        .foregroundStyle(Theme.action)
                                )

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(account.displayName)
                                        .font(Theme.Typography.label)
                                        .foregroundStyle(Theme.inkPrimary)
                                    Text(account.regionTag)
                                        .font(Theme.Typography.meta)
                                        .foregroundStyle(Theme.hero)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 2)
                                        .background(Theme.tint, in: Capsule())
                                }
                                Text(
                                    pets.isEmpty
                                        ? session.t("暂无宠物档案", "No pets yet")
                                        : pets.map(\.nickname).joined(separator: " · ")
                                )
                                .font(Theme.Typography.meta)
                                .foregroundStyle(Theme.inkSecondary)
                            }

                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.inkTertiary)
                        }
                        .padding(Theme.Spacing.base)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                        .mettageCardShadow()
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.98))
                }
            }

            Rectangle().fill(Theme.hairline).frame(height: 0.5)

            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                Text(session.t("或创建全新人类账号", "Or Create a New Account"))
                    .font(Theme.Typography.title)
                    .foregroundStyle(Theme.inkPrimary)
                Text(session.t("注册后不强制创建宠物档案，可随时自由添加多只宠物。", "No pet profile required upfront—add one or more pets anytime."))
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.inkSecondary)

                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(session.t("铲屎官昵称", "Pet Parent Nickname"))
                        .font(Theme.Typography.label)
                        .foregroundStyle(Theme.inkSecondary)

                    TextField(
                        session.t("铲屎官昵称（你的称呼，非宠物名字）", "Pet parent nickname (not your pet's name)"),
                        text: $demoDisplayName
                    )
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.inkPrimary)
                    .padding(.horizontal, Theme.Spacing.base)
                    .padding(.vertical, 12)
                    .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
                }

                TextField(session.t("手机号或邮箱（选填）", "Email or phone (optional)"), text: $demoEmailOrPhone)
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.inkPrimary)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .padding(.horizontal, Theme.Spacing.base)
                    .padding(.vertical, 12)
                    .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))

                Button {
                    guard ensureLegalConsent() else { return }
                    let name = demoDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
                    let account = repo.createAccount(
                        displayName: name.isEmpty ? session.t("新铲屎官", "New Pet Parent") : name,
                        emailOrPhone: demoEmailOrPhone.isEmpty ? "demo@mettage.app" : demoEmailOrPhone
                    )
                    session.signIn(account: account, repo: repo)
                } label: {
                    Text(session.t("创建并登录", "Create & Sign In"))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Theme.action, in: Capsule())
                }
                .buttonStyle(ScaleButtonStyle())
            }
            .padding(Theme.Spacing.base)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .mettageCardShadow()
        }
    }
}

// MARK: - Forgot / Reset Password Sheet

private struct ForgotPasswordSheet: View {
    private enum ResetStep {
        case requestEmail
        case confirmReset
    }

    let session: AppSession
    let remote: RemoteDataRepository?

    @Environment(\.dismiss) private var dismiss

    @State private var step: ResetStep = .requestEmail
    @State private var email: String
    @State private var resetHash: String = ""
    @State private var newPassword: String = ""
    @State private var isSubmitting: Bool = false
    @State private var infoMessage: String?
    @State private var errorMessage: String?

    init(session: AppSession, remote: RemoteDataRepository?, initialEmail: String) {
        self.session = session
        self.remote = remote
        // One-time initial seed from the login form's email field
        _email = State(initialValue: initialEmail)
    }

    private var canRequestReset: Bool {
        !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSubmitting
    }

    private var canConfirmReset: Bool {
        !resetHash.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && newPassword.count >= 6
            && !isSubmitting
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                    stepHeaderCard

                    if step == .requestEmail {
                        requestEmailCard
                    } else {
                        confirmResetCard
                    }
                }
                .padding(Theme.Spacing.base)
                .padding(.bottom, Theme.Spacing.xl)
            }
            .background(Theme.canvas)
            .navigationTitle(session.t("找回密码", "Reset Password"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(session.t("关闭", "Close")) {
                        dismiss()
                    }
                    .foregroundStyle(Theme.inkSecondary)
                }
            }
        }
    }

    private var stepHeaderCard: some View {
        HStack(spacing: Theme.Spacing.md) {
            ZStack {
                Circle()
                    .fill(Theme.tint)
                    .frame(width: 44, height: 44)
                Image(systemName: step == .requestEmail ? "envelope.badge.shield.half.filled" : "key.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(Theme.action)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(
                    step == .requestEmail
                        ? session.t("第 1 步 · 发送重置邮件", "Step 1 · Send Reset Email")
                        : session.t("第 2 步 · 设置新密码", "Step 2 · Set New Password")
                )
                .font(Theme.Typography.title)
                .foregroundStyle(Theme.inkPrimary)

                Text(
                    step == .requestEmail
                        ? session.t("输入注册邮箱，我们将向你发送密码重置验证码/Hash。", "Enter your registered email to receive a reset code/hash.")
                        : session.t("输入邮件中的重置验证码/Hash 以及至少 6 位的新密码。", "Enter the reset code/hash from your email and a new password (6+ chars).")
                )
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.inkSecondary)
            }
        }
        .padding(Theme.Spacing.base)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }

    private var requestEmailCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            TextField(session.t("注册邮箱", "Registered Email"), text: $email)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkPrimary)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, Theme.Spacing.base)
                .padding(.vertical, 12)
                .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))

            if let errorMessage {
                Text(errorMessage)
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.accentHeart)
            }

            Button {
                submitResetRequest()
            } label: {
                HStack(spacing: Theme.Spacing.sm) {
                    if isSubmitting {
                        ProgressView()
                            .tint(.white)
                    }
                    Text(session.t("发送重置邮件", "Send Reset Email"))
                        .font(.system(size: 16, weight: .semibold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(
                    canRequestReset ? Theme.action : Theme.action.opacity(0.45),
                    in: Capsule()
                )
            }
            .disabled(!canRequestReset)
            .buttonStyle(ScaleButtonStyle())

            Button {
                errorMessage = nil
                withAnimation(.easeInOut(duration: 0.22)) {
                    step = .confirmReset
                }
            } label: {
                Text(session.t("已有重置验证码？直接设置新密码", "Already have a reset code? Set new password"))
                    .font(Theme.Typography.metaSemibold)
                    .foregroundStyle(Theme.action)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(session.t("已有重置验证码，直接设置新密码", "Already have a reset code, proceed to set new password"))
        }
        .padding(Theme.Spacing.base)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }

    private var confirmResetCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            if let infoMessage {
                HStack(alignment: .top, spacing: Theme.Spacing.sm) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.action)
                        .padding(.top, 2)
                    Text(infoMessage)
                        .font(Theme.Typography.meta)
                        .foregroundStyle(Theme.inkPrimary)
                }
                .padding(Theme.Spacing.md)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.tint, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
            }

            TextField(session.t("重置验证码 / Hash", "Reset Code / Hash"), text: $resetHash)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, Theme.Spacing.base)
                .padding(.vertical, 12)
                .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))

            SecureField(session.t("新密码（至少 6 位）", "New Password (min 6 chars)"), text: $newPassword)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkPrimary)
                .padding(.horizontal, Theme.Spacing.base)
                .padding(.vertical, 12)
                .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))

            if let errorMessage {
                Text(errorMessage)
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.accentHeart)
            }

            Button {
                submitConfirmReset()
            } label: {
                HStack(spacing: Theme.Spacing.sm) {
                    if isSubmitting {
                        ProgressView()
                            .tint(.white)
                    }
                    Text(session.t("确认重置密码", "Confirm New Password"))
                        .font(.system(size: 16, weight: .semibold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(
                    canConfirmReset ? Theme.action : Theme.action.opacity(0.45),
                    in: Capsule()
                )
            }
            .disabled(!canConfirmReset)
            .buttonStyle(ScaleButtonStyle())

            Button {
                errorMessage = nil
                withAnimation(.easeInOut(duration: 0.22)) {
                    step = .requestEmail
                }
            } label: {
                Text(session.t("返回重新发送重置邮件", "Back to resend reset email"))
                    .font(Theme.Typography.metaSemibold)
                    .foregroundStyle(Theme.inkSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(session.t("返回重新发送重置邮件", "Back to resend reset email"))
        }
        .padding(Theme.Spacing.base)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }

    private func submitResetRequest() {
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedEmail.isEmpty else { return }
        guard let remote else {
            errorMessage = session.t(
                "当前处于离线模式，暂不支持在线重置密码",
                "Password reset is unavailable in offline mode"
            )
            return
        }

        errorMessage = nil
        isSubmitting = true
        Task {
            defer { isSubmitting = false }
            do {
                try await remote.requestPasswordResetRemotely(email: trimmedEmail)
                infoMessage = session.t(
                    "重置邮件已发送，请输入邮件中的重置验证码/Hash 与新密码",
                    "Reset email sent. Enter the reset code/hash from your email and your new password."
                )
                withAnimation(.easeInOut(duration: 0.22)) {
                    step = .confirmReset
                }
            } catch {
                errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    private func submitConfirmReset() {
        let trimmedHash = resetHash.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedHash.isEmpty, newPassword.count >= 6 else { return }
        guard let remote else {
            errorMessage = session.t(
                "当前处于离线模式，暂不支持在线重置密码",
                "Password reset is unavailable in offline mode"
            )
            return
        }

        errorMessage = nil
        isSubmitting = true
        Task {
            defer { isSubmitting = false }
            do {
                try await remote.confirmPasswordResetRemotely(hash: trimmedHash, newPassword: newPassword)
                session.showToast(
                    icon: "checkmark.circle.fill",
                    text: session.t("密码已重置，请使用新密码登录", "Password reset successfully. Sign in with your new password."),
                    tint: Theme.action
                )
                dismiss()
            } catch {
                errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}
