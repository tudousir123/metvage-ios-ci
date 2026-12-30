import SwiftUI

struct AdminSpotVerificationEditorSheet: View {
    let session: AppSession
    let remote: RemoteDataRepository
    let onSpotUpdated: (AdminCuratedSpotDto, AdminSpotMutationScope) -> Void
    let onAccessRevoked: (AdminSpotMutationScope) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var openedAccountId: UUID?
    @State private var currentSpot: AdminCuratedSpotDto
    @State private var draft: AdminSpotVerificationFormDraft
    @State private var validationMessage: String?
    @State private var isSavingVerification: Bool = false
    @State private var isUpdatingStatus: Bool = false
    @State private var showRevokeConfirm: Bool = false

    private var isSaving: Bool {
        isSavingVerification || isUpdatingStatus
    }

    init(
        spot: AdminCuratedSpotDto,
        session: AppSession,
        remote: RemoteDataRepository,
        initialAccountId: UUID? = nil,
        onSpotUpdated: @escaping (AdminCuratedSpotDto, AdminSpotMutationScope) -> Void,
        onAccessRevoked: @escaping (AdminSpotMutationScope) -> Void
    ) {
        self.session = session
        self.remote = remote
        self.onSpotUpdated = onSpotUpdated
        self.onAccessRevoked = onAccessRevoked
        self._openedAccountId = State(initialValue: initialAccountId ?? session.currentUserId)
        self._currentSpot = State(initialValue: spot)
        self._draft = State(initialValue: AdminSpotVerificationFormDraft(spot: spot))
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: Theme.Spacing.base) {
                    spotOverviewSection
                    publishStatusSection
                    verificationFormSection
                    actionButtonsSection
                }
                .padding(.horizontal, Theme.Spacing.base)
                .padding(.top, Theme.Spacing.md)
                .padding(.bottom, Theme.Spacing.xl)
            }
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle(session.t("门店审核与核实", "Review & Verify Spot"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(session.t("关闭", "Close")) {
                        dismiss()
                    }
                    .foregroundStyle(Theme.action)
                    .disabled(isSaving)
                }
            }
            .confirmationDialog(
                session.t("确定撤销该门店的官方核实规则吗？", "Revoke official verification for this spot?"),
                isPresented: $showRevokeConfirm,
                titleVisibility: .visible
            ) {
                Button(session.t("确认撤销核实", "Revoke Verification"), role: .destructive) {
                    guard let scope = captureMutationScope() else { return }
                    Task { await performClearVerification(scope: scope) }
                }
                Button(session.t("取消", "Cancel"), role: .cancel) {}
            } message: {
                Text(session.t(
                    "撤销后将清空核实规则、核实时间与核实方，不会修改门店的公开审核状态。",
                    "This clears verified policy, timestamp, and verifier without changing publish status."
                ))
            }
        }
        .interactiveDismissDisabled(isSaving)
    }

    // MARK: - Sections

    private var spotOverviewSection: some View {
        EditorSpotHeaderCard(
            spot: currentSpot,
            isChinese: session.isChinese
        )
    }

    private var publishStatusSection: some View {
        EditorPublishStatusCard(
            status: currentSpot.publishStatus,
            isUpdating: isUpdatingStatus,
            isDisabled: isSaving,
            isChinese: session.isChinese,
            onToggleStatus: { targetStatus in
                guard let scope = captureMutationScope() else { return }
                Task { await performStatusUpdate(to: targetStatus, scope: scope) }
            }
        )
    }

    private var verificationFormSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.base) {
            Text(session.t("官方核实接待规则", "Official Verified Pet Policy"))
                .font(Theme.Typography.title)
                .foregroundStyle(Theme.inkPrimary)

            EditorMultiSelectGroup(
                title: session.t("可接待体型（多选）", "Accepted Pet Sizes"),
                options: SpotAcceptedPetSize.allCases,
                selected: draft.selectedPetSizes,
                label: { $0.label(isChinese: session.isChinese) },
                onToggle: { size in
                    session.hapticSelectionCount &+= 1
                    draft.togglePetSize(size)
                    validationMessage = nil
                }
            )

            EditorMultiSelectGroup(
                title: session.t("开放区域（多选）", "Open Areas"),
                options: SpotOpenArea.allCases,
                selected: draft.selectedOpenAreas,
                label: { $0.label(isChinese: session.isChinese) },
                onToggle: { area in
                    session.hapticSelectionCount &+= 1
                    draft.toggleOpenArea(area)
                    validationMessage = nil
                }
            )

            EditorSingleSelectGroup(
                title: session.t("牵绳规则（可再次点击取消）", "Leash Policy (Tap again to clear)"),
                options: SpotLeashPolicy.allCases,
                selected: draft.leashPolicy,
                label: { $0.label(isChinese: session.isChinese) },
                onSelect: { policy in
                    session.hapticSelectionCount &+= 1
                    draft.toggleLeashPolicy(policy)
                    validationMessage = nil
                }
            )

            if draft.isHospital {
                EditorClinicFieldsSection(
                    draft: $draft,
                    isChinese: session.isChinese,
                    onMutate: { validationMessage = nil }
                )
            }

            EditorVerifierAndNoteSection(
                verifiedBy: $draft.verifiedBy,
                note: $draft.note,
                isChinese: session.isChinese,
                onMutate: { validationMessage = nil }
            )

            if let validationMessage {
                Text(validationMessage)
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.accentHeart)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Theme.Spacing.base)
        .background(
            Theme.card,
            in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        )
        .mettageCardShadow()
        .disabled(isSaving)
    }

    private var actionButtonsSection: some View {
        VStack(spacing: Theme.Spacing.sm) {
            Button {
                guard let scope = captureMutationScope() else { return }
                Task { await performSaveVerification(scope: scope) }
            } label: {
                HStack(spacing: 8) {
                    if isSavingVerification {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: "checkmark.seal.fill")
                        Text(session.t("保存核实规则", "Save Verified Policy"))
                    }
                }
                .font(Theme.Typography.label)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(
                    draft.hasAnyRuleContent ? Theme.action : Theme.inkTertiary.opacity(0.6),
                    in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                )
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.98))
            .disabled(isSavingVerification || isUpdatingStatus)

            if currentSpot.isOfficiallyVerified {
                Button(role: .destructive) {
                    session.hapticSelectionCount &+= 1
                    showRevokeConfirm = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "xmark.seal")
                        Text(session.t("撤销核实", "Revoke Verification"))
                    }
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.accentHeart)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(
                        Theme.card,
                        in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                            .strokeBorder(Theme.accentHeart.opacity(0.45), lineWidth: 1)
                    )
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.98))
                .disabled(isSavingVerification || isUpdatingStatus)
            }
        }
    }

    // MARK: - Remote Calls

    private func captureMutationScope() -> AdminSpotMutationScope? {
        guard !isSaving,
              let currentAccountId = session.currentUserId,
              let openedAccountId,
              currentAccountId == openedAccountId else {
            return nil
        }
        return AdminSpotMutationScope(
            accountId: currentAccountId,
            sessionGeneration: remote.api.sessionGeneration
        )
    }

    private func performStatusUpdate(
        to targetStatus: AdminSpotPublishStatus,
        scope: AdminSpotMutationScope
    ) async {
        guard !isSaving,
              scope.isStillValid(
                  currentAccountId: session.currentUserId,
                  currentSessionGeneration: remote.api.sessionGeneration
              ) else {
            return
        }

        isUpdatingStatus = true
        defer { isUpdatingStatus = false }

        do {
            let updated = try await remote.updateMapSpotStatus(
                spotId: currentSpot.id,
                status: targetStatus
            )
            guard scope.isStillValid(
                currentAccountId: session.currentUserId,
                currentSessionGeneration: remote.api.sessionGeneration
            ) else {
                return
            }
            let merged = updated.preservingStatusIfMissing(from: currentSpot)
            currentSpot = merged
            onSpotUpdated(merged, scope)
            session.hapticSuccessCount &+= 1
            session.showToast(
                icon: "checkmark.circle.fill",
                text: targetStatus == .approved
                    ? session.t("门店已通过并公开", "Spot approved and published")
                    : session.t("门店已退回待审核", "Spot returned to pending"),
                tint: Theme.sage
            )
        } catch {
            handleMutationError(error, scope: scope)
        }
    }

    private func performSaveVerification(scope: AdminSpotMutationScope) async {
        guard !isSaving,
              scope.isStillValid(
                  currentAccountId: session.currentUserId,
                  currentSessionGeneration: remote.api.sessionGeneration
              ) else {
            return
        }

        switch draft.validateAndBuildRequest() {
        case .failure(let error):
            validationMessage = error.message(isChinese: session.isChinese)
            return
        case .success(let request):
            guard scope.isStillValid(
                currentAccountId: session.currentUserId,
                currentSessionGeneration: remote.api.sessionGeneration
            ) else {
                return
            }
            validationMessage = nil
            isSavingVerification = true
            defer { isSavingVerification = false }

            do {
                let updated = try await remote.updateMapSpotVerification(
                    spotId: currentSpot.id,
                    request: request
                )
                guard scope.isStillValid(
                    currentAccountId: session.currentUserId,
                    currentSessionGeneration: remote.api.sessionGeneration
                ) else {
                    return
                }
                let merged = updated.preservingStatusIfMissing(from: currentSpot)
                currentSpot = merged
                draft = AdminSpotVerificationFormDraft(spot: merged)
                onSpotUpdated(merged, scope)
                session.hapticSuccessCount &+= 1
                session.showToast(
                    icon: "checkmark.seal.fill",
                    text: session.t("官方核实规则已保存", "Verified policy saved"),
                    tint: Theme.action
                )
                dismiss()
            } catch {
                handleMutationError(error, scope: scope)
            }
        }
    }

    private func performClearVerification(scope: AdminSpotMutationScope) async {
        guard !isSaving,
              scope.isStillValid(
                  currentAccountId: session.currentUserId,
                  currentSessionGeneration: remote.api.sessionGeneration
              ) else {
            return
        }

        isSavingVerification = true
        defer { isSavingVerification = false }

        do {
            let updated = try await remote.updateMapSpotVerification(
                spotId: currentSpot.id,
                request: .clearVerification
            )
            guard scope.isStillValid(
                currentAccountId: session.currentUserId,
                currentSessionGeneration: remote.api.sessionGeneration
            ) else {
                return
            }
            let merged = updated.preservingStatusIfMissing(from: currentSpot)
            currentSpot = merged
            draft = AdminSpotVerificationFormDraft(spot: merged)
            onSpotUpdated(merged, scope)
            session.hapticSuccessCount &+= 1
            session.showToast(
                icon: "checkmark.circle.fill",
                text: session.t("已撤销门店官方核实", "Official verification revoked"),
                tint: Theme.sage
            )
            dismiss()
        } catch {
            handleMutationError(error, scope: scope)
        }
    }

    private func handleMutationError(_ error: Error, scope: AdminSpotMutationScope) {
        guard scope.isStillValid(
            currentAccountId: session.currentUserId,
            currentSessionGeneration: remote.api.sessionGeneration
        ) else {
            return
        }
        if AdminSpotWorkbenchState.isForbiddenError(error) {
            dismiss()
            onAccessRevoked(scope)
            return
        }
        let message = (error as? APIError)?.errorDescription ?? error.localizedDescription
        validationMessage = message
        session.showToast(
            icon: "exclamationmark.triangle.fill",
            text: session.t("操作失败：\(message)", "Action failed: \(message)"),
            tint: Theme.accentHeart
        )
    }
}

