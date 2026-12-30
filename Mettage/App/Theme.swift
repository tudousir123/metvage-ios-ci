import SwiftUI
import UIKit

enum Theme {
    // MARK: - Approved Olive Green & Warm Cream Palette (2026-12-01 Design System)

    /// Signature muted olive green for hero headers and editorial accents (#65734E)
    static let hero = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.310, green: 0.365, blue: 0.243, alpha: 1.0) // #4F5D3E
            : UIColor(red: 0.396, green: 0.451, blue: 0.306, alpha: 1.0) // #65734E
    })

    /// Deep olive green primary action CTA (#506332) paired with white text
    static let action = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.455, green: 0.569, blue: 0.322, alpha: 1.0) // #749152
            : UIColor(red: 0.314, green: 0.388, blue: 0.196, alpha: 1.0) // #506332
    })
    static let accent = action
    static let accentDeep = Color(hex: "#3E4E26")

    /// Pale olive tint for chips, companion cards, and subtle highlights (#E8EAD6)
    static let tint = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.200, green: 0.227, blue: 0.173, alpha: 1.0) // #333A2C
            : UIColor(red: 0.910, green: 0.918, blue: 0.839, alpha: 1.0) // #E8EAD6
    })
    static let accentSoft = tint

    /// Warm muted coral for heart / destructive feedback
    static let accentHeart = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.918, green: 0.431, blue: 0.392, alpha: 1.0) // #EA6E64
            : UIColor(red: 0.824, green: 0.345, blue: 0.306, alpha: 1.0) // #D2584E
    })

    /// Olive-moss for private journal indicators
    static let accentPrivate = hero
    static let sage = hero
    static let sageSoft = tint

    /// Warm honey gold for subtle sparkle particles
    static let honey = Color(hex: "#D4A34A")

    /// Warm cream page canvas (#FAF7EF)
    static let canvas = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.086, green: 0.094, blue: 0.078, alpha: 1.0) // #161814
            : UIColor(red: 0.980, green: 0.969, blue: 0.937, alpha: 1.0) // #FAF7EF
    })
    static let warmBackground = canvas

    /// Elevated warm ivory card surface (#FFFCF6)
    static let card = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.129, green: 0.141, blue: 0.118, alpha: 1.0) // #21241E
            : UIColor(red: 1.000, green: 0.988, blue: 0.965, alpha: 1.0) // #FFFCF6
    })
    static let surface = card
    static let cardBackground = card

    /// Soft cream-linen muted fill for inputs and secondary surfaces (#EFECE2)
    static let surfaceMuted = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.173, green: 0.188, blue: 0.157, alpha: 1.0) // #2C3028
            : UIColor(red: 0.937, green: 0.925, blue: 0.886, alpha: 1.0) // #EFECE2
    })

    /// Warm pale olive-beige fill for unselected segment & filter pills (#EAE7DC)
    static let pillUnselected = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.184, green: 0.200, blue: 0.165, alpha: 1.0) // #2F332A
            : UIColor(red: 0.918, green: 0.906, blue: 0.863, alpha: 1.0) // #EAE7DC
    })

    /// Soft-glow layered olive hero background (#5F6E49 -> #697852 -> #596844 with warm radial glow #718058)
    static var heroBackground: some View {
        HeroOliveBackgroundView()
    }

    /// Deep forest charcoal primary text (#273024)
    static let inkPrimary = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.953, green: 0.945, blue: 0.914, alpha: 1.0) // #F3F1E9
            : UIColor(red: 0.153, green: 0.188, blue: 0.141, alpha: 1.0) // #273024
    })

    /// Muted olive-gray secondary text (#626954)
    static let inkSecondary = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.659, green: 0.686, blue: 0.616, alpha: 1.0) // #A8AF9D
            : UIColor(red: 0.384, green: 0.412, blue: 0.329, alpha: 1.0) // #626954
    })

    /// Soft tertiary ink for placeholders & dividers
    static let inkTertiary = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.439, green: 0.467, blue: 0.400, alpha: 1.0) // #707766
            : UIColor(red: 0.569, green: 0.592, blue: 0.522, alpha: 1.0) // #919785
    })

    static let hairline = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.953, green: 0.945, blue: 0.914, alpha: 0.10)
            : UIColor(red: 0.153, green: 0.188, blue: 0.141, alpha: 0.08)
    })
    static let hairlineBorder = hairline
    static let secondaryText = inkSecondary

    // MARK: - 4/8pt Spacing & Continuous Corner Radius System
    enum Spacing {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let base: CGFloat = 16
        static let lg: CGFloat = 24
        static let xl: CGFloat = 32
    }

    enum Radius {
        static let sm: CGFloat = 12
        static let md: CGFloat = 18
        static let photo: CGFloat = 22
        static let card: CGFloat = 22
        static let lg: CGFloat = 24
        static let sheet: CGFloat = 36
    }

    static let cornerRadius: CGFloat = Radius.card

    // MARK: - Clean Editorial Typography (Floor = 13pt)
    enum Typography {
        static let hero = Font.system(size: 28, weight: .bold)
        static let display = Font.system(size: 24, weight: .bold)
        static let title = Font.system(size: 18, weight: .semibold)
        static let body = Font.system(size: 15.5, weight: .regular)
        static let label = Font.system(size: 14, weight: .semibold)
        static let labelMedium = Font.system(size: 14, weight: .medium)
        static let meta = Font.system(size: 13, weight: .regular)
        static let metaSemibold = Font.system(size: 13, weight: .semibold)
    }

    static let avatarPalette: [String] = [
        "#65734E", "#506332", "#C87D4B", "#8B6E57", "#5B7A6F", "#B88B4A"
    ]
}

