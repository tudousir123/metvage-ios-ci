import SwiftUI

struct PetMoodKudosBar: View {
    let petId: UUID
    let session: AppSession
    let repo: DataRepository
    var species: PetSpecies = .dog
    var compact: Bool = false
    var onSendKudo: ((PetMoodKudoKind) -> Void)? = nil

    @State private var summary = PetMoodKudosSummaryDto()
    @State private var sendingKinds: Set<PetMoodKudoKind> = []

    private var taskIdentity: String {
        "\(petId.uuidString)-\(session.currentUserId?.uuidString ?? "guest")"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 0 : 6) {
            if compact {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(PetMoodKudoKind.allCases) { kind in
                            compactKudoPill(for: kind)
                        }
                    }
                    .padding(.vertical, 1)
                }
            } else {
                unifiedInteractionStrip
            }

            if !compact, let echoText = socialEchoText {
                HStack(spacing: 4) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(Theme.inkTertiary)

                    Text(echoText)
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(Theme.inkTertiary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 4)
                .transition(.opacity)
            }
        }
        .task(id: taskIdentity) {
            await loadSummary()
        }
    }

    private var unifiedInteractionStrip: some View {
        let kinds = PetMoodKudoKind.allCases
        return HStack(spacing: 0) {
            ForEach(Array(kinds.enumerated()), id: \.element.id) { index, kind in
                let isSent = summary.mySentKinds.contains(kind.rawValue)
                let count = summary.counts.count(for: kind)
                let isSending = sendingKinds.contains(kind)
                let emoji = displayEmoji(for: kind)
                let label = displayLabel(for: kind)

                Button {
                    handleTap(kind: kind)
                } label: {
                    HStack(spacing: 4) {
                        Text(emoji)
                            .font(.system(size: 12.5))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)

                        Text(label)
                            .font(.system(size: 12.5, weight: isSent ? .semibold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .fixedSize(horizontal: true, vertical: false)

                        if count > 0 {
                            Text("\(count)")
                                .font(.system(size: 11.5, weight: .semibold))
                                .monospacedDigit()
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(isSent ? Theme.action : Theme.inkTertiary)
                        }
                    }
                    .foregroundStyle(isSent ? Theme.action : Theme.inkSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .padding(.horizontal, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(isSent ? Theme.tint.opacity(0.92) : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(ScaleButtonStyle(scale: 0.96))
                .disabled(isSending)
                .accessibilityLabel(
                    count > 0 ? "\(label), \(count)" : label
                )

                if index < kinds.count - 1 {
                    Rectangle()
                        .fill(Theme.hairline)
                        .frame(width: 0.8, height: 14)
                        .padding(.horizontal, 2)
                }
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.canvas)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 0.8)
        )
    }

    @ViewBuilder
    private func compactKudoPill(for kind: PetMoodKudoKind) -> some View {
        let isSent = summary.mySentKinds.contains(kind.rawValue)
        let count = summary.counts.count(for: kind)
        let isSending = sendingKinds.contains(kind)
        let emoji = displayEmoji(for: kind)
        let label = displayLabel(for: kind)

        Button {
            handleTap(kind: kind)
        } label: {
            HStack(spacing: 4) {
                Text(emoji)
                    .font(.system(size: 12))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                Text(label)
                    .font(Theme.Typography.metaSemibold)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                if count > 0 {
                    Text("\(count)")
                        .font(Theme.Typography.metaSemibold)
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(isSent ? Theme.action : Theme.inkTertiary)
                }
            }
            .foregroundStyle(isSent ? Theme.action : Theme.inkSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5.5)
            .background(
                Capsule()
                    .fill(isSent ? Theme.tint : Theme.canvas)
            )
            .overlay(
                Capsule()
                    .stroke(
                        isSent ? Theme.action.opacity(0.22) : Theme.hairline,
                        lineWidth: 0.8
                    )
            )
        }
        .buttonStyle(ScaleButtonStyle(scale: 0.94))
        .disabled(isSending)
        .accessibilityLabel(
            count > 0 ? "\(label), \(count)" : label
        )
    }

    private var socialEchoText: String? {
        let total = max(summary.counts.total, summary.recentSenders.count)
        guard total > 0 || !summary.recentSenders.isEmpty else { return nil }

        var seen = Set<String>()
        let uniqueNames = summary.recentSenders
            .map { $0.nickname.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }

        if !uniqueNames.isEmpty {
            let separator = session.t(zh: "、", en: ", ", ja: "・", ko: ", ")
            let namesText = uniqueNames.prefix(3).joined(separator: separator)
            return session.t(
                zh: "\(namesText) 今日送来 \(total) 次心情互动",
                en: "\(namesText) sent \(total) mood \(total == 1 ? "kudo" : "kudos") today",
                ja: "\(namesText) から今日 \(total) 件のきぶんリアクション",
                ko: "\(namesText)님이 오늘 \(total)번 기분 응원을 보냈어요"
            )
        }

        return session.t(
            zh: "今日收到 \(total) 次心情互动",
            en: "\(total) mood \(total == 1 ? "kudo" : "kudos") today",
            ja: "今日 \(total) 件のきぶんリアクションが届きました",
            ko: "오늘 \(total)번의 기분 응원을 받았어요"
        )
    }

    private func loadSummary() async {
        guard let remote = repo as? RemoteDataRepository else { return }
        if let fetched = try? await remote.fetchPetMoodKudos(petId: petId) {
            withAnimation(.easeOut(duration: 0.2)) {
                summary = fetched
            }
        }
    }

    private func handleTap(kind: PetMoodKudoKind) {
        session.hapticSelectionCount &+= 1
        onSendKudo?(kind)

        guard session.isLoggedIn else {
            session.showLoginSheet = true
            return
        }
        guard !sendingKinds.contains(kind) else { return }

        let wasAlreadySent = summary.mySentKinds.contains(kind.rawValue)
        let previousSummary = summary

        if !wasAlreadySent {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
                summary = optimisticSummary(adding: kind, to: summary)
            }
        }

        let emoji = displayEmoji(for: kind)
        let label = displayLabel(for: kind)

        guard let remote = repo as? RemoteDataRepository else {
            showSuccessToast(emoji: emoji, label: label, wasAlreadySent: wasAlreadySent)
            return
        }

        sendingKinds.insert(kind)
        Task {
            defer { sendingKinds.remove(kind) }
            do {
                let updated = try await remote.sendPetMoodKudo(
                    petId: petId,
                    kind: kind,
                    fromPetId: session.activePetId
                )
                withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                    summary = updated
                }
                showSuccessToast(emoji: emoji, label: label, wasAlreadySent: wasAlreadySent)
            } catch {
                withAnimation(.easeOut(duration: 0.2)) {
                    summary = previousSummary
                }
                session.showToast(
                    icon: "exclamationmark.triangle.fill",
                    text: session.t(
                        zh: "互动发送失败，请稍后重试",
                        en: "Couldn't send kudo. Please try again.",
                        ja: "送信できませんでした。もう一度お試しください",
                        ko: "응원을 보내지 못했어요. 잠시 후 다시 시도해 주세요"
                    ),
                    tint: Theme.accentHeart
                )
            }
        }
    }

    private func optimisticSummary(
        adding kind: PetMoodKudoKind,
        to current: PetMoodKudosSummaryDto
    ) -> PetMoodKudosSummaryDto {
        let nextCounts = PetMoodKudoCountsDto(
            pat: current.counts.pat + (kind == .pat ? 1 : 0),
            treat: current.counts.treat + (kind == .treat ? 1 : 0),
            hug: current.counts.hug + (kind == .hug ? 1 : 0)
        )
        var nextSent = current.mySentKinds
        if !nextSent.contains(kind.rawValue) {
            nextSent.append(kind.rawValue)
        }
        var nextSenders = current.recentSenders
        if let activePet = session.activePet(in: repo) {
            let optimisticSender = PetMoodKudoSenderDto(
                petId: activePet.id,
                nickname: activePet.nickname,
                avatarUrl: activePet.avatarUrl,
                avatarColorHex: activePet.avatarColorHex,
                kind: kind.rawValue,
                createdAt: Date()
            )
            nextSenders.insert(optimisticSender, at: 0)
        }
        return PetMoodKudosSummaryDto(
            dateKey: current.dateKey,
            counts: nextCounts,
            mySentKinds: nextSent,
            recentSenders: nextSenders
        )
    }

    private func displayEmoji(for kind: PetMoodKudoKind) -> String {
        switch kind {
        case .treat:
            return species == .cat ? "🐟" : "🦴"
        case .pat, .hug:
            return kind.emoji
        }
    }

    private func displayLabel(for kind: PetMoodKudoKind) -> String {
        switch kind {
        case .treat:
            switch species {
            case .dog:
                return session.t(
                    zh: "喂骨头",
                    en: "Feed Bone",
                    ja: "骨おやつ",
                    ko: "뼈다귀 간식"
                )
            case .cat:
                return session.t(
                    zh: "喂猫条",
                    en: "Cat Treat",
                    ja: "ちゅ〜る",
                    ko: "츄르 간식"
                )
            }
        case .pat, .hug:
            return kind.label(session: session)
        }
    }

    private func showSuccessToast(emoji: String, label: String, wasAlreadySent: Bool) {
        let message: String
        if wasAlreadySent {
            message = session.t(
                zh: "今天已经送过 \(emoji) \(label) 啦",
                en: "Already sent \(emoji) \(label) today",
                ja: "今日はすでに \(emoji) \(label) を送りました",
                ko: "오늘 이미 \(emoji) \(label) 보냈어요"
            )
        } else {
            message = session.t(
                zh: "已送出 \(emoji) \(label)",
                en: "Sent \(emoji) \(label)",
                ja: "\(emoji) \(label) を送りました",
                ko: "\(emoji) \(label) 보냈어요"
            )
        }
        session.showToast(
            icon: "sparkles",
            text: message,
            tint: Theme.action
        )
    }
}
