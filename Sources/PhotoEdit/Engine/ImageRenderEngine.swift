#if canImport(UIKit)
import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins
import PencilKit

/// CoreImage ベースの非破壊レンダリングエンジン
public final class ImageRenderEngine: @unchecked Sendable {
    public static let shared = ImageRenderEngine()

    /// インタラクティブ編集プレビュー用（軽量プロキシに対して高速に再描画）
    private let previewContext: CIContext
    /// フル解像度書き出し・プロキシ生成用（中間キャッシュを抑えてメモリスパイクを防止）
    private let exportContext: CIContext

    /// マークアップラスタライズ時の長辺上限ピクセル数（8K書き出し時のOOM防止）
    private static let maxMarkupRasterDimension: CGFloat = 4096

    public init() {
        let workingColorSpace = CGColorSpace(name: CGColorSpace.extendedSRGB) as Any
        self.previewContext = CIContext(options: [
            .workingColorSpace: workingColorSpace,
            .cacheIntermediates: true,
        ])
        self.exportContext = CIContext(options: [
            .workingColorSpace: workingColorSpace,
            .cacheIntermediates: false,
            .allowLowPower: false,
        ])
    }

    // MARK: - Preview Proxy Preparation

    /// 編集プレビュー・サムネイル生成・オリジナル比較に使い回す軽量プロキシ画像を生成する
    /// - Parameters:
    ///   - source: 元画像
    ///   - maxDimension: 長辺上限ピクセル数
    /// - Returns: 向き正規化済み（`.up`, `scale == 1.0`）のプロキシ画像
    public func makePreviewSource(from source: UIImage, maxDimension: CGFloat = 1400) -> UIImage {
        let pixelSize = pixelDimensions(of: source)
        let maxSide = max(pixelSize.width, pixelSize.height)
        if source.imageOrientation == .up,
           source.scale == 1.0,
           (maxDimension <= 0 || maxSide <= maxDimension) {
            return source
        }

        return autoreleasepool {
            guard var ciImage = makeNormalizedCIImage(from: source) else {
                return source
            }
            if maxDimension > 0 {
                ciImage = downscale(ciImage, maxDimension: maxDimension)
            }
            guard let cgImage = exportContext.createCGImage(ciImage, from: ciImage.extent) else {
                return source
            }
            return UIImage(cgImage: cgImage, scale: 1.0, orientation: .up)
        }
    }

    // MARK: - Preview / Export

    /// 編集状態を適用した画像をレンダリングする
    /// - Parameters:
    ///   - source: 元画像
    ///   - state: 編集レシピ
    ///   - applyGeometryAndCrop: `false` の場合は調整＋フィルタのみ（クロップモード用）
    ///   - includeMarkup: `true` の場合は PencilKit 描画を合成する
    ///   - maxDimension: プレビュー用に長辺を制限する場合に指定（`nil` でフル解像度）
    public func render(
        source: UIImage,
        state: PhotoEditState,
        applyGeometryAndCrop: Bool = true,
        includeMarkup: Bool = true,
        maxDimension: CGFloat? = nil
    ) -> UIImage? {
        render(
            source: source,
            state: state,
            applyGeometryAndCrop: applyGeometryAndCrop,
            includeMarkup: includeMarkup,
            maxDimension: maxDimension,
            usePreviewContext: maxDimension != nil
        )
    }

