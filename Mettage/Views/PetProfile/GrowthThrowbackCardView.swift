import SwiftUI
import UIKit

/// Owner-only throwback memory card ("往日重现") embedded on a pet's profile.
/// Surfaces one authentic historical record without auto-pushing, auto-sharing,
/// fabricating fake memories, or altering original post visibility.
struct GrowthThrowbackCardView: View {
    let pet: Pet
    let posts: [Post]
    let session: AppSession
    let onOpenPost: (Post) -> Void

    @State private var store = GrowthThrowbackStore()

    private var isOwner: Bool {
        session.isLoggedIn && session.currentUserId == pet.ownerId
    }

    var body: some View {
        if isOwner, let ownerId = session.currentUserId {
            let outcome = currentOutcome(ownerId: ownerId)
            contentView(outcome: outcome, ownerId: ownerId)
                .onAppear {
                    store.loadIfNeeded(ownerUserId: ownerId, petId: pet.id)
                }
                .onChange(of: pet.id) { _, newPetId in
                    store.loadIfNeeded(ownerUserId: ownerId, petId: newPetId)
                }
                .onChange(of: session.currentUserId) { _, newUserId in
                    store.resetForAccountChange()
                    if let newUserId, newUserId == pet.ownerId {
                        store.loadIfNeeded(ownerUserId: newUserId, petId: pet.id)
                    }
                }
        }
    }

    // MARK: - Outcome Evaluation

    private func currentOutcome(ownerId: UUID) -> GrowthThrowbackPicker.Outcome {
        let candidates = posts.map { post in
            GrowthThrowbackPicker.Candidate(
                id: post.id,
                authorUserId: post.authorUserId,
                linkedPetIds: post.linkedPetIds,
                visibilityRawValue: post.visibilityRaw,
                createdAt: post.createdAt,
                content: post.content,
                photoCount: post.mediaItems.count
            )
        }
        return GrowthThrowbackPicker.evaluate(
            from: candidates,
            ownerUserId: ownerId,
            petId: pet.id,
            now: Date(),
            calendar: .current,
            skippedDateKeysByScope: store.skippedDateKeysByScope,
            excludedPostIdsByScope: store.excludedPostIdsByScope
        )
    }

    @ViewBuilder
    private func contentView(
        outcome: GrowthThrowbackPicker.Outcome,
        ownerId: UUID
    ) -> some View {
        switch outcome {
        case .selected(let selection):
            if let matchedPost = posts.first(where: { $0.id == selection.postId }) {
                ThrowbackMemoryCardBody(
                    selection: selection,
                    post: matchedPost,
                    session: session,
                    onOpen: {
                        session.hapticSelectionCount &+= 1
                        onOpenPost(matchedPost)
                    },
                    onSkipToday: {
                        session.hapticSelectionCount &+= 1
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                            store.skipToday(ownerUserId: ownerId, petId: pet.id)
                        }
                        session.showToast(
                            icon: "moon.zzz.fill",
                            text: session.t("今天已跳过回看，明天再为你呈现", "Paused throwback for today"),
                            tint: Theme.hero
                        )
                    },
                    onExcludePost: {
                        session.hapticSelectionCount &+= 1
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                            store.excludePost(selection.postId, ownerUserId: ownerId, petId: pet.id)
                        }
                        session.showToast(
                            icon: "eye.slash.fill",
                            text: session.t("已不再回看这条记录", "Won't show this memory again"),
                            tint: Theme.hero
                        )
                    }
                )
            } else {
                ThrowbackEmptyStateRow(session: session, isSkippedToday: false)
            }

        case .skippedToday:
            ThrowbackEmptyStateRow(session: session, isSkippedToday: true)

        case .empty:
            ThrowbackEmptyStateRow(session: session, isSkippedToday: false)
        }
    }
}

// MARK: - Subviews (Split for Fast SwiftUI Type-Checking)

