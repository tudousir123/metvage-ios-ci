import XCTest
@testable import Mettage

final class InlineTranslateCacheTests: XCTestCase {
    func testKeysDistinguishSourceAndLanguage() {
        XCTAssertEqual(InlineTranslateCache.capacity, 200)
        let first = InlineTranslateCache.key(source: "hello", language: "en")
        XCTAssertNotEqual(first, InlineTranslateCache.key(source: "hello", language: "fr"))
        XCTAssertNotEqual(first, InlineTranslateCache.key(source: "world", language: "en"))
    }

    func testGetAndSetRefreshRecencyAndEvictOldest() async {
        let cache = InlineTranslateCache()
        func key(_ index: Int) -> InlineTranslateCache.Key {
            InlineTranslateCache.key(source: "text-\(index)", language: "en")
        }
        for index in 0..<200 {
            await cache.set(key(index), value: "value-\(index)")
        }
        let touched = await cache.get(key(0))
        XCTAssertEqual(touched, "value-0")
        await cache.set(key(200), value: "new")
        let evicted = await cache.get(key(1))
        XCTAssertNil(evicted)
        let keptZero = await cache.get(key(0))
        XCTAssertEqual(keptZero, "value-0")

        await cache.set(key(2), value: "updated")
        await cache.set(key(201), value: "newer")
        let nextEvicted = await cache.get(key(3))
        XCTAssertNil(nextEvicted)
        let keptTwo = await cache.get(key(2))
        XCTAssertEqual(keptTwo, "updated")
    }
}
