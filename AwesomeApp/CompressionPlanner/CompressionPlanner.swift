import Foundation

public struct SourceVideoProfile: Equatable, Codable, Sendable {
    public var durationSeconds: Double
    public var width: Int
    public var height: Int
    public var nominalFrameRate: Double
    public var fileSizeBytes: Int64

    public init(
        durationSeconds: Double,
        width: Int,
        height: Int,
        nominalFrameRate: Double,
        fileSizeBytes: Int64
    ) {
        self.durationSeconds = durationSeconds
        self.width = width
        self.height = height
        self.nominalFrameRate = nominalFrameRate
        self.fileSizeBytes = fileSizeBytes
    }
}

public struct GifConversionSettings: Equatable, Codable, Sendable {
    public var framesPerSecond: Int
    public var quality: Double
    public var maxDimension: Int
    public var clipStartSeconds: Double
    public var clipEndSeconds: Double?
    public var loopCount: Int

    public init(
        framesPerSecond: Int,
        quality: Double,
        maxDimension: Int,
        clipStartSeconds: Double,
        clipEndSeconds: Double?,
        loopCount: Int
    ) {
        self.framesPerSecond = framesPerSecond
        self.quality = quality
        self.maxDimension = maxDimension
        self.clipStartSeconds = clipStartSeconds
        self.clipEndSeconds = clipEndSeconds
        self.loopCount = loopCount
    }
}

public struct GifConversionPlan: Equatable, Sendable {
    public var renderWidth: Int
    public var renderHeight: Int
    public var effectiveFramesPerSecond: Int
    public var frameCount: Int
    public var frameDelaySeconds: Double
    public var clipStartSeconds: Double
    public var clipDurationSeconds: Double
    public var estimatedOutputBytes: Int64
    public var loopCount: Int
    public var reason: String

    public init(
        renderWidth: Int,
        renderHeight: Int,
        effectiveFramesPerSecond: Int,
        frameCount: Int,
        frameDelaySeconds: Double,
        clipStartSeconds: Double,
        clipDurationSeconds: Double,
        estimatedOutputBytes: Int64,
        loopCount: Int,
        reason: String
    ) {
        self.renderWidth = renderWidth
        self.renderHeight = renderHeight
        self.effectiveFramesPerSecond = effectiveFramesPerSecond
        self.frameCount = frameCount
        self.frameDelaySeconds = frameDelaySeconds
        self.clipStartSeconds = clipStartSeconds
        self.clipDurationSeconds = clipDurationSeconds
        self.estimatedOutputBytes = estimatedOutputBytes
        self.loopCount = loopCount
        self.reason = reason
    }
}

public enum GifConversionPlannerError: Error, Equatable, LocalizedError {
    case invalidSourceDuration
    case invalidSourceDimensions
    case invalidClipRange
    case invalidFramesPerSecond
    case invalidQuality
    case invalidMaxDimension
    case invalidLoopCount
    case frameCountExceedsLimit(maxAllowed: Int)

    public var errorDescription: String? {
        switch self {
        case .invalidSourceDuration:
            return "The source video duration must be greater than zero."
        case .invalidSourceDimensions:
            return "The source video resolution is invalid."
        case .invalidClipRange:
            return "The selected clip range is invalid."
        case .invalidFramesPerSecond:
            return "Frames per second must be between 1 and 30."
        case .invalidQuality:
            return "Quality must be between 0.1 and 1.0."
        case .invalidMaxDimension:
            return "Max dimension must be between 120 and 2160 pixels."
        case .invalidLoopCount:
            return "Loop count must be between 0 and 10."
        case .frameCountExceedsLimit(let maxAllowed):
            return "The selection generates too many GIF frames. Max allowed is \(maxAllowed)."
        }
    }
}

public struct GifConversionPlanner {
    public static let minFramesPerSecond = 1
    public static let maxFramesPerSecond = 30
    public static let minQuality = 0.1
    public static let maxQuality = 1.0
    public static let minDimension = 120
    public static let maxDimension = 2_160
    public static let maxFrameCount = 450

    public init() {}

