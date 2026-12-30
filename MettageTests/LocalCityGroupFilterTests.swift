import XCTest
@testable import Mettage

final class LocalCityGroupFilterTests: XCTestCase {
    private let decoder = JSONDecoder()

    // MARK: - Fixtures

    private var sampleCommunities: [CommunityDto] {
        [
            CommunityDto(
                id: "nb-1",
                slug: "ningbo-short-leg-walks",
                continent: CommunityContinent.asia.rawValue,
                countryCode: "CN",
                countryNameZh: "中国",
                countryNameEn: "China",
                nameZh: "宁波短腿遛弯小组",
                nameEn: "Ningbo Short-Leg Dog Walks",
                descriptionZh: "短腿狗狗公园慢步局",
                descriptionEn: "Short-leg dog walks",
                flagEmoji: "🇨🇳",
                cityNameZh: "宁波",
                cityNameEn: "Ningbo",
                speciesFocus: "dog",
                interestTags: ["short_leg", "city_walk", "hiking"]
            ),
            CommunityDto(
                id: "nb-2",
                slug: "ningbo-indoor-cats",
                continent: CommunityContinent.asia.rawValue,
                countryCode: "CN",
                countryNameZh: "中国",
                countryNameEn: "China",
                nameZh: "宁波室内猫咪互助圈",
                nameEn: "Ningbo Indoor Cat Circle",
                descriptionZh: "室内猫咪互助",
                descriptionEn: "Indoor cat circle",
                flagEmoji: "🇨🇳",
                cityNameZh: "宁波",
                cityNameEn: "Ningbo",
                speciesFocus: "cat",
                interestTags: ["indoor_cat", "senior_care", "home_care"]
            ),
            CommunityDto(
                id: "nb-3",
                slug: "ningbo-weekend-pet-trails",
                continent: CommunityContinent.asia.rawValue,
                countryCode: "CN",
                countryNameZh: "中国",
                countryNameEn: "China",
                nameZh: "宁波周末携宠轻徒步",
                nameEn: "Ningbo Weekend Pet Trails",
                descriptionZh: "周末携宠轻徒步",
                descriptionEn: "Weekend pet trails",
                flagEmoji: "🇨🇳",
                cityNameZh: "宁波",
                cityNameEn: "Ningbo",
                speciesFocus: "all",
                interestTags: ["hiking", "cafe_meetup", "weekend_trip"]
            ),
            CommunityDto(
                id: "sh-1",
                slug: "cn-shanghai",
                continent: CommunityContinent.asia.rawValue,
                countryCode: "CN",
                countryNameZh: "中国",
                countryNameEn: "China",
                nameZh: "上海滨江毛孩子圈",
                nameEn: "Shanghai Riverside Pets",
                descriptionZh: "徐汇滨江日落遛狗",
                descriptionEn: "Xuhui Riverside sunset walks",
                flagEmoji: "🇨🇳",
                cityNameZh: "上海",
                cityNameEn: "Shanghai",
                speciesFocus: "all",
                interestTags: ["city_walk", "cafe_meetup"]
            ),
            CommunityDto(
                id: "global-1",
                slug: "global-no-city",
                continent: CommunityContinent.europe.rawValue,
                countryCode: "DE",
                countryNameZh: "德国",
                countryNameEn: "Germany",
                nameZh: "欧洲跨城宠友",
                nameEn: "Europe Cross-City Pets",
                descriptionZh: "无城市字段旧社区",
                descriptionEn: "Legacy community without city",
                flagEmoji: "🇩🇪"
            ),
        ]
    }

    // MARK: - JSON Backward Compatibility & V2.0 Decoding

    func testLegacyCommunitiesJsonDecodesWithSafeDefaults() throws {
        let legacyJSON = """
        {
          "continents": [
            { "code": "asia", "nameZh": "亚洲", "nameEn": "Asia", "communityCount": 1 }
          ],
          "items": [
            {
              "id": "legacy-1",
              "slug": "cn-shanghai",
              "continent": "asia",
              "countryCode": "CN",
              "countryNameZh": "中国",
              "countryNameEn": "China",
              "nameZh": "上海滨江毛孩子圈",
              "nameEn": "Shanghai Riverside Pets",
              "descriptionZh": "旧版响应无城市和兴趣字段",
              "descriptionEn": "Legacy response without city or tags",
              "flagEmoji": "🇨🇳",
              "memberCount": 1200,
              "isJoined": false,
              "upcomingEventCount": 1,
              "postCount": 5
            }
          ]
        }
        """

        let response = try decoder.decode(
            CommunitiesResponseDto.self,
            from: Data(legacyJSON.utf8)
        )

        XCTAssertTrue(response.cities.isEmpty)
        XCTAssertEqual(response.items.count, 1)
        let item = try XCTUnwrap(response.items.first)
        XCTAssertNil(item.cityNameZh)
        XCTAssertNil(item.cityNameEn)
        XCTAssertEqual(item.speciesFocus, "all")
        XCTAssertTrue(item.interestTags.isEmpty)
    }

