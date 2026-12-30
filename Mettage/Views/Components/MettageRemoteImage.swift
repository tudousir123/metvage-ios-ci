import SwiftUI
import Nuke
import NukeUI

/// Standardized image presentation roles defining server-side thumbnail selection,
/// hardware client-side downsampling dimensions (`ImageRequest.ThumbnailOptions`),
/// default content mode, and progressive preview behavior.
enum MettageImageRole: Hashable, Sendable {
    case avatarSmall
    case avatarLarge
    case thumbnail
    case gridTile
    case feedCard
    case detail
    case fullScreen

    /// Target pixel dimension passed to `ImageRequest.ThumbnailOptions` and OSS resize hints.
    var targetPixelSize: Int {
        switch self {
        case .avatarSmall: return 96
        case .avatarLarge: return 256
        case .thumbnail: return 240
        case .gridTile: return 480
        case .feedCard: return 720
        case .detail: return 1200
        case .fullScreen: return 2048
        }
    }

    /// Whether this role requests the server/OSS thumbnail variant by default.
    var prefersThumbnailURL: Bool {
        switch self {
        case .avatarSmall, .avatarLarge, .thumbnail, .gridTile, .feedCard:
            return true
        case .detail, .fullScreen:
            return false
        }
    }

    /// Whether this role displays a cached `.feedCard` thumbnail immediately while loading high-res.
    var supportsProgressivePreview: Bool {
        switch self {
        case .detail, .fullScreen:
            return true
        case .avatarSmall, .avatarLarge, .thumbnail, .gridTile, .feedCard:
            return false
        }
    }

    var thumbnailContentMode: ImageProcessingOptions.ContentMode {
        switch self {
        case .avatarSmall, .avatarLarge, .thumbnail, .gridTile, .feedCard:
            return .aspectFill
        case .detail, .fullScreen:
            return .aspectFit
        }
    }

    var swiftUIContentMode: ContentMode {
        switch self {
        case .avatarSmall, .avatarLarge, .thumbnail, .gridTile, .feedCard:
            return .fill
        case .detail, .fullScreen:
            return .fit
        }
    }

    var priority: ImageRequest.Priority {
        switch self {
        case .detail, .fullScreen:
            return .high
        case .avatarSmall, .avatarLarge, .thumbnail, .gridTile, .feedCard:
            return .normal
        }
    }

    var thumbnailOptions: ImageRequest.ThumbnailOptions {
        let px = CGFloat(targetPixelSize)
        return ImageRequest.ThumbnailOptions(
            size: CGSize(width: px, height: px),
            unit: .pixels,
            contentMode: thumbnailContentMode
        )
    }
}

/// Shared request factory used by both `MettageRemoteImage` and `ImagePrefetcher`
/// so prefetch requests and rendered views produce 100% identical Nuke cache keys.
enum MettageImageRequestBuilder {
    static func resolvedURL(
        for source: String,
        role: MettageImageRole,
        preferThumbnail: Bool? = nil,
        apiBaseURL: URL = AppConfig.apiBaseURL
    ) -> URL? {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let url = URL(string: trimmed), let scheme = url.scheme?.lowercased() {
            if scheme == "http" || scheme == "https" {
                let useThumbnail = preferThumbnail ?? role.prefersThumbnailURL
                return useThumbnail
                    ? AuthorizedMediaRequestPolicy.thumbnailURL(
                        for: url,
                        maxWidth: role.targetPixelSize,
                        apiBaseURL: apiBaseURL
                    )
                    : url
            }
            if scheme == "file" {
                return url
            }
            return nil
        }

        return MediaStorage.fileURL(for: trimmed)
    }

    static func request(
        for source: String,
        role: MettageImageRole,
        preferThumbnail: Bool? = nil,
        apiBaseURL: URL = AppConfig.apiBaseURL
    ) -> ImageRequest? {
        guard let url = resolvedURL(
            for: source,
            role: role,
            preferThumbnail: preferThumbnail,
            apiBaseURL: apiBaseURL
        ) else {
            return nil
        }
        return ImageRequest(
            url: url,
            priority: role.priority,
            userInfo: [.thumbnailKey: role.thumbnailOptions]
        )
    }

    static func request(
        for url: URL,
        role: MettageImageRole,
        preferThumbnail: Bool? = nil,
        apiBaseURL: URL = AppConfig.apiBaseURL
    ) -> ImageRequest {
        let targetURL: URL
        if let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
            let useThumbnail = preferThumbnail ?? role.prefersThumbnailURL
            targetURL = useThumbnail
                ? AuthorizedMediaRequestPolicy.thumbnailURL(
                    for: url,
                    maxWidth: role.targetPixelSize,
                    apiBaseURL: apiBaseURL
                )
                : url
        } else {
            targetURL = url
        }
        return ImageRequest(
            url: targetURL,
            priority: role.priority,
            userInfo: [.thumbnailKey: role.thumbnailOptions]
        )
    }

    /// Builds a matching `.feedCard` thumbnail request for `.detail` / `.fullScreen` roles so
    /// already-cached feed thumbnails display immediately while the full-resolution image loads.
    static func progressiveThumbnailRequest(
        for source: String,
        role: MettageImageRole,
        apiBaseURL: URL = AppConfig.apiBaseURL
    ) -> ImageRequest? {
        guard role.supportsProgressivePreview else { return nil }
        guard let primaryURL = resolvedURL(
            for: source,
            role: role,
            preferThumbnail: false,
            apiBaseURL: apiBaseURL
        ) else {
            return nil
        }
        guard let scheme = primaryURL.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return nil
        }
        return request(for: source, role: .feedCard, preferThumbnail: true, apiBaseURL: apiBaseURL)
    }

    static func progressiveThumbnailRequest(
        for url: URL,
        role: MettageImageRole,
        apiBaseURL: URL = AppConfig.apiBaseURL
    ) -> ImageRequest? {
        guard role.supportsProgressivePreview else { return nil }
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return nil
        }
        return request(for: url, role: .feedCard, preferThumbnail: true, apiBaseURL: apiBaseURL)
    }
}

