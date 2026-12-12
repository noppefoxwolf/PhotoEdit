import Foundation
import CoreGraphics
#if canImport(UIKit)
import UIKit
#endif

/// クロップおよび幾何変換の状態
public struct CropGeometry: Equatable, Codable, Sendable {
    /// 元画像に対する正規化トリミング領域 (0.0 ... 1.0)
    public var normalizedRect: CGRect
    /// 傾き角度 (-45.0 ... +45.0)
    public var straightenDegrees: Double
    /// 90°単位の回転回数（反時計回り・0...3）
    public var rotationQuarterTurns: Int
    /// 左右反転
    public var isFlippedHorizontally: Bool
    /// アスペクト比プリセット
    public var aspectRatio: AspectRatioPreset
    /// アスペクト比の向き
    public var aspectOrientation: AspectOrientation

    public static let initial = CropGeometry()

    public init(
        normalizedRect: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1),
        straightenDegrees: Double = 0,
        rotationQuarterTurns: Int = 0,
        isFlippedHorizontally: Bool = false,
        aspectRatio: AspectRatioPreset = .free,
        aspectOrientation: AspectOrientation = .portrait
    ) {
        self.normalizedRect = normalizedRect
        self.straightenDegrees = straightenDegrees
        self.rotationQuarterTurns = ((rotationQuarterTurns % 4) + 4) % 4
        self.isFlippedHorizontally = isFlippedHorizontally
        self.aspectRatio = aspectRatio
        self.aspectOrientation = aspectOrientation
    }

    /// 90°回転を考慮した有効サイズ
    public func effectiveSize(for originalSize: CGSize) -> CGSize {
        let turns = ((rotationQuarterTurns % 4) + 4) % 4
        if turns % 2 == 1 {
            return CGSize(width: originalSize.height, height: originalSize.width)
        }
        return originalSize
    }

    /// 現在のクロップ領域の中心を保ったまま反時計回りに90°回転した幾何状態を返す
    public func rotated90CounterClockwise() -> CropGeometry {
        var next = self
        // 描画パイプラインでは R90 -> Flip -> Straighten の順に適用されるため、
        // 反転中は画面上の反時計回り90°回転 (Q * F = F * Q^-1) に合わせて quarterTurns を -1 (+3) する
        let delta = isFlippedHorizontally ? 3 : 1
        next.rotationQuarterTurns = ((((rotationQuarterTurns % 4) + 4) % 4) + delta) % 4

        // 正規化クロップ領域 [0, 1]^2 を反時計回り90° (u, v) -> (v, 1 - u) に変換
        let r = normalizedRect
        let newW = min(1.0, max(0.0, r.size.height))
        let newH = min(1.0, max(0.0, r.size.width))
        let newX = min(1.0 - newW, max(0.0, r.origin.y))
        let newY = min(1.0 - newH, max(0.0, 1.0 - r.maxX))
        next.normalizedRect = CGRect(x: newX, y: newY, width: newW, height: newH)

        if aspectRatio.supportsOrientationToggle {
            next.aspectOrientation = (aspectOrientation == .portrait) ? .landscape : .portrait
        }
        return next
    }

    /// 現在のクロップ領域の中心を保ったまま左右反転した幾何状態を返す
    public func flippedHorizontally() -> CropGeometry {
        var next = self
        next.isFlippedHorizontally.toggle()

        // 傾き R(theta) の後に左右反転 F を適用すると F * R(theta) = R(-theta) * F となるため角度を反転
        if abs(straightenDegrees) > 0.0001 {
            next.straightenDegrees = -straightenDegrees
        } else {
            next.straightenDegrees = 0
        }

        // 正規化クロップ領域 [0, 1]^2 を左右反転 (u, v) -> (1 - u, v) に変換
        let r = normalizedRect
        let newW = min(1.0, max(0.0, r.size.width))
        let newH = min(1.0, max(0.0, r.size.height))
        let newX = min(1.0 - newW, max(0.0, 1.0 - r.maxX))
        let newY = min(1.0 - newH, max(0.0, r.origin.y))
        next.normalizedRect = CGRect(x: newX, y: newY, width: newW, height: newH)
        return next
    }

    /// 傾き時に四隅に黒帯が出ない厳密な内接ズーム倍率
    public static func straightenZoomScale(degrees: Double, aspect: CGFloat) -> CGFloat {
        let rad = abs(degrees) * .pi / 180.0
        guard rad > 0.0001, aspect > 0 else { return 1.0 }
        let k = max(aspect, 1.0 / aspect)
        return CGFloat(cos(rad)) + CGFloat(sin(rad)) * k
    }

    /// クロップ領域の中心を基準に傾けた際、クロップ四隅に黒帯が出ない最小の内接ズーム倍率
    public static func straightenZoomScale(
        degrees: Double,
        aspect: CGFloat,
        normalizedRect: CGRect
    ) -> CGFloat {
        let rad = abs(degrees) * .pi / 180.0
        guard rad > 0.0001, aspect > 0 else { return 1.0 }

        let w = aspect
        let h: CGFloat = 1.0
        let cx = normalizedRect.midX * w
        let cy = normalizedRect.midY * h
        let hw = max(0, normalizedRect.width * w * 0.5)
        let hh = max(0, normalizedRect.height * h * 0.5)

        let marginX = min(cx, w - cx)
        let marginY = min(cy, h - cy)
        guard marginX > 0.0001, marginY > 0.0001 else {
            return straightenZoomScale(degrees: degrees, aspect: aspect)
        }

        let cosA = CGFloat(cos(rad))
        let sinA = CGFloat(sin(rad))
        let needX = hw * cosA + hh * sinA
        let needY = hw * sinA + hh * cosA
        return max(1.0, needX / marginX, needY / marginY)
    }

    /// 元画像座標系（UIKit 左上原点・未回転・未クロップ）から、現在の幾何変換・クロップ適用後の
    /// マークアップキャンバス座標系（UIKit 左上原点）へのアフィン変換行列。
    /// 保存時はこの行列の `.inverted()` を掛けて元画像座標系へ戻す。
    public func markupTransform(from sourceSize: CGSize, toCanvasSize canvasSize: CGSize) -> CGAffineTransform {
        guard sourceSize.width > 0, sourceSize.height > 0,
              canvasSize.width > 0, canvasSize.height > 0 else {
            return .identity
        }

        let turns = ((rotationQuarterTurns % 4) + 4) % 4
        let effSize = effectiveSize(for: sourceSize)

        let tCenterIn = CGAffineTransform(translationX: -sourceSize.width / 2, y: -sourceSize.height / 2)
        // UIKit はY軸下向きのため、反時計回り90°回転は負角
        let tRotate90: CGAffineTransform = turns == 0
            ? .identity
            : CGAffineTransform(rotationAngle: CGFloat(-turns) * (.pi / 2))
        let tFlip: CGAffineTransform = isFlippedHorizontally
            ? CGAffineTransform(scaleX: -1, y: 1)
            : .identity

        let tCenterOut = CGAffineTransform(translationX: effSize.width / 2, y: effSize.height / 2)

        let tStraighten: CGAffineTransform
        if abs(straightenDegrees) > 0.001 {
            let angle = CGFloat(straightenDegrees * .pi / 180.0)
            let zoom = Self.straightenZoomScale(
                degrees: straightenDegrees,
                aspect: effSize.width / max(1, effSize.height),
                normalizedRect: normalizedRect
            )
            let pivotX = normalizedRect.midX * effSize.width
            let pivotY = normalizedRect.midY * effSize.height
            tStraighten = CGAffineTransform(translationX: -pivotX, y: -pivotY)
                .concatenating(CGAffineTransform(rotationAngle: angle))
                .concatenating(CGAffineTransform(scaleX: zoom, y: zoom))
                .concatenating(CGAffineTransform(translationX: pivotX, y: pivotY))
        } else {
            tStraighten = .identity
        }

        let cropX = normalizedRect.origin.x * effSize.width
        let cropY = normalizedRect.origin.y * effSize.height
        let cropW = max(1, normalizedRect.size.width * effSize.width)
        let cropH = max(1, normalizedRect.size.height * effSize.height)
        let tCropShift = CGAffineTransform(translationX: -cropX, y: -cropY)
        let tToCanvas = CGAffineTransform(scaleX: canvasSize.width / cropW, y: canvasSize.height / cropH)

        return tCenterIn
            .concatenating(tRotate90)
            .concatenating(tFlip)
            .concatenating(tCenterOut)
            .concatenating(tStraighten)
            .concatenating(tCropShift)
            .concatenating(tToCanvas)
    }
}