    func testV2CommunitiesJsonDecodesCitiesAndLocalGroupMetadata() throws {
        let v2JSON = """
        {
          "continents": [
            { "code": "asia", "nameZh": "亚洲", "nameEn": "Asia", "communityCount": 2 }
          ],
          "cities": [
            { "nameZh": "宁波", "nameEn": "Ningbo", "communityCount": 3 },
            { "nameZh": "上海", "nameEn": "Shanghai", "communityCount": 1 }
          ],
          "data": [
            {
              "id": "nb-1",
              "slug": "ningbo-short-leg-walks",
              "continent": "asia",
              "countryCode": "CN",
              "countryNameZh": "中国",
              "countryNameEn": "China",
              "cityNameZh": "宁波",
              "cityNameEn": "Ningbo",
              "speciesFocus": "dog",
              "interestTags": ["short_leg", "city_walk", "hiking"],
              "nameZh": "宁波短腿遛弯小组",
              "nameEn": "Ningbo Short-Leg Dog Walks",
              "descriptionZh": "短腿狗狗散步",
              "descriptionEn": "Short-leg dog walks",
              "flagEmoji": "🇨🇳",
              "memberCount": 386,
              "isJoined": true,
              "upcomingEventCount": 1,
              "postCount": 14
            },
            {
              "id": "nb-unknown",
              "slug": "ningbo-unknown-species",
              "continent": "asia",
              "countryCode": "CN",
              "countryNameZh": "中国",
              "countryNameEn": "China",
              "cityNameZh": "宁波",
              "cityNameEn": "Ningbo",
              "speciesFocus": "unexpected_value",
              "interestTags": ["  Hiking ", ""],
              "nameZh": "容错社区",
              "nameEn": "Fallback Community",
              "descriptionZh": "",
              "descriptionEn": "",
              "flagEmoji": "🇨🇳"
            }
          ]
        }
        """

        let response = try decoder.decode(
            CommunitiesResponseDto.self,
            from: Data(v2JSON.utf8)
        )

        XCTAssertEqual(response.cities.count, 2)
        XCTAssertEqual(response.cities[0].nameZh, "宁波")
        XCTAssertEqual(response.cities[0].nameEn, "Ningbo")
        XCTAssertEqual(response.cities[0].communityCount, 3)

        XCTAssertEqual(response.items.count, 2)
        XCTAssertEqual(response.items[0].cityNameZh, "宁波")
        XCTAssertEqual(response.items[0].cityNameEn, "Ningbo")
        XCTAssertEqual(response.items[0].speciesFocus, "dog")
        XCTAssertEqual(response.items[0].interestTags, ["short_leg", "city_walk", "hiking"])

        // Invalid species falls back to "all", tags are normalized and blank entries dropped
        XCTAssertEqual(response.items[1].speciesFocus, "all")
        XCTAssertEqual(response.items[1].interestTags, ["hiking"])
    }

    func testOfflineFallbackDataIncludesThreeNingboLocalInterestGroups() {
        let fallback = ExploreFallbackData.communitiesResponse
        let ningboSlugs = Set(
            fallback.items
                .filter { $0.cityNameZh == "宁波" && $0.cityNameEn == "Ningbo" }
                .map(\.slug)
        )

        XCTAssertEqual(
            ningboSlugs,
            ["ningbo-short-leg-walks", "ningbo-indoor-cats", "ningbo-weekend-pet-trails"]
        )
        XCTAssertEqual(fallback.cities.first?.nameZh, "宁波")
        XCTAssertEqual(fallback.cities.first?.communityCount, 3)
    }

    // MARK: - Manual City Selection Without Location Permission

