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

    /// 傾き時に四隅に黒帯が出ない厳密な内接ズーム倍率
    public static func straightenZoomScale(degrees: Double, aspect: CGFloat) -> CGFloat {
        let rad = abs(degrees) * .pi / 180.0
        guard rad > 0.0001, aspect > 0 else { return 1.0 }
        let k = max(aspect, 1.0 / aspect)
        return CGFloat(cos(rad)) + CGFloat(sin(rad)) * k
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
    /// マークアップ描画時のキャンバス基準サイズ（ポイント）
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
