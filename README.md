# PhotoEdit

A non-destructive iOS photo editing library inspired by Apple's native Photos app, built with SwiftUI, UIKit, CoreImage, and PencilKit.

<p align="center">
  <table>
    <tr>
      <td align="center"><strong>Adjust</strong></td>
      <td align="center"><strong>Filters</strong></td>
      <td align="center"><strong>Crop &amp; Straighten</strong></td>
    </tr>
    <tr>
      <td><img src=".github/screenshot-adjust.png" alt="Adjust" width="240" /></td>
      <td><img src=".github/screenshot-filters.png" alt="Filters" width="240" /></td>
      <td><img src=".github/screenshot-crop.png" alt="Crop" width="240" /></td>
    </tr>
  </table>
</p>

## Features

- **Non-Destructive Editing Recipe (`PhotoEditState`)**: All edits are stored as a value-type state so you can re-open and continue editing at any time, or revert back to the original image.
- **Adjustments**: Auto, Exposure, Brilliance, Highlights, Shadows, Contrast, Brightness, Saturation, Warmth, Tint, and Vignette with circular progress dials, per-adjustment on/off toggle, and a precision tick ruler slider with haptic feedback.
- **Filters**: Real-time thumbnail strip (`Original`, `Vivid`, `Vivid Warm`, `Vivid Cool`, `Dramatic`, `Mono`, `Silvertone`, `Noir`) with adjustable intensity (`0–100%`).
- **Interactive Crop & Straighten**: `UIScrollView`-backed pan, pinch-to-zoom, double-tap zoom, rubber-band bounce, corner & edge handles with auto-fit spring animation, 90° rotation, horizontal flip, 1° straighten with inscribed auto-zoom and 9×9 alignment grid, and native-style aspect ratio presets (`Original`, `Freeform`, `Square`, `Wallpaper`, `9:16`, `4:5`, `5:7`, `3:4`, `3:5`, `2:3`) with portrait/landscape switching.
- **PencilKit Markup**: Dedicated `MarkupEditorView` powered by `PKCanvasView` and `PKToolPicker`, automatically scaled to full output resolution on export.
- **Modern iOS UI**: Liquid Glass floating mode tab bar and toolbar integration (with graceful `.ultraThinMaterial` fallback on iOS 17–25), press-and-hold original comparison, Undo/Redo, and discard/revert confirmation dialogs.
- **Localization**: Built-in String Catalog (`Localizable.xcstrings`) supporting English (`en`) and Japanese (`ja`).

## Requirements

- iOS 17.0+ (Liquid Glass enhancements on iOS 26.0+)
- Swift 6.0+

## Installation

Add `PhotoEdit` via Swift Package Manager:

```swift
dependencies: [
    .package(url: "https://github.com/noppefoxwolf/PhotoEdit.git", from: "1.0.0")
]
```

## Usage

### SwiftUI

```swift
import SwiftUI
import PhotoEdit

struct ContentView: View {
    @State private var isEditing = false
    @State private var originalImage: UIImage
    @State private var editedImage: UIImage?
    @State private var editState: PhotoEditState = .initial

    var body: some View {
        Button("Edit Photo") {
            isEditing = true
        }
        .fullScreenCover(isPresented: $isEditing) {
            PhotoEditView(
                image: originalImage,
                initialState: editState,
                onComplete: { result in
                    editedImage = result.image
                    editState = result.state
                    isEditing = false
                },
                onCancel: {
                    isEditing = false
                }
            )
        }
    }
}
```

### UIKit

```swift
import UIKit
import PhotoEdit

let editor = PhotoEditViewController(
    image: sourceImage,
    initialState: savedState,
    onComplete: { [weak self] result in
        self?.imageView.image = result.image
        self?.savedState = result.state
        self?.dismiss(animated: true)
    },
    onCancel: { [weak self] in
        self?.dismiss(animated: true)
    }
)
present(editor, animated: true)
```

## Example App

An interactive control gallery and full editor demo is included in `Example.swiftpm`:

```sh
open Example.swiftpm
```

## License

MIT License