/// 非破壊の編集状態レシピ
public struct PhotoEditState: Equatable, Codable, Sendable {
    public var adjustments: [AdjustmentKind: Double]
    public var disabledAdjustments: Set<AdjustmentKind>
    public var filterPreset: FilterPreset
    public var filterIntensity: Double
    public var crop: CropGeometry
    public var markupDrawingData: Data?
    /// マークアップ描画の基準サイズ（元画像の未回転・未クロップ座標系）
    public var markupReferenceSize: CGSize?

    public static let initial = PhotoEditState()

    public init(
        adjustments: [AdjustmentKind: Double] = [:],
        disabledAdjustments: Set<AdjustmentKind> = [],
        filterPreset: FilterPreset = .original,
        filterIntensity: Double = 100,
        crop: CropGeometry = .initial,
        markupDrawingData: Data? = nil,
        markupReferenceSize: CGSize? = nil
    ) {
        self.adjustments = adjustments
        self.disabledAdjustments = disabledAdjustments
        self.filterPreset = filterPreset
        self.filterIntensity = filterIntensity
        self.crop = crop
        self.markupDrawingData = markupDrawingData
        self.markupReferenceSize = markupReferenceSize
    }

    public func effectiveAdjustment(_ kind: AdjustmentKind) -> Double {
        if disabledAdjustments.contains(kind) { return 0 }
        return adjustments[kind] ?? 0
    }

    public var isModified: Bool {
        self != .initial
    }
}

/// ライブラリ設定
public struct PhotoEditConfiguration: Sendable {
    public var initialMode: PhotoEditMode
    public var showsMarkup: Bool
    public var availableModes: [PhotoEditMode]
    /// 編集プレビュー用プロキシ画像の長辺上限（ピクセル）
    public var previewMaxDimension: CGFloat
    /// 書き出し時の長辺上限（ピクセル、`nil` で元解像度を維持）
    public var exportMaxDimension: CGFloat?

    public init(
        initialMode: PhotoEditMode = .adjust,
        showsMarkup: Bool = true,
        availableModes: [PhotoEditMode] = PhotoEditMode.allCases,
        previewMaxDimension: CGFloat = 1400,
        exportMaxDimension: CGFloat? = nil
    ) {
        self.initialMode = initialMode
        self.showsMarkup = showsMarkup
        self.availableModes = availableModes
        self.previewMaxDimension = previewMaxDimension
        self.exportMaxDimension = exportMaxDimension
    }
}

#if canImport(UIKit)
/// 編集完了時の結果
public struct PhotoEditResult: Sendable {
    public let image: UIImage
    public let state: PhotoEditState

    public init(image: UIImage, state: PhotoEditState) {
        self.image = image
        self.state = state
    }
}
#endif
