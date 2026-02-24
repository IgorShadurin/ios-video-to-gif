import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var viewModel = VideoToGifViewModel()
    @State private var purchaseStatusMessage: String?
    @State private var selectedPurchasePlan: PurchasePlan = .monthly
    @State private var isPurchasingPlan = false
    @State private var saveAlertMessage: String?
    @State private var isFileImporterPresented = false
    @State private var pendingStepSelection: VideoToGifViewModel.WorkflowStep?
    @State private var isCreativeControlsExpanded = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        NavigationStack {
            ZStack {
                backgroundLayer

                VStack(spacing: compactVerticalLayout ? 10 : 14) {
                    topBar
                    orbitalStepBar

                    Group {
                        switch viewModel.workflowStep {
                        case .source:
                            sourceStep
                        case .settings:
                            settingsStep
                        case .conversion:
                            conversionStep
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
                .padding(.horizontal, compactVerticalLayout ? 12 : 16)
                .padding(.top, compactVerticalLayout ? 4 : 8)
            }
            .navigationBarHidden(true)
        }
        .sheet(isPresented: $viewModel.isPaywallPresented) {
            paywallSheet
        }
        .fileImporter(
            isPresented: $isFileImporterPresented,
            allowedContentTypes: [.movie, .mpeg4Movie, .quickTimeMovie],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                Task {
                    await viewModel.handleImportedFile(url: url)
                }
            case .failure(let error):
                viewModel.handleImportFailure(error.localizedDescription)
            }
        }
        .onChange(of: viewModel.pickerItem) { _, _ in
            Task {
                await viewModel.handlePickerChange()
            }
        }
        .onChange(of: viewModel.workflowStep) { oldStep, newStep in
            if oldStep != .settings && newStep == .settings {
                isCreativeControlsExpanded = false
            }
        }
        .alert(
            "Change Step?",
            isPresented: Binding(
                get: { pendingStepSelection != nil },
                set: { if !$0 { pendingStepSelection = nil } }
            ),
            presenting: pendingStepSelection
        ) { step in
            Button("Cancel", role: .cancel) {
                pendingStepSelection = nil
            }
            Button("Continue", role: .destructive) {
                applyStepSelection(step)
            }
        } message: { step in
            Text(stepConfirmationMessage(for: step))
        }
        .alert(
            "Save Result",
            isPresented: Binding(
                get: { saveAlertMessage != nil },
                set: { if !$0 { saveAlertMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {
                saveAlertMessage = nil
            }
        } message: {
            Text(saveAlertMessage ?? "")
        }
    }

    private var backgroundLayer: some View {
        ZStack {
            LinearGradient(
                colors: isDarkMode
                    ? [
                        Color(red: 0.06, green: 0.10, blue: 0.20),
                        Color(red: 0.07, green: 0.17, blue: 0.32),
                        Color(red: 0.03, green: 0.07, blue: 0.14)
                    ]
                    : [
                        Color(red: 0.93, green: 0.96, blue: 1.00),
                        Color(red: 0.90, green: 0.95, blue: 1.00),
                        Color(red: 0.96, green: 0.98, blue: 1.00)
                    ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            Circle()
                .fill(Color.cyan.opacity(isDarkMode ? 0.18 : 0.12))
                .frame(width: 280, height: 280)
                .blur(radius: 12)
                .offset(x: 150, y: -240)

            Circle()
                .fill(Color.orange.opacity(isDarkMode ? 0.20 : 0.13))
                .frame(width: 250, height: 250)
                .blur(radius: 18)
                .offset(x: -170, y: 320)
        }
    }

    private var topBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Video to GIF")
                    .font(.system(size: compactVerticalLayout ? 24 : 28, weight: .black, design: .rounded))
                    .foregroundStyle(primaryText)
                Text("Fast local conversion studio")
                    .font(.system(size: compactVerticalLayout ? 12 : 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(primaryTone(0.76))
            }

            Spacer()

            Button {
                viewModel.presentPaywall()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                    Text(viewModel.hasPaidAccess ? "Pro" : "Upgrade")
                }
                .font(.system(size: compactVerticalLayout ? 11 : 12, weight: .bold, design: .rounded))
                .foregroundStyle(Color.white)
                .padding(.horizontal, compactVerticalLayout ? 10 : 12)
                .padding(.vertical, compactVerticalLayout ? 7 : 8)
                .background(upgradeButtonBackground, in: Capsule())
                .overlay(
                    Capsule()
                        .stroke(Color.white.opacity(isDarkMode ? 0.25 : 0.45), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(isDarkMode ? 0.32 : 0.18), radius: 10, y: 4)
            }
        }
    }

    private var orbitalStepBar: some View {
        GeometryReader { proxy in
            let metrics = stepBarMetrics(for: proxy.size.width)

            HStack(spacing: metrics.spacing) {
                ForEach(VideoToGifViewModel.WorkflowStep.allCases, id: \.rawValue) { step in
                    let isCurrent = step == viewModel.workflowStep
                    let isCompleted = step.rawValue < viewModel.workflowStep.rawValue
                    let tint = isCurrent || isCompleted ? Color.orange : primaryTone(0.24)
                    let canGoBackToStep = isCompleted && !viewModel.isConverting

                    if step != .source {
                        Capsule()
                            .fill(tint.opacity(0.6))
                            .frame(height: metrics.lineHeight)
                    }

                    Button {
                        handleStepIndicatorTap(step)
                    } label: {
                        VStack(spacing: 4) {
                            ZStack {
                                Circle()
                                    .fill(tint)
                                    .frame(width: metrics.circleSize, height: metrics.circleSize)
                                Image(systemName: stepIcon(step))
                                    .font(.system(size: metrics.iconSize, weight: .bold))
                                    .foregroundStyle(primaryText)
                            }

                            Text(step.title)
                                .font(.system(size: metrics.labelSize, weight: .bold, design: .rounded))
                                .foregroundStyle((isCurrent || isCompleted) ? primaryText : primaryTone(0.55))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canGoBackToStep)
                }
            }
            .padding(.horizontal, 4)
        }
        .frame(height: compactVerticalLayout ? 74 : 90)
    }

    private var sourceStep: some View {
        ScrollView {
            VStack(spacing: 14) {
                frostedPanel {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Pick your clip")
                            .font(.system(size: 22, weight: .black, design: .rounded))
                            .foregroundStyle(primaryText)

                        Text("Select any video, tune output with simple controls, and generate a GIF on-device.")
                            .font(.system(size: 14, weight: .medium, design: .rounded))
                            .foregroundStyle(primaryTone(0.82))

                        HStack(spacing: 8) {
                            statusPill("Local processing", icon: "lock.shield")
                            statusPill(viewModel.subscriptionStatusText, icon: "crown")
                        }
                    }
                }

                PhotosPicker(
                    selection: $viewModel.pickerItem,
                    matching: .videos,
                    preferredItemEncoding: .compatible,
                    photoLibrary: .shared()
                ) {
                    HStack(spacing: 10) {
                        Image(systemName: "play.rectangle.fill")
                        Text("Import Video")
                    }
                    .font(.system(size: 18, weight: .heavy, design: .rounded))
                    .foregroundStyle(primaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(
                        LinearGradient(
                            colors: [Color.orange, Color.red],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                    )
                }

                Button {
                    isFileImporterPresented = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "folder.badge.plus")
                        Text("Import From Files")
                    }
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(primaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                if let errorMessage = viewModel.errorMessage {
                    errorCard(errorMessage)
                }
            }
            .padding(.bottom, 24)
        }
    }

    private var settingsStep: some View {
        ScrollView {
            VStack(spacing: 14) {
                sourcePreviewDeck

                if viewModel.isLoadingSourceDetails {
                    frostedPanel {
                        VStack(spacing: 10) {
                            ProgressView()
                                .controlSize(.large)
                                .tint(primaryText)
                            Text("Analyzing video")
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .foregroundStyle(primaryText)
                            Text(viewModel.statusMessage)
                                .font(.system(size: 13, weight: .medium, design: .rounded))
                                .foregroundStyle(primaryTone(0.72))
                                .multilineTextAlignment(.center)
                        }
                    }
                }

                if viewModel.sourceMetadata != nil {
                    controlsDeck
                    outputEstimateDeck

                    Button {
                        Task {
                            await viewModel.convert()
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "wand.and.stars")
                            Text("Generate GIF")
                        }
                        .font(.system(size: 18, weight: .black, design: .rounded))
                        .foregroundStyle(Color.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.26, green: 0.72, blue: 0.98),
                                    Color(red: 0.18, green: 0.53, blue: 0.96)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                        )
                    }
                    .disabled(!viewModel.canConvert)

                    if !viewModel.hasPaidAccess && viewModel.isFreeDailyLimitReached {
                        Button {
                            viewModel.presentPaywall()
                        } label: {
                            Text("Unlock More Conversions")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(primaryText)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
                }

                if let errorMessage = viewModel.errorMessage {
                    errorCard(errorMessage)
                }
            }
            .padding(.bottom, 28)
        }
    }

    private var conversionStep: some View {
        ScrollView {
            VStack(spacing: 14) {
                frostedPanel {
                    VStack(spacing: 14) {
                        ZStack {
                            Circle()
                                .stroke(primaryTone(0.2), lineWidth: 10)
                                .frame(width: 120, height: 120)

                            Circle()
                                .trim(from: 0, to: max(0, min(1, viewModel.conversionProgress ?? 0)))
                                .stroke(
                                    AngularGradient(
                                        colors: [Color.orange, Color.cyan, Color.orange],
                                        center: .center
                                    ),
                                    style: StrokeStyle(lineWidth: 10, lineCap: .round)
                                )
                                .rotationEffect(.degrees(-90))
                                .frame(width: 120, height: 120)

                            Text("\(Int(((viewModel.conversionProgress ?? 0) * 100).rounded()))%")
                                .font(.system(size: 22, weight: .black, design: .rounded))
                                .foregroundStyle(primaryText)
                        }

                        Text(viewModel.isConverting ? "Cooking your GIF" : "GIF is ready")
                            .font(.system(size: 20, weight: .black, design: .rounded))
                            .foregroundStyle(primaryText)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .multilineTextAlignment(.center)

                        Text(viewModel.statusMessage)
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundStyle(primaryTone(0.78))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                }

                if let resultSizeText = viewModel.resultSizeText {
                    frostedPanel {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Output")
                                .font(.system(size: 17, weight: .black, design: .rounded))
                                .foregroundStyle(primaryText)

                            HStack {
                                Text("GIF size")
                                    .foregroundStyle(primaryTone(0.8))
                                Spacer()
                                Text(resultSizeText)
                                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                                    .foregroundStyle(primaryText)
                            }

                            Button {
                                Task {
                                    let message = await viewModel.saveGifToPhotoLibrary()
                                    await MainActor.run {
                                        saveAlertMessage = message
                                    }
                                }
                            } label: {
                                Text("Save to Gallery")
                                    .font(.system(size: 16, weight: .black, design: .rounded))
                                    .foregroundStyle(primaryText)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(
                                        LinearGradient(colors: [Color.green, Color.cyan], startPoint: .leading, endPoint: .trailing),
                                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    )
                            }
                            .disabled(!viewModel.canSaveResult)
                        }
                    }
                }

                if let errorMessage = viewModel.errorMessage,
                   !viewModel.isConverting
                {
                    errorCard(errorMessage)
                }
            }
            .padding(.bottom, 24)
        }
    }

    private var sourcePreviewDeck: some View {
        frostedPanel {
            HStack(spacing: 12) {
                Group {
                    if let preview = viewModel.sourcePreviewImage {
                        Image(uiImage: preview)
                            .resizable()
                            .scaledToFill()
                    } else {
                        ZStack {
                            Rectangle().fill(primaryTone(0.09))
                            Image(systemName: "video")
                                .font(.title2)
                                .foregroundStyle(primaryTone(0.68))
                        }
                    }
                }
                .frame(
                    width: compactVerticalLayout ? 104 : 126,
                    height: compactVerticalLayout ? 72 : 82
                )
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 6) {
                    Text("Source")
                        .font(.system(size: 16, weight: .black, design: .rounded))
                        .foregroundStyle(primaryText)
                    if let sourceSummaryText = viewModel.sourceSummaryText {
                        Text(sourceSummaryText)
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(primaryTone(0.76))
                            .lineLimit(2)
                    }
                    if let sourceSizeText = viewModel.sourceSizeText {
                        Text("Size: \(sourceSizeText)")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(primaryTone(0.92))
                    }
                }

                Spacer()
            }
        }
    }

    private var controlsDeck: some View {
        frostedPanel {
            VStack(alignment: .leading, spacing: isCreativeControlsExpanded ? 14 : 6) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isCreativeControlsExpanded.toggle()
                    }
                } label: {
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Creative Controls")
                                .font(.system(size: 18, weight: .black, design: .rounded))
                                .foregroundStyle(primaryText)
                            Text(creativeControlsSummary)
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundStyle(primaryTone(0.78))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }

                        Spacer()

                        Image(systemName: isCreativeControlsExpanded ? "chevron.up.circle.fill" : "chevron.down.circle.fill")
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(Color.orange)
                    }
                }
                .buttonStyle(.plain)

                if isCreativeControlsExpanded {
                    HStack {
                        Text("FPS")
                        Spacer()
                        Stepper(value: $viewModel.framesPerSecond, in: GifConversionPlanner.minFramesPerSecond...GifConversionPlanner.maxFramesPerSecond) {
                            Text("\(viewModel.framesPerSecond)")
                                .monospacedDigit()
                        }
                        .labelsHidden()
                        .tint(.orange)
                    }
                    .foregroundStyle(primaryText)
                    .font(.system(size: 14, weight: .bold, design: .rounded))

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Quality")
                            Spacer()
                            Text(String(format: "%.2f", viewModel.quality))
                        }
                        .foregroundStyle(primaryText)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        Slider(value: $viewModel.quality, in: GifConversionPlanner.minQuality...GifConversionPlanner.maxQuality)
                            .tint(.cyan)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Max Dimension")
                            Spacer()
                            Text("\(viewModel.maxDimension) px")
                        }
                        .foregroundStyle(primaryText)
                        .font(.system(size: 13, weight: .bold, design: .rounded))

                        Slider(
                            value: Binding(
                                get: { Double(viewModel.maxDimension) },
                                set: { viewModel.maxDimension = Int($0.rounded()) }
                            ),
                            in: Double(GifConversionPlanner.minDimension)...Double(GifConversionPlanner.maxDimension),
                            step: 60
                        )
                        .tint(.orange)
                    }

                    Picker("Loop", selection: $viewModel.loopCount) {
                        Text("Infinite").tag(0)
                        ForEach(1..<6, id: \.self) { count in
                            Text("\(count)x").tag(count)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if let validationMessage = viewModel.validationMessage,
                   isCreativeControlsExpanded
                {
                    errorCard(validationMessage)
                }
            }
        }
    }

    private var creativeControlsSummary: String {
        let loopText = viewModel.loopCount == 0 ? "loop ∞" : "loop \(viewModel.loopCount)x"
        return "\(viewModel.framesPerSecond) fps • q\(String(format: "%.2f", viewModel.quality)) • \(viewModel.maxDimension)px • \(loopText)"
    }

    private var outputEstimateDeck: some View {
        frostedPanel {
            VStack(alignment: .leading, spacing: 6) {
                Text("Estimated Output")
                    .font(.system(size: 16, weight: .black, design: .rounded))
                    .foregroundStyle(primaryText)
                if let summary = viewModel.planSummaryText {
                    Text(summary)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(primaryTone(0.78))
                } else {
                    Text("Adjust values until plan becomes valid.")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(primaryTone(0.78))
                }
            }
        }
    }

    private var paywallSheet: some View {
        NavigationStack {
            ZStack {
                LinearGradient(
                    colors: isDarkMode
                        ? [
                            Color(red: 0.08, green: 0.07, blue: 0.18),
                            Color(red: 0.14, green: 0.10, blue: 0.26)
                        ]
                        : [
                            Color(red: 0.95, green: 0.93, blue: 1.00),
                            Color(red: 0.91, green: 0.94, blue: 1.00)
                        ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        frostedPanel {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 10) {
                                    Image(systemName: "crown.fill")
                                        .font(.system(size: 24, weight: .bold))
                                        .foregroundStyle(Color.orange)
                                        .frame(width: 42, height: 42)
                                        .background(Color.orange.opacity(isDarkMode ? 0.2 : 0.22), in: Circle())

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Unlock Creator Access")
                                            .font(.system(size: 24, weight: .black, design: .rounded))
                                            .foregroundStyle(primaryText)
                                        Text("Pick a plan and convert without limits.")
                                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                                            .foregroundStyle(primaryTone(0.76))
                                    }
                                }

                                VStack(alignment: .leading, spacing: 8) {
                                    paywallFeatureRow("infinity", "Unlimited GIF exports")
                                    paywallFeatureRow("sparkles.rectangle.stack", "Local conversion quality controls")
                                    paywallFeatureRow("bolt.shield.fill", "Private on-device workflow")
                                }
                                .padding(.top, 2)
                            }
                        }

                        if viewModel.isSubscriptionProductLoading {
                            HStack(spacing: 10) {
                                ProgressView()
                                    .tint(primaryText)
                                Text("Loading prices...")
                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                                    .foregroundStyle(primaryTone(0.85))
                            }
                            .padding(.horizontal, 4)
                        }

                        VStack(spacing: 10) {
                            ForEach(viewModel.purchasePlans) { item in
                                premiumPlanCard(item, isSelected: selectedPurchasePlan == item.plan)
                            }
                        }

                        Button {
                            guard !isPurchasingPlan else { return }
                            isPurchasingPlan = true
                            purchaseStatusMessage = nil
                            let selectedPlan = selectedPurchasePlan
                            Task {
                                let status = await viewModel.purchase(plan: selectedPlan)
                                await MainActor.run {
                                    purchaseStatusMessage = status
                                    isPurchasingPlan = false
                                }
                            }
                        } label: {
                            HStack(spacing: 10) {
                                if isPurchasingPlan {
                                    ProgressView()
                                        .tint(Color.white)
                                } else {
                                    Image(systemName: "lock.open.fill")
                                }
                                Text(isPurchasingPlan ? "Processing..." : "Continue with \(selectedPurchasePlan.title)")
                            }
                            .font(.system(size: 17, weight: .black, design: .rounded))
                            .foregroundStyle(Color.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(
                                LinearGradient(
                                    colors: [Color(red: 0.99, green: 0.55, blue: 0.08), Color(red: 1.00, green: 0.28, blue: 0.21)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                ),
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .stroke(Color.white.opacity(isDarkMode ? 0.28 : 0.46), lineWidth: 1)
                            )
                        }
                        .disabled(selectedPlanItem?.product == nil || viewModel.isSubscriptionProductLoading || isPurchasingPlan || viewModel.isRestoringPurchases)

                        Button {
                            purchaseStatusMessage = nil
                            Task {
                                let status = await viewModel.restorePurchases()
                                await MainActor.run {
                                    purchaseStatusMessage = status
                                }
                            }
                        } label: {
                            HStack(spacing: 8) {
                                if viewModel.isRestoringPurchases {
                                    ProgressView()
                                        .tint(primaryText)
                                } else {
                                    Image(systemName: "arrow.clockwise.circle.fill")
                                }
                                Text(viewModel.isRestoringPurchases ? "Restoring..." : "Restore Purchases")
                            }
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(primaryText)
                            .padding(.vertical, 12)
                            .frame(maxWidth: .infinity)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .disabled(viewModel.isRestoringPurchases || isPurchasingPlan)

                        HStack(spacing: 14) {
                            Link("Terms", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                            Link("Privacy", destination: URL(string: "https://www.apple.com/legal/privacy/")!)
                        }
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(primaryTone(0.72))
                        .tint(primaryTone(0.72))

                        if let purchaseStatusMessage, !purchaseStatusMessage.isEmpty {
                            frostedPanel {
                                Text(purchaseStatusMessage)
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    .foregroundStyle(primaryTone(0.85))
                            }
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Pro Access")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") {
                        viewModel.dismissPaywall()
                    }
                    .foregroundStyle(primaryText)
                }
            }
            .onAppear {
                if viewModel.purchasePlans.contains(where: { $0.plan == .monthly }) {
                    selectedPurchasePlan = .monthly
                } else if let firstPlan = viewModel.purchasePlans.first?.plan {
                    selectedPurchasePlan = firstPlan
                }
                purchaseStatusMessage = nil
            }
        }
    }

    private func premiumPlanCard(_ item: PurchasePlanPresentation, isSelected: Bool) -> some View {
        let isRecommended = item.plan == .monthly

        return Button {
            selectedPurchasePlan = item.plan
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(planAccent(item.plan).opacity(isDarkMode ? 0.24 : 0.20))
                        .frame(width: 44, height: 44)

                    Image(systemName: planIcon(item.plan))
                        .font(.system(size: 20, weight: .heavy))
                        .foregroundStyle(planAccent(item.plan))
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(item.plan.title)
                            .font(.system(size: 18, weight: .black, design: .rounded))
                            .foregroundStyle(primaryText)

                        if isRecommended {
                            Text("BEST VALUE")
                                .font(.system(size: 10, weight: .black, design: .rounded))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.orange.opacity(isDarkMode ? 0.30 : 0.26), in: Capsule())
                                .foregroundStyle(primaryText)
                        }
                    }

                    Text(item.plan.subtitle)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(primaryTone(0.75))
                        .lineLimit(1)

                    Text(priceText(for: item))
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                        .foregroundStyle(primaryText)
                }

                Spacer()

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(isSelected ? Color.orange : primaryTone(0.25))
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(isSelected ? planAccent(item.plan).opacity(isDarkMode ? 0.16 : 0.12) : Color.clear)
            )
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(isSelected ? planAccent(item.plan).opacity(0.85) : primaryTone(0.18), lineWidth: isSelected ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(isPurchasingPlan || viewModel.isRestoringPurchases)
    }

    private var selectedPlanItem: PurchasePlanPresentation? {
        viewModel.purchasePlans.first { $0.plan == selectedPurchasePlan }
    }

    private func paywallFeatureRow(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Color.orange)
            Text(text)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(primaryTone(0.84))
        }
    }

    private func priceText(for item: PurchasePlanPresentation) -> String {
        guard item.product != nil else {
            return "Price loading..."
        }
        switch item.plan {
        case .weekly:
            return "\(item.displayPrice) per week"
        case .monthly:
            return "\(item.displayPrice) per month"
        case .lifetime:
            return "\(item.displayPrice) one-time"
        }
    }

    private func planAccent(_ plan: PurchasePlan) -> Color {
        switch plan {
        case .weekly:
            return Color(red: 0.16, green: 0.55, blue: 0.98)
        case .monthly:
            return Color(red: 0.98, green: 0.58, blue: 0.10)
        case .lifetime:
            return Color(red: 0.52, green: 0.36, blue: 0.96)
        }
    }

    private func planIcon(_ plan: PurchasePlan) -> String {
        switch plan {
        case .weekly:
            return "calendar"
        case .monthly:
            return "calendar.badge.clock"
        case .lifetime:
            return "infinity.circle"
        }
    }

    private var upgradeButtonBackground: LinearGradient {
        if viewModel.hasPaidAccess {
            return LinearGradient(
                colors: [Color.green.opacity(isDarkMode ? 0.86 : 0.95), Color.teal.opacity(isDarkMode ? 0.78 : 0.90)],
                startPoint: .leading,
                endPoint: .trailing
            )
        }

        return LinearGradient(
            colors: [Color(red: 0.98, green: 0.62, blue: 0.08), Color(red: 0.98, green: 0.33, blue: 0.18)],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    private func stepIcon(_ step: VideoToGifViewModel.WorkflowStep) -> String {
        switch step {
        case .source:
            return "film"
        case .settings:
            return "slider.horizontal.3"
        case .conversion:
            return "sparkles"
        }
    }

    private func handleStepIndicatorTap(_ step: VideoToGifViewModel.WorkflowStep) {
        guard step.rawValue < viewModel.workflowStep.rawValue else { return }
        pendingStepSelection = step
    }

    private func stepConfirmationMessage(for step: VideoToGifViewModel.WorkflowStep) -> String {
        switch step {
        case .source:
            return "Going back to Source will clear the selected video and current conversion progress so you can pick another clip."
        case .settings:
            return "Going back to Settings will keep your selected video and let you change conversion values."
        case .conversion:
            return "Continue to this step?"
        }
    }

    private func applyStepSelection(_ step: VideoToGifViewModel.WorkflowStep) {
        pendingStepSelection = nil
        switch step {
        case .source:
            viewModel.startNewFlow()
        case .settings:
            viewModel.returnToSettings()
        case .conversion:
            break
        }
    }

    private func statusPill(_ text: String, icon: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
            Text(text)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .truncationMode(.tail)
        }
        .font(.system(size: 11, weight: .bold, design: .rounded))
        .foregroundStyle(primaryText)
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(primaryTone(0.12), in: Capsule())
    }

    private func frostedPanel<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(primaryTone(0.13), lineWidth: 1)
            )
    }

    private func errorCard(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
            Text(message)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(primaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.red.opacity(0.35), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var isDarkMode: Bool {
        colorScheme == .dark
    }

    private var compactVerticalLayout: Bool {
        verticalSizeClass == .compact
    }

    private func stepBarMetrics(for width: CGFloat) -> (
        circleSize: CGFloat,
        iconSize: CGFloat,
        labelSize: CGFloat,
        lineHeight: CGFloat,
        spacing: CGFloat
    ) {
        if compactVerticalLayout || width < 340 {
            return (40, 17, 10, 3, 6)
        }

        if width < 380 {
            return (46, 19, 11, 3, 8)
        }

        return (52, 22, 12, 4, 10)
    }

    private var primaryText: Color {
        isDarkMode ? .white : Color(red: 0.08, green: 0.12, blue: 0.20)
    }

    private func primaryTone(_ opacity: Double) -> Color {
        if isDarkMode {
            return Color.white.opacity(opacity)
        }
        return Color.black.opacity(opacity * 0.78)
    }
}
