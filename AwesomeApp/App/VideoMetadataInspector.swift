import AVFoundation
import Foundation
import Photos
import UIKit

struct VideoMetadataInspector {
    private let imageManager = PHImageManager.default()

    func fetchAsset(localIdentifier: String) -> PHAsset? {
        let results = PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil)
        return results.firstObject
    }

    func generatePreviewImage(from asset: PHAsset, maxDimension: CGFloat) async -> UIImage? {
        let options = PHImageRequestOptions()
        options.deliveryMode = .fastFormat
        options.resizeMode = .fast
        options.isSynchronous = false
        options.isNetworkAccessAllowed = true

        let targetSize = CGSize(width: maxDimension, height: maxDimension)

        return await withCheckedContinuation { (continuation: CheckedContinuation<UIImage?, Never>) in
            var isResolved = false
            imageManager.requestImage(for: asset, targetSize: targetSize, contentMode: .aspectFit, options: options) { image, info in
                guard !isResolved else { return }
                if let isCancelled = info?[PHImageCancelledKey] as? Bool, isCancelled {
                    isResolved = true
                    continuation.resume(returning: nil)
                    return
                }
                if info?[PHImageErrorKey] != nil {
                    isResolved = true
                    continuation.resume(returning: nil)
                    return
                }
                if let image {
                    isResolved = true
                    continuation.resume(returning: image)
                }
            }
        }
    }

    func requestPlayableURL(for asset: PHAsset) async -> URL? {
        let options = PHVideoRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = true

        return await withCheckedContinuation { (continuation: CheckedContinuation<URL?, Never>) in
            imageManager.requestAVAsset(forVideo: asset, options: options) { avAsset, _, _ in
                let url = (avAsset as? AVURLAsset)?.url
                continuation.resume(returning: url)
            }
        }
    }

    func inspect(url: URL) async throws -> VideoMetadata {
        let asset = AVURLAsset(url: url)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard let videoTrack = videoTracks.first else {
            throw MediaInspectionError.noVideoTrack
        }

        async let durationValue = asset.load(.duration)
        async let naturalSizeValue = videoTrack.load(.naturalSize)
        async let preferredTransformValue = videoTrack.load(.preferredTransform)
        async let nominalFrameRateValue = videoTrack.load(.nominalFrameRate)

        let durationSeconds = try await durationValue.seconds
        let naturalSize = try await naturalSizeValue
        let preferredTransform = try await preferredTransformValue
        let nominalFrameRateRaw = try await nominalFrameRateValue

        let transformedRect = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform)
        let width = max(1, Int(abs(transformedRect.width).rounded()))
        let height = max(1, Int(abs(transformedRect.height).rounded()))

        let frameRate = nominalFrameRateRaw > 0 ? Double(nominalFrameRateRaw) : 30

        let values = try url.resourceValues(forKeys: [.fileSizeKey, .fileAllocatedSizeKey])
        let fileSize = Int64(values.fileSize ?? values.fileAllocatedSize ?? 0)

        return VideoMetadata(
            sourceURL: url,
            durationSeconds: durationSeconds,
            fileSizeBytes: fileSize,
            width: width,
            height: height,
            frameRate: frameRate,
            preferredTransform: preferredTransform
        )
    }

    func generateFirstFramePreview(from url: URL, maxDimension: CGFloat) async -> UIImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxDimension, height: maxDimension)
        generator.requestedTimeToleranceAfter = .positiveInfinity
        generator.requestedTimeToleranceBefore = .positiveInfinity

        return await withCheckedContinuation { (continuation: CheckedContinuation<UIImage?, Never>) in
            generator.generateCGImageAsynchronously(for: .zero) { image, _, _ in
                guard let image else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: UIImage(cgImage: image))
            }
        }
    }
}

enum MediaInspectionError: LocalizedError {
    case noVideoTrack

    var errorDescription: String? {
        switch self {
        case .noVideoTrack:
            return "The selected file does not contain a readable video track."
        }
    }
}
