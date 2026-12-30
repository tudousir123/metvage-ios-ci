import SwiftUI

/// Explore sub-section: Pet Travel Guides ("出游路书") featuring outdoor editorial cards,
/// destination/title search, category filtering, creation sheet, and full-screen detail push.
struct TravelGuidesSectionView: View {
    let session: AppSession
    let repo: DataRepository

    @State private var guides: [TravelGuideDto] = []
    @State private var selectedCategory: TravelGuideCategory? = nil
    @State private var searchText: String = ""
    @State private var isLoading: Bool = false
    @State private var isUsingOfflineFallback: Bool = false
    @State private var selectedGuide: TravelGuideSelection? = nil
    @State private var showCreateSheet: Bool = false
    @State private var loadTask: Task<Void, Never>? = nil
    @State private var loadRequestID: Int = 0
    #if DEBUG
    @State private var didAutoOpenFirstGuide: Bool = false
    #endif

    private struct TravelGuideSelection: Identifiable, Hashable {
        let guide: TravelGuideDto
        var id: String { guide.id }

        func hash(into hasher: inout Hasher) {
            hasher.combine(guide.id)
        }

        static func == (lhs: TravelGuideSelection, rhs: TravelGuideSelection) -> Bool {
            lhs.guide.id == rhs.guide.id
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            searchAndCreateRow

            categoryFilterBar

            if isUsingOfflineFallback {
                HStack(spacing: 6) {
                    Image(systemName: "wifi.slash")
                        .font(.system(size: 12, weight: .semibold))
                    Text(session.t("当前显示离线精选路书，联网后可查看最新路线与问答", "Showing offline sample guides. Connect to sync latest routes & Q&A."))
                        .font(Theme.Typography.meta)
                        .lineLimit(1)
                }
                .foregroundStyle(Theme.inkSecondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
            }

            if isLoading && guides.isEmpty {
                VStack(spacing: Theme.Spacing.md) {
                    ProgressView()
                        .tint(Theme.action)
                    Text(session.t("正在加载出游路书…", "Loading travel guides…"))
                        .font(Theme.Typography.meta)
                        .foregroundStyle(Theme.inkSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 48)
            } else if guides.isEmpty {
                emptyStateCard
            } else {
                LazyVStack(spacing: Theme.Spacing.base) {
                    ForEach(guides) { guide in
                        Button {
                            session.hapticSelectionCount &+= 1
                            selectedGuide = TravelGuideSelection(guide: guide)
                        } label: {
                            TravelGuideCardView(
                                guide: guide,
                                isChinese: session.isChinese
                            )
                        }
                        .buttonStyle(ScaleButtonStyle(scale: 0.98))
                    }
                }
            }
        }
        .task {
            scheduleLoad()
        }
        .onChange(of: selectedCategory) { _, _ in
            scheduleLoad()
        }
        .onChange(of: searchText) { _, _ in
            scheduleLoad(debounceNanoseconds: 350_000_000)
        }
        .onDisappear {
            loadTask?.cancel()
            loadTask = nil
        }
        .navigationDestination(item: $selectedGuide) { selection in
            TravelGuideDetailView(
                initialGuide: selection.guide,
                session: session,
                repo: repo,
                onQuestionCountChanged: { updatedCount in
                    updateQuestionCount(guideId: selection.guide.id, count: updatedCount)
                }
            )
        }
        .sheet(isPresented: $showCreateSheet) {
            CreateTravelGuideSheet(
                session: session,
                repo: repo,
                onCreated: { created in
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        guides.removeAll { $0.id == created.id }
                        guides.insert(created, at: 0)
                        isUsingOfflineFallback = false
                    }
                }
            )
            .presentationDetents([.large])
            .environment(\.colorScheme, .light)
            .preferredColorScheme(.light)
        }
    }

    // MARK: - Search + Create CTA Row

    private var searchAndCreateRow: some View {
        HStack(spacing: Theme.Spacing.sm) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.inkSecondary)

                TextField(
                    session.t("搜索目的地或路线名…", "Search destination or route…"),
                    text: $searchText
                )
                .font(Theme.Typography.labelMedium)
                .foregroundStyle(Theme.inkPrimary)
                .submitLabel(.search)
                .onSubmit {
                    scheduleLoad()
                }

                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.inkTertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(Theme.surfaceMuted, in: Capsule())