// MARK: - Subviews

private struct EditorSpotHeaderCard: View {
    let spot: AdminCuratedSpotDto
    let isChinese: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: Theme.Spacing.sm) {
                Text(spot.name)
                    .font(Theme.Typography.title)
                    .foregroundStyle(Theme.inkPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Label(spot.categoryDisplayName(isChinese: isChinese), systemImage: spot.categorySymbolName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.action)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Theme.tint, in: Capsule())
            }

            if let address = spot.address?.trimmingCharacters(in: .whitespacesAndNewlines), !address.isEmpty {
                Text(address)
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.inkSecondary)
            }

            if let metaLine = spot.verificationPresentation.verifiedMetaLine(isChinese: isChinese) {
                Text(metaLine)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.action)
            }
        }
        .padding(Theme.Spacing.base)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Theme.card,
            in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        )
        .mettageCardShadow()
    }
}

private struct EditorPublishStatusCard: View {
    let status: AdminSpotPublishStatus?
    let isUpdating: Bool
    let isDisabled: Bool
    let isChinese: Bool
    let onToggleStatus: (AdminSpotPublishStatus) -> Void

    var body: some View {
        let isApproved = status == .approved
        let targetStatus: AdminSpotPublishStatus = isApproved ? .pending : .approved

        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Text(isChinese ? "公开审核状态" : "Publish Status")
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.inkPrimary)
                Spacer()
                if let status {
                    Text(status.label(isChinese: isChinese))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isApproved ? Theme.action : Theme.honey)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            isApproved ? Theme.tint : Theme.honey.opacity(0.16),
                            in: Capsule()
                        )
                }
            }

            Text(
                isChinese
                    ? "审核公开状态独立于核实规则，切换公开状态不会修改或自动生成核实信息。"
                    : "Publish status is independent from official verification and never writes verification rules."
            )
            .font(.system(size: 12, weight: .regular))
            .foregroundStyle(Theme.inkSecondary)

            Button {
                onToggleStatus(targetStatus)
            } label: {
                HStack(spacing: 6) {
                    if isUpdating {
                        ProgressView()
                            .tint(isApproved ? Theme.inkPrimary : .white)
                    } else {
                        Image(systemName: isApproved ? "arrow.uturn.backward.circle" : "checkmark.circle.fill")
                        Text(
                            isApproved
                                ? (isChinese ? "退回待审" : "Return to Pending")
                                : (isChinese ? "通过公开" : "Approve & Publish")
                        )
                    }
                }
                .font(Theme.Typography.label)
                .foregroundStyle(isApproved ? Theme.inkPrimary : .white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(
                    isApproved ? Theme.surfaceMuted : Theme.hero,
                    in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                )
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.98))
            .disabled(isDisabled)
        }
        .padding(Theme.Spacing.base)
        .background(
            Theme.card,
            in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        )
        .mettageCardShadow()
    }
}

