import SwiftUI
import PhotoEdit

@main
struct ExampleApp: App {
    private var launchMode: PhotoEditMode? {
        let args = ProcessInfo.processInfo.arguments
        guard let idx = args.firstIndex(of: "--mode"), idx + 1 < args.count else { return nil }
        return PhotoEditMode(rawValue: args[idx + 1])
    }

    var body: some Scene {
        WindowGroup {
            if let mode = launchMode {
                PhotoEditView(
                    image: makeSamplePhoto(),
                    configuration: PhotoEditConfiguration(initialMode: mode),
                    onComplete: { _ in },
                    onCancel: {}
                )
                .preferredColorScheme(.dark)
            } else {
                ControlGalleryView()
                    .preferredColorScheme(.dark)
            }
        }
    }
}
