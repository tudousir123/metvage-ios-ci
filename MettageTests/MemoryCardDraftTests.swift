import Foundation
import XCTest
@testable import Mettage

final class MemoryCardDraftTests: XCTestCase {
    func testTitleClampingBoundaryAt40Characters() {
        let exact40 = String(repeating: "豆", count: 40)
        let over40 = exact40 + "多余字符"

        var draft = MemoryCardDraft(
            petName: "豆包",
            title: over40,
            note: "今天散步很开心"
        )

        XCTAssertEqual(draft.title.count, 40)
        XCTAssertEqual(draft.title, exact40)
        XCTAssertEqual(draft.remainingTitleCharacters, 0)

        // Newlines in title collapse to spaces and still clamp at 40 characters
        let multiline = "第一行\n第二行" + String(repeating: "a", count: 50)
        draft.updateTitle(multiline)
        XCTAssertFalse(draft.title.contains("\n"))
        XCTAssertEqual(draft.title.count, MemoryCardDraft.maxTitleLength)

        draft.updateTitle("今日散步打卡")
        XCTAssertEqual(draft.title, "今日散步打卡")
        XCTAssertEqual(draft.remainingTitleCharacters, 34)
    }

    func testNoteClampingBoundaryAt240Characters() {
        let exact240 = String(repeating: "暖", count: 240)
        let over240 = exact240 + "超出部分不会保留"

        var draft = MemoryCardDraft(
            petName: "豆包",
            title: "记录毛孩子今日心情",
            note: over240
        )

        XCTAssertEqual(draft.note.count, 240)
        XCTAssertEqual(draft.note, exact240)
        XCTAssertEqual(draft.remainingNoteCharacters, 0)

        let shortNote = "在公园晒了二十分钟太阳"
        draft.updateNote(shortNote)
        XCTAssertEqual(draft.note, shortNote)
        XCTAssertEqual(draft.remainingNoteCharacters, 240 - shortNote.count)
    }

    func testDefaultVisibilityIsPrivateAndNeverAutoPublishes() {
        var privateDraft = MemoryCardDraft(
            petName: "豆包",
            title: "今天记录了心情"
        )

        XCTAssertEqual(privateDraft.originalVisibility, .private)
        XCTAssertEqual(privateDraft.visibility, .private)
        XCTAssertFalse(privateDraft.allowsAutoPublish)
        XCTAssertTrue(privateDraft.requiresExplicitManualShare)
        XCTAssertTrue(privateDraft.preservesOriginalVisibility)

        // Editing title, note, and style must never upgrade private visibility to public
        privateDraft.updateTitle("修改后的私密标题")
        privateDraft.updateNote("只留给自己看的心得")
        privateDraft.selectStyle(.oliveClassic)

        XCTAssertEqual(privateDraft.visibility, .private)
        XCTAssertFalse(privateDraft.allowsAutoPublish)
        XCTAssertTrue(privateDraft.preservesOriginalVisibility)

        // Preserving an already-public source visibility still never enables auto-publishing
        let publicOriginDraft = MemoryCardDraft(
            petName: "糯米",
            title: "公园出游记录",
            originalVisibility: .public,
            style: .softMist
        )
        XCTAssertEqual(publicOriginDraft.originalVisibility, .public)
        XCTAssertEqual(publicOriginDraft.visibility, .public)
        XCTAssertFalse(publicOriginDraft.allowsAutoPublish)
        XCTAssertTrue(publicOriginDraft.requiresExplicitManualShare)
        XCTAssertTrue(publicOriginDraft.preservesOriginalVisibility)
    }

    func testExportEligibilityRequiresNonEmptyTitle() {
        var draft = MemoryCardDraft(
            petName: "豆包",
            title: "   ",
            note: "只有正文没有标题"
        )
        XCTAssertEqual(draft.exportEligibility, .emptyTitle)
        XCTAssertFalse(draft.exportEligibility.isEligible)

        draft.updateTitle("补上标题")
        XCTAssertEqual(draft.exportEligibility, .ready)
        XCTAssertTrue(draft.exportEligibility.isEligible)

        draft.updateTitle("   \n  ")
        XCTAssertEqual(draft.exportEligibility, .emptyTitle)
        XCTAssertFalse(draft.exportEligibility.isEligible)
    }

    func testDraftEditDetectionAndReset() {
        var draft = MemoryCardDraft(
            petName: "豆包",
            title: "记录毛孩子今日心情",
            note: "乖乖吃完晚饭",
            style: .warmCream
        )
        XCTAssertFalse(draft.hasUnsavedEdits)

        draft.updateTitle("改一下标题")
        XCTAssertTrue(draft.hasUnsavedEdits)

        draft.updateTitle("记录毛孩子今日心情")
        XCTAssertFalse(draft.hasUnsavedEdits)

        draft.updateNote("补充一条散步细节")
        XCTAssertTrue(draft.hasUnsavedEdits)

        draft.selectStyle(.oliveClassic)
        XCTAssertTrue(draft.hasUnsavedEdits)

        draft.resetEdits()
        XCTAssertFalse(draft.hasUnsavedEdits)
        XCTAssertEqual(draft.title, "记录毛孩子今日心情")
        XCTAssertEqual(draft.note, "乖乖吃完晚饭")
        XCTAssertEqual(draft.style, .warmCream)
    }

    func testPhotoReferenceNormalizationAndVisibilityInit() {
        let blankPhotoDraft = MemoryCardDraft(
            petName: "  豆包  ",
            title: "今日小事",
            photoReference: "   "
        )
        XCTAssertEqual(blankPhotoDraft.petName, "豆包")
        XCTAssertNil(blankPhotoDraft.photoReference)

        let withPhotoDraft = MemoryCardDraft(
            petName: "豆包",
            title: "今日小事",
            photoReference: "  pet_avatar.jpg  "
        )
        XCTAssertEqual(withPhotoDraft.photoReference, "pet_avatar.jpg")

        XCTAssertEqual(MemoryCardVisibility(rawVisibility: nil), .private)
        XCTAssertEqual(MemoryCardVisibility(rawVisibility: "private"), .private)
        XCTAssertEqual(MemoryCardVisibility(rawVisibility: "unknown"), .private)
        XCTAssertEqual(MemoryCardVisibility(rawVisibility: "PUBLIC"), .public)

        XCTAssertEqual(MemoryCardStyle.allCases.count, 3)
        XCTAssertEqual(MemoryCardStyle.warmCream.displayName(isChinese: true), "奶油暖纸")
        XCTAssertEqual(MemoryCardStyle.oliveClassic.displayName(isChinese: true), "橄榄经典")
        XCTAssertEqual(MemoryCardStyle.softMist.displayName(isChinese: true), "柔雾相纸")
    }
}
