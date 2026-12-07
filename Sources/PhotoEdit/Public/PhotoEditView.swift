#if canImport(UIKit)
import SwiftUI
import UIKit

/// iOS純正写真アプリ風の非破壊メディア編集画面（SwiftUI エントリポイント）
public struct PhotoEditView: View {
    private let sourceImage: UIImage
    private let configuration: PhotoEditConfiguration
    private let onComplete: (PhotoEditResult) -> Void
    private let onCancel: () -> Void

    @State private var store: PhotoEditStore
    @State private var previewSourceImage: UIImage?
    @State private var previewImage: UIImage?
    @State private var cropSourceImage: UIImage?
    @State private var filterThumbnails: [FilterThumbnailItem] = []
    @State private var isStraightening: Bool = false
    @State private var isPresentingMarkup: Bool = false
    @State private var isPreparingMarkup: Bool = false
    @State private var isExporting: Bool = false
    @State private var isShowingDiscardDialog: Bool = false
    @State private var isShowingRevertDialog: Bool = false
    @State private var markupBaseImage: UIImage?
    @State private var renderScheduler = PreviewRenderScheduler(engine: .shared)
    @State private var exportTask: Task<Void, Never>?
    private let initialStateSnapshot: PhotoEditState

    private let engine = ImageRenderEngine.shared

    public init(
        image: UIImage,
        initialState: PhotoEditState = .initial,
        configuration: PhotoEditConfiguration = .init(),
        onComplete: @escaping (PhotoEditResult) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.sourceImage = image
        self.configuration = configuration
        self.onComplete = onComplete
        self.onCancel = onCancel
        self.initialStateSnapshot = initialState
        self._store = State(initialValue: PhotoEditStore(
            initialState: initialState,
            initialMode: configuration.initialMode
        ))

        let pixelW = image.cgImage.map { CGFloat($0.width) } ?? (image.size.width * image.scale)
        let pixelH = image.cgImage.map { CGFloat($0.height) } ?? (image.size.height * image.scale)
        let isAlreadyLightweight = image.imageOrientation == .up
            && image.scale == 1.0
            && (configuration.previewMaxDimension <= 0 || max(pixelW, pixelH) <= configuration.previewMaxDimension)

        if isAlreadyLightweight {
            self._previewSourceImage = State(initialValue: image)
            self._previewImage = State(initialValue: initialState.isModified ? nil : image)
            self._cropSourceImage = State(initialValue: initialState.isModified ? nil : image)
        } else {
            self._previewSourceImage = State(initialValue: nil)
            self._previewImage = State(initialValue: nil)
            self._cropSourceImage = State(initialValue: nil)
        }
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // 1. Crop Sub-toolbar (Flip / Rotate 90 / Aspect Ratio Toggle)
                if store.activeMode == .crop {
                    cropTopToolbar
                        .zIndex(1)
                        .transition(.opacity)
                }

                // 2. Main Media Stage
                ZStack {
                    if store.activeMode == .crop {
                        if let cropSourceImage {
                            CropStageView(
                                image: cropSourceImage,
                                crop: Binding(
                                    get: { store.state.crop },
                                    set: { store.state.crop = $0 }
                                ),
                                isStraightening: isStraightening,
                                onCommit: {
                                    store.commitHistory()
                                }
                            )
                        } else {
                            ProgressView()
                                .tint(.white)
                        }
                    } else {
                        if let displayImage = store.isShowingOriginal ? (previewSourceImage ?? previewImage) : previewImage {
                            Image(uiImage: displayImage)
                                .resizable()
                                .scaledToFit()
                                .padding(16)
                                .gesture(
                                    DragGesture(minimumDistance: 0)
                                        .onChanged { _ in
                                            if !store.isShowingOriginal {
                                                store.isShowingOriginal = true
                                            }
                                        }
                                        .onEnded { _ in
                                            store.isShowingOriginal = false
                                        }
                                )
                        } else {
                            ProgressView()
                                .tint(.white)
                        }
                    }

                    // Original / Angle Live Badges
                    VStack {
                        if store.isShowingOriginal {
                            badgeView(String(localized: "badge.original", bundle: .module), color: .white)
                        } else if isStraightening {
                            let deg = Int(round(store.state.crop.straightenDegrees))
                            badgeView((deg > 0 ? "+" : "") + "\(deg)°", color: .yellow)
                        }
                        Spacer()
                    }
                    .padding(.top, 12)
                    .allowsHitTesting(false)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // 3. Bottom Controls Dock
                VStack(spacing: 8) {
                    activeToolPanel

                    ModeTabBar(
                        selectedMode: Binding(
                            get: { store.activeMode },
                            set: { newMode in
                                store.activeMode = newMode
                                if newMode != .crop {
                                    store.isAspectPanelOpen = false
                                }
                                refreshPreview()
                            }
                        ),
                        modes: configuration.availableModes
                    )
                    .padding(.top, 4)
                    .padding(.bottom, 10)
                }
                .background(
                    LinearGradient(
                        colors: [.black.opacity(0), .black.opacity(0.95), .black],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
            .overlay {
                if isExporting {
                    ZStack {
                        Color.black.opacity(0.45)
                            .ignoresSafeArea()
                        ProgressView()
                            .controlSize(.large)
                            .tint(.white)
                    }
                    .transition(.opacity)
                }
            }
            .disabled(isExporting)
            .background(Color.black.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // キャンセル（左端・独立グループ）
                ToolbarItem(placement: .topBarLeading) {
                    if #available(iOS 26.0, *) {
                        Button(role: .cancel) {
                            handleCancelTap()
                        }
                        .disabled(isExporting)
                    } else {
                        Button(String(localized: "action.cancel", bundle: .module), role: .cancel) {
                            handleCancelTap()
                        }
                        .disabled(isExporting)
                    }
                }

                if #available(iOS 26.0, *) {
                    ToolbarSpacer(.fixed, placement: .topBarLeading)
                }

                // Undo / Redo グループ
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button {
                        store.undo()
                        refreshPreview()
                    } label: {
                        Label(String(localized: "action.undo", bundle: .module), systemImage: "arrow.uturn.backward")
                    }
                    .disabled(!store.canUndo || isExporting)

                    Button {
                        store.redo()
                        refreshPreview()
                    } label: {
                        Label(String(localized: "action.redo", bundle: .module), systemImage: "arrow.uturn.forward")
                    }
                    .disabled(!store.canRedo || isExporting)
                }

                // マークアップ（独立グループ）
                if configuration.showsMarkup {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            openMarkupEditor()
                        } label: {
                            Label(String(localized: "action.markup", bundle: .module), systemImage: "pencil.tip.crop.circle")
                        }
                        .disabled(isExporting || isPreparingMarkup)
                    }
                }