/// Layered soft-glow olive backdrop for Hero headers, adapting cleanly to light and dark appearances.
struct HeroOliveBackgroundView: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            LinearGradient(
                colors: colorScheme == .dark
                    ? [Color(hex: "#3E4A30"), Color(hex: "#485639"), Color(hex: "#364129")]
                    : [Color(hex: "#5F6E49"), Color(hex: "#697852"), Color(hex: "#596844")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            RadialGradient(
                colors: colorScheme == .dark
                    ? [Color(hex: "#586846").opacity(0.55), Color(hex: "#485639").opacity(0.18), .clear]
                    : [Color(hex: "#7A8961").opacity(0.62), Color(hex: "#718058").opacity(0.32), .clear],
                center: UnitPoint(x: 0.72, y: 0.54),
                startRadius: 12,
                endRadius: 210
            )
        }
    }
}

extension View {
    /// Very soft warm elevation matching the approved olive-and-cream cards (no harsh borders).
    func mettageCardShadow() -> some View {
        shadow(color: Color.black.opacity(0.05), radius: 14, x: 0, y: 6)
    }

    /// Opaque rounded fill with the card shadow painted on that layer, not the composite content.
    func mettageCardSurface(cornerRadius: CGFloat, fill: Color) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return clipShape(shape)
            .background(
                shape
                    .fill(fill)
                    .shadow(
                        color: Color.black.opacity(MettageCardSurface.shadowOpacity),
                        radius: CGFloat(MettageCardSurface.shadowRadius),
                        x: 0,
                        y: CGFloat(MettageCardSurface.shadowY)
                    )
            )
    }
}

/// Tactile micro-scale button style for cards & primary CTAs.
struct ScaleButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.97

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1.0)
            .opacity(configuration.isPressed ? 0.92 : 1.0)
            .animation(.spring(response: 0.24, dampingFraction: 0.78), value: configuration.isPressed)
    }
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (101, 115, 78)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: 1.0
        )
    }
}

