enum PetHeroPlayback {
    static func isEligible(
        tabActive: Bool,
        heroVisible: Bool,
        sheetPresented: Bool,
        detailDepth: Int
    ) -> Bool {
        tabActive && heroVisible && !sheetPresented && detailDepth == 0
    }

    static func shouldPlay(
        appeared: Bool,
        eligible: Bool,
        sceneActive: Bool
    ) -> Bool {
        appeared && eligible && sceneActive
    }
}
