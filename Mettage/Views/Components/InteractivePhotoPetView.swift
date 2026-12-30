import SwiftUI
import UIKit
import Nuke

/// Photorealistic 4-frame transparent interactive pet view for the Profile hero slot.
///
/// Rendering rules:
/// - All motion comes strictly from swapping the 4 preloaded transparent PNG frames
///   (`idleOpen`, `idleBlink`, `pettingHappy`, `eatingTreat`). No scale, rotation,
///   stretch, bounce, or flying-emoji effects are ever applied to the pet photo.
/// - Matches `RiveHeroPetView`'s exact footprint (`140 × 124` by default), bottom-aligned
///   so front paws rest on the card baseline and clipped strictly to prevent overflowing
///   left into `ProfileHeroForeground`'s text.
/// - Seamlessly falls back to `RiveHeroPetView` when `frameURLs == nil`, while preloading,
///   or if any of the 4 PNG frames fails to download/decode.
struct InteractivePhotoPetView: View {
    let frameURLs: InteractivePetFrameURLs?
    let petName: String
    let species: PetSpecies
    let session: AppSession
    var externalTrigger: HeroPetInteractionTrigger? = nil
    var onDirectPat: (() -> Void)? = nil
    var size: CGSize = CGSize(width: 186, height: 190)

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isTabActive) private var isTabActive
    @State private var hasAppeared = false

    private var shouldPlay: Bool {
        PetHeroPlayback.shouldPlay(
            appeared: hasAppeared,
            eligible: isTabActive,
            sceneActive: scenePhase == .active
        )
    }

    @StateObject private var stateMachine = InteractivePetFrameStateMachine()
    @State private var preloadedImages: [InteractivePetFrameState: UIImage] = [:]
    @State private var loadedFrameURLs: InteractivePetFrameURLs? = nil
    @State private var hasTriggeredPatInDrag: Bool = false

    var body: some View {
        ZStack(alignment: .bottom) {
            if stateMachine.renderMode == .photoFrames,
               let activeImage = preloadedImages[stateMachine.currentFrame] ?? preloadedImages[.idleOpen] {
                photoFramesCanvas(image: activeImage)
            } else {
                RiveHeroPetView(
                    width: min(size.width, 144),
                    height: min(size.height, 132),
                    session: session,
                    externalTrigger: externalTrigger,
                    onDirectPat: onDirectPat
                )
            }
        }
        .frame(width: size.width, height: size.height, alignment: .bottom)
        .task(id: frameURLs) {
            await preloadFrames(for: frameURLs)
        }
        .onAppear {
            hasAppeared = true
        }
        .onDisappear {
            hasAppeared = false
            hasTriggeredPatInDrag = false
            stateMachine.pause()
        }
        .onChange(of: shouldPlay, initial: true) { _, active in
            if active {
                stateMachine.start()
            } else {
                hasTriggeredPatInDrag = false
                stateMachine.pause()
            }
        }
        .onChange(of: externalTrigger) { _, trigger in
            guard shouldPlay,
                  stateMachine.renderMode == .photoFrames,
                  let trigger else { return }
            handleInteraction(trigger.kind, fireDirectCallback: false)
        }
    }

    // MARK: - Photo Frames Canvas

    private func photoFramesCanvas(image: UIImage) -> some View {
        ZStack(alignment: .bottom) {
            // Soft warm contact shadow directly beneath the paws resting on the cream edge
            Ellipse()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(hex: "#273024").opacity(0.19),
                            Color(hex: "#273024").opacity(0.06),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: 3,
                        endRadius: size.width * 0.40
                    )
                )
                .frame(width: size.width * 0.74, height: 14)
                .offset(y: 3)
                .allowsHitTesting(false)

            Image(uiImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: size.width, height: size.height, alignment: .bottom)
                .transaction { transaction in
                    transaction.animation = nil
                }
                .shadow(color: Color(hex: "#273024").opacity(0.14), radius: 7, x: 0, y: 4)
        }
        .frame(width: size.width, height: size.height, alignment: .bottom)
        .contentShape(Rectangle())
        .onTapGesture {
            handleInteraction(.pat, fireDirectCallback: true)
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 14)
                .onChanged { value in
                    let dx = abs(value.translation.width)
                    let dy = abs(value.translation.height)
                    if !hasTriggeredPatInDrag && dx > 20 && dx > dy * 1.25 {
                        hasTriggeredPatInDrag = true
                        handleInteraction(.pat, fireDirectCallback: true)
                    }
                }
                .onEnded { _ in
                    hasTriggeredPatInDrag = false
                }
        )
        .accessibilityLabel(accessibilityLabelText)
        .accessibilityAddTraits(.isButton)
        .overlay(alignment: .topTrailing) {
            if let bubbleText = stateMachine.activeBubbleText {
                speechBubble(text: bubbleText)
                    .frame(maxWidth: max(size.width, 164), alignment: .trailing)
                    .offset(x: 0, y: -12)
                    .transition(
                        .asymmetric(
                            insertion: .opacity.combined(with: .offset(y: 4)),
                            removal: .opacity.combined(with: .offset(y: -4))
                        )
                    )
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.2), value: stateMachine.activeBubbleText)
    }

    // MARK: - Speech Bubble

    private func speechBubble(text: String) -> some View {
        Text(text)
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(Theme.inkPrimary)
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 11)
            .padding(.vertical, 6.5)
            .background(
                ZStack(alignment: .bottomTrailing) {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Theme.card)
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(Theme.hero.opacity(0.18), lineWidth: 1)
                        )

                    Circle()
                        .fill(Theme.card)
                        .frame(width: 7, height: 7)
                        .overlay(
                            Circle()
                                .stroke(Theme.hero.opacity(0.16), lineWidth: 0.8)
                        )
                        .offset(x: -22, y: 4.5)

                    Circle()
                        .fill(Theme.card)
                        .frame(width: 4.5, height: 4.5)
                        .offset(x: -27, y: 9)
                }
            )
            .shadow(color: Color(hex: "#273024").opacity(0.12), radius: 8, x: 0, y: 4)
    }

    // MARK: - Frame Preloading

    @MainActor
    private func preloadFrames(for urls: InteractivePetFrameURLs?) async {
        guard let urls else {
            preloadedImages = [:]
            loadedFrameURLs = nil
            stateMachine.setFramesReady(false)
            return
        }

        if loadedFrameURLs == urls, preloadedImages.count == InteractivePetFrameState.allCases.count {
            stateMachine.setFramesReady(true)
            return
        }

        preloadedImages = [:]
        loadedFrameURLs = nil
        stateMachine.setFramesReady(false)

        let longestSide = Double(max(size.width, size.height))
        let requestRole: MettageImageRole
        switch PetPhotoFrameFetch.imageRole(displayLongestSide: longestSide) {
        case .gridTile: requestRole = .gridTile
        case .detail: requestRole = .detail
        }

        do {
            let loaded = try await withThrowingTaskGroup(
                of: (InteractivePetFrameState, UIImage).self
            ) { group in
                for state in InteractivePetFrameState.allCases {
                    let targetURL = urls.url(for: state)
                    group.addTask {
                        let request = MettageImageRequestBuilder.request(
                            for: targetURL,
                            role: requestRole,
                            preferThumbnail: false
                        )
                        let image = try await ImagePipeline.shared.image(for: request)
                        return (state, image)
                    }
                }

                var frames: [InteractivePetFrameState: UIImage] = [:]
                for try await (state, image) in group {
                    frames[state] = image
                }
                return frames
            }

            guard !Task.isCancelled else { return }

            if loaded.count == InteractivePetFrameState.allCases.count {
                let processed = await Task.detached(priority: .userInitiated) {
                    InteractivePetFrameProcessor.defringeAndUniformCrop(loaded)
                }.value
                guard !Task.isCancelled else { return }
                preloadedImages = processed
                loadedFrameURLs = urls
                stateMachine.setFramesReady(true)
            } else {
                preloadedImages = [:]
                loadedFrameURLs = nil
                stateMachine.setFramesReady(false)
            }
        } catch {
            guard !Task.isCancelled else { return }
            preloadedImages = [:]
            loadedFrameURLs = nil
            stateMachine.setFramesReady(false)
        }
    }

    // MARK: - Interactions & 4-Language Copy

    private func handleInteraction(_ kind: HeroPetInteraction, fireDirectCallback: Bool) {
        guard shouldPlay else { return }
        UIImpactFeedbackGenerator(style: kind == .treat ? .light : .soft).impactOccurred()

        let message = speechText(for: kind)
        switch kind {
        case .pat:
            stateMachine.triggerPat(bubbleText: message)
        case .treat:
            stateMachine.triggerTreat(bubbleText: message)
        case .hug:
            stateMachine.triggerHug(bubbleText: message)
        }

        if fireDirectCallback {
            onDirectPat?()
        }
    }

    private var accessibilityLabelText: String {
        let trimmedName = petName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            return session.t(
                zh: "摸摸宠物头部",
                en: "Pat pet's head",
                ja: "ペットの頭をなでる",
                ko: "반려동물 머리 쓰다듬기"
            )
        }
        return session.t(
            zh: "摸摸\(trimmedName)的头",
            en: "Pat \(trimmedName)'s head",
            ja: "\(trimmedName)の頭をなでる",
            ko: "\(trimmedName) 머리 쓰다듬기"
        )
    }

    private func speechText(for kind: HeroPetInteraction) -> String {
        switch kind {
        case .pat:
            return session.t(
                zh: "好舒服~ 再多摸两下嘛",
                en: "So cozy~ more head pats!",
                ja: "きもちいい〜もっとなでて♪",
                ko: "기분 좋아~ 더 쓰다듬어 줘!"
            )
        case .treat:
            switch species {
            case .dog:
                return session.t(
                    zh: "咔嚓咔嚓，小骨头真香！",
                    en: "Crunch crunch, yummy biscuit!",
                    ja: "カリカリ、骨おやつ最高〜！",
                    ko: "아삭아삭 뼈다귀 간식 최고!"
                )
            case .cat:
                return session.t(
                    zh: "吧唧吧唧，小鱼干真香！",
                    en: "Nom nom, tasty fish treat!",
                    ja: "もぐもぐ、お魚おやつおいしい〜！",
                    ko: "냠냠 생선 간식 너무 맛있어!"
                )
            }
        case .hug:
            return session.t(
                zh: "最喜欢和你贴贴啦~",
                en: "Love snuggling with you~",
                ja: "ぎゅーってするのが一番すき♪",
                ko: "너랑 꼬옥 붙어있는 게 제일 좋아~"
            )
        }
    }
}

