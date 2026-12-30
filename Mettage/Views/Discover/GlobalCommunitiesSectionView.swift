import SwiftUI

private struct CommunityNavigationItem: Identifiable, Hashable {
    let community: CommunityDto
    let accountID: UUID?

    var id: String { community.id }

    static func == (lhs: CommunityNavigationItem, rhs: CommunityNavigationItem) -> Bool {
        lhs.community == rhs.community && lhs.accountID == rhs.accountID
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(community.id)
        hasher.combine(accountID)
    }
}

/// Editorial Global Pet Communities section for the Explore hub.
/// Clean continent-filtered vertical list of global pet communities (no duplicated home feed).
struct GlobalCommunitiesSectionView: View {
    let session: AppSession
    let repo: DataRepository

    @State private var selectedContinent: CommunityContinent? = nil
    @State private var communities: [CommunityDto] = []
    @State private var serverCities: [CommunityCitySummaryDto] = []
    @State private var localFilter: LocalCityGroupFilter = LocalCityGroupFilter()
    @State private var loadGate: CommunityLoadGate = CommunityLoadGate()
    @State private var isLoading: Bool = false
    @State private var isSwitchingContinent: Bool = false
    @State private var selectedCommunityItem: CommunityNavigationItem?
    @State private var didAutoOpenFirstCommunity: Bool = false
    @State private var loadTask: Task<Void, Never>? = nil

    private var accountScopeID: UUID? {
        session.currentUserId
    }

    private var isCitySelectionDisabled: Bool {
        isLoading || isSwitchingContinent
    }

    private var filteredCommunities: [CommunityDto] {
        localFilter.filter(communities)
    }

    private var availableCities: [CommunityCitySummaryDto] {
        LocalCityGroupFilter.availableCities(
            from: communities,
            serverCities: selectedContinent == nil ? serverCities : []
        )
    }

