import SwiftUI

// MARK: - Finch-Style Zero-Penalty Daily Moments Cache & Card

@MainActor
enum DailyTasksCache {
    struct Entry: Equatable {
        let tasks: DailyTasksTodayDto
        let fetchedAt: Date
    }

    static var perPetStore = DailyTaskPerPetCache()
    static let ttl: TimeInterval = DailyTasksCacheTTL.ttl

    static func dateKey(for date: Date, calendar: Calendar = .current) -> String {
        DailyTaskPerPetCache.dateKey(for: date, calendar: calendar)
    }

    static func isCacheValid(
        _ entry: Entry,
        now: Date = Date(),
        calendar: Calendar = .current,
        ttl: TimeInterval = DailyTasksCacheTTL.ttl
    ) -> Bool {
        DailyTaskPerPetCache.isEntryValid(
            DailyTaskPerPetCache.Entry(tasks: entry.tasks, fetchedAt: entry.fetchedAt),
            now: now,
            calendar: calendar,
            ttl: ttl
        )
    }

    static func cached(
        for userId: UUID,
        petId: UUID? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> DailyTasksTodayDto? {
        let scope = DailyTaskPerPetCache.ScopeKey(userId: userId, petId: petId)
        return perPetStore.cachedPruningExpired(for: scope, now: now, calendar: calendar)
    }

    static func store(
        _ tasks: DailyTasksTodayDto,
        for userId: UUID,
        petId: UUID? = nil,
        now: Date = Date()
    ) {
        let scope = DailyTaskPerPetCache.ScopeKey(userId: userId, petId: petId)
        perPetStore.store(tasks, for: scope, now: now)
    }

    static func invalidate(for userId: UUID, petId: UUID? = nil) {
        if let petId {
            perPetStore.invalidate(scope: DailyTaskPerPetCache.ScopeKey(userId: userId, petId: petId))
        } else {
            perPetStore.invalidate(userId: userId)
        }
    }

    static func invalidateAll() {
        perPetStore.clearAll()
    }
}

struct DailyMomentsCardView: View {
    private struct LoadTrigger: Equatable {
        let userId: UUID?
        let petId: UUID?
        let dailyTasksVersion: Int
    }

    let session: AppSession
    let repo: DataRepository
    let activePet: Pet?

    @State private var tasks: DailyTasksTodayDto = Batch3FallbackData.todayTasks
    @State private var hasLoadedRemote: Bool = false
    @State private var hasUserCompletedLocally: Bool = false
    @State private var activeScope: DailyTaskPerPetCache.ScopeKey? = nil
    @State private var lastObservedVersion: Int = -1
    @State private var busyTaskKey: String? = nil
    @State private var activeMutationID: UUID? = nil
    @State private var mutationTask: Task<Void, Never>? = nil
    @State private var needsRefreshAfterMutation: Bool = false
    @State private var memoryCardDraft: MemoryCardDraft? = nil

    private var completedCount: Int {
        tasks.items.filter(\.completed).count
    }

    /// Only allow creating a memory card from real logged-in completions (never from guest/fallback placeholders).
    private var canCreateMemoryCard: Bool {
        guard session.isLoggedIn, completedCount > 0 else { return false }
        if repo is RemoteDataRepository {
            return hasLoadedRemote
        }
        return hasUserCompletedLocally
    }

    private var progressRatio: Double {
        guard let nextTarget = tasks.nextTitleEnergy, nextTarget > 0 else {
            return 1.0
        }
        return min(1.0, max(0.06, Double(tasks.totalEnergy) / Double(nextTarget)))
    }

    private var loadTrigger: LoadTrigger {
        LoadTrigger(
            userId: session.currentUserId,
            petId: activePet?.id,
            dailyTasksVersion: session.dailyTasksVersion
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            headerRow
            energyProgressSection
            taskRowsList
            if canCreateMemoryCard {
                memoryCardFooterRow
            }
        }
        .padding(Theme.Spacing.base)
        .background(
            Theme.canvas,
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Theme.hero.opacity(0.14), lineWidth: 1)
        )
        .task(id: loadTrigger) {
            await handleLoadTrigger(loadTrigger)
        }
        .sheet(item: $memoryCardDraft) { draft in
            EditableMemoryCardSheet(
                session: session,
                pet: activePet,
                initialDraft: draft
            )
        }
    }