    func testManualCitySelectionWorksWithoutLocationPermissionForNingboAndShanghai() {
        XCTAssertFalse(LocalCityGroupFilter.requiresLocationPermission)

        var filter = LocalCityGroupFilter()
        XCTAssertFalse(filter.hasActiveFilters)
        XCTAssertEqual(filter.filter(sampleCommunities).count, sampleCommunities.count)

        // Pick Ningbo in Chinese
        filter.selectCity("宁波")
        XCTAssertTrue(filter.hasActiveFilters)
        XCTAssertEqual(
            filter.filter(sampleCommunities).map(\.slug),
            ["ningbo-short-leg-walks", "ningbo-indoor-cats", "ningbo-weekend-pet-trails"]
        )

        // Pick Ningbo in English (case-insensitive, with whitespace)
        filter.selectCity("  ningbo  ")
        XCTAssertEqual(
            filter.filter(sampleCommunities).map(\.slug),
            ["ningbo-short-leg-walks", "ningbo-indoor-cats", "ningbo-weekend-pet-trails"]
        )

        // Pick Shanghai
        filter.selectCity("Shanghai")
        XCTAssertEqual(filter.filter(sampleCommunities).map(\.slug), ["cn-shanghai"])

        // Summary selection matching works across Zh and En
        let shanghaiSummary = CommunityCitySummaryDto(nameZh: "上海", nameEn: "Shanghai", communityCount: 1)
        let ningboSummary = CommunityCitySummaryDto(nameZh: "宁波", nameEn: "Ningbo", communityCount: 3)
        XCTAssertTrue(filter.isCitySelected(shanghaiSummary))
        XCTAssertFalse(filter.isCitySelected(ningboSummary))
    }

    // MARK: - Species Filter (cat / dog include all)

    func testSpeciesFilterCatAndDogIncludeAllSpeciesGroups() {
        var filter = LocalCityGroupFilter(selectedCity: "宁波")

        filter.selectSpecies(.cat)
        XCTAssertEqual(
            filter.filter(sampleCommunities).map(\.slug),
            ["ningbo-indoor-cats", "ningbo-weekend-pet-trails"]
        )

        filter.selectSpecies(.dog)
        XCTAssertEqual(
            filter.filter(sampleCommunities).map(\.slug),
            ["ningbo-short-leg-walks", "ningbo-weekend-pet-trails"]
        )

        filter.selectSpecies(.all)
        XCTAssertEqual(
            filter.filter(sampleCommunities).map(\.slug),
            ["ningbo-short-leg-walks", "ningbo-indoor-cats", "ningbo-weekend-pet-trails"]
        )
    }

    // MARK: - Interest Tag Filtering & Combined Empty State

    func testInterestTagFilterAndCombinedEmptyState() {
        var filter = LocalCityGroupFilter(selectedCity: "宁波")

        filter.selectInterestTag("hiking")
        XCTAssertEqual(
            filter.filter(sampleCommunities).map(\.slug),
            ["ningbo-short-leg-walks", "ningbo-weekend-pet-trails"]
        )

        filter.selectInterestTag("  INDOOR_CAT ")
        XCTAssertEqual(
            filter.filter(sampleCommunities).map(\.slug),
            ["ningbo-indoor-cats"]
        )

        // Combined conflict: Ningbo + cat + short_leg -> empty state
        filter.selectSpecies(.cat)
        filter.selectInterestTag("short_leg")
        XCTAssertTrue(filter.filter(sampleCommunities).isEmpty)
        XCTAssertTrue(filter.hasActiveFilters)

        // Reset restores all groups
        filter.reset()
        XCTAssertFalse(filter.hasActiveFilters)
        XCTAssertEqual(filter.filter(sampleCommunities).count, sampleCommunities.count)
    }

    // MARK: - Deriving Cities & Interest Tags

    func testDerivesAvailableCitiesAndInterestTagsFromCommunities() {
        let derivedCities = LocalCityGroupFilter.availableCities(from: sampleCommunities)
        XCTAssertEqual(derivedCities.map(\.nameZh), ["宁波", "上海"])
        XCTAssertEqual(derivedCities.map(\.communityCount), [3, 1])

        let tags = LocalCityGroupFilter.availableInterestTags(from: sampleCommunities)
        XCTAssertTrue(tags.contains("hiking"))
        XCTAssertTrue(tags.contains("short_leg"))
        XCTAssertTrue(tags.contains("indoor_cat"))
        // Top frequency tags (count == 2) appear before single-occurrence tags
        XCTAssertEqual(Set(tags.prefix(3)), Set(["cafe_meetup", "city_walk", "hiking"]))

        // Scoped interest tags for Ningbo + cat keep only cat/all Ningbo tags
        let ningboCatFilter = LocalCityGroupFilter(selectedCity: "宁波", selectedSpecies: .cat)
        let scopedTags = ningboCatFilter.availableInterestTags(in: sampleCommunities)
        XCTAssertTrue(scopedTags.contains("indoor_cat"))
        XCTAssertTrue(scopedTags.contains("hiking"))
        XCTAssertFalse(scopedTags.contains("short_leg"))
    }

