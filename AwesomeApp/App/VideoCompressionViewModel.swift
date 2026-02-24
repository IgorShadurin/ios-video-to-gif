import Combine
import Foundation
import Photos
import PhotosUI
import StoreKit
import SwiftUI
import UIKit

@MainActor
final class VideoToGifViewModel: ObservableObject {
    enum WorkflowStep: Int, CaseIterable {
        case source = 1
        case settings = 2
        case conversion = 3

        var title: String {
            switch self {
            case .source:
                return "Source"
            case .settings:
                return "Settings"
            case .conversion:
                return "Convert"
            }
        }
    }

    enum PurchaseError: LocalizedError {
        case unavailable
        case pending
        case verificationFailed

        var errorDescription: String? {
            switch self {
            case .unavailable:
                return "Selected plan is not available right now."
            case .pending:
                return "Purchase is pending approval."
            case .verificationFailed:
                return "Unable to verify this purchase."
            }
        }
    }

    @Published var pickerItem: PhotosPickerItem?

    @Published var framesPerSecond: Int {
        didSet {
            persistDraftSettingsIfNeeded()
        }
    }

    @Published var quality: Double {
        didSet {
            persistDraftSettingsIfNeeded()
        }
    }

    @Published var maxDimension: Int {
        didSet {
            persistDraftSettingsIfNeeded()
        }
    }

    @Published var clipStartSeconds: Double {
        didSet {
            normalizeClipRange()
            persistDraftSettingsIfNeeded()
        }
    }

    @Published var useClipEnd: Bool {
        didSet {
            normalizeClipRange()
            persistDraftSettingsIfNeeded()
        }
    }

    @Published var clipEndSeconds: Double {
        didSet {
            normalizeClipRange()
            persistDraftSettingsIfNeeded()
        }
    }

    @Published var loopCount: Int {
        didSet {
            persistDraftSettingsIfNeeded()
        }
    }

    @Published private(set) var workflowStep: WorkflowStep = .source
    @Published private(set) var sourceMetadata: VideoMetadata?
    @Published private(set) var sourcePreviewImage: UIImage?
    @Published private(set) var convertedGifURL: URL?
    @Published private(set) var convertedGifSizeBytes: Int64?

    @Published private(set) var statusMessage: String = "Pick a video from your gallery to begin."
    @Published private(set) var errorMessage: String?
    @Published private(set) var isLoadingSourceDetails: Bool = false
    @Published private(set) var isConverting: Bool = false
    @Published private(set) var conversionProgress: Double?

    @Published var isPaywallPresented: Bool = false
    @Published private(set) var isSubscriptionProductLoading: Bool = false
    @Published private(set) var isRestoringPurchases: Bool = false
    @Published private(set) var subscriptionProducts: [PurchasePlan: Product] = [:]
    @Published private(set) var entitlements: SubscriptionEntitlementState

    private let settingsStore = GifSettingsStore()
    private let metadataInspector = VideoMetadataInspector()
    private let conversionService = GifConversionService()
    private let planner = GifConversionPlanner()
    private let accessPolicy = ConversionAccessPolicy()

    private var isRestoringDraftSettings = false
    private var isNormalizingClipRange = false
    private var activeLoadID = UUID()

    init() {
        let draftSettings = settingsStore.loadDraftSettings()
        self.framesPerSecond = draftSettings.framesPerSecond
        self.quality = draftSettings.quality
        self.maxDimension = draftSettings.maxDimension
        self.clipStartSeconds = draftSettings.clipStartSeconds
        self.useClipEnd = draftSettings.clipEndSeconds != nil
        self.clipEndSeconds = draftSettings.clipEndSeconds ?? 0
        self.loopCount = draftSettings.loopCount
        self.entitlements = settingsStore.loadEntitlements()

        loadProductsIfNeeded()
        refreshEntitlementsFromStoreKit()
    }

    var hasPaidAccess: Bool {
        entitlements.hasActivePaidAccess
    }

    var subscriptionStatusText: String {
        if entitlements.hasLifetimeAccess {
            return "Lifetime unlocked"
        }
        if entitlements.hasMonthlySubscription {
            return "Monthly active"
        }
        if entitlements.hasWeeklySubscription {
            return "Weekly active"
        }
        if isFreeDailyLimitReached {
            return "Daily limit reached"
        }
        return "1 free today"
    }

    var isFreeDailyLimitReached: Bool {
        guard !hasPaidAccess else { return false }
        return accessPolicy.evaluate(entitlements: entitlements).requiresPaywall
    }

    var sourceSummaryText: String? {
        guard let sourceMetadata else { return nil }
        return "\(sourceMetadata.width)x\(sourceMetadata.height) • \(formatSeconds(sourceMetadata.durationSeconds)) • \(Int(sourceMetadata.frameRate.rounded())) fps"
    }