private struct EditorMultiSelectGroup<Option: Identifiable & Hashable>: View {
    let title: String
    let options: [Option]
    let selected: Set<Option>
    let label: (Option) -> String
    let onToggle: (Option) -> Void

    private let columns = [
        GridItem(.adaptive(minimum: 98), spacing: Theme.Spacing.sm)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text(title)
                .font(Theme.Typography.label)
                .foregroundStyle(Theme.inkPrimary)

            LazyVGrid(columns: columns, alignment: .leading, spacing: Theme.Spacing.sm) {
                ForEach(options) { option in
                    let isSelected = selected.contains(option)
                    Button {
                        onToggle(option)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 12.5, weight: .semibold))
                            Text(label(option))
                                .font(Theme.Typography.metaSemibold)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        .foregroundStyle(isSelected ? .white : Theme.inkPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            isSelected ? Theme.action : Theme.canvas,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(isSelected ? Theme.action : Theme.hairline, lineWidth: 1)
                        )
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.97))
                }
            }
        }
    }
}

private struct EditorSingleSelectGroup<Option: Identifiable & Equatable>: View {
    let title: String
    let options: [Option]
    let selected: Option?
    let label: (Option) -> String
    let onSelect: (Option) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text(title)
                .font(Theme.Typography.label)
                .foregroundStyle(Theme.inkPrimary)