    /// コンテキスト種別を指定してレンダリングする（内部用）
    internal func render(
        source: UIImage,
        state: PhotoEditState,
        applyGeometryAndCrop: Bool,
        includeMarkup: Bool,
        maxDimension: CGFloat?,
        usePreviewContext: Bool
    ) -> UIImage? {
        // 変更なし・リサイズ不要・向き正規化済みならそのまま返して不要な再レンダリングを回避
        if !needsProcessing(
            source: source,
            state: state,
            applyGeometryAndCrop: applyGeometryAndCrop,
            includeMarkup: includeMarkup,
            maxDimension: maxDimension
        ) {
            return source
        }

        let targetContext = usePreviewContext ? previewContext : exportContext

        return autoreleasepool {
            guard var ciImage = makeNormalizedCIImage(from: source) else { return nil }

            if let maxDimension, maxDimension > 0 {
                ciImage = downscale(ciImage, maxDimension: maxDimension)
            }

            // 1. Adjustments
            ciImage = applyAdjustments(to: ciImage, state: state)

            // 2. Filter Preset
            ciImage = applyFilter(to: ciImage, preset: state.filterPreset, intensity: state.filterIntensity / 100.0)

            // 3. Markup (PKDrawing in untransformed source coordinates -> applied BEFORE geometry so rotate/flip/straighten/crop affect markup)
            if includeMarkup, let data = state.markupDrawingData,
               let drawing = try? PKDrawing(data: data),
               !drawing.strokes.isEmpty {
                ciImage = compositeMarkup(
                    drawing: drawing,
                    referenceSize: state.markupReferenceSize,
                    over: ciImage
                )
            }

            // 4. Geometry & Crop
            if applyGeometryAndCrop {
                ciImage = applyGeometry(to: ciImage, crop: state.crop)
            }

            guard let cgImage = targetContext.createCGImage(ciImage, from: ciImage.extent) else {
                return nil
            }
            return UIImage(cgImage: cgImage, scale: source.scale, orientation: .up)
        }
    }

    /// フィルタストリップ用の正方形サムネイルを一括生成する
    public func makeFilterThumbnails(from source: UIImage, size: CGFloat = 120) -> [FilterThumbnailItem] {
        autoreleasepool {
            guard var base = makeNormalizedCIImage(from: source) else {
                return FilterPreset.allCases.map { FilterThumbnailItem(preset: $0, thumbnail: nil) }
            }

            let extent = base.extent
            let minSide = min(extent.width, extent.height)
            let cropRect = CGRect(
                x: extent.midX - minSide / 2,
                y: extent.midY - minSide / 2,
                width: minSide,
                height: minSide
            )
            base = base.cropped(to: cropRect)
            base = base.transformed(
                by: CGAffineTransform(translationX: -base.extent.origin.x, y: -base.extent.origin.y)
            )
            base = downscale(base, maxDimension: max(1, size))

            return FilterPreset.allCases.map { preset in
                autoreleasepool {
                    let filtered = applyFilter(to: base, preset: preset, intensity: 1.0)
                    let cg = previewContext.createCGImage(filtered, from: filtered.extent)
                    let img = cg.map { UIImage(cgImage: $0) }
                    return FilterThumbnailItem(preset: preset, thumbnail: img)
                }
            }
        }
    }

    // MARK: - Private Pipeline Helpers

    private func pixelDimensions(of image: UIImage) -> CGSize {
        if let cg = image.cgImage {
            return CGSize(width: cg.width, height: cg.height)
        }
        return CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
    }

    private func needsProcessing(
        source: UIImage,
        state: PhotoEditState,
        applyGeometryAndCrop: Bool,
        includeMarkup: Bool,
        maxDimension: CGFloat?
    ) -> Bool {
        if source.imageOrientation != .up {
            return true
        }
        if let maxDimension, maxDimension > 0 {
            let px = pixelDimensions(of: source)
            if max(px.width, px.height) > maxDimension {
                return true
            }
        }
        if AdjustmentKind.allCases.contains(where: { abs(state.effectiveAdjustment($0)) > 0.001 }) {
            return true
        }
        if state.filterPreset != .original && state.filterIntensity > 0.001 {
            return true
        }
        if applyGeometryAndCrop {
            let crop = state.crop
            if ((crop.rotationQuarterTurns % 4) + 4) % 4 != 0
                || crop.isFlippedHorizontally
                || abs(crop.straightenDegrees) > 0.001
                || crop.normalizedRect != CGRect(x: 0, y: 0, width: 1, height: 1) {
                return true
            }
        }
        if includeMarkup, let data = state.markupDrawingData, !data.isEmpty {
            return true
        }
        return false
    }

