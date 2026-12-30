import SwiftUI

/// Displays officially verified venue/clinic pet reception rules independently
/// above user reviews, or a restrained unverified notice when not yet verified.
struct SpotVerifiedPolicyCardView: View {
    let spot: PetSpotDto
    let session: AppSession

    var body: some View {
        let presentation = spot.verificationPresentation
        switch presentation {
        case .verified:
            VerifiedPolicyCardContent(
                presentation: presentation,
                session: session
            )
        case .unverified:
            UnverifiedPolicyNoticeView(
                presentation: presentation,
                session: session
            )
        }
    }
}

// MARK: - Verified State Subviews

private struct VerifiedPolicyCardContent: View {
    let presentation: SpotVerificationPresentation
    let session: AppSession

    var body: some View {
        let rows = presentation.detailRows(isChinese: session.isChinese)

        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            VerifiedPolicyHeaderView(
                presentation: presentation,
                session: session
            )

            if !rows.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(rows) { row in
                        VerifiedPolicyDetailRowView(row: row)
                    }
                }
            }

            if let note = presentation.verifiedNote {
                VerifiedPolicyNoteBox(
                    title: session.t("核实补充", "Verified Note"),
                    note: note
                )
            }

            Text(
                session.t(
                    "核实信息来自门店规则录入，与下方宠友实测评价独立展示",
                    "Officially verified venue rules are displayed separately from pet parent reviews below."
                )
            )
            .font(.system(size: 11.5, weight: .regular))
            .foregroundStyle(Theme.inkTertiary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Theme.Spacing.base)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Theme.card,
            in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.hero.opacity(0.24), lineWidth: 1)
        )
        .mettageCardShadow()
    }
}

private struct VerifiedPolicyHeaderView: View {
    let presentation: SpotVerificationPresentation
    let session: AppSession

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 13, weight: .semibold))
                Text(presentation.badgeTitle(isChinese: session.isChinese))
                    .font(Theme.Typography.metaSemibold)
                    .lineLimit(1)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Theme.action, in: Capsule())

            if let metaLine = presentation.verifiedMetaLine(isChinese: session.isChinese) {
                Text(metaLine)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(2)
            }
        }
    }
}

private struct VerifiedPolicyDetailRowView: View {
    let row: SpotVerifiedPolicyDetailRow

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack {
                Circle()
                    .fill(Theme.tint)
                    .frame(width: 26, height: 26)
                Image(systemName: row.icon)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.action)
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(row.label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.inkSecondary)
                Text(row.value)
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct VerifiedPolicyNoteBox: View {
    let title: String
    let note: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.action)
            Text(note)
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.inkPrimary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Theme.tint.opacity(0.6),
            in: RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
        )
    }
}

// MARK: - Unverified State Subview

private struct UnverifiedPolicyNoticeView: View {
    let presentation: SpotVerificationPresentation
    let session: AppSession

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Theme.inkSecondary)
                .padding(.top, 1)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(presentation.badgeTitle(isChinese: session.isChinese))
                    .font(Theme.Typography.label)
                    .foregroundStyle(Theme.inkPrimary)

                Text(presentation.unverifiedNotice(isChinese: session.isChinese))
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.inkSecondary)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Theme.surfaceMuted.opacity(0.9),
            in: RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 1)
        )
    }
}
