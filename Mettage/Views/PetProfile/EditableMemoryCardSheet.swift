import SwiftUI
import Photos
import Nuke
import UIKit

// MARK: - Editable Memory Card Sheet (Local Save / Manual Share Only)

struct EditableMemoryCardSheet: View {
    let session: AppSession
    let pet: Pet?

    @State private var draft: MemoryCardDraft
    @State private var loadedPhoto: UIImage? = nil
    @State private var isExporting: Bool = false
    @State private var shareImage: UIImage? = nil
    @State private var showShareSheet: Bool = false
    @State private var titleInput: String
    @State private var noteInput: String

    @Environment(\.dismiss) private var dismiss

    init(session: AppSession, pet: Pet?, initialDraft: MemoryCardDraft) {
        self.session = session
        self.pet = pet
        _draft = State(initialValue: initialDraft)
        _titleInput = State(initialValue: initialDraft.title)
        _noteInput = State(initialValue: initialDraft.note)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.base) {
                    previewSection
                    stylePickerSection
                    editorSection
                    privacyNoticeSection
                    actionButtonsSection
                }
                .padding(.horizontal, Theme.Spacing.base)
                .padding(.vertical, Theme.Spacing.md)
            }
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle(
                session.t(
                    zh: "编辑记忆卡",
                    en: "Edit Memory Card",
                    ja: "思い出カード編集",
                    ko: "추억 카드 편집"
                )
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(
                        session.t(zh: "关闭", en: "Close", ja: "閉じる", ko: "닫기")
                    ) {
                        dismiss()
                    }
                    .foregroundStyle(Theme.inkSecondary)
                }

                if draft.hasUnsavedEdits {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(
                            session.t(zh: "还原", en: "Reset", ja: "戻す", ko: "초기화")
                        ) {
                            resetDraft()
                        }
                        .font(Theme.Typography.metaSemibold)
                        .foregroundStyle(Theme.action)
                    }
                }
            }
        }
        .environment(\.colorScheme, .light)
        .preferredColorScheme(.light)
        .task(id: draft.photoReference) {
            await loadPreviewPhotoIfNeeded()
        }
        .sheet(isPresented: $showShareSheet) {
            if let shareImage {
                MemoryCardShareSheet(items: [shareImage])
            }
        }
    }

    // MARK: - Subviews

    private var previewSection: some View {
        MemoryCardCanvasView(
            draft: draft,
            pet: pet,
            photo: loadedPhoto,
            language: session.language,
            dateLabel: draft.date.dotYMD()
        )
        .mettageCardShadow()
    }

    private var stylePickerSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text(
                session.t(
                    zh: "卡片纸张风格",
                    en: "Card Style",
                    ja: "カードスタイル",
                    ko: "카드 스타일"
                )
            )
            .font(Theme.Typography.label)
            .foregroundStyle(Theme.inkPrimary)

            MemoryCardStylePickerRow(
                selectedStyle: draft.style,
                language: session.language,
                onSelect: { style in
                    session.hapticSelectionCount &+= 1
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        draft.selectStyle(style)
                    }
                }
            )
        }
    }

    private var editorSection: some View {
        MemoryCardEditorForm(
            titleInput: $titleInput,
            noteInput: $noteInput,
            draft: draft,
            session: session,
            onTitleChanged: { newValue in
                draft.updateTitle(newValue)
                if titleInput != draft.title {
                    titleInput = draft.title
                }
            },
            onNoteChanged: { newValue in
                draft.updateNote(newValue)
                if noteInput != draft.note {
                    noteInput = draft.note
                }
            }
        )
    }

    private var privacyNoticeSection: some View {
        MemoryCardPrivacyNotice(
            visibility: draft.visibility,
            session: session
        )
    }

    private var actionButtonsSection: some View {
        MemoryCardActionBar(
            canExport: draft.exportEligibility.isEligible && !isExporting,
            isExporting: isExporting,
            session: session,
            onSaveToPhotos: {
                Task {
                    await saveToPhotos()
                }
            },
            onManualShare: {
                openManualShareSheet()
            }
        )
        .padding(.bottom, Theme.Spacing.md)
    }

    // MARK: - Actions

    private func resetDraft() {
        session.hapticSelectionCount &+= 1
        draft.resetEdits()
        titleInput = draft.title
        noteInput = draft.note
    }

    @MainActor
    private func renderExportImage() -> UIImage? {
        let exportView = MemoryCardCanvasView(
            draft: draft,
            pet: pet,
            photo: loadedPhoto,
            language: session.language,
            dateLabel: draft.date.dotYMD()
        )
        .frame(width: 360)
        .padding(18)
        .background(Theme.canvas)
        .environment(\.colorScheme, .light)

        let renderer = ImageRenderer(content: exportView)
        renderer.scale = 3.0
        return renderer.uiImage
    }

    private func saveToPhotos() async {
        guard draft.exportEligibility.isEligible, !isExporting else { return }
        isExporting = true
        defer { isExporting = false }

        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            session.showToast(
                icon: "photo.badge.exclamationmark",
                text: session.t(
                    zh: "请在系统设置中允许访问相册以保存记忆卡",
                    en: "Allow Photo Library access in Settings to save",
                    ja: "保存するには設定で写真へのアクセスを許可してください",
                    ko: "저장하려면 설정에서 사진 접근을 허용해주세요"
                ),
                tint: Theme.accentHeart
            )
            return
        }

        guard let image = renderExportImage() else {
            session.showToast(
                icon: "exclamationmark.triangle.fill",
                text: session.t(
                    zh: "记忆卡渲染失败，请重试",
                    en: "Could not render memory card",
                    ja: "カードの書き出しに失敗しました",
                    ko: "카드 렌더링에 실패했습니다"
                ),
                tint: Theme.accentHeart
            )
            return
        }

        do {
            try await MemoryCardPhotoSaver.save(image)
            session.hapticSuccessCount &+= 1
            session.showToast(
                icon: "checkmark.circle.fill",
                text: session.t(
                    zh: "已保存到本地相册（未公开发布）",
                    en: "Saved to Photos (kept private)",
                    ja: "写真に保存しました（公開されません）",
                    ko: "사진에 저장되었습니다 (비공개 유지)"
                ),
                tint: Theme.action
            )
        } catch {
            session.showToast(
                icon: "exclamationmark.triangle.fill",
                text: session.t(
                    zh: "保存失败：\(error.localizedDescription)",
                    en: "Save failed: \(error.localizedDescription)",
                    ja: "保存に失敗しました：\(error.localizedDescription)",
                    ko: "저장 실패: \(error.localizedDescription)"
                ),
                tint: Theme.accentHeart
            )
        }
    }

    private func openManualShareSheet() {
        guard draft.exportEligibility.isEligible, !isExporting else { return }
        session.hapticSelectionCount &+= 1
        guard let image = renderExportImage() else {
            session.showToast(
                icon: "exclamationmark.triangle.fill",
                text: session.t(
                    zh: "记忆卡渲染失败，请重试",
                    en: "Could not render memory card",
                    ja: "カードの書き出しに失敗しました",
                    ko: "카드 렌더링에 실패했습니다"
                ),
                tint: Theme.accentHeart
            )
            return
        }
        shareImage = image
        showShareSheet = true
    }

    private func loadPreviewPhotoIfNeeded() async {
        guard let ref = draft.photoReference, !ref.isEmpty else {
            loadedPhoto = nil
            return
        }

        if let bundled = UIImage(named: ref) {
            loadedPhoto = bundled
            return
        }

        if let url = URL(string: ref),
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            let resolved = MediaURLResolver.resolve(ref)?.absoluteString ?? ref
            if let request = MettageImageRequestBuilder.request(for: resolved, role: .detail),
               let image = try? await ImagePipeline.shared.image(for: request) {
                loadedPhoto = image
                return
            }
        }

        if let request = MettageImageRequestBuilder.request(for: ref, role: .detail),
           let image = try? await ImagePipeline.shared.image(for: request) {
            loadedPhoto = image
            return
        }

        let localImage = await Task.detached(priority: .userInitiated) {
            MediaStorage.loadImage(filename: ref)
        }.value
        loadedPhoto = localImage
    }
}

