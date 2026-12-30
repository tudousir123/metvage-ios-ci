import SwiftUI
import MapKit

/// Full-screen pushed detail view for a Pet Travel Guide & its Destination Q&A thread.
struct TravelGuideDetailView: View {
    private struct LightboxSelection: Identifiable {
        let id = UUID()
        let index: Int
    }

    let initialGuide: TravelGuideDto
    let session: AppSession
    let repo: DataRepository
    var onQuestionCountChanged: ((Int) -> Void)? = nil

    @State private var guide: TravelGuideDto
    @State private var questions: [TravelGuideQuestionDto]
    @State private var isLoadingDetail: Bool = false
    @State private var isSubmitting: Bool = false
    @State private var composerError: String? = nil
    @State private var questionComposerResetID = UUID()
    @State private var lightboxSelection: LightboxSelection? = nil

    init(
        initialGuide: TravelGuideDto,
        session: AppSession,
        repo: DataRepository,
        onQuestionCountChanged: ((Int) -> Void)? = nil
    ) {
        self.initialGuide = initialGuide
        self.session = session
        self.repo = repo
        self.onQuestionCountChanged = onQuestionCountChanged
        _guide = State(initialValue: initialGuide)
        _questions = State(initialValue: initialGuide.questions ?? [])
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.base) {
                heroCard

                if !guide.photoUrls.isEmpty {
                    photoGalleryStrip
                }

                if !guide.highlights.isEmpty {
                    highlightsStrip
                }

                if let lat = guide.startLat, let lng = guide.startLng {
                    trailheadMapCard(lat: lat, lng: lng)
                }

                if !guide.petTips.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    petTipsCard
                }

                routeSummaryCard

