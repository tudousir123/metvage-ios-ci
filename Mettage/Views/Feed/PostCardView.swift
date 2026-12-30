import SwiftUI

/// Borderless warm editorial single-column post card matching the Mettage olive-and-cream design system.
struct PostCardView: View {
    let post: Post
    let session: AppSession
    let repo: DataRepository
    var onSelectPet: (Pet) -> Void
    var onOpenDetail: (Post) -> Void

    private func thumbnailMediaItems(from items: [PostMediaItem]) -> [PostMediaItem] {
        items.map { item in
            guard item.kind == .remoteURL, let url = URL(string: item.value) else {
                return item
            }
            var copy = item
            copy.value = AuthorizedMediaRequestPolicy.thumbnailURL(for: url).absoluteString
            return copy
        }
    }

    var body: some View {
        let _ = session.likesVersion
        let _ = session.postsVersion
        let _ = session.petsVersion
        let authorPet = repo.fetchPet(id: post.authorPetId)
        let activePet = session.activePet(in: repo)
        let isOwnPet = authorPet?.ownerId == session.currentUserId && session.isLoggedIn
        let isFollowing = {
            guard let activePet, let authorPet else { return false }
            return repo.isFollowing(followerPetId: activePet.id, targetPetId: authorPet.id)
        }()
        let isLiked = activePet.map { repo.isLiked(postId: post.id, by: $0.id) } ?? false
        let likes = repo.likeCount(postId: post.id)
        let comments = repo.fetchComments(postId: post.id)
        let items = post.mediaItems

        VStack(alignment: .leading, spacing: 0) {
            // Edge-to-edge hero photo occupying the dominant portion of the card
            if !items.isEmpty {
                PostMediaGalleryView(
                    items: thumbnailMediaItems(from: items),
                    isChinese: session.isChinese,
                    height: 320,
                    cornerRadius: Theme.Radius.photo,
                    onDoubleTap: {
                        session.requirePetIdentity(in: repo) {
                            guard let currentPet = session.activePet(in: repo) else { return }
                            if !repo.isLiked(postId: post.id, by: currentPet.id) {
                                _ = repo.toggleLike(postId: post.id, by: currentPet.id)
                                if !(repo is RemoteDataRepository) {
                                    session.notifyLikesChanged()
                                }
                            }
                        }
                    },
                    onTap: {
                        onOpenDetail(post)
                    }
                )
            }

            // Generous caption & metadata footer
            VStack(alignment: .leading, spacing: 10) {
                if !post.content.isEmpty {
                    Button {
                        onOpenDetail(post)
                    } label: {
                        Text(post.content)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.inkPrimary)
                            .lineLimit(2)
                            .lineSpacing(3)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }

                // Linked pets (clean inline text links)
                let extraLinkedPets = post.linkedPetIds
                    .filter { $0 != post.authorPetId }
                    .compactMap { repo.fetchPet(id: $0) }
                if !extraLinkedPets.isEmpty {
                    HStack(spacing: Theme.Spacing.sm) {
                        ForEach(extraLinkedPets, id: \.id) { pet in
                            Button {
                                onSelectPet(pet)
                            } label: {
                                Text("@\(pet.nickname)")
                                    .font(Theme.Typography.metaSemibold)
                                    .foregroundStyle(Theme.action)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Bottom metadata & action row
                HStack(spacing: Theme.Spacing.sm) {
                    Button {
                        if let authorPet { onSelectPet(authorPet) }
                    } label: {
                        HStack(spacing: 8) {
                            PetAvatarView(pet: authorPet, size: 24)
                            Text(authorPet?.nickname ?? session.t("神秘毛孩子", "Unknown Pet"))
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Theme.inkSecondary)
                                .lineLimit(1)

                            if !post.locationTag.isEmpty {
                                Text("·")
                                    .foregroundStyle(Theme.inkTertiary)
                                Text(post.locationTag)
                                    .font(.system(size: 12.5, weight: .regular))
                                    .foregroundStyle(Theme.inkTertiary)
                                    .lineLimit(1)
                            }
                        }
                        .frame(minHeight: 32)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(authorPet?.nickname ?? session.t("查看宠物主页", "View pet profile"))

                    Spacer(minLength: 6)

                    if !isOwnPet, let authorPet {
                        Button {
                            session.requirePetIdentity(in: repo) {
                                guard let currentPet = session.activePet(in: repo) else { return }
                                let nowFollowing = repo.toggleFollow(followerPetId: currentPet.id, targetPetId: authorPet.id)
                                if !(repo is RemoteDataRepository) {
                                    session.notifyPetsChanged()
                                }
                                if nowFollowing {
                                    session.showToast(
                                        icon: "heart.circle.fill",
                                        text: session.t("已关注 \(authorPet.nickname)", "Followed \(authorPet.nickname)"),
                                        tint: Theme.action
                                    )
                                }
                            }
                        } label: {
                            Text(isFollowing ? session.t("已关注", "Following") : session.t("关注", "Follow"))
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(isFollowing ? Theme.inkSecondary : .white)
                                .lineLimit(1)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(
                                    isFollowing ? Theme.pillUnselected : Theme.action,
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(ScaleButtonStyle(scale: 0.95))
                    }

                    Button {
                        onOpenDetail(post)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "bubble.right")
                                .font(.system(size: 14, weight: .regular))
                            Text("\(comments.count)")
                                .font(.system(size: 12.5, weight: .regular))
                                .monospacedDigit()
                        }
                        .foregroundStyle(Theme.inkSecondary)
                        .frame(minHeight: 32)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.94))
                    .accessibilityLabel(session.t("评论，\(comments.count)条", "Comments, \(comments.count)"))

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
                                .font(.system(size: 14, weight: .regular))
                            Text("\(likes)")
                                .font(.system(size: 12.5, weight: .regular))
                                .monospacedDigit()
                        }
                        .foregroundStyle(isLiked ? Theme.action : Theme.inkSecondary)
                        .frame(minHeight: 32)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(ScaleButtonStyle(scale: 0.92))
                    .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.7), trigger: isLiked)
                    .accessibilityLabel(
                        isLiked
                            ? session.t("取消点赞，当前\(likes)个赞", "Unlike, \(likes) likes")
                            : session.t("点赞，当前\(likes)个赞", "Like, \(likes) likes")
                    )

                    if post.visibility == .private {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.hero)
                            .accessibilityLabel(session.t("仅自己可见", "Private"))
                    }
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
}