// MARK: - Style Palette Helper

private struct MemoryCardPalette {
    let backgroundTop: Color
    let backgroundBottom: Color
    let primaryInk: Color
    let secondaryInk: Color
    let chipFill: Color
    let chipInk: Color
    let border: Color
    let swatch: Color

    static func resolve(_ style: MemoryCardStyle) -> MemoryCardPalette {
        switch style {
        case .warmCream:
            return MemoryCardPalette(
                backgroundTop: Color(hex: "#FFFCF6"),
                backgroundBottom: Color(hex: "#F4EFE2"),
                primaryInk: Color(hex: "#273024"),
                secondaryInk: Color(hex: "#626954"),
                chipFill: Color(hex: "#E8EAD6"),
                chipInk: Color(hex: "#506332"),
                border: Color(hex: "#65734E").opacity(0.18),
                swatch: Color(hex: "#F4EFE2")
            )
        case .oliveClassic:
            return MemoryCardPalette(
                backgroundTop: Color(hex: "#62714C"),
                backgroundBottom: Color(hex: "#4B5D33"),
                primaryInk: Color.white,
                secondaryInk: Color(hex: "#E8EAD6"),
                chipFill: Color.white.opacity(0.16),
                chipInk: Color.white,
                border: Color.white.opacity(0.22),
                swatch: Color(hex: "#5A6B42")
            )
        case .softMist:
            return MemoryCardPalette(
                backgroundTop: Color(hex: "#F3F5EE"),
                backgroundBottom: Color(hex: "#E6EADB"),
                primaryInk: Color(hex: "#273024"),
                secondaryInk: Color(hex: "#5D6650"),
                chipFill: Color.white.opacity(0.76),
                chipInk: Color(hex: "#506332"),
                border: Color(hex: "#65734E").opacity(0.16),
                swatch: Color(hex: "#E6EADB")
            )
        }
    }
}

