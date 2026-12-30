import SwiftUI

enum LegalDocumentKind: String, Identifiable {
    case terms
    case privacy

    var id: String { rawValue }

    func navigationTitle(isChinese: Bool) -> String {
        switch self {
        case .terms:
            return isChinese ? "《用户协议》" : "Terms of Service"
        case .privacy:
            return isChinese ? "《隐私政策》" : "Privacy Policy"
        }
    }
}

struct LegalDocumentView: View {
    let kind: LegalDocumentKind
    let isChinese: Bool

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: Theme.Spacing.base) {
                    LegalDocumentHeaderCard(kind: kind, isChinese: isChinese)

                    ForEach(sections) { section in
                        LegalDocumentSectionCard(section: section)
                    }

                    Text(isChinese
                         ? "如有任何疑问或权利行使需求，请联系 Mettage 隐私与合规团队：privacy@mettage.app"
                         : "For questions or data-rights requests, contact the Mettage Privacy & Compliance team at privacy@mettage.app.")
                        .font(Theme.Typography.meta)
                        .foregroundStyle(Theme.inkSecondary)
                        .lineSpacing(4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Theme.Spacing.xs)
                        .padding(.top, Theme.Spacing.xs)
                }
                .padding(.horizontal, Theme.Spacing.base)
                .padding(.top, Theme.Spacing.base)
                .padding(.bottom, Theme.Spacing.xl)
            }
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle(kind.navigationTitle(isChinese: isChinese))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Text(isChinese ? "关闭" : "Close")
                            .font(Theme.Typography.label)
                            .foregroundStyle(Theme.action)
                    }
                    .accessibilityLabel(isChinese ? "关闭法律文档" : "Close legal document")
                }
            }
        }
    }

    private var sections: [LegalDocumentSection] {
        switch kind {
        case .terms:
            return isChinese ? Self.termsSectionsCN : Self.termsSectionsEN
        case .privacy:
            return isChinese ? Self.privacySectionsCN : Self.privacySectionsEN
        }
    }
}

// MARK: - Models & Subviews

private struct LegalDocumentSection: Identifiable {
    let id: String
    let icon: String
    let title: String
    let paragraphs: [String]
}

private struct LegalDocumentHeaderCard: View {
    let kind: LegalDocumentKind
    let isChinese: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(spacing: Theme.Spacing.sm) {
                ZStack {
                    Circle()
                        .fill(Theme.tint)
                        .frame(width: 40, height: 40)
                    Image(systemName: kind == .terms ? "doc.text.fill" : "hand.raised.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.action)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(kind.navigationTitle(isChinese: isChinese))
                        .font(Theme.Typography.title)
                        .foregroundStyle(Theme.inkPrimary)
                    Text(isChinese ? "生效日期：2026 年 12 月 1 日 · Mettage" : "Effective Date: December 1, 2026 · Mettage")
                        .font(Theme.Typography.meta)
                        .foregroundStyle(Theme.inkSecondary)
                }
            }

            Text(summaryText)
                .font(Theme.Typography.body)
                .foregroundStyle(Theme.inkSecondary)
                .lineSpacing(4)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }

    private var summaryText: String {
        switch kind {
        case .terms:
            return isChinese
                ? "欢迎使用 Mettage。本协议说明你在本社区记录宠物成长、分享日常及使用互动服务时享有的权利与需遵守的社区规范。"
                : "Welcome to Mettage. These Terms explain your rights and community responsibilities when documenting pet milestones, sharing moments, and interacting with other pet parents."
        case .privacy:
            return isChinese
                ? "我们深知宠物家庭与居家位置隐私的重要性。本政策清晰说明我们收集哪些信息、默认开启的隐私保护机制，以及你依据中国《个人信息保护法》（PIPL）与欧盟 GDPR 享有的完整权利。"
                : "We take your family and home-location privacy seriously. This Policy explains what data we collect, our default privacy safeguards, and your rights under China PIPL and the EU GDPR."
        }
    }
}

private struct LegalDocumentSectionCard: View {
    let section: LegalDocumentSection

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: section.icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.action)
                    .frame(width: 22)
                Text(section.title)
                    .font(Theme.Typography.title)
                    .foregroundStyle(Theme.inkPrimary)
            }

            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                ForEach(section.paragraphs, id: \.self) { paragraph in
                    Text(paragraph)
                        .font(Theme.Typography.body)
                        .foregroundStyle(Theme.inkSecondary)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .mettageCardShadow()
    }
}