                // オリジナルに戻す（入力時に編集情報があった場合のみ・マークアップの右に独立した赤 Prominent ボタン）
                if initialStateSnapshot.isModified {
                    if #available(iOS 26.0, *) {
                        ToolbarSpacer(.fixed, placement: .topBarTrailing)
                    }

                    ToolbarItem(placement: .topBarTrailing) {
                        if #available(iOS 26.0, *) {
                            Button(role: .destructive) {
                                isShowingRevertDialog = true
                            } label: {
                                Label(
                                    String(localized: "revert.confirm", bundle: .module),
                                    systemImage: "arrow.counterclockwise"
                                )
                            }
                            .buttonStyle(.glassProminent)
                            .tint(.red)
                            .disabled(isExporting)
                        } else {
                            Button(role: .destructive) {
                                isShowingRevertDialog = true
                            } label: {
                                Label(
                                    String(localized: "revert.confirm", bundle: .module),
                                    systemImage: "arrow.counterclockwise"
                                )
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.red)
                            .disabled(isExporting)
                        }
                    }
                }

                if #available(iOS 26.0, *) {
                    ToolbarSpacer(.fixed, placement: .topBarTrailing)
                }

                // 完了（確定アクション）
                ToolbarItem(placement: .confirmationAction) {
                    if #available(iOS 26.0, *) {
                        Button(role: .confirm) {
                            exportAndFinish()
                        }
                        .tint(.yellow)
                        .disabled(isExporting)
                    } else {
                        Button(String(localized: "action.done", bundle: .module)) {
                            exportAndFinish()
                        }
                        .fontWeight(.semibold)
                        .tint(.yellow)
                        .disabled(isExporting)
                    }
                }
            }
            .toolbarBackground(.black, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .confirmationDialog(
                String(localized: "discard.title", bundle: .module),
                isPresented: $isShowingDiscardDialog,
                titleVisibility: .visible
            ) {
                Button(String(localized: "discard.confirm", bundle: .module), role: .destructive) {
                    onCancel()
                }
                Button(String(localized: "action.cancel", bundle: .module), role: .cancel) {}
            }
            .confirmationDialog(
                String(localized: "revert.title", bundle: .module),
                isPresented: $isShowingRevertDialog,
                titleVisibility: .visible
            ) {
                Button(String(localized: "revert.confirm", bundle: .module), role: .destructive) {
                    store.reset()
                    refreshPreview()
                }
                Button(String(localized: "action.cancel", bundle: .module), role: .cancel) {}
            }
            .fullScreenCover(isPresented: $isPresentingMarkup) {
                MarkupEditorView(
                    baseImage: markupBaseImage ?? previewSourceImage ?? sourceImage,
                    initialDrawingData: store.state.markupDrawingData,
                    initialReferenceSize: store.state.markupReferenceSize,
                    crop: store.state.crop,
                    sourceImageSize: previewSourceImage?.size ?? sourceImage.size,
                    onComplete: { newDrawingData, newReferenceSize in
                        store.state.markupDrawingData = newDrawingData
                        store.state.markupReferenceSize = newReferenceSize
                        store.commitHistory()
                        isPresentingMarkup = false
                        refreshPreview()
                    },
                    onCancel: {
                        isPresentingMarkup = false
                    }
                )
            }
        }
        .preferredColorScheme(.dark)
        .task {
            await prepareInitialAssets()
        }
        .onDisappear {
            renderScheduler.cancel()
            exportTask?.cancel()
            exportTask = nil
        }
    }

    // MARK: - Subviews

    private var cropTopToolbar: some View {
        HStack {
            HStack(spacing: 16) {
                cropIconButton(
                    symbol: "flip.horizontal",
                    isActive: store.state.crop.isFlippedHorizontally,
                    accessibilityLabel: String(localized: "crop.flip", bundle: .module)
                ) {
                    store.toggleFlipHorizontal()
                }

                cropIconButton(
                    symbol: "rotate.left",
                    isActive: false,
                    accessibilityLabel: "90°"
                ) {
                    store.rotate90CounterClockwise()
                }
            }

            Spacer()

            cropIconButton(
                symbol: "aspectratio",
                isActive: store.isAspectPanelOpen,
                accessibilityLabel: String(localized: "aspect.free", bundle: .module)
            ) {
                withAnimation(.snappy(duration: 0.2)) {
                    store.isAspectPanelOpen.toggle()
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private func cropIconButton(
        symbol: String,
        isActive: Bool,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) -> some View {
        if #available(iOS 26.0, *) {
            Button(action: action) {
                Image(systemName: symbol)
                    .symbolVariant(isActive ? .fill : .none)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .controlSize(.large)
            .accessibilityLabel(accessibilityLabel)
        } else {
            Button(action: action) {
                Image(systemName: symbol)
                    .symbolVariant(isActive ? .fill : .none)
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(Color.white)
                    .frame(width: 46, height: 46)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(accessibilityLabel)
        }
    }

    @ViewBuilder
    private var activeToolPanel: some View {
        switch store.activeMode {
        case .adjust:
            VStack(spacing: 8) {
                toolTitlePill(store.selectedAdjustment.title)

                DialCarouselView(
                    items: AdjustmentKind.allCases.map { kind in
                        DialItemModel(
                            id: kind.rawValue,
                            title: kind.title,
                            systemImageName: kind.systemImageName,
                            value: store.state.adjustments[kind] ?? 0,
                            maxAbsValue: 100,
                            isDisabled: store.state.disabledAdjustments.contains(kind)
                        )
                    },
                    selectedID: store.selectedAdjustment.rawValue,
                    onSelectItem: { id, isToggle in
                        guard let kind = AdjustmentKind(rawValue: id) else { return }
                        if isToggle {
                            store.toggleAdjustmentDisabled(kind)
                            refreshPreview()
                        } else {
                            store.selectedAdjustment = kind
                        }
                    }
                )

                RulerSliderView(
                    value: Binding(
                        get: { store.state.adjustments[store.selectedAdjustment] ?? 0 },
                        set: { newVal in
                            store.setAdjustment(store.selectedAdjustment, value: newVal)
                            refreshPreview()
                        }
                    ),
                    in: -100...100,
                    tickStep: 5,
                    onEditingEnded: { _ in
                        store.commitHistory()
                    }
                )
                .padding(.horizontal, 16)
            }

        case .filters:
            VStack(spacing: 8) {
                toolTitlePill(store.state.filterPreset.title)

                FilterStripView(
                    items: filterThumbnails,
                    selected: Binding(
                        get: { store.state.filterPreset },
                        set: { newPreset in
                            store.state.filterPreset = newPreset
                            refreshPreview()
                            store.commitHistory()
                        }
                    )
                )

                RulerSliderView(
                    value: Binding(
                        get: { store.state.filterIntensity },
                        set: { newVal in
                            store.state.filterIntensity = newVal
                            refreshPreview()
                        }
                    ),
                    in: 0...100,
                    tickStep: 5,
                    snapsToZero: false,
                    onEditingEnded: { _ in
                        store.commitHistory()
                    }
                )
                .padding(.horizontal, 16)
                .opacity(store.state.filterPreset == .original ? 0.3 : 1.0)
                .disabled(store.state.filterPreset == .original)
            }

        case .crop:
            if store.isAspectPanelOpen {
                AspectRatioPanelView(
                    preset: Binding(
                        get: { store.state.crop.aspectRatio },
                        set: { newPreset in
                            let eff = store.state.crop.effectiveSize(for: sourceImage.size)
                            let origRatio = eff.width / max(1, eff.height)
                            store.applyAspectRatio(
                                newPreset,
                                orientation: store.state.crop.aspectOrientation,
                                originalAspectRatio: origRatio
                            )
                        }
                    ),
                    orientation: Binding(
                        get: { store.state.crop.aspectOrientation },
                        set: { newOrient in
                            let eff = store.state.crop.effectiveSize(for: sourceImage.size)
                            let origRatio = eff.width / max(1, eff.height)
                            store.applyAspectRatio(
                                store.state.crop.aspectRatio,
                                orientation: newOrient,
                                originalAspectRatio: origRatio
                            )
                        }
                    )
                )
            } else {
                VStack(spacing: 8) {
                    toolTitlePill(String(localized: "crop.straighten", bundle: .module))

                    DialCarouselView(
                        items: [
                            DialItemModel(
                                id: "straighten",
                                title: String(localized: "crop.straighten", bundle: .module),
                                systemImageName: "dial.low",
                                value: store.state.crop.straightenDegrees,
                                maxAbsValue: 45,
                                unit: "°"
                            )
                        ],
                        selectedID: "straighten",
                        onSelectItem: { _, _ in }
                    )

                    RulerSliderView(
                        value: Binding(
                            get: { store.state.crop.straightenDegrees },
                            set: { newVal in
                                isStraightening = true
                                store.state.crop.straightenDegrees = newVal
                            }
                        ),
                        in: -45...45,
                        tickStep: 1,
                        onEditingEnded: { _ in
                            isStraightening = false
                            store.commitHistory()
                        }
                    )
                    .padding(.horizontal, 16)
                }
            }
        }
    }

    private func toolTitlePill(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Color.white.opacity(0.85))
            .padding(.horizontal, 14)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(0.16))
            )
    }

    private func badgeView(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold).monospacedDigit())
            .foregroundStyle(color)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Capsule().fill(.ultraThinMaterial))
            .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 0.5))
    }

    // MARK: - Rendering

    /// 初期プロキシ生成・初回プレビュー描画・フィルタサムネイル生成を非同期で実行
    private func prepareInitialAssets() async {
        let engine = self.engine
        let source = self.sourceImage
        let maxDim = self.configuration.previewMaxDimension

        let proxy: UIImage
        if let existing = previewSourceImage {
            proxy = existing
        } else {
            let built = await Task.detached(priority: .userInitiated) {
                engine.makePreviewSource(from: source, maxDimension: maxDim)
            }.value
            guard !Task.isCancelled else { return }
            previewSourceImage = built
            proxy = built
        }

        // 初回プレビューを最新状態で描画
        refreshPreview()

        // フィルタサムネイルは軽量プロキシからバックグラウンド生成
        let thumbnails = await Task.detached(priority: .utility) {
            engine.makeFilterThumbnails(from: proxy)
        }.value
        guard !Task.isCancelled else { return }
        filterThumbnails = thumbnails
    }

    private func refreshPreview() {
        guard let proxy = previewSourceImage else { return }
        let request = PreviewRenderScheduler.Request(
            source: proxy,
            state: store.state,
            mode: store.activeMode
        )
        renderScheduler.schedule(request) { mode, rendered in
            if mode == .crop {
                cropSourceImage = rendered
            } else {
                previewImage = rendered
            }
        }
    }

    private func openMarkupEditor() {
        guard !isPreparingMarkup else { return }
        isPreparingMarkup = true
        let engine = self.engine
        let baseSource = previewSourceImage ?? sourceImage
        let maxDim: CGFloat? = previewSourceImage == nil ? configuration.previewMaxDimension : nil
        let stateSnapshot = store.state

        Task {
            let rendered = await Task.detached(priority: .userInitiated) {
                engine.render(
                    source: baseSource,
                    state: stateSnapshot,
                    applyGeometryAndCrop: true,
                    includeMarkup: false,
                    maxDimension: maxDim,
                    usePreviewContext: true
                )
            }.value
            isPreparingMarkup = false
            markupBaseImage = rendered ?? baseSource
            isPresentingMarkup = true
        }
    }

    private func handleCancelTap() {
        if store.state != initialStateSnapshot {
            isShowingDiscardDialog = true
        } else {
            onCancel()
        }
    }

    private func exportAndFinish() {
        guard !isExporting else { return }
        isExporting = true
        renderScheduler.cancel()

        let engine = self.engine
        let source = self.sourceImage
        let stateSnapshot = self.store.state
        let exportMaxDim = self.configuration.exportMaxDimension

        exportTask = Task {
            let finalImage = await Task.detached(priority: .userInitiated) {
                engine.render(
                    source: source,
                    state: stateSnapshot,
                    applyGeometryAndCrop: true,
                    includeMarkup: true,
                    maxDimension: exportMaxDim,
                    usePreviewContext: false
                ) ?? source
            }.value

            guard !Task.isCancelled else { return }
            isExporting = false
            onComplete(PhotoEditResult(image: finalImage, state: stateSnapshot))
        }
    }
}