    // MARK: - Account Switching Reset

    func testAccountSwitchClearsFiltersWhileSameAccountPreservesState() {
        let accountA = UUID()
        let accountB = UUID()

        var filter = LocalCityGroupFilter(
            activeAccountId: accountA,
            selectedCity: "宁波",
            selectedSpecies: .dog,
            selectedInterestTag: "short_leg"
        )

        // Same account is a no-op
        XCTAssertFalse(filter.switchAccount(to: accountA))
        XCTAssertEqual(filter.selectedCity, "宁波")
        XCTAssertEqual(filter.selectedSpecies, .dog)
        XCTAssertEqual(filter.selectedInterestTag, "short_leg")

        // Switching to a different account clears selections
        XCTAssertTrue(filter.switchAccount(to: accountB))
        XCTAssertEqual(filter.activeAccountId, accountB)
        XCTAssertNil(filter.selectedCity)
        XCTAssertEqual(filter.selectedSpecies, .all)
        XCTAssertNil(filter.selectedInterestTag)
        XCTAssertFalse(filter.hasActiveFilters)

        // Signing out (nil) also clears selections
        filter.selectCity("上海")
        XCTAssertTrue(filter.switchAccount(to: nil))
        XCTAssertNil(filter.activeAccountId)
        XCTAssertNil(filter.selectedCity)
    }

    // MARK: - Cross-Account & Continent Switch Race Protection

    func testCrossAccountSwitchRejectsDelayedResponseFromPreviousAccount() {
        let accountA = UUID()
        let accountB = UUID()
        var gate = CommunityLoadGate()

        // Account A starts an in-flight request
        let tokenA = gate.beginLoad(accountID: accountA, continent: .asia)
        XCTAssertTrue(
            gate.shouldCommit(token: tokenA, currentAccountID: accountA, currentContinent: .asia)
        )

        // User switches to Account B: invalidate previous account and launch B's load
        gate.invalidate(accountID: accountB, continent: .asia)
        let tokenB = gate.beginLoad(accountID: accountB, continent: .asia)
        XCTAssertGreaterThan(tokenB.requestGeneration, tokenA.requestGeneration)

        // Account A's delayed response arrives after switch -> must be rejected
        XCTAssertFalse(
            gate.shouldCommit(token: tokenA, currentAccountID: accountB, currentContinent: .asia)
        )
        // Even if checked against stale accountA, generation mismatch still rejects it
        XCTAssertFalse(
            gate.shouldCommit(token: tokenA, currentAccountID: accountA, currentContinent: .asia)
        )

        // Account B's fresh response commits normally
        XCTAssertTrue(
            gate.shouldCommit(token: tokenB, currentAccountID: accountB, currentContinent: .asia)
        )

        // Switching continent invalidates Account B's asia response
        let tokenBEurope = gate.beginLoad(accountID: accountB, continent: .europe)
        XCTAssertFalse(
            gate.shouldCommit(token: tokenB, currentAccountID: accountB, currentContinent: .europe)
        )
        XCTAssertTrue(
            gate.shouldCommit(token: tokenBEurope, currentAccountID: accountB, currentContinent: .europe)
        )

        // Signing out (nil) rejects Account B's response until guest load commits
        gate.invalidate(accountID: nil, continent: .europe)
        XCTAssertFalse(
            gate.shouldCommit(token: tokenBEurope, currentAccountID: nil, currentContinent: .europe)
        )
    }

    // MARK: - Stale City Clearing After Continent Switch