// MARK: - Bilingual Legal Content

private extension LegalDocumentView {
    static let termsSectionsCN: [LegalDocumentSection] = [
        LegalDocumentSection(
            id: "terms-community-cn",
            icon: "pawprint.fill",
            title: "1. 社区准则与宠物友好标准",
            paragraphs: [
                "Mettage 致力于打造温暖、友善、真实的宠物成长与社交空间。你在使用本服务时，应尊重每一位宠主与毛孩子，禁止发布任何虐待动物、危险喂养诱导、虚假医疗误导、仇恨言论、骚扰、色情低俗、违法或垃圾广告内容。",
                "所有公开动态、评论与宠物档案均需符合宠物友好与公序良俗标准。对于危害动物福利或人身安全的内容，平台有权在不事先通知的情况下采取下架、限流或封禁措施。"
            ]
        ),
        LegalDocumentSection(
            id: "terms-ownership-cn",
            icon: "photo.on.rectangle.angled",
            title: "2. 用户内容归属与使用授权",
            paragraphs: [
                "你在 Mettage 发布的照片、文字、宠物档案、成长里程碑及遛宠记录，其知识产权与所有权始终归你本人所有。",
                "为向你提供展示、存储、分发及备份服务，你授予 Mettage 在你选择的可见范围（公开或仅自己可见）内，免费、非独占、可随内容删除或账号注销而终止的必要技术处理与展示许可。你应确保所发布内容不侵犯第三方肖像权、著作权或其他合法权益。"
            ]
        ),
        LegalDocumentSection(
            id: "terms-moderation-cn",
            icon: "shield.lefthalf.filled",
            title: "3. 举报与拉黑违规用户",
            paragraphs: [
                "如你在社区中遇到违规内容或不友善行为，可随时通过动态或评论菜单提交举报，或直接将对方加入黑名单。",
                "拉黑后，对方的内容将立即从你的信息流中隐藏，你也可在“设置与账号 → 黑名单管理”中随时查看或解除拉黑。我们会对举报内容及时核查并依据社区规范处理。"
            ]
        ),
        LegalDocumentSection(
            id: "terms-termination-cn",
            icon: "person.crop.circle.badge.xmark",
            title: "4. 账号终止与永久注销",
            paragraphs: [
                "你可随时在应用内“设置与账号 → 注销账号”发起永久注销。注销确认后，你的登录会话将立即失效，账号与关联数据将按《隐私政策》及法律法规要求停用并清理，且无法恢复。",
                "若账号存在严重违反本协议、危害社区安全或涉嫌违法违规的行为，Mettage 有权暂停或终止提供服务。"
            ]
        )
    ]

    static let termsSectionsEN: [LegalDocumentSection] = [
        LegalDocumentSection(
            id: "terms-community-en",
            icon: "pawprint.fill",
            title: "1. Community Guidelines & Pet-Friendly Standards",
            paragraphs: [
                "Mettage is built to be a warm, respectful, and authentic community for pet parents. You agree not to post content involving animal cruelty or neglect, unsafe care advice, deceptive medical claims, harassment, hate speech, explicit material, spam, or unlawful activity.",
                "All public posts, comments, and pet profiles must remain pet-friendly and safe. We reserve the right to remove violating content or restrict accounts that endanger animal welfare or community safety."
            ]
        ),
        LegalDocumentSection(
            id: "terms-ownership-en",
            icon: "photo.on.rectangle.angled",
            title: "2. User Content Ownership & License",
            paragraphs: [
                "You retain full ownership and intellectual property rights to all photos, captions, pet profiles, growth milestones, and walk logs you publish on Mettage.",
                "Solely to operate, store, display, and deliver the service within the visibility level you choose (Public or Private), you grant Mettage a non-exclusive, royalty-free, revocable technical license that ends when you delete the content or your account. You are responsible for ensuring your uploads do not infringe third-party rights."
            ]
        ),
        LegalDocumentSection(
            id: "terms-moderation-en",
            icon: "shield.lefthalf.filled",
            title: "3. Reporting & Blocking Abusers",
            paragraphs: [
                "If you encounter abusive behavior or policy violations, you can report the content or immediately block the user directly from the post or account menu.",
                "Blocking a user hides their posts from your feeds right away. You can review or unblock accounts anytime in Settings & Account → Blocked Users. Our moderation workflow reviews reports promptly and takes appropriate enforcement action."
            ]
        ),
        LegalDocumentSection(
            id: "terms-termination-en",
            icon: "person.crop.circle.badge.xmark",
            title: "4. Account Termination & Permanent Deletion",
            paragraphs: [
                "You may permanently delete your account at any time inside the app via Settings & Account → Delete Account. Upon confirmation, your active sessions are revoked immediately and your account is permanently deactivated and cannot be restored.",
                "Mettage may suspend or terminate accounts that repeatedly or severely violate these Terms or threaten community safety."
            ]
        )
    ]

