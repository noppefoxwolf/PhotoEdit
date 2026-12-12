import Foundation
import Testing
import CoreGraphics
@testable import PhotoEdit

#if canImport(UIKit)
import UIKit
import PencilKit
#endif

// MARK: - 1. CropGeometry & AspectRatioPreset Tests

@Suite("CropGeometry Tests")
struct CropGeometryTests {

    @Test("PhotoEditConfiguration のデフォルト値と解像度上限設定が保持される")
    func configurationResolutionLimits() {
        let defaultConfig = PhotoEditConfiguration()
        #expect(defaultConfig.previewMaxDimension == 1400)
        #expect(defaultConfig.exportMaxDimension == nil)

        let customConfig = PhotoEditConfiguration(
            previewMaxDimension: 1024,
            exportMaxDimension: 4096
        )
        #expect(customConfig.previewMaxDimension == 1024)
        #expect(customConfig.exportMaxDimension == 4096)
    }

    @Test("PhotoEditState が Codable でエンコード・デコードしても完全に一致する")
    func photoEditStateCodableRoundTrip() throws {
        let original = PhotoEditState(
            adjustments: [.exposure: 25, .contrast: -15, .warmth: 40],
            disabledAdjustments: [.contrast],
            filterPreset: .vividWarm,
            filterIntensity: 75,
            crop: CropGeometry(
                normalizedRect: CGRect(x: 0.1, y: 0.2, width: 0.7, height: 0.6),
                straightenDegrees: -12,
                rotationQuarterTurns: 3,
                isFlippedHorizontally: true,
                aspectRatio: .ratio3x4,
                aspectOrientation: .landscape
            ),
            markupDrawingData: Data([0x01, 0x02, 0x03]),
            markupReferenceSize: CGSize(width: 320, height: 480)
        )

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(PhotoEditState.self, from: data)
        #expect(decoded == original)
    }

    @Test("90°回転時の有効サイズ（effectiveSize）が正しく縦横入れ替わる（負値・4以上含む）")
    func effectiveSizeSwapsOnOddQuarterTurns() {
        let orig = CGSize(width: 1000, height: 600)

        #expect(CropGeometry(rotationQuarterTurns: 0).effectiveSize(for: orig) == CGSize(width: 1000, height: 600))
        #expect(CropGeometry(rotationQuarterTurns: 1).effectiveSize(for: orig) == CGSize(width: 600, height: 1000))
        #expect(CropGeometry(rotationQuarterTurns: 2).effectiveSize(for: orig) == CGSize(width: 1000, height: 600))
        #expect(CropGeometry(rotationQuarterTurns: 3).effectiveSize(for: orig) == CGSize(width: 600, height: 1000))

        // 負の回転回数・4以上の正規化
        #expect(CropGeometry(rotationQuarterTurns: -1).rotationQuarterTurns == 3)
        #expect(CropGeometry(rotationQuarterTurns: -5).rotationQuarterTurns == 3)
        #expect(CropGeometry(rotationQuarterTurns: 5).rotationQuarterTurns == 1)
        #expect(CropGeometry(rotationQuarterTurns: 1).effectiveSize(for: .zero) == .zero)
    }

    @Test("傾き補正の内接ズーム倍率が 0° で 1.0、±45°正方形で √2、aspect<=0 で 1.0 になる")
    func straightenZoomScaleMath() {
        #expect(abs(CropGeometry.straightenZoomScale(degrees: 0, aspect: 1.5) - 1.0) < 0.0001)
        #expect(abs(CropGeometry.straightenZoomScale(degrees: 15, aspect: 0) - 1.0) < 0.0001)
        #expect(abs(CropGeometry.straightenZoomScale(degrees: 45, aspect: 1.0) - sqrt(2.0)) < 0.001)
        #expect(abs(CropGeometry.straightenZoomScale(degrees: -45, aspect: 1.0) - sqrt(2.0)) < 0.001)

        // 縦長・横長で対称
        let wide = CropGeometry.straightenZoomScale(degrees: 15, aspect: 16.0 / 9.0)
        let tall = CropGeometry.straightenZoomScale(degrees: 15, aspect: 9.0 / 16.0)
        #expect(abs(wide - tall) < 0.0001)
        #expect(wide > 1.0)

        // normalizedRect 付き: フル画像は従来値と完全一致
        let full = CropGeometry.straightenZoomScale(
            degrees: 15,
            aspect: 16.0 / 9.0,
            normalizedRect: CGRect(x: 0, y: 0, width: 1, height: 1)
        )
        #expect(abs(full - wide) < 0.0001)

        // 中央の小さいクロップは周囲に十分な余白があるため拡大不要 (1.0)
        let centeredSmall = CropGeometry.straightenZoomScale(
            degrees: 15,
            aspect: 1.0,
            normalizedRect: CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
        )
        #expect(abs(centeredSmall - 1.0) < 0.0001)

        // 端に寄ったクロップは四隅に黒帯が出ない倍率 (> 1.0) になる
        let cornerCrop = CropGeometry.straightenZoomScale(
            degrees: 45,
            aspect: 1.0,
            normalizedRect: CGRect(x: 0, y: 0, width: 0.5, height: 0.5)
        )
        #expect(abs(cornerCrop - sqrt(2.0)) < 0.001)
    }