    private var availableInterestTags: [String] {
        localFilter.availableInterestTags(in: communities)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.base) {
            continentFilterBar
            localCityFilterSection
            communitiesListSection
        }
        .task {
            localFilter.switchAccount(to: accountScopeID)
            triggerLoad(for: selectedContinent, accountID: accountScopeID)
        }
        .onChange(of: accountScopeID) { _, newAccountID in
            handleAccountChange(to: newAccountID)
        }
        .onChange(of: selectedContinent) { _, newContinent in
            handleContinentChange(to: newContinent)
        }
        .onDisappear {
            cancelAndInvalidateLoads()
        }
        .navigationDestination(item: $selectedCommunityItem) { item in
            CommunityDetailView(
                community: item.community,
                session: session,
                repo: repo,
                onMembershipChanged: { isJoined, memberCount in
                    updateCommunityMembership(
                        communityId: item.community.id,
                        expectedAccountID: item.accountID,
                        isJoined: isJoined,
                        memberCount: memberCount
                    )
                }
            )
        }
    }

    @ViewBuilder
    private var localCityFilterSection: some View {
        LocalCityGroupFilterBar(
            filter: localFilter,
            cities: availableCities,
            interestTags: availableInterestTags,
            isChinese: session.isChinese,
            isCityDisabled: isCitySelectionDisabled,
            onSelectCity: { selectCity($0) },
            onSelectSpecies: { selectSpecies($0) },
            onSelectInterestTag: { selectInterestTag($0) },
            onReset: { resetLocalFilter() }
        )
    }

    // MARK: - Top Filter Bar

    private var continentFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                continentPill(
                    title: session.t("全部", "All"),
                    isSelected: selectedContinent == nil
                ) {
                    selectContinent(nil)
                }

                ForEach(CommunityContinent.allCases) { continent in
                    continentPill(
                        title: continent.label(isChinese: session.isChinese),
                        isSelected: selectedContinent == continent
                    ) {
                        selectContinent(continent)
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func continentPill(
        title: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? .white : Theme.inkPrimary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(
                    Capsule()
                        .fill(isSelected ? Theme.action : Theme.pillUnselected)
                )
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.96))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: - Upper Tier: Global Communities Carousel

    private var communitiesSectionTitle: String {
        if let cityDisplay = localFilter.selectedCityDisplayLabel(
            from: availableCities,
            isChinese: session.isChinese
        ) {
            return session.t(
                "\(cityDisplay)同城兴趣小组",
                "\(cityDisplay) Local Groups"
            )
        }
        if let continent = selectedContinent {
            return session.t(
                "\(continent.label(isChinese: true))社区",
                "\(continent.label(isChinese: false)) Communities"
            )
        }
        return session.t("同城与全球宠友小组", "Local & Global Pet Groups")
    }

    @ViewBuilder
    private var communitiesListSection: some View {
        let visibleCommunities = filteredCommunities
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            communitiesListHeader(count: visibleCommunities.count)

            if isLoading && communities.isEmpty {
                loadingCommunitiesCard
            } else if visibleCommunities.isEmpty {
                emptyCommunitiesCard
            } else {
                communitiesCardsList(visibleCommunities)
            }
        }
    }

    @ViewBuilder
    private func communitiesListHeader(count: Int) -> some View {
        HStack(alignment: .center, spacing: Theme.Spacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(communitiesSectionTitle)
                    .font(Theme.Typography.title)
                    .foregroundStyle(Theme.inkPrimary)
                    .lineLimit(1)
                Text(session.t("自选城市 · 认识同城与全球毛孩子", "Pick any city · Meet local & global pets"))
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Text(
                session.t(
                    "\(count) 个小组",
                    "\(count) \(count == 1 ? "group" : "groups")"
                )
            )
            .font(.system(size: 12, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(Theme.action)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Theme.tint, in: Capsule())
        }
    }

    @ViewBuilder
    private var loadingCommunitiesCard: some View {
        VStack(spacing: Theme.Spacing.md) {
            ProgressView()
                .tint(Theme.action)
            Text(session.t("正在加载宠友兴趣小组…", "Loading pet interest groups…"))
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.inkSecondary)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 168)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .mettageCardShadow()
    }

    @ViewBuilder
    private func communitiesCardsList(_ visibleCommunities: [CommunityDto]) -> some View {
        LazyVStack(spacing: 14) {
            ForEach(visibleCommunities) { community in
                CommunityCarouselCard(
                    community: community,
                    isChinese: session.isChinese
                ) {
                    session.hapticSelectionCount &+= 1
                    selectedCommunityItem = CommunityNavigationItem(
                        community: community,
                        accountID: accountScopeID
                    )
                }
            }
        }
    }

    private var emptyCommunitiesCard: some View {
        VStack(spacing: Theme.Spacing.sm) {
            Image(systemName: localFilter.hasActiveFilters ? "line.3.horizontal.decrease.circle" : "globe.asia.australia.fill")
                .font(.system(size: 28))
                .foregroundStyle(Theme.hero.opacity(0.7))
            Text(
                localFilter.hasActiveFilters
                    ? session.t("当前筛选下暂无兴趣小组", "No matching interest groups")
                    : session.t("该大洲暂未开放社区", "No communities in this region yet")
            )
            .font(Theme.Typography.label)
            .foregroundStyle(Theme.inkPrimary)
            Text(
                localFilter.hasActiveFilters
                    ? session.t("试试切换其他城市、宠种或清空筛选条件", "Try another city, species, or reset filters.")
                    : session.t("切换其他大洲看看全球各地的毛孩子聚集地吧", "Try another continent to discover local pet communities.")
            )
            .font(Theme.Typography.meta)
            .foregroundStyle(Theme.inkSecondary)
            .multilineTextAlignment(.center)

            if localFilter.hasActiveFilters {
                Button(action: resetLocalFilter) {
                    Text(session.t("重置筛选", "Reset Filters"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(Theme.action, in: Capsule())
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.96))
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, Theme.Spacing.lg)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .mettageCardShadow()
    }

    // MARK: - Actions & Data Loading

    private func selectContinent(_ continent: CommunityContinent?) {
        guard selectedContinent != continent else { return }
        session.hapticSelectionCount &+= 1
        withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
            selectedContinent = continent
        }
    }

    private func selectCity(_ city: String?) {
        guard !isCitySelectionDisabled else { return }
        session.hapticSelectionCount &+= 1
        withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
            localFilter.selectCity(city)
        }
    }

    private func selectSpecies(_ species: LocalCitySpeciesFilter) {
        guard localFilter.selectedSpecies != species else { return }
        session.hapticSelectionCount &+= 1
        withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
            localFilter.selectSpecies(species)
        }
    }

    private func selectInterestTag(_ tag: String?) {
        session.hapticSelectionCount &+= 1
        withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
            localFilter.selectInterestTag(tag)
        }
    }

    private func resetLocalFilter() {
        guard localFilter.hasActiveFilters else { return }
        session.hapticSelectionCount &+= 1
        withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
            localFilter.reset()
        }
    }

    private func handleAccountChange(to newAccountID: UUID?) {
        loadTask?.cancel()
        loadTask = nil
        loadGate.invalidate(accountID: newAccountID, continent: selectedContinent)
        communities = []
        serverCities = []
        selectedCommunityItem = nil
        didAutoOpenFirstCommunity = false
        isSwitchingContinent = false
        if !localFilter.switchAccount(to: newAccountID) {
            localFilter.reset()
        }
        triggerLoad(for: selectedContinent, accountID: newAccountID)
    }

    private func handleContinentChange(to newContinent: CommunityContinent?) {
        localFilter.selectCity(nil)
        isSwitchingContinent = true
        triggerLoad(for: newContinent, accountID: accountScopeID)
    }

    private func cancelAndInvalidateLoads() {
        loadTask?.cancel()
        loadTask = nil
        loadGate.invalidate(accountID: accountScopeID, continent: selectedContinent)
        isLoading = false
        isSwitchingContinent = false
    }

    private func triggerLoad(for continent: CommunityContinent?, accountID: UUID?) {
        loadTask?.cancel()
        let token = loadGate.beginLoad(accountID: accountID, continent: continent)
        isLoading = true
        loadTask = Task {
            await loadCommunities(token: token)
        }
    }

    @MainActor
    private func loadCommunities(token: CommunityLoadToken) async {
        if let remote = repo as? RemoteDataRepository {
            do {
                let response = try await remote.fetchCommunities(continent: token.continent)
                guard !Task.isCancelled,
                      loadGate.shouldCommit(
                        token: token,
                        currentAccountID: accountScopeID,
                        currentContinent: selectedContinent
                      ) else {
                    return
                }
                commitLoadedCommunities(
                    items: response.items,
                    cities: response.cities,
                    continent: token.continent
                )
                return
            } catch {
                if Task.isCancelled || error is CancellationError {
                    return
                }
                // Fall back to curated offline data only when network fails or backend is unreachable.
            }
        }

        guard !Task.isCancelled,
              loadGate.shouldCommit(
                token: token,
                currentAccountID: accountScopeID,
                currentContinent: selectedContinent
              ) else {
            return
        }
        let fallback = ExploreFallbackData.communitiesResponse
        if let continent = token.continent {
            commitLoadedCommunities(
                items: fallback.items.filter { $0.continent == continent.rawValue },
                cities: [],
                continent: continent
            )
        } else {
            commitLoadedCommunities(
                items: fallback.items,
                cities: fallback.cities,
                continent: nil
            )
        }
    }

    @MainActor
    private func commitLoadedCommunities(
        items: [CommunityDto],
        cities: [CommunityCitySummaryDto],
        continent: CommunityContinent?
    ) {
        let scopedServerCities = continent == nil ? cities : []
        communities = items
        serverCities = scopedServerCities
        let latestCities = LocalCityGroupFilter.availableCities(
            from: items,
            serverCities: scopedServerCities
        )
        localFilter.reconcileSelectedCity(with: latestCities)
        isLoading = false
        isSwitchingContinent = false
        triggerDebugAutoOpenIfNeeded()
    }

    private func triggerDebugAutoOpenIfNeeded() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-mettageOpenFirstCommunity"),
           !didAutoOpenFirstCommunity,
           let first = filteredCommunities.first {
            didAutoOpenFirstCommunity = true
            selectedCommunityItem = CommunityNavigationItem(
                community: first,
                accountID: accountScopeID
            )
        }
        #endif
    }

    private func updateCommunityMembership(
        communityId: String,
        expectedAccountID: UUID?,
        isJoined: Bool,
        memberCount: Int
    ) {
        guard accountScopeID == expectedAccountID else { return }
        guard let idx = communities.firstIndex(where: { $0.id == communityId }) else { return }
        let current = communities[idx]
        communities[idx] = CommunityDto(
            id: current.id,
            slug: current.slug,
            continent: current.continent,
            countryCode: current.countryCode,
            countryNameZh: current.countryNameZh,
            countryNameEn: current.countryNameEn,
            nameZh: current.nameZh,
            nameEn: current.nameEn,
            descriptionZh: current.descriptionZh,
            descriptionEn: current.descriptionEn,
            flagEmoji: current.flagEmoji,
            accentColorHex: current.accentColorHex,
            coverUrl: current.coverUrl,
            memberCount: memberCount,
            isJoined: isJoined,
            upcomingEventCount: current.upcomingEventCount,
            postCount: current.postCount,
            featuredEvents: current.featuredEvents,
            cityNameZh: current.cityNameZh,
            cityNameEn: current.cityNameEn,
            speciesFocus: current.speciesFocus,
            interestTags: current.interestTags
        )
    }
}