    static let privacySectionsCN: [LegalDocumentSection] = [
        LegalDocumentSection(
            id: "privacy-collection-cn",
            icon: "tray.full.fill",
            title: "1. 我们收集的信息",
            paragraphs: [
                "• 账号信息：注册与登录所需的邮箱/手机号、昵称、头像及语言偏好。",
                "• 宠物档案与动态内容：你主动创建的宠物昵称、品种、生日、体重记录、成长动态、照片及评论。",
                "• 可选遛宠轨迹：仅在你主动开启并记录遛宠时，采集本次遛宠的路线坐标、距离与时长；不开启遛宠功能时不采集位置轨迹。"
            ]
        ),
        LegalDocumentSection(
            id: "privacy-exif-cn",
            icon: "camera.metering.spot",
            title: "2. 照片 EXIF GPS 元数据默认自动抹除",
            paragraphs: [
                "为防止照片泄露拍摄地点与家庭住址，Mettage 在照片上传与服务端处理链路中默认自动剥离照片的 EXIF GPS 经纬度等敏感拍摄元数据。",
                "你的原始经纬度信息不会被公开展示或附着在社区分发的图片文件中。"
            ]
        ),
        LegalDocumentSection(
            id: "privacy-private-posts-cn",
            icon: "lock.shield.fill",
            title: "3. 私密动态 Bearer Token 鉴权保护",
            paragraphs: [
                "当你将成长动态设为“仅自己可见（私密）”时，该动态不会出现在任何公开信息流或他人主页中。",
                "对私密动态及其关联资源的访问均受严格的 Bearer Token 身份鉴权控制，仅校验通过的账号本人可读取。"
            ]
        ),
        LegalDocumentSection(
            id: "privacy-walk-trim-cn",
            icon: "map.fill",
            title: "4. 公开遛宠轨迹首尾 300 米居家隐私裁剪",
            paragraphs: [
                "当你选择公开分享遛宠轨迹时，系统默认自动裁剪路线起点与终点各约 300 米的轨迹片段，模糊你的出发地与返回地（如住宅小区或常驻地址）。",
                "完整原始轨迹仅归你本人记录查看，不向其他社区成员暴露你的精确居家位置。"
            ]
        ),
        LegalDocumentSection(
            id: "privacy-gdpr-export-cn",
            icon: "arrow.down.doc.fill",
            title: "5. 个人数据导出（GDPR 第 20 条）",
            paragraphs: [
                "你享有数据可携带权。登录状态下，你可随时在“设置与账号 → 隐私与合规 → 导出我的数据（GDPR）”中一键调用 GET /users/me/export 接口，导出结构化 JSON 格式的个人账号、宠物档案、动态与遛宠数据副本，并通过系统分享面板保存至本地文件或传输。"
            ]
        ),
        LegalDocumentSection(
            id: "privacy-delete-cn",
            icon: "trash.fill",
            title: "6. 应用内永久注销账号",
            paragraphs: [
                "你可随时在应用内“设置与账号 → 注销账号”发起永久删除请求（调用 DELETE /users/me）。经过双重确认后，系统将立即吊销你的访问令牌与刷新会话，并按合规周期永久清理或匿名化你的个人数据，除法律法规要求留存的最小合规记录外不再保留。"
            ]
        ),
        LegalDocumentSection(
            id: "privacy-rights-cn",
            icon: "globe.asia.australia.fill",
            title: "7. 中国 PIPL 与欧盟 GDPR 权利及联系我们",
            paragraphs: [
                "依据《中华人民共和国个人信息保护法》（PIPL）及欧盟《通用数据保护条例》（GDPR），你享有对个人信息的知情权、查阅与复制权、更正补充权、撤回同意权、限制或拒绝处理权、数据可携带权及删除权。",
                "如你对本政策有任何疑问、投诉或希望行使上述法定权利，请发送邮件至 privacy@mettage.app，我们将在 15 个工作日（GDPR 适用情形不超过 30 日）内核验身份并予以回复。"
            ]
        )
    ]

