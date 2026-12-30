import SwiftUI
import Nuke

private struct MasonryGridItem: Identifiable {
    let post: Post
    let aspectRatio: CGFloat
    let feedIndex: Int

    var id: UUID { post.id }
}

/// Editorial 2-column olive-and-cream photo masonry grid.
/// Cover ratios stay within 0.78...1.05 so cards feel warm, airy, and balanced on every iPhone size.
struct MasonryPostGrid: View {
    let posts: [Post]
    let session: AppSession
    let repo: DataRepository
    var onSelectPet: (Pet) -> Void
    var onOpenDetail: (Post) -> Void

    @State private var prefetcher = ImagePrefetcher(pipeline: .shared)

    private var columns: (left: [MasonryGridItem], right: [MasonryGridItem]) {
        var left: [MasonryGridItem] = []
        var right: [MasonryGridItem] = []
        left.reserveCapacity((posts.count + 1) / 2)
        right.reserveCapacity((posts.count + 1) / 2)

        for (idx, post) in posts.enumerated() {
            let uuid = post.id.uuid
            let isLeft = (uuid.15 & 1) == 0
            let altRatio = (uuid.14 & 1) == 0
            if isLeft {
                let ratio: CGFloat = altRatio ? 1.02 : 0.82
                left.append(MasonryGridItem(post: post, aspectRatio: ratio, feedIndex: idx))
            } else {
                let ratio: CGFloat = altRatio ? 0.90 : 1.04
                right.append(MasonryGridItem(post: post, aspectRatio: ratio, feedIndex: idx))
            }
        }
        return (left, right)
    }