// MARK: - Live & Exportable Memory Card Canvas

private struct MemoryCardCanvasView: View {
    let draft: MemoryCardDraft
    let pet: Pet?
    let photo: UIImage?
    let language: AppLanguage
    let dateLabel: String

    private var palette: MemoryCardPalette {
        MemoryCardPalette.resolve(draft.style)
    }

    private var displayPetName: String {
        if !draft.petName.isEmpty {
            return draft.petName
        }
        if let nickname = pet?.nickname, !nickname.isEmpty {
            return nickname
        }
        return language.isChinese ? "毛孩子" : "My Pet"
    }

    private var displayTitle: String {
        if !draft.trimmedTitle.isEmpty {
            return draft.trimmedTitle
        }
        return language.isChinese ? "写下这一刻的标题" : "Add a title for this moment"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            cardHeaderRow
            if let photo {
                photoBanner(photo)
            }
            cardTextBody
            cardFooterRow
        }
        .padding(20)
        .background(
            LinearGradient(
                colors: [palette.backgroundTop, palette.backgroundBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(palette.border, lineWidth: 1)
        )
    }

    private var cardHeaderRow: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: pet?.species.symbolName ?? "pawprint.fill")
                    .font(.system(size: 12, weight: .semibold))
                Text(displayPetName)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(palette.chipInk)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(palette.chipFill, in: Capsule())

            Spacer(minLength: 6)

            Text(dateLabel)
                .font(.system(size: 12.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(palette.secondaryInk)
        }
    }

