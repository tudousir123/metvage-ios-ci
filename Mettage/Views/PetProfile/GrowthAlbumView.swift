import SwiftUI
import Photos
import Nuke
import UIKit

enum AlbumPeriodMode: String, CaseIterable, Identifiable {
    case monthly
    case yearly

    var id: String { rawValue }
}

private struct AlbumPeriod: Identifiable, Hashable {
    let id: String
    let title: String
    let shortTitle: String
    let code: String
    let latestDate: Date
}

private struct AlbumEntry: Identifiable {
    let id: String
    let outputSource: AlbumOutputRecheck.Post
    let media: PostMediaItem?
    let date: Date
    let caption: String
}

private struct AlbumPage: Identifiable {
    let id: Int
    let entries: [AlbumEntry]
}

private struct IdentifiableShareImage: Identifiable {
    let id = UUID()
    let image: UIImage
}

/// Automatic monthly & yearly Growth Electronic Photo Album for a pet.
struct GrowthAlbumView: View {
    let pet: Pet
    let posts: [Post]
    let session: AppSession
    let repo: DataRepository
    var isPushedDetail: Bool = true

    @Environment(\.dismiss) private var dismiss

    @State private var periodMode: AlbumPeriodMode = .monthly
    @State private var milestoneFilter: AlbumMilestoneFilter = .all
    @State private var selectedPeriodId: String?
    @State private var currentPageIndex: Int = 0
    @State private var excludedPostIds: Set<UUID> = []
    @State private var showCurateSheet: Bool = false
    @State private var showFamilyCoEditSheet: Bool = false
    @State private var isExporting: Bool = false
    @State private var isPreparingShare: Bool = false
    @State private var shareItem: IdentifiableShareImage?
    @State private var albumOutputGeneration: UInt = 0

    // GrowthAlbumView: publish the CURRENT body selection to shared @State.
    // An old async self must never recompute it from captured let pet/posts.
    @State private var outputSelectionGeneration: UInt = 0
    @State private var renderedOutputSelection: AlbumOutputSelection?
    @State private var albumIsVisible = false

    private func invalidateOutputSelection() {
        outputSelectionGeneration &+= 1
        renderedOutputSelection = nil
    }

    private func recordRenderedOutputSelection(_ candidate: AlbumOutputSelection?) {
        guard albumIsVisible, let candidate else {
            if renderedOutputSelection != nil { invalidateOutputSelection() }
            return
        }
        if let previous = renderedOutputSelection,
           !previous.sameSelection(as: candidate) {
            outputSelectionGeneration &+= 1
        }
        renderedOutputSelection = candidate.withGeneration(outputSelectionGeneration)
    }

    // Use this wrapper for EVERY existing @State selection-control binding
    // (page, period, mode and excluded IDs); call invalidateOutputSelection()
    // before any direct mutation of those controls too. This records A→B→A
    // even when SwiftUI coalesces intermediate body renders.
    private func invalidatingSelection<Value: Equatable>(
        _ binding: Binding<Value>
    ) -> Binding<Value> {
        Binding(
            get: { binding.wrappedValue },
            set: { value in
                guard binding.wrappedValue != value else { return }
                invalidateOutputSelection()
                binding.wrappedValue = value
            }
        )
    }

    private func captureOutputTap(
        candidate: AlbumOutputSelection?
    ) -> AlbumOutputSelection? {
        guard albumIsVisible, let candidate,
              let current = renderedOutputSelection,
              current.sameSelection(as: candidate) else { return nil }
        return current
    }

    private func selectionStillCurrent(_ tapped: AlbumOutputSelection) -> Bool {
        AlbumOutputSelection.shouldFinish(
            started: tapped, now: renderedOutputSelection
        )
    }

