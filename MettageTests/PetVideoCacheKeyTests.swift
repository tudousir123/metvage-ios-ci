import Foundation
import XCTest
@testable import Mettage

final class PetVideoCacheKeyTests: XCTestCase {
    func testResignedOSSURLsShareFilenameAndSortBusinessItems() throws {
        let first = try XCTUnwrap(URL(string:
            "https://sample.oss-cn-hangzhou.aliyuncs.com/pet/idle.mov?" +
            "OSSAccessKeyId=demo&Expires=100&Signature=old&z=2&a=1"
        ))
        let second = try XCTUnwrap(URL(string:
            "https://sample.oss-cn-hangzhou.aliyuncs.com/pet/idle.mov?" +
            "a=1&Signature=new&Expires=200&OSSAccessKeyId=other&z=2"
        ))
        XCTAssertEqual(PetVideoCacheKey.normalizedString(for: first),
            "https://sample.oss-cn-hangzhou.aliyuncs.com/pet/idle.mov?a=1&z=2")
        XCTAssertEqual(PetVideoCacheKey.filename(for: first),
                       PetVideoCacheKey.filename(for: second))
        XCTAssertTrue(PetVideoCacheKey.filename(for: first).hasPrefix("v2_"))
        XCTAssertTrue(PetVideoCacheKey.filename(for: first).hasSuffix(".mov"))
    }

    func testGenericCDNSignaturesRemainDistinctAndUnchanged() throws {
        let first = try XCTUnwrap(URL(string:
            "https://cdn.example.test/pet/idle.mov?signature=one&expires=100"
        ))
        let second = try XCTUnwrap(URL(string:
            "https://cdn.example.test/pet/idle.mov?signature=two&expires=200"
        ))
        XCTAssertEqual(PetVideoCacheKey.normalizedString(for: first),
                       first.absoluteString)
        XCTAssertNotEqual(PetVideoCacheKey.filename(for: first),
                          PetVideoCacheKey.filename(for: second))
    }

    func testOSSV4ResignedURLsShareFilename() throws {
        let first = try XCTUnwrap(URL(string:
            "https://sample.oss-cn-hangzhou.aliyuncs.com/pet/idle.mov?" +
            "x-oss-signature=aaaa&x-oss-credential=credA&x-oss-date=20261207T010000Z" +
            "&x-oss-expires=600&x-oss-signature-version=OSS4-HMAC-SHA256" +
            "&x-oss-security-token=tokA&x-oss-additional-headers=host&x-oss-signature-nonce=n1"
        ))
        let second = try XCTUnwrap(URL(string:
            "https://sample.oss-cn-hangzhou.aliyuncs.com/pet/idle.mov?" +
            "x-oss-signature=bbbb&x-oss-credential=credB&x-oss-date=20261207T020000Z" +
            "&x-oss-expires=900&x-oss-signature-version=OSS4-HMAC-SHA256" +
            "&x-oss-security-token=tokB&x-oss-additional-headers=host&x-oss-signature-nonce=n2"
        ))
        XCTAssertEqual(
            PetVideoCacheKey.normalizedString(for: first),
            "https://sample.oss-cn-hangzhou.aliyuncs.com/pet/idle.mov"
        )
        XCTAssertEqual(
            PetVideoCacheKey.filename(for: first),
            PetVideoCacheKey.filename(for: second)
        )
    }

    func testCustomDomainOSSAccessKeyIsStripped() throws {
        let url = try XCTUnwrap(URL(string:
            "https://media.example.test/pet/idle.mov?OSSAccessKeyId=demo&Expires=100&Signature=old&variant=orig"
        ))
        XCTAssertEqual(
            PetVideoCacheKey.normalizedString(for: url),
            "https://media.example.test/pet/idle.mov?variant=orig"
        )
    }

    func testGenericCDNWithProcessQueryKeepsSignaturesDistinct() throws {
        let first = try XCTUnwrap(URL(string:
            "https://cdn.example.test/pet/idle.mov?x-oss-process=foo&signature=one&expires=100"
        ))
        let second = try XCTUnwrap(URL(string:
            "https://cdn.example.test/pet/idle.mov?x-oss-process=foo&signature=two&expires=200"
        ))
        XCTAssertEqual(PetVideoCacheKey.normalizedString(for: first), first.absoluteString)
        XCTAssertNotEqual(
            PetVideoCacheKey.filename(for: first),
            PetVideoCacheKey.filename(for: second)
        )
    }
}