// MARK: - Lightweight Local City / Species / Interest Filter Bar

private struct LocalCityGroupFilterBar: View {
    let filter: LocalCityGroupFilter
    let cities: [CommunityCitySummaryDto]
    let interestTags: [String]
    let isChinese: Bool
    let isCityDisabled: Bool
    let onSelectCity: (String?) -> Void
    let onSelectSpecies: (LocalCitySpeciesFilter) -> Void
    let onSelectInterestTag: (String?) -> Void
    let onReset: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !cities.isEmpty {
                cityFilterRow
            }
            speciesFilterRow
            if !interestTags.isEmpty {
                interestTagFilterRow
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .mettageCardSurface(cornerRadius: 16, fill: Theme.card)
    }

    @ViewBuilder
    private var cityFilterRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                LocalFilterRowLabel(
                    icon: "building.2.fill",
                    title: isChinese ? "自选城市" : "City"
                )

                LocalFilterChipButton(
                    title: isChinese ? "全部城市" : "All Cities",
                    isSelected: filter.selectedCity == nil
                ) {
                    onSelectCity(nil)
                }

                ForEach(cities) { city in
                    cityChip(for: city)
                }
            }
            .padding(.vertical, 1)
        }
        .disabled(isCityDisabled)
        .opacity(isCityDisabled ? 0.55 : 1)
    }

    @ViewBuilder
    private func cityChip(for city: CommunityCitySummaryDto) -> some View {
        let isSelected = filter.isCitySelected(city)
        let label = "\(city.label(isChinese: isChinese)) · \(city.communityCount)"
        LocalFilterChipButton(
            title: label,
            isSelected: isSelected
        ) {
            onSelectCity(isSelected ? nil : city.nameZh)
        }
    }

    @ViewBuilder
    private var speciesFilterRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                LocalFilterRowLabel(
                    icon: "pawprint.fill",
                    title: isChinese ? "宠种" : "Pets"
                )

                ForEach(LocalCitySpeciesFilter.allCases) { species in
                    LocalFilterChipButton(
                        title: species.label(isChinese: isChinese),
                        icon: species.iconName,
                        isSelected: filter.selectedSpecies == species
                    ) {
                        onSelectSpecies(species)
                    }
                }

                if filter.hasActiveFilters {
                    resetFilterChip
                }
            }
            .padding(.vertical, 1)
        }
    }

    @ViewBuilder
    private var resetFilterChip: some View {
        Button(action: onReset) {
            HStack(spacing: 4) {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 10.5, weight: .semibold))
                Text(isChinese ? "重置" : "Reset")
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(Theme.action)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Theme.tint, in: Capsule())
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.96))
    }

    @ViewBuilder
    private var interestTagFilterRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                LocalFilterRowLabel(
                    icon: "tag.fill",
                    title: isChinese ? "兴趣" : "Tags"
                )

                LocalFilterChipButton(
                    title: isChinese ? "全部" : "All",
                    isSelected: filter.selectedInterestTag == nil
                ) {
                    onSelectInterestTag(nil)
                }

                ForEach(interestTags, id: \.self) { tag in
                    interestTagChip(for: tag)
                }
            }
            .padding(.vertical, 1)
        }
    }

    @ViewBuilder
    private func interestTagChip(for tag: String) -> some View {
        let isSelected = filter.selectedInterestTag == tag
        let tagTitle = "#\(CommunityInterestTagCatalog.label(for: tag, isChinese: isChinese))"
        LocalFilterChipButton(
            title: tagTitle,
            isSelected: isSelected
        ) {
            onSelectInterestTag(isSelected ? nil : tag)
        }
    }
}