    var body: some View {
        let milestonePosts = filteredByMilestone(posts)
        let periods = availablePeriods(from: milestonePosts)
        let activePeriod = periods.first(where: { $0.id == selectedPeriodId }) ?? periods.first
        let periodPosts = postsInPeriod(activePeriod, from: milestonePosts)
        let includedPosts = periodPosts.filter { !excludedPostIds.contains($0.id) }
        let pages = buildPages(from: includedPosts)
        let safePageIndex = pages.isEmpty ? 0 : min(currentPageIndex, pages.count - 1)
        let currentPage = pages.indices.contains(safePageIndex) ? pages[safePageIndex] : nil
        let selectionModeKey = milestoneFilter == .all
            ? periodMode.rawValue
            : "\(periodMode.rawValue)#\(milestoneFilter.rawValue)"
        let outputCandidate: AlbumOutputSelection? = currentPage.flatMap { page in
            guard let activePeriod else { return nil }
            return AlbumOutputSelection(
                petId: pet.id,
                periodModeRaw: selectionModeKey,
                activePeriodId: activePeriod.id,
                pageIndex: safePageIndex,
                entryIds: page.entries.map(\.id),
                excludedPostIds: excludedPostIds,
                generation: 0 // Replaced by the shared generation when published.
            )
        }

        VStack(spacing: 0) {
            topNavigationBar(
                activePeriod: activePeriod,
                currentPage: currentPage,
                outputCandidate: outputCandidate,
                hasPosts: !periodPosts.isEmpty
            )

            ScrollView(showsIndicators: false) {
                VStack(spacing: Theme.Spacing.base) {
                    modeSegmentedControl

                    milestoneFilterStrip

                    if !periods.isEmpty {
                        periodPillStrip(periods: periods, activePeriod: activePeriod)
                    }

                    VStack(spacing: 6) {
                        summaryCountPill(count: includedPosts.count)
                        if let recap = AlbumDayRecap.make(
                            dates: includedPosts.map(\.createdAt),
                            isOwner: session.isLoggedIn && session.currentUserId == pet.ownerId,
                            calendar: .current
                        ) {
                            albumDayRecapView(recap)
                        }
                    }

                    if let activePeriod, let currentPage {
                        albumPageCard(period: activePeriod, page: currentPage)
                            .padding(.horizontal, Theme.Spacing.base)

                        pageNavigationControls(
                            currentIndex: safePageIndex,
                            totalPages: pages.count
                        )
                    } else if !periodPosts.isEmpty {
                        allExcludedEmptyCard
                            .padding(.horizontal, Theme.Spacing.base)
                    } else if milestoneFilter != .all && !posts.isEmpty {
                        noMilestoneMatchesEmptyCard
                            .padding(.horizontal, Theme.Spacing.base)
                    } else {
                        noMomentsEmptyCard
                            .padding(.horizontal, Theme.Spacing.base)
                    }

                    if !periodPosts.isEmpty {
                        curateButton(includedCount: includedPosts.count, totalCount: periodPosts.count)
                            .padding(.horizontal, Theme.Spacing.base)
                    }
                }
                .padding(.top, Theme.Spacing.sm)
                .padding(.bottom, Theme.Spacing.lg)
            }
        }
        .background(Theme.canvas.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            bottomActionBar(activePeriod: activePeriod, currentPage: currentPage, outputCandidate: outputCandidate)
        }
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            if isPushedDetail {
                session.pushDetail()
            }
            if selectedPeriodId == nil {
                invalidatingSelection($selectedPeriodId).wrappedValue = availablePeriods(
                    from: filteredByMilestone(posts)
                ).first?.id
            }
            albumIsVisible = true
            recordRenderedOutputSelection(outputCandidate)
        }
        .onChange(of: outputCandidate) { _, current in
            recordRenderedOutputSelection(current)
        }
        .onChange(of: outputSelectionGeneration) { _, _ in
            recordRenderedOutputSelection(outputCandidate)
        }
        .onDisappear {
            albumIsVisible = false
            invalidateOutputSelection()
            albumOutputGeneration &+= 1
            if isPushedDetail {
                session.popDetail()
            }
        }
        .onChange(of: periodMode) { _, _ in
            invalidatingSelection($selectedPeriodId).wrappedValue = availablePeriods(
                from: filteredByMilestone(posts)
            ).first?.id
            invalidatingSelection($currentPageIndex).wrappedValue = 0
        }
        .onChange(of: milestoneFilter) { _, _ in
            invalidatingSelection($selectedPeriodId).wrappedValue = availablePeriods(
                from: filteredByMilestone(posts)
            ).first?.id
            invalidatingSelection($currentPageIndex).wrappedValue = 0
        }
        .onChange(of: selectedPeriodId) { _, _ in
            invalidatingSelection($currentPageIndex).wrappedValue = 0
        }
        .sheet(isPresented: $showCurateSheet) {
            if let activePeriod {
                AlbumCurateSheet(
                    periodTitle: activePeriod.title,
                    posts: periodPosts,
                    excludedPostIds: invalidatingSelection($excludedPostIds),
                    session: session
                )
            }
        }
        .sheet(item: $shareItem) { item in
            AlbumShareSheet(items: [item.image])
                .ignoresSafeArea()
        }
        .sheet(isPresented: $showFamilyCoEditSheet) {
            FamilyCoEditSheetView(pet: pet, session: session, repo: repo)
        }
    }

    // MARK: - Top Navigation Bar

    private func topNavigationBar(
        activePeriod: AlbumPeriod?,
        currentPage: AlbumPage?,
        outputCandidate: AlbumOutputSelection?,
        hasPosts: Bool
    ) -> some View {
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

            Spacer()

            Text(session.t("成长相册", "Growth Album"))
                .font(Theme.Typography.title)
                .foregroundStyle(Theme.inkPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)

            Spacer()

            HStack(spacing: Theme.Spacing.sm) {
                familyCoEditToolbarButton

                Menu {
                    if hasPosts {
                        Button {
                            showCurateSheet = true
                        } label: {
                            Label(session.t("调整入选照片", "Curate Photos"), systemImage: "photo.on.rectangle.angled")
                        }
                    }
                    if let activePeriod, let currentPage {
                        Button {
                            guard let tapped = captureOutputTap(candidate: outputCandidate) else { return }
                            Task {
                                await exportCurrentPage(period: activePeriod, page: currentPage, tappedSelection: tapped)
                            }
                        } label: {
                            Label(session.t("保存到手机相册", "Save to Photos"), systemImage: "square.and.arrow.down")
                        }
                        Button {
                            guard let tapped = captureOutputTap(candidate: outputCandidate) else { return }
                            Task {
                                await shareCurrentPage(period: activePeriod, page: currentPage, tappedSelection: tapped)
                            }
                        } label: {
                            Label(session.t("分享当前页", "Share Page"), systemImage: "square.and.arrow.up")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.inkPrimary)
                        .frame(width: 40, height: 40)
                        .background(Theme.card, in: Circle())
                        .mettageCardShadow()
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.94))
            }
        }
        .padding(.horizontal, Theme.Spacing.base)
        .padding(.vertical, Theme.Spacing.sm)
    }

    private var familyCoEditToolbarButton: some View {
        Button {
            session.hapticSelectionCount &+= 1
            showFamilyCoEditSheet = true
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "person.2.fill")
                    .font(.system(size: 12, weight: .semibold))
                Text(session.t("家人共编", "Family"))
                    .font(Theme.Typography.metaSemibold)
                    .lineLimit(1)
            }
            .foregroundStyle(Theme.action)
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(Theme.card, in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(Theme.action.opacity(0.22), lineWidth: 1)
            )
            .mettageCardShadow()
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.95))
        .accessibilityLabel(session.t("家庭成员共编相册", "Family Co-Edit Album"))
    }

    // MARK: - Mode & Period Selectors

    private var modeSegmentedControl: some View {
        HStack(spacing: 4) {
            modeSegmentPill(.monthly, title: session.t("月度", "Monthly"))
            modeSegmentPill(.yearly, title: session.t("年度", "Yearly"))
        }
        .padding(4)
        .background(Theme.surfaceMuted, in: Capsule())
        .frame(maxWidth: 260)
        .padding(.horizontal, Theme.Spacing.base)
    }

    private func modeSegmentPill(_ mode: AlbumPeriodMode, title: String) -> some View {
        let isSelected = periodMode == mode
        return Button {
            session.hapticSelectionCount &+= 1
            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                invalidatingSelection($periodMode).wrappedValue = mode
            }
        } label: {
            Text(title)
                .font(Theme.Typography.label)
                .foregroundStyle(isSelected ? .white : Theme.inkSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(isSelected ? Theme.action : Color.clear, in: Capsule())
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.97))
    }

    private var milestoneFilterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Spacing.sm) {
                ForEach(AlbumMilestoneFilter.allCases) { item in
                    let isSelected = milestoneFilter == item
                    Button {
                        session.hapticSelectionCount &+= 1
                        withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                            invalidatingSelection($milestoneFilter).wrappedValue = item
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: item.symbolName)
                                .font(.system(size: 12, weight: .semibold))
                            Text(item.title(isChinese: session.isChinese))
                                .font(Theme.Typography.metaSemibold)
                                .lineLimit(1)
                        }
                        .foregroundStyle(isSelected ? .white : Theme.inkSecondary)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                        .background(
                            isSelected ? Theme.action : Theme.surfaceMuted,
                            in: Capsule()
                        )
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.96))
                }
            }
            .padding(.horizontal, Theme.Spacing.base)
        }
    }

    private func periodPillStrip(periods: [AlbumPeriod], activePeriod: AlbumPeriod?) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Spacing.sm) {
                ForEach(periods) { period in
                    let isSelected = period.id == activePeriod?.id
                    Button {
                        session.hapticSelectionCount &+= 1
                        withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                            invalidatingSelection($selectedPeriodId).wrappedValue = period.id
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "calendar")
                                .font(.system(size: 13, weight: .medium))
                            Text(period.title)
                                .font(Theme.Typography.label)
                                .lineLimit(1)
                        }
                        .foregroundStyle(isSelected ? Theme.action : Theme.inkSecondary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(
                            isSelected ? Theme.tint : Theme.surfaceMuted,
                            in: Capsule()
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(isSelected ? Theme.action.opacity(0.28) : Color.clear, lineWidth: 1)
                        )
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.96))
                }
            }
            .padding(.horizontal, Theme.Spacing.base)
        }
    }

    private func summaryCountPill(count: Int) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "pawprint.fill")
                .font(.system(size: 12, weight: .semibold))
            Text(session.t("已汇总 \(count) 个瞬间", "\(count) moments collected"))
                .font(Theme.Typography.metaSemibold)
                .monospacedDigit()
        }
        .foregroundStyle(Theme.action)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Theme.tint, in: Capsule())
    }

    @ViewBuilder
    private func albumDayRecapView(_ recap: AlbumDayRecap) -> some View {
        let first = recap.firstDay.formatted(
            .dateTime.year().month(.abbreviated).day()
        )
        let last = recap.lastDay.formatted(
            .dateTime.year().month(.abbreviated).day()
        )
        let englishCount = recap.dayCount == 1
            ? "1 day with memories"
            : "\(recap.dayCount) days with memories"

        VStack(spacing: 2) {
            Text(session.t("有记录的日子：\(recap.dayCount) 天", englishCount))
            Text(recap.firstDay == recap.lastDay ? first : "\(first) – \(last)")
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, Theme.Spacing.base)
        .font(.footnote)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Album Page Card

    private func albumPageCard(period: AlbumPeriod, page: AlbumPage) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(albumHeadline(period: period))
                    .font(Theme.Typography.title)
                    .foregroundStyle(Theme.inkPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Image(systemName: "pawprint.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.action)
                Spacer(minLength: 8)
                Text(period.code)
                    .font(Theme.Typography.meta)
                    .monospacedDigit()
                    .foregroundStyle(Theme.inkSecondary)
            }

            albumPhotoGrid(entries: page.entries)

            Rectangle()
                .fill(Theme.hairline)
                .frame(height: 0.5)

            HStack(spacing: Theme.Spacing.sm) {
                Text(pageCaption(for: page))
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.inkPrimary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "heart")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Theme.inkSecondary)
            }
            .padding(.top, 2)
        }
        .padding(Theme.Spacing.base)
        .background(
            Theme.card,
            in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 0.5)
        )
        .mettageCardShadow()
    }

    @ViewBuilder
    private func albumPhotoGrid(entries: [AlbumEntry]) -> some View {
        switch entries.count {
        case 1:
            let entry = entries[0]
            VStack(alignment: .leading, spacing: 5) {
                albumMediaTile(entry: entry)
                    .frame(maxWidth: .infinity)
                    .aspectRatio(1.22, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                Text(entry.date.dotYMD())
                    .font(Theme.Typography.meta)
                    .monospacedDigit()
                    .foregroundStyle(Theme.inkSecondary)
            }

        case 2:
            HStack(alignment: .top, spacing: Theme.Spacing.md) {
                ForEach(entries) { entry in
                    VStack(alignment: .leading, spacing: 5) {
                        albumMediaTile(entry: entry)
                            .frame(maxWidth: .infinity)
                            .aspectRatio(0.86, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        Text(entry.date.dotYMD())
                            .font(Theme.Typography.meta)
                            .monospacedDigit()
                            .foregroundStyle(Theme.inkSecondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }

        default:
            let hero = entries[0]
            let topRight = entries[1]
            let bottomRight = entries[2]

            GeometryReader { geo in
                let spacing: CGFloat = 10
                let totalWidth = max(geo.size.width - spacing, 120)
                let leftWidth = totalWidth * 0.56
                let rightWidth = totalWidth - leftWidth
                let cardHeight = max(210, min(280, geo.size.width * 0.80))
                let smallPhotoHeight = max(72, (cardHeight - 44) / 2)

                HStack(alignment: .top, spacing: spacing) {
                    VStack(alignment: .leading, spacing: 5) {
                        albumMediaTile(entry: hero)
                            .frame(width: leftWidth, height: max(140, cardHeight - 22))
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        Text(hero.date.dotYMD())
                            .font(Theme.Typography.meta)
                            .monospacedDigit()
                            .foregroundStyle(Theme.inkSecondary)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        VStack(alignment: .leading, spacing: 4) {
                            albumMediaTile(entry: topRight)
                                .frame(width: rightWidth, height: smallPhotoHeight)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            Text(topRight.date.dotYMD())
                                .font(Theme.Typography.meta)
                                .monospacedDigit()
                                .foregroundStyle(Theme.inkSecondary)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            albumMediaTile(entry: bottomRight)
                                .frame(width: rightWidth, height: smallPhotoHeight)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            Text(bottomRight.date.dotYMD())
                                .font(Theme.Typography.meta)
                                .monospacedDigit()
                                .foregroundStyle(Theme.inkSecondary)
                        }
                    }
                }
            }
            .aspectRatio(1.12, contentMode: .fit)
        }
    }

    @ViewBuilder
    private func albumMediaTile(entry: AlbumEntry) -> some View {
        if let media = entry.media {
            switch media.kind {
            case .localFile:
                Color.clear
                    .overlay(
                        MettageRemoteImage(
                            source: media.value,
                            role: .gridTile,
                            contentMode: .fill,
                            placeholder: {
                                ZStack {
                                    Theme.surfaceMuted
                                    ProgressView().tint(Theme.action)
                                }
                            },
                            failure: {
                                fallbackMediaTile(caption: entry.caption)
                            }
                        )
                    )
                    .clipped()

            case .remoteURL:
                let resolvedSource = MediaURLResolver.resolve(media.value)?.absoluteString ?? media.value
                Color.clear
                    .overlay(
                        MettageRemoteImage(
                            source: resolvedSource,
                            role: .gridTile,
                            contentMode: .fill,
                            placeholder: {
                                ZStack {
                                    Theme.surfaceMuted
                                    ProgressView().tint(Theme.action)
                                }
                            },
                            failure: {
                                fallbackMediaTile(caption: entry.caption)
                            }
                        )
                    )
                    .clipped()

            case .preset:
                if UIImage(named: media.value) != nil {
                    Color.clear
                        .overlay(
                            Image(media.value)
                                .resizable()
                                .scaledToFill()
                        )
                        .clipped()
                } else {
                    presetTile(key: media.value)
                }
            }
        } else {
            textMomentTile(entry: entry)
        }
    }

    private func presetTile(key: String) -> some View {
        let theme = PresetPhotoTheme.find(key)
        return ZStack(alignment: .bottomLeading) {
            LinearGradient(
                colors: theme.gradientHex.map { Color(hex: $0) },
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: theme.symbol)
                .font(.system(size: 40))
                .foregroundStyle(.white.opacity(0.26))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(12)
            Text(session.isChinese ? theme.titleZh : theme.titleEn)
                .font(Theme.Typography.metaSemibold)
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(10)
        }
    }

    private func textMomentTile(entry: AlbumEntry) -> some View {
        ZStack(alignment: .bottomLeading) {
            Theme.tint
            Image(systemName: "quote.opening")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(Theme.action.opacity(0.25))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(12)
            Text(entry.caption)
                .font(Theme.Typography.metaSemibold)
                .foregroundStyle(Theme.inkPrimary)
                .lineLimit(4)
                .padding(12)
        }
    }

    private func fallbackMediaTile(caption: String) -> some View {
        ZStack {
            Theme.surfaceMuted
            Image(systemName: "photo")
                .font(.title2)
                .foregroundStyle(Theme.inkTertiary)
        }
    }

    // MARK: - Pagination & Curation Controls

    private func pageNavigationControls(currentIndex: Int, totalPages: Int) -> some View {
        HStack(spacing: Theme.Spacing.lg) {
            Button {
                guard currentIndex > 0 else { return }
                session.hapticSelectionCount &+= 1
                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                    invalidatingSelection($currentPageIndex).wrappedValue = currentIndex - 1
                }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(currentIndex > 0 ? Theme.inkPrimary : Theme.inkTertiary)
                    .frame(width: 40, height: 40)
                    .background(Theme.card, in: Circle())
                    .mettageCardShadow()
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.94))
            .disabled(currentIndex <= 0)

            Text(String(format: "%02d / %02d", currentIndex + 1, max(1, totalPages)))
                .font(Theme.Typography.label)
                .monospacedDigit()
                .foregroundStyle(Theme.inkPrimary)

            Button {
                guard currentIndex + 1 < totalPages else { return }
                session.hapticSelectionCount &+= 1
                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                    invalidatingSelection($currentPageIndex).wrappedValue = currentIndex + 1
                }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(currentIndex + 1 < totalPages ? Theme.inkPrimary : Theme.inkTertiary)
                    .frame(width: 40, height: 40)
                    .background(Theme.card, in: Circle())
                    .mettageCardShadow()
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.94))
            .disabled(currentIndex + 1 >= totalPages)
        }
        .padding(.vertical, 2)
    }

    private func curateButton(includedCount: Int, totalCount: Int) -> some View {
        Button {
            session.hapticSelectionCount &+= 1
            showCurateSheet = true
        } label: {
            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.action)
                Text(session.t("调整入选照片", "Curate Photos"))
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.inkPrimary)
                Spacer()
                Text("\(includedCount)/\(totalCount)")
                    .font(Theme.Typography.meta)
                    .monospacedDigit()
                    .foregroundStyle(Theme.inkSecondary)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.inkSecondary)
            }
            .padding(.horizontal, Theme.Spacing.base)
            .padding(.vertical, 13)
            .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.98))
    }

    // MARK: - Empty States

    private var allExcludedEmptyCard: some View {
        VStack(spacing: Theme.Spacing.md) {
            Image(systemName: "photo.stack")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(Theme.action.opacity(0.8))
            Text(session.t("当前时段的照片都已取消入选", "All moments in this period are excluded"))
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkSecondary)
                .multilineTextAlignment(.center)
            Button {
                invalidatingSelection($excludedPostIds).wrappedValue = []
                invalidatingSelection($currentPageIndex).wrappedValue = 0
            } label: {
                Text(session.t("恢复全部入选", "Restore All"))
                    .font(Theme.Typography.label)
                    .foregroundStyle(.white)
                    .padding(.horizontal, Theme.Spacing.lg)
                    .padding(.vertical, 10)
                    .background(Theme.action, in: Capsule())
            }
            .buttonStyle(ScaleButtonStyle())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .padding(.horizontal, Theme.Spacing.base)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }

    private var noMilestoneMatchesEmptyCard: some View {
        VStack(spacing: Theme.Spacing.md) {
            Image(systemName: milestoneFilter.symbolName)
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(Theme.action.opacity(0.8))
            Text(
                session.t(
                    "暂无「\(milestoneFilter.title(isChinese: true))」相关记录",
                    "No \(milestoneFilter.title(isChinese: false)) moments yet"
                )
            )
            .font(Theme.Typography.title)
            .foregroundStyle(Theme.inkPrimary)
            .multilineTextAlignment(.center)
            Text(
                session.t(
                    "可以切换回「全部」查看所有成长瞬间，或在发帖时记录生日、到家或出游关键词。",
                    "Switch back to All to browse every memory, or add birthday, gotcha day, or outing notes in your posts."
                )
            )
            .font(Theme.Typography.body)
            .foregroundStyle(Theme.inkSecondary)
            .multilineTextAlignment(.center)
            Button {
                session.hapticSelectionCount &+= 1
                withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                    invalidatingSelection($milestoneFilter).wrappedValue = .all
                }
            } label: {
                Text(session.t("查看全部瞬间", "Show All Moments"))
                    .font(Theme.Typography.label)
                    .foregroundStyle(.white)
                    .padding(.horizontal, Theme.Spacing.lg)
                    .padding(.vertical, 10)
                    .background(Theme.action, in: Capsule())
            }
            .buttonStyle(ScaleButtonStyle())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
        .padding(.horizontal, Theme.Spacing.lg)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }

    private var noMomentsEmptyCard: some View {
        VStack(spacing: Theme.Spacing.md) {
            Image(systemName: "book.closed")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(Theme.action.opacity(0.8))
            Text(session.t("还没有可汇总的成长瞬间", "No moments to assemble yet"))
                .font(Theme.Typography.title)
                .foregroundStyle(Theme.inkPrimary)
            Text(session.t("发布带照片的成长记录后，系统会自动按月度与年度生成电子相册。", "Post pet photos and Mettage will automatically organize them by month and year."))
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 52)
        .padding(.horizontal, Theme.Spacing.lg)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }

    // MARK: - Bottom Action Bar

    private func bottomActionBar(
        activePeriod: AlbumPeriod?, currentPage: AlbumPage?, outputCandidate: AlbumOutputSelection?
    ) -> some View {
        let canAct = activePeriod != nil && currentPage != nil && !isExporting && !isPreparingShare

        return HStack(spacing: Theme.Spacing.md) {
            Button {
                guard let activePeriod, let currentPage else { return }
                guard let tapped = captureOutputTap(candidate: outputCandidate) else { return }
                Task {
                    await exportCurrentPage(period: activePeriod, page: currentPage, tappedSelection: tapped)
                }
            } label: {
                HStack(spacing: 6) {
                    if isExporting {
                        ProgressView()
                            .tint(Theme.action)
                    } else {
                        Image(systemName: "square.and.arrow.down")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    Text(session.t("导出相册", "Export Album"))
                        .font(Theme.Typography.label)
                        .lineLimit(1)
                }
                .foregroundStyle(Theme.inkPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Theme.card, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(Theme.action.opacity(0.35), lineWidth: 1.2)
                )
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.97))
            .disabled(!canAct)
            .opacity(activePeriod != nil && currentPage != nil ? 1 : 0.5)

            Button {
                guard let activePeriod, let currentPage else { return }
                guard let tapped = captureOutputTap(candidate: outputCandidate) else { return }
                Task {
                    await shareCurrentPage(period: activePeriod, page: currentPage, tappedSelection: tapped)
                }
            } label: {
                HStack(spacing: 6) {
                    if isPreparingShare {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    Text(session.t("分享", "Share"))
                        .font(Theme.Typography.label)
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Theme.action, in: Capsule())
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.97))
            .disabled(!canAct)
            .opacity(activePeriod != nil && currentPage != nil ? 1 : 0.5)
        }
        .padding(.horizontal, Theme.Spacing.base)
        .padding(.top, Theme.Spacing.sm)
        .padding(.bottom, Theme.Spacing.sm)
        .background(
            Theme.canvas.opacity(0.96)
                .shadow(color: Color(hex: "#273024").opacity(0.05), radius: 10, y: -3)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    // MARK: - Data Grouping Helpers

    private enum DateFormatters {
        static let monthlyKey: DateFormatter = {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM"
            return formatter
        }()

        static let yearlyKey: DateFormatter = {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy"
            return formatter
        }()

        static let monthlyTitleZh: DateFormatter = {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "zh_CN")
            formatter.dateFormat = "yyyy年M月"
            return formatter
        }()

        static let monthlyTitleEn: DateFormatter = {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US")
            formatter.dateFormat = "MMM yyyy"
            return formatter
        }()

        static let yearlyTitleZh: DateFormatter = {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "zh_CN")
            formatter.dateFormat = "yyyy年"
            return formatter
        }()

        static let yearlyTitleEn: DateFormatter = {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US")
            formatter.dateFormat = "yyyy"
            return formatter
        }()

        static let monthlyShortZh: DateFormatter = {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "zh_CN")
            formatter.dateFormat = "MMMM"
            return formatter
        }()

        static let monthlyShortEn: DateFormatter = {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US")
            formatter.dateFormat = "MMMM"
            return formatter
        }()
    }

    private func filteredByMilestone(_ sourcePosts: [Post]) -> [Post] {
        guard milestoneFilter != .all else { return sourcePosts }
        let candidates = sourcePosts.map { post in
            AlbumMilestoneFilter.Candidate(
                id: post.id,
                createdAt: post.createdAt,
                content: post.content,
                locationTag: post.locationTag,
                visibilityRawValue: post.visibilityRaw
            )
        }
        let matchedIds = milestoneFilter.matchingIds(
            from: candidates,
            petBirthday: pet.birthday,
            petCreatedAt: pet.createdAt,
            calendar: .current
        )
        return sourcePosts.filter { matchedIds.contains($0.id) }
    }

    private func availablePeriods(from sourcePosts: [Post]) -> [AlbumPeriod] {
        let cal = Calendar.current
        let keyFormatter = periodMode == .monthly ? DateFormatters.monthlyKey : DateFormatters.yearlyKey
        let titleFormatter: DateFormatter = {
            switch (periodMode, session.isChinese) {
            case (.monthly, true): return DateFormatters.monthlyTitleZh
            case (.monthly, false): return DateFormatters.monthlyTitleEn
            case (.yearly, true): return DateFormatters.yearlyTitleZh
            case (.yearly, false): return DateFormatters.yearlyTitleEn
            }
        }()
        let shortFormatter: DateFormatter = {
            switch (periodMode, session.isChinese) {
            case (.monthly, true): return DateFormatters.monthlyShortZh
            case (.monthly, false): return DateFormatters.monthlyShortEn
            case (.yearly, true): return DateFormatters.yearlyTitleZh
            case (.yearly, false): return DateFormatters.yearlyTitleEn
            }
        }()

        var map: [String: (title: String, short: String, latest: Date)] = [:]
        for post in sourcePosts {
            let key = keyFormatter.string(from: post.createdAt)
            let existing = map[key]
            if existing == nil || post.createdAt > (existing?.latest ?? .distantPast) {
                let comps = cal.dateComponents([.year, .month], from: post.createdAt)
                let repDate = cal.date(from: comps) ?? post.createdAt
                map[key] = (
                    titleFormatter.string(from: repDate),
                    shortFormatter.string(from: repDate),
                    post.createdAt
                )
            }
        }

        return map.map { key, value in
            AlbumPeriod(
                id: key,
                title: value.title,
                shortTitle: value.short,
                code: key,
                latestDate: value.latest
            )
        }
        .sorted { $0.latestDate > $1.latestDate }
    }

    private func postsInPeriod(_ period: AlbumPeriod?, from sourcePosts: [Post]) -> [Post] {
        guard let period else { return [] }
        let keyFormatter = periodMode == .monthly ? DateFormatters.monthlyKey : DateFormatters.yearlyKey
        return sourcePosts
            .filter { keyFormatter.string(from: $0.createdAt) == period.id }
            .sorted { $0.createdAt < $1.createdAt }
    }

    private func buildPages(from includedPosts: [Post]) -> [AlbumPage] {
        var entries: [AlbumEntry] = []
        for post in includedPosts {
            let frozenSource = albumOutputSource(for: post)
            if post.mediaItems.isEmpty {
                entries.append(
                    AlbumEntry(
                        id: "\(post.id.uuidString)-text",
                        outputSource: frozenSource,
                        media: nil,
                        date: post.createdAt,
                        caption: post.content
                    )
                )
            } else {
                for (index, item) in post.mediaItems.enumerated() {
                    entries.append(
                        AlbumEntry(
                            id: "\(post.id.uuidString)-\(index)-\(item.id)",
                            outputSource: frozenSource,
                            media: item,
                            date: post.createdAt,
                            caption: post.content
                        )
                    )
                }
            }
        }

        guard !entries.isEmpty else { return [] }
        var pages: [AlbumPage] = []
        var pageNum = 0
        var idx = 0
        while idx < entries.count {
            let end = min(idx + 3, entries.count)
            pages.append(AlbumPage(id: pageNum, entries: Array(entries[idx..<end])))
            pageNum += 1
            idx = end
        }
        return pages
    }

    private func albumHeadline(period: AlbumPeriod) -> String {
        let base = session.isChinese
            ? "\(pet.nickname)的\(period.shortTitle)"
            : "\(pet.nickname) · \(period.shortTitle)"
        guard milestoneFilter != .all else { return base }
        return "\(base) · \(milestoneFilter.title(isChinese: session.isChinese))"
    }

    private func pageCaption(for page: AlbumPage) -> String {
        if let firstNonEmpty = page.entries.first(where: { !$0.caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })?.caption {
            return firstNonEmpty
        }
        return session.t("把平凡的日子，收藏成喜欢", "Collecting ordinary days with love")
    }

    // MARK: - Snapshot Preloading, Export & Share

    @MainActor
    private func renderSnapshotImage(
        period: AlbumPeriod, page: AlbumPage,
        started: AlbumOutputRecheck.State,
        pagePosts: [AlbumOutputRecheck.Post],
        tappedSelection: AlbumOutputSelection
    ) async -> UIImage? {
        let preloaded = await preloadImages(for: page.entries)
        guard selectionStillCurrent(tappedSelection),
              albumOutputStillCurrent(started: started, pagePosts: pagePosts, period: period) else { return nil }
        let card = GrowthAlbumExportCard(
            pet: pet,
            headline: albumHeadline(period: period),
            periodCode: period.code,
            entries: page.entries,
            preloadedImages: preloaded,
            caption: pageCaption(for: page),
            isChinese: session.isChinese
        )
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3.0
        return renderer.uiImage
    }

    private func preloadImages(for entries: [AlbumEntry]) async -> [String: UIImage] {
        var result: [String: UIImage] = [:]
        for entry in entries {
            guard let media = entry.media else { continue }
            switch media.kind {
            case .localFile:
                if let request = MettageImageRequestBuilder.request(for: media.value, role: .detail),
                   let img = try? await ImagePipeline.shared.image(for: request) {
                    result[entry.id] = img
                } else {
                    let filename = media.value
                    if let img = await Task.detached(priority: .userInitiated, operation: {
                        MediaStorage.loadImage(filename: filename)
                    }).value {
                        result[entry.id] = img
                    }
                }
            case .remoteURL:
                let resolvedSource = MediaURLResolver.resolve(media.value)?.absoluteString ?? media.value
                if let request = MettageImageRequestBuilder.request(for: resolvedSource, role: .detail),
                   let img = try? await ImagePipeline.shared.image(for: request) {
                    result[entry.id] = img
                }
            case .preset:
                if let img = UIImage(named: media.value) {
                    result[entry.id] = img
                }
            }
        }
        return result
    }

    private func exportCurrentPage(period: AlbumPeriod, page: AlbumPage, tappedSelection: AlbumOutputSelection) async {
        isExporting = true
        defer { isExporting = false }

        let started = albumOutputStartedState()
        let pagePosts = page.entries.map(\.outputSource)

        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            session.showToast(
                icon: "photo.badge.exclamationmark",
                text: session.t("请在系统设置中允许访问相册以导出", "Allow Photo Library access in Settings to export"),
                tint: Theme.accentHeart
            )
            return
        }

        guard selectionStillCurrent(tappedSelection),
              albumOutputStillCurrent(started: started, pagePosts: pagePosts, period: period) else {
            showStaleAlbumOutputToast()
            return
        }

        let rendered = await renderSnapshotImage(
            period: period, page: page, started: started, pagePosts: pagePosts,
            tappedSelection: tappedSelection
        )
        guard selectionStillCurrent(tappedSelection),
              albumOutputStillCurrent(started: started, pagePosts: pagePosts, period: period) else {
            showStaleAlbumOutputToast()
            return
        }
        guard let snapshot = rendered else {
            session.showToast(
                icon: "exclamationmark.triangle.fill",
                text: session.t("生成相册图片失败", "Failed to render album image"),
                tint: Theme.accentHeart
            )
            return
        }
        do {
            try await AlbumPhotoSaver.save(snapshot)
            session.hapticSuccessCount &+= 1
            session.showToast(
                icon: "checkmark.circle.fill",
                text: session.t("已导出到系统相册", "Saved to Photos"),
                tint: Theme.action
            )
        } catch {
            session.showToast(
                icon: "exclamationmark.triangle.fill",
                text: session.t("保存到相册失败", "Could not save to Photos"),
                tint: Theme.accentHeart
            )
        }
    }

    private func shareCurrentPage(period: AlbumPeriod, page: AlbumPage, tappedSelection: AlbumOutputSelection) async {
        isPreparingShare = true
        defer { isPreparingShare = false }

        let started = albumOutputStartedState()
        let pagePosts = page.entries.map(\.outputSource)

        let rendered = await renderSnapshotImage(
            period: period, page: page, started: started, pagePosts: pagePosts,
            tappedSelection: tappedSelection
        )
        guard selectionStillCurrent(tappedSelection),
              albumOutputStillCurrent(started: started, pagePosts: pagePosts, period: period) else {
            showStaleAlbumOutputToast()
            return
        }
        guard let snapshot = rendered else {
            session.showToast(
                icon: "exclamationmark.triangle.fill",
                text: session.t("生成分享图片失败", "Failed to render share image"),
                tint: Theme.accentHeart
            )
            return
        }
        shareItem = IdentifiableShareImage(image: snapshot)
    }

    private func albumOutputStartedState() -> AlbumOutputRecheck.State {
        AlbumOutputRecheck.State(
            isLoggedIn: session.isLoggedIn,
            currentUserId: session.currentUserId,
            petOwnerId: pet.ownerId,
            generation: albumOutputGeneration,
            cancelled: Task.isCancelled
        )
    }

    private func albumOutputSource(for post: Post) -> AlbumOutputRecheck.Post {
        AlbumOutputRecheck.Post(
            id: post.id,
            authorUserId: post.authorUserId,
            visibilityRaw: post.visibilityRaw,
            content: post.content,
            createdAt: post.createdAt,
            updatedAt: post.updatedAt,
            mediaItemsData: post.mediaItemsData
        )
    }

    @MainActor
    private func albumOutputStillCurrent(
        started: AlbumOutputRecheck.State,
        pagePosts: [AlbumOutputRecheck.Post],
        period: AlbumPeriod
    ) -> Bool {
        let keyFormatter = periodMode == .monthly ? DateFormatters.monthlyKey : DateFormatters.yearlyKey
        let visiblePosts = filteredByMilestone(repo.fetchTimelinePosts(for: pet.id, includePrivate: true))
            .filter { keyFormatter.string(from: $0.createdAt) == period.id }
            .filter { !excludedPostIds.contains($0.id) }
            .map { albumOutputSource(for: $0) }
        let now = AlbumOutputRecheck.State(
            isLoggedIn: session.isLoggedIn,
            currentUserId: session.currentUserId,
            petOwnerId: pet.ownerId,
            generation: albumOutputGeneration,
            cancelled: Task.isCancelled
        )
        return AlbumOutputRecheck.shouldFinish(
            started: started,
            now: now,
            pagePosts: pagePosts,
            visiblePosts: visiblePosts
        )
    }

    private func showStaleAlbumOutputToast() {
        session.showToast(
            icon: "exclamationmark.triangle.fill",
            text: session.t("内容已变化，请重试", "Content changed, try again"),
            tint: Theme.accentHeart
        )
    }
}

