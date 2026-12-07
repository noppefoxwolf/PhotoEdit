import Testing
import CoreGraphics
@testable import PhotoEdit

#if canImport(UIKit)
import UIKit
#endif

// MARK: - 1. CropGeometry & AspectRatioPreset Tests

@Suite("CropGeometry Tests")
struct CropGeometryTests {

    @Test("90°回転時の有効サイズ（effectiveSize）が正しく縦横入れ替わる")
    func effectiveSizeSwapsOnOddQuarterTurns() {
        let orig = CGSize(width: 1000, height: 600)

        #expect(CropGeometry(rotationQuarterTurns: 0).effectiveSize(for: orig) == CGSize(width: 1000, height: 600))
        #expect(CropGeometry(rotationQuarterTurns: 1).effectiveSize(for: orig) == CGSize(width: 600, height: 1000))
        #expect(CropGeometry(rotationQuarterTurns: 2).effectiveSize(for: orig) == CGSize(width: 1000, height: 600))
        #expect(CropGeometry(rotationQuarterTurns: 3).effectiveSize(for: orig) == CGSize(width: 600, height: 1000))
    }

    @Test("傾き補正の内接ズーム倍率が 0° で 1.0、45°正方形で √2 になる")
    func straightenZoomScaleMath() {
        let zero = CropGeometry.straightenZoomScale(degrees: 0, aspect: 1.5)
        #expect(abs(zero - 1.0) < 0.0001)

        let sq45 = CropGeometry.straightenZoomScale(degrees: 45, aspect: 1.0)
        #expect(abs(sq45 - sqrt(2.0)) < 0.001)

        // 縦長・横長で対称（aspect と 1/aspect で同じ倍率）
        let wide = CropGeometry.straightenZoomScale(degrees: 15, aspect: 16.0 / 9.0)
        let tall = CropGeometry.straightenZoomScale(degrees: 15, aspect: 9.0 / 16.0)
        #expect(abs(wide - tall) < 0.0001)
        #expect(wide > 1.0)
    }

    @Test("アスペクト比プリセットの向き別タイトルと比率")
    func aspectRatioTitlesAndValues() {
        #expect(AspectRatioPreset.free.supportsOrientationToggle == false)
        #expect(AspectRatioPreset.square.supportsOrientationToggle == false)
        #expect(AspectRatioPreset.wallpaper.supportsOrientationToggle == false)
        #expect(AspectRatioPreset.ratio9x16.supportsOrientationToggle == true)

        #expect(AspectRatioPreset.ratio9x16.title(for: .portrait) == "9:16")
        #expect(AspectRatioPreset.ratio9x16.title(for: .landscape) == "16:9")

        let rPortrait = AspectRatioPreset.ratio3x4.aspectRatio(for: .portrait, originalRatio: 1.0)
        let rLandscape = AspectRatioPreset.ratio3x4.aspectRatio(for: .landscape, originalRatio: 1.0)
        #expect(abs((rPortrait ?? 0) - 0.75) < 0.0001)
        #expect(abs((rLandscape ?? 0) - (4.0 / 3.0)) < 0.0001)
        #expect(AspectRatioPreset.free.aspectRatio(for: .portrait, originalRatio: 1.5) == nil)
    }
}

// MARK: - 2. PhotoEditStore Tests

@Suite("PhotoEditStore Tests")
@MainActor
struct PhotoEditStoreTests {

    @Test("Undo / Redo スタックと履歴分岐が正しく動作する")
    func undoRedoFlow() {
        let store = PhotoEditStore()
        #expect(!store.canUndo)
        #expect(!store.canRedo)
        #expect(!store.canReset)

        store.setAdjustment(.exposure, value: 30)
        store.commitHistory()
        #expect(store.canUndo)
        #expect(!store.canRedo)
        #expect(store.canReset)

        store.setAdjustment(.contrast, value: -20)
        store.commitHistory()

        store.undo()
        #expect(store.state.effectiveAdjustment(.contrast) == 0)
        #expect(store.state.effectiveAdjustment(.exposure) == 30)
        #expect(store.canRedo)

        store.redo()
        #expect(store.state.effectiveAdjustment(.contrast) == -20)
        #expect(!store.canRedo)

        // Undo 後に新しい編集をコミットすると Redo 履歴が破棄される
        store.undo()
        store.setAdjustment(.saturation, value: 50)
        store.commitHistory()
        #expect(!store.canRedo)
        #expect(store.state.effectiveAdjustment(.saturation) == 50)
    }