private struct LocalFilterRowLabel: View {
    let icon: String
    let title: String

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10.5, weight: .semibold))
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .foregroundStyle(Theme.inkSecondary)
        .padding(.trailing, 2)
    }
}

private struct LocalFilterChipButton: View {
    let title: String
    var icon: String? = nil
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 10.5, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(isSelected ? .white : Theme.inkPrimary)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(isSelected ? Theme.action : Theme.pillUnselected)
            )
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.96))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct CommunityLocalBadgesView: View {
    let community: CommunityDto
    let isChinese: Bool

    private var cityName: String? {
        community.cityLabel(isChinese: isChinese)
    }

    private var speciesFilter: LocalCitySpeciesFilter? {
        LocalCitySpeciesFilter(rawValue: community.speciesFocus)
    }

    private var speciesBadgeText: String? {
        speciesFilter?.badgeLabel(isChinese: isChinese)
    }

    private var displayedTags: [String] {
        Array(community.interestTags.prefix(3))
    }

    private var hasContent: Bool {
        cityName != nil || speciesBadgeText != nil || !displayedTags.isEmpty
    }

    var body: some View {
        if hasContent {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if let cityName {
                        cityBadge(cityName)
                    }
                    if let speciesBadgeText, let speciesFilter {
                        speciesBadge(speciesBadgeText, icon: speciesFilter.iconName)
                    }
                    ForEach(displayedTags, id: \.self) { tag in
                        interestTagBadge(tag)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func cityBadge(_ cityName: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: "building.2.fill")
                .font(.system(size: 9.5, weight: .semibold))
            Text(isChinese ? "同城 · \(cityName)" : cityName)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .foregroundStyle(Theme.action)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Theme.tint, in: Capsule())
    }

    @ViewBuilder
    private func speciesBadge(_ text: String, icon: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 9.5, weight: .semibold))
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .foregroundStyle(Theme.inkPrimary)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Theme.surfaceMuted, in: Capsule())
    }

    @ViewBuilder
    private func interestTagBadge(_ tag: String) -> some View {
        Text("#\(CommunityInterestTagCatalog.label(for: tag, isChinese: isChinese))")
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Theme.inkSecondary)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Theme.surfaceMuted, in: Capsule())
    }
}

