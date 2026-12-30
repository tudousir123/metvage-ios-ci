import Foundation
import SwiftData

extension RemoteAPIRepository {
    // MARK: - Accounts (cache reads & local fallback)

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
        // Remote accounts are created through registerRemotely(); this local
        // fallback keeps the protocol satisfied for stray callers.
        let account = UserAccount(
            displayName: displayName,
            handle: "@\(emailOrPhone.isEmpty ? "guest" : emailOrPhone)",
            emailOrPhone: emailOrPhone
        )
        context.insert(account)
        try? context.save()
        return account
    }

    // MARK: - Auth (RemoteDataRepository)

    func signInRemotely(email: String, password: String) async throws -> UserAccount {
        struct LoginBody: Encodable {
            let email: String
            let password: String
        }
        let response: LoginResponseDto = try await api.send(
            .json(.post, "auth/email/login", body: LoginBody(email: email, password: password)),
            as: LoginResponseDto.self
        )
        api.updateTokens(token: response.token, refreshToken: response.refreshToken)
        persistTokens(response: response)
        MediaCacheInvalidationPolicy.shared.recordAuthenticatedUser(id: String(response.user.id))

        let account = upsertUser(response.user)
        session?.stageAuthenticatedRole(roleId: response.user.role?.id, forAccountId: account.id)
        if let pets = response.user.pets, !pets.isEmpty {
            _ = upsertPets(pets)
        }
        markUserProfileFresh()
        try? context.save()
        session?.notifyDataChanged()
        return account
    }

    func signInWithAppleRemotely(idToken: String, firstName: String?, lastName: String?) async throws -> UserAccount {
        let trimmedFirst = firstName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedLast = lastName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = AppleLoginRequestDto(
            idToken: idToken,
            firstName: (trimmedFirst?.isEmpty == false) ? trimmedFirst : nil,
            lastName: (trimmedLast?.isEmpty == false) ? trimmedLast : nil
        )
        let response: LoginResponseDto = try await api.send(
            .json(.post, "auth/apple/login", body: body),
            as: LoginResponseDto.self
        )
        api.updateTokens(token: response.token, refreshToken: response.refreshToken)
        persistTokens(response: response)
        MediaCacheInvalidationPolicy.shared.recordAuthenticatedUser(id: String(response.user.id))

        let account = upsertUser(response.user)
        session?.stageAuthenticatedRole(roleId: response.user.role?.id, forAccountId: account.id)
        if let pets = response.user.pets, !pets.isEmpty {
            _ = upsertPets(pets)
        }
        markUserProfileFresh()
        try? context.save()
        session?.notifyDataChanged()
        return account
    }

    func requestPasswordResetRemotely(email: String) async throws {
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = ForgotPasswordRequestDto(email: trimmedEmail)
        _ = try await api.send(.json(.post, "auth/forgot/password", body: body))
    }

    func confirmPasswordResetRemotely(hash: String, newPassword: String) async throws {
        let trimmedHash = hash.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = ResetPasswordRequestDto(password: newPassword, hash: trimmedHash)
        _ = try await api.send(.json(.post, "auth/reset/password", body: body))
    }

    func exportMyDataRemotely() async throws -> Data {
        let payload: ExportJSONValue = try await api.send(
            .get("users/me/export", requiresAuth: true),
            as: ExportJSONValue.self
        )
        let rawData = try JSONEncoder().encode(payload)
        if let jsonObject = try? JSONSerialization.jsonObject(with: rawData),
           let prettyData = try? JSONSerialization.data(
               withJSONObject: jsonObject,
               options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
           ) {
            return prettyData
        }
        return rawData
    }

    func registerRemotely(email: String, password: String, displayName: String) async throws {
        let name = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = name.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        let firstName: String
        let lastName: String
        if parts.count == 2 {
            firstName = String(parts[0].prefix(40))
            lastName = String(parts[1].prefix(40))
        } else if let only = parts.first {
            firstName = String(only.prefix(40))
            lastName = "Parent"
        } else {
            firstName = "Mettage"
            lastName = "Parent"
        }
        let body = RegisterRequestDto(
            email: email,
            password: password,
            firstName: firstName,
            lastName: lastName,
            displayName: name.isEmpty ? nil : name,
            region: nil,
            locale: nil
        )
        _ = try await api.send(.json(.post, "auth/email/register", body: body))
    }

    func restoreRemoteSession() async throws -> UserAccount? {
        let keychain = KeychainStore()
        guard let token = keychain.readString(forKey: KeychainStore.Key.token),
              let refresh = keychain.readString(forKey: KeychainStore.Key.refreshToken) else {
            throw APIError.unauthorized(nil)
        }
        return try await restoreRemoteSession(token: token, refreshToken: refresh)
    }

    func restoreRemoteSession(token: String, refreshToken: String) async throws -> UserAccount? {
        api.updateTokens(token: token, refreshToken: refreshToken)
        let capturedSessionGen = api.sessionGeneration
        let capturedRoleRevision = session?.roleRevision

        let user: UserDto = try await api.send(.get("auth/me", requiresAuth: true), as: UserDto.self)
        guard api.sessionGeneration == capturedSessionGen,
              session?.roleRevision == capturedRoleRevision else {
            return nil
        }

        MediaCacheInvalidationPolicy.shared.recordAuthenticatedUser(id: String(user.id))
        let account = upsertUser(user)
        session?.stageAuthenticatedRole(roleId: user.role?.id, forAccountId: account.id)
        if let pets = user.pets, !pets.isEmpty {
            _ = upsertPets(pets)
        }
        markUserProfileFresh()
        try? context.save()
        session?.notifyDataChanged()
        return account
    }

    private func persistTokens(response: LoginResponseDto) {
        let keychain = KeychainStore()
        keychain.save(response.token, forKey: KeychainStore.Key.token)
        keychain.save(response.refreshToken, forKey: KeychainStore.Key.refreshToken)
        keychain.save(String(response.user.id), forKey: KeychainStore.Key.userId)
    }

    // MARK: - Account compliance & safety (delete account, reports, blocks)

    func deleteAccountRemotely() async throws {
        _ = try await api.send(.send(.delete, "users/me", requiresAuth: true))
        let deletedUserId = session?.currentUserId
        api.updateTokens(token: nil, refreshToken: nil)
        KeychainStore().deleteAll()
        clearSessionScopedCache(purgingUserId: deletedUserId)
    }

    func reportContentRemotely(
        targetType: SafetyReportTargetType,
        targetId: String,
        reason: String,
        details: String?
    ) async throws {
        let trimmedDetails = details?.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = CreateSafetyReportRequestDto(
            targetType: targetType.rawValue,
            targetId: targetId,
            reason: reason.trimmingCharacters(in: .whitespacesAndNewlines),
            details: (trimmedDetails?.isEmpty == false) ? trimmedDetails : nil
        )
        let _: SafetyReportResponseDto = try await api.send(
            .json(.post, "safety/reports", body: body, requiresAuth: true),
            as: SafetyReportResponseDto.self
        )
    }

    func blockUserRemotely(userUUID: UUID) async throws {
        guard let serverUserId = RemoteIDMapper.serverUserId(from: userUUID) else {
            throw APIError.server(status: 400, message: "Invalid user identifier")
        }
        let body = BlockUserRequestDto(blockedUserId: serverUserId)
        let _: UserBlockDto = try await api.send(
            .json(.post, "safety/blocks", body: body, requiresAuth: true),
            as: UserBlockDto.self
        )
        blockedUserIds.insert(userUUID)
        purgeCachedContent(authoredBy: userUUID)
        try? context.save()
        session?.notifyDataChanged()

        let activePetId = session?.activePetId
        Task { [weak self] in
            await self?.refreshAll(activePetId: activePetId, skipUserProfileFetch: true)
        }
    }

    func unblockUserRemotely(userUUID: UUID) async throws {
        guard let serverUserId = RemoteIDMapper.serverUserId(from: userUUID) else {
            throw APIError.server(status: 400, message: "Invalid user identifier")
        }
        _ = try await api.send(
            .send(.delete, "safety/blocks/\(serverUserId)", requiresAuth: true)
        )
        blockedUserIds.remove(userUUID)
        session?.notifyDataChanged()

        let activePetId = session?.activePetId
        Task { [weak self] in
            await self?.refreshAll(activePetId: activePetId, skipUserProfileFetch: true)
        }
    }

    func fetchBlockedUsersRemotely() async throws -> [UserBlockDto] {
        let capturedSessionGen = api.sessionGeneration
        let capturedAccountId = session?.currentUserId
        let blocks: [UserBlockDto] = try await api.send(
            .get("safety/blocks", requiresAuth: true),
            as: [UserBlockDto].self
        )
        guard api.sessionGeneration == capturedSessionGen,
              session?.currentUserId == capturedAccountId else {
            return blocks
        }
        applyBlockedUserList(blocks)
        try? context.save()
        session?.notifyDataChanged()
        return blocks
    }

    func clearSessionScopedCache() {
        clearSessionScopedCache(purgingUserId: nil)
    }

    private func clearSessionScopedCache(purgingUserId: UUID?) {
        MediaCacheInvalidationPolicy.shared.handleSessionEnded()
        clearUserProfileFreshness()
        blockedUserIds.removeAll()
        clearInMemoryIndices()

        let privateRaw = PostVisibility.private.rawValue
        let postDescriptor: FetchDescriptor<Post>
        if let targetUserId = purgingUserId {
            postDescriptor = FetchDescriptor<Post>(
                predicate: #Predicate { $0.visibilityRaw == privateRaw || $0.authorUserId == targetUserId }
            )
        } else {
            postDescriptor = FetchDescriptor<Post>(
                predicate: #Predicate { $0.visibilityRaw == privateRaw }
            )
        }
        var deletedPostIds = Set<UUID>()
        for post in (try? context.fetch(postDescriptor)) ?? [] {
            deletedPostIds.insert(post.id)
            context.delete(post)
        }
        if let targetUserId = purgingUserId {
            let commentDescriptor = FetchDescriptor<Comment>(
                predicate: #Predicate { $0.authorUserId == targetUserId }
            )
            for comment in (try? context.fetch(commentDescriptor)) ?? [] {
                context.delete(comment)
            }
            for pet in fetchPets(ownerId: targetUserId) {
                context.delete(pet)
            }
            if let account = fetchAccount(id: targetUserId) {
                context.delete(account)
            }
            clearInMemoryIndices()
        }
        removeCommentsWithoutCachedPosts(deletingPostIds: deletedPostIds)
        try? context.save()
        session?.notifyDataChanged()
    }

    func applyBlockedUserList(_ blocks: [UserBlockDto]) {
        let ids = Set(blocks.map { RemoteIDMapper.userUUID(from: $0.blockedUserId) })
        blockedUserIds = ids
        purgeCachedContent(authoredBy: ids)
    }

    private func purgeCachedContent(authoredBy userIds: Set<UUID>) {
        guard !userIds.isEmpty else { return }
        if userIds.count == 1, let onlyId = userIds.first {
            purgeCachedContent(authoredBy: onlyId)
            return
        }
        let allPosts = (try? context.fetch(FetchDescriptor<Post>())) ?? []
        var deletedPostIds = Set<UUID>()
        for post in allPosts where userIds.contains(post.authorUserId) {
            deletedPostIds.insert(post.id)
            removePostFromLikeIndex(post.id)
            context.delete(post)
        }
        let allComments = (try? context.fetch(FetchDescriptor<Comment>())) ?? []
        for comment in allComments where userIds.contains(comment.authorUserId) {
            context.delete(comment)
        }
        removeCommentsWithoutCachedPosts(deletingPostIds: deletedPostIds)
    }

    private func purgeCachedContent(authoredBy userId: UUID) {
        let targetUserId = userId
        let postDescriptor = FetchDescriptor<Post>(
            predicate: #Predicate { $0.authorUserId == targetUserId }
        )
        var deletedPostIds = Set<UUID>()
        for post in (try? context.fetch(postDescriptor)) ?? [] {
            deletedPostIds.insert(post.id)
            removePostFromLikeIndex(post.id)
            context.delete(post)
        }
        let commentDescriptor = FetchDescriptor<Comment>(
            predicate: #Predicate { $0.authorUserId == targetUserId }
        )
        for comment in (try? context.fetch(commentDescriptor)) ?? [] {
            context.delete(comment)
        }
        removeCommentsWithoutCachedPosts(deletingPostIds: deletedPostIds)
    }

    private func removeCommentsWithoutCachedPosts(deletingPostIds: Set<UUID>) {
        guard let posts = try? context.fetch(FetchDescriptor<Post>()),
              let comments = try? context.fetch(FetchDescriptor<Comment>())
        else { return }
        let remainingIds = Set(posts.map(\.id)).subtracting(deletingPostIds)
        for comment in comments where !remainingIds.contains(comment.postId) {
            context.delete(comment)
        }
    }
}