// MARK: - Cutout White-Halo Defringer & Uniform 4-Frame Paw-Baseline Cropper

private enum InteractivePetFrameProcessor {
    private struct BitmapFrame {
        let width: Int
        let height: Int
        var pixels: [UInt8] // RGBA premultipliedLast
    }

    static func defringeAndUniformCrop(
        _ frames: [InteractivePetFrameState: UIImage]
    ) -> [InteractivePetFrameState: UIImage] {
        var bitmaps: [InteractivePetFrameState: BitmapFrame] = [:]
        var referenceSize: (Int, Int)? = nil

        for (state, image) in frames {
            guard var bitmap = decodePremultipliedRGBA(image) else {
                return frames
            }
            if let ref = referenceSize, (ref.0 != bitmap.width || ref.1 != bitmap.height) {
                defringeWhiteHalo(&bitmap)
                bitmaps[state] = bitmap
            } else {
                referenceSize = (bitmap.width, bitmap.height)
                defringeWhiteHalo(&bitmap)
                bitmaps[state] = bitmap
            }
        }

        let allSameSize: Bool = {
            guard let ref = referenceSize else { return false }
            return bitmaps.values.allSatisfy { $0.width == ref.0 && $0.height == ref.1 }
        }()

        var sharedCropRect: CGRect? = nil
        if allSameSize, let ref = referenceSize {
            var minX = ref.0
            var minY = ref.1
            var maxX = -1
            var maxY = -1

            for bitmap in bitmaps.values {
                if let box = opaqueBounds(of: bitmap, alphaThreshold: 28) {
                    minX = min(minX, box.minX)
                    minY = min(minY, box.minY)
                    maxX = max(maxX, box.maxX)
                    maxY = max(maxY, box.maxY)
                }
            }

            if maxX >= minX, maxY >= minY {
                let padLeft = max(0, minX - 2)
                let padTop = max(0, minY - 2)
                let padRight = min(ref.0 - 1, maxX + 2)
                // Zero bottom padding so front paws sit flush on the exact bottom baseline
                let padBottom = min(ref.1 - 1, maxY)
                sharedCropRect = CGRect(
                    x: padLeft,
                    y: padTop,
                    width: padRight - padLeft + 1,
                    height: padBottom - padTop + 1
                )
            }
        }

        var result: [InteractivePetFrameState: UIImage] = [:]
        for (state, bitmap) in bitmaps {
            let scale = frames[state]?.scale ?? 2.0
            if let image = encodeUIImage(from: bitmap, cropRect: sharedCropRect, scale: scale) {
                result[state] = image
            } else if let original = frames[state] {
                result[state] = original
            }
        }
        return result.count == frames.count ? result : frames
    }