    @Test("オフセンタークロップ状態で角度調節してもクロップ中心が不動点になる")
    func straightenPivotsAroundCropCenter() {
        let sourceSize = CGSize(width: 400, height: 300)
        let canvasSize = CGSize(width: 200, height: 150)
        let rect = CGRect(x: 0.1, y: 0.15, width: 0.4, height: 0.4)
        let cropCenterInSource = CGPoint(
            x: rect.midX * sourceSize.width,
            y: rect.midY * sourceSize.height
        )

        for degrees in [-30.0, -12.5, 0.0, 18.0, 42.0] {
            let crop = CropGeometry(
                normalizedRect: rect,
                straightenDegrees: degrees
            )
            let t = crop.markupTransform(from: sourceSize, toCanvasSize: canvasSize)
            let mapped = cropCenterInSource.applying(t)
            #expect(abs(mapped.x - canvasSize.width / 2) < 0.001)
            #expect(abs(mapped.y - canvasSize.height / 2) < 0.001)
        }
    }

    @Test("CropGeometry.markupTransform が回転・反転・傾き・クロップで正確な座標変換と逆変換ラウンドトリップを行う")
    func markupTransformMappingAndInverseRoundTrip() {
        let sourceSize = CGSize(width: 400, height: 200)
        let canvasSize = CGSize(width: 100, height: 200)
        let crop = CropGeometry(
            normalizedRect: CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5),
            straightenDegrees: 0,
            rotationQuarterTurns: 1,
            isFlippedHorizontally: true
        )

        let forward = crop.markupTransform(from: sourceSize, toCanvasSize: canvasSize)
        // 元画像の右上 (400, 0) -> 反時計回り90°で左上 (0, 0) -> 左右反転で右上 (200, 0) -> 右上クロップ後の右上 (100, 0)
        let mapped = CGPoint(x: 400, y: 0).applying(forward)
        #expect(abs(mapped.x - 100) < 0.001)
        #expect(abs(mapped.y - 0) < 0.001)