// MARK: - Dynamic JSON payload helper for GDPR data export

private enum ExportJSONValue: Codable {
    case string(String)
    case int(Int64)
    case double(Double)
    case bool(Bool)
    case array([ExportJSONValue])
    case object([String: ExportJSONValue])
    case null

    init(from decoder: Decoder) throws {
        if let container = try? decoder.container(keyedBy: DynamicCodingKey.self) {
            var dict: [String: ExportJSONValue] = [:]
            for key in container.allKeys {
                dict[key.stringValue] = try container.decode(ExportJSONValue.self, forKey: key)
            }
            self = .object(dict)
        } else if var container = try? decoder.unkeyedContainer() {
            var items: [ExportJSONValue] = []
            while !container.isAtEnd {
                items.append(try container.decode(ExportJSONValue.self))
            }
            self = .array(items)
        } else {
            let container = try decoder.singleValueContainer()
            if container.decodeNil() {
                self = .null
            } else if let bool = try? container.decode(Bool.self) {
                self = .bool(bool)
            } else if let int = try? container.decode(Int64.self) {
                self = .int(int)
            } else if let double = try? container.decode(Double.self) {
                self = .double(double)
            } else if let string = try? container.decode(String.self) {
                self = .string(string)
            } else {
                throw DecodingError.dataCorruptedError(
                    in: container,
                    debugDescription: "Unsupported JSON value"
                )
            }
        }
    }

    func encode(to encoder: Encoder) throws {
        switch self {
        case .string(let value):
            var container = encoder.singleValueContainer()
            try container.encode(value)
        case .int(let value):
            var container = encoder.singleValueContainer()
            try container.encode(value)
        case .double(let value):
            var container = encoder.singleValueContainer()
            try container.encode(value)
        case .bool(let value):
            var container = encoder.singleValueContainer()
            try container.encode(value)
        case .array(let values):
            var container = encoder.unkeyedContainer()
            for value in values {
                try container.encode(value)
            }
        case .object(let dict):
            var container = encoder.container(keyedBy: DynamicCodingKey.self)
            for (key, value) in dict {
                try container.encode(value, forKey: DynamicCodingKey(stringValue: key))
            }
        case .null:
            var container = encoder.singleValueContainer()
            try container.encodeNil()
        }
    }

    private struct DynamicCodingKey: CodingKey {
        var stringValue: String
        var intValue: Int?

        init(stringValue: String) {
            self.stringValue = stringValue
            self.intValue = nil
        }

        init?(intValue: Int) {
            self.stringValue = String(intValue)
            self.intValue = intValue
        }
    }
}
