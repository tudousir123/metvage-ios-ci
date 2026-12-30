import SwiftUI

enum PetSpecies: String, Codable, CaseIterable, Identifiable {
    case cat
    case dog

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .cat: return "cat.fill"
        case .dog: return "dog.fill"
        }
    }

    func displayName(isChinese: Bool) -> String {
        switch self {
        case .cat: return isChinese ? "猫咪" : "Cat"
        case .dog: return isChinese ? "狗狗" : "Dog"
        }
    }
}

enum PetGender: String, Codable, CaseIterable, Identifiable {
    case unspecified
    case male
    case female

    var id: String { rawValue }

    func displayName(isChinese: Bool) -> String {
        switch self {
        case .unspecified: return isChinese ? "保密" : "Unspecified"
        case .male: return isChinese ? "弟弟" : "Boy"
        case .female: return isChinese ? "妹妹" : "Girl"
        }
    }

    var badgeText: String? {
        switch self {
        case .unspecified: return nil
        case .male: return "♂"
        case .female: return "♀"
        }
    }
}

enum PostVisibility: String, Codable, CaseIterable, Identifiable {
    case `public`
    case `private`

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .public: return "globe.asia.australia.fill"
        case .private: return "lock.fill"
        }
    }

    func displayName(isChinese: Bool) -> String {
        switch self {
        case .public: return isChinese ? "公开动态" : "Public"
        case .private: return isChinese ? "仅自己可见" : "Private"
        }
    }

    func shortLabel(isChinese: Bool) -> String {
        switch self {
        case .public: return isChinese ? "公开" : "Public"
        case .private: return isChinese ? "私密" : "Private"
        }
    }
}

enum AppLanguage: String, Codable, CaseIterable, Identifiable {
    case zhHans = "zh-Hans"
    case en = "en"
    case ja = "ja"
    case ko = "ko"

    var id: String { rawValue }

    var isChinese: Bool {
        self == .zhHans
    }

    var apiTargetCode: String {
        switch self {
        case .zhHans: return "zh"
        case .en: return "en"
        case .ja: return "ja"
        case .ko: return "ko"
        }
    }

    var nativeDisplayName: String {
        switch self {
        case .zhHans: return "简体中文"
        case .en: return "English"
        case .ja: return "日本語"
        case .ko: return "한국어"
        }
    }

    var flagEmoji: String {
        switch self {
        case .zhHans: return "🇨🇳"
        case .en: return "🇺🇸"
        case .ja: return "🇯🇵"
        case .ko: return "🇰🇷"
        }
    }

    var displayName: String {
        nativeDisplayName
    }

    static func fromCode(_ raw: String) -> AppLanguage? {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "zh", "zh-hans", "zh-cn":
            return .zhHans
        case "en", "en-us", "en-gb":
            return .en
        case "ja", "ja-jp":
            return .ja
        case "ko", "ko-kr":
            return .ko
        default:
            return nil
        }
    }
}

struct PostMediaItem: Codable, Hashable, Identifiable {
    enum Kind: String, Codable, Hashable {
        case preset
        case localFile
        case remoteURL
    }

    var id: String
    var kind: Kind
    /// `.preset`: preset scene key; `.localFile`: filename in Documents/MettageMedia; `.remoteURL`: OSS / CDN URL string.
    var value: String
    /// OSS object key for `.remoteURL` items (used for server-side bookkeeping).
    var key: String?
    var width: Int?
    var height: Int?

    static func preset(_ key: String) -> PostMediaItem {
        PostMediaItem(id: UUID().uuidString, kind: .preset, value: key)
    }

    static func localFile(_ filename: String) -> PostMediaItem {
        PostMediaItem(id: UUID().uuidString, kind: .localFile, value: filename)
    }

    static func remoteURL(_ urlString: String, key: String? = nil, width: Int? = nil, height: Int? = nil) -> PostMediaItem {
        PostMediaItem(id: key ?? UUID().uuidString, kind: .remoteURL, value: urlString, key: key, width: width, height: height)
    }
}