    @Test("調整項目の ON / OFF トグルが値を保持したまま効力を切り替える")
    func toggleAdjustmentDisabled() {
        let store = PhotoEditStore()
        store.setAdjustment(.warmth, value: 45)
        store.commitHistory()
        #expect(store.state.effectiveAdjustment(.warmth) == 45)

        store.toggleAdjustmentDisabled(.warmth)
        #expect(store.state.effectiveAdjustment(.warmth) == 0)
        #expect(store.state.adjustments[.warmth] == 45)

        store.toggleAdjustmentDisabled(.warmth)
        #expect(store.state.effectiveAdjustment(.warmth) == 45)
    }

    @Test("90°回転・反転・スクエア比率適用が正しく計算される")
    func cropActions() {
        let store = PhotoEditStore()

        for _ in 0..<4 {
            store.rotate90CounterClockwise()
        }
        #expect(store.state.crop.rotationQuarterTurns == 0)

        store.toggleFlipHorizontal()
        #expect(store.state.crop.isFlippedHorizontally == true)

        // 横長 (2:1) 画像にスクエア (1:1) を適用 -> width = 0.5, x = 0.25, height = 1.0
        store.applyAspectRatio(.square, orientation: .portrait, originalAspectRatio: 2.0)
        let rect = store.state.crop.normalizedRect
        #expect(abs(rect.width - 0.5) < 0.0001)
        #expect(abs(rect.height - 1.0) < 0.0001)
        #expect(abs(rect.origin.x - 0.25) < 0.0001)
        #expect(abs(rect.origin.y - 0.0) < 0.0001)

        store.reset()
        #expect(store.state == .initial)
    }
}

// MARK: - 3. ImageRenderEngine Tests

#if canImport(UIKit)
@Suite("ImageRenderEngine Tests")
struct ImageRenderEngineTests {

    private func makeTestImage(width: Int, height: Int) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
        return renderer.image { ctx in
            UIColor.systemBlue.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    @Test("90°回転＋クロップの書き出しサイズが有効サイズ基準と一致する")
    func renderRotateAndCropOutputSize() {
        let source = makeTestImage(width: 400, height: 200)
        var state = PhotoEditState.initial
        // 90°回転後の有効サイズは 200 x 400
        state.crop.rotationQuarterTurns = 1
        // 有効サイズの半分（width 50%, height 50%）をクロップ -> 100 x 200 になるはず
        state.crop.normalizedRect = CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)

        let output = ImageRenderEngine.shared.render(source: source, state: state)
        #expect(output != nil)
        #expect(Int(round(output?.size.width ?? 0)) == 100)
        #expect(Int(round(output?.size.height ?? 0)) == 200)
    }

    @Test("maxDimension 指定時に長辺が制限内に収まる")
    func renderMaxDimensionResizes() {
        let source = makeTestImage(width: 800, height: 400)
        let output = ImageRenderEngine.shared.render(
            source: source,
            state: .initial,
            maxDimension: 200
        )
        #expect(output != nil)
        #expect(Int(round(output?.size.width ?? 0)) == 200)
        #expect(Int(round(output?.size.height ?? 0)) == 100)
    }

    @Test("フィルタサムネイルが全プリセット分生成される")
    func filterThumbnailsGeneratedForAllPresets() {
        let source = makeTestImage(width: 200, height: 200)
        let items = ImageRenderEngine.shared.makeFilterThumbnails(from: source, size: 60)
        #expect(items.count == FilterPreset.allCases.count)
        #expect(items.allSatisfy { $0.thumbnail != nil })
    }
}
#endif
