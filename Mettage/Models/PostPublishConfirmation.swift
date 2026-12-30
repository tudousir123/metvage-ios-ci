import Foundation

struct PostPublishConfirmation: Identifiable {
    let id: UUID
    let authorPetId: UUID
    let visibilityRawValue: String
    let linkedPetIds: [UUID]
    let authorNickname: String
    let visibilityDisplay: String
    let linkedPetDisplayNames: [String]
    let photoCount: Int

    static func hasValidOwnedPets(
        authorPetId: UUID?,
        linkedPetIds: Set<UUID>,
        ownedPetIds: Set<UUID>
    ) -> Bool {
        guard let authorPetId else { return false }
        let requested = linkedPetIds.union([authorPetId])
        return requested.isSubset(of: ownedPetIds)
    }

    static func make(
        authorPetId: UUID?,
        visibilityRawValue: String,
        linkedPetIds: Set<UUID>,
        authorNickname: String,
        visibilityDisplay: String,
        petNames: [UUID: String],
        ownedPetIds: Set<UUID>? = nil,
        photoCount: Int = 0
    ) -> Self? {
        guard let authorPetId else { return nil }
        if let ownedPetIds,
           !hasValidOwnedPets(
               authorPetId: authorPetId,
               linkedPetIds: linkedPetIds,
               ownedPetIds: ownedPetIds
           ) {
            return nil
        }
        let ids = linkedPetIds.union([authorPetId])
            .sorted { $0.uuidString < $1.uuidString }
        return Self(
            id: UUID(),
            authorPetId: authorPetId,
            visibilityRawValue: visibilityRawValue,
            linkedPetIds: ids,
            authorNickname: authorNickname,
            visibilityDisplay: visibilityDisplay,
            linkedPetDisplayNames: ids.map { petNames[$0] ?? $0.uuidString },
            photoCount: max(0, photoCount)
        )
    }

    func matchesOwnedPets(_ ownedPetIds: Set<UUID>) -> Bool {
        guard ownedPetIds.contains(authorPetId) else { return false }
        return Set(linkedPetIds).isSubset(of: ownedPetIds)
    }

    func matchesForm(
        authorPetId: UUID?,
        visibilityRawValue: String,
        linkedPetIds: Set<UUID>,
        photoCount: Int? = nil
    ) -> Bool {
        guard authorPetId == self.authorPetId,
              visibilityRawValue == self.visibilityRawValue else {
            return false
        }
        if let photoCount, max(0, photoCount) != self.photoCount {
            return false
        }
        return Set(self.linkedPetIds) == linkedPetIds.union([self.authorPetId])
    }

    func matchesPayload(
        authorPetId: UUID,
        visibilityRawValue: String,
        linkedPetIds: [UUID]
    ) -> Bool {
        authorPetId == self.authorPetId
            && visibilityRawValue == self.visibilityRawValue
            && linkedPetIds == self.linkedPetIds
    }

    func confirmationSummary(isChinese: Bool) -> String {
        if isChinese {
            let photoLine = photoCount > 0 ? "\(photoCount) 张照片" : "无照片（纯文字）"
            let petsLine = linkedPetDisplayNames.joined(separator: "、")
            return [
                "发言宠物：\(authorNickname)",
                "可见范围：\(visibilityDisplay)",
                "照片数量：\(photoLine)",
                "同框关联宠物：\(petsLine)",
            ].joined(separator: "\n")
        } else {
            let photoLine: String
            switch photoCount {
            case 0: photoLine = "No photos (text only)"
            case 1: photoLine = "1 photo"
            default: photoLine = "\(photoCount) photos"
            }
            let petsLine = linkedPetDisplayNames.joined(separator: ", ")
            return [
                "Post as: \(authorNickname)",
                "Visibility: \(visibilityDisplay)",
                "Photos: \(photoLine)",
                "Linked pets: \(petsLine)",
            ].joined(separator: "\n")
        }
    }
}