            Button {
                session.hapticSelectionCount &+= 1
                session.requirePetIdentity(in: repo) {
                    showCreateSheet = true
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .bold))
                    Text(session.t("分享路线", "Share"))
                        .font(Theme.Typography.label)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(Theme.action, in: Capsule())
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.95))
        }
    }

    // MARK: - Single-Row Category Filter Pills

    private var categoryFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                categoryPill(
                    title: session.t("全部", "All"),
                    iconName: "map.fill",
                    isSelected: selectedCategory == nil
                ) {
                    session.hapticSelectionCount &+= 1
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                        selectedCategory = nil
                    }
                }

                ForEach(TravelGuideCategory.allCases) { category in
                    categoryPill(
                        title: category.label(isChinese: session.isChinese),
                        iconName: category.iconName,
                        isSelected: selectedCategory == category
                    ) {
                        session.hapticSelectionCount &+= 1
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            selectedCategory = category
                        }
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func categoryPill(
        title: String,
        iconName: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: iconName)
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .font(Theme.Typography.label)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(isSelected ? .white : Theme.inkPrimary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(isSelected ? Theme.action : Theme.pillUnselected, in: Capsule())
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.96))
    }

    // MARK: - Empty State

    private var emptyStateCard: some View {
        VStack(spacing: Theme.Spacing.md) {
            Image(systemName: "figure.hiking")
                .font(.system(size: 32, weight: .medium))
                .foregroundStyle(Theme.hero)
                .frame(width: 60, height: 60)
                .background(Theme.tint, in: Circle())

            Text(session.t("还没有匹配的出游路书", "No Matching Travel Guides"))
                .font(Theme.Typography.title)
                .foregroundStyle(Theme.inkPrimary)

            Text(session.t("试试切换分类或关键词，或者分享你和毛孩子的宝藏路线", "Try another filter or share your favorite pet-friendly route."))
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.inkSecondary)
                .multilineTextAlignment(.center)

            Button {
                session.hapticSelectionCount &+= 1
                session.requirePetIdentity(in: repo) {
                    showCreateSheet = true
                }
            } label: {
                Text(session.t("+ 分享第一条路线", "+ Share a Route"))
                    .font(Theme.Typography.label)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Theme.action, in: Capsule())
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.96))
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Theme.Spacing.lg)
        .padding(.vertical, 36)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 0.8)
        )
        .mettageCardShadow()
    }

    // MARK: - Data Loading

    private func scheduleLoad(debounceNanoseconds: UInt64 = 0) {
        loadTask?.cancel()
        loadRequestID &+= 1
        let requestID = loadRequestID
        loadTask = Task {
            if debounceNanoseconds > 0 {
                try? await Task.sleep(nanoseconds: debounceNanoseconds)
                guard !Task.isCancelled, requestID == loadRequestID else { return }
            }
            await loadGuides(requestID: requestID)
        }
    }

    private func loadGuides(requestID: Int) async {
        let category = selectedCategory
        let trimmedQuery = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        isLoading = true
        defer {
            if requestID == loadRequestID {
                isLoading = false
            }
        }

        if let remote = repo as? RemoteDataRepository {
            do {
                let response = try await remote.fetchTravelGuides(
                    category: category,
                    query: trimmedQuery.isEmpty ? nil : trimmedQuery,
                    limit: 20
                )
                guard !Task.isCancelled, requestID == loadRequestID else { return }
                guides = response.data
                isUsingOfflineFallback = false
                triggerDebugAutoOpenIfNeeded()
                return
            } catch {
                if error is CancellationError || Task.isCancelled || requestID != loadRequestID {
                    return
                }
                // Fall back to curated offline guides only when backend is unreachable.
            }
        }

        guard !Task.isCancelled, requestID == loadRequestID else { return }
        guides = filteredFallbackGuides(category: category, query: trimmedQuery)
        isUsingOfflineFallback = true
        triggerDebugAutoOpenIfNeeded()
    }

    private func filteredFallbackGuides(
        category: TravelGuideCategory?,
        query: String
    ) -> [TravelGuideDto] {
        ExploreFallbackData.travelGuides.filter { guide in
            if let category, guide.categoryEnum != category {
                return false
            }
            if !query.isEmpty {
                let lowered = query.lowercased()
                let matchesTitle = guide.title.lowercased().contains(lowered)
                let matchesDest = guide.destination.lowercased().contains(lowered)
                let matchesHighlights = guide.highlights.contains { $0.lowercased().contains(lowered) }
                return matchesTitle || matchesDest || matchesHighlights
            }
            return true
        }
    }

    private func updateQuestionCount(guideId: String, count: Int) {
        guard let index = guides.firstIndex(where: { $0.id == guideId }) else { return }
        let existing = guides[index]
        guard existing.questionCount != count else { return }
        guides[index] = TravelGuideDto(
            id: existing.id,
            authorUserId: existing.authorUserId,
            authorPetId: existing.authorPetId,
            authorPet: existing.authorPet,
            title: existing.title,
            destination: existing.destination,
            category: existing.category,
            difficulty: existing.difficulty,
            distanceKm: existing.distanceKm,
            durationHours: existing.durationHours,
            petTips: existing.petTips,
            summary: existing.summary,
            highlights: existing.highlights,
            coverImageUrl: existing.coverImageUrl,
            startLat: existing.startLat,
            startLng: existing.startLng,
            leashPolicy: existing.leashPolicy,
            suitablePetSize: existing.suitablePetSize,
            photoUrls: existing.photoUrls,
            questionCount: count,
            createdAt: existing.createdAt,
            questions: existing.questions
        )
    }

    private func triggerDebugAutoOpenIfNeeded() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-mettageOpenFirstGuide"),
           !didAutoOpenFirstGuide,
           let first = guides.first {
            didAutoOpenFirstGuide = true
            selectedGuide = TravelGuideSelection(guide: first)
        }
        #endif
    }
}

