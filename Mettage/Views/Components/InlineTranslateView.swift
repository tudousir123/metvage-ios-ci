import SwiftUI

struct InlineTranslateView: View {
    let sourceText: String
    let session: AppSession
    let repo: DataRepository
    var autoExpandForDebug: Bool = false

    @State private var isExpanded: Bool = false
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?
    @State private var cachedTranslations: [AppLanguage: String] = [:]
    @State private var didTriggerDebugAutoExpand: Bool = false

    private var trimmedSource: String {
        sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var currentTranslation: String? {
        cachedTranslations[session.language]
    }

    var body: some View {
        if !trimmedSource.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                Button {
                    handleToggleTap()
                } label: {
                    HStack(spacing: 5) {
                        if isLoading {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(Theme.hero)
                        } else {
                            Image(systemName: "globe")
                                .font(.system(size: 12, weight: .medium))
                        }

                        Text(toggleButtonTitle)
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    .foregroundStyle(Theme.hero)
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isLoading)

                if isExpanded {
                    if let translated = currentTranslation {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 5) {
                                Image(systemName: "globe")
                                    .font(.system(size: 11, weight: .semibold))
                                Text(translatedHeaderTitle)
                                    .font(.system(size: 11.5, weight: .semibold))
                            }
                            .foregroundStyle(Theme.hero)

                            Text(translated)
                                .font(Theme.Typography.body)
                                .foregroundStyle(Theme.inkPrimary)
                                .lineSpacing(4)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, Theme.Spacing.md)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            Theme.surfaceMuted,
                            in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                        )
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    } else if isLoading {
                        HStack(spacing: Theme.Spacing.sm) {
                            ProgressView()
                                .controlSize(.small)
                                .tint(Theme.hero)
                            Text(loadingTitle)
                                .font(Theme.Typography.meta)
                                .foregroundStyle(Theme.inkSecondary)
                        }
                        .padding(.horizontal, Theme.Spacing.md)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            Theme.surfaceMuted,
                            in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                        )
                        .transition(.opacity)
                    } else if errorMessage != nil {
                        Button {
                            Task {
                                await performTranslation(for: session.language)
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 11.5, weight: .semibold))
                                Text(retryErrorTitle)
                                    .font(Theme.Typography.meta)
                                    .lineLimit(1)
                            }
                            .foregroundStyle(Theme.accentHeart)
                            .padding(.vertical, 2)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .transition(.opacity)
                    }
                }
            }
            .task {
                #if DEBUG
                if autoExpandForDebug,
                   !didTriggerDebugAutoExpand,
                   ProcessInfo.processInfo.arguments.contains("-mettageAutoTranslateFirst") {
                    didTriggerDebugAutoExpand = true
                    isExpanded = true
                    if cachedTranslations[session.language] == nil {
                        await performTranslation(for: session.language)
                    }
                }
                #endif
            }
            .onChange(of: session.language) { _, newLanguage in
                guard isExpanded, cachedTranslations[newLanguage] == nil, !isLoading else { return }
                Task {
                    await performTranslation(for: newLanguage)
                }
            }
        }
    }

    // MARK: - Localized Labels

    private var toggleButtonTitle: String {
        if isExpanded {
            return session.t(
                zh: "收起译文",
                en: "Hide translation",
                ja: "翻訳を隠す",
                ko: "번역 숨기기"
            )
        } else {
            return session.t(
                zh: "翻译",
                en: "Translate",
                ja: "翻訳",
                ko: "번역"
            )
        }
    }

    private var translatedHeaderTitle: String {
        let langName = session.language.nativeDisplayName
        return session.t(
            zh: "已翻译为 \(langName)",
            en: "Translated to \(langName)",
            ja: "\(langName)に翻訳済み",
            ko: "\(langName)로 번역됨"
        )
    }

    private var loadingTitle: String {
        session.t(
            zh: "正在翻译...",
            en: "Translating...",
            ja: "翻訳中...",
            ko: "번역 중..."
        )
    }

    private var retryErrorTitle: String {
        session.t(
            zh: "翻译失败，点击重试",
            en: "Translation failed. Tap to retry",
            ja: "翻訳に失敗しました。タップして再試行",
            ko: "번역 실패. 탭하여 재시도"
        )
    }

    // MARK: - Actions

    private func handleToggleTap() {
        if isExpanded {
            withAnimation(.easeInOut(duration: 0.2)) {
                isExpanded = false
                errorMessage = nil
            }
            return
        }

        withAnimation(.easeInOut(duration: 0.2)) {
            isExpanded = true
            errorMessage = nil
        }

        let targetLanguage = session.language
        if cachedTranslations[targetLanguage] == nil {
            Task {
                await performTranslation(for: targetLanguage)
            }
        }
    }

    @MainActor
    private func performTranslation(for targetLanguage: AppLanguage) async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        let cacheKey = InlineTranslateCache.key(
            source: trimmedSource,
            language: targetLanguage.rawValue
        )
        if let cached = await InlineTranslateCache.shared.get(cacheKey) {
            withAnimation(.easeInOut(duration: 0.2)) {
                cachedTranslations[targetLanguage] = cached
                errorMessage = nil
            }
            return
        }
        guard let remote = repo as? RemoteDataRepository else {
            withAnimation(.easeInOut(duration: 0.2)) {
                errorMessage = retryErrorTitle
            }
            return
        }

        do {
            let response = try await remote.translateText(trimmedSource, targetLang: targetLanguage)
            let cleaned = response.translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else {
                withAnimation(.easeInOut(duration: 0.2)) {
                    errorMessage = retryErrorTitle
                }
                return
            }
            await InlineTranslateCache.shared.set(cacheKey, value: cleaned)
            withAnimation(.easeInOut(duration: 0.2)) {
                cachedTranslations[targetLanguage] = cleaned
                errorMessage = nil
            }
        } catch is CancellationError {
            return
        } catch {
            let message = (error as? APIError)?.errorDescription ?? error.localizedDescription
            withAnimation(.easeInOut(duration: 0.2)) {
                errorMessage = message.isEmpty ? retryErrorTitle : message
            }
        }
    }
}
