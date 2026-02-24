import Foundation
import Testing
@testable import CompressionPlanner

struct CompressionPlannerTests {
    private let planner = GifConversionPlanner()
    private let accessPolicy = ConversionAccessPolicy()

    @Test
    func makePlanBuildsExpectedDimensionsAndFrameCount() throws {
        let source = makeSource(duration: 12, width: 1920, height: 1080, fps: 30)
        let settings = GifConversionSettings(
            framesPerSecond: 10,
            quality: 0.8,
            maxDimension: 720,
            clipStartSeconds: 2,
            clipEndSeconds: 8,
            loopCount: 0
        )

        let plan = try planner.makePlan(source: source, settings: settings)

        #expect(plan.renderWidth == 720)
        #expect(plan.renderHeight == 405)
        #expect(plan.effectiveFramesPerSecond == 10)
        #expect(plan.frameCount == 60)
        #expect(plan.frameDelaySeconds == 0.1)
        #expect(plan.clipStartSeconds == 2)
        #expect(plan.clipDurationSeconds == 6)
        #expect(plan.estimatedOutputBytes > 0)
    }

    @Test
    func makePlanRejectsInvalidClipRange() {
        let source = makeSource(duration: 6)
        let settings = GifConversionSettings(
            framesPerSecond: 12,
            quality: 0.7,
            maxDimension: 720,
            clipStartSeconds: 5,
            clipEndSeconds: 4,
            loopCount: 0
        )

        #expect(throws: GifConversionPlannerError.invalidClipRange) {
            try planner.makePlan(source: source, settings: settings)
        }
    }

    @Test
    func makePlanCapsFrameRateBySource() throws {
        let source = makeSource(duration: 5, fps: 24)
        let settings = GifConversionSettings(
            framesPerSecond: 30,
            quality: 0.6,
            maxDimension: 1080,
            clipStartSeconds: 0,
            clipEndSeconds: nil,
            loopCount: 0
        )

        let plan = try planner.makePlan(source: source, settings: settings)

        #expect(plan.effectiveFramesPerSecond == 24)
        #expect(plan.frameCount == 120)
    }

    @Test
    func makePlanRejectsTooManyFrames() {
        let source = makeSource(duration: 20, fps: 30)
        let settings = GifConversionSettings(
            framesPerSecond: 30,
            quality: 0.9,
            maxDimension: 1080,
            clipStartSeconds: 0,
            clipEndSeconds: nil,
            loopCount: 0
        )

        #expect(throws: GifConversionPlannerError.frameCountExceedsLimit(maxAllowed: GifConversionPlanner.maxFrameCount)) {
            try planner.makePlan(source: source, settings: settings)
        }
    }

    @Test
    func makePlanNeverUpscales() throws {
        let source = makeSource(duration: 5, width: 640, height: 360)
        let settings = GifConversionSettings(
            framesPerSecond: 10,
            quality: 0.6,
            maxDimension: 1200,
            clipStartSeconds: 0,
            clipEndSeconds: nil,
            loopCount: 0
        )

        let plan = try planner.makePlan(source: source, settings: settings)

        #expect(plan.renderWidth == 640)
        #expect(plan.renderHeight == 360)
    }

    @Test
    func sourceMatrixProducesValidPlans() throws {
        let sources = GifConversionPlanner.generateSourceCombinations(
            durations: [2, 5, 10],
            resolutions: [(640, 360), (1280, 720), (1920, 1080)],
            frameRates: [24, 30],
            sizes: [2_000_000, 8_000_000]
        )

        #expect(sources.count == 36)

        let settings = GifConversionSettings(
            framesPerSecond: 12,
            quality: 0.7,
            maxDimension: 720,
            clipStartSeconds: 0,
            clipEndSeconds: nil,
            loopCount: 0
        )

        for source in sources {
            let plan = try planner.makePlan(source: source, settings: settings)
            #expect(plan.frameCount >= 1)
            #expect(plan.frameCount <= GifConversionPlanner.maxFrameCount)
            #expect(plan.renderWidth >= 1)
            #expect(plan.renderHeight >= 1)
            #expect(max(plan.renderWidth, plan.renderHeight) <= settings.maxDimension)
        }
    }

    @Test
    func accessPolicyAllowsOneFreeConversionPerDay() {
        let decision = accessPolicy.evaluate(entitlements: SubscriptionEntitlementState())

        #expect(decision.isAllowed)
        #expect(decision.shouldRecordFreeConversion)
        #expect(!decision.requiresPaywall)
    }

    @Test
    func accessPolicyBlocksSecondConversionOnSameDay() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let state = SubscriptionEntitlementState(
            lastFreeConversionAt: now.addingTimeInterval(-3600)
        )
        let decision = accessPolicy.evaluate(entitlements: state, now: now)

        #expect(!decision.isAllowed)
        #expect(!decision.shouldRecordFreeConversion)
        #expect(decision.requiresPaywall)
    }

    @Test
    func accessPolicyAllowsAgainNextDay() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let state = SubscriptionEntitlementState(
            lastFreeConversionAt: now.addingTimeInterval(-86_400)
        )
        let decision = accessPolicy.evaluate(entitlements: state, now: now)

        #expect(decision.isAllowed)
        #expect(decision.shouldRecordFreeConversion)
        #expect(!decision.requiresPaywall)
    }

    @Test
    func accessPolicyUnlocksAfterPurchaseStateTransition() {
        let consumedState = SubscriptionEntitlementState(lastFreeConversionAt: .now)
        let upgraded = accessPolicy.applyingPurchase(plan: .monthly, to: consumedState)
        let decision = accessPolicy.evaluate(entitlements: upgraded)

        #expect(upgraded.hasMonthlySubscription)
        #expect(!upgraded.hasWeeklySubscription)
        #expect(decision.isAllowed)
        #expect(!decision.requiresPaywall)
    }

    @Test
    func accessPolicyRestorePrefersLifetime() {
        let current = SubscriptionEntitlementState(hasWeeklySubscription: true, lastFreeConversionAt: .now)
        let restored = accessPolicy.applyingRestore(restoredPlans: [.weekly, .lifetime], to: current)

        #expect(restored.hasLifetimeAccess)
        #expect(restored.hasActivePaidAccess)
        #expect(accessPolicy.evaluate(entitlements: restored).isAllowed)
    }

    private func makeSource(
        duration: Double = 8,
        width: Int = 1920,
        height: Int = 1080,
        fps: Double = 30,
        sizeBytes: Int64 = 20_000_000
    ) -> SourceVideoProfile {
        SourceVideoProfile(
            durationSeconds: duration,
            width: width,
            height: height,
            nominalFrameRate: fps,
            fileSizeBytes: sizeBytes
        )
    }
}