    private func photoBanner(_ image: UIImage) -> some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFill()
            .frame(maxWidth: .infinity)
            .frame(height: 156)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(draft.style == .softMist ? 0.85 : 0.25), lineWidth: draft.style == .softMist ? 3 : 1)
            )
    }

    private var cardTextBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(displayTitle)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(palette.primaryInk)
                .opacity(draft.trimmedTitle.isEmpty ? 0.45 : 1.0)
                .fixedSize(horizontal: false, vertical: true)

            if !draft.trimmedNote.isEmpty {
                Text(draft.trimmedNote)
                    .font(.system(size: 14.5, weight: .regular))
                    .lineSpacing(4)
                    .foregroundStyle(palette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var cardFooterRow: some View {
        HStack(spacing: 6) {
            Image(systemName: "leaf.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(palette.secondaryInk.opacity(0.85))
            Text(language.isChinese ? "Metvage · 每日小事记忆卡" : "Metvage · Daily Memory Card")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(palette.secondaryInk.opacity(0.85))

            Spacer(minLength: 4)

            if draft.visibility == .private {
                HStack(spacing: 3) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10, weight: .semibold))
                    Text(language.isChinese ? "仅自己可见" : "Private")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(palette.secondaryInk.opacity(0.85))
            }
        }
        .padding(.top, 4)
    }
}

// MARK: - Style Picker Subview

private struct MemoryCardStylePickerRow: View {
    let selectedStyle: MemoryCardStyle
    let language: AppLanguage
    let onSelect: (MemoryCardStyle) -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            ForEach(MemoryCardStyle.allCases) { style in
                stylePill(style)
            }
        }
    }

    private func stylePill(_ style: MemoryCardStyle) -> some View {
        let isSelected = style == selectedStyle
        let palette = MemoryCardPalette.resolve(style)
        let label = style.displayName(zh: language.isChinese, langCode: language.apiTargetCode)

        return Button {
            onSelect(style)
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(palette.swatch)
                    .frame(width: 14, height: 14)
                    .overlay(
                        Circle()
                            .stroke(Theme.hero.opacity(0.35), lineWidth: 1)
                    )
                Text(label)
                    .font(Theme.Typography.metaSemibold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(isSelected ? .white : Theme.inkPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .padding(.horizontal, 8)
            .background(
                isSelected ? Theme.action : Theme.pillUnselected,
                in: Capsule()
            )
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.96))
    }
}

// MARK: - Editor Form Subview

private struct MemoryCardEditorForm: View {
    @Binding var titleInput: String
    @Binding var noteInput: String
    let draft: MemoryCardDraft
    let session: AppSession
    let onTitleChanged: (String) -> Void
    let onNoteChanged: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            titleFieldSection
            noteFieldSection
        }
    }

    private var titleFieldSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(
                    session.t(zh: "记忆卡标题", en: "Card Title", ja: "タイトル", ko: "카드 제목")
                )
                .font(Theme.Typography.label)
                .foregroundStyle(Theme.inkPrimary)

                Spacer()

                Text("\(draft.title.count)/\(MemoryCardDraft.maxTitleLength)")
                    .font(Theme.Typography.meta)
                    .monospacedDigit()
                    .foregroundStyle(Theme.inkSecondary)
            }

            TextField(
                session.t(
                    zh: "给今天的小事起个标题",
                    en: "Give today's moment a title",
                    ja: "今日のちいさな出来事にタイトルを",
                    ko: "오늘의 순간에 제목을 붙여보세요"
                ),
                text: $titleInput
            )
            .font(Theme.Typography.body)
            .foregroundStyle(Theme.inkPrimary)
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Theme.hairline, lineWidth: 1)
            )
            .onChange(of: titleInput) { _, newValue in
                onTitleChanged(newValue)
            }
        }
    }

    private var noteFieldSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(
                    session.t(zh: "此刻心得（可选）", en: "Reflection Note (Optional)", ja: "ひとことメモ（任意）", ko: "한 줄 기록 (선택)")
                )
                .font(Theme.Typography.label)
                .foregroundStyle(Theme.inkPrimary)

                Spacer()

                Text("\(draft.note.count)/\(MemoryCardDraft.maxNoteLength)")
                    .font(Theme.Typography.meta)
                    .monospacedDigit()
                    .foregroundStyle(Theme.inkSecondary)
            }

            ZStack(alignment: .topLeading) {
                TextEditor(text: $noteInput)
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.inkPrimary)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 92, maxHeight: 132)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .onChange(of: noteInput) { _, newValue in
                        onNoteChanged(newValue)
                    }

                if noteInput.isEmpty {
                    Text(
                        session.t(
                            zh: "记下毛孩子今天可爱的小细节，只留给自己慢慢回看…",
                            en: "Jot down a sweet detail to look back on later...",
                            ja: "今日のちいさな出来事をそっと残しておこう…",
                            ko: "오늘의 귀여운 순간을 나만의 기록으로 남겨보세요..."
                        )
                    )
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.inkTertiary)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 16)
                    .allowsHitTesting(false)
                }
            }
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Theme.hairline, lineWidth: 1)
            )
        }
    }
}