    public func makePlan(source: SourceVideoProfile, settings: GifConversionSettings) throws -> GifConversionPlan {
        guard source.durationSeconds > 0 else {
            throw GifConversionPlannerError.invalidSourceDuration
        }
        guard source.width > 0, source.height > 0 else {
            throw GifConversionPlannerError.invalidSourceDimensions
        }
        guard (Self.minFramesPerSecond...Self.maxFramesPerSecond).contains(settings.framesPerSecond) else {
            throw GifConversionPlannerError.invalidFramesPerSecond
        }
        guard settings.quality >= Self.minQuality, settings.quality <= Self.maxQuality else {
            throw GifConversionPlannerError.invalidQuality
        }
        guard (Self.minDimension...Self.maxDimension).contains(settings.maxDimension) else {
            throw GifConversionPlannerError.invalidMaxDimension
        }
        guard (0...10).contains(settings.loopCount) else {
            throw GifConversionPlannerError.invalidLoopCount
        }

        let clipStart = max(0, settings.clipStartSeconds)
        let clipEndCandidate = settings.clipEndSeconds ?? source.durationSeconds
        let clipEnd = min(source.durationSeconds, clipEndCandidate)
        guard clipEnd > clipStart else {
            throw GifConversionPlannerError.invalidClipRange
        }

        let clipDuration = clipEnd - clipStart
        let sourceFrameRate = source.nominalFrameRate > 0 ? source.nominalFrameRate : Double(Self.maxFramesPerSecond)
        let effectiveFPS = min(settings.framesPerSecond, max(Self.minFramesPerSecond, Int(sourceFrameRate.rounded(.down))))

        let rawFrameCount = Int((clipDuration * Double(effectiveFPS)).rounded(.up))
        let frameCount = max(1, rawFrameCount)
        guard frameCount <= Self.maxFrameCount else {
            throw GifConversionPlannerError.frameCountExceedsLimit(maxAllowed: Self.maxFrameCount)
        }

        let (renderWidth, renderHeight) = calculateRenderSize(
            sourceWidth: source.width,
            sourceHeight: source.height,
            maxDimension: settings.maxDimension
        )

        let frameDelay = 1 / Double(effectiveFPS)
        let estimatedOutputBytes = estimateOutputBytes(
            width: renderWidth,
            height: renderHeight,
            frameCount: frameCount,
            quality: settings.quality
        )

        return GifConversionPlan(
            renderWidth: renderWidth,
            renderHeight: renderHeight,
            effectiveFramesPerSecond: effectiveFPS,
            frameCount: frameCount,
            frameDelaySeconds: frameDelay,
            clipStartSeconds: clipStart,
            clipDurationSeconds: clipDuration,
            estimatedOutputBytes: estimatedOutputBytes,
            loopCount: settings.loopCount,
            reason: "Trimmed clip, bounded frame rate, and constrained output dimensions"
        )
    }

    public static func generateSourceCombinations(
        durations: [Double],
        resolutions: [(Int, Int)],
        frameRates: [Double],
        sizes: [Int64]
    ) -> [SourceVideoProfile] {
        var outputs: [SourceVideoProfile] = []
        for duration in durations {
            for resolution in resolutions {
                for frameRate in frameRates {
                    for size in sizes {
                        outputs.append(
                            SourceVideoProfile(
                                durationSeconds: duration,
                                width: resolution.0,
                                height: resolution.1,
                                nominalFrameRate: frameRate,
                                fileSizeBytes: size
                            )
                        )
                    }
                }
            }
        }
        return outputs
    }

    private func calculateRenderSize(sourceWidth: Int, sourceHeight: Int, maxDimension: Int) -> (Int, Int) {
        let longestEdge = max(sourceWidth, sourceHeight)
        guard longestEdge > maxDimension else {
            return (sourceWidth, sourceHeight)
        }

        let scale = Double(maxDimension) / Double(longestEdge)
        let width = max(1, Int((Double(sourceWidth) * scale).rounded()))
        let height = max(1, Int((Double(sourceHeight) * scale).rounded()))
        return (width, height)
    }

