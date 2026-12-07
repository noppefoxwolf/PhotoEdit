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
    @State private var previewImage: UIImage
    @State private var cropSourceImage: UIImage
    @State private var filterThumbnails: [FilterThumbnailItem] = []
    @State private var isStraightening: Bool = false
    @State private var isPresentingMarkup: Bool = false
    @State private var markupBaseImage: UIImage?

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
        self._store = State(initialValue: PhotoEditStore(
            initialState: initialState,
            initialMode: configuration.initialMode
        ))
        self._previewImage = State(initialValue: image)
        self._cropSourceImage = State(initialValue: image)
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // 1. Crop Sub-toolbar (Flip / Rotate 90 / Aspect Ratio Toggle)
                if store.activeMode == .crop {
                    cropTopToolbar
                        .transition(.opacity)
                }

                // 2. Main Media Stage
                ZStack {
                    if store.activeMode == .crop {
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
                        Image(uiImage: store.isShowingOriginal ? sourceImage : previewImage)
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
            .background(Color.black.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // キャンセル（左端・独立グループ）
                ToolbarItem(placement: .topBarLeading) {
                    if #available(iOS 26.0, *) {
                        Button(role: .cancel) {
                            onCancel()
                        }
                    } else {
                        Button(String(localized: "action.cancel", bundle: .module), role: .cancel) {
                            onCancel()
                        }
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
                    .disabled(!store.canUndo)

                    Button {
                        store.redo()
                        refreshPreview()
                    } label: {
                        Label(String(localized: "action.redo", bundle: .module), systemImage: "arrow.uturn.forward")
                    }
                    .disabled(!store.canRedo)
                }

                // マークアップ（追加ツールグループ）
                if configuration.showsMarkup {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            markupBaseImage = engine.render(
                                source: sourceImage,
                                state: store.state,
                                applyGeometryAndCrop: true,
                                includeMarkup: false,
                                maxDimension: 1400
                            ) ?? sourceImage
                            isPresentingMarkup = true
                        } label: {
                            Label(String(localized: "action.markup", bundle: .module), systemImage: "pencil.tip.crop.circle")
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
                    } else {
                        Button(String(localized: "action.done", bundle: .module)) {
                            exportAndFinish()
                        }
                        .fontWeight(.semibold)
                        .tint(.yellow)
                    }
                }
            }
            .toolbarBackground(.black, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .fullScreenCover(isPresented: $isPresentingMarkup) {
                MarkupEditorView(
                    baseImage: markupBaseImage ?? sourceImage,
                    initialDrawingData: store.state.markupDrawingData,
                    initialReferenceSize: store.state.markupReferenceSize,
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
        .onAppear {
            filterThumbnails = engine.makeFilterThumbnails(from: sourceImage)
            refreshPreview()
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
        .frame(height: 44)
    }

    private func cropIconButton(
        symbol: String,
        isActive: Bool,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .symbolVariant(isActive ? .fill : .none)
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(Color.white)
                .frame(width: 44, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }

    @ViewBuilder
    private var activeToolPanel: some View {
        switch store.activeMode {
        case .adjust:
            VStack(spacing: 4) {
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

                Text(store.selectedAdjustment.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.55))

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
            VStack(spacing: 4) {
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

                Text(store.state.filterPreset.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.55))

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
                VStack(spacing: 4) {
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

                    Text(String(localized: "crop.straighten", bundle: .module))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.55))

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

    private func refreshPreview() {
        let stateSnapshot = store.state
        if store.activeMode == .crop {
            if let rendered = engine.render(
                source: sourceImage,
                state: stateSnapshot,
                applyGeometryAndCrop: false,
                includeMarkup: false,
                maxDimension: 1400
            ) {
                cropSourceImage = rendered
            }
        } else {
            if let rendered = engine.render(
                source: sourceImage,
                state: stateSnapshot,
                applyGeometryAndCrop: true,
                includeMarkup: true,
                maxDimension: 1400
            ) {
                previewImage = rendered
            }
        }
    }

    private func exportAndFinish() {
        let finalImage = engine.render(
            source: sourceImage,
            state: store.state,
            applyGeometryAndCrop: true,
            includeMarkup: true,
            maxDimension: nil
        ) ?? sourceImage

        onComplete(PhotoEditResult(image: finalImage, state: store.state))
    }
}
#endif