// MARK: - Privacy Notice Subview

private struct MemoryCardPrivacyNotice: View {
    let visibility: MemoryCardVisibility
    let session: AppSession

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.hero)
                .padding(.top, 1)

            Text(
                session.t(
                    zh: "仅保存在本地相册 / 手动分享，不会自动公开到社区，原有可见范围（\(visibility == .private ? "仅自己可见" : "原记录可见范围")）保持不变。",
                    en: "Saved locally to Photos or shared manually only — never auto-published. Original visibility (\(visibility == .private ? "Private" : "Original")) stays unchanged.",
                    ja: "ローカル写真に保存または手動シェア専用です。自動で公開されることはなく、元の公開範囲はそのまま保たれます。",
                    ko: "로컬 사진 저장 또는 직접 공유 전용이며 자동으로 공개되지 않습니다. 기존 공개 범위는 그대로 유지됩니다."
                )
            )
            .font(Theme.Typography.meta)
            .foregroundStyle(Theme.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tint.opacity(0.65), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// MARK: - Action Bar Subview

private struct MemoryCardActionBar: View {
    let canExport: Bool
    let isExporting: Bool
    let session: AppSession
    let onSaveToPhotos: () -> Void
    let onManualShare: () -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Button(action: onManualShare) {
                HStack(spacing: 6) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 14, weight: .semibold))
                    Text(
                        session.t(zh: "手动分享", en: "Share", ja: "手動シェア", ko: "직접 공유")
                    )
                    .font(Theme.Typography.label)
                }
                .foregroundStyle(Theme.action)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(Theme.tint, in: Capsule())
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.97))
            .disabled(!canExport)
            .opacity(canExport ? 1 : 0.5)

            Button(action: onSaveToPhotos) {
                HStack(spacing: 6) {
                    if isExporting {
                        ProgressView()
                            .tint(.white)
                            .scaleEffect(0.85)
                    } else {
                        Image(systemName: "arrow.down.to.line")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    Text(
                        session.t(zh: "保存到相册", en: "Save Image", ja: "写真に保存", ko: "사진에 저장")
                    )
                    .font(Theme.Typography.label)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(Theme.action, in: Capsule())
            }
            .buttonStyle(ScaleButtonStyle(scale: 0.97))
            .disabled(!canExport)
            .opacity(canExport ? 1 : 0.5)
        }
    }
}

// MARK: - Local Photo Saver & Manual Share Sheet

private final class MemoryCardPhotoSaver: NSObject {
    private var continuation: CheckedContinuation<Void, Error>?
    private var retainedSelf: MemoryCardPhotoSaver?

    static func save(_ image: UIImage) async throws {
        let saver = MemoryCardPhotoSaver()
        try await saver.performSave(image)
    }

    private func performSave(_ image: UIImage) async throws {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            self.retainedSelf = self
            UIImageWriteToSavedPhotosAlbum(
                image,
                self,
                #selector(handleSaveCompletion(_:didFinishSavingWithError:contextInfo:)),
                nil
            )
        }
    }

    @objc private func handleSaveCompletion(
        _ image: UIImage,
        didFinishSavingWithError error: Error?,
        contextInfo: UnsafeRawPointer?
    ) {
        if let error {
            continuation?.resume(throwing: error)
        } else {
            continuation?.resume(returning: ())
        }
        continuation = nil
        retainedSelf = nil
    }
}

private struct MemoryCardShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