private struct ThrowbackMemoryCardBody: View {
    let selection: GrowthThrowbackPicker.Selection
    let post: Post
    let session: AppSession
    let onOpen: () -> Void
    let onSkipToday: () -> Void
    let onExcludePost: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            headerRow
            memoryPreviewButton
            actionRow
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
    }

    private var headerRow: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.sm) {
            HStack(spacing: 7) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.action)
                    .frame(width: 26, height: 26)
                    .background(Theme.tint, in: Circle())

                Text(session.t("往日重现", "Throwback"))
                    .font(Theme.Typography.title)
                    .foregroundStyle(Theme.inkPrimary)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            Text(reasonLabel)
                .font(Theme.Typography.metaSemibold)
                .foregroundStyle(Theme.action)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Theme.tint, in: Capsule())
                .lineLimit(1)
        }
    }

    private var memoryPreviewButton: some View {
        Button(action: onOpen) {
            HStack(alignment: .top, spacing: Theme.Spacing.md) {
                if let firstMedia = post.mediaItems.first {
                    ThrowbackMediaThumbnail(media: firstMedia, isChinese: session.isChinese)
                        .frame(width: 68, height: 68)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text(selection.createdAt.dotYMD())
                            .font(Theme.Typography.metaSemibold)
                            .monospacedDigit()
                            .foregroundStyle(Theme.inkSecondary)

                        ThrowbackVisibilityBadge(
                            visibilityRawValue: selection.visibilityRawValue,
                            isChinese: session.isChinese
                        )

                        Spacer(minLength: 0)

                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.inkTertiary)
                    }

                    Text(snippetText)
                        .font(Theme.Typography.body)
                        .foregroundStyle(Theme.inkPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(Theme.Spacing.md)
            .background(
                Theme.card,
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Theme.hairline, lineWidth: 0.7)
            )
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.98))
    }

    private var actionRow: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Button(action: onSkipToday) {
                HStack(spacing: 5) {
                    Image(systemName: "forward.end")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text(session.t("今天跳过", "Skip Today"))
                        .font(Theme.Typography.metaSemibold)
                        .lineLimit(1)
                }
                .foregroundStyle(Theme.inkSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(Theme.surfaceMuted, in: Capsule())
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.97))

            Button(action: onExcludePost) {
                HStack(spacing: 5) {
                    Image(systemName: "eye.slash")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text(session.t("不再回看此条", "Hide This"))
                        .font(Theme.Typography.metaSemibold)
                        .lineLimit(1)
                }
                .foregroundStyle(Theme.inkSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(Theme.surfaceMuted, in: Capsule())
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.97))
        }
    }

    private var reasonLabel: String {
        switch selection.reason {
        case .sameDayYearsAgo(let years):
            if session.isChinese {
                return "\(years) 年前的今天"
            }
            return years == 1 ? "1 year ago today" : "\(years) years ago today"
        case .monthsAgo(let months):
            if session.isChinese {
                return "\(months) 个月前的今天"
            }
            return months == 1 ? "1 month ago today" : "\(months) months ago today"
        case .earlierMemory(let days):
            if session.isChinese {
                return "\(days) 天前的记忆"
            }
            return "\(days) days ago"
        }
    }

    private var snippetText: String {
        let trimmed = selection.content.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        if selection.photoCount > 0 {
            return session.t("照片瞬间 (\(selection.photoCount)张)", "Photo moment (\(selection.photoCount))")
        }
        return session.t("点击查看这条成长记录", "Tap to view this memory")
    }
}

private struct ThrowbackVisibilityBadge: View {
    let visibilityRawValue: String
    let isChinese: Bool

    var body: some View {
        let resolved = PostVisibility(rawValue: visibilityRawValue.lowercased()) ?? .private
        let isPrivate = resolved == .private
        HStack(spacing: 3) {
            Image(systemName: resolved.symbolName)
                .font(.system(size: 9.5, weight: .semibold))
            Text(resolved.shortLabel(isChinese: isChinese))
                .font(.system(size: 11, weight: .medium))
        }
        .foregroundStyle(isPrivate ? Theme.accentPrivate : Theme.inkSecondary)
        .padding(.horizontal, 7)
        .padding(.vertical, 2.5)
        .background(isPrivate ? Theme.tint : Theme.surfaceMuted, in: Capsule())
    }
}

private struct ThrowbackMediaThumbnail: View {
    let media: PostMediaItem
    let isChinese: Bool

    var body: some View {
        switch media.kind {
        case .localFile:
            Color.clear
                .overlay(
                    MettageRemoteImage(
                        source: media.value,
                        role: .thumbnail,
                        contentMode: .fill
                    ) {
                        Theme.surfaceMuted
                    }
                )
                .clipped()

        case .remoteURL:
            let resolvedSource = MediaURLResolver.resolve(media.value)?.absoluteString ?? media.value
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
            if UIImage(named: media.value) != nil {
                Image(media.value)
                    .resizable()
                    .scaledToFill()
            } else {
                let theme = PresetPhotoTheme.find(media.value)
                LinearGradient(
                    colors: theme.gradientHex.map { Color(hex: $0) },
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .overlay(
                    Image(systemName: theme.symbol)
                        .font(.system(size: 22))
                        .foregroundStyle(.white.opacity(0.6))
                )
            }
        }
    }
}

private struct ThrowbackEmptyStateRow: View {
    let session: AppSession
    let isSkippedToday: Bool

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: isSkippedToday ? "moon.zzz" : "clock.arrow.circlepath")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.inkSecondary)
                .frame(width: 26, height: 26)
                .background(Theme.surfaceMuted, in: Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text(
                    isSkippedToday
                        ? session.t("今天已跳过往日重现", "Throwback paused for today")
                        : session.t("往日重现 · 暂无历史记忆", "Throwback · No past memories yet")
                )
                .font(Theme.Typography.metaSemibold)
                .foregroundStyle(Theme.inkSecondary)

                Text(
                    isSkippedToday
                        ? session.t("明天再来翻翻过往的真实瞬间", "We'll check back tomorrow with a real moment")
                        : session.t("留存满 7 天的真实记录会自动在这里重现", "Real moments older than 7 days will gently surface here")
                )
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(Theme.inkTertiary)
                .lineLimit(2)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, 11)
        .background(
            Theme.canvas,
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 0.8)
        )
    }
}
