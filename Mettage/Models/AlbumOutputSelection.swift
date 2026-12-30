// Foundation-only selection gate.
import Foundation

public struct AlbumOutputSelection: Equatable {
    public let petId: UUID
    public let periodModeRaw: String
    public let activePeriodId: String
    public let pageIndex: Int
    public let entryIds: [String] // Ordered; never deduplicate photo entries.
    public let excludedPostIds: Set<UUID>
    public let generation: UInt

    public init(petId: UUID, periodModeRaw: String, activePeriodId: String,
                pageIndex: Int, entryIds: [String],
                excludedPostIds: Set<UUID>, generation: UInt) {
        self.petId = petId
        self.periodModeRaw = periodModeRaw
        self.activePeriodId = activePeriodId
        self.pageIndex = pageIndex
        self.entryIds = entryIds
        self.excludedPostIds = excludedPostIds
        self.generation = generation
    }

    public func withGeneration(_ generation: UInt) -> Self {
        Self(petId: petId, periodModeRaw: periodModeRaw,
             activePeriodId: activePeriodId, pageIndex: pageIndex,
             entryIds: entryIds, excludedPostIds: excludedPostIds,
             generation: generation)
    }

    public func sameSelection(as other: Self) -> Bool {
        petId == other.petId && periodModeRaw == other.periodModeRaw &&
        activePeriodId == other.activePeriodId && pageIndex == other.pageIndex &&
        entryIds == other.entryIds && excludedPostIds == other.excludedPostIds
    }

    public static func shouldFinish(started: Self, now: Self?) -> Bool {
        guard let now, !started.entryIds.isEmpty, !now.entryIds.isEmpty else {
            return false // No current page is not an exportable selection.
        }
        return started == now
    }
}