    private func downscale(_ image: CIImage, maxDimension: CGFloat) -> CIImage {
        let maxSide = max(image.extent.width, image.extent.height)
        guard maxDimension > 0, maxSide > maxDimension else { return image }
        let scale = maxDimension / maxSide

        let lanczos = CIFilter.lanczosScaleTransform()
        lanczos.inputImage = image
        lanczos.scale = Float(scale)
        lanczos.aspectRatio = 1.0
        if let scaled = lanczos.outputImage {
            return scaled.transformed(
                by: CGAffineTransform(translationX: -scaled.extent.origin.x, y: -scaled.extent.origin.y)
            )
        }
        let fallback = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        return fallback.transformed(
            by: CGAffineTransform(translationX: -fallback.extent.origin.x, y: -fallback.extent.origin.y)
        )
    }

    private func makeNormalizedCIImage(from image: UIImage) -> CIImage? {
        guard let base = CIImage(image: image) else { return nil }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        let oriented = orientation == .up ? base : base.oriented(orientation)
        // Origin を (0, 0) へ正規化
        if oriented.extent.origin == .zero {
            return oriented
        }
        return oriented.transformed(
            by: CGAffineTransform(translationX: -oriented.extent.origin.x, y: -oriented.extent.origin.y)
        )
    }

    private func applyAdjustments(to input: CIImage, state: PhotoEditState) -> CIImage {
        var image = input

        let auto = state.effectiveAdjustment(.auto) / 100.0
        let exposure = state.effectiveAdjustment(.exposure) / 100.0
        let brilliance = state.effectiveAdjustment(.brilliance) / 100.0
        let highlights = state.effectiveAdjustment(.highlights) / 100.0
        let shadows = state.effectiveAdjustment(.shadows) / 100.0
        let contrast = state.effectiveAdjustment(.contrast) / 100.0
        let brightness = state.effectiveAdjustment(.brightness) / 100.0
        let saturation = state.effectiveAdjustment(.saturation) / 100.0
        let warmth = state.effectiveAdjustment(.warmth) / 100.0
        let tint = state.effectiveAdjustment(.tint) / 100.0
        let vignette = state.effectiveAdjustment(.vignette) / 100.0

        // Exposure
        let ev = exposure * 1.4 + auto * 0.18
        if abs(ev) > 0.001 {
            let f = CIFilter.exposureAdjust()
            f.inputImage = image
            f.ev = Float(ev)
            if let out = f.outputImage { image = out }
        }

        // Highlights & Shadows + Brilliance
        if abs(highlights) > 0.001 || abs(shadows) > 0.001 || abs(brilliance) > 0.001 {
            let f = CIFilter.highlightShadowAdjust()
            f.inputImage = image
            f.highlightAmount = Float(max(0, min(1, 1.0 - highlights * 0.5 + brilliance * 0.15)))
            f.shadowAmount = Float(max(-1, min(1, shadows * 0.7 + brilliance * 0.35)))
            if let out = f.outputImage { image = out }
        }

        // Color Controls (Brightness / Contrast / Saturation)
        let bVal = brightness * 0.25 + brilliance * 0.08
        let cVal = max(0.25, 1.0 + contrast * 0.45 + auto * 0.14)
        let sVal = max(0.0, 1.0 + saturation * 0.85 + auto * 0.15)
        if abs(bVal) > 0.001 || abs(cVal - 1.0) > 0.001 || abs(sVal - 1.0) > 0.001 {
            let f = CIFilter.colorControls()
            f.inputImage = image
            f.brightness = Float(bVal)
            f.contrast = Float(cVal)
            f.saturation = Float(sVal)
            if let out = f.outputImage { image = out }
        }

        // Warmth & Tint
        if abs(warmth) > 0.001 || abs(tint) > 0.001 {
            let f = CIFilter.temperatureAndTint()
            f.inputImage = image
            f.neutral = CIVector(x: 6500, y: 0)
            f.targetNeutral = CIVector(
                x: 6500 - warmth * 2400,
                y: tint * 80
            )
            if let out = f.outputImage { image = out }
        }

        // Vignette
        if abs(vignette) > 0.001 {
            let f = CIFilter.vignette()
            f.inputImage = image
            f.intensity = Float(vignette * 1.6)
            f.radius = 2.0
            if let out = f.outputImage { image = out }
        }

        return image.cropped(to: input.extent)
    }

