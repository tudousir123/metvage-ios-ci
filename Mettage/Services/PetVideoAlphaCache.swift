import Foundation
import Accelerate
import AVFoundation
import CoreImage
import CoreMedia
import CoreVideo
import VideoToolbox
#if canImport(UIKit)
import UIKit
#endif
#if canImport(Vision)
import Vision
#endif

// MARK: - Errors

enum PetVideoAlphaCacheError: LocalizedError, Sendable {
    case missingVideoTrack
    case emptyVideoStream
    case readerSetupFailed(String)
    case readerFailed(String)
    case writerSetupFailed(String)
    case writerFailed(String)
    case pixelBufferAllocationFailed
    case invalidTranscodedOutput

    var errorDescription: String? {
        switch self {
        case .missingVideoTrack:
            return "Source video does not contain a readable video track."
        case .emptyVideoStream:
            return "Source video did not produce any decoded frames."
        case .readerSetupFailed(let detail):
            return "Failed to configure AVAssetReader: \(detail)"
        case .readerFailed(let detail):
            return "AVAssetReader failed while decoding video: \(detail)"
        case .writerSetupFailed(let detail):
            return "Failed to configure AVAssetWriter for HEVC with Alpha: \(detail)"
        case .writerFailed(let detail):
            return "AVAssetWriter failed while encoding transparent MOV: \(detail)"
        case .pixelBufferAllocationFailed:
            return "Failed to allocate BGRA CVPixelBuffer for matted output frame."
        case .invalidTranscodedOutput:
            return "Transcoded transparent MOV is missing or unexpectedly small."
        }
    }
}

// MARK: - Pure Testable Matting & Grounded Crop Helper

/// Deterministic per-frame 4-corner adaptive chroma key matte processor with
/// green spill suppression, soft feathering, and paw-grounded crop computation.
enum AdaptiveChromaKeyMatte {
    struct RGBColor: Equatable, Sendable {
        let r: Float
        let g: Float
        let b: Float
    }

    /// Samples four inset corner patches (up to 10×10 pixels, inset 4px from each corner)
    /// and computes a robust trimmed-mean background RGB color in `[0, 1]`.
    static func sampleCornerBackdrop(inBGRA buffer: CVPixelBuffer) -> RGBColor {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(buffer) else {
            return RGBColor(r: 0, g: 1, b: 0)
        }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        return sampleCornerBackdropUnlocked(
            baseAddress: baseAddress.assumingMemoryBound(to: UInt8.self),
            width: width,
            height: height,
            bytesPerRow: bytesPerRow
        )
    }

    /// Returns `true` when the sampled backdrop color represents a green screen.
    static func isGreenScreenBackdrop(_ color: RGBColor) -> Bool {
        color.g > max(color.r, color.b) + 0.12
    }

    /// Applies adaptive chroma key matting + green spill suppression + premultiplied alpha
    /// directly in-place on a `kCVPixelFormatType_32BGRA` pixel buffer.
    static func applyMatteInPlace(toBGRA buffer: CVPixelBuffer) {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(buffer) else { return }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        guard width > 0, height > 0 else { return }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        let ptr = baseAddress.assumingMemoryBound(to: UInt8.self)

        let backdrop = sampleCornerBackdropUnlocked(
            baseAddress: ptr,
            width: width,
            height: height,
            bytesPerRow: bytesPerRow
        )
        applyMatteUnlocked(
            srcBase: ptr,
            srcBytesPerRow: bytesPerRow,
            dstBase: ptr,
            dstBytesPerRow: bytesPerRow,
            width: width,
            height: height,
            backdrop: backdrop
        )
    }