// MARK: - Latest-Wins Single-Flight Preview Render Scheduler

/// 連続するスライダー操作時に中間フレームを間引き、常に最新状態だけをバックグラウンドでレンダリングするスケジューラ
@MainActor
private final class PreviewRenderScheduler {
    struct Request: Sendable {
        let source: UIImage
        let state: PhotoEditState
        let mode: PhotoEditMode
    }

    private let engine: ImageRenderEngine
    private var pending: Request?
    private var activeTask: Task<Void, Never>?

    nonisolated init(engine: ImageRenderEngine) {
        self.engine = engine
    }

    func schedule(_ request: Request, onRendered: @escaping @MainActor (PhotoEditMode, UIImage) -> Void) {
        pending = request
        guard activeTask == nil else { return }

        activeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.activeTask = nil }

            while let next = self.pending {
                self.pending = nil
                let engine = self.engine
                let rendered: UIImage? = await Task.detached(priority: .userInitiated) {
                    if next.mode == .crop {
                        return engine.render(
                            source: next.source,
                            state: next.state,
                            applyGeometryAndCrop: false,
                            includeMarkup: true,
                            maxDimension: nil,
                            usePreviewContext: true
                        )
                    } else {
                        return engine.render(
                            source: next.source,
                            state: next.state,
                            applyGeometryAndCrop: true,
                            includeMarkup: true,
                            maxDimension: nil,
                            usePreviewContext: true
                        )
                    }
                }.value

                if Task.isCancelled { break }
                if let rendered {
                    onRendered(next.mode, rendered)
                }
            }
        }
    }

    func cancel() {
        pending = nil
        activeTask?.cancel()
        activeTask = nil
    }
}
#endif