    private static func decodePremultipliedRGBA(_ image: UIImage) -> BitmapFrame? {
        guard let cgImage = image.cgImage else { return nil }
        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0 else { return nil }

        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        let ok = pixels.withUnsafeMutableBytes { rawBuffer -> Bool in
            guard let baseAddress = rawBuffer.baseAddress,
                  let context = CGContext(
                      data: baseAddress,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: width * 4,
                      space: colorSpace,
                      bitmapInfo: bitmapInfo
                  )
            else { return false }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard ok else { return nil }
        return BitmapFrame(width: width, height: height, pixels: pixels)
    }

    /// Removes white-matte halo fringes on cutout boundaries by pulling clean RGB from
    /// 1px-inward opaque interior fur (leaves opaque white fur on chest/paws completely untouched).
    private static func defringeWhiteHalo(_ bitmap: inout BitmapFrame) {
        let width = bitmap.width
        let height = bitmap.height
        let src = bitmap.pixels
        var dst = src

        let stride = width * 4
        let pixelCount = width * height

        // Mark pixels that are fully opaque and not touching transparency (clean uncontaminated interior)
        var isInteriorOpaque = [Bool](repeating: false, count: pixelCount)
        for y in 0..<height {
            let rowStart = y * stride
            let y0 = max(0, y - 1)
            let y1 = min(height - 1, y + 1)
            for x in 0..<width {
                let idx = rowStart + x * 4
                guard src[idx + 3] >= 250 else { continue }
                let x0 = max(0, x - 1)
                let x1 = min(width - 1, x + 1)
                var allOpaque = true
                outer: for ny in y0...y1 {
                    let nRow = ny * stride
                    for nx in x0...x1 {
                        if src[nRow + nx * 4 + 3] < 220 {
                            allOpaque = false
                            break outer
                        }
                    }
                }
                if allOpaque {
                    isInteriorOpaque[y * width + x] = true
                }
            }
        }

        for y in 0..<height {
            let rowStart = y * stride
            for x in 0..<width {
                let flatIdx = y * width + x
                if isInteriorOpaque[flatIdx] { continue }

                let idx = rowStart + x * 4
                let a = Int(src[idx + 3])
                if a == 0 { continue }

                // Sample clean interior opaque fur pixels within 3px radius
                var rSum = 0
                var gSum = 0
                var bSum = 0
                var count = 0

                let y0 = max(0, y - 3)
                let y1 = min(height - 1, y + 3)
                let x0 = max(0, x - 3)
                let x1 = min(width - 1, x + 3)

                for ny in y0...y1 {
                    let nRow = ny * stride
                    let nFlatRow = ny * width
                    for nx in x0...x1 {
                        if isInteriorOpaque[nFlatRow + nx] {
                            let nIdx = nRow + nx * 4
                            rSum += Int(src[nIdx])
                            gSum += Int(src[nIdx + 1])
                            bSum += Int(src[nIdx + 2])
                            count += 1
                        }
                    }
                }

                if a < 250 {
                    // Semi-transparent cutout boundary: tighten faint outer halo & replace RGB with clean interior fur
                    let tightenedAlpha: Int
                    if count == 0 {
                        tightenedAlpha = a < 180 ? 0 : a
                    } else if a < 64 {
                        tightenedAlpha = 0
                    } else {
                        tightenedAlpha = min(255, ((a - 64) * 255) / (250 - 64))
                    }

                    if tightenedAlpha == 0 {
                        dst[idx] = 0
                        dst[idx + 1] = 0
                        dst[idx + 2] = 0
                        dst[idx + 3] = 0
                    } else if count > 0 {
                        let nr = rSum / count
                        let ng = gSum / count
                        let nb = bSum / count
                        dst[idx] = UInt8((nr * tightenedAlpha) / 255)
                        dst[idx + 1] = UInt8((ng * tightenedAlpha) / 255)
                        dst[idx + 2] = UInt8((nb * tightenedAlpha) / 255)
                        dst[idx + 3] = UInt8(tightenedAlpha)
                    }
                } else if count > 0 {
                    // Outermost 1px opaque shell: only decontaminate if significantly brighter/whiter than adjacent interior fur
                    let r = Int(src[idx])
                    let g = Int(src[idx + 1])
                    let b = Int(src[idx + 2])
                    let nr = rSum / count
                    let ng = gSum / count
                    let nb = bSum / count

                    let brightnessDelta = (r + g + b) - (nr + ng + nb)
                    if brightnessDelta > 42 {
                        let blendR = (nr * 85 + r * 15) / 100
                        let blendG = (ng * 85 + g * 15) / 100
                        let blendB = (nb * 85 + b * 15) / 100
                        let softAlpha = 228
                        dst[idx] = UInt8((blendR * softAlpha) / 255)
                        dst[idx + 1] = UInt8((blendG * softAlpha) / 255)
                        dst[idx + 2] = UInt8((blendB * softAlpha) / 255)
                        dst[idx + 3] = UInt8(softAlpha)
                    }
                }
            }
        }

        bitmap.pixels = dst
    }

    private static func opaqueBounds(
        of bitmap: BitmapFrame,
        alphaThreshold: UInt8
    ) -> (minX: Int, minY: Int, maxX: Int, maxY: Int)? {
        let width = bitmap.width
        let height = bitmap.height
        let stride = width * 4
        var minX = width
        var minY = height
        var maxX = -1
        var maxY = -1

        for y in 0..<height {
            let rowStart = y * stride
            for x in 0..<width {
                if bitmap.pixels[rowStart + x * 4 + 3] >= alphaThreshold {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
            }
        }

        guard maxX >= minX, maxY >= minY else { return nil }
        return (minX, minY, maxX, maxY)
    }

    private static func encodeUIImage(
        from bitmap: BitmapFrame,
        cropRect: CGRect?,
        scale: CGFloat
    ) -> UIImage? {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let pixels: [UInt8]
        let width: Int
        let height: Int
        if let cropRect,
           let copy = PetPhotoFrameCrop.copy(
               pixels: bitmap.pixels,
               width: bitmap.width,
               height: bitmap.height,
               cropRect: cropRect
           ) {
            pixels = copy.pixels
            width = copy.width
            height = copy.height
        } else {
            pixels = bitmap.pixels
            width = bitmap.width
            height = bitmap.height
        }
        let data = Data(pixels)
        guard let provider = CGDataProvider(data: data as CFData),
              let cgImage = CGImage(
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bitsPerPixel: 32,
                  bytesPerRow: width * 4,
                  space: colorSpace,
                  bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo),
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: true,
                  intent: .defaultIntent
              )
        else { return nil }
        return UIImage(cgImage: cgImage, scale: scale, orientation: .up)
    }
}