    /// Produces a newly allocated premultiplied `kCVPixelFormatType_32BGRA` buffer
    /// by applying adaptive chroma key matting to `source`.
    static func applyMatte(fromBGRA source: CVPixelBuffer) -> CVPixelBuffer? {
        let width = CVPixelBufferGetWidth(source)
        let height = CVPixelBufferGetHeight(source)
        guard width > 0, height > 0 else { return nil }

        let attrs: [String: Any] = [
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:],
        ]
        var outputBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            attrs as CFDictionary,
            &outputBuffer
        )
        guard status == kCVReturnSuccess, let dst = outputBuffer else {
            return nil
        }

        CVPixelBufferLockBaseAddress(source, .readOnly)
        CVPixelBufferLockBaseAddress(dst, [])
        defer {
            CVPixelBufferUnlockBaseAddress(dst, [])
            CVPixelBufferUnlockBaseAddress(source, .readOnly)
        }

        guard let srcBase = CVPixelBufferGetBaseAddress(source),
              let dstBase = CVPixelBufferGetBaseAddress(dst) else {
            return nil
        }

        let srcBytesPerRow = CVPixelBufferGetBytesPerRow(source)
        let dstBytesPerRow = CVPixelBufferGetBytesPerRow(dst)
        let srcPtr = srcBase.assumingMemoryBound(to: UInt8.self)
        let dstPtr = dstBase.assumingMemoryBound(to: UInt8.self)

        let backdrop = sampleCornerBackdropUnlocked(
            baseAddress: srcPtr,
            width: width,
            height: height,
            bytesPerRow: srcBytesPerRow
        )
        applyMatteUnlocked(
            srcBase: srcPtr,
            srcBytesPerRow: srcBytesPerRow,
            dstBase: dstPtr,
            dstBytesPerRow: dstBytesPerRow,
            width: width,
            height: height,
            backdrop: backdrop
        )
        return dst
    }

    /// Removes residual green bounce light on semi-transparent fringe pixels (`0 < alpha < alphaUpperBound`)
    /// in an already-matted premultiplied BGRA pixel buffer.
    static func applyGreenSpillSuppressionToFringeInPlace(
        inBGRA buffer: CVPixelBuffer,
        alphaUpperBound: UInt8 = 250
    ) {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(buffer) else { return }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        let ptr = baseAddress.assumingMemoryBound(to: UInt8.self)

        let inv255: Float = 1.0 / 255.0
        for y in 0..<height {
            let row = ptr.advanced(by: y * bytesPerRow)
            for x in 0..<width {
                let px = x * 4
                let aByte = row[px + 3]
                if aByte == 0 || aByte >= alphaUpperBound {
                    continue
                }

                let alpha = Float(aByte) * inv255
                let invAlpha = 1.0 / max(alpha, 0.001)
                let b = min(1.0, Float(row[px]) * inv255 * invAlpha)
                let g = min(1.0, Float(row[px + 1]) * inv255 * invAlpha)
                let r = min(1.0, Float(row[px + 2]) * inv255 * invAlpha)

                let rbMax = max(r, b)
                guard g > rbMax else { continue }

                let targetG = rbMax * 0.96 + (r + b) * 0.02
                let clampedG = min(g, targetG)
                let gByte = min(aByte, UInt8(max(0, min(255, Int((clampedG * alpha * 255.0).rounded())))))
                row[px + 1] = gByte
            }
        }
    }

    /// Finds the tight bounding box of pixels whose alpha channel meets or exceeds `alphaThreshold`.
    static func foregroundBoundingBox(
        inBGRA buffer: CVPixelBuffer,
        alphaThreshold: UInt8 = 24
    ) -> CGRect? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        guard width > 0, height > 0 else { return nil }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        let ptr = baseAddress.assumingMemoryBound(to: UInt8.self)

        var minX = width
        var minY = height
        var maxX = -1
        var maxY = -1

        for y in 0..<height {
            let row = ptr.advanced(by: y * bytesPerRow)
            for x in 0..<width {
                if row[x * 4 + 3] >= alphaThreshold {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
            }
        }

        guard maxX >= minX, maxY >= minY else {
            return nil
        }

        return CGRect(
            x: minX,
            y: minY,
            width: maxX - minX + 1,
            height: maxY - minY + 1
        )
    }

    /// Computes a deterministic, even-dimension crop rectangle around the pet foreground box:
    /// `+22%` left/right padding, `+14%` top padding, and `+2%` bottom padding so paws stay
    /// tightly grounded at the bottom edge of the output video.
    static func computeGroundedCropRect(
        foregroundBox: CGRect?,
        frameSize: CGSize
    ) -> CGRect {
        let frameW = Int(floor(frameSize.width))
        let frameH = Int(floor(frameSize.height))
        guard frameW > 0, frameH > 0 else {
            return .zero
        }

        let evenFullW = max(2, frameW & ~1)
        let evenFullH = max(2, frameH & ~1)
        let fullRect = CGRect(x: 0, y: 0, width: evenFullW, height: evenFullH)

        guard let box = foregroundBox,
              !box.isNull,
              !box.isEmpty,
              box.width > 0,
              box.height > 0 else {
            return fullRect
        }

        let frameArea = CGFloat(frameW) * CGFloat(frameH)
        let boxArea = box.width * box.height
        if frameArea > 0, (boxArea / frameArea) > 0.92 {
            return fullRect
        }

        let padX = box.width * 0.22
        let padTop = box.height * 0.14
        let padBottom = box.height * 0.02

        let rawMinX = max(0, box.minX - padX)
        let rawMaxX = min(CGFloat(evenFullW), box.maxX + padX)
        let rawMinY = max(0, box.minY - padTop)
        let rawMaxY = min(CGFloat(evenFullH), box.maxY + padBottom)

        var originX = (Int(floor(rawMinX)) / 2) * 2
        var originY = (Int(floor(rawMinY)) / 2) * 2
        let endX = min(evenFullW, ((Int(ceil(rawMaxX)) + 1) / 2) * 2)
        let endY = min(evenFullH, ((Int(ceil(rawMaxY)) + 1) / 2) * 2)

        var cropW = max(2, (endX - originX) & ~1)
        var cropH = max(2, (endY - originY) & ~1)

        let minW = min(64, evenFullW)
        let minH = min(64, evenFullH)

        if cropW < minW {
            let centerX = originX + cropW / 2
            cropW = minW & ~1
            originX = ((centerX - cropW / 2) / 2) * 2
        }
        if cropH < minH {
            let centerY = originY + cropH / 2
            cropH = minH & ~1
            originY = ((centerY - cropH / 2) / 2) * 2
        }

        originX = max(0, min(originX, evenFullW - cropW)) & ~1
        originY = max(0, min(originY, evenFullH - cropH)) & ~1

        return CGRect(x: originX, y: originY, width: cropW, height: cropH)
    }

    // MARK: - Internal Math & Pixel Loops

    private static func sampleCornerBackdropUnlocked(
        baseAddress: UnsafePointer<UInt8>,
        width: Int,
        height: Int,
        bytesPerRow: Int
    ) -> RGBColor {
        guard width > 0, height > 0 else {
            return RGBColor(r: 0, g: 1, b: 0)
        }

        let patchW = min(10, max(1, width / 4))
        let patchH = min(10, max(1, height / 4))
        let insetX = min(4, max(0, (width - patchW) / 2))
        let insetY = min(4, max(0, (height - patchH) / 2))

        let corners: [(Int, Int)] = [
            (insetX, insetY),
            (max(0, width - insetX - patchW), insetY),
            (insetX, max(0, height - insetY - patchH)),
            (max(0, width - insetX - patchW), max(0, height - insetY - patchH)),
        ]

        let estimatedCount = patchW * patchH * 4
        var rs: [Float] = []
        var gs: [Float] = []
        var bs: [Float] = []
        rs.reserveCapacity(estimatedCount)
        gs.reserveCapacity(estimatedCount)
        bs.reserveCapacity(estimatedCount)

        let inv255: Float = 1.0 / 255.0
        for (startX, startY) in corners {
            let endX = min(width, startX + patchW)
            let endY = min(height, startY + patchH)
            for y in startY..<endY {
                let row = baseAddress.advanced(by: y * bytesPerRow)
                for x in startX..<endX {
                    let px = x * 4
                    bs.append(Float(row[px]) * inv255)
                    gs.append(Float(row[px + 1]) * inv255)
                    rs.append(Float(row[px + 2]) * inv255)
                }
            }
        }

        return RGBColor(
            r: trimmedMean(&rs),
            g: trimmedMean(&gs),
            b: trimmedMean(&bs)
        )
    }

    private static func applyMatteUnlocked(
        srcBase: UnsafePointer<UInt8>,
        srcBytesPerRow: Int,
        dstBase: UnsafeMutablePointer<UInt8>,
        dstBytesPerRow: Int,
        width: Int,
        height: Int,
        backdrop: RGBColor
    ) {
        let inv255: Float = 1.0 / 255.0
        let isGreen = isGreenScreenBackdrop(backdrop)

        if isGreen {
            let bgGreenExcess = max(backdrop.g - max(backdrop.r, backdrop.b), 0.25)
            let bgSum = max(backdrop.r + backdrop.g + backdrop.b, 0.001)
            let bgNR = backdrop.r / bgSum
            let bgNG = backdrop.g / bgSum
            let bgNB = backdrop.b / bgSum

            let excessLow: Float = 0.055
            let excessHigh: Float = min(0.30, max(0.18, bgGreenExcess * 0.36))

            for y in 0..<height {
                let srcRow = srcBase.advanced(by: y * srcBytesPerRow)
                let dstRow = dstBase.advanced(by: y * dstBytesPerRow)

                for x in 0..<width {
                    let px = x * 4
                    let b = Float(srcRow[px]) * inv255
                    var g = Float(srcRow[px + 1]) * inv255
                    let r = Float(srcRow[px + 2]) * inv255

                    let rbMax = max(r, b)
                    let greenExcess = g - rbMax

                    let alpha: Float
                    if greenExcess <= 0.045 {
                        alpha = 1.0
                    } else {
                        let excessAlpha = 1.0 - smoothstep(edge0: excessLow, edge1: excessHigh, x: greenExcess)
                        if greenExcess > 0.09 && g > 0.14 {
                            let pxSum = max(r + g + b, 0.001)
                            let dr = (r / pxSum) - bgNR
                            let dg = (g / pxSum) - bgNG
                            let db = (b / pxSum) - bgNB
                            let chromaDist = sqrt(dr * dr + dg * dg + db * db)
                            let chromaAlpha = smoothstep(edge0: 0.14, edge1: 0.30, x: chromaDist)
                            alpha = min(excessAlpha, chromaAlpha)
                        } else {
                            alpha = excessAlpha
                        }
                    }

                    if alpha <= 0.002 {
                        dstRow[px] = 0
                        dstRow[px + 1] = 0
                        dstRow[px + 2] = 0
                        dstRow[px + 3] = 0
                    } else {
                        // Green spill suppression on foreground & feathered edge pixels
                        if g > rbMax {
                            let spill = g - rbMax
                            let targetG = rbMax * 0.96 + (r + b) * 0.02
                            let strength: Float = alpha < 0.98 ? 1.0 : min(1.0, spill / 0.06)
                            g = g + (targetG - g) * strength
                        }

                        let aByte = UInt8(max(0, min(255, Int((alpha * 255.0).rounded()))))
                        let bByte = min(aByte, UInt8(max(0, min(255, Int((b * alpha * 255.0).rounded())))))
                        let gByte = min(aByte, UInt8(max(0, min(255, Int((g * alpha * 255.0).rounded())))))
                        let rByte = min(aByte, UInt8(max(0, min(255, Int((r * alpha * 255.0).rounded())))))

                        dstRow[px] = bByte
                        dstRow[px + 1] = gByte
                        dstRow[px + 2] = rByte
                        dstRow[px + 3] = aByte
                    }
                }
            }
        } else {
            // General solid-backdrop fallback using Euclidean RGB distance + soft feathering
            let bgR = backdrop.r
            let bgG = backdrop.g
            let bgB = backdrop.b

            for y in 0..<height {
                let srcRow = srcBase.advanced(by: y * srcBytesPerRow)
                let dstRow = dstBase.advanced(by: y * dstBytesPerRow)

                for x in 0..<width {
                    let px = x * 4
                    let b = Float(srcRow[px]) * inv255
                    let g = Float(srcRow[px + 1]) * inv255
                    let r = Float(srcRow[px + 2]) * inv255

                    let dr = r - bgR
                    let dg = g - bgG
                    let db = b - bgB
                    let dist = sqrt(dr * dr + dg * dg + db * db)
                    let alpha = smoothstep(edge0: 0.08, edge1: 0.22, x: dist)

                    if alpha <= 0.002 {
                        dstRow[px] = 0
                        dstRow[px + 1] = 0
                        dstRow[px + 2] = 0
                        dstRow[px + 3] = 0
                    } else {
                        let aByte = UInt8(max(0, min(255, Int((alpha * 255.0).rounded()))))
                        let bByte = min(aByte, UInt8(max(0, min(255, Int((b * alpha * 255.0).rounded())))))
                        let gByte = min(aByte, UInt8(max(0, min(255, Int((g * alpha * 255.0).rounded())))))
                        let rByte = min(aByte, UInt8(max(0, min(255, Int((r * alpha * 255.0).rounded())))))

                        dstRow[px] = bByte
                        dstRow[px + 1] = gByte
                        dstRow[px + 2] = rByte
                        dstRow[px + 3] = aByte
                    }
                }
            }
        }
    }

    private static func trimmedMean(_ values: inout [Float]) -> Float {
        guard !values.isEmpty else { return 0 }
        values.sort()
        let count = values.count
        if count <= 4 {
            return values[count / 2]
        }
        let trim = count / 5
        let slice = values[trim..<(count - trim)]
        guard !slice.isEmpty else {
            return values[count / 2]
        }
        var sum: Float = 0
        for value in slice {
            sum += value
        }
        return sum / Float(slice.count)
    }

    private static func smoothstep(edge0: Float, edge1: Float, x: Float) -> Float {
        guard edge1 > edge0 else {
            return x >= edge1 ? 1.0 : 0.0
        }
        let t = max(0.0, min(1.0, (x - edge0) / (edge1 - edge0)))
        return t * t * (3.0 - 2.0 * t)
    }
}