    // MARK: - Header

    private var headerTitle: String {
        let petName = activePet?.nickname.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !petName.isEmpty {
            return session.t(
                zh: "\(petName)的每日小事",
                en: "\(petName)'s Daily Moments",
                ja: "\(petName)の今日の小事",
                ko: "\(petName)의 오늘 작은 일"
            )
        }
        return session.t(
            zh: "成长足迹 · 每日小事",
            en: "Daily Moments",
            ja: "今日のちいさな足あと",
            ko: "오늘의 작은 발자국"
        )
    }

    private var headerRow: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.sm) {
            HStack(spacing: 7) {
                Image(systemName: "leaf.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.action)
                    .frame(width: 28, height: 28)
                    .background(Theme.tint, in: Circle())

                Text(headerTitle)
                    .font(Theme.Typography.title)
                    .foregroundStyle(Theme.inkPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }

            Spacer(minLength: 6)

            HStack(spacing: 4) {
                Image(systemName: "sparkles")
                    .font(.system(size: 10.5, weight: .semibold))
                Text(tasks.title.localized(for: session.language))
                    .font(Theme.Typography.metaSemibold)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(Theme.hero, in: Capsule())
        }
    }

    // MARK: - Zero-Penalty Energy & Cumulative Care Progress

    private var energyProgressSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Capsule()
                .fill(Theme.surfaceMuted)
                .frame(height: 8)
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [Theme.hero, Theme.action],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(12, proxy.size.width * progressRatio), height: 8)
                            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: progressRatio)
                    }
                }
                .clipShape(Capsule())
                .padding(.top, 4)

            HStack(alignment: .center, spacing: 6) {
                Text(progressCaption)
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 4)

                Text("\(completedCount)/\(tasks.items.count)")
                    .font(Theme.Typography.metaSemibold)
                    .monospacedDigit()
                    .foregroundStyle(Theme.action)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Theme.tint, in: Capsule())
            }
        }
    }

    private var progressCaption: String {
        if let nextTarget = tasks.nextTitleEnergy {
            return session.t(
                zh: "\(tasks.totalEnergy) / \(nextTarget) 能量 · 累计陪伴 \(tasks.totalCareDays) 天 · 无断签压力",
                en: "\(tasks.totalEnergy) / \(nextTarget) Energy · \(tasks.totalCareDays) Care Days · No Streak Loss",
                ja: "\(tasks.totalEnergy) / \(nextTarget) エネルギー · 累計 \(tasks.totalCareDays) 日 · 途切れペナルティなし",
                ko: "\(tasks.totalEnergy) / \(nextTarget) 에너지 · 누적 \(tasks.totalCareDays)일 함께 · 연속 끊김 없음"
            )
        }
        return session.t(
            zh: "\(tasks.totalEnergy) 能量 · 累计陪伴 \(tasks.totalCareDays) 天 · 已达最高称号",
            en: "\(tasks.totalEnergy) Energy · \(tasks.totalCareDays) Care Days · Top Title Reached",
            ja: "\(tasks.totalEnergy) エネルギー · 累計 \(tasks.totalCareDays) 日 · 最高ランク達成",
            ko: "\(tasks.totalEnergy) 에너지 · 누적 \(tasks.totalCareDays)일 함께 · 최고 칭호 달성"
        )
    }

    // MARK: - 3 Gentle Voluntary Task Rows

    private var taskRowsList: some View {
        VStack(spacing: Theme.Spacing.sm) {
            ForEach(tasks.items) { item in
                DailyMomentTaskRowView(
                    item: item,
                    title: localizedTitle(for: item.taskKey),
                    iconName: iconName(for: item.taskKey),
                    energyUnitLabel: energyUnitLabel,
                    isBusy: busyTaskKey != nil,
                    session: session,
                    onComplete: { completeTask(item) },
                    onSkip: { skipTask(item) }
                )
            }
        }
    }

    // MARK: - Optional Memory Card Footer

    private var memoryCardFooterRow: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.hero)
                Text(
                    session.t(
                        zh: "把今天的陪伴做成一张小卡片",
                        en: "Turn today's care into a keepsake card",
                        ja: "今日の記録をちいさなカードに",
                        ko: "오늘의 돌봄을 추억 카드로 남기기"
                    )
                )
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.inkSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            }

            Spacer(minLength: 4)

            Button {
                openMemoryCardEditor()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11, weight: .semibold))
                    Text(
                        session.t(
                            zh: "生成记忆卡",
                            en: "Memory Card",
                            ja: "思い出カード",
                            ko: "추억 카드"
                        )
                    )
                    .font(Theme.Typography.metaSemibold)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                }
                .foregroundStyle(Theme.action)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(Theme.tint, in: Capsule())
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.96))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            Theme.card.opacity(0.9),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
    }

    // MARK: - Per-Pet Scope Switching & Remote Loading

    private func currentScope(for userId: UUID?, petId: UUID?) -> DailyTaskPerPetCache.ScopeKey? {
        guard let userId else { return nil }
        return DailyTaskPerPetCache.ScopeKey(userId: userId, petId: petId)
    }

    private func handleLoadTrigger(_ trigger: LoadTrigger) async {
        let newScope = currentScope(for: trigger.userId, petId: trigger.petId)
        let versionChanged = lastObservedVersion != -1 && lastObservedVersion != trigger.dailyTasksVersion
        lastObservedVersion = trigger.dailyTasksVersion

        if activeScope != newScope {
            if let previousScope = activeScope,
               (busyTaskKey != nil || mutationTask != nil) {
                DailyTasksCache.perPetStore.invalidate(scope: previousScope)
            }
            mutationTask?.cancel()
            mutationTask = nil
            busyTaskKey = nil
            activeMutationID = nil
            needsRefreshAfterMutation = false
            hasLoadedRemote = false
            hasUserCompletedLocally = false
            activeScope = newScope
            DailyTasksCache.perPetStore.activateScope(newScope)
        } else if versionChanged, let newScope {
            // Defer same-scope refresh while a mutation is in flight so a competing GET
            // cannot supersede and discard the mutation's authoritative server response.
            if busyTaskKey != nil || mutationTask != nil {
                needsRefreshAfterMutation = true
                return
            }
            DailyTasksCache.perPetStore.invalidate(scope: newScope)
        }

        guard session.isLoggedIn, let scope = newScope else {
            hasLoadedRemote = false
            hasUserCompletedLocally = false
            tasks = Batch3FallbackData.todayTasks(petId: trigger.petId)
            return
        }

        if let cached = DailyTasksCache.perPetStore.cachedPruningExpired(for: scope) {
            tasks = cached
            if repo is RemoteDataRepository {
                hasLoadedRemote = true
            }
            return
        }

        // Show a clean per-pet baseline only before remote data loads so Pet A's values never linger on Pet B
        // and same-scope refreshes never overwrite confirmed server data with placeholders.
        if !hasLoadedRemote {
            tasks = Batch3FallbackData.todayTasks(petId: scope.petId)
        }

        guard let remote = repo as? RemoteDataRepository else {
            DailyTasksCache.perPetStore.store(tasks, for: scope)
            return
        }

        let token = DailyTasksCache.perPetStore.beginRequest(for: scope)

        do {
            let fetched = try await remote.fetchTodayTasks(petId: scope.petId)
            guard !Task.isCancelled,
                  session.currentUserId == scope.userId,
                  activePet?.id == scope.petId,
                  DailyTasksCache.perPetStore.commitResponse(fetched, for: token) else {
                return
            }
            tasks = fetched
            hasLoadedRemote = true
        } catch {
            guard !Task.isCancelled,
                  DailyTasksCache.perPetStore.isCurrent(token) else {
                return
            }
            if !hasLoadedRemote {
                tasks = Batch3FallbackData.todayTasks(petId: scope.petId)
            }
        }
    }

    // MARK: - Task Mutations (Complete & Skip)

    private func completeTask(_ item: DailyTaskItemDto) {
        guard !item.completed, busyTaskKey == nil else { return }
        session.hapticSelectionCount &+= 1

        guard session.isLoggedIn,
              let capturedUserId = session.currentUserId else {
            session.showLoginSheet = true
            return
        }

        let petId = activePet?.id
        let scope = DailyTaskPerPetCache.ScopeKey(userId: capturedUserId, petId: petId)
        let previousTasks = tasks
        let previousHasLoadedRemote = hasLoadedRemote

        let optimistic = DailyTaskPerPetCache.applyLocalComplete(to: tasks, taskKey: item.taskKey)
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            tasks = optimistic
        }

        session.hapticSuccessCount &+= 1
        session.showToast(
            icon: "leaf.fill",
            text: session.t(
                zh: "完成「\(localizedTitle(for: item.taskKey))」+\(item.energy) 能量",
                en: "Completed \(localizedTitle(for: item.taskKey)) +\(item.energy) Energy",
                ja: "「\(localizedTitle(for: item.taskKey))」完了 +\(item.energy) エネルギー",
                ko: "'\(localizedTitle(for: item.taskKey))' 완료 +\(item.energy) 에너지"
            ),
            tint: Theme.action
        )

        guard let remote = repo as? RemoteDataRepository else {
            hasUserCompletedLocally = true
            DailyTasksCache.perPetStore.store(optimistic, for: scope)
            return
        }

        mutationTask?.cancel()
        DailyTasksCache.perPetStore.invalidate(scope: scope)
        let token = DailyTasksCache.perPetStore.beginRequest(for: scope)
        let capturedTaskKey = item.taskKey
        let mutationID = UUID()
        activeMutationID = mutationID
        busyTaskKey = capturedTaskKey

        mutationTask = Task { @MainActor in
            defer {
                if activeMutationID == mutationID {
                    busyTaskKey = nil
                    activeMutationID = nil
                    mutationTask = nil
                    if needsRefreshAfterMutation {
                        needsRefreshAfterMutation = false
                        let trigger = loadTrigger
                        Task { await handleLoadTrigger(trigger) }
                    }
                }
            }

            do {
                let updated = try await remote.completeDailyTask(
                    taskKey: capturedTaskKey,
                    petId: petId
                )
                guard !Task.isCancelled,
                      session.currentUserId == capturedUserId,
                      activePet?.id == petId,
                      DailyTasksCache.perPetStore.commitResponse(updated, for: token) else {
                    return
                }
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                    tasks = updated
                    hasLoadedRemote = true
                }
            } catch {
                guard !Task.isCancelled,
                      DailyTasksCache.perPetStore.isCurrent(token) else {
                    return
                }
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                    tasks = previousTasks
                    hasLoadedRemote = previousHasLoadedRemote
                }
                DailyTasksCache.perPetStore.invalidate(scope: scope)
                let message = (error as? APIError)?.errorDescription ?? error.localizedDescription
                session.showToast(
                    icon: "wifi.exclamationmark",
                    text: session.t(
                        zh: "打卡同步失败：\(message)",
                        en: "Check-in failed: \(message)",
                        ja: "記録に失敗しました：\(message)",
                        ko: "기록 실패: \(message)"
                    ),
                    tint: Theme.accentHeart
                )
            }
        }
    }

    private func skipTask(_ item: DailyTaskItemDto) {
        guard !item.completed, !item.skipped, busyTaskKey == nil else { return }
        session.hapticSelectionCount &+= 1

        guard session.isLoggedIn,
              let capturedUserId = session.currentUserId else {
            session.showLoginSheet = true
            return
        }

        let petId = activePet?.id
        let scope = DailyTaskPerPetCache.ScopeKey(userId: capturedUserId, petId: petId)
        let previousTasks = tasks
        let previousHasLoadedRemote = hasLoadedRemote

        let optimistic = DailyTaskPerPetCache.applyLocalSkip(to: tasks, taskKey: item.taskKey)
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            tasks = optimistic
        }

        session.showToast(
            icon: "moon.zzz.fill",
            text: session.t(
                zh: "已跳过「\(localizedTitle(for: item.taskKey))」，今天随时可补做",
                en: "Skipped \(localizedTitle(for: item.taskKey)) for today — you can still complete it anytime",
                ja: "「\(localizedTitle(for: item.taskKey))」を今日はスキップしました",
                ko: "'\(localizedTitle(for: item.taskKey))' 오늘 건너뛰기 완료"
            ),
            tint: Theme.hero
        )

        guard let remote = repo as? RemoteDataRepository else {
            DailyTasksCache.perPetStore.store(optimistic, for: scope)
            return
        }

        mutationTask?.cancel()
        DailyTasksCache.perPetStore.invalidate(scope: scope)
        let token = DailyTasksCache.perPetStore.beginRequest(for: scope)
        let capturedTaskKey = item.taskKey
        let mutationID = UUID()
        activeMutationID = mutationID
        busyTaskKey = capturedTaskKey

        mutationTask = Task { @MainActor in
            defer {
                if activeMutationID == mutationID {
                    busyTaskKey = nil
                    activeMutationID = nil
                    mutationTask = nil
                    if needsRefreshAfterMutation {
                        needsRefreshAfterMutation = false
                        let trigger = loadTrigger
                        Task { await handleLoadTrigger(trigger) }
                    }
                }
            }

            do {
                let updated = try await remote.skipDailyTask(
                    taskKey: capturedTaskKey,
                    petId: petId
                )
                guard !Task.isCancelled,
                      session.currentUserId == capturedUserId,
                      activePet?.id == petId,
                      DailyTasksCache.perPetStore.commitResponse(updated, for: token) else {
                    return
                }
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                    tasks = updated
                    hasLoadedRemote = true
                }
            } catch {
                guard !Task.isCancelled,
                      DailyTasksCache.perPetStore.isCurrent(token) else {
                    return
                }
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                    tasks = previousTasks
                    hasLoadedRemote = previousHasLoadedRemote
                }
                DailyTasksCache.perPetStore.invalidate(scope: scope)
                let message = (error as? APIError)?.errorDescription ?? error.localizedDescription
                session.showToast(
                    icon: "wifi.exclamationmark",
                    text: session.t(
                        zh: "跳过同步失败：\(message)",
                        en: "Skip failed: \(message)",
                        ja: "スキップの同期に失敗しました：\(message)",
                        ko: "건너뛰기 동기화 실패: \(message)"
                    ),
                    tint: Theme.accentHeart
                )
            }
        }
    }

    private func openMemoryCardEditor() {
        session.hapticSelectionCount &+= 1
        let latestCompleted = tasks.items
            .filter(\.completed)
            .sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
            .first

        let petName = activePet?.nickname.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let resolvedTitle: String
        if let latestCompleted {
            resolvedTitle = localizedTitle(for: latestCompleted.taskKey)
        } else {
            resolvedTitle = headerTitle
        }

        let defaultNote = session.t(
            zh: "今天和\(petName.isEmpty ? "毛孩子" : petName)一起完成了 \(completedCount) 件日常小事，累计陪伴第 \(max(1, tasks.totalCareDays)) 天。",
            en: "Completed \(completedCount) gentle daily moment(s) with \(petName.isEmpty ? "my pet" : petName) — \(max(1, tasks.totalCareDays)) care day(s) together.",
            ja: "\(petName.isEmpty ? "うちの子" : petName)と今日のちいさなことを \(completedCount) つ記録しました。",
            ko: "\(petName.isEmpty ? "반려동물" : petName)과 오늘의 작은 일 \(completedCount)개를 함께 기록했어요."
        )

        let photoRef = activePet?.avatarPhotoFilename ?? activePet?.avatarUrl
        memoryCardDraft = MemoryCardDraft(
            petName: petName,
            date: latestCompleted?.completedAt ?? Date(),
            taskKey: latestCompleted?.taskKey,
            title: resolvedTitle,
            note: defaultNote,
            photoReference: photoRef,
            originalVisibility: .private,
            style: .warmCream
        )
    }

    // MARK: - Task Copy & Icons

    private var energyUnitLabel: String {
        session.t(zh: "能量", en: "Energy", ja: "エネルギー", ko: "에너지")
    }

    private func iconName(for taskKey: String) -> String {
        switch taskKey {
        case "mood_checkin":
            return "sun.max.fill"
        case "share_or_walk":
            return "pawprint.fill"
        case "pet_interact":
            return "heart.fill"
        default:
            return "sparkles"
        }
    }

    private func localizedTitle(for taskKey: String) -> String {
        switch taskKey {
        case "mood_checkin":
            return session.t(
                zh: "记录毛孩子今日心情",
                en: "Log Today's Pet Mood",
                ja: "今日のきぶんを記録",
                ko: "오늘의 기분 기록하기"
            )
        case "share_or_walk":
            return session.t(
                zh: "散步或分享一个瞬间",
                en: "Walk or Share a Moment",
                ja: "お散歩や瞬間をシェア",
                ko: "산책 또는 순간 공유"
            )
        case "pet_interact":
            return session.t(
                zh: "和社区毛孩子互动打招呼",
                en: "Say Hi to Pet Friends",
                ja: "みんなとふれあう",
                ko: "이웃 반려동물과 인사하기"
            )
        default:
            return session.t(
                zh: "今日温暖陪伴",
                en: "Gentle Daily Care",
                ja: "今日のやさしいお世話",
                ko: "오늘의 따뜻한 돌봄"
            )
        }
    }
}