    var sourceSizeText: String? {
        guard let sourceMetadata else { return nil }
        return humanReadableSize(sourceMetadata.fileSizeBytes)
    }

    var resultSizeText: String? {
        guard let convertedGifSizeBytes else { return nil }
        return humanReadableSize(convertedGifSizeBytes)
    }

    var clipDurationRange: ClosedRange<Double> {
        let maxDuration = sourceMetadata?.durationSeconds ?? 0
        return 0...max(maxDuration, 0)
    }

    var planSummaryText: String? {
        guard let sourceMetadata else { return nil }
        guard let settings = currentDraftSettings() else { return nil }
        guard let plan = try? planner.makePlan(source: sourceMetadata.sourceProfile, settings: settings.toPlannerSettings()) else {
            return nil
        }

        let estimate = humanReadableSize(plan.estimatedOutputBytes)
        return "\(plan.frameCount) frames • \(plan.renderWidth)x\(plan.renderHeight) • est \(estimate)"
    }

    var validationMessage: String? {
        guard let sourceMetadata else { return nil }
        guard let settings = currentDraftSettings() else {
            return "Invalid conversion settings."
        }

        do {
            _ = try planner.makePlan(source: sourceMetadata.sourceProfile, settings: settings.toPlannerSettings())
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    var canConvert: Bool {
        sourceMetadata != nil && !isConverting && !isLoadingSourceDetails && validationMessage == nil
    }

    var canSaveResult: Bool {
        convertedGifURL != nil && !isConverting
    }

    var purchasePlans: [PurchasePlanPresentation] {
        PurchasePlan.allCases.map { plan in
            PurchasePlanPresentation(plan: plan, product: subscriptionProducts[plan])
        }
    }

    func handlePickerChange() async {
        guard let pickerItem else { return }

        let loadID = beginSourceLoad()

        do {
            let url = try await resolveSourceURL(from: pickerItem, loadID: loadID)
            try await loadSource(from: url, loadID: loadID)
        } catch {
            handleSourceLoadFailure(error, loadID: loadID)
        }
    }

    func handleImportedFile(url: URL) async {
        let loadID = beginSourceLoad()

        do {
            let localURL = try copyImportedVideoToTemporaryLocation(from: url)
            try await loadSource(from: localURL, loadID: loadID)
        } catch {
            handleSourceLoadFailure(error, loadID: loadID)
        }
    }

    func handleImportFailure(_ message: String) {
        isLoadingSourceDetails = false
        workflowStep = .source
        errorMessage = "File import failed: \(message)"
        statusMessage = "Pick a video from your gallery to begin."
    }

    func convert() async {
        guard !isConverting else { return }
        guard let sourceMetadata else {
            errorMessage = "Pick a source video first."
            workflowStep = .source
            return
        }
        guard let draftSettings = currentDraftSettings() else {
            errorMessage = "Invalid conversion settings."
            return
        }

        let accessDecision = accessPolicy.evaluate(entitlements: entitlements)
        guard accessDecision.isAllowed else {
            isPaywallPresented = true
            errorMessage = "Free limit reached for today. Upgrade to keep converting GIFs."
            return
        }

        let plan: GifConversionPlan
        do {
            plan = try planner.makePlan(source: sourceMetadata.sourceProfile, settings: draftSettings.toPlannerSettings())
        } catch {
            errorMessage = error.localizedDescription
            return
        }

        workflowStep = .conversion
        isConverting = true
        conversionProgress = 0
        convertedGifURL = nil
        convertedGifSizeBytes = nil
        errorMessage = nil
        statusMessage = "Converting video to GIF..."

        do {
            let outputURL = try await conversionService.convert(
                sourceURL: sourceMetadata.sourceURL,
                plan: plan,
                progressHandler: { [weak self] progress in
                    guard let self else { return }
                    Task { @MainActor in
                        self.conversionProgress = progress
                    }
                }
            )

            convertedGifURL = outputURL
            convertedGifSizeBytes = try fileSize(for: outputURL)
            conversionProgress = 1
            statusMessage = "GIF ready."

            if accessDecision.shouldRecordFreeConversion {
                entitlements = accessPolicy.recordFreeConversionIfNeeded(decision: accessDecision, current: entitlements)
                settingsStore.saveEntitlements(entitlements)
            }
        } catch {
            statusMessage = "Conversion failed."
            errorMessage = error.localizedDescription
            conversionProgress = nil
        }

        isConverting = false
    }

    func saveGifToPhotoLibrary() async -> String {
        guard let convertedGifURL else {
            return "No GIF available to save."
        }

        errorMessage = nil
        let authorization = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard authorization == .authorized || authorization == .limited else {
            let message = "Photo Library permission is required to save GIFs."
            errorMessage = message
            return message
        }

        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                let options = PHAssetResourceCreationOptions()
                options.shouldMoveFile = false
                request.addResource(with: .photo, fileURL: convertedGifURL, options: options)
            }
            let message = "GIF saved to Photo Library."
            statusMessage = message
            return message
        } catch {
            let message = "Saving failed: \(error.localizedDescription)"
            errorMessage = message
            return message
        }
    }

