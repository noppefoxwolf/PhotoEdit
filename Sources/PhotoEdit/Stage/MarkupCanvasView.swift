#if canImport(UIKit)
import SwiftUI
import PencilKit

/// PencilKit を使ったマークアップ描画レイヤー（PKCanvasView + PKToolPicker）
/// `drawingData` と `referenceSize` は元画像（未回転・未クロップ）座標系で保持し、
/// キャンバス表示時と保存時に `crop` のアフィン変換・逆変換を行う。
public struct MarkupCanvasView: UIViewRepresentable {
    @Binding public var drawingData: Data?
    @Binding public var referenceSize: CGSize?
    public let crop: CropGeometry
    public let sourceImageSize: CGSize?
    public let isActive: Bool
    public let onCommit: () -> Void

    public init(
        drawingData: Binding<Data?>,
        referenceSize: Binding<CGSize?>,
        crop: CropGeometry = .initial,
        sourceImageSize: CGSize? = nil,
        isActive: Bool,
        onCommit: @escaping () -> Void
    ) {
        self._drawingData = drawingData
        self._referenceSize = referenceSize
        self.crop = crop
        self.sourceImageSize = sourceImageSize
        self.isActive = isActive
        self.onCommit = onCommit
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeUIView(context: Context) -> MarkupPKCanvasView {
        let canvas = MarkupPKCanvasView()
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.clipsToBounds = true
        canvas.overrideUserInterfaceStyle = .light
        canvas.drawingPolicy = .anyInput
        canvas.delegate = context.coordinator
        canvas.isUserInteractionEnabled = isActive
        canvas.toolPicker = context.coordinator.toolPicker
        canvas.isToolPickerActive = isActive

        if let data = drawingData, let drawing = try? PKDrawing(data: data) {
            canvas.loadDrawing(
                drawing,
                referenceSize: referenceSize ?? sourceImageSize,
                crop: crop
            )
            context.coordinator.lastSyncedData = data
        }
        return canvas
    }

    public func updateUIView(_ uiView: MarkupPKCanvasView, context: Context) {
        context.coordinator.parent = self
        uiView.isUserInteractionEnabled = isActive
        uiView.isToolPickerActive = isActive

        // 外部からの変更（消去やUndo等）のみ反映し、自身のストロークによる Undo 履歴消失を防ぐ
        if drawingData != context.coordinator.lastSyncedData {
            context.coordinator.isInternalChange = true
            if let data = drawingData, let drawing = try? PKDrawing(data: data) {
                uiView.loadDrawing(
                    drawing,
                    referenceSize: referenceSize ?? sourceImageSize,
                    crop: crop
                )
            } else {
                uiView.clearDrawing()
            }
            context.coordinator.lastSyncedData = drawingData
            context.coordinator.isInternalChange = false
        }
    }

    @MainActor
    public final class Coordinator: NSObject, PKCanvasViewDelegate {
        var parent: MarkupCanvasView
        var isInternalChange = false
        var lastSyncedData: Data?
        let toolPicker = PKToolPicker()

        init(parent: MarkupCanvasView) {
            self.parent = parent
        }

        public func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            guard !isInternalChange else { return }
            if let markupCanvas = canvasView as? MarkupPKCanvasView, markupCanvas.isApplyingExternalDrawing {
                return
            }
            guard canvasView.bounds.width > 0 && canvasView.bounds.height > 0 else { return }

            isInternalChange = true
            if canvasView.drawing.strokes.isEmpty {
                lastSyncedData = nil
                parent.drawingData = nil
            } else {
                let targetRef = parent.sourceImageSize ?? parent.referenceSize ?? canvasView.bounds.size
                let forward = parent.crop.markupTransform(from: targetRef, toCanvasSize: canvasView.bounds.size)
                let inverse = forward.inverted()
                let untransformed = canvasView.drawing.transformed(using: inverse)
                let data = untransformed.dataRepresentation()
                lastSyncedData = data
                parent.drawingData = data
                parent.referenceSize = targetRef
            }
            parent.onCommit()
            isInternalChange = false
        }
    }
}

/// didMoveToWindow での確実な PKToolPicker 表示とリサイズ時の自動スケーリングを行う PKCanvasView サブクラス
@MainActor
public final class MarkupPKCanvasView: PKCanvasView {
    weak var toolPicker: PKToolPicker?
    var isApplyingExternalDrawing: Bool = false
    var isToolPickerActive: Bool = false {
        didSet {
            if window != nil {
                syncToolPicker()
            }
        }
    }

    private var pendingDrawing: PKDrawing?
    private var pendingReferenceSize: CGSize?
    private var pendingCrop: CropGeometry = .initial
    private var lastLayoutSize: CGSize = .zero

    func loadDrawing(_ drawing: PKDrawing, referenceSize: CGSize?, crop: CropGeometry) {
        if bounds.width > 0 && bounds.height > 0 {
            applyTransformedDrawing(drawing, from: referenceSize, crop: crop, to: bounds.size)
            lastLayoutSize = bounds.size
            pendingDrawing = nil
            pendingReferenceSize = nil
        } else {
            pendingDrawing = drawing
            pendingReferenceSize = referenceSize
            pendingCrop = crop
        }
    }

    func clearDrawing() {
        pendingDrawing = nil
        pendingReferenceSize = nil
        isApplyingExternalDrawing = true
        drawing = PKDrawing()
        isApplyingExternalDrawing = false
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        DispatchQueue.main.async { [weak self] in
            self?.syncToolPicker()
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { return }

        if let pending = pendingDrawing {
            applyTransformedDrawing(pending, from: pendingReferenceSize, crop: pendingCrop, to: bounds.size)
            pendingDrawing = nil
            pendingReferenceSize = nil
            lastLayoutSize = bounds.size
            return
        }

        if lastLayoutSize.width > 0, lastLayoutSize.height > 0, lastLayoutSize != bounds.size {
            let current = drawing
            if !current.strokes.isEmpty {
                let sx = bounds.width / lastLayoutSize.width
                let sy = bounds.height / lastLayoutSize.height
                isApplyingExternalDrawing = true
                drawing = current.transformed(using: CGAffineTransform(scaleX: sx, y: sy))
                isApplyingExternalDrawing = false
            }
        }
        lastLayoutSize = bounds.size
    }

    private func applyTransformedDrawing(
        _ source: PKDrawing,
        from refSize: CGSize?,
        crop: CropGeometry,
        to targetSize: CGSize
    ) {
        isApplyingExternalDrawing = true
        if let ref = refSize, ref.width > 0, ref.height > 0 {
            let transform = crop.markupTransform(from: ref, toCanvasSize: targetSize)
            drawing = transform.isIdentity ? source : source.transformed(using: transform)
        } else {
            drawing = source
        }
        isApplyingExternalDrawing = false
    }

    private func syncToolPicker() {
        guard let toolPicker else { return }
        toolPicker.addObserver(self)
        toolPicker.setVisible(isToolPickerActive, forFirstResponder: self)
        if isToolPickerActive {
            if !isFirstResponder {
                becomeFirstResponder()
            }
        } else if isFirstResponder {
            resignFirstResponder()
        }
    }
}
#endif
