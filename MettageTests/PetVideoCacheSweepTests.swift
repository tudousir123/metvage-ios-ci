import Foundation
import XCTest
@testable import Mettage

final class PetVideoCacheSweepTests: XCTestCase {
    private func entry(_ name: String, _ megabytes: Int64, _ age: TimeInterval)
        -> PetVideoCacheSweep.Entry {
        .init(name: name, bytes: megabytes * 1024 * 1024,
              accessDate: Date(timeIntervalSince1970: age))
    }

    func testOrphansAndOtherNamesAreIgnored() {
        XCTAssertTrue(PetVideoCacheSweep.isOrphan(name: "v2_x.tmp.mov"))
        XCTAssertTrue(PetVideoCacheSweep.isOrphan(name: "v1_old.mov"))
        XCTAssertFalse(PetVideoCacheSweep.isOrphan(name: "v2_new.mov"))
        XCTAssertEqual(PetVideoCacheSweep.evictionNames(entries: [
            entry("v1_old.mov", 100, 0), entry("v2_x.tmp.mov", 100, 0),
            entry("other.mov", 100, 0), entry("v2_new.mov", 1, 1)
        ], maxBytes: 0, maxFiles: 0), ["v2_new.mov"])
    }

    func testOldestEvictedUntilByteAndFileCapsHold() {
        let files = [
            entry("v2_old.mov", 70, 1), entry("v2_middle.mov", 70, 2),
            entry("v2_new.mov", 70, 3)
        ]
        XCTAssertEqual(PetVideoCacheSweep.evictionNames(entries: files),
                       ["v2_old.mov"])
        XCTAssertEqual(PetVideoCacheSweep.evictionNames(entries: files,
                       maxBytes: 300 * 1024 * 1024, maxFiles: 2),
                       ["v2_old.mov"])
        XCTAssertEqual(PetVideoCacheSweep.evictionNames(entries: files,
                       maxBytes: 300 * 1024 * 1024, maxFiles: 3), [])
    }

    func testTieBreaksByName() {
        XCTAssertEqual(PetVideoCacheSweep.evictionNames(entries: [
            entry("v2_b.mov", 1, 1), entry("v2_a.mov", 1, 1)
        ], maxFiles: 1), ["v2_a.mov"])
    }

    func testKeepingNameIsNeverEvicted() {
        XCTAssertEqual(PetVideoCacheSweep.evictionNames(entries: [
            entry("v2_old.mov", 70, 1), entry("v2_new.mov", 160, 2)
        ], keeping: "v2_new.mov"), ["v2_old.mov"])
        XCTAssertEqual(PetVideoCacheSweep.evictionNames(entries: [
            entry("v2_huge.mov", 160, 1)
        ], keeping: "v2_huge.mov"), [])
    }
}
