import SwiftUI

enum SpeciesFilter: String, CaseIterable, Identifiable {
    case all
    case cat
    case dog
    case daily

    var id: String { rawValue }

    func label(isChinese: Bool) -> String {
        switch self {
        case .all: return isChinese ? "全部" : "All"
        case .cat: return isChinese ? "猫咪" : "Cats"
        case .dog: return isChinese ? "狗狗" : "Dogs"
        case .daily: return isChinese ? "日常" : "Daily"
        }
    }
}

enum ExploreSegment: String, CaseIterable, Identifiable {
    case communities
    case guides

    var id: String { rawValue }

    @MainActor
    func title(session: AppSession) -> String {
        switch self {
        case .communities:
            return session.t(zh: "全球社区", en: "Communities", ja: "グローバル", ko: "글로벌 커뮤니티")
        case .guides:
            return session.t(zh: "出游路书", en: "Travel Guides", ja: "お出かけガイド", ko: "여행 가이드")
        }
    }

    var iconName: String {
        switch self {
        case .communities:
            return "globe.asia.australia.fill"
        case .guides:
            return "figure.hiking"
        }
    }
}

/// 2nd Tab: Explore Hub (探索) — switches cleanly between Global Pet Communities
/// (洲际全球社区) and Pet Travel Guides & Q&A (宠物出游路书与问答).
struct DiscoverView: View {
    let session: AppSession
    let repo: DataRepository

    @State private var selectedSegment: ExploreSegment
    @State private var mountedSegments: Set<ExploreSegment>

    init(session: AppSession, repo: DataRepository) {
        self.session = session
        self.repo = repo
        let initialSegment = Self.initialSegmentFromArguments()
        _selectedSegment = State(initialValue: initialSegment)
        _mountedSegments = State(initialValue: [initialSegment])
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: Theme.Spacing.base) {
                    exploreHeader
                    segmentSwitcher
                }
                .padding(.horizontal, Theme.Spacing.base)
                .padding(.top, Theme.Spacing.xs)
                .padding(.bottom, Theme.Spacing.sm)

                ZStack(alignment: .top) {
                    if mountedSegments.contains(.communities) {
                        ScrollView {
                            GlobalCommunitiesSectionView(session: session, repo: repo)
                                .padding(.horizontal, Theme.Spacing.base)
                                .padding(.top, Theme.Spacing.xs)
                                .padding(.bottom, Theme.Spacing.xl + 24)
                        }
                        .scrollIndicators(.hidden)
                        .scrollDismissesKeyboard(.interactively)
                        .opacity(selectedSegment == .communities ? 1 : 0)
                        .allowsHitTesting(selectedSegment == .communities)
                        .accessibilityHidden(selectedSegment != .communities)
                        .zIndex(selectedSegment == .communities ? 1 : 0)
                    }

                    if mountedSegments.contains(.guides) {
                        ScrollView {
                            TravelGuidesSectionView(session: session, repo: repo)
                                .padding(.horizontal, Theme.Spacing.base)
                                .padding(.top, Theme.Spacing.xs)
                                .padding(.bottom, Theme.Spacing.xl + 24)
                        }
                        .scrollIndicators(.hidden)
                        .scrollDismissesKeyboard(.interactively)
                        .opacity(selectedSegment == .guides ? 1 : 0)
                        .allowsHitTesting(selectedSegment == .guides)
                        .accessibilityHidden(selectedSegment != .guides)
                        .zIndex(selectedSegment == .guides ? 1 : 0)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Theme.canvas.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .onChange(of: selectedSegment) { _, newSegment in
                mountedSegments.insert(newSegment)
            }
        }
        .environment(\.colorScheme, .light)
    }

    private var exploreHeader: some View {
        HStack(alignment: .bottom, spacing: Theme.Spacing.sm) {
            VStack(alignment: .leading, spacing: 3) {
                Text(session.t(zh: "探索", en: "Explore", ja: "探索", ko: "탐색"))
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.inkPrimary)
                Text(session.t(
                    zh: "全球宠物社区 · 带宠出游路书",
                    en: "Global pet communities & travel guides",
                    ja: "世界のペットコミュニティ・お出かけガイド",
                    ko: "글로벌 펫 커뮤니티 · 반려동물 여행 가이드"
                ))
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Image(systemName: "safari.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Theme.action)
                .frame(width: 40, height: 40)
                .background(Theme.action.opacity(0.10), in: Circle())
        }
        .padding(.top, 4)
    }

    private var segmentSwitcher: some View {
        HStack(spacing: 6) {
            ForEach(ExploreSegment.allCases) { segment in
                let isSelected = selectedSegment == segment
                Button {
                    guard selectedSegment != segment else { return }
                    session.hapticSelectionCount &+= 1
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        selectedSegment = segment
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: segment.iconName)
                            .font(.system(size: 13.5, weight: .semibold))
                        Text(segment.title(session: session))
                            .font(.system(size: 14.5, weight: isSelected ? .semibold : .medium))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundStyle(isSelected ? .white : Theme.inkSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(isSelected ? Theme.action : Color.clear)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Theme.surfaceMuted)
        )
    }

    private static func initialSegmentFromArguments() -> ExploreSegment {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-mettageOpenFirstGuide") {
            return .guides
        }
        if args.contains("-mettageOpenFirstCommunity") {
            return .communities
        }
        if let index = args.firstIndex(of: "-mettageExploreSegment"),
           args.indices.contains(index + 1) {
            let value = args[index + 1].lowercased()
            if value == "guides" || value == "travel" || value == "roadbook" {
                return .guides
            }
            if value == "communities" || value == "global" {
                return .communities
            }
        }
        #endif
        return .communities
    }
}