    func testContinentSwitchClearsUnavailableSelectedCityAndKeepsValidCity() {
        var filter = LocalCityGroupFilter(selectedCity: "宁波")
        let europeCities = [
            CommunityCitySummaryDto(nameZh: "柏林", nameEn: "Berlin", communityCount: 1),
            CommunityCitySummaryDto(nameZh: "伦敦", nameEn: "London", communityCount: 1),
        ]

        // Ningbo does not exist in Europe -> automatically resets to nil ("All Cities")
        XCTAssertTrue(filter.reconcileSelectedCity(with: europeCities))
        XCTAssertNil(filter.selectedCity)

        // Reconciling when already nil is a no-op
        XCTAssertFalse(filter.reconcileSelectedCity(with: europeCities))

        // Selecting a valid city in Europe (case-insensitive English) is preserved
        filter.selectCity("berlin")
        XCTAssertFalse(filter.reconcileSelectedCity(with: europeCities))
        XCTAssertEqual(filter.selectedCity, "berlin")

        // Switching to a continent with no city summaries clears selected city to nil
        XCTAssertTrue(filter.reconcileSelectedCity(with: []))
        XCTAssertNil(filter.selectedCity)
    }

    // MARK: - Snake Case & Dual-Format JSON Decoding

    func testSnakeCaseV2CommunitiesJsonDecodesCompletely() throws {
        let snakeCaseJSON = """
        {
          "continents": [
            { "code": "asia", "nameZh": "亚洲", "nameEn": "Asia", "communityCount": 1 }
          ],
          "cities": [
            { "city_name_zh": "宁波", "city_name_en": "Ningbo", "community_count": 3 },
            { "cityNameZh": "杭州", "city_name_zh": "旧杭州", "cityNameEn": "Hangzhou", "city_name_en": "OldHangzhou", "communityCount": 2, "community_count": 9 }
          ],
          "items": [
            {
              "id": "nb-snake-1",
              "slug": "ningbo-short-leg-walks",
              "continent": "asia",
              "countryCode": "CN",
              "countryNameZh": "中国",
              "countryNameEn": "China",
              "city_name_zh": "宁波",
              "city_name_en": "Ningbo",
              "species_focus": "dog",
              "interest_tags": ["short_leg", "city_walk", "hiking"],
              "nameZh": "宁波短腿遛弯小组",
              "nameEn": "Ningbo Short-Leg Dog Walks",
              "descriptionZh": "短腿狗狗散步",
              "descriptionEn": "Short-leg dog walks",
              "flagEmoji": "🇨🇳",
              "memberCount": 386,
              "isJoined": true,
              "upcomingEventCount": 1,
              "postCount": 14
            },
            {
              "id": "hz-priority-1",
              "slug": "hangzhou-cats",
              "continent": "asia",
              "countryCode": "CN",
              "countryNameZh": "中国",
              "countryNameEn": "China",
              "cityNameZh": "杭州",
              "city_name_zh": "旧杭州",
              "cityNameEn": "Hangzhou",
              "city_name_en": "OldHangzhou",
              "speciesFocus": "cat",
              "species_focus": "dog",
              "interestTags": ["indoor_cat"],
              "interest_tags": ["short_leg"],
              "nameZh": "杭州猫咪小组",
              "nameEn": "Hangzhou Cat Club",
              "descriptionZh": "",
              "descriptionEn": "",
              "flagEmoji": "🇨🇳"
            }
          ]
        }
        """

        let response = try decoder.decode(
            CommunitiesResponseDto.self,
            from: Data(snakeCaseJSON.utf8)
        )

        XCTAssertEqual(response.cities.count, 2)
        XCTAssertEqual(response.cities[0].nameZh, "宁波")
        XCTAssertEqual(response.cities[0].nameEn, "Ningbo")
        XCTAssertEqual(response.cities[0].communityCount, 3)

        // camelCase takes precedence over snake_case in CommunityCitySummaryDto
        XCTAssertEqual(response.cities[1].nameZh, "杭州")
        XCTAssertEqual(response.cities[1].nameEn, "Hangzhou")
        XCTAssertEqual(response.cities[1].communityCount, 2)

        XCTAssertEqual(response.items.count, 2)
        XCTAssertEqual(response.items[0].cityNameZh, "宁波")
        XCTAssertEqual(response.items[0].cityNameEn, "Ningbo")
        XCTAssertEqual(response.items[0].speciesFocus, "dog")
        XCTAssertEqual(response.items[0].interestTags, ["short_leg", "city_walk", "hiking"])

        // camelCase takes precedence over snake_case in CommunityDto
        XCTAssertEqual(response.items[1].cityNameZh, "杭州")
        XCTAssertEqual(response.items[1].cityNameEn, "Hangzhou")
        XCTAssertEqual(response.items[1].speciesFocus, "cat")
        XCTAssertEqual(response.items[1].interestTags, ["indoor_cat"])
    }
}