                qaSection
            }
            .padding(.horizontal, Theme.Spacing.base)
            .padding(.top, Theme.Spacing.md)
            .padding(.bottom, Theme.Spacing.lg)
        }
        .background(Theme.canvas.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            TravelGuideQAComposerBar(
                session: session,
                repo: repo,
                isSubmitting: isSubmitting,
                composerError: composerError,
                resetID: questionComposerResetID,
                onSubmit: submitQuestion
            )
        }
        .navigationTitle(session.t("出游路书", "Travel Guide"))
        .navigationBarTitleDisplayMode(.inline)
        .environment(\.colorScheme, .light)
        .task {
            await loadDetail()
        }
        .fullScreenCover(item: $lightboxSelection) { selection in
            FullScreenMediaViewer(
                items: galleryMediaItems,
                isChinese: session.isChinese,
                currentIndex: selection.index
            )
        }
    }

    // MARK: - Top Outdoor Editorial Hero Card

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            // Category + Destination pills
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: guide.categoryEnum.iconName)
                        .font(.system(size: 12, weight: .bold))
                    Text(guide.categoryEnum.label(isChinese: session.isChinese))
                        .font(Theme.Typography.metaSemibold)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .foregroundStyle(Theme.action)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(.white.opacity(0.92), in: Capsule())

                if !guide.destination.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.system(size: 12, weight: .semibold))
                        Text(guide.destination)
                            .font(Theme.Typography.metaSemibold)
                            .lineLimit(1)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(.white.opacity(0.18), in: Capsule())
                }

                Spacer(minLength: 4)
            }

            // Title
            Text(guide.title)
                .font(Theme.Typography.display)
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)

            // 3-Column Metrics Strip
            HStack(spacing: 0) {
                heroMetricCell(
                    label: session.t("参考里程", "Distance"),
                    value: TravelGuideFormatting.distanceLabel(guide.distanceKm) ?? "--"
                )

                Rectangle()
                    .fill(.white.opacity(0.22))
                    .frame(width: 0.8, height: 32)

                heroMetricCell(
                    label: session.t("预计耗时", "Duration"),
                    value: TravelGuideFormatting.durationLabel(guide.durationHours) ?? "--"
                )

                Rectangle()
                    .fill(.white.opacity(0.22))
                    .frame(width: 0.8, height: 32)

                heroMetricCell(
                    label: session.t("路线难度", "Difficulty"),
                    value: guide.difficultyEnum.label(isChinese: session.isChinese)
                )
            }
            .padding(.vertical, 12)
            .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
                    .strokeBorder(.white.opacity(0.18), lineWidth: 0.8)
            )

            // Leash Policy & Suitable Pet Size Header Pills
            if guide.leashPolicyEnum != nil || guide.suitablePetSizeEnum != nil {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        if let leash = guide.leashPolicyEnum {
                            heroPolicyPill(
                                icon: leash.iconName,
                                text: leash.label(isChinese: session.isChinese)
                            )
                        }
                        if let petSize = guide.suitablePetSizeEnum {
                            heroPolicyPill(
                                icon: petSize.iconName,
                                text: petSize.label(isChinese: session.isChinese)
                            )
                        }
                    }
                }
            }

            // Author Pet Row
            HStack(spacing: 8) {
                TravelGuideAuthorAvatarView(authorPet: guide.authorPet, size: 28)

                VStack(alignment: .leading, spacing: 1) {
                    Text(guide.authorPet?.nickname ?? session.t("毛孩子探路官", "Trail Explorer"))
                        .font(Theme.Typography.label)
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    if let createdAt = guide.createdAt {
                        Text(session.t("分享于 ", "Shared ") + createdAt.relativeLabel(isChinese: session.isChinese))
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(.white.opacity(0.80))
                            .lineLimit(1)
                    }
                }

                Spacer()
            }
            .padding(.top, 2)
        }
        .padding(Theme.Spacing.base + 2)
        .background(Theme.heroBackground)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous))
        .mettageCardShadow()
    }

    private func heroPolicyPill(icon: String, text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .bold))
            Text(text)
                .font(Theme.Typography.metaSemibold)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .background(.white.opacity(0.18), in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(.white.opacity(0.24), lineWidth: 0.8)
        )
    }

    private func heroMetricCell(label: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(Theme.Typography.label)
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.78))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Multi-Photo Gallery

    private var galleryMediaItems: [PostMediaItem] {
        guide.photoUrls.enumerated().map { idx, urlString in
            PostMediaItem(
                id: "\(idx)-\(urlString)",
                kind: .remoteURL,
                value: urlString,
                key: "\(idx)-\(urlString)"
            )
        }
    }

    private var photoGalleryStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Spacing.sm) {
                ForEach(Array(guide.photoUrls.enumerated()), id: \.offset) { idx, rawUrl in
                    Button {
                        session.hapticSelectionCount &+= 1
                        lightboxSelection = LightboxSelection(index: idx)
                    } label: {
                        let trimmedUrl = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
                        Color.clear
                            .frame(width: 200, height: 132)
                            .overlay {
                                if !trimmedUrl.isEmpty {
                                    MettageRemoteImage(
                                        source: trimmedUrl,
                                        role: .feedCard,
                                        contentMode: .fill,
                                        placeholder: {
                                            ZStack {
                                                Theme.surfaceMuted
                                                ProgressView()
                                                    .tint(Theme.action)
                                            }
                                        },
                                        failure: {
                                            ZStack {
                                                Theme.surfaceMuted
                                                Image(systemName: "photo")
                                                    .font(.system(size: 22))
                                                    .foregroundStyle(Theme.inkTertiary)
                                            }
                                        }
                                    )
                                } else {
                                    ZStack {
                                        Theme.surfaceMuted
                                        Image(systemName: "photo")
                                            .font(.system(size: 22))
                                            .foregroundStyle(Theme.inkTertiary)
                                    }
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
                                    .strokeBorder(Theme.hairline, lineWidth: 0.8)
                            )
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.97))
                }
            }
            .padding(.vertical, 2)
        }
    }

    // MARK: - Mini Start-Point Map Card & Navigation

    private func trailheadMapCard(lat: Double, lng: Double) -> some View {
        let displayCoord = CoordinateTransform.displayCoordinate(
            fromWGS84: CLLocationCoordinate2D(latitude: lat, longitude: lng)
        )
        let routeDisplayCoords: [CLLocationCoordinate2D] = guide.routePoints.map {
            CoordinateTransform.displayCoordinate(
                fromWGS84: CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng)
            )
        }
        let region: MKCoordinateRegion = {
            guard routeDisplayCoords.count >= 2 else {
                return MKCoordinateRegion(
                    center: displayCoord,
                    span: MKCoordinateSpan(latitudeDelta: 0.015, longitudeDelta: 0.015)
                )
            }
            let lats = routeDisplayCoords.map(\.latitude)
            let lngs = routeDisplayCoords.map(\.longitude)
            let minLat = lats.min() ?? displayCoord.latitude
            let maxLat = lats.max() ?? displayCoord.latitude
            let minLng = lngs.min() ?? displayCoord.longitude
            let maxLng = lngs.max() ?? displayCoord.longitude
            let center = CLLocationCoordinate2D(
                latitude: (minLat + maxLat) / 2,
                longitude: (minLng + maxLng) / 2
            )
            let span = MKCoordinateSpan(
                latitudeDelta: max(0.012, (maxLat - minLat) * 1.45),
                longitudeDelta: max(0.012, (maxLng - minLng) * 1.45)
            )
            return MKCoordinateRegion(center: center, span: span)
        }()

        return VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: 8) {
                Image(systemName: "location.north.line.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.action)
                    .frame(width: 28, height: 28)
                    .background(Theme.tint, in: Circle())

                Text(session.t("路线起点与导航", "Trailhead & Navigation"))
                    .font(Theme.Typography.title)
                    .foregroundStyle(Theme.inkPrimary)

                Spacer()

                if routeDisplayCoords.count >= 2 {
                    HStack(spacing: 4) {
                        Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
                            .font(.system(size: 10, weight: .semibold))
                        Text(session.t("含轨迹参考线", "Route Included"))
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundStyle(Theme.action)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Theme.tint, in: Capsule())
                }
            }

            GuideStaticMiniMap(
                region: region,
                routeDisplayCoords: routeDisplayCoords,
                displayCoord: displayCoord
            )
            .id("\(lat),\(lng),\(routeDisplayCoords.count)")
            .frame(height: 150)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
                    .strokeBorder(Theme.hairline, lineWidth: 0.8)
            )

            HStack(spacing: Theme.Spacing.sm) {
                Button {
                    session.hapticSelectionCount &+= 1
                    let placemark = MKPlacemark(coordinate: displayCoord)
                    let item = MKMapItem(placemark: placemark)
                    item.name = guide.destination.isEmpty ? guide.title : guide.destination
                    item.openInMaps(launchOptions: [
                        MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving
                    ])
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                            .font(.system(size: 13, weight: .semibold))
                        Text(session.t("一键导航到起点", "Navigate"))
                            .font(Theme.Typography.label)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .foregroundStyle(Theme.action)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .padding(.horizontal, 10)
                    .background(Theme.tint, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
                            .strokeBorder(Theme.action.opacity(0.25), lineWidth: 1)
                    )
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.97))

                Button {
                    session.hapticSelectionCount &+= 1
                    session.pendingMapFocusTarget = MapFocusTarget(
                        latitude: lat,
                        longitude: lng,
                        title: guide.title,
                        destination: guide.destination.isEmpty ? nil : guide.destination,
                        distanceKm: guide.distanceKm,
                        routePoints: guide.routePoints
                    )
                    session.requestedTab = .map
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "figure.walk")
                            .font(.system(size: 13, weight: .bold))
                        Text(session.t("跟着去遛宠", "Walk Here"))
                            .font(Theme.Typography.label)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .padding(.horizontal, 10)
                    .background(Theme.action, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.97))
            }
        }
        .padding(Theme.Spacing.base)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 0.8)
        )
        .mettageCardShadow()
    }

    // MARK: - Highlights Pills

    private var highlightsStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(guide.highlights, id: \.self) { tag in
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 11, weight: .semibold))
                        Text(tag)
                            .font(Theme.Typography.metaSemibold)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundStyle(Theme.action)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Theme.tint, in: Capsule())
                }
            }
            .padding(.vertical, 2)
        }
    }

    // MARK: - Pet-Friendly Tips Card

    private var petTipsCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(spacing: 8) {
                Image(systemName: "pawprint.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(Theme.hero, in: Circle())

                Text(session.t("宠物友好贴士", "Pet-Friendly Tips"))
                    .font(Theme.Typography.title)
                    .foregroundStyle(Theme.inkPrimary)

                Spacer()
            }

            Text(guide.petTips)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkPrimary)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Theme.Spacing.base)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.hero.opacity(0.10), in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.hero.opacity(0.22), lineWidth: 1)
        )
    }

    // MARK: - Route Summary Card

    private var routeSummaryCard: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(spacing: 8) {
                Image(systemName: "map.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.action)
                    .frame(width: 28, height: 28)
                    .background(Theme.tint, in: Circle())

                Text(session.t("路线攻略", "Route Guide"))
                    .font(Theme.Typography.title)
                    .foregroundStyle(Theme.inkPrimary)

                Spacer()
            }

            Text(guide.summary)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkPrimary)
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Theme.Spacing.base)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 0.8)
        )
        .mettageCardShadow()
    }

    // MARK: - Destination Q&A Section

    private var qaSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(alignment: .center) {
                HStack(spacing: 7) {
                    Image(systemName: "bubble.left.and.bubble.right.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.action)
                    Text(session.t("目的地问答（Q&A）", "Destination Q&A"))
                        .font(Theme.Typography.title)
                        .foregroundStyle(Theme.inkPrimary)
                }

                Spacer()

                let totalCount = max(questions.count, guide.questionCount)
                Text(session.t("\(totalCount) 条讨论", "\(totalCount) Posts"))
                    .font(Theme.Typography.metaSemibold)
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(Theme.action)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Theme.tint, in: Capsule())
            }

            if isLoadingDetail && questions.isEmpty {
                HStack {
                    Spacer()
                    ProgressView()
                        .tint(Theme.action)
                    Spacer()
                }
                .padding(.vertical, 24)
            } else if questions.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "text.bubble")
                        .font(.system(size: 26))
                        .foregroundStyle(Theme.inkTertiary)
                    Text(session.t("还没有人提问，来发第一条目的地问答吧", "No questions yet. Be the first to ask about this spot!"))
                        .font(Theme.Typography.meta)
                        .foregroundStyle(Theme.inkSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
                .padding(.horizontal, Theme.Spacing.base)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                        .strokeBorder(Theme.hairline, lineWidth: 0.8)
                )
            } else {
                LazyVStack(spacing: Theme.Spacing.sm) {
                    ForEach(questions) { item in
                        questionRow(item)
                    }
                }
            }
        }
    }

    private func questionRow(_ item: TravelGuideQuestionDto) -> some View {
        HStack(alignment: .top, spacing: Theme.Spacing.md) {
            TravelGuideAuthorAvatarView(authorPet: item.authorPet, size: 34)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(item.authorPet?.nickname ?? session.t("热心宠友", "Pet Traveler"))
                        .font(Theme.Typography.label)
                        .foregroundStyle(Theme.inkPrimary)
                        .lineLimit(1)

                    Spacer(minLength: 6)

                    if let createdAt = item.createdAt {
                        Text(createdAt.relativeLabel(isChinese: session.isChinese))
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(Theme.inkTertiary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }

                Text(item.content)
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.inkPrimary)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Theme.Spacing.md + 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 0.8)
        )
    }

    // MARK: - Networking

    private func loadDetail() async {
        guard let remote = repo as? RemoteDataRepository else { return }
        isLoadingDetail = true
        defer { isLoadingDetail = false }

        do {
            let hydrated = try await remote.fetchTravelGuideDetail(id: initialGuide.id)
            guide = hydrated
            if let remoteQuestions = hydrated.questions {
                questions = remoteQuestions
            }
            onQuestionCountChanged?(max(hydrated.questionCount, questions.count))
        } catch {
            // Keep initialGuide & cached fallback questions if offline.
        }
    }

    private func updatedGuide(questionCount: Int, questions: [TravelGuideQuestionDto]) -> TravelGuideDto {
        TravelGuideDto(
            id: guide.id,
            authorUserId: guide.authorUserId,
            authorPetId: guide.authorPetId,
            authorPet: guide.authorPet,
            title: guide.title,
            destination: guide.destination,
            category: guide.category,
            difficulty: guide.difficulty,
            distanceKm: guide.distanceKm,
            durationHours: guide.durationHours,
            petTips: guide.petTips,
            summary: guide.summary,
            highlights: guide.highlights,
            coverImageUrl: guide.coverImageUrl,
            startLat: guide.startLat,
            startLng: guide.startLng,
            leashPolicy: guide.leashPolicy,
            suitablePetSize: guide.suitablePetSize,
            photoUrls: guide.photoUrls,
            questionCount: questionCount,
            createdAt: guide.createdAt,
            questions: questions
        )
    }

    private func submitQuestion(text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard TravelGuideComposerGate.canSubmit(trimmed: trimmed, isSubmitting: isSubmitting) else { return }
        guard let activePet = session.activePet(in: repo) else {
            session.requirePetIdentity(in: repo) {}
            return
        }

        composerError = nil

        guard let remote = repo as? RemoteDataRepository else {
            composerError = session.t("当前处于离线模式，暂无法提交问答", "Offline mode: unable to submit Q&A right now.")
            return
        }

        isSubmitting = true
        session.hapticSelectionCount &+= 1

        let guideId = guide.id
        let authorPetId = activePet.id

        Task {
            defer { isSubmitting = false }
            do {
                let response = try await remote.createTravelGuideQuestionRemotely(
                    guideId: guideId,
                    content: trimmed,
                    authorPetId: authorPetId
                )

                if let serverQuestion = response.resolvedQuestion {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        if let idx = questions.firstIndex(where: { $0.id == serverQuestion.id }) {
                            questions[idx] = serverQuestion
                        } else {
                            questions.append(serverQuestion)
                        }
                    }
                }

                let reconciledCount = response.questionCount ?? max(guide.questionCount + 1, questions.count)
                guide = updatedGuide(questionCount: reconciledCount, questions: questions)
                onQuestionCountChanged?(reconciledCount)
                questionComposerResetID = UUID()
                session.showToast(
                    icon: "bubble.left.and.bubble.right.fill",
                    text: session.t("问答已发布", "Question posted"),
                    tint: Theme.action
                )
            } catch {
                let errorText = session.t("发送失败，请稍后重试", "Failed to post question. Please try again.")
                composerError = errorText
                session.showToast(
                    icon: "wifi.exclamationmark",
                    text: errorText,
                    tint: Theme.accentHeart
                )
            }
        }
    }
}