// MARK: - Compact Horizontal Community Carousel Card

private struct CommunityCarouselCard: View {
    let community: CommunityDto
    let isChinese: Bool
    let onTap: () -> Void

    private var primaryTitle: String {
        isChinese ? community.nameZh : community.nameEn
    }

    private var secondaryTitle: String {
        let other = isChinese ? community.nameEn : community.nameZh
        return other.trimmingCharacters(in: .whitespacesAndNewlines) == primaryTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            ? ""
            : other
    }

    private var descriptionText: String {
        isChinese ? community.descriptionZh : community.descriptionEn
    }

    private var countryLabel: String {
        isChinese ? community.countryNameZh : community.countryNameEn
    }

    private var continentLabel: String {
        community.continentEnum?.label(isChinese: isChinese) ?? community.continent
    }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 10) {
                topMetaRow
                titleAndDescriptionSection
                CommunityLocalBadgesView(
                    community: community,
                    isChinese: isChinese
                )
                Spacer(minLength: 2)
                bottomStatsRow
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .mettageCardSurface(cornerRadius: 20, fill: Theme.card)
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.98))
    }

    @ViewBuilder
    private var topMetaRow: some View {
        HStack(spacing: 8) {
            Text(community.flagEmoji)
                .font(.system(size: 19))
                .frame(width: 34, height: 34)
                .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: 11, style: .continuous))

            HStack(spacing: 4) {
                Text(countryLabel)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.inkPrimary)
                    .lineLimit(1)
                if !community.isJoined {
                    Text("·")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.inkTertiary)
                    Text(continentLabel)
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(Theme.inkSecondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Theme.surfaceMuted, in: Capsule())

            Spacer(minLength: 4)

            if community.isJoined {
                joinedBadge
            }
        }
    }

    @ViewBuilder
    private var joinedBadge: some View {
        HStack(spacing: 3) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 10.5, weight: .semibold))
            Text(isChinese ? "已加入" : "Joined")
                .font(.system(size: 11.5, weight: .semibold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .foregroundStyle(Theme.action)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Theme.tint, in: Capsule())
    }

    @ViewBuilder
    private var titleAndDescriptionSection: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(primaryTitle)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.inkPrimary)
                    .lineLimit(1)

                if !secondaryTitle.isEmpty {
                    Text(secondaryTitle)
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(Theme.inkTertiary)
                        .lineLimit(1)
                }
            }

            if !descriptionText.isEmpty {
                Text(descriptionText)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(2)
                    .lineSpacing(1.5)
                    .multilineTextAlignment(.leading)
            }
        }
    }

    @ViewBuilder
    private var bottomStatsRow: some View {
        HStack(spacing: 6) {
            HStack(spacing: 10) {
                HStack(spacing: 3) {
                    Image(systemName: "person.2.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text(
                        isChinese
                            ? "\(Self.formattedCount(community.memberCount)) 成员"
                            : "\(Self.formattedCount(community.memberCount))"
                    )
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                }
                .foregroundStyle(Theme.inkSecondary)

                HStack(spacing: 3) {
                    Image(systemName: "calendar")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text(
                        isChinese
                            ? "\(community.upcomingEventCount) 活动"
                            : "\(community.upcomingEventCount) events"
                    )
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                }
                .foregroundStyle(Theme.inkSecondary)
            }

            Spacer(minLength: 4)

            HStack(spacing: 3) {
                Text(isChinese ? "进入社区" : "Enter")
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10.5, weight: .bold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 13)
            .padding(.vertical, 7)
            .background(Theme.action, in: Capsule())
        }
    }

    private static func formattedCount(_ count: Int) -> String {
        if count >= 1000 {
            let value = Double(count) / 1000.0
            return String(format: "%.1fk", value)
        }
        return "\(count)"
    }
}