    var body: some View {
        let split = columns

        HStack(alignment: .top, spacing: Theme.Spacing.md) {
            LazyVStack(spacing: Theme.Spacing.md) {
                ForEach(split.left) { item in
                    MasonryPostCard(
                        post: item.post,
                        aspectRatio: item.aspectRatio,
                        session: session,
                        repo: repo,
                        onSelectPet: onSelectPet,
                        onOpenDetail: onOpenDetail
                    )
                    .onAppear {
                        prefetchUpcoming(from: item.feedIndex)
                    }
                }
            }
            .frame(maxWidth: .infinity)

            LazyVStack(spacing: Theme.Spacing.md) {
                ForEach(split.right) { item in
                    MasonryPostCard(
                        post: item.post,
                        aspectRatio: item.aspectRatio,
                        session: session,
                        repo: repo,
                        onSelectPet: onSelectPet,
                        onOpenDetail: onOpenDetail
                    )
                    .onAppear {
                        prefetchUpcoming(from: item.feedIndex)
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .onDisappear {
            prefetcher.stopPrefetching()
        }
    }

    private func prefetchUpcoming(from index: Int) {
        let start = index + 1
        let end = min(posts.count, index + 8)
        guard start < end else { return }

        var requests: [ImageRequest] = []
        requests.reserveCapacity(end - start)
        for idx in start..<end {
            guard let first = posts[idx].mediaItems.first,
                  first.kind == .remoteURL || first.kind == .localFile,
                  let request = MettageImageRequestBuilder.request(for: first.value, role: .feedCard) else {
                continue
            }
            requests.append(request)
        }

        if !requests.isEmpty {
            prefetcher.startPrefetching(with: requests)
        }
    }
}

struct MasonryPostCard: View {
    let post: Post
    let aspectRatio: CGFloat
    let session: AppSession
    let repo: DataRepository
    var onSelectPet: (Pet) -> Void
    var onOpenDetail: (Post) -> Void

    private var clampedAspectRatio: CGFloat {
        max(0.78, min(1.05, aspectRatio))
    }

    var body: some View {
        let _ = session.likesVersion
        let _ = session.postsVersion
        let authorPet = repo.fetchPet(id: post.authorPetId)
        let activePet = session.activePet(in: repo)
        let isLiked = activePet.map { repo.isLiked(postId: post.id, by: $0.id) } ?? false
        let likes = repo.likeCount(postId: post.id)
        let mediaItems = post.mediaItems

        VStack(alignment: .leading, spacing: 0) {
            // Edge-to-edge hero photo occupying 75%+ of the card
            Button {
                onOpenDetail(post)
            } label: {
                ZStack(alignment: .topTrailing) {
                    if let first = mediaItems.first {
                        Color.clear
                            .frame(maxWidth: .infinity)
                            .aspectRatio(clampedAspectRatio, contentMode: .fit)
                            .overlay(MasonryCoverTile(item: first, isChinese: session.isChinese))
                            .clipped()
                    } else {
                        ZStack {
                            Theme.tint
                            Image(systemName: authorPet?.species.symbolName ?? "pawprint.fill")
                                .font(.title)
                                .foregroundStyle(Theme.hero.opacity(0.65))
                        }
                        .frame(maxWidth: .infinity)
                        .aspectRatio(1.0, contentMode: .fit)
                    }

                    if mediaItems.count > 1 {
                        HStack(spacing: 4) {
                            Image(systemName: "square.stack.fill")
                                .font(.system(size: 10, weight: .semibold))
                            Text("\(mediaItems.count)")
                                .font(.system(size: 11.5, weight: .semibold))
                                .monospacedDigit()
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.42), in: Capsule())
                        .padding(10)
                    }
                }
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.985))
            .accessibilityLabel(post.content.isEmpty ? (authorPet?.nickname ?? session.t("动态照片", "Pet photo")) : post.content)

            // Airy editorial caption & metadata footer
            VStack(alignment: .leading, spacing: 8) {
                if !post.content.isEmpty {
                    Button {
                        onOpenDetail(post)
                    } label: {
                        Text(post.content)
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(Theme.inkPrimary)
                            .lineLimit(2)
                            .lineSpacing(2.5)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }

                if let mood = authorPet?.todayMood.trimmingCharacters(in: .whitespacesAndNewlines),
                   !mood.isEmpty {
                    Text(mood)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.action)
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Theme.tint, in: Capsule())
                }

                HStack(spacing: Theme.Spacing.xs) {
                    Button {
                        if let authorPet { onSelectPet(authorPet) }
                    } label: {
                        HStack(spacing: 6) {
                            PetAvatarView(pet: authorPet, size: 22)
                            Text(authorPet?.nickname ?? "")
                                .font(.system(size: 12.5, weight: .regular))
                                .foregroundStyle(Theme.inkSecondary)
                                .lineLimit(1)
                        }
                        .frame(minHeight: 28)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(authorPet?.nickname ?? session.t("查看宠物主页", "View pet profile"))

                    Spacer(minLength: 4)

                    Button {
                        session.requirePetIdentity(in: repo) {
                            guard let currentPet = session.activePet(in: repo) else { return }
                            _ = repo.toggleLike(postId: post.id, by: currentPet.id)
                            if !(repo is RemoteDataRepository) {
                                session.notifyLikesChanged()
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: isLiked ? "pawprint.fill" : "pawprint")
                                .font(.system(size: 13.5, weight: .regular))
                                .foregroundStyle(isLiked ? Theme.action : Theme.inkSecondary)
                            Text(Self.formattedCount(likes))
                                .font(.system(size: 12.5, weight: .regular))
                                .monospacedDigit()
                                .foregroundStyle(isLiked ? Theme.action : Theme.inkSecondary)
                        }
                        .frame(minWidth: 38, minHeight: 28, alignment: .trailing)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.92))
                    .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.7), trigger: isLiked)
                    .accessibilityLabel(
                        isLiked
                            ? session.t("取消点赞，当前\(likes)个赞", "Unlike, \(likes) likes")
                            : session.t("点赞，当前\(likes)个赞", "Like, \(likes) likes")
                    )
                }
            }
            .padding(Theme.Spacing.md)
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .fill(Theme.card)
                .mettageCardShadow()
        )
    }

    private static func formattedCount(_ count: Int) -> String {
        if count >= 1000 {
            let value = Double(count) / 1000.0
            return String(format: "%.1fk", value)
        }
        return "\(count)"
    }
}

private struct MasonryCoverTile: View {
    let item: PostMediaItem
    let isChinese: Bool

    var body: some View {
        switch item.kind {
        case .localFile, .remoteURL:
            MettageRemoteImage(
                source: item.value,
                role: .feedCard,
                contentMode: .fill
            ) {
                Theme.surfaceMuted
            }
        case .preset:
            if UIImage(named: item.value) != nil {
                Image(item.value)
                    .resizable()
                    .scaledToFill()
            } else {
                let theme = PresetPhotoTheme.find(item.value)
                ZStack(alignment: .bottomLeading) {
                    LinearGradient(
                        colors: theme.gradientHex.map { Color(hex: $0) },
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Image(systemName: theme.symbol)
                        .font(.system(size: 52))
                        .foregroundStyle(.white.opacity(0.24))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(12)
                    Text(isChinese ? theme.titleZh : theme.titleEn)
                        .font(Theme.Typography.label)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .padding(12)
                }
            }
        }
    }
}