struct MettageImageDefaultPlaceholder: View {
    var body: some View {
        Theme.surfaceMuted
    }
}

struct MettageImageDefaultFailure: View {
    var body: some View {
        ZStack {
            Theme.surfaceMuted
            Image(systemName: "photo")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Theme.inkTertiary)
        }
    }
}

/// Unified asynchronous image view supporting HTTP(S), `file://`, and `MediaStorage` relative filenames.
/// Applies role-based server thumbnails, hardware `CGImageSource` downsampling, and progressive
/// cached-thumbnail previews for `.detail` and `.fullScreen` roles.
struct MettageRemoteImage<Placeholder: View, Failure: View>: View {
    private let source: String?
    private let role: MettageImageRole
    private let contentMode: ContentMode
    private let preferThumbnail: Bool?
    private let pipeline: ImagePipeline
    private let placeholder: () -> Placeholder
    private let failure: () -> Failure

    init(
        source: String?,
        role: MettageImageRole,
        contentMode: ContentMode? = nil,
        preferThumbnail: Bool? = nil,
        pipeline: ImagePipeline = .shared,
        @ViewBuilder placeholder: @escaping () -> Placeholder,
        @ViewBuilder failure: @escaping () -> Failure
    ) {
        self.source = source
        self.role = role
        self.contentMode = contentMode ?? role.swiftUIContentMode
        self.preferThumbnail = preferThumbnail
        self.pipeline = pipeline
        self.placeholder = placeholder
        self.failure = failure
    }

    init(
        url: URL?,
        role: MettageImageRole,
        contentMode: ContentMode? = nil,
        preferThumbnail: Bool? = nil,
        pipeline: ImagePipeline = .shared,
        @ViewBuilder placeholder: @escaping () -> Placeholder,
        @ViewBuilder failure: @escaping () -> Failure
    ) {
        self.init(
            source: url?.absoluteString,
            role: role,
            contentMode: contentMode,
            preferThumbnail: preferThumbnail,
            pipeline: pipeline,
            placeholder: placeholder,
            failure: failure
        )
    }

    var body: some View {
        if let source,
           let primaryRequest = MettageImageRequestBuilder.request(
               for: source,
               role: role,
               preferThumbnail: preferThumbnail
           ) {
            let progressiveRequest = MettageImageRequestBuilder.progressiveThumbnailRequest(
                for: source,
                role: role
            )
            LazyImage(request: primaryRequest) { state in
                if let image = state.image {
                    image
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                } else if state.error != nil {
                    failure()
                } else if let progressiveRequest {
                    progressivePreviewView(for: progressiveRequest)
                } else {
                    placeholder()
                }
            }
            .pipeline(pipeline)
        } else if let source, !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            failure()
        } else {
            placeholder()
        }
    }

    @ViewBuilder
    private func progressivePreviewView(for progressiveRequest: ImageRequest) -> some View {
        if let cached = pipeline.cache[progressiveRequest] {
            Image(uiImage: cached.image)
                .resizable()
                .aspectRatio(contentMode: contentMode)
        } else {
            LazyImage(request: progressiveRequest) { previewState in
                if let previewImage = previewState.image {
                    previewImage
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                } else {
                    placeholder()
                }
            }
            .pipeline(pipeline)
        }
    }
}

extension MettageRemoteImage where Placeholder == MettageImageDefaultPlaceholder, Failure == MettageImageDefaultFailure {
    init(
        source: String?,
        role: MettageImageRole,
        contentMode: ContentMode? = nil,
        preferThumbnail: Bool? = nil,
        pipeline: ImagePipeline = .shared
    ) {
        self.init(
            source: source,
            role: role,
            contentMode: contentMode,
            preferThumbnail: preferThumbnail,
            pipeline: pipeline,
            placeholder: { MettageImageDefaultPlaceholder() },
            failure: { MettageImageDefaultFailure() }
        )
    }

    init(
        url: URL?,
        role: MettageImageRole,
        contentMode: ContentMode? = nil,
        preferThumbnail: Bool? = nil,
        pipeline: ImagePipeline = .shared
    ) {
        self.init(
            url: url,
            role: role,
            contentMode: contentMode,
            preferThumbnail: preferThumbnail,
            pipeline: pipeline,
            placeholder: { MettageImageDefaultPlaceholder() },
            failure: { MettageImageDefaultFailure() }
        )
    }
}

extension MettageRemoteImage where Failure == Placeholder {
    init(
        source: String?,
        role: MettageImageRole,
        contentMode: ContentMode? = nil,
        preferThumbnail: Bool? = nil,
        pipeline: ImagePipeline = .shared,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.init(
            source: source,
            role: role,
            contentMode: contentMode,
            preferThumbnail: preferThumbnail,
            pipeline: pipeline,
            placeholder: placeholder,
            failure: placeholder
        )
    }

    init(
        url: URL?,
        role: MettageImageRole,
        contentMode: ContentMode? = nil,
        preferThumbnail: Bool? = nil,
        pipeline: ImagePipeline = .shared,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.init(
            url: url,
            role: role,
            contentMode: contentMode,
            preferThumbnail: preferThumbnail,
            pipeline: pipeline,
            placeholder: placeholder,
            failure: placeholder
        )
    }
}