// MARK: - Editorial Outdoor Guide Card

private struct TravelGuideCardView: View {
    let guide: TravelGuideDto
    let isChinese: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            // Top editorial header row: Category + Destination + Difficulty
            HStack(spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: guide.categoryEnum.iconName)
                        .font(.system(size: 11, weight: .bold))
                    Text(guide.categoryEnum.label(isChinese: isChinese))
                        .font(Theme.Typography.metaSemibold)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Theme.hero, in: Capsule())

                if !guide.destination.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.system(size: 11, weight: .semibold))
                        Text(guide.destination)
                            .font(Theme.Typography.metaSemibold)
                            .lineLimit(1)
                    }
                    .foregroundStyle(Theme.inkPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Theme.surfaceMuted, in: Capsule())
                }

                Spacer(minLength: 4)

                Text(guide.difficultyEnum.label(isChinese: isChinese))
                    .font(Theme.Typography.metaSemibold)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(TravelGuideFormatting.difficultyTextColor(guide.difficultyEnum))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(TravelGuideFormatting.difficultyBackground(guide.difficultyEnum), in: Capsule())
            }

            // Route Title
            Text(guide.title)
                .font(Theme.Typography.title)
                .foregroundStyle(Theme.inkPrimary)
                .multilineTextAlignment(.leading)
                .lineLimit(2)

            // Metrics & Highlight Pills (single non-wrapping horizontal strip)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if let distanceLabel = TravelGuideFormatting.distanceLabel(guide.distanceKm) {
                        metricChip(icon: "point.topleft.down.to.point.bottomright.curvepath", text: distanceLabel)
                    }

                    if let durationLabel = TravelGuideFormatting.durationLabel(guide.durationHours) {
                        metricChip(icon: "clock", text: durationLabel)
                    }

                    if let leash = guide.leashPolicyEnum {
                        policyChip(icon: leash.iconName, text: leash.label(isChinese: isChinese))
                    }

                    if let petSize = guide.suitablePetSizeEnum {
                        policyChip(icon: petSize.iconName, text: petSize.label(isChinese: isChinese))
                    }

                    ForEach(Array(guide.highlights.prefix(3)), id: \.self) { tag in
                        Text("# \(tag)")
                            .font(Theme.Typography.meta)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(Theme.action)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Theme.tint.opacity(0.85), in: Capsule())
                    }
                }
            }

            // Pet-friendly tip preview band
            if !guide.petTips.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: "pawprint.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.action)

                    Text(guide.petTips)
                        .font(Theme.Typography.meta)
                        .foregroundStyle(Theme.inkPrimary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Theme.hero.opacity(0.09), in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous))
            }

            Rectangle()
                .fill(Theme.hairline)
                .frame(height: 0.7)

            // Footer: Author pet + Q&A count + View CTA
            HStack(spacing: Theme.Spacing.sm) {
                HStack(spacing: 7) {
                    TravelGuideAuthorAvatarView(authorPet: guide.authorPet, size: 24)
                    Text(guide.authorPet?.nickname ?? (isChinese ? "毛孩子探路官" : "Trail Explorer"))
                        .font(Theme.Typography.metaSemibold)
                        .foregroundStyle(Theme.inkSecondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                HStack(spacing: 4) {
                    Image(systemName: "bubble.left.and.bubble.right")
                        .font(.system(size: 12, weight: .semibold))
                    Text(isChinese ? "\(guide.questionCount) 问答" : "\(guide.questionCount) Q&A")
                        .font(Theme.Typography.metaSemibold)
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .foregroundStyle(Theme.inkSecondary)

                HStack(spacing: 3) {
                    Text(isChinese ? "查看路书" : "View Guide")
                        .font(Theme.Typography.metaSemibold)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .bold))
                }
                .foregroundStyle(Theme.action)
            }
        }
        .padding(Theme.Spacing.base)
        .mettageCardSurface(cornerRadius: Theme.Radius.card, fill: Theme.card)
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 0.8)
        )
    }

    private func policyChip(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .bold))
            Text(text)
                .font(Theme.Typography.metaSemibold)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .foregroundStyle(Theme.action)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Theme.hero.opacity(0.14), in: Capsule())
    }

    private func metricChip(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
            Text(text)
                .font(Theme.Typography.metaSemibold)
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .foregroundStyle(Theme.inkPrimary)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Theme.surfaceMuted, in: Capsule())
    }
}

