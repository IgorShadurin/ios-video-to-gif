import AVFoundation
import Foundation
import StoreKit

struct VideoMetadata: Equatable {
    let sourceURL: URL
    let durationSeconds: Double
    let fileSizeBytes: Int64
    let width: Int
    let height: Int
    let frameRate: Double
    let preferredTransform: CGAffineTransform

    var sourceProfile: SourceVideoProfile {
        SourceVideoProfile(
            durationSeconds: durationSeconds,
            width: width,
            height: height,
            nominalFrameRate: frameRate,
            fileSizeBytes: fileSizeBytes
        )
    }
}

struct GifDraftSettings: Codable, Equatable {
    var framesPerSecond: Int
    var quality: Double
    var maxDimension: Int
    var clipStartSeconds: Double
    var clipEndSeconds: Double?
    var loopCount: Int

    static let `default` = GifDraftSettings(
        framesPerSecond: 15,
        quality: 0.8,
        maxDimension: 720,
        clipStartSeconds: 0,
        clipEndSeconds: nil,
        loopCount: 0
    )

    func toPlannerSettings() -> GifConversionSettings {
        GifConversionSettings(
            framesPerSecond: framesPerSecond,
            quality: quality,
            maxDimension: maxDimension,
            clipStartSeconds: clipStartSeconds,
            clipEndSeconds: clipEndSeconds,
            loopCount: loopCount
        )
    }
}

extension PurchasePlan {
    var productIdentifier: String {
        switch self {
        case .weekly:
            return "videotogif_weekly"
        case .monthly:
            return "videotogif_monthly"
        case .lifetime:
            return "videotogif_lifetime"
        }
    }

    var title: String {
        switch self {
        case .weekly:
            return "Weekly"
        case .monthly:
            return "Monthly"
        case .lifetime:
            return "Lifetime"
        }
    }

    var subtitle: String {
        switch self {
        case .weekly:
            return "Best for short-term usage"
        case .monthly:
            return "Best value for active creators"
        case .lifetime:
            return "One-time payment, forever access"
        }
    }

    static func from(productIdentifier: String) -> PurchasePlan? {
        switch productIdentifier {
        case PurchasePlan.weekly.productIdentifier:
            return .weekly
        case PurchasePlan.monthly.productIdentifier:
            return .monthly
        case PurchasePlan.lifetime.productIdentifier:
            return .lifetime
        default:
            return nil
        }
    }
}

struct PurchasePlanPresentation: Identifiable {
    let plan: PurchasePlan
    let product: Product?

    var id: PurchasePlan { plan }

    var displayPrice: String {
        product?.displayPrice ?? "Not available"
    }
}

func humanReadableSize(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

func formatSeconds(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0 else {
        return "0.0s"
    }
    return String(format: "%.1fs", seconds)
}
