import XCTest
@testable import Mettage

final class SpotVerifiedPolicyTests: XCTestCase {
    private func makeCalendar(_ tzId: String = "UTC") -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: tzId) ?? .current
        return cal
    }

    private func makeSpot(
        id: String,
        name: String = "测试地点",
        category: String = "cafe",
        source: String = "curated",
        petFriendlyNotes: String? = nil,
        tags: [String]? = nil,
        averageRating: Double? = nil,
        reviewCount: Int? = nil,
        verifiedPolicy: SpotVerifiedPolicyDto? = nil,
        verifiedAt: Date? = nil,
        verifiedBy: String? = nil
    ) -> PetSpotDto {
        PetSpotDto(
            id: id,
            name: name,
            category: category,
            source: source,
            latitude: 31.20,
            longitude: 121.45,
            address: "上海市静安区",
            city: "Shanghai",
            petFriendlyNotes: petFriendlyNotes,
            tags: tags,
            attribution: nil,
            distanceMeters: 500,
            averageRating: averageRating,
            reviewCount: reviewCount,
            verifiedPolicy: verifiedPolicy,
            verifiedAt: verifiedAt,
            verifiedBy: verifiedBy
        )
    }

    // MARK: - V2.0 & Legacy PetSpotDto Decoding

    func testDecodeV2PetSpotDtoWithVerifiedPolicy() throws {
        let json = """
        {
          "id": "spot-v2-cafe",
          "name": "小院咖啡",
          "category": "cafe",
          "source": "curated",
          "latitude": 29.8683,
          "longitude": 121.5440,
          "address": "宁波市鄞州区",
          "city": "Ningbo",
          "petFriendlyNotes": "店内提供免费饮水",
          "tags": ["indoor_ok", "water_bowls"],
          "attribution": null,
          "distanceMeters": 320,
          "averageRating": 4.9,
          "reviewCount": 12,
          "verifiedPolicy": {
            "acceptedPetSizes": ["small", "medium"],
            "openAreas": ["indoor", "patio"],
            "leashPolicy": "required",
            "clinicSpecies": null,
            "clinicSpecialties": null,
            "clinicHours": null,
            "note": "雨天中小型犬牵绳可入室内靠窗区"
          },
          "verifiedAt": "2026-12-30T06:00:00.000Z",
          "verifiedBy": "Metvage 门店核实"
        }
        """

        let decoder = MettageJSON.makeDecoder()
        let spot = try decoder.decode(PetSpotDto.self, from: Data(json.utf8))

        XCTAssertEqual(spot.id, "spot-v2-cafe")
        XCTAssertEqual(spot.verifiedBy, "Metvage 门店核实")
        XCTAssertNotNil(spot.verifiedAt)
        XCTAssertEqual(spot.verifiedPolicy?.parsedAcceptedPetSizes, [.small, .medium])
        XCTAssertEqual(spot.verifiedPolicy?.parsedOpenAreas, [.indoor, .patio])
        XCTAssertEqual(spot.verifiedPolicy?.parsedLeashPolicy, .required)
        XCTAssertEqual(spot.verifiedPolicy?.normalizedNote, "雨天中小型犬牵绳可入室内靠窗区")
        XCTAssertTrue(spot.isOfficiallyVerified)

        let presentation = spot.verificationPresentation
        XCTAssertTrue(presentation.isVerified)
        XCTAssertEqual(presentation.badgeTitle(isChinese: true), "已核实门店规则")
        XCTAssertEqual(presentation.badgeTitle(isChinese: false), "Verified Venue Policy")
        XCTAssertEqual(presentation.formattedVerifiedDate(calendar: makeCalendar("UTC")), "2026-12-30")
        XCTAssertEqual(
            presentation.verifiedMetaLine(isChinese: true, calendar: makeCalendar("UTC")),
            "Metvage 门店核实 · 核实日期 2026-12-30"
        )

        let zhRows = presentation.detailRows(isChinese: true)
        XCTAssertEqual(zhRows.map(\.id), ["accepted_pet_sizes", "open_areas", "leash_policy"])
        XCTAssertEqual(zhRows[0].value, "小型宠 · 中型宠")
        XCTAssertEqual(zhRows[1].value, "室内区 · 露台/外摆")
        XCTAssertEqual(zhRows[2].value, "全程牵绳")
        XCTAssertEqual(presentation.verifiedNote, "雨天中小型犬牵绳可入室内靠窗区")
    }

    func testDecodeLegacyPetSpotDtoWithoutVerificationFields() throws {
        let legacyJSON = """
        {
          "id": "spot-v1-park",
          "name": "老版本草坪",
          "category": "park",
          "source": "curated",
          "latitude": 31.1865,
          "longitude": 121.4622,
          "address": "上海市徐汇区",
          "city": "Shanghai",
          "petFriendlyNotes": "欢迎大型犬",
          "tags": ["large_dog_ok", "fenced"],
          "attribution": null,
          "distanceMeters": 620,
          "averageRating": 4.8,
          "reviewCount": 8
        }
        """

        let decoder = MettageJSON.makeDecoder()
        let spot = try decoder.decode(PetSpotDto.self, from: Data(legacyJSON.utf8))

        XCTAssertEqual(spot.id, "spot-v1-park")
        XCTAssertNil(spot.verifiedPolicy)
        XCTAssertNil(spot.verifiedAt)
        XCTAssertNil(spot.verifiedBy)
        XCTAssertFalse(spot.isOfficiallyVerified)
        XCTAssertEqual(spot.verificationPresentation, .unverified)
        XCTAssertTrue(spot.verificationPresentation.detailRows(isChinese: true).isEmpty)
        XCTAssertNil(spot.verificationPresentation.verifiedNote)
        XCTAssertEqual(
            spot.verificationPresentation.unverifiedNotice(isChinese: true),
            "尚未核实，出发前建议致电确认"
        )
    }

    func testLegacyInitializerRemainsBackwardCompatible() {
        let legacySpot = PetSpotDto(
            id: "legacy-init",
            name: "兼容初始化",
            category: "park",
            source: "curated",
            latitude: 31.2,
            longitude: 121.4,
            address: nil,
            city: nil,
            petFriendlyNotes: nil,
            tags: nil,
            attribution: nil,
            distanceMeters: nil,
            averageRating: nil,
            reviewCount: nil
        )

        XCTAssertNil(legacySpot.verifiedPolicy)
        XCTAssertNil(legacySpot.verifiedAt)
        XCTAssertNil(legacySpot.verifiedBy)
        XCTAssertEqual(legacySpot.verificationPresentation, .unverified)
    }

    // MARK: - Verified vs Unverified Distinction & Anti-Spoofing

    func testVerifiedRequiresBothVerifiedAtAndNonEmptyPolicy() {
        let verifiedDate = ISO8601DateFormatter.parseFlexible("2026-12-30T06:00:00.000Z")!
        let validPolicy = SpotVerifiedPolicyDto.typed(sizes: [.small], areas: [.indoor], leash: .required)
        let emptyPolicy = SpotVerifiedPolicyDto(note: "   ")

        XCTAssertEqual(
            SpotVerificationPresentation.from(verifiedPolicy: validPolicy, verifiedAt: nil, verifiedBy: "Admin"),
            .unverified
        )
        XCTAssertEqual(
            SpotVerificationPresentation.from(verifiedPolicy: nil, verifiedAt: verifiedDate, verifiedBy: "Admin"),
            .unverified
        )
        XCTAssertEqual(
            SpotVerificationPresentation.from(verifiedPolicy: emptyPolicy, verifiedAt: verifiedDate, verifiedBy: "Admin"),
            .unverified
        )
        XCTAssertTrue(
            SpotVerificationPresentation.from(verifiedPolicy: validPolicy, verifiedAt: verifiedDate, verifiedBy: nil).isVerified
        )
    }

    func testUserReviewsNotesAndPolicyTagsNeverMasqueradeAsVerified() {
        let highRatedUserSpot = makeSpot(
            id: "ugc-spoof-attempt",
            name: "高分宠友推荐店",
            category: "cafe",
            source: "user",
            petFriendlyNotes: "已核实门店规则，大型犬可进室内",
            tags: ["large_dog_ok", "indoor_ok", "verified", "cat_friendly"],
            averageRating: 5.0,
            reviewCount: 99,
            verifiedPolicy: nil,
            verifiedAt: nil,
            verifiedBy: nil
        )

        XCTAssertFalse(highRatedUserSpot.isOfficiallyVerified)
        XCTAssertEqual(highRatedUserSpot.verificationPresentation, .unverified)
        XCTAssertFalse(SpotVerificationFilter(verifiedOnly: true).matches(highRatedUserSpot))
        XCTAssertFalse(SpotVerificationFilter(acceptedPetSize: .large).matches(highRatedUserSpot))
        XCTAssertFalse(SpotVerificationFilter(openArea: .indoor).matches(highRatedUserSpot))
    }

    // MARK: - Clinic / Hospital Formatting

    func testHospitalClinicFieldsFormattingBilingual() {
        let verifiedDate = ISO8601DateFormatter.parseFlexible("2026-12-30T08:30:00.000Z")!
        let hospitalPolicy = SpotVerifiedPolicyDto.typed(
            sizes: [.small, .medium, .large],
            areas: [.indoor, .privateRoom],
            leash: .carrierRequired,
            clinicSpecies: [.cat, .dog, .exotic],
            clinicSpecialties: ["猫科专科", "骨科", "24h急诊"],
            clinicHours: "09:00-21:00（夜间急诊 24h）",
            note: "猫诊室与犬诊室独立分区"
        )
        let presentation = SpotVerificationPresentation.from(
            verifiedPolicy: hospitalPolicy,
            verifiedAt: verifiedDate,
            verifiedBy: "Metvage 医院核实"
        )

        XCTAssertTrue(presentation.isVerified)
        XCTAssertTrue(presentation.hasClinicDetails)

        let zhRows = presentation.detailRows(isChinese: true)
        XCTAssertEqual(
            zhRows.map(\.id),
            ["accepted_pet_sizes", "open_areas", "leash_policy", "clinic_species", "clinic_specialties", "clinic_hours"]
        )
        XCTAssertEqual(zhRows.first(where: { $0.id == "accepted_pet_sizes" })?.value, "小型宠 · 中型宠 · 大型宠")
        XCTAssertEqual(zhRows.first(where: { $0.id == "clinic_species" })?.value, "猫 · 犬 · 异宠")
        XCTAssertEqual(zhRows.first(where: { $0.id == "clinic_specialties" })?.value, "猫科专科 · 骨科 · 24h急诊")
        XCTAssertEqual(zhRows.first(where: { $0.id == "clinic_hours" })?.value, "09:00-21:00（夜间急诊 24h）")
        XCTAssertEqual(zhRows.first(where: { $0.id == "leash_policy" })?.value, "需宠物携带箱/包")

        XCTAssertEqual(SpotAcceptedPetSize.small.filterChipLabel(isChinese: true), "小型宠")
        XCTAssertEqual(SpotAcceptedPetSize.medium.filterChipLabel(isChinese: true), "中型宠")
        XCTAssertEqual(SpotAcceptedPetSize.large.filterChipLabel(isChinese: true), "大型宠")

        let enRows = presentation.detailRows(isChinese: false)
        XCTAssertEqual(enRows.first(where: { $0.id == "clinic_species" })?.value, "Cats · Dogs · Exotics")
        XCTAssertEqual(enRows.first(where: { $0.id == "open_areas" })?.value, "Indoor · Private Room")
        XCTAssertEqual(enRows.first(where: { $0.id == "leash_policy" })?.value, "Carrier / Pet Bag Required")
        XCTAssertEqual(presentation.verifiedNote, "猫诊室与犬诊室独立分区")
    }

    // MARK: - SpotVerificationFilter Combinations & Forward Compatibility

    func testVerificationFilterCombinations() {
        let verifiedDate = ISO8601DateFormatter.parseFlexible("2026-12-30T06:00:00.000Z")!

        let cafeSmallMediumIndoorPatio = makeSpot(
            id: "cafe-verified",
            verifiedPolicy: .typed(
                sizes: [.small, .medium],
                areas: [.indoor, .patio],
                leash: .required
            ),
            verifiedAt: verifiedDate,
            verifiedBy: "Metvage 门店核实"
        )
        let parkLargeOutdoor = makeSpot(
            id: "park-verified-large",
            category: "park",
            verifiedPolicy: .typed(
                sizes: [.small, .medium, .large],
                areas: [.outdoor],
                leash: .offLeashArea
            ),
            verifiedAt: verifiedDate,
            verifiedBy: "Metvage 门店核实"
        )
        let hotelLargeIndoor = makeSpot(
            id: "hotel-verified-large-indoor",
            category: "hotel",
            verifiedPolicy: .typed(
                sizes: [.medium, .large],
                areas: [.indoor, .privateRoom],
                leash: .required
            ),
            verifiedAt: verifiedDate,
            verifiedBy: "Metvage 门店核实"
        )
        let unverifiedLargeIndoor = makeSpot(
            id: "unverified-large-indoor",
            tags: ["large_dog_ok", "indoor_ok"],
            averageRating: 4.9,
            reviewCount: 20,
            verifiedPolicy: nil,
            verifiedAt: nil
        )

        let allSpots = [
            cafeSmallMediumIndoorPatio,
            parkLargeOutdoor,
            hotelLargeIndoor,
            unverifiedLargeIndoor,
        ]

        // Inactive filter returns all spots in original order
        XCTAssertEqual(
            SpotVerificationFilter().filter(allSpots).map(\.id),
            ["cafe-verified", "park-verified-large", "hotel-verified-large-indoor", "unverified-large-indoor"]
        )

        // verifiedOnly excludes unverified spots
        XCTAssertEqual(
            SpotVerificationFilter(verifiedOnly: true).filter(allSpots).map(\.id),
            ["cafe-verified", "park-verified-large", "hotel-verified-large-indoor"]
        )

        // acceptedPetSize only matches verified spots accepting that size
        XCTAssertEqual(
            SpotVerificationFilter(acceptedPetSize: .large).filter(allSpots).map(\.id),
            ["park-verified-large", "hotel-verified-large-indoor"]
        )

        // openArea only matches verified spots offering that area
        XCTAssertEqual(
            SpotVerificationFilter(openArea: .indoor).filter(allSpots).map(\.id),
            ["cafe-verified", "hotel-verified-large-indoor"]
        )

        // Combined verifiedOnly + acceptedPetSize + openArea
        XCTAssertEqual(
            SpotVerificationFilter(
                verifiedOnly: true,
                acceptedPetSize: .large,
                openArea: .indoor
            ).filter(allSpots).map(\.id),
            ["hotel-verified-large-indoor"]
        )

        // Combined small + patio
        XCTAssertEqual(
            SpotVerificationFilter(
                verifiedOnly: true,
                acceptedPetSize: .small,
                openArea: .patio
            ).filter(allSpots).map(\.id),
            ["cafe-verified"]
        )
    }

    func testForwardCompatibleDecodingIgnoresUnknownEnumValuesGracefully() throws {
        let futureJSON = """
        {
          "acceptedPetSizes": ["small", "giant_future_size", "SMALL"],
          "openAreas": ["patio", "rooftop_garden", "patio"],
          "leashPolicy": "required",
          "clinicSpecies": ["cat", "avian"],
          "clinicSpecialties": ["皮肤科", "  ", "皮肤科"],
          "note": "  向前兼容测试  "
        }
        """

        let policy = try MettageJSON.makeDecoder().decode(
            SpotVerifiedPolicyDto.self,
            from: Data(futureJSON.utf8)
        )

        XCTAssertEqual(policy.parsedAcceptedPetSizes, [.small])
        XCTAssertEqual(policy.parsedOpenAreas, [.patio])
        XCTAssertEqual(policy.parsedLeashPolicy, .required)
        XCTAssertEqual(policy.parsedClinicSpecies, [.cat])
        XCTAssertEqual(policy.normalizedClinicSpecialties, ["皮肤科"])
        XCTAssertEqual(policy.normalizedNote, "向前兼容测试")
    }

    // MARK: - Query Parameter Construction (P1-2)

    func testVerificationFilterQueryParameters() {
        XCTAssertEqual(SpotVerificationFilter().queryParameters(), [:])

        XCTAssertEqual(
            SpotVerificationFilter(verifiedOnly: true).queryParameters(),
            ["verifiedOnly": "true"]
        )

        XCTAssertEqual(
            SpotVerificationFilter(acceptedPetSize: .large).queryParameters(),
            ["acceptedPetSize": "large"]
        )

        XCTAssertEqual(
            SpotVerificationFilter(openArea: .privateRoom).queryParameters(),
            ["openArea": "private_room"]
        )

        XCTAssertEqual(
            SpotVerificationFilter(
                verifiedOnly: true,
                acceptedPetSize: .medium,
                openArea: .patio
            ).queryParameters(),
            [
                "verifiedOnly": "true",
                "acceptedPetSize": "medium",
                "openArea": "patio",
            ]
        )
    }

    // MARK: - Offline Fallback Red Line (P1-1)

    func testOfflineFallbackSpotsContainZeroVerifiedSpots() {
        let fallbackSpots = ExploreMapView.offlineFallbackSpots
        XCTAssertFalse(fallbackSpots.isEmpty)

        for spot in fallbackSpots {
            XCTAssertNil(spot.verifiedPolicy, "Offline fallback spot \(spot.id) must not carry verifiedPolicy")
            XCTAssertNil(spot.verifiedAt, "Offline fallback spot \(spot.id) must not carry verifiedAt")
            XCTAssertNil(spot.verifiedBy, "Offline fallback spot \(spot.id) must not carry verifiedBy")
            XCTAssertFalse(spot.isOfficiallyVerified, "Offline fallback spot \(spot.id) must never masquerade as verified")
            XCTAssertEqual(spot.verificationPresentation, .unverified)
        }

        XCTAssertTrue(SpotVerificationFilter(verifiedOnly: true).filter(fallbackSpots).isEmpty)
    }

    // MARK: - Dual-Format (camelCase + snake_case) Decoding (P2-1)

    func testDecodeSnakeCasePetSpotAndPolicyFields() throws {
        let snakeJSON = """
        {
          "id": "spot-snake-clinic",
          "name": "蛇形字段宠物医院",
          "category": "hospital",
          "source": "curated",
          "latitude": 29.8701,
          "longitude": 121.5512,
          "address": "宁波市海曙区",
          "city": "Ningbo",
          "petFriendlyNotes": "独立猫诊室",
          "tags": ["indoor_ok"],
          "attribution": null,
          "distanceMeters": 450,
          "averageRating": 4.9,
          "reviewCount": 6,
          "verified_policy": {
            "accepted_pet_sizes": ["small", "medium", "large"],
            "open_areas": ["indoor", "private_room"],
            "leash_policy": "carrier_required",
            "clinic_species": ["cat", "dog", "exotic"],
            "clinic_specialties": ["猫科专科", "骨科"],
            "clinic_hours": "09:00-21:00",
            "note": "蛇形键完整兼容"
          },
          "verified_at": "2026-12-30T08:00:00.000Z",
          "verified_by": "Metvage 门店核实"
        }
        """

        let spot = try MettageJSON.makeDecoder().decode(PetSpotDto.self, from: Data(snakeJSON.utf8))

        XCTAssertTrue(spot.isOfficiallyVerified)
        XCTAssertEqual(spot.verifiedBy, "Metvage 门店核实")
        XCTAssertNotNil(spot.verifiedAt)
        XCTAssertEqual(spot.verifiedPolicy?.parsedAcceptedPetSizes, [.small, .medium, .large])
        XCTAssertEqual(spot.verifiedPolicy?.parsedOpenAreas, [.indoor, .privateRoom])
        XCTAssertEqual(spot.verifiedPolicy?.parsedLeashPolicy, .carrierRequired)
        XCTAssertEqual(spot.verifiedPolicy?.parsedClinicSpecies, [.cat, .dog, .exotic])
        XCTAssertEqual(spot.verifiedPolicy?.normalizedClinicSpecialties, ["猫科专科", "骨科"])
        XCTAssertEqual(spot.verifiedPolicy?.normalizedClinicHours, "09:00-21:00")
        XCTAssertEqual(spot.verifiedPolicy?.normalizedNote, "蛇形键完整兼容")
    }

    func testCamelCaseTakesPrecedenceOverSnakeCaseWhenBothPresent() throws {
        let mixedJSON = """
        {
          "id": "spot-mixed",
          "name": "双格式优先测试",
          "category": "cafe",
          "source": "curated",
          "latitude": 31.20,
          "longitude": 121.45,
          "verifiedPolicy": {
            "acceptedPetSizes": ["small"],
            "accepted_pet_sizes": ["large"],
            "openAreas": ["patio"],
            "open_areas": ["indoor"],
            "leashPolicy": "required",
            "leash_policy": "carrier_required"
          },
          "verified_policy": {
            "accepted_pet_sizes": ["large"]
          },
          "verifiedAt": "2026-12-30T09:00:00.000Z",
          "verified_at": "2025-01-01T00:00:00.000Z",
          "verifiedBy": "Camel Verifier",
          "verified_by": "Snake Verifier"
        }
        """

        let spot = try MettageJSON.makeDecoder().decode(PetSpotDto.self, from: Data(mixedJSON.utf8))

        XCTAssertEqual(spot.verifiedBy, "Camel Verifier")
        XCTAssertEqual(spot.verificationPresentation.formattedVerifiedDate(calendar: makeCalendar("UTC")), "2026-12-30")
        XCTAssertEqual(spot.verifiedPolicy?.parsedAcceptedPetSizes, [.small])
        XCTAssertEqual(spot.verifiedPolicy?.parsedOpenAreas, [.patio])
        XCTAssertEqual(spot.verifiedPolicy?.parsedLeashPolicy, .required)
    }

    // MARK: - Live Detail Snapshot Resolution After Revocation (P2-4)

    func testResolvedSpotReflectsVerificationRevocationImmediately() {
        let verifiedDate = ISO8601DateFormatter.parseFlexible("2026-12-30T06:00:00.000Z")!
        let originallyVerified = makeSpot(
            id: "spot-revoke-1",
            name: "原核实门店",
            verifiedPolicy: .typed(sizes: [.small, .medium], areas: [.indoor], leash: .required),
            verifiedAt: verifiedDate,
            verifiedBy: "Metvage 门店核实"
        )
        let revokedLatest = makeSpot(
            id: "spot-revoke-1",
            name: "原核实门店",
            verifiedPolicy: nil,
            verifiedAt: nil,
            verifiedBy: nil
        )
        let otherSpot = makeSpot(id: "spot-other", name: "其他门店")

        let resolvedAfterRevoke = ExploreMapView.resolvedSpot(
            for: originallyVerified,
            in: [otherSpot, revokedLatest]
        )
        XCTAssertEqual(resolvedAfterRevoke.id, "spot-revoke-1")
        XCTAssertFalse(resolvedAfterRevoke.isOfficiallyVerified)
        XCTAssertEqual(resolvedAfterRevoke.verificationPresentation, .unverified)
        XCTAssertNil(resolvedAfterRevoke.verifiedPolicy)
        XCTAssertNil(resolvedAfterRevoke.verifiedAt)

        // Falls back to selected snapshot if spot is absent from current list
        let resolvedWhenAbsent = ExploreMapView.resolvedSpot(
            for: revokedLatest,
            in: [otherSpot]
        )
        XCTAssertEqual(resolvedWhenAbsent, revokedLatest)
    }
}