// MARK: - Shared Helpers for Travel Guide Views

struct TravelGuideAuthorAvatarView: View {
    let authorPet: TravelGuideAuthorPetDto?
    var size: CGFloat = 28

    private var imageRole: MettageImageRole {
        size <= 48 ? .avatarSmall : .avatarLarge
    }

    var body: some View {
        ZStack {
            if let rawUrl = authorPet?.avatarUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
               !rawUrl.isEmpty,
               let url = URL(string: rawUrl),
               let scheme = url.scheme?.lowercased(),
               scheme == "http" || scheme == "https" || scheme == "file" {
                MettageRemoteImage(
                    url: url,
                    role: imageRole,
                    contentMode: .fill
                ) {
                    fallbackCircle
                }
            } else {
                fallbackCircle
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(
            Circle()
                .strokeBorder(.white.opacity(0.8), lineWidth: 1.2)
        )
    }

    private var fallbackCircle: some View {
        let baseColor = Color(hex: authorPet?.avatarColorHex ?? "#65734E")
        let initial = authorPet?.nickname.trimmingCharacters(in: .whitespacesAndNewlines).first.map(String.init)
        return ZStack {
            LinearGradient(
                colors: [baseColor.opacity(0.8), baseColor],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if let initial, !initial.isEmpty {
                Text(initial.uppercased())
                    .font(.system(size: size * 0.44, weight: .bold))
                    .foregroundStyle(.white)
            } else {
                Image(systemName: "pawprint.fill")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
    }
}

enum TravelGuideFormatting {
    static func distanceLabel(_ distanceKm: Double?) -> String? {
        guard let distanceKm, distanceKm > 0 else { return nil }
        if distanceKm.truncatingRemainder(dividingBy: 1) == 0 {
            return "\(Int(distanceKm)) km"
        }
        return String(format: "%.1f km", distanceKm)
    }

    static func durationLabel(_ durationHours: Double?) -> String? {
        guard let durationHours, durationHours > 0 else { return nil }
        if durationHours.truncatingRemainder(dividingBy: 1) == 0 {
            return "\(Int(durationHours)) h"
        }
        return String(format: "%.1f h", durationHours)
    }

    static func difficultyBackground(_ difficulty: TravelGuideDifficulty) -> Color {
        switch difficulty {
        case .easy:
            return Theme.tint
        case .moderate:
            return Theme.honey.opacity(0.20)
        case .challenging:
            return Theme.accentHeart.opacity(0.16)
        }
    }

    static func difficultyTextColor(_ difficulty: TravelGuideDifficulty) -> Color {
        switch difficulty {
        case .easy:
            return Theme.action
        case .moderate:
            return Color(hex: "#8F6518")
        case .challenging:
            return Theme.accentHeart
        }
    }
}
