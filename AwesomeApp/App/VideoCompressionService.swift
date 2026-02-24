import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers
import CoreImage

enum GifConversionServiceError: LocalizedError {
    case cannotCreateDestination
    case cannotRenderFrame
    case failedFinalize
    case sourceDurationUnavailable

    var errorDescription: String? {
        switch self {
        case .cannotCreateDestination:
            return "Failed to create GIF output destination."
        case .cannotRenderFrame:
            return "A GIF frame could not be rendered from the selected clip."
        case .failedFinalize:
            return "GIF export failed while finalizing the output file."
        case .sourceDurationUnavailable:
            return "Unable to load source duration for this video."
        }
    }
}

final class GifConversionService {
    private let ciContext = CIContext(options: nil)

    func convert(
        sourceURL: URL,
        plan: GifConversionPlan,
        progressHandler: ((Double) -> Void)? = nil
    ) async throws -> URL {
        let outputURL = makeOutputURL()
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: outputURL.path) {
            try? fileManager.removeItem(at: outputURL)
        }

        do {
            let asset = AVURLAsset(url: sourceURL)
            let duration = try await asset.load(.duration)
            guard duration.seconds > 0 else {
                throw GifConversionServiceError.sourceDurationUnavailable
            }

            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            // Use precise sampling times so output motion is smooth and does not
            // jump between sparse keyframes in long GOP source videos.
            generator.requestedTimeToleranceAfter = .zero
            generator.requestedTimeToleranceBefore = .zero

            guard let destination = CGImageDestinationCreateWithURL(
                outputURL as CFURL,
                UTType.gif.identifier as CFString,
                plan.frameCount,
                nil
            ) else {
                throw GifConversionServiceError.cannotCreateDestination
            }

            let gifProperties: [CFString: Any] = [
                kCGImagePropertyGIFDictionary: [
                    kCGImagePropertyGIFLoopCount: plan.loopCount
                ]
            ]
            CGImageDestinationSetProperties(destination, gifProperties as CFDictionary)

            for frameIndex in 0..<plan.frameCount {
                try Task.checkCancellation()

                let nextSeconds = plan.clipStartSeconds + (Double(frameIndex) * plan.frameDelaySeconds)
                let clampedSeconds = min(max(0, nextSeconds), max(0, duration.seconds - 0.001))
                let frameTime = CMTime(seconds: clampedSeconds, preferredTimescale: 600)

                let frameImage = try await copyFrame(with: generator, at: frameTime)

                guard let renderedImage = render(image: frameImage, width: plan.renderWidth, height: plan.renderHeight) else {
                    throw GifConversionServiceError.cannotRenderFrame
                }

                let clampedDelay = max(0.02, plan.frameDelaySeconds)
                let frameProperties: [CFString: Any] = [
                    kCGImagePropertyGIFDictionary: [
                        kCGImagePropertyGIFDelayTime: clampedDelay,
                        kCGImagePropertyGIFUnclampedDelayTime: clampedDelay
                    ]
                ]

                CGImageDestinationAddImage(destination, renderedImage, frameProperties as CFDictionary)
                progressHandler?(Double(frameIndex + 1) / Double(plan.frameCount))
            }

            guard CGImageDestinationFinalize(destination) else {
                throw GifConversionServiceError.failedFinalize
            }

            return outputURL
        } catch {
            try? fileManager.removeItem(at: outputURL)
            throw error
        }
    }

    private func render(image: CGImage, width: Int, height: Int) -> CGImage? {
        if image.width == width && image.height == height {
            return image
        }

        let sourceImage = CIImage(cgImage: image)
        let scaleX = CGFloat(width) / CGFloat(image.width)
        let scaleY = CGFloat(height) / CGFloat(image.height)
        let transformed = sourceImage.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
        let rect = CGRect(origin: .zero, size: CGSize(width: width, height: height))
        return ciContext.createCGImage(transformed, from: rect)
    }

    private func makeOutputURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("gif-output-\(UUID().uuidString)")
            .appendingPathExtension("gif")
    }

    private func copyFrame(with generator: AVAssetImageGenerator, at time: CMTime) async throws -> CGImage {
        try await withCheckedThrowingContinuation { continuation in
            generator.generateCGImageAsynchronously(for: time) { image, _, error in
                if let image {
                    continuation.resume(returning: image)
                    return
                }
                continuation.resume(throwing: error ?? GifConversionServiceError.cannotRenderFrame)
            }
        }
    }
}