    private func estimateOutputBytes(width: Int, height: Int, frameCount: Int, quality: Double) -> Int64 {
        let pixelSamples = Double(width * height * frameCount)
        let bytesPerPixelSample = 0.045 + (quality * 0.11)
        return Int64((pixelSamples * bytesPerPixelSample).rounded(.up))
    }
}

public enum PurchasePlan: String, CaseIterable, Codable, Sendable {
    case weekly
    case monthly
    case lifetime
}

public struct SubscriptionEntitlementState: Equatable, Codable, Sendable {
    public var hasWeeklySubscription: Bool
    public var hasMonthlySubscription: Bool
    public var hasLifetimeAccess: Bool
    // Legacy field kept for backward-compatible decoding of older local state.
    public var hasConsumedFreeTrial: Bool
    public var lastFreeConversionAt: Date?

    public init(
        hasWeeklySubscription: Bool = false,
        hasMonthlySubscription: Bool = false,
        hasLifetimeAccess: Bool = false,
        hasConsumedFreeTrial: Bool = false,
        lastFreeConversionAt: Date? = nil
    ) {
        self.hasWeeklySubscription = hasWeeklySubscription
        self.hasMonthlySubscription = hasMonthlySubscription
        self.hasLifetimeAccess = hasLifetimeAccess
        self.hasConsumedFreeTrial = hasConsumedFreeTrial
        self.lastFreeConversionAt = lastFreeConversionAt
    }

    public var hasActivePaidAccess: Bool {
        hasLifetimeAccess || hasWeeklySubscription || hasMonthlySubscription
    }
}

public struct ConversionAccessDecision: Equatable, Sendable {
    public var isAllowed: Bool
    public var shouldRecordFreeConversion: Bool
    public var requiresPaywall: Bool

    public init(isAllowed: Bool, shouldRecordFreeConversion: Bool, requiresPaywall: Bool) {
        self.isAllowed = isAllowed
        self.shouldRecordFreeConversion = shouldRecordFreeConversion
        self.requiresPaywall = requiresPaywall
    }
}

public struct ConversionAccessPolicy {
    public init() {}

    public func evaluate(
        entitlements: SubscriptionEntitlementState,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> ConversionAccessDecision {
        if entitlements.hasActivePaidAccess {
            return ConversionAccessDecision(isAllowed: true, shouldRecordFreeConversion: false, requiresPaywall: false)
        }

        if let lastFreeConversionAt = entitlements.lastFreeConversionAt,
           calendar.isDate(lastFreeConversionAt, inSameDayAs: now)
        {
            return ConversionAccessDecision(isAllowed: false, shouldRecordFreeConversion: false, requiresPaywall: true)
        }

        return ConversionAccessDecision(isAllowed: true, shouldRecordFreeConversion: true, requiresPaywall: false)
    }

    public func recordFreeConversionIfNeeded(
        decision: ConversionAccessDecision,
        current: SubscriptionEntitlementState,
        at now: Date = Date()
    ) -> SubscriptionEntitlementState {
        guard decision.shouldRecordFreeConversion else {
            return current
        }
        var updated = current
        updated.lastFreeConversionAt = now
        // Keep setting the legacy flag for backward compatibility.
        updated.hasConsumedFreeTrial = true
        return updated
    }

    public func applyingPurchase(
        plan: PurchasePlan,
        to current: SubscriptionEntitlementState
    ) -> SubscriptionEntitlementState {
        var updated = current
        switch plan {
        case .weekly:
            updated.hasWeeklySubscription = true
            updated.hasMonthlySubscription = false
        case .monthly:
            updated.hasMonthlySubscription = true
            updated.hasWeeklySubscription = false
        case .lifetime:
            updated.hasLifetimeAccess = true
        }
        return updated
    }

    public func applyingRestore(
        restoredPlans: Set<PurchasePlan>,
        to current: SubscriptionEntitlementState
    ) -> SubscriptionEntitlementState {
        var updated = current
        updated.hasLifetimeAccess = restoredPlans.contains(.lifetime)
        if !updated.hasLifetimeAccess {
            updated.hasMonthlySubscription = restoredPlans.contains(.monthly)
            updated.hasWeeklySubscription = restoredPlans.contains(.weekly) && !updated.hasMonthlySubscription
        }
        return updated
    }
}
