import SwiftUI

struct AdminSpotVerificationWorkbenchView: View {
    let session: AppSession
    let remote: RemoteDataRepository

    @Environment(\.dismiss) private var dismiss
    @State private var state = AdminSpotWorkbenchState()
    @State private var editingSpot: AdminCuratedSpotDto?
    @State private var hasTriggeredRevocationExit: Bool = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                summaryHeaderSection
                searchAndFilterSection
                errorBannerSection
                spotListSection
            }
            .padding(.horizontal, Theme.Spacing.base)
            .padding(.top, Theme.Spacing.md)
            .padding(.bottom, Theme.Spacing.xl)
        }
        .background(Theme.canvas.ignoresSafeArea())
        .navigationTitle(session.t("门店核实工作台", "Spot Verification"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .refreshable {
            await loadSpots(reset: true)
        }
        .onAppear {
            session.pushDetail()
        }
        .onDisappear {
            session.popDetail()
        }
        .onChange(of: session.currentUserId, initial: true) { _, newUserId in
            handleAccountOrRoleChange(userId: newUserId, isAdmin: session.isCurrentUserAdmin)
        }
        .onChange(of: session.isCurrentUserAdmin) { _, isAdmin in
            if !isAdmin {
                state.handleAccessRevoked()
                editingSpot = nil
                if !hasTriggeredRevocationExit {
                    hasTriggeredRevocationExit = true
                    dismiss()
                }
            }
        }
        .sheet(item: $editingSpot) { spot in
            AdminSpotVerificationEditorSheet(
                spot: spot,
                session: session,
                remote: remote,
                onSpotUpdated: { updated, scope in
                    let applied = state.applySpotMutation(
                        updated,
                        scope: scope,
                        currentAccountId: session.currentUserId,
                        currentSessionGeneration: remote.api.sessionGeneration
                    )
                    if applied {
                        triggerReload()
                    }
                },
                onAccessRevoked: { scope in
                    let outcome = state.applyMutationError(
                        isForbidden: true,
                        scope: scope,
                        currentAccountId: session.currentUserId,
                        currentSessionGeneration: remote.api.sessionGeneration
                    )
                    if outcome == .accessRevoked {
                        handleForbiddenRevocation()
                    }
                }
            )
        }
    }

    // MARK: - Sections

    @ViewBuilder
    private var summaryHeaderSection: some View {
        AdminWorkbenchSummaryBar(
            summary: state.summary,
            isChinese: session.isChinese
        )
    }

    @ViewBuilder
    private var searchAndFilterSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            AdminWorkbenchSearchBar(
                query: $state.searchDraft,
                isChinese: session.isChinese,
                onSubmit: {
                    state.commitSearchDraft()
                    triggerReload()
                },
                onClear: {
                    state.clearSearch()
                    triggerReload()
                }
            )

            AdminWorkbenchFilterRow(
                options: AdminSpotStatusFilter.allCases,
                selected: state.statusFilter,
                label: { $0.label(isChinese: session.isChinese) },
                onSelect: { option in
                    guard state.statusFilter != option else { return }
                    session.hapticSelectionCount &+= 1
                    state.statusFilter = option
                    triggerReload()
                }
            )

            AdminWorkbenchFilterRow(
                options: AdminSpotVerifiedFilter.allCases,
                selected: state.verifiedFilter,
                label: { $0.label(isChinese: session.isChinese) },
                onSelect: { option in
                    guard state.verifiedFilter != option else { return }
                    session.hapticSelectionCount &+= 1
                    state.verifiedFilter = option
                    triggerReload()
                }
            )
        }
    }

    @ViewBuilder
    private var errorBannerSection: some View {
        if let message = state.errorMessage {
            AdminWorkbenchErrorBanner(
                message: message,
                retryLabel: session.t("重试", "Retry"),
                onRetry: { triggerReload() }
            )
        }
    }

    @ViewBuilder
    private var spotListSection: some View {
        if state.isLoading && state.spots.isEmpty {
            VStack(spacing: Theme.Spacing.md) {
                ProgressView()
                    .tint(Theme.action)
                Text(session.t("正在加载门店列表…", "Loading curated spots…"))
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.inkSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 48)
        } else if state.spots.isEmpty {
            AdminWorkbenchEmptyView(isChinese: session.isChinese)
        } else {
            LazyVStack(spacing: Theme.Spacing.md) {
                ForEach(state.spots) { spot in
                    AdminWorkbenchSpotRowCard(
                        spot: spot,
                        isChinese: session.isChinese,
                        onTap: {
                            session.hapticSelectionCount &+= 1
                            editingSpot = spot
                        }
                    )
                }

                if state.hasMore {
                    loadMoreButton
                }
            }
        }
    }

    @ViewBuilder
    private var loadMoreButton: some View {
        Button {
            Task { await loadSpots(reset: false) }
        } label: {
            HStack(spacing: 8) {
                if state.isLoadingMore {
                    ProgressView()
                        .tint(Theme.action)
                } else {
                    Text(session.t("加载更多门店", "Load More Spots"))
                        .font(Theme.Typography.label)
                        .foregroundStyle(Theme.action)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(Theme.tint, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.98))
        .disabled(state.isLoadingMore)
    }

    // MARK: - Actions

    private func handleAccountOrRoleChange(userId: UUID?, isAdmin: Bool) {
        state.resetForAccountChange(to: userId)
        editingSpot = nil
        guard userId != nil, isAdmin else {
            if !hasTriggeredRevocationExit {
                hasTriggeredRevocationExit = true
                dismiss()
            }
            return
        }
        hasTriggeredRevocationExit = false
        triggerReload()
    }

    private func triggerReload() {
        Task {
            await loadSpots(reset: true)
        }
    }

    private func loadSpots(reset: Bool) async {
        guard let accountId = session.currentUserId, session.isCurrentUserAdmin else {
            handleForbiddenRevocation()
            return
        }
        let capturedSessionGen = remote.api.sessionGeneration
        let statusToSend = state.statusFilter
        let verifiedToSend = state.verifiedFilter
        let categoryToSend = state.categoryFilter
        let queryToSend = state.trimmedCommittedSearchQuery
        let cursorToSend = reset ? nil : state.nextCursor
        guard let token = state.beginLoad(reset: reset, accountId: accountId) else {
            return
        }

        do {
            let response = try await remote.fetchAdminMapSpots(
                status: statusToSend,
                verified: verifiedToSend,
                category: categoryToSend,
                query: queryToSend,
                limit: 20,
                cursor: cursorToSend
            )
            guard session.currentUserId == accountId,
                  remote.api.sessionGeneration == capturedSessionGen else {
                return
            }
            _ = state.applyPage(response, reset: reset, token: token)
        } catch {
            if error is CancellationError {
                return
            }
            guard session.currentUserId == accountId,
                  remote.api.sessionGeneration == capturedSessionGen else {
                return
            }
            let outcome = state.applyError(error, token: token, isChinese: session.isChinese)
            if outcome == .accessRevoked {
                handleForbiddenRevocation()
            }
        }
    }

    private func handleForbiddenRevocation() {
        state.handleAccessRevoked()
        editingSpot = nil
        session.clearCurrentUserRole()
        guard !hasTriggeredRevocationExit else { return }
        hasTriggeredRevocationExit = true
        session.showToast(
            icon: "lock.shield.fill",
            text: session.t("管理员权限已变更，已退出工作台", "Admin access has changed. Returning to settings."),
            tint: Theme.accentHeart
        )
        dismiss()
    }
}

// MARK: - Subviews

private struct AdminWorkbenchSummaryBar: View {
    let summary: AdminMapSpotsSummaryDto
    let isChinese: Bool

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            SummaryMetricTile(
                title: isChinese ? "总门店" : "Total",
                value: summary.total,
                accentColor: Theme.inkPrimary
            )
            SummaryMetricTile(
                title: isChinese ? "待审核" : "Pending",
                value: summary.pendingCount,
                accentColor: Theme.honey
            )
            SummaryMetricTile(
                title: isChinese ? "已公开" : "Approved",
                value: summary.approvedCount,
                accentColor: Theme.hero
            )
            SummaryMetricTile(
                title: isChinese ? "已核实" : "Verified",
                value: summary.verifiedCount,
                accentColor: Theme.action
            )
        }
    }
}