        // 傾きありの複合変換でも順変換→逆変換で元座標へ完全復帰する
        let complexCrop = CropGeometry(
            normalizedRect: CGRect(x: 0.15, y: 0.2, width: 0.6, height: 0.5),
            straightenDegrees: -14.5,
            rotationQuarterTurns: 3,
            isFlippedHorizontally: true
        )
        let t = complexCrop.markupTransform(from: sourceSize, toCanvasSize: CGSize(width: 300, height: 250))
        let inv = t.inverted()
        let pt = CGPoint(x: 123, y: 77)
        let roundTripped = pt.applying(t).applying(inv)
        #expect(abs(roundTripped.x - pt.x) < 0.001)
        #expect(abs(roundTripped.y - pt.y) < 0.001)
    }

    @Test("全アスペクト比プリセットの向き別タイトルと比率が正しい")
    func aspectRatioTitlesAndValues() {
        #expect(AspectRatioPreset.free.supportsOrientationToggle == false)
        #expect(AspectRatioPreset.square.supportsOrientationToggle == false)
        #expect(AspectRatioPreset.wallpaper.supportsOrientationToggle == false)
        #expect(AspectRatioPreset.ratio9x16.supportsOrientationToggle == true)

        #expect(AspectRatioPreset.ratio9x16.title(for: .portrait) == "9:16")
        #expect(AspectRatioPreset.ratio9x16.title(for: .landscape) == "16:9")

        // .original は横長・縦長どちらの元画像でも portrait <= 1, landscape >= 1 になる
        let origWideP = AspectRatioPreset.original.aspectRatio(for: .portrait, originalRatio: 2.0)
        let origWideL = AspectRatioPreset.original.aspectRatio(for: .landscape, originalRatio: 2.0)
        #expect(abs((origWideP ?? 0) - 0.5) < 0.0001)
        #expect(abs((origWideL ?? 0) - 2.0) < 0.0001)

        for preset in AspectRatioPreset.allCases {
            let p = preset.aspectRatio(for: .portrait, originalRatio: 1.5)
            let l = preset.aspectRatio(for: .landscape, originalRatio: 1.5)
            if preset == .free {
                #expect(p == nil && l == nil)
            } else {
                #expect((p ?? 0) > 0 && (l ?? 0) > 0)
            }
        }
    }

    @Test("全 enum のローカライズタイトルが生キーや空文字になっていない")
    func localizationKeysAreResolved() {
        let rawPrefixes = ["mode.", "adjustment.", "filter.", "aspect."]

        for mode in PhotoEditMode.allCases {
            #expect(!mode.title.isEmpty)
            #expect(!rawPrefixes.contains(where: { mode.title.hasPrefix($0) }))
            #expect(!mode.systemImageName.isEmpty)
        }
        for adj in AdjustmentKind.allCases {
            #expect(!adj.title.isEmpty)
            #expect(!rawPrefixes.contains(where: { adj.title.hasPrefix($0) }))
            #expect(!adj.systemImageName.isEmpty)
        }
        for filter in FilterPreset.allCases {
            #expect(!filter.title.isEmpty)
            #expect(!rawPrefixes.contains(where: { filter.title.hasPrefix($0) }))
        }
        for aspect in AspectRatioPreset.allCases {
            for orient in [AspectOrientation.portrait, .landscape] {
                let title = aspect.title(for: orient)
                #expect(!title.isEmpty)
                #expect(!rawPrefixes.contains(where: { title.hasPrefix($0) }))
            }
        }
    }

    @Test("CropGeometry の左右反転・90°回転がクロップ領域の中心基準で座標変換される")
    func flipAndRotateAroundCropCenter() {
        let initial = CropGeometry(
            normalizedRect: CGRect(x: 0.1, y: 0.2, width: 0.4, height: 0.3),
            straightenDegrees: 15.0,
            rotationQuarterTurns: 0,
            isFlippedHorizontally: false,
            aspectRatio: .ratio3x4,
            aspectOrientation: .portrait
        )

        // 左右反転: normalizedRect.origin.x = 1 - (0.1 + 0.4) = 0.5, straightenDegrees = -15.0
        let flipped = initial.flippedHorizontally()
        #expect(flipped.isFlippedHorizontally == true)
        #expect(abs(flipped.straightenDegrees - (-15.0)) < 0.0001)
        #expect(abs(flipped.normalizedRect.origin.x - 0.5) < 0.0001)
        #expect(abs(flipped.normalizedRect.origin.y - 0.2) < 0.0001)
        #expect(abs(flipped.normalizedRect.width - 0.4) < 0.0001)
        #expect(abs(flipped.normalizedRect.height - 0.3) < 0.0001)

        // 2回反転で元に戻る
        let flippedTwice = flipped.flippedHorizontally()
        #expect(flippedTwice.isFlippedHorizontally == false)
        #expect(abs(flippedTwice.straightenDegrees - initial.straightenDegrees) < 0.0001)
        #expect(abs(flippedTwice.normalizedRect.origin.x - initial.normalizedRect.origin.x) < 0.0001)
        #expect(abs(flippedTwice.normalizedRect.origin.y - initial.normalizedRect.origin.y) < 0.0001)

        // 反時計回り90°回転: (x, y, w, h) -> (y, 1 - x - w, h, w), aspectOrientation もトグル
        let rotated = initial.rotated90CounterClockwise()
        #expect(rotated.rotationQuarterTurns == 1)
        #expect(abs(rotated.straightenDegrees - 15.0) < 0.0001)
        #expect(abs(rotated.normalizedRect.origin.x - 0.2) < 0.0001)
        #expect(abs(rotated.normalizedRect.origin.y - 0.5) < 0.0001)
        #expect(abs(rotated.normalizedRect.width - 0.3) < 0.0001)
        #expect(abs(rotated.normalizedRect.height - 0.4) < 0.0001)
        #expect(rotated.aspectOrientation == .landscape)

        // 4回回転で元に戻る
        var cycled = initial
        for _ in 0..<4 {
            cycled = cycled.rotated90CounterClockwise()
        }
        #expect(cycled.rotationQuarterTurns == initial.rotationQuarterTurns)
        #expect(cycled.aspectOrientation == initial.aspectOrientation)
        #expect(abs(cycled.normalizedRect.origin.x - initial.normalizedRect.origin.x) < 0.0001)
        #expect(abs(cycled.normalizedRect.origin.y - initial.normalizedRect.origin.y) < 0.0001)
        #expect(abs(cycled.normalizedRect.width - initial.normalizedRect.width) < 0.0001)
        #expect(abs(cycled.normalizedRect.height - initial.normalizedRect.height) < 0.0001)

        // 反転中の反時計回り90°回転は quarterTurns が -1 (+3) になり、クロップキャンバス上で正確に90°CCW回転する
        let sourceSize = CGSize(width: 800, height: 500)
        let flippedCanvas = CGSize(
            width: flipped.normalizedRect.width * flipped.effectiveSize(for: sourceSize).width,
            height: flipped.normalizedRect.height * flipped.effectiveSize(for: sourceSize).height
        )
        let flippedThenRotated = flipped.rotated90CounterClockwise()
        #expect(flippedThenRotated.rotationQuarterTurns == 3)
        let rotCanvas = CGSize(width: flippedCanvas.height, height: flippedCanvas.width)

        let tBefore = flipped.markupTransform(from: sourceSize, toCanvasSize: flippedCanvas)
        let tAfter = flippedThenRotated.markupTransform(from: sourceSize, toCanvasSize: rotCanvas)
        let sample = CGPoint(x: 240, y: 180)
        let pBefore = sample.applying(tBefore)
        let pAfter = sample.applying(tAfter)
        // クロップキャンバス座標 (u, v) が反時計回り90°回転 (v, W - u) に一致する
        #expect(abs(pAfter.x - pBefore.y) < 0.001)
        #expect(abs(pAfter.y - (flippedCanvas.width - pBefore.x)) < 0.001)
    }
}