    private func applyFilter(to input: CIImage, preset: FilterPreset, intensity: Double) -> CIImage {
        guard preset != .original, intensity > 0.001 else { return input }

        let styled: CIImage?
        switch preset {
        case .original:
            styled = input
        case .vivid:
            let f = CIFilter.colorControls()
            f.inputImage = input
            f.saturation = 1.45
            f.contrast = 1.14
            styled = f.outputImage
        case .vividWarm:
            let c = CIFilter.colorControls()
            c.inputImage = input
            c.saturation = 1.35
            c.contrast = 1.1
            let t = CIFilter.temperatureAndTint()
            t.inputImage = c.outputImage
            t.neutral = CIVector(x: 6500, y: 0)
            t.targetNeutral = CIVector(x: 5200, y: 0)
            styled = t.outputImage
        case .vividCool:
            let c = CIFilter.colorControls()
            c.inputImage = input
            c.saturation = 1.25
            c.contrast = 1.1
            let t = CIFilter.temperatureAndTint()
            t.inputImage = c.outputImage
            t.neutral = CIVector(x: 6500, y: 0)
            t.targetNeutral = CIVector(x: 8200, y: 0)
            styled = t.outputImage
        case .dramatic:
            let c = CIFilter.colorControls()
            c.inputImage = input
            c.contrast = 1.32
            c.saturation = 0.78
            c.brightness = -0.04
            styled = c.outputImage
        case .mono:
            let f = CIFilter.photoEffectMono()
            f.inputImage = input
            styled = f.outputImage
        case .silvertone:
            let f = CIFilter.photoEffectTonal()
            f.inputImage = input
            styled = f.outputImage
        case .noir:
            let f = CIFilter.photoEffectNoir()
            f.inputImage = input
            styled = f.outputImage
        }

        guard let output = styled?.cropped(to: input.extent) else { return input }
        if intensity >= 0.999 { return output }

        let blend = CIFilter.dissolveTransition()
        blend.inputImage = input
        blend.targetImage = output
        blend.time = Float(max(0, min(1, intensity)))
        return blend.outputImage?.cropped(to: input.extent) ?? output
    }

    private func compositeMarkup(
        drawing: PKDrawing,
        referenceSize: CGSize?,
        over image: CIImage
    ) -> CIImage {
        let extent = image.extent
        let canvasRect = CGRect(origin: .zero, size: extent.size)
        guard !canvasRect.isEmpty else { return image }

        let scaledDrawing: PKDrawing
        if let ref = referenceSize, ref.width > 0, ref.height > 0 {
            let sx = extent.width / ref.width
            let sy = extent.height / ref.height
            scaledDrawing = drawing.transformed(using: CGAffineTransform(scaleX: sx, y: sy))
        } else {
            scaledDrawing = drawing
        }

        // ストロークの最小バウンディングボックスのみラスタライズし、高解像度時のメモリ消費を最小化
        let paddedBounds = scaledDrawing.bounds.insetBy(dx: -8, dy: -8).integral
        let renderRect = paddedBounds.intersection(canvasRect)
        guard !renderRect.isNull, !renderRect.isEmpty else { return image }

        let maxSide = max(renderRect.width, renderRect.height)
        let rasterScale: CGFloat = maxSide > Self.maxMarkupRasterDimension
            ? (Self.maxMarkupRasterDimension / maxSide)
            : 1.0

        var drawingImage: UIImage?
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            drawingImage = scaledDrawing.image(from: renderRect, scale: rasterScale)
        }
        guard let drawingImage, var markupCI = CIImage(image: drawingImage) else { return image }