private struct SummaryMetricTile: View {
    let title: String
    let value: Int
    let accentColor: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(value)")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(accentColor)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.inkSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            Theme.card,
            in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 1)
        )
    }
}

private struct AdminWorkbenchSearchBar: View {
    @Binding var query: String
    let isChinese: Bool
    let onSubmit: () -> Void
    let onClear: () -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.inkSecondary)

            TextField(
                isChinese ? "搜索店名、地址或核实方…" : "Search name, address, or verifier…",
                text: $query
            )
            .font(Theme.Typography.body)
            .foregroundStyle(Theme.inkPrimary)
            .submitLabel(.search)
            .onSubmit(onSubmit)

            if !query.isEmpty {
                Button(action: onClear) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.inkTertiary)
                }
                .buttonStyle(.plain)
            }

            Button(action: onSubmit) {
                Text(isChinese ? "搜索" : "Search")
                    .font(Theme.Typography.metaSemibold)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Theme.action, in: Capsule())
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.96))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            Theme.card,
            in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 1)
        )
    }
}

private struct AdminWorkbenchFilterRow<Option: Identifiable & Equatable>: View {
    let options: [Option]
    let selected: Option
    let label: (Option) -> String
    let onSelect: (Option) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Spacing.sm) {
                ForEach(options) { option in
                    let isSelected = option == selected
                    Button {
                        onSelect(option)
                    } label: {
                        Text(label(option))
                            .font(Theme.Typography.metaSemibold)
                            .foregroundStyle(isSelected ? .white : Theme.inkPrimary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(
                                isSelected ? Theme.action : Theme.pillUnselected,
                                in: Capsule()
                            )
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.96))
                }
            }
        }
    }
}