            VStack(spacing: Theme.Spacing.sm) {
                ForEach(options) { option in
                    let isSelected = selected == option
                    Button {
                        onSelect(option)
                    } label: {
                        HStack {
                            Text(label(option))
                                .font(Theme.Typography.metaSemibold)
                                .foregroundStyle(isSelected ? .white : Theme.inkPrimary)
                            Spacer()
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(isSelected ? .white : Theme.inkTertiary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(
                            isSelected ? Theme.action : Theme.canvas,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(isSelected ? Theme.action : Theme.hairline, lineWidth: 1)
                        )
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.98))
                }
            }
        }
    }
}

private struct EditorClinicFieldsSection: View {
    @Binding var draft: AdminSpotVerificationFormDraft
    let isChinese: Bool
    let onMutate: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Rectangle().fill(Theme.hairline).frame(height: 0.5)

            Text(isChinese ? "宠物医院专属信息" : "Veterinary Clinic Details")
                .font(Theme.Typography.label)
                .foregroundStyle(Theme.action)

            EditorMultiSelectGroup(
                title: isChinese ? "接诊宠种" : "Accepted Species",
                options: SpotClinicSpecies.allCases,
                selected: draft.selectedClinicSpecies,
                label: { $0.label(isChinese: isChinese) },
                onToggle: { species in
                    draft.toggleClinicSpecies(species)
                    onMutate()
                }
            )