    func startNewFlow() {
        guard !isConverting else { return }
        activeLoadID = UUID()
        pickerItem = nil
        sourceMetadata = nil
        sourcePreviewImage = nil
        convertedGifURL = nil
        convertedGifSizeBytes = nil
        conversionProgress = nil
        isLoadingSourceDetails = false
        errorMessage = nil
        statusMessage = "Pick a video from your gallery to begin."
        workflowStep = .source
    }

    func returnToSettings() {
        guard !isConverting else { return }
        workflowStep = sourceMetadata == nil ? .source : .settings
    }

    func presentPaywall() {
        loadProductsIfNeeded()
        isPaywallPresented = true
    }

    func dismissPaywall() {
        isPaywallPresented = false
    }

    func purchase(plan: PurchasePlan) async -> String? {
        guard let product = subscriptionProducts[plan] else {
            return PurchaseError.unavailable.localizedDescription
        }

        do {
            let purchaseResult = try await product.purchase()
            switch purchaseResult {
            case .success(let verification):
                let transaction = try verified(verification)
                entitlements = accessPolicy.applyingPurchase(plan: plan, to: entitlements)
                settingsStore.saveEntitlements(entitlements)
                await transaction.finish()
                isPaywallPresented = false
                statusMessage = "Purchase successful. Access unlocked."
                return nil
            case .pending:
                return PurchaseError.pending.localizedDescription
            case .userCancelled:
                return nil
            @unknown default:
                return "Unknown purchase result."
            }
        } catch {
            return error.localizedDescription
        }
    }

    func restorePurchases() async -> String? {
        if isRestoringPurchases {
            return nil
        }

        isRestoringPurchases = true
        defer { isRestoringPurchases = false }

        do {
            var restoredPlans = Set<PurchasePlan>()
            for await entitlement in Transaction.currentEntitlements {
                let transaction = try verified(entitlement)
                guard transaction.revocationDate == nil else { continue }
                if let expiration = transaction.expirationDate, expiration < Date() {
                    continue
                }
                if let plan = PurchasePlan.from(productIdentifier: transaction.productID) {
                    restoredPlans.insert(plan)
                }
            }

            entitlements = accessPolicy.applyingRestore(restoredPlans: restoredPlans, to: entitlements)
            settingsStore.saveEntitlements(entitlements)

            if entitlements.hasActivePaidAccess {
                isPaywallPresented = false
                return "Purchases restored."
            }
            return "No active purchases were found."
        } catch {
            return error.localizedDescription
        }
    }

    func loadProductsIfNeeded() {
        if isSubscriptionProductLoading || subscriptionProducts.count == PurchasePlan.allCases.count {
            return
        }

        isSubscriptionProductLoading = true

        Task { [weak self] in
            guard let self else { return }
            do {
                let identifiers = PurchasePlan.allCases.map(\.productIdentifier)
                let products = try await Product.products(for: identifiers)
                var mapped: [PurchasePlan: Product] = [:]
                for product in products {
                    if let plan = PurchasePlan.from(productIdentifier: product.id) {
                        mapped[plan] = product
                    }
                }

                await MainActor.run {
                    self.subscriptionProducts = mapped
                    self.isSubscriptionProductLoading = false
                }
            } catch {
                await MainActor.run {
                    self.isSubscriptionProductLoading = false
                }
            }
        }
    }

    private func resolveSourceURL(from pickerItem: PhotosPickerItem, loadID: UUID) async throws -> URL {
        guard let picked = try await pickerItem.loadTransferable(type: PickedVideo.self) else {
            let photoLibraryStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
            if (photoLibraryStatus == .authorized || photoLibraryStatus == .limited),
               let localIdentifier = pickerItem.itemIdentifier,
               let asset = metadataInspector.fetchAsset(localIdentifier: localIdentifier)
            {
                sourcePreviewImage = await metadataInspector.generatePreviewImage(from: asset, maxDimension: 420)
                guard loadID == activeLoadID else { throw CancellationError() }

                if let playableURL = await metadataInspector.requestPlayableURL(for: asset) {
                    return playableURL
                }
            }

            throw MediaInspectionError.noVideoTrack
        }
        return picked.url
    }