enum MediaStorage {
    private static let imageCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 80
        cache.totalCostLimit = 32 * 1024 * 1024 // 32 MB
        return cache
    }()

    private static var mediaDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("MettageMedia", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private static func cacheCost(for image: UIImage) -> Int {
        if let cgImage = image.cgImage {
            return max(1, cgImage.bytesPerRow * cgImage.height)
        }
        let pixels = Int(image.size.width * image.scale * image.size.height * image.scale)
        return max(1, pixels * 4)
    }

    /// Resolves a local media reference (`file://` URL, absolute file path, or relative filename
    /// inside `Documents/MettageMedia`) to a local file `URL`. Returns `nil` for empty strings
    /// or non-file URL schemes (such as `http://` / `https://`).
    static func fileURL(for reference: String) -> URL? {
        let trimmed = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let url = URL(string: trimmed), let scheme = url.scheme?.lowercased() {
            return scheme == "file" ? url : nil
        }

        if trimmed.hasPrefix("/") {
            return URL(fileURLWithPath: trimmed)
        }

        return mediaDirectory.appendingPathComponent(trimmed)
    }

    static func saveImageData(_ data: Data) -> String? {
        guard let prepared = OSSMediaUploader.prepareUploadPayload(
            data: data,
            maxPixelSize: 2048,
            compressionQuality: 0.82
        ) else {
            return nil
        }
        let filename = "\(UUID().uuidString).jpg"
        let url = mediaDirectory.appendingPathComponent(filename)
        do {
            try prepared.data.write(to: url, options: .atomic)
            if let image = UIImage(data: prepared.data) {
                imageCache.setObject(image, forKey: filename as NSString, cost: cacheCost(for: image))
            }
            return filename
        } catch {
            return nil
        }
    }

    /// Downsamples and writes image data on a background task, updating the in-memory cache.
    static func saveImageDataAsync(_ data: Data, maxPixelSize: Int = 2048) async -> String? {
        await Task.detached(priority: .userInitiated) {
            guard let prepared = OSSMediaUploader.prepareUploadPayload(
                data: data,
                maxPixelSize: maxPixelSize,
                compressionQuality: 0.82
            ) else {
                return nil
            }
            let filename = "\(UUID().uuidString).jpg"
            let url = mediaDirectory.appendingPathComponent(filename)
            do {
                try prepared.data.write(to: url, options: .atomic)
                if let image = UIImage(data: prepared.data) {
                    imageCache.setObject(image, forKey: filename as NSString, cost: cacheCost(for: image))
                }
                return filename
            } catch {
                return nil
            }
        }.value
    }

    static func loadImage(filename: String) -> UIImage? {
        let trimmed = filename.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let key = trimmed as NSString
        if let cached = imageCache.object(forKey: key) {
            return cached
        }

        guard let url = fileURL(for: trimmed),
              let data = try? Data(contentsOf: url),
              let image = UIImage(data: data) else {
            return nil
        }

        imageCache.setObject(image, forKey: key, cost: cacheCost(for: image))
        return image
    }

    static func removeImage(filename: String) {
        let trimmed = filename.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        imageCache.removeObject(forKey: trimmed as NSString)
        if let url = fileURL(for: trimmed) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    static func clearMemoryCache() {
        imageCache.removeAllObjects()
    }
}

private enum MettageDateFormatters {
    static let relativeZh: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.unitsStyle = .short
        return formatter
    }()

    static let relativeEn: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.unitsStyle = .short
        return formatter
    }()

    static let timelineDateZh: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 · HH:mm"
        return formatter
    }()

    static let timelineDateEn: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateFormat = "MMM d · HH:mm"
        return formatter
    }()

    static let shortYMD: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static let dotYMD: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy.MM.dd"
        return formatter
    }()

    static let timelineDayNumber: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "dd"
        return formatter
    }()

    static let timelineMonthShortZh: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月"
        return formatter
    }()

    static let timelineMonthShortEn: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateFormat = "MMM"
        return formatter
    }()
}

extension Date {
    func relativeLabel(isChinese: Bool) -> String {
        let formatter = isChinese ? MettageDateFormatters.relativeZh : MettageDateFormatters.relativeEn
        return formatter.localizedString(for: self, relativeTo: Date())
    }

    func timelineDateLabel(isChinese: Bool) -> String {
        let formatter = isChinese ? MettageDateFormatters.timelineDateZh : MettageDateFormatters.timelineDateEn
        return formatter.string(from: self)
    }

    func shortYMD() -> String {
        MettageDateFormatters.shortYMD.string(from: self)
    }

    func dotYMD() -> String {
        MettageDateFormatters.dotYMD.string(from: self)
    }

    func timelineDayNumber() -> String {
        MettageDateFormatters.timelineDayNumber.string(from: self)
    }

    func timelineMonthShort(isChinese: Bool) -> String {
        let formatter = isChinese ? MettageDateFormatters.timelineMonthShortZh : MettageDateFormatters.timelineMonthShortEn
        return formatter.string(from: self)
    }
}
