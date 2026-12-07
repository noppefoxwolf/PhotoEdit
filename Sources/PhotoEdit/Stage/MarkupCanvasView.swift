#if canImport(UIKit)
import SwiftUI
import PencilKit

/// PencilKit を使ったマークアップ描画レイヤー（PKCanvasView + PKToolPicker）
public struct MarkupCanvasView: UIViewRepresentable {
    @Binding public var drawingData: Data?
    @Binding public var referenceSize: CGSize?
    public let isActive: Bool
    public let onCommit: () -> Void

    public init(
        drawingData: Binding<Data?>,
        referenceSize: Binding<CGSize?>,
        isActive: Bool,
        onCommit: @escaping () -> Void
    ) {
        self._drawingData = drawingData
        self._referenceSize = referenceSize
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
        canvas.overrideUserInterfaceStyle = .light
        canvas.drawingPolicy = .anyInput
        canvas.delegate = context.coordinator
        canvas.isUserInteractionEnabled = isActive
        canvas.toolPicker = context.coordinator.toolPicker
        canvas.isToolPickerActive = isActive

        if let data = drawingData, let drawing = try? PKDrawing(data: data) {
            canvas.loadDrawing(drawing, referenceSize: referenceSize)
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
                uiView.loadDrawing(drawing, referenceSize: referenceSize)
            } else {
                uiView.drawing = PKDrawing()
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
            isInternalChange = true
            let data = canvasView.drawing.strokes.isEmpty ? nil : canvasView.drawing.dataRepresentation()
            lastSyncedData = data
            parent.drawingData = data
            if canvasView.bounds.width > 0 && canvasView.bounds.height > 0 {
                parent.referenceSize = canvasView.bounds.size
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
    var isToolPickerActive: Bool = false {
        didSet {
            if window != nil {
                syncToolPicker()
            }
        }
    }

    private var pendingDrawing: PKDrawing?
    private var pendingReferenceSize: CGSize?
    private var lastLayoutSize: CGSize = .zero

    func loadDrawing(_ drawing: PKDrawing, referenceSize: CGSize?) {
        if bounds.width > 0 && bounds.height > 0 {
            applyScaledDrawing(drawing, from: referenceSize, to: bounds.size)
            lastLayoutSize = bounds.size
            pendingDrawing = nil
            pendingReferenceSize = nil
        } else {
            pendingDrawing = drawing
            pendingReferenceSize = referenceSize
        }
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
            applyScaledDrawing(pending, from: pendingReferenceSize, to: bounds.size)
            pendingDrawing = nil
            pendingReferenceSize = nil
            lastLayoutSize = bounds.size
            return
        }

        if lastLayoutSize.width > 0, lastLayoutSize.height > 0, lastLayoutSize != bounds.size {
            let current = drawing
            if !current.strokes.isEmpty {
                applyScaledDrawing(current, from: lastLayoutSize, to: bounds.size)
            }
        }
        lastLayoutSize = bounds.size
    }

    private func applyScaledDrawing(_ source: PKDrawing, from refSize: CGSize?, to targetSize: CGSize) {
        if let ref = refSize, ref.width > 0, ref.height > 0, ref != targetSize {
            let sx = targetSize.width / ref.width
            let sy = targetSize.height / ref.height
            drawing = source.transformed(using: CGAffineTransform(scaleX: sx, y: sy))
        } else {
            drawing = source
        }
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
