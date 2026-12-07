import Foundation

/// メインの編集モード
public enum PhotoEditMode: String, CaseIterable, Hashable, Codable, Sendable {
    case adjust
    case filters
    case crop

    public var title: String {
        switch self {
        case .adjust: return String(localized: "mode.adjust", bundle: .module)
        case .filters: return String(localized: "mode.filters", bundle: .module)
        case .crop: return String(localized: "mode.crop", bundle: .module)
        }
    }

    public var systemImageName: String {
        switch self {
        case .adjust: return "dial.low"
        case .filters: return "camera.filters"
        case .crop: return "crop.rotate"
        }
    }
}

/// 調整パラメータの種類
public enum AdjustmentKind: String, CaseIterable, Hashable, Codable, Sendable {
    case auto
    case exposure
    case brilliance
    case highlights
    case shadows
    case contrast
    case brightness
    case saturation
    case warmth
    case tint
    case vignette

    public var title: String {
        switch self {
        case .auto: return String(localized: "adjustment.auto", bundle: .module)
        case .exposure: return String(localized: "adjustment.exposure", bundle: .module)
        case .brilliance: return String(localized: "adjustment.brilliance", bundle: .module)
        case .highlights: return String(localized: "adjustment.highlights", bundle: .module)
        case .shadows: return String(localized: "adjustment.shadows", bundle: .module)
        case .contrast: return String(localized: "adjustment.contrast", bundle: .module)
        case .brightness: return String(localized: "adjustment.brightness", bundle: .module)
        case .saturation: return String(localized: "adjustment.saturation", bundle: .module)
        case .warmth: return String(localized: "adjustment.warmth", bundle: .module)
        case .tint: return String(localized: "adjustment.tint", bundle: .module)
        case .vignette: return String(localized: "adjustment.vignette", bundle: .module)
        }
    }

    public var systemImageName: String {
        switch self {
        case .auto: return "wand.and.stars"
        case .exposure: return "plusminus.circle"
        case .brilliance: return "sun.max.circle"
        case .highlights: return "circle.lefthalf.filled"
        case .shadows: return "circle.righthalf.filled"
        case .contrast: return "circle.lefthalf.striped.horizontal"
        case .brightness: return "sun.min"
        case .saturation: return "drop.halffull"
        case .warmth: return "thermometer.medium"
        case .tint: return "drop"
        case .vignette: return "viewfinder.circle"
        }
    }
}

/// フィルタプリセット
public enum FilterPreset: String, CaseIterable, Hashable, Codable, Sendable {
    case original
    case vivid
    case vividWarm
    case vividCool
    case dramatic
    case mono
    case silvertone
    case noir

    public var title: String {
        switch self {
        case .original: return String(localized: "filter.original", bundle: .module)
        case .vivid: return String(localized: "filter.vivid", bundle: .module)
        case .vividWarm: return String(localized: "filter.vividWarm", bundle: .module)
        case .vividCool: return String(localized: "filter.vividCool", bundle: .module)
        case .dramatic: return String(localized: "filter.dramatic", bundle: .module)
        case .mono: return String(localized: "filter.mono", bundle: .module)
        case .silvertone: return String(localized: "filter.silvertone", bundle: .module)
        case .noir: return String(localized: "filter.noir", bundle: .module)
        }
    }
}

/// アスペクト比の向き
public enum AspectOrientation: String, Hashable, Codable, Sendable {
    case portrait
    case landscape
}

/// アスペクト比プリセット
public enum AspectRatioPreset: String, CaseIterable, Hashable, Codable, Sendable {
    case original
    case free
    case square
    case wallpaper
    case ratio9x16
    case ratio4x5
    case ratio5x7
    case ratio3x4
    case ratio3x5
    case ratio2x3

    public var supportsOrientationToggle: Bool {
        switch self {
        case .free, .square, .wallpaper:
            return false
        case .original, .ratio9x16, .ratio4x5, .ratio5x7, .ratio3x4, .ratio3x5, .ratio2x3:
            return true
        }
    }

    public func title(for orientation: AspectOrientation) -> String {
        switch self {
        case .original: return String(localized: "aspect.original", bundle: .module)
        case .free: return String(localized: "aspect.free", bundle: .module)
        case .square: return String(localized: "aspect.square", bundle: .module)
        case .wallpaper: return String(localized: "aspect.wallpaper", bundle: .module)
        case .ratio9x16: return orientation == .landscape ? "16:9" : "9:16"
        case .ratio4x5: return orientation == .landscape ? "5:4" : "4:5"
        case .ratio5x7: return orientation == .landscape ? "7:5" : "5:7"
        case .ratio3x4: return orientation == .landscape ? "4:3" : "3:4"
        case .ratio3x5: return orientation == .landscape ? "5:3" : "3:5"
        case .ratio2x3: return orientation == .landscape ? "3:2" : "2:3"
        }
    }

    /// 縦横比 (width / height)。`.free` は `nil`、`.original` は呼び出し側で元画像比率を使用。
    public func aspectRatio(for orientation: AspectOrientation, originalRatio: CGFloat) -> CGFloat? {
        switch self {
        case .free:
            return nil
        case .original:
            return orientation == .landscape ? max(originalRatio, 1 / originalRatio) : min(originalRatio, 1 / originalRatio)
        case .square:
            return 1.0
        case .wallpaper:
            return 9.0 / 19.5
        case .ratio9x16:
            return orientation == .landscape ? 16.0 / 9.0 : 9.0 / 16.0
        case .ratio4x5:
            return orientation == .landscape ? 5.0 / 4.0 : 4.0 / 5.0
        case .ratio5x7:
            return orientation == .landscape ? 7.0 / 5.0 : 5.0 / 7.0
        case .ratio3x4:
            return orientation == .landscape ? 4.0 / 3.0 : 3.0 / 4.0
        case .ratio3x5:
            return orientation == .landscape ? 5.0 / 3.0 : 3.0 / 5.0
        case .ratio2x3:
            return orientation == .landscape ? 3.0 / 2.0 : 2.0 / 3.0
        }
    }
}