// MARK: - Snapshot-Safe Export Card (Concrete UIImages Only, Zero Async Views)

private struct GrowthAlbumExportCard: View {
    let pet: Pet
    let headline: String
    let periodCode: String
    let entries: [AlbumEntry]
    let preloadedImages: [String: UIImage]
    let caption: String
    let isChinese: Bool

    var body: some View {
        VStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(headline)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(Color(hex: "#273024"))
                    Image(systemName: "pawprint.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(Color(hex: "#506332"))
                    Spacer()
                    Text(periodCode)
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(Color(hex: "#626954"))
                }

                exportPhotoGrid

                Rectangle()
                    .fill(Color(hex: "#273024").opacity(0.08))
                    .frame(height: 0.5)

                HStack(spacing: 8) {
                    Text(caption)
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(Color(hex: "#273024"))
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "heart.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(Color(hex: "#506332"))
                }
            }
            .padding(18)
            .background(
                Color(hex: "#FFFCF6"),
                in: RoundedRectangle(cornerRadius: 24, style: .continuous)
            )
            .shadow(color: Color(hex: "#273024").opacity(0.06), radius: 12, x: 0, y: 4)

            HStack {
                Text("Mettage")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color(hex: "#506332"))
                Spacer()
                Text(isChinese ? "\(pet.nickname)的成长电子相册" : "\(pet.nickname)'s Growth Album")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(Color(hex: "#626954"))
            }
            .padding(.horizontal, 6)
        }
        .padding(20)
        .frame(width: 390)
        .background(Color(hex: "#FAF7EF"))
        .environment(\.colorScheme, .light)
    }

    @ViewBuilder
    private var exportPhotoGrid: some View {
        switch entries.count {
        case 1:
            let entry = entries[0]
            VStack(alignment: .leading, spacing: 5) {
                exportTile(entry: entry)
                    .frame(width: 314, height: 248)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                Text(entry.date.dotYMD())
                    .font(.system(size: 12))
                    .foregroundStyle(Color(hex: "#626954"))
            }
        case 2:
            HStack(alignment: .top, spacing: 10) {
                ForEach(entries) { entry in
                    VStack(alignment: .leading, spacing: 5) {
                        exportTile(entry: entry)
                            .frame(width: 152, height: 184)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        Text(entry.date.dotYMD())
                            .font(.system(size: 12))
                            .foregroundStyle(Color(hex: "#626954"))
                    }
                }
            }
        default:
            let hero = entries[0]
            let topRight = entries[1]
            let bottomRight = entries[2]
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    exportTile(entry: hero)
                        .frame(width: 174, height: 244)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    Text(hero.date.dotYMD())
                        .font(.system(size: 12))
                        .foregroundStyle(Color(hex: "#626954"))
                }

                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        exportTile(entry: topRight)
                            .frame(width: 130, height: 108)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        Text(topRight.date.dotYMD())
                            .font(.system(size: 12))
                            .foregroundStyle(Color(hex: "#626954"))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        exportTile(entry: bottomRight)
                            .frame(width: 130, height: 108)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        Text(bottomRight.date.dotYMD())
                            .font(.system(size: 12))
                            .foregroundStyle(Color(hex: "#626954"))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func exportTile(entry: AlbumEntry) -> some View {
        if let uiImage = preloadedImages[entry.id] {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFill()
        } else if let media = entry.media, media.kind == .preset {
            let theme = PresetPhotoTheme.find(media.value)
            ZStack(alignment: .bottomLeading) {
                LinearGradient(
                    colors: theme.gradientHex.map { Color(hex: $0) },
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Image(systemName: theme.symbol)
                    .font(.system(size: 36))
                    .foregroundStyle(.white.opacity(0.28))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(10)
                Text(isChinese ? theme.titleZh : theme.titleEn)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(10)
            }
        } else {
            ZStack(alignment: .bottomLeading) {
                Color(hex: "#E8EAD6")
                Text(entry.caption.isEmpty ? pet.nickname : entry.caption)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color(hex: "#273024"))
                    .lineLimit(4)
                    .padding(12)
            }
        }
    }
}