struct PresetPhotoTheme: Identifiable, Hashable {
    let id: String
    let titleZh: String
    let titleEn: String
    let subtitleZh: String
    let subtitleEn: String
    let symbol: String
    let gradientHex: [String]

    static let all: [PresetPhotoTheme] = [
        PresetPhotoTheme(
            id: "sunny_nap",
            titleZh: "午后窗台打盹",
            titleEn: "Sunny Window Nap",
            subtitleZh: "阳光刚刚好",
            subtitleEn: "Warm afternoon light",
            symbol: "sun.max.fill",
            gradientHex: ["#F7C59F", "#E88D67"]
        ),
        PresetPhotoTheme(
            id: "park_walk",
            titleZh: "公园草坪撒欢",
            titleEn: "Park Lawn Sprint",
            subtitleZh: "今天跑了三圈",
            subtitleEn: "Three laps of pure joy",
            symbol: "leaf.fill",
            gradientHex: ["#A8D5BA", "#5B9A8B"]
        ),
        PresetPhotoTheme(
            id: "treat_time",
            titleZh: "零食开饭时刻",
            titleEn: "Snack O'Clock",
            subtitleZh: "冻干真香",
            subtitleEn: "Freeze-dried perfection",
            symbol: "fish.fill",
            gradientHex: ["#F9D976", "#F39F86"]
        ),
        PresetPhotoTheme(
            id: "cozy_blanket",
            titleZh: "毛毯窝成一团",
            titleEn: "Blanket Burrito",
            subtitleZh: "冬日限定小团子",
            subtitleEn: "Cozy winter loaf",
            symbol: "moon.stars.fill",
            gradientHex: ["#B8B5FF", "#7868E6"]
        ),
        PresetPhotoTheme(
            id: "cafe_date",
            titleZh: "宠物友好咖啡馆",
            titleEn: "Pet-Friendly Café",
            subtitleZh: "欧洲街角慢时光",
            subtitleEn: "Slow morning on the terrace",
            symbol: "cup.and.saucer.fill",
            gradientHex: ["#D7B19D", "#A67B5B"]
        ),
        PresetPhotoTheme(
            id: "vet_check",
            titleZh: "体检一切健康",
            titleEn: "Healthy Checkup",
            subtitleZh: "勇敢小宝贝",
            subtitleEn: "Brave little champion",
            symbol: "heart.text.square.fill",
            gradientHex: ["#A0CED9", "#5C9EAD"]
        ),
        PresetPhotoTheme(
            id: "corgi_beach",
            titleZh: "海边沙滩奔跑",
            titleEn: "Sunny Beach Run",
            subtitleZh: "海风吹起大耳朵",
            subtitleEn: "Golden sand & ocean breeze",
            symbol: "water.waves",
            gradientHex: ["#F7D794", "#63CDDA"]
        ),
        PresetPhotoTheme(
            id: "cat_bookshelf",
            titleZh: "书架午后巡逻",
            titleEn: "Bookshelf Perch",
            subtitleZh: "书香与绿植之间",
            subtitleEn: "Sunbeams & art books",
            symbol: "books.vertical.fill",
            gradientHex: ["#C9ADA7", "#6D597A"]
        ),
        PresetPhotoTheme(
            id: "dog_raincoat",
            titleZh: "雨天小黄雨衣",
            titleEn: "Rainy Day Stroll",
            subtitleZh: "下雨也要出门玩",
            subtitleEn: "Yellow raincoat vibes",
            symbol: "cloud.rain.fill",
            gradientHex: ["#F6D55C", "#3CAEA3"]
        ),
        PresetPhotoTheme(
            id: "birthday_cake",
            titleZh: "三文鱼生日蛋糕",
            titleEn: "Birthday Salmon Cake",
            subtitleZh: "许个吃不完的愿望",
            subtitleEn: "Make a tasty wish",
            symbol: "birthday.cake.fill",
            gradientHex: ["#F4A261", "#E76F51"]
        )
    ]

    static func find(_ id: String) -> PresetPhotoTheme {
        all.first(where: { $0.id == id }) ?? all[0]
    }
}