// MARK: - Dual-Engine Matte & Transparent HEVC Cache Actor

/// Downloads remote interactive cartoon pet clips (MP4), keys out the solid backdrop on-device
/// into hardware-playable transparent `HEVC with Alpha` (`.mov`) assets, and caches them locally.
actor PetVideoAlphaCache {
    static let shared = PetVideoAlphaCache()

    // Share the expensive Vision/HEVC slot across clips, without serializing downloads or MOV copies.
    private static let transcodeGate = VideoTranscodeGate()

    private static func canStartTranscodeNow() async -> Bool {
        #if canImport(UIKit)
        let isBackground = await MainActor.run {
            UIApplication.shared.applicationState == .background
        }
        #else
        let isBackground = false
        #endif
        return VideoTranscodeThermal.shouldStart(
            thermal: ProcessInfo.processInfo.thermalState,
            isBackground: isBackground
        )
    }

    nonisolated static let maxOutputDimension: Int = 512

    private static let minimumValidFileBytes: Int64 = 1024

    private let cacheDirectory: URL
    private let downloader: @Sendable (URL) async throws -> URL
    private var inFlightTasks: [URL: Task<URL, Error>] = [:]
    private var waiterCounts: [URL: Int] = [:]
    private var waiterTokens: [URL: Set<UUID>] = [:]
    private var prewarmTask: Task<Void, Never>?

    init(
        cacheDirectory: URL? = nil,
        downloader: (@Sendable (URL) async throws -> URL)? = nil
    ) {
        if let cacheDirectory {
            self.cacheDirectory = cacheDirectory
        } else {
            let baseCaches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.cacheDirectory = baseCaches.appendingPathComponent("PetInteractiveVideos", isDirectory: true)
        }
        self.downloader = downloader ?? { url in
            try await AuthorizedMediaDownloader.downloadToTemporaryFile(from: url)
        }
        Self.sweepOrphansIfDirectoryExists(in: self.cacheDirectory)
    }

    /// Scales `cropSize` proportionally so `max(width, height) <= maxDimension`, preserving aspect ratio.
    /// Keeps dimensions unchanged when `max(w, h) <= maxDimension` (even-aligned for HEVC), otherwise
    /// scales down and rounds both width and height to even integers `>= 64`.
    nonisolated static func scaledOutputSize(
        for cropSize: CGSize,
        maxDimension: Int = maxOutputDimension
    ) -> CGSize {
        guard cropSize.width > 0, cropSize.height > 0 else {
            return .zero
        }

        let cap = max(64, maxDimension & ~1)
        let w = cropSize.width
        let h = cropSize.height
        let maxSide = max(w, h)

        if maxSide <= CGFloat(cap) {
            let evenW = max(2, min(cap, Int((w / 2.0).rounded()) * 2))
            let evenH = max(2, min(cap, Int((h / 2.0).rounded()) * 2))
            return CGSize(width: evenW, height: evenH)
        }

        let scale = CGFloat(cap) / maxSide
        let evenW = max(64, min(cap, Int(((w * scale) / 2.0).rounded()) * 2))
        let evenH = max(64, min(cap, Int(((h * scale) / 2.0).rounded()) * 2))
        return CGSize(width: evenW, height: evenH)
    }

    nonisolated static func cacheFilename(for remoteURL: URL) -> String {
        PetVideoCacheKey.filename(for: remoteURL)
    }

    nonisolated func cacheFileURL(for remoteURL: URL) -> URL {
        cacheDirectory.appendingPathComponent(Self.cacheFilename(for: remoteURL), isDirectory: false)
    }

    /// Fast cache lookup checking whether a non-empty transparent `.mov` already exists on disk.
    func cachedMovURL(for remoteURL: URL) -> URL? {
        let destination = cacheFileURL(for: remoteURL)
        return Self.isValidCachedFile(at: destination) ? destination : nil
    }

    /// Ensures a transparent `HEVC with Alpha` `.mov` exists on disk for `remoteURL`,
    /// deduplicating concurrent requests for the same URL.
    func prepareTransparentMov(for remoteURL: URL) async throws -> URL {
        if let existing = cachedMovURL(for: remoteURL) {
            return existing
        }
        try Task.checkCancellation()

        let task: Task<URL, Error>
        if let existingTask = inFlightTasks[remoteURL] {
            task = existingTask
        } else {
            let destinationURL = cacheFileURL(for: remoteURL)
            let cacheDir = cacheDirectory
            let downloadClosure = downloader
            waiterTokens[remoteURL] = []
            waiterCounts[remoteURL] = 0
            task = Task<URL, Error> {
                try await Self.buildAndStoreTransparentMov(
                    remoteURL: remoteURL,
                    destinationURL: destinationURL,
                    cacheDirectory: cacheDir,
                    downloader: downloadClosure
                )
            }
            inFlightTasks[remoteURL] = task
        }

        let waiter = UUID()
        waiterTokens[remoteURL, default: []].insert(waiter)
        waiterCounts[remoteURL] = PetVideoCacheInFlight.remaining(
            afterJoining: waiterCounts[remoteURL] ?? 0
        )
        defer { leave(remoteURL, waiter: waiter, task: task) }

        return try await withTaskCancellationHandler {
            let result = try await task.value
            try Task.checkCancellation()
            return result
        } onCancel: {
            Task { await self.leave(remoteURL, waiter: waiter, task: task) }
        }
    }

    private func leave(
        _ remoteURL: URL, waiter: UUID, task: Task<URL, Error>
    ) {
        guard var tokens = waiterTokens[remoteURL],
              tokens.remove(waiter) != nil else { return }
        let remaining = PetVideoCacheInFlight.remaining(
            afterLeaving: waiterCounts[remoteURL] ?? 0
        )
        if PetVideoCacheInFlight.shouldCancel(remaining: remaining) {
            waiterTokens.removeValue(forKey: remoteURL)
            waiterCounts.removeValue(forKey: remoteURL)
            if inFlightTasks[remoteURL] == task {
                inFlightTasks.removeValue(forKey: remoteURL)
                task.cancel()
            }
        } else {
            waiterTokens[remoteURL] = tokens
            waiterCounts[remoteURL] = remaining
        }
    }

    /// Concurrently pre-warms a deduplicated list of clip URLs (e.g., `idle`, `pettingHappy`, `eatingTreat`)
    /// in the background so user interactions switch instantly.
    func prewarm(urls: [URL]) {
        guard !urls.isEmpty else { return }

        var uniqueOrdered: [URL] = []
        var seen: Set<URL> = []
        for url in urls where seen.insert(url).inserted {
            uniqueOrdered.append(url)
        }

        prewarmTask?.cancel()
        prewarmTask = Task(priority: .utility) { [weak self] in
            guard let self else { return }
            await withTaskGroup(of: Void.self) { group in
                for url in uniqueOrdered {
                    group.addTask {
                        guard !Task.isCancelled else { return }
                        if await self.cachedMovURL(for: url) != nil {
                            return
                        }
                        _ = try? await self.prepareTransparentMov(for: url)
                    }
                }
            }
        }
    }

    /// Cancels pending prewarm work and removes all cached transparent `.mov` files.
    func clearCache() {
        prewarmTask?.cancel()
        prewarmTask = nil

        for task in inFlightTasks.values {
            task.cancel()
        }
        inFlightTasks.removeAll()

        let fm = FileManager.default
        guard let contents = try? fm.contentsOfDirectory(
            at: cacheDirectory,
            includingPropertiesForKeys: nil
        ) else {
            return
        }
        for fileURL in contents where fileURL.pathExtension.lowercased() == "mov" {
            try? fm.removeItem(at: fileURL)
        }
    }

    // MARK: - Pipeline Orchestration

    private static func buildAndStoreTransparentMov(
        remoteURL: URL,
        destinationURL: URL,
        cacheDirectory: URL,
        downloader: @Sendable (URL) async throws -> URL
    ) async throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)

        if isValidCachedFile(at: destinationURL) {
            return destinationURL
        }

        let sourceFileURL: URL
        let downloadedTempURL: URL?

        if remoteURL.isFileURL {
            sourceFileURL = remoteURL
            downloadedTempURL = nil
        } else {
            let tempDownload = try await downloader(remoteURL)
            sourceFileURL = tempDownload
            downloadedTempURL = tempDownload
        }

        defer {
            if let downloadedTempURL {
                try? fm.removeItem(at: downloadedTempURL)
            }
        }

        let cacheFileName = destinationURL.deletingPathExtension().lastPathComponent
        let tempOutputURL = cacheDirectory.appendingPathComponent(
            "\(cacheFileName).\(UUID().uuidString).tmp.mov",
            isDirectory: false
        )

        try? fm.removeItem(at: tempOutputURL)
        defer {
            if fm.fileExists(atPath: tempOutputURL.path) {
                try? fm.removeItem(at: tempOutputURL)
            }
        }

        try Task.checkCancellation()

        if await isAlreadyTransparentQuickTimeMov(remoteURL: remoteURL, localFileURL: sourceFileURL) {
            try Task.checkCancellation()
            try fm.copyItem(at: sourceFileURL, to: tempOutputURL)
        } else {
            guard await Self.canStartTranscodeNow() else {
                throw CancellationError()
            }
            try await Self.transcodeGate.run {
                guard await Self.canStartTranscodeNow() else {
                    throw CancellationError()
                }
                let worker = Task.detached(priority: .userInitiated) {
                    try await Self.transcodeToTransparentHEVC(
                        inputURL: sourceFileURL,
                        outputURL: tempOutputURL
                    )
                }
                try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: {
                    worker.cancel()
                }
            }
        }

        guard isValidCachedFile(at: tempOutputURL) else {
            throw PetVideoAlphaCacheError.invalidTranscodedOutput
        }

        do {
            try Task.checkCancellation()
        } catch {
            try? fm.removeItem(at: tempOutputURL)
            throw error
        }

        if fm.fileExists(atPath: destinationURL.path) {
            try? fm.removeItem(at: destinationURL)
        }
        try fm.moveItem(at: tempOutputURL, to: destinationURL)
        evictExcessFiles(in: cacheDirectory, keeping: destinationURL.lastPathComponent)
        return destinationURL
    }

    private static func sweepOrphansIfDirectoryExists(in directory: URL) {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory),
              isDirectory.boolValue else { return }
        sweepOrphans(in: directory)
    }

    private static func sweepOrphans(in directory: URL) {
        let manager = FileManager.default
        guard let urls = try? manager.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.isRegularFileKey]
        ) else { return }
        for url in urls where PetVideoCacheSweep.isOrphan(name: url.lastPathComponent) {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?
                .isRegularFile == true else { continue }
            try? manager.removeItem(at: url)
        }
    }

    private static func evictExcessFiles(in directory: URL, keeping: String) {
        let manager = FileManager.default
        guard let urls = try? manager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [
                .isRegularFileKey, .fileSizeKey, .contentAccessDateKey
            ]
        ) else { return }
        let entries: [PetVideoCacheSweep.Entry] = urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: [
                .isRegularFileKey, .fileSizeKey, .contentAccessDateKey
            ]), values.isRegularFile == true else { return nil }
            return .init(name: url.lastPathComponent,
                         bytes: Int64(values.fileSize ?? 0),
                         accessDate: values.contentAccessDate ?? .distantPast)
        }
        for name in PetVideoCacheSweep.evictionNames(entries: entries, keeping: keeping) {
            try? manager.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    private static func isValidCachedFile(at url: URL) -> Bool {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let fileSize = attributes[.size] as? NSNumber else {
            return false
        }
        return fileSize.int64Value > minimumValidFileBytes
    }

    private static func isAlreadyTransparentQuickTimeMov(
        remoteURL: URL,
        localFileURL: URL
    ) async -> Bool {
        let hasMovExtension = remoteURL.pathExtension.lowercased() == "mov"
            || localFileURL.pathExtension.lowercased() == "mov"
        guard hasMovExtension else { return false }

        let asset = AVURLAsset(url: localFileURL)
        guard let videoTracks = try? await asset.loadTracks(withMediaType: .video),
              let track = videoTracks.first,
              let formatDescriptions = try? await track.load(.formatDescriptions) else {
            return false
        }

        for description in formatDescriptions {
            let subType = CMFormatDescriptionGetMediaSubType(description)
            if subType == kCMVideoCodecType_HEVCWithAlpha {
                return true
            }
            if let containsAlpha = CMFormatDescriptionGetExtension(
                description,
                extensionKey: kCMFormatDescriptionExtension_ContainsAlphaChannel
            ) as? Bool, containsAlpha {
                return true
            }
        }
        return false
    }

    // MARK: - MP4 -> Transparent HEVC (.mov) Transcoder

    private enum FrameStepResult {
        case finished
        case skipped
        case appended(CMTime)
        case failed(Error)
    }

    private static func transcodeToTransparentHEVC(
        inputURL: URL,
        outputURL: URL
    ) async throws {
        var didComplete = false
        var activeReader: AVAssetReader?
        var activeWriter: AVAssetWriter?
        defer {
            if !didComplete {
                if let activeReader, activeReader.status == .reading {
                    activeReader.cancelReading()
                }
                if let activeWriter, activeWriter.status == .writing {
                    activeWriter.cancelWriting()
                }
                if FileManager.default.fileExists(atPath: outputURL.path) {
                    try? FileManager.default.removeItem(at: outputURL)
                }
            }
        }

        try Task.checkCancellation()

        let asset = AVURLAsset(url: inputURL)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard let videoTrack = videoTracks.first else {
            throw PetVideoAlphaCacheError.missingVideoTrack
        }
        let preferredTransform = try await videoTrack.load(.preferredTransform)

        let reader: AVAssetReader
        do {
            reader = try AVAssetReader(asset: asset)
        } catch {
            throw PetVideoAlphaCacheError.readerSetupFailed(error.localizedDescription)
        }
        activeReader = reader

        let readerOutputSettings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ]
        let readerOutput = AVAssetReaderTrackOutput(
            track: videoTrack,
            outputSettings: readerOutputSettings
        )
        readerOutput.alwaysCopiesSampleData = true

        guard reader.canAdd(readerOutput) else {
            throw PetVideoAlphaCacheError.readerSetupFailed("Cannot attach BGRA track output to AVAssetReader.")
        }
        reader.add(readerOutput)

        guard reader.startReading() else {
            throw PetVideoAlphaCacheError.readerSetupFailed(
                reader.error?.localizedDescription ?? "AVAssetReader failed to start."
            )
        }

        // Decode frame 0 to compute deterministic paw-grounded crop rect and output dimensions
        var firstPixelBuffer: CVPixelBuffer?
        var firstPTS: CMTime = .zero
        while firstPixelBuffer == nil {
            try Task.checkCancellation()
            guard let sampleBuffer = readerOutput.copyNextSampleBuffer() else {
                break
            }
            if let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) {
                firstPixelBuffer = imageBuffer
                let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
                firstPTS = pts.isValid ? pts : .zero
            }
        }

        guard let frame0 = firstPixelBuffer else {
            reader.cancelReading()
            throw PetVideoAlphaCacheError.emptyVideoStream
        }

        let frameWidth = CVPixelBufferGetWidth(frame0)
        let frameHeight = CVPixelBufferGetHeight(frame0)
        let frameSize = CGSize(width: frameWidth, height: frameHeight)

        // Probe foreground bounds on a compact <= 512px buffer so large inputs (e.g. 1344x768)
        // avoid full-resolution matting on frame 0 while leaving frame0 pristine for crop+scale.
        let probeSize = Self.scaledOutputSize(for: frameSize, maxDimension: Self.maxOutputDimension)
        let cropRect: CGRect
        if let probeBuffer = cropAndScaleBGRA(
            from: frame0,
            cropRect: CGRect(x: 0, y: 0, width: frameWidth, height: frameHeight),
            outputSize: probeSize,
            using: nil
        ) {
            applyDualEngineMatteInPlace(toBGRA: probeBuffer)
            let probeBox = AdaptiveChromaKeyMatte.foregroundBoundingBox(inBGRA: probeBuffer, alphaThreshold: 24)
            let mappedBox: CGRect?
            if let probeBox, probeSize.width > 0, probeSize.height > 0 {
                let scaleX = CGFloat(frameWidth) / probeSize.width
                let scaleY = CGFloat(frameHeight) / probeSize.height
                mappedBox = CGRect(
                    x: probeBox.origin.x * scaleX,
                    y: probeBox.origin.y * scaleY,
                    width: probeBox.size.width * scaleX,
                    height: probeBox.size.height * scaleY
                )
            } else {
                mappedBox = nil
            }
            cropRect = AdaptiveChromaKeyMatte.computeGroundedCropRect(
                foregroundBox: mappedBox,
                frameSize: frameSize
            )
        } else {
            cropRect = AdaptiveChromaKeyMatte.computeGroundedCropRect(
                foregroundBox: nil,
                frameSize: frameSize
            )
        }

        let outputSize = Self.scaledOutputSize(for: cropRect.size, maxDimension: Self.maxOutputDimension)
        let outputWidth = max(2, Int(outputSize.width) & ~1)
        let outputHeight = max(2, Int(outputSize.height) & ~1)

        let writer: AVAssetWriter
        do {
            writer = try AVAssetWriter(outputURL: outputURL, fileType: .mov)
        } catch {
            reader.cancelReading()
            throw PetVideoAlphaCacheError.writerSetupFailed(error.localizedDescription)
        }
        activeWriter = writer

        let compressionProperties: [String: Any] = [
            AVVideoAverageBitRateKey: 1_100_000,
            kVTCompressionPropertyKey_TargetQualityForAlpha as String: 0.9,
        ]
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.hevcWithAlpha,
            AVVideoWidthKey: outputWidth,
            AVVideoHeightKey: outputHeight,
            AVVideoCompressionPropertiesKey: compressionProperties,
        ]
        let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        writerInput.expectsMediaDataInRealTime = false
        writerInput.transform = preferredTransform

        let sourcePixelBufferAttributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: outputWidth,
            kCVPixelBufferHeightKey as String: outputHeight,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:],
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: writerInput,
            sourcePixelBufferAttributes: sourcePixelBufferAttributes
        )

        guard writer.canAdd(writerInput) else {
            reader.cancelReading()
            throw PetVideoAlphaCacheError.writerSetupFailed("Cannot attach HEVC-with-Alpha video input to AVAssetWriter.")
        }
        writer.add(writerInput)

        guard writer.startWriting() else {
            reader.cancelReading()
            throw PetVideoAlphaCacheError.writerSetupFailed(
                writer.error?.localizedDescription ?? "AVAssetWriter failed to start."
            )
        }
        writer.startSession(atSourceTime: firstPTS)

        // Append frame 0: crop & downscale to <= 512px first, then matte the compact buffer
        try await waitUntilReadyForMoreMediaData(writerInput: writerInput, writer: writer, reader: reader)
        guard let outputFrame0 = cropAndScaleBGRA(
            from: frame0,
            cropRect: cropRect,
            outputSize: outputSize,
            using: adaptor.pixelBufferPool
        ) else {
            reader.cancelReading()
            writer.cancelWriting()
            throw PetVideoAlphaCacheError.pixelBufferAllocationFailed
        }
        applyDualEngineMatteInPlace(toBGRA: outputFrame0)
        guard adaptor.append(outputFrame0, withPresentationTime: firstPTS) else {
            reader.cancelReading()
            writer.cancelWriting()
            throw PetVideoAlphaCacheError.writerFailed(
                writer.error?.localizedDescription ?? "Failed to append initial video frame."
            )
        }

        var lastPTS = firstPTS

        // Stream remaining frames
        frameLoop: while true {
            try Task.checkCancellation()
            try await waitUntilReadyForMoreMediaData(writerInput: writerInput, writer: writer, reader: reader)

            let stepResult: FrameStepResult = autoreleasepool {
                guard let sampleBuffer = readerOutput.copyNextSampleBuffer() else {
                    return .finished
                }
                guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
                    return .skipped
                }

                let rawPTS = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
                let pts: CMTime
                if rawPTS.isValid {
                    if lastPTS.isValid, CMTimeCompare(rawPTS, lastPTS) <= 0 {
                        return .skipped
                    }
                    pts = rawPTS
                } else {
                    pts = CMTimeAdd(lastPTS, CMTime(value: 1, timescale: 24))
                }

                guard let outputBuffer = cropAndScaleBGRA(
                    from: pixelBuffer,
                    cropRect: cropRect,
                    outputSize: outputSize,
                    using: adaptor.pixelBufferPool
                ) else {
                    return .failed(PetVideoAlphaCacheError.pixelBufferAllocationFailed)
                }

                applyDualEngineMatteInPlace(toBGRA: outputBuffer)

                guard adaptor.append(outputBuffer, withPresentationTime: pts) else {
                    return .failed(
                        PetVideoAlphaCacheError.writerFailed(
                            writer.error?.localizedDescription ?? "Failed to append video frame."
                        )
                    )
                }
                return .appended(pts)
            }

            switch stepResult {
            case .finished:
                break frameLoop
            case .skipped:
                continue
            case .appended(let pts):
                lastPTS = pts
            case .failed(let error):
                reader.cancelReading()
                writer.cancelWriting()
                throw error
            }
        }

        if reader.status == .failed {
            writer.cancelWriting()
            throw PetVideoAlphaCacheError.readerFailed(
                reader.error?.localizedDescription ?? "AVAssetReader ended with failure."
            )
        }

        writerInput.markAsFinished()
        await writer.finishWriting()

        guard writer.status == .completed else {
            throw PetVideoAlphaCacheError.writerFailed(
                writer.error?.localizedDescription ?? "AVAssetWriter did not reach completed status (\(writer.status.rawValue))."
            )
        }

        try Task.checkCancellation()
        didComplete = true
    }

    private static func waitUntilReadyForMoreMediaData(
        writerInput: AVAssetWriterInput,
        writer: AVAssetWriter,
        reader: AVAssetReader
    ) async throws {
        while !writerInput.isReadyForMoreMediaData {
            if Task.isCancelled {
                reader.cancelReading()
                writer.cancelWriting()
                throw CancellationError()
            }
            if writer.status == .failed || writer.status == .cancelled {
                reader.cancelReading()
                throw PetVideoAlphaCacheError.writerFailed(
                    writer.error?.localizedDescription ?? "AVAssetWriter stopped accepting media data."
                )
            }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    // MARK: - Dual-Engine Matting (Vision on Device -> Adaptive Chroma Key Fallback)

    private static func applyDualEngineMatteInPlace(toBGRA buffer: CVPixelBuffer) {
        let backdrop = AdaptiveChromaKeyMatte.sampleCornerBackdrop(inBGRA: buffer)
        if VideoTranscodeMatte.preferChroma(
            isGreenScreen: AdaptiveChromaKeyMatte.isGreenScreenBackdrop(backdrop)
        ) {
            AdaptiveChromaKeyMatte.applyMatteInPlace(toBGRA: buffer)
            return
        }
        #if !targetEnvironment(simulator) && canImport(Vision)
        if applyVisionForegroundMatteInPlace(toBGRA: buffer) {
            return
        }
        #endif
        AdaptiveChromaKeyMatte.applyMatteInPlace(toBGRA: buffer)
    }

    #if !targetEnvironment(simulator) && canImport(Vision)
    private static func applyVisionForegroundMatteInPlace(toBGRA buffer: CVPixelBuffer) -> Bool {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cvPixelBuffer: buffer, options: [:])
        do {
            try handler.perform([request])
            guard let observation = request.results?.first,
                  !observation.allInstances.isEmpty else {
                return false
            }

            let maskBuffer = try observation.generateScaledMaskForImage(
                forInstances: observation.allInstances,
                from: handler
            )

            let width = CVPixelBufferGetWidth(buffer)
            let height = CVPixelBufferGetHeight(buffer)
            guard CVPixelBufferGetWidth(maskBuffer) == width,
                  CVPixelBufferGetHeight(maskBuffer) == height else {
                return false
            }

            let maskFormat = CVPixelBufferGetPixelFormatType(maskBuffer)
            guard maskFormat == kCVPixelFormatType_OneComponent32Float
                || maskFormat == kCVPixelFormatType_OneComponent8 else {
                return false
            }

            let backdrop = AdaptiveChromaKeyMatte.sampleCornerBackdrop(inBGRA: buffer)
            let isGreenBackdrop = AdaptiveChromaKeyMatte.isGreenScreenBackdrop(backdrop)

            CVPixelBufferLockBaseAddress(maskBuffer, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(maskBuffer, .readOnly) }

            guard let maskBase = CVPixelBufferGetBaseAddress(maskBuffer) else {
                return false
            }
            let maskBytesPerRow = CVPixelBufferGetBytesPerRow(maskBuffer)

            // Sanity-check that the Vision mask actually contains foreground pixels before mutating `buffer`
            var hasForeground = false
            let stepY = max(1, height / 64)
            let stepX = max(1, width / 64)
            outer: for y in stride(from: 0, to: height, by: stepY) {
                if maskFormat == kCVPixelFormatType_OneComponent32Float {
                    let row = maskBase.advanced(by: y * maskBytesPerRow).assumingMemoryBound(to: Float.self)
                    for x in stride(from: 0, to: width, by: stepX) {
                        if row[x] > 0.08 {
                            hasForeground = true
                            break outer
                        }
                    }
                } else {
                    let row = maskBase.advanced(by: y * maskBytesPerRow).assumingMemoryBound(to: UInt8.self)
                    for x in stride(from: 0, to: width, by: stepX) {
                        if row[x] > 20 {
                            hasForeground = true
                            break outer
                        }
                    }
                }
            }
            guard hasForeground else {
                return false
            }

            CVPixelBufferLockBaseAddress(buffer, [])
            defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

            guard let bgraBase = CVPixelBufferGetBaseAddress(buffer) else {
                return false
            }
            let bgraBytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
            let bgraPtr = bgraBase.assumingMemoryBound(to: UInt8.self)
            let inv255: Float = 1.0 / 255.0

            for y in 0..<height {
                let row = bgraPtr.advanced(by: y * bgraBytesPerRow)
                if maskFormat == kCVPixelFormatType_OneComponent32Float {
                    let maskRow = maskBase.advanced(by: y * maskBytesPerRow).assumingMemoryBound(to: Float.self)
                    for x in 0..<width {
                        let px = x * 4
                        let alpha = max(0.0, min(1.0, maskRow[x]))
                        if alpha <= 0.002 {
                            row[px] = 0
                            row[px + 1] = 0
                            row[px + 2] = 0
                            row[px + 3] = 0
                            continue
                        }

                        let b = Float(row[px]) * inv255
                        var g = Float(row[px + 1]) * inv255
                        let r = Float(row[px + 2]) * inv255

                        if isGreenBackdrop && alpha < 0.98 {
                            let rbMax = max(r, b)
                            if g > rbMax {
                                let targetG = rbMax * 0.96 + (r + b) * 0.02
                                let fringeWeight = min(1.0, (0.98 - alpha) / 0.35 + 0.35)
                                g = g + (targetG - g) * fringeWeight
                            }
                        }

                        let aByte = UInt8(max(0, min(255, Int((alpha * 255.0).rounded()))))
                        let bByte = min(aByte, UInt8(max(0, min(255, Int((b * alpha * 255.0).rounded())))))
                        let gByte = min(aByte, UInt8(max(0, min(255, Int((g * alpha * 255.0).rounded())))))
                        let rByte = min(aByte, UInt8(max(0, min(255, Int((r * alpha * 255.0).rounded())))))

                        row[px] = bByte
                        row[px + 1] = gByte
                        row[px + 2] = rByte
                        row[px + 3] = aByte
                    }
                } else {
                    let maskRow = maskBase.advanced(by: y * maskBytesPerRow).assumingMemoryBound(to: UInt8.self)
                    for x in 0..<width {
                        let px = x * 4
                        let alpha = Float(maskRow[x]) * inv255
                        if alpha <= 0.002 {
                            row[px] = 0
                            row[px + 1] = 0
                            row[px + 2] = 0
                            row[px + 3] = 0
                            continue
                        }

                        let b = Float(row[px]) * inv255
                        var g = Float(row[px + 1]) * inv255
                        let r = Float(row[px + 2]) * inv255

                        if isGreenBackdrop && alpha < 0.98 {
                            let rbMax = max(r, b)
                            if g > rbMax {
                                let targetG = rbMax * 0.96 + (r + b) * 0.02
                                let fringeWeight = min(1.0, (0.98 - alpha) / 0.35 + 0.35)
                                g = g + (targetG - g) * fringeWeight
                            }
                        }

                        let aByte = UInt8(max(0, min(255, Int((alpha * 255.0).rounded()))))
                        let bByte = min(aByte, UInt8(max(0, min(255, Int((b * alpha * 255.0).rounded())))))
                        let gByte = min(aByte, UInt8(max(0, min(255, Int((g * alpha * 255.0).rounded())))))
                        let rByte = min(aByte, UInt8(max(0, min(255, Int((r * alpha * 255.0).rounded())))))

                        row[px] = bByte
                        row[px + 1] = gByte
                        row[px + 2] = rByte
                        row[px + 3] = aByte
                    }
                }
            }

            return true
        } catch {
            return false
        }
    }
    #endif

    // MARK: - Cropped & Scaled BGRA PixelBuffer Copy

    private static func cropAndScaleBGRA(
        from source: CVPixelBuffer,
        cropRect: CGRect,
        outputSize: CGSize,
        using pool: CVPixelBufferPool?
    ) -> CVPixelBuffer? {
        let srcWidth = CVPixelBufferGetWidth(source)
        let srcHeight = CVPixelBufferGetHeight(source)
        guard srcWidth > 0, srcHeight > 0 else { return nil }

        let originX = max(0, min(srcWidth - 1, Int(cropRect.origin.x)))
        let originY = max(0, min(srcHeight - 1, Int(cropRect.origin.y)))
        let cropW = max(2, min(srcWidth - originX, Int(cropRect.width)) & ~1)
        let cropH = max(2, min(srcHeight - originY, Int(cropRect.height)) & ~1)

        let targetW = max(2, Int(outputSize.width.rounded()) & ~1)
        let targetH = max(2, Int(outputSize.height.rounded()) & ~1)

        var outputBuffer: CVPixelBuffer?
        if let pool {
            let status = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &outputBuffer)
            if status != kCVReturnSuccess {
                outputBuffer = nil
            }
        }
        if outputBuffer == nil {
            let attrs: [String: Any] = [
                kCVPixelBufferIOSurfacePropertiesKey as String: [:],
            ]
            let status = CVPixelBufferCreate(
                kCFAllocatorDefault,
                targetW,
                targetH,
                kCVPixelFormatType_32BGRA,
                attrs as CFDictionary,
                &outputBuffer
            )
            guard status == kCVReturnSuccess else {
                return nil
            }
        }

        guard let dst = outputBuffer else {
            return nil
        }

        CVPixelBufferLockBaseAddress(source, .readOnly)
        CVPixelBufferLockBaseAddress(dst, [])
        defer {
            CVPixelBufferUnlockBaseAddress(dst, [])
            CVPixelBufferUnlockBaseAddress(source, .readOnly)
        }

        guard let srcBase = CVPixelBufferGetBaseAddress(source),
              let dstBase = CVPixelBufferGetBaseAddress(dst) else {
            return nil
        }

        let srcBytesPerRow = CVPixelBufferGetBytesPerRow(source)
        let dstBytesPerRow = CVPixelBufferGetBytesPerRow(dst)
        let actualDstW = CVPixelBufferGetWidth(dst)
        let actualDstH = CVPixelBufferGetHeight(dst)

        if cropW == actualDstW && cropH == actualDstH {
            let copyByteCount = actualDstW * 4
            let srcXOffsetBytes = originX * 4
            for y in 0..<actualDstH {
                let srcRow = srcBase.advanced(by: (originY + y) * srcBytesPerRow + srcXOffsetBytes)
                let dstRow = dstBase.advanced(by: y * dstBytesPerRow)
                memcpy(dstRow, srcRow, copyByteCount)
            }
            return dst
        }

        let srcROI = srcBase.advanced(by: originY * srcBytesPerRow + originX * 4)
        var srcVImage = vImage_Buffer(
            data: srcROI,
            height: vImagePixelCount(cropH),
            width: vImagePixelCount(cropW),
            rowBytes: srcBytesPerRow
        )
        var dstVImage = vImage_Buffer(
            data: dstBase,
            height: vImagePixelCount(actualDstH),
            width: vImagePixelCount(actualDstW),
            rowBytes: dstBytesPerRow
        )

        let scaleError = vImageScale_ARGB8888(
            &srcVImage,
            &dstVImage,
            nil,
            vImage_Flags(kvImageNoFlags)
        )
        guard scaleError == kvImageNoError else {
            return nil
        }

        return dst
    }
}