private struct TravelGuideQAComposerBar: View {
    let session: AppSession
    let repo: DataRepository
    let isSubmitting: Bool
    let composerError: String?
    let resetID: UUID
    let onSubmit: (String) -> Void

    @State private var questionText = ""
    @FocusState private var isComposerFocused: Bool

    private var trimmed: String {
        questionText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSubmit: Bool {
        TravelGuideComposerGate.canSubmit(trimmed: trimmed, isSubmitting: isSubmitting)
    }

    var body: some View {
        let activePet = session.activePet(in: repo)
        let canComposeDirectly = session.isLoggedIn && activePet != nil

        VStack(spacing: 6) {
            if let composerError, !composerError.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 12))
                    Text(composerError)
                        .font(Theme.Typography.meta)
                        .lineLimit(2)
                    Spacer()
                }
                .foregroundStyle(Theme.accentHeart)
                .padding(.horizontal, Theme.Spacing.base)
                .padding(.top, 6)
            }

            HStack(spacing: Theme.Spacing.sm) {
                if let activePet {
                    PetAvatarView(pet: activePet, size: 34)
                } else {
                    Circle()
                        .fill(Theme.tint)
                        .frame(width: 34, height: 34)
                        .overlay(
                            Image(systemName: "pawprint.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Theme.action)
                        )
                }

                if canComposeDirectly, let activePet {
                    TextField(
                        session.t(
                            "以 \(activePet.nickname) 身份提问或分享经验…",
                            "Ask or share tips as \(activePet.nickname)…"
                        ),
                        text: $questionText,
                        axis: .vertical
                    )
                    .font(Theme.Typography.labelMedium)
                    .foregroundStyle(Theme.inkPrimary)
                    .lineLimit(1...3)
                    .focused($isComposerFocused)
                    .disabled(isSubmitting)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                    Button {
                        onSubmit(trimmed)
                    } label: {
                        Group {
                            if isSubmitting {
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(.white)
                            } else {
                                Image(systemName: "paperplane.fill")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .frame(width: 38, height: 38)
                        .background(
                            canSubmit ? Theme.action : Theme.inkTertiary.opacity(0.45),
                            in: Circle()
                        )
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.94))
                    .disabled(!canSubmit)
                } else {
                    Button {
                        session.hapticSelectionCount &+= 1
                        session.requirePetIdentity(in: repo) {
                            isComposerFocused = true
                        }
                    } label: {
                        HStack {
                            Text(session.t("登录后以宠物身份提问", "Sign in to ask as your pet"))
                                .font(Theme.Typography.labelMedium)
                                .foregroundStyle(Theme.inkSecondary)
                                .lineLimit(1)
                            Spacer()
                            Text(session.t("去登录", "Sign In"))
                                .font(Theme.Typography.metaSemibold)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Theme.action, in: Capsule())
                        }
                        .padding(.leading, 14)
                        .padding(.trailing, 6)
                        .padding(.vertical, 6)
                        .background(Theme.surfaceMuted, in: Capsule())
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.98))
                }
            }
            .padding(.horizontal, Theme.Spacing.base)
            .padding(.vertical, 10)
        }
        .background(Theme.card)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Theme.hairline)
                .frame(height: 0.7)
        }
        .onChange(of: resetID) { _, _ in
            questionText = ""
            isComposerFocused = false
        }
    }
}
