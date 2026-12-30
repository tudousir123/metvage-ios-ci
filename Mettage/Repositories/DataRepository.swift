import Foundation
import SwiftData

/// Backend-ready repository protocol.
/// V1 uses `LocalSwiftDataRepository`; V2+ can plug in a remote REST/GraphQL/Supabase implementation.
@MainActor
protocol DataRepository {
    func fetchAllAccounts() -> [UserAccount]
    func fetchAccount(id: UUID) -> UserAccount?
    func createAccount(displayName: String, emailOrPhone: String) -> UserAccount

    func fetchAllPets() -> [Pet]
    func fetchPets(ownerId: UUID) -> [Pet]
    func fetchPet(id: UUID) -> Pet?
    func createPet(
        ownerId: UUID,
        nickname: String,
        species: PetSpecies,
        breed: String,
        gender: PetGender,
        birthday: Date?,
        bio: String,
        avatarColorHex: String,
        avatarPhotoFilename: String?,
        avatarUrl: String?,
        tags: [String],
        personality: String,
        socialStatus: PetSocialStatus?,
        todayMood: String
    ) -> Pet
    func updatePet(
        _ pet: Pet,
        nickname: String,
        species: PetSpecies,
        breed: String,
        gender: PetGender,
        birthday: Date?,
        bio: String,
        avatarColorHex: String,
        avatarPhotoFilename: String?,
        avatarUrl: String?,
        tags: [String],
        personality: String,
        socialStatus: PetSocialStatus?,
        todayMood: String
    )
    func deletePet(_ pet: Pet)

    func fetchPublicPosts() -> [Post]
    func fetchFollowingPosts(followerPetId: UUID) -> [Post]
    func fetchTimelinePosts(for petId: UUID, includePrivate: Bool) -> [Post]
    func createPost(
        authorUserId: UUID,
        authorPetId: UUID,
        linkedPetIds: [UUID],
        content: String,
        mediaItems: [PostMediaItem],
        visibility: PostVisibility,
        locationTag: String
    ) -> Post
    func updatePost(
        _ post: Post,
        content: String,
        visibility: PostVisibility,
        linkedPetIds: [UUID],
        locationTag: String
    )
    func unlinkPet(_ petId: UUID, from post: Post)
    func deletePost(_ post: Post)

    func fetchComments(postId: UUID) -> [Comment]
    func addComment(postId: UUID, authorUserId: UUID, authorPetId: UUID, content: String) -> Comment

    func isLiked(postId: UUID, by petId: UUID) -> Bool
    func likeCount(postId: UUID) -> Int
    func toggleLike(postId: UUID, by petId: UUID) -> Bool

    func isFollowing(followerPetId: UUID, targetPetId: UUID) -> Bool
    func followerCount(of petId: UUID) -> Int
    func followingCount(of petId: UUID) -> Int
    func toggleFollow(followerPetId: UUID, targetPetId: UUID) -> Bool
}

extension DataRepository {
    func createPost(
        authorUserId: UUID,
        authorPetId: UUID,
        linkedPetIds: [UUID],
        content: String,
        mediaItems: [PostMediaItem],
        visibility: PostVisibility,
        locationTag: String,
        idempotencyKey: String?
    ) -> Post {
        createPost(
            authorUserId: authorUserId,
            authorPetId: authorPetId,
            linkedPetIds: linkedPetIds,
            content: content,
            mediaItems: mediaItems,
            visibility: visibility,
            locationTag: locationTag
        )
    }

    func createPet(
        ownerId: UUID,
        nickname: String,
        species: PetSpecies,
        breed: String,
        gender: PetGender,
        birthday: Date?,
        bio: String,
        avatarColorHex: String,
        avatarPhotoFilename: String?
    ) -> Pet {
        createPet(
            ownerId: ownerId,
            nickname: nickname,
            species: species,
            breed: breed,
            gender: gender,
            birthday: birthday,
            bio: bio,
            avatarColorHex: avatarColorHex,
            avatarPhotoFilename: avatarPhotoFilename,
            avatarUrl: nil,
            tags: [],
            personality: "",
            socialStatus: nil,
            todayMood: ""
        )
    }

