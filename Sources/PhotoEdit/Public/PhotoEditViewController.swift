#if canImport(UIKit)
import UIKit
import SwiftUI

/// UIKit 向けの写真編集 ViewController（画像を渡してモーダル表示するエントリポイント）
@MainActor
public final class PhotoEditViewController: UIHostingController<PhotoEditView> {

    public init(
        image: UIImage,
        initialState: PhotoEditState = .initial,
        configuration: PhotoEditConfiguration = .init(),
        onComplete: @escaping (PhotoEditResult) -> Void,
        onCancel: @escaping () -> Void
    ) {
        let rootView = PhotoEditView(
            image: image,
            initialState: initialState,
            configuration: configuration,
            onComplete: onComplete,
            onCancel: onCancel
        )
        super.init(rootView: rootView)
        modalPresentationStyle = .fullScreen
        overrideUserInterfaceStyle = .dark
    }

    @MainActor @preconcurrency required dynamic init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
#endif