        if markupCI.extent.width > 0 && markupCI.extent.height > 0 {
            let scaleX = renderRect.width / markupCI.extent.width
            let scaleY = renderRect.height / markupCI.extent.height
            if abs(scaleX - 1.0) > 0.001 || abs(scaleY - 1.0) > 0.001 {
                markupCI = markupCI.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
            }
        }

        // UIKit 左上原点 -> CoreImage 左下原点へ変換
        let ciX = extent.origin.x + renderRect.origin.x
        let ciY = extent.origin.y + (extent.height - renderRect.origin.y - renderRect.height)
        let positioned = markupCI.transformed(
            by: CGAffineTransform(translationX: ciX - markupCI.extent.origin.x, y: ciY - markupCI.extent.origin.y)
        )
        return positioned.composited(over: image).cropped(to: extent)
    }

    private func applyGeometry(to input: CIImage, crop: CropGeometry) -> CIImage {
        var image = input

        // 1. 90-degree Quarter Turns (counter-clockwise) -> establishes effective canvas orientation
        let turns = ((crop.rotationQuarterTurns % 4) + 4) % 4
        if turns != 0 {
            let angle = CGFloat(turns) * (.pi / 2)
            image = image.transformed(by: CGAffineTransform(rotationAngle: angle))
            image = image.transformed(
                by: CGAffineTransform(translationX: -image.extent.origin.x, y: -image.extent.origin.y)
            )
        }

        let extent = image.extent
        let cx = extent.midX
        let cy = extent.midY

        // 2. Flip Horizontal (in effective orientation)
        if crop.isFlippedHorizontally {
            let t = CGAffineTransform(translationX: cx, y: cy)
                .scaledBy(x: -1, y: 1)
                .translatedBy(x: -cx, y: -cy)
            image = image.transformed(by: t)
        }

        // 3. Straighten (around crop center with inscribed zoom to prevent black corners)
        if abs(crop.straightenDegrees) > 0.001 {
            let rad = CGFloat(-crop.straightenDegrees * .pi / 180.0)
            let zoom = CropGeometry.straightenZoomScale(
                degrees: crop.straightenDegrees,
                aspect: extent.width / max(1, extent.height),
                normalizedRect: crop.normalizedRect
            )
            let pivotX = extent.origin.x + crop.normalizedRect.midX * extent.width
            let pivotY = extent.origin.y + (1.0 - crop.normalizedRect.midY) * extent.height
            let t = CGAffineTransform(translationX: pivotX, y: pivotY)
                .rotated(by: rad)
                .scaledBy(x: zoom, y: zoom)
                .translatedBy(x: -pivotX, y: -pivotY)
            image = image.transformed(by: t).cropped(to: extent)
        }

        // 4. Crop normalizedRect (UIKit top-left origin -> CoreImage bottom-left origin)
        let r = crop.normalizedRect
        if r != CGRect(x: 0, y: 0, width: 1, height: 1) {
            let cropX = extent.origin.x + r.origin.x * extent.width
            let cropW = max(1, r.size.width * extent.width)
            let cropH = max(1, r.size.height * extent.height)
            let cropY = extent.origin.y + (1.0 - r.origin.y - r.size.height) * extent.height
            let cropRect = CGRect(x: cropX, y: cropY, width: cropW, height: cropH).intersection(extent)
            if !cropRect.isEmpty {
                image = image.cropped(to: cropRect)
            }
        }

        // Normalize origin to (0, 0)
        if image.extent.origin == .zero {
            return image
        }
        return image.transformed(
            by: CGAffineTransform(translationX: -image.extent.origin.x, y: -image.extent.origin.y)
        )
    }
}

private extension CGImagePropertyOrientation {
    init(_ uiOrientation: UIImage.Orientation) {
        switch uiOrientation {
        case .up: self = .up
        case .upMirrored: self = .upMirrored
        case .down: self = .down
        case .downMirrored: self = .downMirrored
        case .left: self = .left
        case .leftMirrored: self = .leftMirrored
        case .right: self = .right
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
#endif