// MARK: - Task Row Subview (Keeps Body Type-Checking Fast)

private struct DailyMomentTaskRowView: View {
    let item: DailyTaskItemDto
    let title: String
    let iconName: String
    let energyUnitLabel: String
    let isBusy: Bool
    let session: AppSession
    let onComplete: () -> Void
    let onSkip: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            leadingIcon
            titleColumn
            Spacer(minLength: 6)
            trailingControls
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            Theme.card,
            in: RoundedRectangle(cornerRadius: 15, style: .continuous)
        )
    }

    private var leadingIcon: some View {
        Image(systemName: iconName)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(iconForeground)
            .frame(width: 34, height: 34)
            .background(
                iconBackground,
                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
            )
    }

    private var iconForeground: Color {
        if item.completed {
            return Theme.action
        }
        if item.skipped {
            return Theme.inkTertiary
        }
        return Theme.hero
    }

    private var iconBackground: Color {
        if item.completed {
            return Theme.tint
        }
        return Theme.surfaceMuted
    }

    private var titleColumn: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(Theme.Typography.label)
                .foregroundStyle(item.isPending ? Theme.inkPrimary : Theme.inkSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)

            if item.skipped && !item.completed {
                Text(
                    session.t(
                        zh: "今天已跳过 · 可随时补做",
                        en: "Skipped today · Catch up anytime",
                        ja: "今日はスキップ · あとから記録可",
                        ko: "오늘 건너뜀 · 언제든 완료 가능"
                    )
                )
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.inkTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            } else {
                Text("+\(item.energy) \(energyUnitLabel)")
                    .font(.system(size: 11.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.action)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    @ViewBuilder
    private var trailingControls: some View {
        if item.completed {
            completedBadge
        } else if item.skipped {
            catchUpButton
        } else {
            pendingActionButtons
        }
    }

    private var completedBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 13, weight: .semibold))
            Text(
                session.t(zh: "已完成", en: "Done", ja: "完了", ko: "완료")
            )
            .font(Theme.Typography.metaSemibold)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
        }
        .foregroundStyle(Theme.action)
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .background(Theme.tint, in: Capsule())
    }

    private var catchUpButton: some View {
        Button(action: onComplete) {
            Text(
                session.t(
                    zh: "补做完成",
                    en: "Complete",
                    ja: "記録する",
                    ko: "다시 완료"
                )
            )
            .font(Theme.Typography.metaSemibold)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(Theme.action)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(Theme.tint, in: Capsule())
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.96))
        .disabled(isBusy)
        .opacity(isBusy ? 0.55 : 1)
    }

    private var pendingActionButtons: some View {
        HStack(spacing: 6) {
            Button(action: onSkip) {
                Text(
                    session.t(
                        zh: "今天跳过",
                        en: "Skip",
                        ja: "スキップ",
                        ko: "건너뛰기"
                    )
                )
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(Theme.inkSecondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(Theme.surfaceMuted, in: Capsule())
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.96))
            .disabled(isBusy)
            .opacity(isBusy ? 0.55 : 1)

            Button(action: onComplete) {
                Text(
                    session.t(
                        zh: "打卡",
                        en: "Check In",
                        ja: "記録",
                        ko: "기록"
                    )
                )
                .font(Theme.Typography.metaSemibold)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Theme.action, in: Capsule())
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.96))
            .disabled(isBusy)
            .opacity(isBusy ? 0.55 : 1)
        }
    }
}
