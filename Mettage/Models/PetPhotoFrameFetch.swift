import Foundation

enum PetPhotoFrameFetch {
    enum Role: Equatable {
        case gridTile
        case detail
    }

    static func imageRole(displayLongestSide: Double) -> Role {
        displayLongestSide <= 240 ? .gridTile : .detail
    }
}