    private func beginSourceLoad() -> UUID {
        workflowStep = .settings
        activeLoadID = UUID()

        sourceMetadata = nil
        sourcePreviewImage = nil
        convertedGifURL = nil
        convertedGifSizeBytes = nil
        errorMessage = nil

        isLoadingSourceDetails = true
        statusMessage = "Loading selected video..."
        return activeLoadID
    }

    private func loadSource(from url: URL, loadID: UUID) async throws {
        guard loadID == activeLoadID else { return }

        async let metadataTask = metadataInspector.inspect(url: url)
        if sourcePreviewImage == nil {
            sourcePreviewImage = await metadataInspector.generateFirstFramePreview(from: url, maxDimension: 420)
        }

        let metadata = try await metadataTask
        guard loadID == activeLoadID else { return }

        sourceMetadata = metadata
        isLoadingSourceDetails = false
        statusMessage = "Source ready. Configure GIF settings and convert."

        if !useClipEnd {
            clipEndSeconds = metadata.durationSeconds
        }
        normalizeClipRange()
    }

    private func handleSourceLoadFailure(_ error: Error, loadID: UUID) {
        guard loadID == activeLoadID else { return }
        isLoadingSourceDetails = false
        sourceMetadata = nil
        sourcePreviewImage = nil
        statusMessage = "Failed to load selected video."
        errorMessage = error.localizedDescription
        workflowStep = .source
    }

    private func copyImportedVideoToTemporaryLocation(from url: URL) throws -> URL {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer {
            if isScoped {
                url.stopAccessingSecurityScopedResource()
            }
        }

        let extensionCandidate = url.pathExtension.isEmpty ? "mov" : url.pathExtension
        let destinationURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("imported-\(UUID().uuidString)")
            .appendingPathExtension(extensionCandidate)

        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try FileManager.default.removeItem(at: destinationURL)
        }

        try FileManager.default.copyItem(at: url, to: destinationURL)
        return destinationURL
    }

    private func currentDraftSettings() -> GifDraftSettings? {
        let settings = GifDraftSettings(
            framesPerSecond: min(max(framesPerSecond, GifConversionPlanner.minFramesPerSecond), GifConversionPlanner.maxFramesPerSecond),
            quality: min(max(quality, GifConversionPlanner.minQuality), GifConversionPlanner.maxQuality),
            maxDimension: min(max(maxDimension, GifConversionPlanner.minDimension), GifConversionPlanner.maxDimension),
            clipStartSeconds: 0,
            clipEndSeconds: nil,
            loopCount: min(max(loopCount, 0), 10)
        )
        return settings
    }

    private func persistDraftSettingsIfNeeded() {
        guard !isRestoringDraftSettings else { return }
        guard let settings = currentDraftSettings() else { return }
        settingsStore.saveDraftSettings(settings)
    }

    private func normalizeClipRange() {
        guard !isNormalizingClipRange else { return }
        isNormalizingClipRange = true
        defer { isNormalizingClipRange = false }

        let sourceDuration = sourceMetadata?.durationSeconds ?? max(clipEndSeconds, clipStartSeconds)
        let maxDuration = max(0, sourceDuration)

        clipStartSeconds = min(max(clipStartSeconds, 0), max(0, maxDuration - 0.1))
        clipEndSeconds = min(max(clipEndSeconds, clipStartSeconds + 0.1), maxDuration)

        if !useClipEnd {
            clipEndSeconds = maxDuration
        }
    }

    private func refreshEntitlementsFromStoreKit() {
        Task { [weak self] in
            guard let self else { return }
            do {
                var restoredPlans = Set<PurchasePlan>()
                for await entitlement in Transaction.currentEntitlements {
                    let transaction = try self.verified(entitlement)
                    guard transaction.revocationDate == nil else { continue }
                    if let expiration = transaction.expirationDate, expiration < Date() {
                        continue
                    }
                    if let plan = PurchasePlan.from(productIdentifier: transaction.productID) {
                        restoredPlans.insert(plan)
                    }
                }

                await MainActor.run {
                    self.entitlements = self.accessPolicy.applyingRestore(restoredPlans: restoredPlans, to: self.entitlements)
                    self.settingsStore.saveEntitlements(self.entitlements)
                }
            } catch {
                // Keep locally persisted entitlements if StoreKit sync fails.
            }
        }
    }

    private func verified<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .verified(let safe):
            return safe
        case .unverified:
            throw PurchaseError.verificationFailed
        }
    }

    private func fileSize(for url: URL) throws -> Int64 {
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .fileAllocatedSizeKey])
        return Int64(values.fileSize ?? values.fileAllocatedSize ?? 0)
    }
}
