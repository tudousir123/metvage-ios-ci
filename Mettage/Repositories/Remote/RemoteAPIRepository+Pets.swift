import Foundation
import SwiftData

extension RemoteAPIRepository {
    // MARK: - Pets (cache reads)

    func fetchAllPets() -> [Pet] {
        let descriptor = FetchDescriptor<Pet>(sortBy: [SortDescriptor(\.createdAt)])
        let pets = (try? context.fetch(descriptor)) ?? []
        for pet in pets {
            petsById[pet.id] = pet
        }
        return pets
    }

    func fetchPets(ownerId: UUID) -> [Pet] {
        let targetOwnerId = ownerId
        let descriptor = FetchDescriptor<Pet>(
            predicate: #Predicate { $0.ownerId == targetOwnerId },
            sortBy: [SortDescriptor(\.createdAt)]
        )
        let pets = (try? context.fetch(descriptor)) ?? []
        for pet in pets {
            petsById[pet.id] = pet
        }
        return pets
    }

    func fetchPet(id: UUID) -> Pet? {
        if let cached = petsById[id], !cached.isDeleted, cached.modelContext != nil {
            return cached
        }
        let targetId = id
        var descriptor = FetchDescriptor<Pet>(predicate: #Predicate { $0.id == targetId })
        descriptor.fetchLimit = 1
        let pet = (try? context.fetch(descriptor))?.first
        if let pet {
            petsById[id] = pet
        } else {
            petsById.removeValue(forKey: id)
        }
        return pet
    }

    // MARK: - Pets (sync surface: optimistic edit; creation goes through createPetRemotely)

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
        avatarUrl: String? = nil,
        tags: [String] = [],
        personality: String = "",
        socialStatus: PetSocialStatus? = nil,
        todayMood: String = ""
    ) -> Pet {
        // Callers in remote mode use createPetRemotely; this satisfies the protocol.
        let trimmedMood = todayMood.trimmingCharacters(in: .whitespacesAndNewlines)
        let pet = Pet(
            ownerId: ownerId,
            nickname: nickname,
            species: species,
            breed: breed,
            gender: gender,
            birthday: birthday,
            bio: bio,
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
        petsById[pet.id] = pet
        try? context.save()
        return pet
    }

    func createPetRemotely(
        ownerId: UUID,
        nickname: String,
        species: PetSpecies,
        breed: String,
        gender: PetGender,
        birthday: Date?,
        bio: String,
        avatarColorHex: String,
        avatarPhotoFilename: String?,
        avatarUrl: String? = nil,
        tags: [String] = [],
        personality: String = "",
        socialStatus: PetSocialStatus? = nil,
        todayMood: String = ""
    ) async throws -> Pet {
        let normalizedTags = Pet.normalizedTags(tags)
        let trimmedPersonality = personality.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedMood = todayMood.trimmingCharacters(in: .whitespacesAndNewlines)

        var body = CreatePetRequestDto(nickname: nickname.trimmingCharacters(in: .whitespacesAndNewlines))
        body.species = species.rawValue
        body.breed = breed.trimmingCharacters(in: .whitespacesAndNewlines)
        body.gender = gender.rawValue
        body.birthday = birthday
        body.bio = bio.trimmingCharacters(in: .whitespacesAndNewlines)
        body.avatarColorHex = avatarColorHex
        body.avatarUrl = avatarUrl
        if !normalizedTags.isEmpty {
            body.tags = normalizedTags
        }
        if !trimmedPersonality.isEmpty {
            body.personality = trimmedPersonality
        }
        if let socialStatus {
            body.socialStatus = socialStatus.rawValue
        }
        if !trimmedMood.isEmpty {
            body.todayMood = trimmedMood
        }

        let dto: PetDto = try await api.send(.json(.post, "pets", body: body, requiresAuth: true), as: PetDto.self)
        let pet = upsertPet(dto)
        if pet.avatarPhotoFilename == nil, let avatarPhotoFilename {
            pet.avatarPhotoFilename = avatarPhotoFilename
        }
        try? context.save()
        session?.notifyPetsChanged()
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
        avatarUrl: String? = nil,
        tags: [String] = [],
        personality: String = "",
        socialStatus: PetSocialStatus? = nil,
        todayMood: String = ""
    ) {
        let snapshot = PetSnapshot(pet: pet)
        let normalizedTags = Pet.normalizedTags(tags)
        let trimmedPersonality = personality.trimmingCharacters(in: .whitespacesAndNewlines)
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
        pet.tags = normalizedTags
        pet.personality = trimmedPersonality
        pet.socialStatus = socialStatus
        pet.todayMood = trimmedMood
        if moodChanged {
            pet.todayMoodUpdatedAt = trimmedMood.isEmpty ? nil : Date()
        }
        try? context.save()
        session?.notifyPetsChanged()

        Task { [weak self] in
            guard let self else { return }
            var body = UpdatePetRequestDto()
            body.nickname = pet.nickname
            body.species = species.rawValue
            body.breed = pet.breed
            body.gender = gender.rawValue
            body.bio = pet.bio
            body.avatarColorHex = pet.avatarColorHex
            body.avatarUrl = avatarUrl
            body.tags = normalizedTags
            body.personality = trimmedPersonality
            body.socialStatus = socialStatus?.rawValue
            body.todayMood = trimmedMood
            do {
                _ = try await self.api.send(.json(.patch, "pets/\(pet.id.uuidString.lowercased())", body: body, requiresAuth: true))
            } catch {
                await MainActor.run {
                    snapshot.restore(into: pet, context: self.context)
                    self.session?.notifyPetsChanged()
                    self.reportError(error)
                }
            }
        }
    }

    func updatePetMoodRemotely(_ pet: Pet, mood: String) async throws {
        let snapshot = PetSnapshot(pet: pet)
        let trimmed = mood.trimmingCharacters(in: .whitespacesAndNewlines)
        pet.todayMood = trimmed
        pet.todayMoodUpdatedAt = trimmed.isEmpty ? nil : Date()
        try? context.save()
        session?.notifyPetsChanged()

        var body = UpdatePetRequestDto()
        body.todayMood = trimmed
        do {
            _ = try await api.send(.json(.patch, "pets/\(pet.id.uuidString.lowercased())", body: body, requiresAuth: true))
        } catch {
            snapshot.restore(into: pet, context: context)
            session?.notifyPetsChanged()
            throw error
        }
    }

    func deletePet(_ pet: Pet) {
        let petId = pet.id
        purgeLocalPet(id: petId)
        Task { [weak self] in
            guard let self else { return }
            do {
                _ = try await self.api.send(.send(.delete, "pets/\(petId.uuidString.lowercased())", requiresAuth: true))
            } catch {
                await MainActor.run {
                    self.reportError(error)
                }
            }
        }
    }

    func deletePetRemotely(_ pet: Pet) async throws {
        let petId = pet.id
        _ = try await api.send(.send(.delete, "pets/\(petId.uuidString.lowercased())", requiresAuth: true))
        purgeLocalPet(id: petId)
        if session?.activePetId == petId {
            session?.activePetId = session?.myPets(in: self).first?.id
        }
    }

    private func purgeLocalPet(id petId: UUID) {
        for follow in fetchFollows(involving: petId) {
            context.delete(follow)
        }
        for like in fetchLikes(likerPetId: petId) {
            context.delete(like)
        }
        let allPosts = (try? context.fetch(FetchDescriptor<Post>())) ?? []
        for post in allPosts where post.linkedPetIds.contains(petId) {
            post.linkedPetIds.removeAll { $0 == petId }
        }
        if let pet = fetchPet(id: petId) {
            context.delete(pet)
        }
        removePetFromIndices(petId)
        try? context.save()
        session?.notifyPetsChanged()
        session?.notifyPostsChanged()
        session?.notifyLikesChanged()
    }

    // MARK: - Follows (optimistic)

    func isFollowing(followerPetId: UUID, targetPetId: UUID) -> Bool {
        ensureFollowIndexLoaded(for: followerPetId)
        return followedPetIdsByFollower[followerPetId]?.contains(targetPetId) ?? false
    }

    func followerCount(of petId: UUID) -> Int {
        if let pet = fetchPet(id: petId), let cached = pet.remoteFollowerCount {
            return cached
        }
        return fetchFollowerCount(of: petId)
    }

    func followingCount(of petId: UUID) -> Int {
        if let pet = fetchPet(id: petId), let cached = pet.remoteFollowingCount {
            return cached
        }
        return fetchFollowingCount(of: petId)
    }

    @discardableResult
    func toggleFollow(followerPetId: UUID, targetPetId: UUID) -> Bool {
        guard followerPetId != targetPetId else { return false }
        let mutationVersion = recordFollowMutation(followerPetId: followerPetId, targetPetId: targetPetId)
        let existing = fetchFollowRelation(followerPetId: followerPetId, targetPetId: targetPetId)
        let willFollow = existing == nil

        if let existing {
            context.delete(existing)
        } else {
            context.insert(FollowRelation(followerPetId: followerPetId, targetPetId: targetPetId))
        }
        setFollowIndex(followerPetId: followerPetId, targetPetId: targetPetId, following: willFollow)
        if let target = fetchPet(id: targetPetId), let cached = target.remoteFollowerCount {
            target.remoteFollowerCount = max(0, cached + (willFollow ? 1 : -1))
        }
        try? context.save()
        session?.notifyPetsChanged()

        Task { [weak self] in
            guard let self else { return }
            do {
                let body = ToggleFollowRequestDto(followerPetId: followerPetId)
                let response: ToggleFollowResponseDto = try await self.api.send(
                    .json(.post, "pets/\(targetPetId.uuidString)/follow", body: body, requiresAuth: true),
                    as: ToggleFollowResponseDto.self
                )
                await MainActor.run {
                    self.applyServerFollowState(
                        followerPetId: followerPetId,
                        targetPetId: targetPetId,
                        response: response,
                        mutationVersion: mutationVersion
                    )
                }
            } catch {
                await MainActor.run {
                    self.rollbackFollow(
                        followerPetId: followerPetId,
                        targetPetId: targetPetId,
                        intended: willFollow,
                        mutationVersion: mutationVersion
                    )
                    self.reportError(error)
                }
            }
        }
        return willFollow
    }

    private func applyServerFollowState(
        followerPetId: UUID,
        targetPetId: UUID,
        response: ToggleFollowResponseDto,
        mutationVersion: UInt64
    ) {
        guard canApplyFollowSnapshot(
            followerPetId: followerPetId,
            targetPetId: targetPetId,
            snapshotVersion: mutationVersion
        ) else {
            return
        }
        let existing = fetchFollowRelation(followerPetId: followerPetId, targetPetId: targetPetId)
        if response.following, existing == nil {
            context.insert(FollowRelation(followerPetId: followerPetId, targetPetId: targetPetId))
        } else if !response.following, let existing {
            context.delete(existing)
        }
        setFollowIndex(followerPetId: followerPetId, targetPetId: targetPetId, following: response.following)
        if let target = fetchPet(id: targetPetId) {
            target.remoteFollowerCount = response.followerCount
        }
        if let follower = fetchPet(id: followerPetId) {
            follower.remoteFollowingCount = response.followingCount
        }
        try? context.save()
        session?.notifyPetsChanged()
    }

    private func rollbackFollow(
        followerPetId: UUID,
        targetPetId: UUID,
        intended: Bool,
        mutationVersion: UInt64
    ) {
        guard canApplyFollowSnapshot(
            followerPetId: followerPetId,
            targetPetId: targetPetId,
            snapshotVersion: mutationVersion
        ) else {
            return
        }
        let existing = fetchFollowRelation(followerPetId: followerPetId, targetPetId: targetPetId)
        if intended, let existing {
            context.delete(existing)
        } else if !intended, existing == nil {
            context.insert(FollowRelation(followerPetId: followerPetId, targetPetId: targetPetId))
        }
        setFollowIndex(followerPetId: followerPetId, targetPetId: targetPetId, following: !intended)
        if let target = fetchPet(id: targetPetId), let cached = target.remoteFollowerCount {
            target.remoteFollowerCount = max(0, cached + (intended ? -1 : 1))
        }
        try? context.save()
        session?.notifyPetsChanged()
    }

    // MARK: - Species requests

    func requestSpeciesRemotely(speciesName: String, note: String?) async throws -> SpeciesRequestResponseDto {
        let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = CreateSpeciesRequestDto(
            speciesName: speciesName.trimmingCharacters(in: .whitespacesAndNewlines),
            note: (trimmedNote?.isEmpty == false) ? trimmedNote : nil
        )
        return try await api.send(
            .json(.post, "species-requests", body: body, requiresAuth: true),
            as: SpeciesRequestResponseDto.self
        )
    }
}