    func updatePet(
        _ pet: Pet,
        nickname: String,
        species: PetSpecies,
        breed: String,
        gender: PetGender,
        birthday: Date?,
        bio: String,
        avatarColorHex: String,
        avatarPhotoFilename: String?
    ) {
        updatePet(
            pet,
            nickname: nickname,
            species: species,
            breed: breed,
            gender: gender,
            birthday: birthday,
            bio: bio,
            avatarColorHex: avatarColorHex,
            avatarPhotoFilename: avatarPhotoFilename,
            avatarUrl: pet.avatarUrl,
            tags: pet.tags,
            personality: pet.personality,
            socialStatus: pet.socialStatus,
            todayMood: pet.todayMood
        )
    }
}

@MainActor
final class LocalSwiftDataRepository: DataRepository {
    let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    // MARK: - Accounts

    func fetchAllAccounts() -> [UserAccount] {
        let descriptor = FetchDescriptor<UserAccount>(sortBy: [SortDescriptor(\.createdAt)])
        return (try? context.fetch(descriptor)) ?? []
    }

    func fetchAccount(id: UUID) -> UserAccount? {
        let targetId = id
        var descriptor = FetchDescriptor<UserAccount>(predicate: #Predicate { $0.id == targetId })
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first
    }

    func createAccount(displayName: String, emailOrPhone: String) -> UserAccount {
        let cleanName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let handleBase = cleanName.lowercased().replacingOccurrences(of: " ", with: "_")
        let account = UserAccount(
            displayName: cleanName.isEmpty ? "Pet Parent" : cleanName,
            handle: "@\(handleBase.isEmpty ? "petlover" : handleBase)",
            emailOrPhone: emailOrPhone
        )
        context.insert(account)
        try? context.save()
        return account
    }

    // MARK: - Pets

    func fetchAllPets() -> [Pet] {
        let descriptor = FetchDescriptor<Pet>(sortBy: [SortDescriptor(\.createdAt)])
        return (try? context.fetch(descriptor)) ?? []
    }

    func fetchPets(ownerId: UUID) -> [Pet] {
        let targetOwnerId = ownerId
        let descriptor = FetchDescriptor<Pet>(
            predicate: #Predicate { $0.ownerId == targetOwnerId },
            sortBy: [SortDescriptor(\.createdAt)]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    func fetchPet(id: UUID) -> Pet? {
        let targetId = id
        var descriptor = FetchDescriptor<Pet>(predicate: #Predicate { $0.id == targetId })
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first
    }

    func createPet(
        ownerId: UUID,
        nickname: String,
        species: PetSpecies,
        breed: String = "",
        gender: PetGender = .unspecified,
        birthday: Date? = nil,
        bio: String = "",
        avatarColorHex: String = Theme.avatarPalette[0],
        avatarPhotoFilename: String? = nil,
        avatarUrl: String? = nil,
        tags: [String] = [],
        personality: String = "",
        socialStatus: PetSocialStatus? = nil,
        todayMood: String = ""
    ) -> Pet {
        let trimmedMood = todayMood.trimmingCharacters(in: .whitespacesAndNewlines)
        let pet = Pet(
            ownerId: ownerId,
            nickname: nickname.trimmingCharacters(in: .whitespacesAndNewlines),
            species: species,
            breed: breed.trimmingCharacters(in: .whitespacesAndNewlines),
            gender: gender,
            birthday: birthday,
            bio: bio.trimmingCharacters(in: .whitespacesAndNewlines),
            avatarColorHex: avatarColorHex,
            avatarPhotoFilename: avatarPhotoFilename,
            avatarUrl: avatarUrl,
            tags: tags,
            personality: personality.trimmingCharacters(in: .whitespacesAndNewlines),
            socialStatus: socialStatus,
            todayMood: trimmedMood,
            todayMoodUpdatedAt: trimmedMood.isEmpty ? nil : Date()
        )
        context.insert(pet)
        try? context.save()
        return pet
    }

    func updatePet(
        _ pet: Pet,
        nickname: String,
        species: PetSpecies,
        breed: String,
        gender: PetGender,
        birthday: Date?,
        bio: String,
        avatarColorHex: String,
        avatarPhotoFilename: String?,
        avatarUrl: String?,
        tags: [String],
        personality: String,
        socialStatus: PetSocialStatus?,
        todayMood: String
    ) {
        let trimmedMood = todayMood.trimmingCharacters(in: .whitespacesAndNewlines)
        let moodChanged = trimmedMood != pet.todayMood
        pet.nickname = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        pet.species = species
        pet.breed = breed.trimmingCharacters(in: .whitespacesAndNewlines)
        pet.gender = gender
        pet.birthday = birthday
        pet.bio = bio.trimmingCharacters(in: .whitespacesAndNewlines)
        pet.avatarColorHex = avatarColorHex
        pet.avatarPhotoFilename = avatarPhotoFilename
        pet.avatarUrl = avatarUrl
        pet.tags = tags
        pet.personality = personality.trimmingCharacters(in: .whitespacesAndNewlines)
        pet.socialStatus = socialStatus
        pet.todayMood = trimmedMood
        if moodChanged {
            pet.todayMoodUpdatedAt = trimmedMood.isEmpty ? nil : Date()
        }
        try? context.save()
    }

    func deletePet(_ pet: Pet) {
        let petId = pet.id
        let followDescriptor = FetchDescriptor<FollowRelation>(
            predicate: #Predicate { $0.followerPetId == petId || $0.targetPetId == petId }
        )
        for follow in (try? context.fetch(followDescriptor)) ?? [] {
            context.delete(follow)
        }
        let likeDescriptor = FetchDescriptor<LikeRelation>(
            predicate: #Predicate { $0.likerPetId == petId }
        )
        for like in (try? context.fetch(likeDescriptor)) ?? [] {
            context.delete(like)
        }
        for post in fetchAllPosts() where post.linkedPetIds.contains(petId) {
            post.linkedPetIds.removeAll { $0 == petId }
        }
        context.delete(pet)
        try? context.save()
    }

    // MARK: - Posts

    func fetchAllPosts() -> [Post] {
        let descriptor = FetchDescriptor<Post>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        return (try? context.fetch(descriptor)) ?? []
    }

    func fetchPublicPosts() -> [Post] {
        let publicRaw = PostVisibility.public.rawValue
        let descriptor = FetchDescriptor<Post>(
            predicate: #Predicate { $0.visibilityRaw == publicRaw },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    func fetchFollowingPosts(followerPetId: UUID) -> [Post] {
        let targetFollowerId = followerPetId
        let followDescriptor = FetchDescriptor<FollowRelation>(
            predicate: #Predicate { $0.followerPetId == targetFollowerId }
        )
        let relations = (try? context.fetch(followDescriptor)) ?? []
        let targetIds = Set(relations.map(\.targetPetId))
        guard !targetIds.isEmpty else { return [] }
        return fetchPublicPosts().filter { targetIds.contains($0.authorPetId) }
    }

    func fetchTimelinePosts(for petId: UUID, includePrivate: Bool) -> [Post] {
        let candidates = includePrivate ? fetchAllPosts() : fetchPublicPosts()
        return candidates.filter { $0.linkedPetIds.contains(petId) }
    }

    func createPost(
        authorUserId: UUID,
        authorPetId: UUID,
        linkedPetIds: [UUID],
        content: String,
        mediaItems: [PostMediaItem],
        visibility: PostVisibility,
        locationTag: String
    ) -> Post {
        let normalizedLinked = linkedPetIds.isEmpty ? [authorPetId] : Array(Set(linkedPetIds))
        let post = Post(
            authorUserId: authorUserId,
            authorPetId: authorPetId,
            linkedPetIds: normalizedLinked,
            content: content.trimmingCharacters(in: .whitespacesAndNewlines),
            mediaItems: mediaItems,
            visibility: visibility,
            locationTag: locationTag.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        context.insert(post)
        try? context.save()
        return post
    }

    func updatePost(
        _ post: Post,
        content: String,
        visibility: PostVisibility,
        linkedPetIds: [UUID],
        locationTag: String
    ) {
        post.content = content.trimmingCharacters(in: .whitespacesAndNewlines)
        post.visibility = visibility
        post.linkedPetIds = linkedPetIds
        post.locationTag = locationTag.trimmingCharacters(in: .whitespacesAndNewlines)
        post.updatedAt = Date()
        try? context.save()
    }

    func unlinkPet(_ petId: UUID, from post: Post) {
        post.linkedPetIds.removeAll(where: { $0 == petId })
        post.updatedAt = Date()
        try? context.save()
    }

    func deletePost(_ post: Post) {
        let postId = post.id
        for comment in fetchComments(postId: postId) {
            context.delete(comment)
        }
        let likeDescriptor = FetchDescriptor<LikeRelation>(
            predicate: #Predicate { $0.postId == postId }
        )
        for like in (try? context.fetch(likeDescriptor)) ?? [] {
            context.delete(like)
        }
        context.delete(post)
        try? context.save()
    }

    // MARK: - Comments

    func fetchComments(postId: UUID) -> [Comment] {
        let targetPostId = postId
        let descriptor = FetchDescriptor<Comment>(
            predicate: #Predicate { $0.postId == targetPostId },
            sortBy: [SortDescriptor(\.createdAt)]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    func addComment(postId: UUID, authorUserId: UUID, authorPetId: UUID, content: String) -> Comment {
        let comment = Comment(
            postId: postId,
            authorUserId: authorUserId,
            authorPetId: authorPetId,
            content: content.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        context.insert(comment)
        try? context.save()
        return comment
    }

    // MARK: - Likes

    private func fetchLikeRelation(postId: UUID, by petId: UUID) -> LikeRelation? {
        let targetPostId = postId
        let targetPetId = petId
        var descriptor = FetchDescriptor<LikeRelation>(
            predicate: #Predicate { $0.postId == targetPostId && $0.likerPetId == targetPetId }
        )
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first
    }

    func isLiked(postId: UUID, by petId: UUID) -> Bool {
        let targetPostId = postId
        let targetPetId = petId
        let descriptor = FetchDescriptor<LikeRelation>(
            predicate: #Predicate { $0.postId == targetPostId && $0.likerPetId == targetPetId }
        )
        return ((try? context.fetchCount(descriptor)) ?? 0) > 0
    }

    func likeCount(postId: UUID) -> Int {
        let targetPostId = postId
        let descriptor = FetchDescriptor<LikeRelation>(
            predicate: #Predicate { $0.postId == targetPostId }
        )
        return (try? context.fetchCount(descriptor)) ?? 0
    }

    @discardableResult
    func toggleLike(postId: UUID, by petId: UUID) -> Bool {
        if let existing = fetchLikeRelation(postId: postId, by: petId) {
            context.delete(existing)
            try? context.save()
            return false
        } else {
            context.insert(LikeRelation(postId: postId, likerPetId: petId))
            try? context.save()
            return true
        }
    }

    // MARK: - Follows

    private func fetchFollowRelation(followerPetId: UUID, targetPetId: UUID) -> FollowRelation? {
        let targetFollowerId = followerPetId
        let targetId = targetPetId
        var descriptor = FetchDescriptor<FollowRelation>(
            predicate: #Predicate { $0.followerPetId == targetFollowerId && $0.targetPetId == targetId }
        )
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first
    }

    func isFollowing(followerPetId: UUID, targetPetId: UUID) -> Bool {
        let targetFollowerId = followerPetId
        let targetId = targetPetId
        let descriptor = FetchDescriptor<FollowRelation>(
            predicate: #Predicate { $0.followerPetId == targetFollowerId && $0.targetPetId == targetId }
        )
        return ((try? context.fetchCount(descriptor)) ?? 0) > 0
    }

    func followerCount(of petId: UUID) -> Int {
        let targetId = petId
        let descriptor = FetchDescriptor<FollowRelation>(
            predicate: #Predicate { $0.targetPetId == targetId }
        )
        return (try? context.fetchCount(descriptor)) ?? 0
    }

    func followingCount(of petId: UUID) -> Int {
        let targetId = petId
        let descriptor = FetchDescriptor<FollowRelation>(
            predicate: #Predicate { $0.followerPetId == targetId }
        )
        return (try? context.fetchCount(descriptor)) ?? 0
    }

    @discardableResult
    func toggleFollow(followerPetId: UUID, targetPetId: UUID) -> Bool {
        guard followerPetId != targetPetId else { return false }
        if let existing = fetchFollowRelation(followerPetId: followerPetId, targetPetId: targetPetId) {
            context.delete(existing)
            try? context.save()
            return false
        } else {
            context.insert(FollowRelation(followerPetId: followerPetId, targetPetId: targetPetId))
            try? context.save()
            return true
        }
    }
}