// MARK: - 2. PhotoEditStore Tests

@Suite("PhotoEditStore Tests")
@MainActor
struct PhotoEditStoreTests {

    @Test("Undo / Redo スタック、重複コミット無視、空スタック操作、reset 後の undo 復帰")
    func undoRedoAndEdgeCases() {
        let store = PhotoEditStore()
        #expect(!store.canUndo)
        #expect(!store.canRedo)

        // 空での undo / redo は安全に no-op
        store.undo()
        store.redo()
        #expect(store.state == .initial)

        // 重複 commitHistory は無視される
        store.setAdjustment(.exposure, value: 30)
        store.commitHistory()
        store.commitHistory()
        store.undo()
        #expect(store.state == .initial)
        #expect(!store.canUndo)

        // Redo 後に reset -> undo でリセット前へ復帰できる
        store.redo()
        #expect(store.state.effectiveAdjustment(.exposure) == 30)
        store.reset()
        #expect(store.state == .initial)
        store.undo()
        #expect(store.state.effectiveAdjustment(.exposure) == 30)
    }

    @Test("調整項目の ON / OFF トグルと setAdjustment による自動再有効化")
    func toggleAdjustmentDisabledAndReenable() {
        let store = PhotoEditStore()
        store.setAdjustment(.warmth, value: 45)
        store.commitHistory()
        #expect(store.state.effectiveAdjustment(.warmth) == 45)

        store.toggleAdjustmentDisabled(.warmth)
        #expect(store.state.effectiveAdjustment(.warmth) == 0)
        #expect(store.state.adjustments[.warmth] == 45)

        // 無効化中に新しい値を設定すると自動で再有効化される
        store.setAdjustment(.warmth, value: 20)
        #expect(store.state.effectiveAdjustment(.warmth) == 20)
        #expect(!store.state.disabledAdjustments.contains(.warmth))
    }

    @Test("90°回転・反転・比率適用の境界値")
    func cropActionsAndBoundaries() {
        let store = PhotoEditStore()

        for _ in 0..<4 {
            store.rotate90CounterClockwise()
        }
        #expect(store.state.crop.rotationQuarterTurns == 0)

        store.toggleFlipHorizontal()
        #expect(store.state.crop.isFlippedHorizontally == true)

        // 横長 (2:1) 画像にスクエア (1:1) を適用
        store.applyAspectRatio(.square, orientation: .portrait, originalAspectRatio: 2.0)
        let rect = store.state.crop.normalizedRect
        #expect(abs(rect.width - 0.5) < 0.0001)
        #expect(abs(rect.height - 1.0) < 0.0001)
        #expect(abs(rect.origin.x - 0.25) < 0.0001)

        // originalAspectRatio <= 0 のフォールバック
        store.applyAspectRatio(.square, orientation: .portrait, originalAspectRatio: 0)
        #expect(store.state.crop.normalizedRect == CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    @Test("クロップ中の Flip・90°回転で normalizedRect がクロップ中心基準に追従し Undo/Redo できる")
    func flipAndRotatePreserveCroppedRegionWithUndoRedo() {
        let initialCrop = CropGeometry(
            normalizedRect: CGRect(x: 0.0, y: 0.1, width: 0.4, height: 0.5),
            straightenDegrees: 10
        )
        let store = PhotoEditStore(initialState: PhotoEditState(crop: initialCrop))

        store.toggleFlipHorizontal()
        #expect(store.state.crop.isFlippedHorizontally == true)
        #expect(abs(store.state.crop.normalizedRect.origin.x - 0.6) < 0.0001)
        #expect(abs(store.state.crop.straightenDegrees - (-10)) < 0.0001)

        store.rotate90CounterClockwise()
        #expect(store.state.crop.rotationQuarterTurns == 3)
        #expect(abs(store.state.crop.normalizedRect.origin.x - 0.1) < 0.0001)
        #expect(abs(store.state.crop.normalizedRect.origin.y - 0.0) < 0.0001)
        #expect(abs(store.state.crop.normalizedRect.width - 0.5) < 0.0001)
        #expect(abs(store.state.crop.normalizedRect.height - 0.4) < 0.0001)

        store.undo()
        #expect(store.state.crop.rotationQuarterTurns == 0)
        #expect(abs(store.state.crop.normalizedRect.origin.x - 0.6) < 0.0001)

        store.undo()
        #expect(store.state.crop == initialCrop)
    }
}

// MARK: - 3. ImageRenderEngine Pixel & Pipeline Tests

#if canImport(UIKit)
@Suite("ImageRenderEngine Tests")
struct ImageRenderEngineTests {