            VStack(alignment: .leading, spacing: 6) {
                Text(isChinese ? "专科擅长（逗号或顿号分隔）" : "Specialties (comma-separated)")
                    .font(Theme.Typography.metaSemibold)
                    .foregroundStyle(Theme.inkPrimary)
                TextField(
                    isChinese ? "例如：猫科、骨科、24小时急诊" : "e.g. Feline, Orthopedics, 24h ER",
                    text: $draft.clinicSpecialtiesText
                )
                .font(Theme.Typography.body)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Theme.hairline, lineWidth: 1)
                )
                .onChange(of: draft.clinicSpecialtiesText) { _, _ in onMutate() }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(isChinese ? "接诊 / 营业时间" : "Clinic Hours")
                    .font(Theme.Typography.metaSemibold)
                    .foregroundStyle(Theme.inkPrimary)
                TextField(
                    isChinese ? "例如：每日 09:00 - 21:00（夜间急诊）" : "e.g. Daily 09:00 - 21:00",
                    text: $draft.clinicHours
                )
                .font(Theme.Typography.body)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Theme.hairline, lineWidth: 1)
                )
                .onChange(of: draft.clinicHours) { _, _ in onMutate() }
            }
        }
    }
}

private struct EditorVerifierAndNoteSection: View {
    @Binding var verifiedBy: String
    @Binding var note: String
    let isChinese: Bool
    let onMutate: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Rectangle().fill(Theme.hairline).frame(height: 0.5)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(isChinese ? "核实方名称（可选）" : "Verifier Name (Optional)")
                        .font(Theme.Typography.metaSemibold)
                        .foregroundStyle(Theme.inkPrimary)
                    Spacer()
                    Text("\(verifiedBy.trimmingCharacters(in: .whitespacesAndNewlines).count)/\(AdminSpotVerificationFormDraft.maxVerifiedByLength)")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(
                            verifiedBy.trimmingCharacters(in: .whitespacesAndNewlines).count > AdminSpotVerificationFormDraft.maxVerifiedByLength
                                ? Theme.accentHeart
                                : Theme.inkTertiary
                        )
                }

                TextField(
                    isChinese ? "例如：Metvage 运营核实" : "e.g. Metvage Editorial Team",
                    text: $verifiedBy
                )
                .font(Theme.Typography.body)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Theme.hairline, lineWidth: 1)
                )
                .onChange(of: verifiedBy) { _, _ in onMutate() }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(isChinese ? "核实补充说明（可选）" : "Verification Note (Optional)")
                    .font(Theme.Typography.metaSemibold)
                    .foregroundStyle(Theme.inkPrimary)
                TextField(
                    isChinese ? "例如：大型犬可坐户外花园，室内请系牵引绳" : "e.g. Large dogs welcome on patio; leash required indoors",
                    text: $note,
                    axis: .vertical
                )
                .lineLimit(3...5)
                .font(Theme.Typography.body)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Theme.hairline, lineWidth: 1)
                )
                .onChange(of: note) { _, _ in onMutate() }
            }
        }
    }
}