    static let privacySectionsEN: [LegalDocumentSection] = [
        LegalDocumentSection(
            id: "privacy-collection-en",
            icon: "tray.full.fill",
            title: "1. Data We Collect",
            paragraphs: [
                "• Account Data: Email/phone credentials, display name, handle, avatar, and language preference.",
                "• Pet Profiles & Posts: Pet names, species, breeds, birthdays, weight logs, photos, captions, and comments you choose to create.",
                "• Optional Walk Routes: GPS route coordinates, distance, and duration collected strictly while you actively record a walk. Location routes are never collected when walk recording is off."
            ]
        ),
        LegalDocumentSection(
            id: "privacy-exif-en",
            icon: "camera.metering.spot",
            title: "2. Automatic Photo EXIF GPS Stripping by Default",
            paragraphs: [
                "To protect your home and daily locations, Mettage automatically strips EXIF GPS coordinates and sensitive location metadata from uploaded photos by default.",
                "Exact capture coordinates are never exposed or embedded in images distributed across the community."
            ]
        ),
        LegalDocumentSection(
            id: "privacy-private-posts-en",
            icon: "lock.shield.fill",
            title: "3. Private Post Bearer-Token Access Control",
            paragraphs: [
                "Moments marked as Private are excluded from all public feeds, search results, and other users' profiles.",
                "Access to private posts is enforced via authenticated Bearer-token authorization so only the verified account owner can retrieve them."
            ]
        ),
        LegalDocumentSection(
            id: "privacy-walk-trim-en",
            icon: "map.fill",
            title: "4. Public Walk 300m Start/End Home-Privacy Trimming",
            paragraphs: [
                "When you share a walk route publicly, Mettage automatically trims approximately 300 meters from both the start and end of the route to shield your home address and frequent departure points.",
                "Unredacted route endpoints remain private to you and are never shown to other community members."
            ]
        ),
        LegalDocumentSection(
            id: "privacy-gdpr-export-en",
            icon: "arrow.down.doc.fill",
            title: "5. GDPR Article 20 Personal Data Export",
            paragraphs: [
                "You have the right to data portability. While signed in, you can export a machine-readable JSON archive of your account, pet profiles, posts, and walk records directly in Settings & Account → Privacy & Compliance → Export My Data (GDPR), powered by GET /users/me/export, and save or share it via the iOS share sheet."
            ]
        ),
        LegalDocumentSection(
            id: "privacy-delete-en",
            icon: "trash.fill",
            title: "6. In-App Permanent Account Deletion",
            paragraphs: [
                "You can permanently delete your account anytime inside the app via Settings & Account → Delete Account (powered by DELETE /users/me). After two-step confirmation, your sessions are revoked immediately and your personal data is permanently removed or anonymized except where retention is strictly required by law."
            ]
        ),
        LegalDocumentSection(
            id: "privacy-rights-en",
            icon: "globe.europe.africa.fill",
            title: "7. Your Rights Under China PIPL & EU GDPR",
            paragraphs: [
                "Under China's Personal Information Protection Law (PIPL) and the EU General Data Protection Regulation (GDPR), you have the right to access, rectify, port, restrict, object to processing, withdraw consent, and erase your personal data.",
                "To exercise your rights or reach our Data Protection contact, email privacy@mettage.app. We respond within 15 business days (and within 30 days for GDPR requests)."
            ]
        )
    ]
}

#Preview("Terms CN") {
    LegalDocumentView(kind: .terms, isChinese: true)
}

#Preview("Privacy EN") {
    LegalDocumentView(kind: .privacy, isChinese: false)
}