    private func makeSolidImage(width: Int, height: Int, color: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
        return renderer.image { ctx in
            color.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    /// 4象限を異なる色で塗り分けた画像（左上=赤、右上=緑、左下=青、右下=黄）
    private func makeFourQuadrantImage(size: Int = 200) -> UIImage {
        let half = size / 2
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format)
        return renderer.image { ctx in
            UIColor(red: 1, green: 0, blue: 0, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: half, height: half)) // TL: Red
            UIColor(red: 0, green: 1, blue: 0, alpha: 1).setFill()
            ctx.fill(CGRect(x: half, y: 0, width: half, height: half)) // TR: Green
            UIColor(red: 0, green: 0, blue: 1, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: half, width: half, height: half)) // BL: Blue
            UIColor(red: 1, green: 1, blue: 0, alpha: 1).setFill()
            ctx.fill(CGRect(x: half, y: half, width: half, height: half)) // BR: Yellow
        }
    }

    /// 画像の (x, y) ピクセル（UIKit 左上原点）の RGBA (0...255) を取得
    private func sampleRGBA(from image: UIImage, x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        guard let cg = image.cgImage else { return (0, 0, 0, 0) }
        var pixel: [UInt8] = [0, 0, 0, 0]
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixel,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return (0, 0, 0, 0) }
        ctx.draw(cg, in: CGRect(x: -x, y: -(cg.height - 1 - y), width: cg.width, height: cg.height))
        return (pixel[0], pixel[1], pixel[2], pixel[3])
    }

    @Test("UIKit左上原点のクロップ座標が CoreImage のY軸反転で正しく切り抜かれる")
    func cropTopLeftReturnsRedQuadrant() {
        let source = makeFourQuadrantImage(size: 200)
        var state = PhotoEditState.initial
        state.crop.normalizedRect = CGRect(x: 0, y: 0, width: 0.5, height: 0.5)

        let output = ImageRenderEngine.shared.render(source: source, state: state)
        #expect(output != nil)
        let center = sampleRGBA(from: output!, x: 50, y: 50)
        #expect(center.r > 200 && center.g < 40 && center.b < 40) // Red
    }

    @Test("左右反転と90°反時計回り回転のピクセル配置が正しい")
    func flipAndRotatePixels() {
        let source = makeFourQuadrantImage(size: 200)

        // 左右反転: 左上は元の右上（緑）になる
        var flipState = PhotoEditState.initial
        flipState.crop.isFlippedHorizontally = true
        let flipped = ImageRenderEngine.shared.render(source: source, state: flipState)!
        let flipTL = sampleRGBA(from: flipped, x: 50, y: 50)
        #expect(flipTL.g > 200 && flipTL.r < 40 && flipTL.b < 40) // Green

        // 90°反時計回り回転: 左上は元の右上（緑）になる
        var rotState = PhotoEditState.initial
        rotState.crop.rotationQuarterTurns = 1
        let rotated = ImageRenderEngine.shared.render(source: source, state: rotState)!
        let rotTL = sampleRGBA(from: rotated, x: 50, y: 50)
        #expect(rotTL.g > 200 && rotTL.r < 40 && rotTL.b < 40) // Green
    }

    @Test("傾き補正時に内接ズームにより四隅に黒帯が出ない")
    func straightenHasNoBlackCorners() {
        let source = makeSolidImage(width: 200, height: 200, color: .white)
        var state = PhotoEditState.initial
        state.crop.straightenDegrees = 18

        let output = ImageRenderEngine.shared.render(source: source, state: state)!
        let tl = sampleRGBA(from: output, x: 2, y: 2)
        let br = sampleRGBA(from: output, x: 197, y: 197)
        #expect(tl.r > 230 && tl.g > 230 && tl.b > 230)
        #expect(br.r > 230 && br.g > 230 && br.b > 230)

        // 端に寄ったオフセンタークロップ + 傾きでも四隅に黒帯が出ない
        var croppedState = PhotoEditState.initial
        croppedState.crop.normalizedRect = CGRect(x: 0.0, y: 0.0, width: 0.5, height: 0.5)
        croppedState.crop.straightenDegrees = 25
        let croppedOut = ImageRenderEngine.shared.render(source: source, state: croppedState)!
        let cTL = sampleRGBA(from: croppedOut, x: 2, y: 2)
        let cBR = sampleRGBA(from: croppedOut, x: 97, y: 97)
        #expect(cTL.r > 230 && cTL.g > 230 && cTL.b > 230)
        #expect(cBR.r > 230 && cBR.g > 230 && cBR.b > 230)
    }

    @Test("オフセンタークロップ状態で傾けてもクロップ中心のピクセルが中心に留まる")
    func straightenInCroppedRegionKeepsCenterPixel() {
        // 白背景に、オフセンタークロップ (x: 0.1...0.5, y: 0.1...0.5 -> 中心 (60, 60)) の中心に赤い円を描く
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let source = UIGraphicsImageRenderer(size: CGSize(width: 200, height: 200), format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
            UIColor.red.setFill()
            ctx.cgContext.fillEllipse(in: CGRect(x: 52, y: 52, width: 16, height: 16))
        }

        var state = PhotoEditState.initial
        state.crop.normalizedRect = CGRect(x: 0.1, y: 0.1, width: 0.4, height: 0.4) // 80x80
        state.crop.straightenDegrees = 25

        let output = ImageRenderEngine.shared.render(source: source, state: state)!
        let center = sampleRGBA(from: output, x: 40, y: 40)
        #expect(center.r > 200 && center.g < 40 && center.b < 40)
    }

    @Test("調整の有効/無効とフィルタ強度 0% / 100% が正しく反映される")
    func adjustmentsDisableAndFilterIntensity() {
        let source = makeSolidImage(width: 100, height: 100, color: UIColor(red: 0.4, green: 0.4, blue: 0.4, alpha: 1))
        let baseCenter = sampleRGBA(from: source, x: 50, y: 50)

        var state = PhotoEditState.initial
        state.adjustments[.exposure] = 80
        let brightened = ImageRenderEngine.shared.render(source: source, state: state)!
        let brightCenter = sampleRGBA(from: brightened, x: 50, y: 50)
        #expect(brightCenter.r > baseCenter.r + 30)

        // 無効化すると元に戻る
        state.disabledAdjustments.insert(.exposure)
        let restored = ImageRenderEngine.shared.render(source: source, state: state)!
        let restoredCenter = sampleRGBA(from: restored, x: 50, y: 50)
        #expect(abs(Int(restoredCenter.r) - Int(baseCenter.r)) <= 3)

        // フィルタ強度 0% は元とほぼ一致
        let redImg = makeSolidImage(width: 100, height: 100, color: .red)
        var filterState = PhotoEditState.initial
        filterState.filterPreset = .mono
        filterState.filterIntensity = 0
        let f0 = ImageRenderEngine.shared.render(source: redImg, state: filterState)!
        let p0 = sampleRGBA(from: f0, x: 50, y: 50)
        #expect(p0.r > 200 && p0.g < 40)

        // フィルタ強度 100% (.mono) は無彩色になる
        filterState.filterIntensity = 100
        let f100 = ImageRenderEngine.shared.render(source: redImg, state: filterState)!
        let p100 = sampleRGBA(from: f100, x: 50, y: 50)
        #expect(abs(Int(p100.r) - Int(p100.g)) <= 3 && abs(Int(p100.g) - Int(p100.b)) <= 3)
    }

    @Test("PKDrawing が referenceSize 比率と部分バウンディングボックスで正しくスケーリング合成される")
    func markupScalesFromReferenceSize() {
        let white = makeSolidImage(width: 400, height: 400, color: .white)

        // referenceSize 100x100 の左上寄り (20, 20) に黒の太いストロークを配置（Y軸変換検証も兼ねる）
        let ink = PKInk(.pen, color: .black)
        let pts = [
            PKStrokePoint(location: CGPoint(x: 15, y: 20), timeOffset: 0, size: CGSize(width: 12, height: 12), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2),
            PKStrokePoint(location: CGPoint(x: 25, y: 20), timeOffset: 0.1, size: CGSize(width: 12, height: 12), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2),
        ]
        let path = PKStrokePath(controlPoints: pts, creationDate: Date())
        let drawing = PKDrawing(strokes: [PKStroke(ink: ink, path: path)])

        var state = PhotoEditState.initial
        state.markupDrawingData = drawing.dataRepresentation()
        state.markupReferenceSize = CGSize(width: 100, height: 100)

        let rendered = ImageRenderEngine.shared.render(source: white, state: state, includeMarkup: true)!
        // 400x400 の (80, 80) に黒インクがスケーリング合成され、対角 (320, 320) は白のまま
        let topLeftInk = sampleRGBA(from: rendered, x: 80, y: 80)
        #expect(topLeftInk.r < 40 && topLeftInk.g < 40 && topLeftInk.b < 40)
        let bottomRight = sampleRGBA(from: rendered, x: 320, y: 320)
        #expect(bottomRight.r > 240 && bottomRight.g > 240 && bottomRight.b > 240)

        // includeMarkup: false では白のまま
        let withoutMarkup = ImageRenderEngine.shared.render(source: white, state: state, includeMarkup: false)!
        let whiteSpot = sampleRGBA(from: withoutMarkup, x: 80, y: 80)
        #expect(whiteSpot.r > 240 && whiteSpot.g > 240 && whiteSpot.b > 240)
    }

    @Test("90°回転＋クロップの書き出しサイズと maxDimension リサイズ・サムネイル生成")
    func renderSizesAndThumbnails() {
        let source = makeSolidImage(width: 400, height: 200, color: .systemBlue)
        var state = PhotoEditState.initial
        state.crop.rotationQuarterTurns = 1
        state.crop.normalizedRect = CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)

        let output = ImageRenderEngine.shared.render(source: source, state: state)!
        #expect(Int(round(output.size.width)) == 100)
        #expect(Int(round(output.size.height)) == 200)

        let resized = ImageRenderEngine.shared.render(source: source, state: .initial, maxDimension: 100)!
        #expect(Int(round(resized.size.width)) == 100)
        #expect(Int(round(resized.size.height)) == 50)

        let thumbs = ImageRenderEngine.shared.makeFilterThumbnails(from: source, size: 60)
        #expect(thumbs.count == FilterPreset.allCases.count)
        #expect(thumbs.allSatisfy { $0.thumbnail != nil })
    }

    @Test("makePreviewSource が長辺上限へ縮小し、元より小さい画像は拡大しない")
    func previewSourceDownscalesWithoutUpscaling() {
        let large = makeSolidImage(width: 600, height: 300, color: .systemGreen)
        let proxy = ImageRenderEngine.shared.makePreviewSource(from: large, maxDimension: 200)
        #expect(Int(round(proxy.size.width)) == 200)
        #expect(Int(round(proxy.size.height)) == 100)
        #expect(proxy.scale == 1.0)
        #expect(proxy.imageOrientation == .up)

        let small = makeSolidImage(width: 120, height: 80, color: .systemOrange)
        let smallProxy = ImageRenderEngine.shared.makePreviewSource(from: small, maxDimension: 200)
        #expect(Int(round(smallProxy.size.width)) == 120)
        #expect(Int(round(smallProxy.size.height)) == 80)

        // 無編集・向き正規化済み・リサイズ不要時は元画像をそのまま返すファストパス
        let passthrough = ImageRenderEngine.shared.render(source: small, state: .initial)
        #expect(passthrough === small)
    }

    @Test("マークアップ後に90°回転・クロップしてもマークアップが写真に追従する")
    func markupFollowsRotationAndCrop() {
        let white = makeSolidImage(width: 400, height: 400, color: .white)

        // 元画像座標 (100x100) の右上 (80, 20) に黒インクを配置
        let ink = PKInk(.pen, color: .black)
        let pts = [
            PKStrokePoint(location: CGPoint(x: 75, y: 20), timeOffset: 0, size: CGSize(width: 12, height: 12), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2),
            PKStrokePoint(location: CGPoint(x: 85, y: 20), timeOffset: 0.1, size: CGSize(width: 12, height: 12), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2),
        ]
        let drawing = PKDrawing(strokes: [PKStroke(ink: ink, path: PKStrokePath(controlPoints: pts, creationDate: Date()))])

        var state = PhotoEditState.initial
        state.markupDrawingData = drawing.dataRepresentation()
        state.markupReferenceSize = CGSize(width: 100, height: 100)
        // 反時計回り90°回転 + 左上象限クロップ -> 元の右上 (80, 20) は回転後の左上 (80, 80) に来る
        state.crop.rotationQuarterTurns = 1
        state.crop.normalizedRect = CGRect(x: 0, y: 0, width: 0.5, height: 0.5)

        let rendered = ImageRenderEngine.shared.render(source: white, state: state, includeMarkup: true)!
        #expect(Int(round(rendered.size.width)) == 200)
        #expect(Int(round(rendered.size.height)) == 200)

        let inkSpot = sampleRGBA(from: rendered, x: 80, y: 80)
        #expect(inkSpot.r < 40 && inkSpot.g < 40 && inkSpot.b < 40)
        let emptySpot = sampleRGBA(from: rendered, x: 160, y: 160)
        #expect(emptySpot.r > 240 && emptySpot.g > 240 && emptySpot.b > 240)
    }

    @Test("回転・反転・クロップ後のキャンバスで描いたマークアップが逆変換経由で正しい位置に合成される")
    func markupDrawnInCroppedCanvasRoundTripsCorrectly() {
        let white = makeSolidImage(width: 400, height: 400, color: .white)
        let crop = CropGeometry(
            normalizedRect: CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5),
            straightenDegrees: 0,
            rotationQuarterTurns: 1,
            isFlippedHorizontally: true
        )

        // クロップ後の 100x100 キャンバス中央 (50, 50) に描いたストロークを元画像座標へ逆変換
        let ink = PKInk(.pen, color: .black)
        let pts = [
            PKStrokePoint(location: CGPoint(x: 42, y: 50), timeOffset: 0, size: CGSize(width: 12, height: 12), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2),
            PKStrokePoint(location: CGPoint(x: 58, y: 50), timeOffset: 0.1, size: CGSize(width: 12, height: 12), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2),
        ]
        let canvasDrawing = PKDrawing(strokes: [PKStroke(ink: ink, path: PKStrokePath(controlPoints: pts, creationDate: Date()))])

        let sourceRef = CGSize(width: 400, height: 400)
        let forward = crop.markupTransform(from: sourceRef, toCanvasSize: CGSize(width: 100, height: 100))
        let untransformed = canvasDrawing.transformed(using: forward.inverted())

        var state = PhotoEditState.initial
        state.crop = crop
        state.markupDrawingData = untransformed.dataRepresentation()
        state.markupReferenceSize = sourceRef

        let rendered = ImageRenderEngine.shared.render(source: white, state: state, includeMarkup: true)!
        // 200x200 のクロップ結果の中央 (100, 100) に黒インクが一致すること
        let center = sampleRGBA(from: rendered, x: 100, y: 100)
        #expect(center.r < 40 && center.g < 40 && center.b < 40)
    }

    @Test("クロップ領域に対して左右反転・90°回転しても同じクロップ内容がその場で反転・回転する")
    func flipAndRotateKeepCroppedContentCentered() {
        // 左上=赤、右上=緑、左下=青、右下=黄 の 200x200 画像
        let source = makeFourQuadrantImage(size: 200)

        // 上半分の中央寄り（左が赤・右が緑を含む領域）をオフセンターでクロップ: x=0.25...0.75, y=0...0.5
        // さらに少し左にずらして x=0.2...0.7, y=0...0.4 (100x80) にし、中心が画像中心からズレた状態を作る
        let baseCrop = CropGeometry(normalizedRect: CGRect(x: 0.2, y: 0.0, width: 0.5, height: 0.4))
        var baseState = PhotoEditState.initial
        baseState.crop = baseCrop
        let baseImg = ImageRenderEngine.shared.render(source: source, state: baseState)!
        // 元のクロップ画像: 左側 (x=10) は赤、右側 (x=90) は緑
        let baseLeft = sampleRGBA(from: baseImg, x: 10, y: 40)
        let baseRight = sampleRGBA(from: baseImg, x: 90, y: 40)
        #expect(baseLeft.r > 200 && baseLeft.g < 40)
        #expect(baseRight.g > 200 && baseRight.r < 40)

        // 左右反転: 同じクロップ内容が左右反転し、左が緑・右が赤になる
        var flipState = PhotoEditState.initial
        flipState.crop = baseCrop.flippedHorizontally()
        let flipImg = ImageRenderEngine.shared.render(source: source, state: flipState)!
        let flipLeft = sampleRGBA(from: flipImg, x: 10, y: 40)
        let flipRight = sampleRGBA(from: flipImg, x: 90, y: 40)
        #expect(flipLeft.g > 200 && flipLeft.r < 40)
        #expect(flipRight.r > 200 && flipRight.g < 40)

        // 反転状態からさらに反時計回り90°回転:
        // 反転画像(左=緑, 右=赤)を90°CCW回転 -> 上側(y=10)が赤、下側(y=90)が緑になる（サイズは 80x100）
        var rotState = PhotoEditState.initial
        rotState.crop = flipState.crop.rotated90CounterClockwise()
        let rotImg = ImageRenderEngine.shared.render(source: source, state: rotState)!
        #expect(Int(round(rotImg.size.width)) == 80)
        #expect(Int(round(rotImg.size.height)) == 100)
        let rotTop = sampleRGBA(from: rotImg, x: 40, y: 10)
        let rotBottom = sampleRGBA(from: rotImg, x: 40, y: 90)
        #expect(rotTop.r > 200 && rotTop.g < 40)
        #expect(rotBottom.g > 200 && rotBottom.r < 40)
    }
}
#endif
