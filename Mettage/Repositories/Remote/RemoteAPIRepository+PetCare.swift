import Foundation

// MARK: - Pre-Dispatch Session & Account Guard

/// Pure guard verified BEFORE issuing any private pet-care or weight network request.
/// Prevents cross-account or stale-session reads/writes when an account switch, logout,
/// or session rotation happens between tap/load scheduling and actual dispatch.
enum PetCareRequestGuard {
    static func canProceed(
        expectedAccountId: UUID?,
        currentAccountId: UUID?,
        expectedSessionGen: UInt64?,
        currentSessionGen: UInt64,
        expectedPetId: UUID? = nil,
        currentPetId: UUID? = nil
    ) -> Bool {
        if let expectedAccountId {
            guard let currentAccountId, currentAccountId == expectedAccountId else {
                return false
            }
        }
        if let expectedSessionGen {
            guard currentSessionGen == expectedSessionGen else {
                return false
            }
        }
        if let expectedPetId {
            guard let currentPetId, currentPetId == expectedPetId else {
                return false
            }
        }
        return true
    }

    static func ensureCanProceed(
        expectedAccountId: UUID?,
        currentAccountId: UUID?,
        expectedSessionGen: UInt64?,
        currentSessionGen: UInt64,
        expectedPetId: UUID? = nil,
        currentPetId: UUID? = nil
    ) throws {
        guard canProceed(
            expectedAccountId: expectedAccountId,
            currentAccountId: currentAccountId,
            expectedSessionGen: expectedSessionGen,
            currentSessionGen: currentSessionGen,
            expectedPetId: expectedPetId,
            currentPetId: currentPetId
        ) else {
            throw CancellationError()
        }
    }

    static func executeGuarded<T>(
        expectedAccountId: UUID?,
        expectedSessionGen: UInt64?,
        accountIdProvider: () -> UUID?,
        sessionGenProvider: () -> UInt64,
        expectedPetId: UUID? = nil,
        petIdProvider: (() -> UUID?)? = nil,
        operation: () async throws -> T
    ) async throws -> T {
        try ensureCanProceed(
            expectedAccountId: expectedAccountId,
            currentAccountId: accountIdProvider(),
            expectedSessionGen: expectedSessionGen,
            currentSessionGen: sessionGenProvider(),
            expectedPetId: expectedPetId,
            currentPetId: petIdProvider?()
        )
        return try await operation()
    }
}

// MARK: - RemoteAPIRepository + Pet Care Log & Weight Curve

extension RemoteAPIRepository {
    private func verifyPetCareRequestGuard(
        petId: UUID,
        expectedAccountId: UUID?,
        expectedSessionGen: UInt64?,
        liveScopeBox: PetCareLiveScopeBox?
    ) throws {
        if let liveScopeBox {
            guard liveScopeBox.accountId != nil else {
                throw CancellationError()
            }
            try PetCareRequestGuard.ensureCanProceed(
                expectedAccountId: expectedAccountId,
                currentAccountId: liveScopeBox.accountId,
                expectedSessionGen: expectedSessionGen,
                currentSessionGen: api.sessionGeneration,
                expectedPetId: petId,
                currentPetId: liveScopeBox.petId
            )
        }
        try PetCareRequestGuard.ensureCanProceed(
            expectedAccountId: expectedAccountId,
            currentAccountId: session?.currentUserId,
            expectedSessionGen: expectedSessionGen,
            currentSessionGen: api.sessionGeneration
        )
    }

    // MARK: Care Records

    /// `GET /api/v1/pets/:petId/care-records`
    func fetchPetCareRecords(
        petId: UUID,
        category: PetCareCategoryFilter = .all,
        limit: Int = 20,
        cursor: String? = nil,
        expectedAccountId: UUID? = nil,
        expectedSessionGen: UInt64? = nil,
        liveScopeBox: PetCareLiveScopeBox? = nil
    ) async throws -> PetCareRecordsResponseDto {
        try verifyPetCareRequestGuard(
            petId: petId,
            expectedAccountId: expectedAccountId,
            expectedSessionGen: expectedSessionGen,
            liveScopeBox: liveScopeBox
        )

        let clampedLimit = min(max(limit, 1), 50)
        var query: [String: String] = [
            "category": category.rawValue,
            "limit": "\(clampedLimit)",
        ]
        if let trimmedCursor = cursor?.trimmingCharacters(in: .whitespacesAndNewlines),
           !trimmedCursor.isEmpty {
            query["cursor"] = trimmedCursor
        }

        let path = "pets/\(petId.uuidString.lowercased())/care-records"
        return try await api.send(
            .get(path, query: query, requiresAuth: true),
            as: PetCareRecordsResponseDto.self
        )
    }

