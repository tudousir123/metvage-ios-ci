import Foundation
import SwiftData

@MainActor
enum SeedDataService {
    private static let seedVersionKey = "MettageSeedVersion"
    private static let currentSeedVersion = 2

    static func seedIfNeeded(context: ModelContext) {
        let existingAccounts = (try? context.fetch(FetchDescriptor<UserAccount>())) ?? []
        let storedVersion = UserDefaults.standard.integer(forKey: seedVersionKey)
        if existingAccounts.isEmpty || storedVersion < currentSeedVersion {
            resetAndReseed(context: context)
        }
    }

    static func resetAndReseed(context: ModelContext) {
        try? context.delete(model: LikeRelation.self)
        try? context.delete(model: FollowRelation.self)
        try? context.delete(model: Comment.self)
        try? context.delete(model: Post.self)
        try? context.delete(model: Pet.self)
        try? context.delete(model: UserAccount.self)
        try? context.save()
        populateDemoData(context: context)
        UserDefaults.standard.set(currentSeedVersion, forKey: seedVersionKey)
    }

    private static func populateDemoData(context: ModelContext) {
        let now = Date()
        let cal = Calendar.current

        // Three human accounts (China + Europe cross-border launch scenario)
        let lin = UserAccount(
            displayName: "林小满",
            handle: "@linxiaoman",
            emailOrPhone: "xiaoman@mettage.app",
            regionTag: "Shanghai, CN",
            createdAt: cal.date(byAdding: .day, value: -95, to: now) ?? now
        )
        let clara = UserAccount(
            displayName: "Clara Weber",
            handle: "@clara.berlin",
            emailOrPhone: "clara@mettage.eu",
            regionTag: "Berlin, DE",
            createdAt: cal.date(byAdding: .day, value: -82, to: now) ?? now
        )
        let lucas = UserAccount(
            displayName: "Lucas Martin",
            handle: "@lucas.paris",
            emailOrPhone: "lucas@mettage.eu",
            regionTag: "Paris, FR",
            createdAt: cal.date(byAdding: .day, value: -78, to: now) ?? now
        )
        [lin, clara, lucas].forEach { context.insert($0) }

        // Six pets across three households (with bundled realistic avatar portraits)
        let mochi = Pet(
            ownerId: lin.id,
            nickname: "奶酪 Mochi",
            species: .cat,
            breed: "英短金渐层 · British Shorthair",
            gender: .female,
            birthday: cal.date(byAdding: .month, value: -24, to: now),
            bio: "专业窗台晒太阳选手，最爱鸡肉冻干、三文鱼蛋糕和快递纸箱。",
            avatarColorHex: "#E97D3F",
            avatarPhotoFilename: "avatar_mochi",
            createdAt: cal.date(byAdding: .day, value: -90, to: now) ?? now
        )
        let baozi = Pet(
            ownerId: lin.id,
            nickname: "豆包 Baozi",
            species: .dog,
            breed: "柴犬 · Shiba Inu",
            gender: .male,
            birthday: cal.date(byAdding: .month, value: -30, to: now),
            bio: "每天准点催铲屎官出门散步的元气柴，下雨也要穿小黄雨衣巡街。",
            avatarColorHex: "#5B9A8B",
            avatarPhotoFilename: "avatar_baozi",
            createdAt: cal.date(byAdding: .day, value: -88, to: now) ?? now
        )
        let luna = Pet(
            ownerId: clara.id,
            nickname: "Luna",
            species: .cat,
            breed: "布偶猫 · Ragdoll",
            gender: .female,
            birthday: cal.date(byAdding: .month, value: -16, to: now),
            bio: "Blue-eyed cloud living in Prenzlauer Berg. Certified blanket connoisseur.",
            avatarColorHex: "#7868E6",
            avatarPhotoFilename: "avatar_luna",
            createdAt: cal.date(byAdding: .day, value: -80, to: now) ?? now
        )
        let milo = Pet(
            ownerId: clara.id,
            nickname: "Milo",
            species: .dog,
            breed: "金毛 · Golden Retriever",
            gender: .male,
            birthday: cal.date(byAdding: .month, value: -40, to: now),
            bio: "Will trade high-fives for salmon treats at any sunny café terrace.",
            avatarColorHex: "#C89D54",
            avatarPhotoFilename: "avatar_milo",
            createdAt: cal.date(byAdding: .day, value: -79, to: now) ?? now
        )
        let noodle = Pet(
            ownerId: lucas.id,
            nickname: "Noodle",
            species: .dog,
            breed: "柯基 · Welsh Corgi",
            gender: .male,
            birthday: cal.date(byAdding: .month, value: -14, to: now),
            bio: "Short legs, big coastal dreams. Powered by croissants and sea breeze.",
            avatarColorHex: "#E08E45",
            avatarPhotoFilename: "avatar_noodle",
            createdAt: cal.date(byAdding: .day, value: -76, to: now) ?? now
        )
        let olive = Pet(
            ownerId: lucas.id,
            nickname: "Olive",
            species: .cat,
            breed: "奶牛猫 · Tuxedo Cat",
            gender: .female,
            birthday: cal.date(byAdding: .month, value: -28, to: now),
            bio: "Curator of the top bookshelf in Le Marais. Always dressed in black tie.",
            avatarColorHex: "#4A5568",
            avatarPhotoFilename: "avatar_olive",
            createdAt: cal.date(byAdding: .day, value: -75, to: now) ?? now
        )
        [mochi, baozi, luna, milo, noodle, olive].forEach { context.insert($0) }

        // 12 rich bilingual posts (9 public + 3 private) across multiple months
        // --- This Month (Today / Yesterday / Last Week) ---
        let p1 = Post(
            authorUserId: lin.id,
            authorPetId: mochi.id,
            linkedPetIds: [mochi.id],
            content: "今天的阳光把窗台烘得暖洋洋的，我决定就在这里睡到晚饭时间，谁也别叫我 🐾",
            mediaItems: [.preset("sunny_nap"), .preset("cozy_blanket")],
            visibility: .public,
            locationTag: "上海 · 静安",
            createdAt: cal.date(byAdding: .hour, value: -2, to: now) ?? now
        )
        let p2 = Post(
            authorUserId: lucas.id,
            authorPetId: noodle.id,
            linkedPetIds: [noodle.id],
            content: "First weekend escape to Normandy! Ran full speed along the golden shoreline until my ears turned into airplane wings 🌊",
            mediaItems: [.preset("corgi_beach")],
            visibility: .public,
            locationTag: "Normandy · France",
            createdAt: cal.date(byAdding: .hour, value: -5, to: now) ?? now
        )
        let p3 = Post(
            authorUserId: lin.id,
            authorPetId: baozi.id,
            linkedPetIds: [baozi.id],
            content: "上海降温下小雨啦，穿上我的亮黄色小雨衣出门踩梧桐叶，整条街回头率 100% ☔️",
            mediaItems: [.preset("dog_raincoat")],
            visibility: .public,
            locationTag: "上海 · 武康路",
            createdAt: cal.date(byAdding: .hour, value: -9, to: now) ?? now
        )
        let p4 = Post(
            authorUserId: lucas.id,
            authorPetId: olive.id,
            linkedPetIds: [olive.id, noodle.id],
            content: "Claimed the sunniest shelf above Lucas's art books while Noodle naps downstairs. The afternoon light in Paris hits differently.",
            mediaItems: [.preset("cat_bookshelf")],
            visibility: .public,
            locationTag: "Paris · Le Marais",
            createdAt: cal.date(byAdding: .day, value: -1, to: now) ?? now
        )
        let p5 = Post(
            authorUserId: clara.id,
            authorPetId: milo.id,
            linkedPetIds: [milo.id],
            content: "Sunday morning cappuccino for my human, puppuccino for me! Made two new dog friends on the terrace today.",
            mediaItems: [.preset("cafe_date")],
            visibility: .public,
            locationTag: "Berlin · Mitte",
            createdAt: cal.date(byAdding: .day, value: -3, to: now) ?? now
        )
        let p6 = Post(
            authorUserId: lin.id,
            authorPetId: mochi.id,
            linkedPetIds: [mochi.id],
            content: "【私密成长记录】年度体检完成：体重 4.3kg，牙齿和心脏都很健康，医生夸她超乖！下次驱虫记得在下个月 28 号。",
            mediaItems: [.preset("vet_check")],
            visibility: .private,
            locationTag: "静安宠物医院",
            createdAt: cal.date(byAdding: .day, value: -5, to: now) ?? now
        )

        // --- Last Month ---
        let p7 = Post(
            authorUserId: lin.id,
            authorPetId: mochi.id,
            linkedPetIds: [mochi.id, baozi.id],
            content: "两岁生日快乐！妈妈亲手做了迷你三文鱼生日蛋糕，豆包在旁边流了一地口水 🎂🐟",
            mediaItems: [.preset("birthday_cake"), .preset("treat_time")],
            visibility: .public,
            locationTag: "上海 · 家",
            createdAt: cal.date(byAdding: .day, value: -32, to: now) ?? now
        )
        let p8 = Post(
            authorUserId: clara.id,
            authorPetId: luna.id,
            linkedPetIds: [luna.id],
            content: "Wrapped myself into a winter loaf while the first frost appeared outside. 10/10 cozy rating.",
            mediaItems: [.preset("cozy_blanket")],
            visibility: .public,
            locationTag: "Berlin · Prenzlauer Berg",
            createdAt: cal.date(byAdding: .day, value: -36, to: now) ?? now
        )
        let p9 = Post(
            authorUserId: clara.id,
            authorPetId: milo.id,
            linkedPetIds: [milo.id, luna.id],
            content: "Private note: Switched Milo & Luna to the new grain-free salmon kibble. Both finished their bowls cleanly and coats look extra glossy.",
            mediaItems: [.preset("treat_time")],
            visibility: .private,
            locationTag: "Home · Berlin",
            createdAt: cal.date(byAdding: .day, value: -41, to: now) ?? now
        )

        // --- Two Months Ago ---
        let p10 = Post(
            authorUserId: lin.id,
            authorPetId: baozi.id,
            linkedPetIds: [baozi.id, mochi.id],
            content: "难得和奶酪姐姐和平共处一整个下午！听到零食袋声音的一瞬间我们俩同步回头了。",
            mediaItems: [.preset("treat_time"), .preset("park_walk")],
            visibility: .public,
            locationTag: "上海 · 世纪公园",
            createdAt: cal.date(byAdding: .day, value: -64, to: now) ?? now
        )
        let p11 = Post(
            authorUserId: lin.id,
            authorPetId: baozi.id,
            linkedPetIds: [baozi.id],
            content: "周末草坪冲刺三连拍！微风和太阳都刚刚好，今天交到了两只新朋友。",
            mediaItems: [.preset("park_walk")],
            visibility: .public,
            locationTag: "上海 · 徐汇滨江",
            createdAt: cal.date(byAdding: .day, value: -69, to: now) ?? now
        )
        let p12 = Post(
            authorUserId: lucas.id,
            authorPetId: noodle.id,
            linkedPetIds: [noodle.id, olive.id],
            content: "Private journal: Noodle finished his autumn booster vaccine (11.2 kg) and Olive got her microchip details updated before our winter trip.",
            mediaItems: [.preset("vet_check")],
            visibility: .private,
            locationTag: "Clinique Vétérinaire · Paris",
            createdAt: cal.date(byAdding: .day, value: -74, to: now) ?? now
        )

        [p1, p2, p3, p4, p5, p6, p7, p8, p9, p10, p11, p12].forEach { context.insert($0) }

        // 10 realistic pet-perspective comments
        let comments: [Comment] = [
            Comment(
                postId: p1.id,
                authorUserId: clara.id,
                authorPetId: luna.id,
                content: "That window spot looks 10/10! Sending purrs from Berlin ✨",
                createdAt: cal.date(byAdding: .hour, value: -1, to: now) ?? now
            ),
            Comment(
                postId: p1.id,
                authorUserId: lin.id,
                authorPetId: baozi.id,
                content: "姐，等会儿开罐头我叫你！",
                createdAt: cal.date(byAdding: .minute, value: -35, to: now) ?? now
            ),
            Comment(
                postId: p2.id,
                authorUserId: clara.id,
                authorPetId: milo.id,
                content: "Save a tennis ball for me! Next summer we're doing a Berlin-to-Normandy beach sprint 🏖️",
                createdAt: cal.date(byAdding: .hour, value: -4, to: now) ?? now
            ),
            Comment(
                postId: p2.id,
                authorUserId: lin.id,
                authorPetId: baozi.id,
                content: "大耳朵飞起来啦！好羡慕能去海边跑圈 🐶",
                createdAt: cal.date(byAdding: .hour, value: -3, to: now) ?? now
            ),
            Comment(
                postId: p3.id,
                authorUserId: lucas.id,
                authorPetId: noodle.id,
                content: "Yellow raincoat club! Looking super dapper on those autumn leaves ☔️",
                createdAt: cal.date(byAdding: .hour, value: -7, to: now) ?? now
            ),
            Comment(
                postId: p4.id,
                authorUserId: lin.id,
                authorPetId: mochi.id,
                content: "高处视野最好啦，绿植配书架太高级了！",
                createdAt: cal.date(byAdding: .hour, value: -18, to: now) ?? now
            ),
            Comment(
                postId: p5.id,
                authorUserId: lin.id,
                authorPetId: baozi.id,
                content: "看起来超惬意！下次也想试试狗狗奶昔 ☕️",
                createdAt: cal.date(byAdding: .day, value: -2, to: now) ?? now
            ),
            Comment(
                postId: p7.id,
                authorUserId: lucas.id,
                authorPetId: olive.id,
                content: "Joyeux anniversaire Mochi! That salmon cake looks Michelin-worthy 🎂",
                createdAt: cal.date(byAdding: .day, value: -31, to: now) ?? now
            ),
            Comment(
                postId: p7.id,
                authorUserId: clara.id,
                authorPetId: luna.id,
                content: "Happy 2nd birthday sweet Mochi! Wishing you endless freeze-dried treats 💛",
                createdAt: cal.date(byAdding: .day, value: -31, to: now) ?? now
            ),
            Comment(
                postId: p10.id,
                authorUserId: lucas.id,
                authorPetId: noodle.id,
                content: "Synchronized snack radar — Olive and I do the exact same head tilt!",
                createdAt: cal.date(byAdding: .day, value: -63, to: now) ?? now
            )
        ]
        comments.forEach { context.insert($0) }

        // Cross-border pet follows (China <-> Germany <-> France)
        let follows: [(UUID, UUID)] = [
            (mochi.id, luna.id),
            (mochi.id, milo.id),
            (mochi.id, olive.id),
            (baozi.id, milo.id),
            (baozi.id, noodle.id),
            (luna.id, mochi.id),
            (luna.id, olive.id),
            (milo.id, baozi.id),
            (milo.id, noodle.id),
            (noodle.id, baozi.id),
            (noodle.id, milo.id),
            (olive.id, mochi.id),
            (olive.id, luna.id)
        ]
        for (follower, target) in follows {
            context.insert(FollowRelation(followerPetId: follower, targetPetId: target))
        }

        // Rich pet likes across public posts
        let likes: [(UUID, UUID)] = [
            (p1.id, luna.id), (p1.id, milo.id), (p1.id, olive.id),
            (p2.id, mochi.id), (p2.id, baozi.id), (p2.id, milo.id), (p2.id, luna.id),
            (p3.id, noodle.id), (p3.id, milo.id), (p3.id, olive.id),
            (p4.id, mochi.id), (p4.id, luna.id),
            (p5.id, mochi.id), (p5.id, baozi.id), (p5.id, noodle.id),
            (p7.id, luna.id), (p7.id, milo.id), (p7.id, noodle.id), (p7.id, olive.id),
            (p8.id, mochi.id), (p8.id, olive.id),
            (p10.id, luna.id), (p10.id, noodle.id),
            (p11.id, milo.id), (p11.id, noodle.id)
        ]
        for (postId, likerPetId) in likes {
            context.insert(LikeRelation(postId: postId, likerPetId: likerPetId))
        }

        try? context.save()
    }
}
