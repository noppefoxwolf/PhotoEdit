#if canImport(UIKit)
import SwiftUI
import UIKit

/// PencilKit を使った独立したマークアップ編集画面
public struct MarkupEditorView: View {
    private let baseImage: UIImage
    private let crop: CropGeometry
    private let sourceImageSize: CGSize
    @State private var drawingData: Data?
    @State private var referenceSize: CGSize?
    private let onComplete: (Data?, CGSize?) -> Void
    private let onCancel: () -> Void

    public init(
        baseImage: UIImage,
        initialDrawingData: Data?,
        initialReferenceSize: CGSize?,
        crop: CropGeometry = .initial,
        sourceImageSize: CGSize? = nil,
        onComplete: @escaping (Data?, CGSize?) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.baseImage = baseImage
        self.crop = crop
        self.sourceImageSize = sourceImageSize ?? baseImage.size
        self._drawingData = State(initialValue: initialDrawingData)
        self._referenceSize = State(initialValue: initialReferenceSize)
        self.onComplete = onComplete
        self.onCancel = onCancel
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                Image(uiImage: baseImage)
                    .resizable()
                    .scaledToFit()
                    .overlay {
                        MarkupCanvasView(
                            drawingData: $drawingData,
                            referenceSize: $referenceSize,
                            crop: crop,
                            sourceImageSize: sourceImageSize,
                            isActive: true,
                            onCommit: {}
                        )
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    // 下部に PKToolPicker 用の余白を確保
                    .padding(.bottom, 88)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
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

                if drawingData != nil {
                    ToolbarItem(placement: .secondaryAction) {
                        Button(role: .destructive) {
                            drawingData = nil
                            referenceSize = nil
                        } label: {
                            Label(String(localized: "action.clearMarkup", bundle: .module), systemImage: "trash")
                        }
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    if #available(iOS 26.0, *) {
                        Button(role: .confirm) {
                            onComplete(drawingData, referenceSize)
                        }
                        .tint(.yellow)
                    } else {
                        Button(String(localized: "action.done", bundle: .module)) {
                            onComplete(drawingData, referenceSize)
                        }
                        .fontWeight(.semibold)
                        .tint(.yellow)
                    }
                }
            }
            .toolbarBackground(.black, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
    }
}
#endif