    /// `POST /api/v1/pets/:petId/care-records`
    func createPetCareRecord(
        petId: UUID,
        request: CreatePetCareRecordRequestDto,
        expectedAccountId: UUID? = nil,
        expectedSessionGen: UInt64? = nil,
        liveScopeBox: PetCareLiveScopeBox? = nil
    ) async throws -> PetCareRecordDto {
        try verifyPetCareRequestGuard(
            petId: petId,
            expectedAccountId: expectedAccountId,
            expectedSessionGen: expectedSessionGen,
            liveScopeBox: liveScopeBox
        )

        let path = "pets/\(petId.uuidString.lowercased())/care-records"
        return try await api.send(
            .json(.post, path, body: request, requiresAuth: true),
            as: PetCareRecordDto.self
        )
    }

    /// `PATCH /api/v1/pets/:petId/care-records/:recordId`
    func updatePetCareRecord(
        petId: UUID,
        recordId: UUID,
        request: UpdatePetCareRecordRequestDto,
        expectedAccountId: UUID? = nil,
        expectedSessionGen: UInt64? = nil,
        liveScopeBox: PetCareLiveScopeBox? = nil
    ) async throws -> PetCareRecordDto {
        try verifyPetCareRequestGuard(
            petId: petId,
            expectedAccountId: expectedAccountId,
            expectedSessionGen: expectedSessionGen,
            liveScopeBox: liveScopeBox
        )

        let path = "pets/\(petId.uuidString.lowercased())/care-records/\(recordId.uuidString.lowercased())"
        return try await api.send(
            .json(.patch, path, body: request, requiresAuth: true),
            as: PetCareRecordDto.self
        )
    }

    /// `DELETE /api/v1/pets/:petId/care-records/:recordId`
    func deletePetCareRecord(
        petId: UUID,
        recordId: UUID,
        expectedAccountId: UUID? = nil,
        expectedSessionGen: UInt64? = nil,
        liveScopeBox: PetCareLiveScopeBox? = nil
    ) async throws -> DeletePetCareRecordResponseDto {
        try verifyPetCareRequestGuard(
            petId: petId,
            expectedAccountId: expectedAccountId,
            expectedSessionGen: expectedSessionGen,
            liveScopeBox: liveScopeBox
        )

        let path = "pets/\(petId.uuidString.lowercased())/care-records/\(recordId.uuidString.lowercased())"
        return try await api.send(
            .send(.delete, path, requiresAuth: true),
            as: DeletePetCareRecordResponseDto.self
        )
    }

    // MARK: Weight Records

    /// `GET /api/v1/pets/:petId/weights`
    func fetchPetWeightRecords(
        petId: UUID,
        limit: Int = 30,
        cursor: String? = nil,
        expectedAccountId: UUID? = nil,
        expectedSessionGen: UInt64? = nil,
        liveScopeBox: PetCareLiveScopeBox? = nil
    ) async throws -> PetWeightRecordsResponseDto {
        try verifyPetCareRequestGuard(
            petId: petId,
            expectedAccountId: expectedAccountId,
            expectedSessionGen: expectedSessionGen,
            liveScopeBox: liveScopeBox
        )

        let clampedLimit = min(max(limit, 1), 100)
        var query: [String: String] = [
            "limit": "\(clampedLimit)",
        ]
        if let trimmedCursor = cursor?.trimmingCharacters(in: .whitespacesAndNewlines),
           !trimmedCursor.isEmpty {
            query["cursor"] = trimmedCursor
        }

        let path = "pets/\(petId.uuidString.lowercased())/weights"
        return try await api.send(
            .get(path, query: query, requiresAuth: true),
            as: PetWeightRecordsResponseDto.self
        )
    }

    /// `POST /api/v1/pets/:petId/weights`
    func createPetWeightRecord(
        petId: UUID,
        request: CreatePetWeightRecordRequestDto,
        expectedAccountId: UUID? = nil,
        expectedSessionGen: UInt64? = nil,
        liveScopeBox: PetCareLiveScopeBox? = nil
    ) async throws -> PetWeightRecordDto {
        try verifyPetCareRequestGuard(
            petId: petId,
            expectedAccountId: expectedAccountId,
            expectedSessionGen: expectedSessionGen,
            liveScopeBox: liveScopeBox
        )

        let path = "pets/\(petId.uuidString.lowercased())/weights"
        return try await api.send(
            .json(.post, path, body: request, requiresAuth: true),
            as: PetWeightRecordDto.self
        )
    }

    /// `DELETE /api/v1/pets/:petId/weights/:recordId`
    func deletePetWeightRecord(
        petId: UUID,
        recordId: UUID,
        expectedAccountId: UUID? = nil,
        expectedSessionGen: UInt64? = nil,
        liveScopeBox: PetCareLiveScopeBox? = nil
    ) async throws -> DeletePetWeightRecordResponseDto {
        try verifyPetCareRequestGuard(
            petId: petId,
            expectedAccountId: expectedAccountId,
            expectedSessionGen: expectedSessionGen,
            liveScopeBox: liveScopeBox
        )

        let path = "pets/\(petId.uuidString.lowercased())/weights/\(recordId.uuidString.lowercased())"
        return try await api.send(
            .send(.delete, path, requiresAuth: true),
            as: DeletePetWeightRecordResponseDto.self
        )
    }
}