private struct AdminWorkbenchErrorBanner: View {
    let message: String
    let retryLabel: String
    let onRetry: () -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Theme.accentHeart)
            Text(message)
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.inkPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(retryLabel, action: onRetry)
                .font(Theme.Typography.metaSemibold)
                .foregroundStyle(Theme.action)
        }
        .padding(12)
        .background(
            Theme.card,
            in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                .strokeBorder(Theme.accentHeart.opacity(0.35), lineWidth: 1)
        )
    }
}

private struct AdminWorkbenchEmptyView: View {
    let isChinese: Bool

    var body: some View {
        VStack(spacing: Theme.Spacing.sm) {
            Image(systemName: "mappin.slash.circle")
                .font(.system(size: 32, weight: .medium))
                .foregroundStyle(Theme.inkTertiary)
            Text(isChinese ? "当前筛选下暂无门店" : "No Matching Spots")
                .font(Theme.Typography.title)
                .foregroundStyle(Theme.inkPrimary)
            Text(isChinese ? "尝试切换审核状态、核实筛选条件或清空关键词。" : "Try adjusting filters or clearing your search query.")
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.inkSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .padding(.horizontal, Theme.Spacing.lg)
        .background(
            Theme.card,
            in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        )
    }
}

private struct AdminWorkbenchSpotRowCard: View {
    let spot: AdminCuratedSpotDto
    let isChinese: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                headerRow
                addressAndMetaRow
                verificationPreviewRow
            }
            .padding(Theme.Spacing.base)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                Theme.card,
                in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .strokeBorder(
                        spot.isOfficiallyVerified ? Theme.hero.opacity(0.28) : Theme.hairline,
                        lineWidth: 1
                    )
            )
            .mettageCardShadow()
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.985))
    }

    private var headerRow: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.sm) {
            VStack(alignment: .leading, spacing: 4) {
                Text(spot.name)
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.inkPrimary)
                    .multilineTextAlignment(.leading)

                HStack(spacing: 6) {
                    Label(spot.categoryDisplayName(isChinese: isChinese), systemImage: spot.categorySymbolName)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.inkSecondary)

                    if let status = spot.publishStatus {
                        Text(status.label(isChinese: isChinese))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(status == .approved ? Theme.action : Theme.honey)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(
                                (status == .approved ? Theme.tint : Theme.honey.opacity(0.16)),
                                in: Capsule()
                            )
                    }
                }
            }

            Spacer(minLength: 8)

            verificationBadge
        }
    }

    private var verificationBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: spot.isOfficiallyVerified ? "checkmark.seal.fill" : "clock.badge.questionmark")
                .font(.system(size: 11.5, weight: .semibold))
            Text(
                spot.isOfficiallyVerified
                    ? (isChinese ? "已核实" : "Verified")
                    : (isChinese ? "待核实" : "Unverified")
            )
            .font(.system(size: 12, weight: .semibold))
        }
        .foregroundStyle(spot.isOfficiallyVerified ? .white : Theme.inkSecondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            spot.isOfficiallyVerified ? Theme.action : Theme.surfaceMuted,
            in: Capsule()
        )
    }

    @ViewBuilder
    private var addressAndMetaRow: some View {
        if let address = spot.address?.trimmingCharacters(in: .whitespacesAndNewlines), !address.isEmpty {
            Text(address)
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.inkSecondary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }

        HStack(spacing: Theme.Spacing.md) {
            if spot.reviewCount > 0, let rating = spot.averageRating {
                Label(
                    String(format: "%.1f (%d)", rating, spot.reviewCount),
                    systemImage: "star.fill"
                )
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.honey)
            } else {
                Text(isChinese ? "暂无评价" : "No reviews")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(Theme.inkTertiary)
            }

            Spacer()

            Text(isChinese ? "点击审核/编辑" : "Tap to Review")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.action)
        }
    }

    @ViewBuilder
    private var verificationPreviewRow: some View {
        let presentation = spot.verificationPresentation
        if case .verified = presentation {
            let summaryLine = presentation.detailRows(isChinese: isChinese)
                .prefix(2)
                .map { "\($0.label)：\($0.value)" }
                .joined(separator: " · ")
            if !summaryLine.isEmpty {
                Text(summaryLine)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.action)
                    .lineLimit(2)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        Theme.tint.opacity(0.65),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
            }
        }
    }
}