// MARK: - Curate Photos Sheet

private struct AlbumCurateSheet: View {
    let periodTitle: String
    let posts: [Post]
    @Binding var excludedPostIds: Set<UUID>
    let session: AppSession

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: Theme.Spacing.sm) {
                    ForEach(posts, id: \.id) { post in
                        let isIncluded = !excludedPostIds.contains(post.id)
                        Button {
                            session.hapticSelectionCount &+= 1
                            if isIncluded {
                                excludedPostIds.insert(post.id)
                            } else {
                                excludedPostIds.remove(post.id)
                            }
                        } label: {
                            HStack(spacing: Theme.Spacing.md) {
                                postThumbnail(post: post)
                                    .frame(width: 56, height: 56)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                                VStack(alignment: .leading, spacing: 4) {
                                    Text(post.createdAt.dotYMD())
                                        .font(Theme.Typography.metaSemibold)
                                        .monospacedDigit()
                                        .foregroundStyle(Theme.inkSecondary)

                                    Text(
                                        post.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                            ? session.t("照片瞬间 (\(post.mediaItems.count)张)", "Photo moment (\(post.mediaItems.count))")
                                            : post.content
                                    )
                                    .font(Theme.Typography.body)
                                    .foregroundStyle(Theme.inkPrimary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                }

                                Spacer()

                                Image(systemName: isIncluded ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 22))
                                    .foregroundStyle(isIncluded ? Theme.action : Theme.inkTertiary)
                            }
                            .padding(Theme.Spacing.md)
                            .background(
                                isIncluded ? Theme.card : Theme.surfaceMuted.opacity(0.7),
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(isIncluded ? Theme.action.opacity(0.25) : Theme.hairline, lineWidth: 1)
                            )
                        }
                        .buttonStyle(ScaleButtonStyle(scale: 0.98))
                    }
                }
                .padding(Theme.Spacing.base)
            }
            .background(Theme.canvas)
            .navigationTitle(session.t("调整入选照片 · \(periodTitle)", "Curate · \(periodTitle)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(session.t("全选", "Select All")) {
                        for post in posts {
                            excludedPostIds.remove(post.id)
                        }
                    }
                    .foregroundStyle(Theme.action)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(session.t("完成", "Done")) {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.action)
                }
            }
        }
    }

    @ViewBuilder
    private func postThumbnail(post: Post) -> some View {
        if let first = post.mediaItems.first {
            switch first.kind {
            case .localFile:
                Color.clear
                    .overlay(
                        MettageRemoteImage(
                            source: first.value,
                            role: .thumbnail,
                            contentMode: .fill
                        ) {
                            Theme.surfaceMuted
                        }
                    )
                    .clipped()
            case .remoteURL:
                let resolvedSource = MediaURLResolver.resolve(first.value)?.absoluteString ?? first.value
                Color.clear
                    .overlay(
                        MettageRemoteImage(
                            source: resolvedSource,
                            role: .thumbnail,
                            contentMode: .fill
                        ) {
                            Theme.surfaceMuted
                        }
                    )
                    .clipped()
            case .preset:
                if UIImage(named: first.value) != nil {
                    Image(first.value).resizable().scaledToFill()
                } else {
                    let theme = PresetPhotoTheme.find(first.value)
                    LinearGradient(
                        colors: theme.gradientHex.map { Color(hex: $0) },
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
            }
        } else {
            ZStack {
                Theme.tint
                Image(systemName: "text.quote")
                    .foregroundStyle(Theme.action)
            }
        }
    }
}

// MARK: - UIKit Bridges (Photo Save & Share Sheet)

@MainActor
private final class AlbumPhotoSaver: NSObject {
    private var continuation: CheckedContinuation<Void, Error>?
    private var retainedSelf: AlbumPhotoSaver?

    static func save(_ image: UIImage) async throws {
        let helper = AlbumPhotoSaver()
        try await helper.performSave(image)
    }

    private func performSave(_ image: UIImage) async throws {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            self.retainedSelf = self
            UIImageWriteToSavedPhotosAlbum(
                image,
                self,
                #selector(handleSaveCompletion(_:didFinishSavingWithError:contextInfo:)),
                nil
            )
        }
    }

    @objc private func handleSaveCompletion(
        _ image: UIImage,
        didFinishSavingWithError error: Error?,
        contextInfo: UnsafeRawPointer?
    ) {
        if let error {
            continuation?.resume(throwing: error)
        } else {
            continuation?.resume(returning: ())
        }
        continuation = nil
        retainedSelf = nil
    }
}

private struct AlbumShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
