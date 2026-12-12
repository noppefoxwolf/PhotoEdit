#if canImport(UIKit)
import SwiftUI
import UIKit

/// iOS純正写真アプリ風のインタラクティブ・クロップステージ（UIScrollView + CropOverlay）
public struct CropStageView: UIViewRepresentable {
    public let image: UIImage
    @Binding public var crop: CropGeometry
    public let isStraightening: Bool
    public let onCommit: () -> Void

    public init(
        image: UIImage,
        crop: Binding<CropGeometry>,
        isStraightening: Bool,
        onCommit: @escaping () -> Void
    ) {
        self.image = image
        self._crop = crop
        self.isStraightening = isStraightening
        self.onCommit = onCommit
    }

    public func makeUIView(context: Context) -> CropContainerView {
        let view = CropContainerView()
        view.onCropChanged = { updated in
            crop = updated
        }
        view.onCropCommitted = { updated in
            crop = updated
            onCommit()
        }
        view.configure(image: image, crop: crop, isStraightening: isStraightening)
        return view
    }

    public func updateUIView(_ uiView: CropContainerView, context: Context) {
        uiView.onCropChanged = { updated in
            crop = updated
        }
        uiView.onCropCommitted = { updated in
            crop = updated
            onCommit()
        }
        uiView.configure(image: image, crop: crop, isStraightening: isStraightening)
    }
}

// MARK: - CropFrameChromeView (Auto-layouting Border, Grids & Handles)

@MainActor
private final class CropFrameChromeView: UIView {
    private let gridLines: [UIView] = (0..<4).map { _ in UIView() }
    private let fineGridLines: [UIView] = (0..<16).map { _ in UIView() }
    private let cornerBars: [UIView] = (0..<12).map { _ in UIView() }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.borderColor = UIColor.white.withAlphaComponent(0.92).cgColor
        layer.borderWidth = 1.0

        gridLines.forEach {
            $0.backgroundColor = UIColor.white.withAlphaComponent(0.55)
            $0.alpha = 0.45
            addSubview($0)
        }

        fineGridLines.forEach {
            $0.backgroundColor = UIColor.white.withAlphaComponent(0.28)
            $0.alpha = 0
            addSubview($0)
        }

        cornerBars.forEach {
            $0.backgroundColor = .white
            addSubview($0)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setGridState(interacting: Bool, straightening: Bool) {
        let gridAlpha: CGFloat = interacting ? 1.0 : 0.45
        let fineAlpha: CGFloat = straightening ? 1.0 : 0.0
        UIView.animate(withDuration: 0.18) {
            self.gridLines.forEach { $0.alpha = gridAlpha }
            self.fineGridLines.forEach { $0.alpha = fineAlpha }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        let h = bounds.height
        guard w > 0, h > 0 else { return }

        // 3x3 grid (2 vertical + 2 horizontal)
        gridLines[0].frame = CGRect(x: w / 3, y: 0, width: 0.5, height: h)
        gridLines[1].frame = CGRect(x: w * 2 / 3, y: 0, width: 0.5, height: h)
        gridLines[2].frame = CGRect(x: 0, y: h / 3, width: w, height: 0.5)
        gridLines[3].frame = CGRect(x: 0, y: h * 2 / 3, width: w, height: 0.5)

        // 9x9 fine grid (8 vertical + 8 horizontal)
        for i in 0..<8 {
            let frac = CGFloat(i + 1) / 9.0
            fineGridLines[i].frame = CGRect(x: w * frac, y: 0, width: 0.5, height: h)
            fineGridLines[8 + i].frame = CGRect(x: 0, y: h * frac, width: w, height: 0.5)
        }

        // Corner L-brackets (thickness 3, length 20) + 4 Edge center bars (length 22)
        let t: CGFloat = 3
        let l: CGFloat = min(20, w / 3, h / 3)
        let e: CGFloat = min(22, w / 3, h / 3)

        // TL
        cornerBars[0].frame = CGRect(x: -1, y: -1, width: l, height: t)
        cornerBars[1].frame = CGRect(x: -1, y: -1, width: t, height: l)
        // TR
        cornerBars[2].frame = CGRect(x: w - l + 1, y: -1, width: l, height: t)
        cornerBars[3].frame = CGRect(x: w - t + 1, y: -1, width: t, height: l)
        // BL
        cornerBars[4].frame = CGRect(x: -1, y: h - t + 1, width: l, height: t)
        cornerBars[5].frame = CGRect(x: -1, y: h - l + 1, width: t, height: l)
        // BR
        cornerBars[6].frame = CGRect(x: w - l + 1, y: h - t + 1, width: l, height: t)
        cornerBars[7].frame = CGRect(x: w - t + 1, y: h - l + 1, width: t, height: l)
        // Edge center bars (T, B, L, R)
        cornerBars[8].frame  = CGRect(x: (w - e) / 2, y: -1, width: e, height: t)
        cornerBars[9].frame  = CGRect(x: (w - e) / 2, y: h - t + 1, width: e, height: t)
        cornerBars[10].frame = CGRect(x: -1, y: (h - e) / 2, width: t, height: e)
        cornerBars[11].frame = CGRect(x: w - t + 1, y: (h - e) / 2, width: t, height: e)
    }
}

// MARK: - CropContainerView (UIScrollView + Interactive Overlay)

@MainActor
public final class CropContainerView: UIView, UIScrollViewDelegate {

    var onCropChanged: ((CropGeometry) -> Void)?
    var onCropCommitted: ((CropGeometry) -> Void)?

    /// クロップ中心（ステージ中央）を基準に回転・反転アニメーションを行うコンテナ
    private let stageTransformView = UIView()
    private let scrollView = UIScrollView()
    /// UIScrollView がズーム対象にする専用コンテナ（transform は一切触らない）
    private let zoomContainerView = UIView()
    /// 回転・反転・傾きのみを担当する子 ImageView
    private let imageView = UIImageView()
    /// 枠と1フレームもズレない4枚の Dimming ビュー（UIView.animate のスプリングに完全同期）
    private let dimTopView = UIView()
    private let dimBottomView = UIView()
    private let dimLeftView = UIView()
    private let dimRightView = UIView()
    private var dimViews: [UIView] { [dimTopView, dimBottomView, dimLeftView, dimRightView] }
    private let cropChromeView = CropFrameChromeView()

    private var currentCrop: CropGeometry = .initial
    private var rawImageSize: CGSize = .zero
    private var baseFitSize: CGSize = .zero
    private var lastBoundsSize: CGSize = .zero
    private var cropBoxFrame: CGRect = .zero

    private var isInteracting = false
    private var isStraightening = false
    private var activeHandle: CropHandle?
    private var dragStartPoint: CGPoint = .zero
    private var dragStartBox: CGRect = .zero
    private var autoFitWorkItem: DispatchWorkItem?
    private var isUpdatingFromScroll = false

    private let stagePadding: CGFloat = 24
    private let minCropSide: CGFloat = 72
    private let handleFeedback = UIImpactFeedbackGenerator(style: .light)

    private enum CropHandle {
        case topLeft, topRight, bottomLeft, bottomRight
        case top, bottom, left, right
    }

    private enum CropTransition {
        case standard
        case flipHorizontal
        case rotate90CCW
        case rotate90CW
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        backgroundColor = .black
        clipsToBounds = true

        scrollView.delegate = self
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.bounces = true
        scrollView.bouncesZoom = true
        scrollView.alwaysBounceHorizontal = true
        scrollView.alwaysBounceVertical = true
        scrollView.decelerationRate = .normal
        scrollView.clipsToBounds = false
        scrollView.minimumZoomScale = 1.0
        scrollView.maximumZoomScale = 6.0

        stageTransformView.backgroundColor = .clear
        stageTransformView.clipsToBounds = false
        addSubview(stageTransformView)
        stageTransformView.addSubview(scrollView)

        zoomContainerView.backgroundColor = .clear
        zoomContainerView.clipsToBounds = true
        scrollView.addSubview(zoomContainerView)

        imageView.contentMode = .scaleToFill
        zoomContainerView.addSubview(imageView)

        dimViews.forEach {
            $0.backgroundColor = UIColor.black.withAlphaComponent(0.82)
            $0.isUserInteractionEnabled = false
            addSubview($0)
        }

        addSubview(cropChromeView)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleCropPan(_:)))
        pan.delegate = self
        pan.maximumNumberOfTouches = 1
        addGestureRecognizer(pan)

        // ハンドル上をドラッグした時は UIScrollView のパンより先にクロップハンドルを優先させる
        scrollView.panGestureRecognizer.require(toFail: pan)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        scrollView.addGestureRecognizer(doubleTap)
    }

    func configure(image: UIImage, crop: CropGeometry, isStraightening: Bool) {
        let sizeChanged = rawImageSize != image.size
        imageView.image = image
        rawImageSize = image.size

        let prevCrop = currentCrop
        currentCrop = crop
        self.isStraightening = isStraightening

        updateOverlayVisualState(interacting: isInteracting || isStraightening)

        let onlyStraightenChanged =
            !sizeChanged &&
            prevCrop.normalizedRect == crop.normalizedRect &&
            prevCrop.rotationQuarterTurns == crop.rotationQuarterTurns &&
            prevCrop.isFlippedHorizontally == crop.isFlippedHorizontally &&
            prevCrop.aspectRatio == crop.aspectRatio &&
            prevCrop.aspectOrientation == crop.aspectOrientation &&
            prevCrop.straightenDegrees != crop.straightenDegrees

        if onlyStraightenChanged || isStraightening {
            applyImageTransform()
            return
        }

        let needsRelayout = sizeChanged || (prevCrop != crop && !isUpdatingFromScroll && activeHandle == nil)
        if needsRelayout && bounds.width > 0 && bounds.height > 0 {
            let transition: CropTransition = sizeChanged ? .standard : detectTransition(from: prevCrop, to: crop)
            layoutAndFitCrop(animated: !sizeChanged && baseFitSize != .zero, transition: transition)
        } else {
            applyImageTransform()
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        stageTransformView.bounds = bounds
        stageTransformView.center = CGPoint(x: bounds.midX, y: bounds.midY)
        scrollView.frame = stageTransformView.bounds
        if bounds.size != lastBoundsSize && bounds.width > 0 && bounds.height > 0 {
            lastBoundsSize = bounds.size
            layoutAndFitCrop(animated: false)
        }
    }

    private func detectTransition(from prev: CropGeometry, to next: CropGeometry) -> CropTransition {
        if isApproximatelyEqual(prev.flippedHorizontally(), next) {
            return .flipHorizontal
        }
        if isApproximatelyEqual(prev.rotated90CounterClockwise(), next) {
            return .rotate90CCW
        }
        if isApproximatelyEqual(next.rotated90CounterClockwise(), prev) {
            return .rotate90CW
        }
        return .standard
    }

    private func isApproximatelyEqual(_ lhs: CropGeometry, _ rhs: CropGeometry) -> Bool {
        let eps: CGFloat = 0.001
        return lhs.rotationQuarterTurns == rhs.rotationQuarterTurns
            && lhs.isFlippedHorizontally == rhs.isFlippedHorizontally
            && lhs.aspectRatio == rhs.aspectRatio
            && lhs.aspectOrientation == rhs.aspectOrientation
            && abs(lhs.straightenDegrees - rhs.straightenDegrees) < 0.001
            && abs(lhs.normalizedRect.origin.x - rhs.normalizedRect.origin.x) < eps
            && abs(lhs.normalizedRect.origin.y - rhs.normalizedRect.origin.y) < eps
            && abs(lhs.normalizedRect.size.width - rhs.normalizedRect.size.width) < eps
            && abs(lhs.normalizedRect.size.height - rhs.normalizedRect.size.height) < eps
    }

    // MARK: - Effective Size & Transform (Matches ImageRenderEngine exactly)

    private var effectiveImageSize: CGSize {
        currentCrop.effectiveSize(for: rawImageSize)
    }

    private func applyImageTransform() {
        guard baseFitSize.width > 0, baseFitSize.height > 0 else { return }

        let turns = ((currentCrop.rotationQuarterTurns % 4) + 4) % 4
        let isOddTurn = (turns % 2 == 1)

        // imageView の未回転サイズは、奇数90°回転時は baseFitSize の縦横を入れ替えたサイズにする
        let unrotatedSize = isOddTurn
            ? CGSize(width: baseFitSize.height, height: baseFitSize.width)
            : baseFitSize

        imageView.bounds = CGRect(origin: .zero, size: unrotatedSize)
        imageView.center = CGPoint(x: baseFitSize.width / 2, y: baseFitSize.height / 2)

        let effectiveAspect = baseFitSize.width / max(1, baseFitSize.height)
        let straightenZoom = CropGeometry.straightenZoomScale(
            degrees: currentCrop.straightenDegrees,
            aspect: effectiveAspect,
            normalizedRect: currentCrop.normalizedRect
        )

        // 適用順序（ImageRenderEngine と完全一致）:
        // 1. 90°反時計回り回転 -> 2. 有効座標系で左右反転 -> 3. クロップ中心基準の傾き回転 + 内接ズーム
        let flipX: CGFloat = currentCrop.isFlippedHorizontally ? -1 : 1
        let quarterAngle = CGFloat(-turns) * (.pi / 2) // UIKit はY軸下向きのため反時計回りは負角
        let straightenAngle = CGFloat(currentCrop.straightenDegrees * .pi / 180.0)
        let pivotOffsetX = (currentCrop.normalizedRect.midX - 0.5) * baseFitSize.width
        let pivotOffsetY = (currentCrop.normalizedRect.midY - 0.5) * baseFitSize.height

        let tRotate90 = CGAffineTransform(rotationAngle: quarterAngle)
        let tFlip = CGAffineTransform(scaleX: flipX, y: 1)
        let tStraighten = CGAffineTransform(translationX: -pivotOffsetX, y: -pivotOffsetY)
            .concatenating(CGAffineTransform(rotationAngle: straightenAngle))
            .concatenating(CGAffineTransform(scaleX: straightenZoom, y: straightenZoom))
            .concatenating(CGAffineTransform(translationX: pivotOffsetX, y: pivotOffsetY))

        imageView.transform = tRotate90.concatenating(tFlip).concatenating(tStraighten)
    }

    // MARK: - Layout & Auto-fit

    private func layoutAndFitCrop(animated: Bool, transition: CropTransition = .standard) {
        let effSize = effectiveImageSize
        guard bounds.width > 0, bounds.height > 0, effSize.width > 0, effSize.height > 0 else { return }

        autoFitWorkItem?.cancel()
        autoFitWorkItem = nil

        let oldBox = cropBoxFrame
        let availW = max(80, bounds.width - stagePadding * 2)
        let availH = max(80, bounds.height - stagePadding * 2)

        let fitScale = min(availW / effSize.width, availH / effSize.height)
        let newBaseFit = CGSize(width: effSize.width * fitScale, height: effSize.height * fitScale)
        let baseSizeChanged = abs(newBaseFit.width - baseFitSize.width) > 0.5 || abs(newBaseFit.height - baseFitSize.height) > 0.5
        baseFitSize = newBaseFit

        let r = currentCrop.normalizedRect
        let cropBaseW = max(1, r.width * baseFitSize.width)
        let cropBaseH = max(1, r.height * baseFitSize.height)
        let targetZoom = min(6.0, max(1.0, min(availW / cropBaseW, availH / cropBaseH)))

        let targetBoxW = cropBaseW * targetZoom
        let targetBoxH = cropBaseH * targetZoom
        let targetBox = CGRect(
            x: (bounds.width - targetBoxW) / 2,
            y: (bounds.height - targetBoxH) / 2,
            width: targetBoxW,
            height: targetBoxH
        )

        let minScale = max(
            targetBox.width / max(1, baseFitSize.width),
            targetBox.height / max(1, baseFitSize.height)
        )

        let targetOffset = CGPoint(
            x: r.origin.x * baseFitSize.width * targetZoom - targetBox.minX,
            y: r.origin.y * baseFitSize.height * targetZoom - targetBox.minY
        )

        let duration: TimeInterval = animated ? 0.34 : 0
        cropBoxFrame = targetBox

        if animated && transition != .standard && !oldBox.isEmpty {
            let undoTransform: CGAffineTransform
            switch transition {
            case .flipHorizontal:
                undoTransform = CGAffineTransform(scaleX: -1, y: 1)
            case .rotate90CCW:
                let scaleFactor = oldBox.width / max(1, targetBox.height)
                undoTransform = CGAffineTransform(rotationAngle: .pi / 2)
                    .scaledBy(x: scaleFactor, y: scaleFactor)
            case .rotate90CW:
                let scaleFactor = oldBox.width / max(1, targetBox.height)
                undoTransform = CGAffineTransform(rotationAngle: -.pi / 2)
                    .scaledBy(x: scaleFactor, y: scaleFactor)
            case .standard:
                undoTransform = .identity
            }

            let centerShift = CGAffineTransform(
                translationX: oldBox.midX - targetBox.midX,
                y: oldBox.midY - targetBox.midY
            )
            let currentStageTransform = stageTransformView.layer.presentation()?.affineTransform()
                ?? stageTransformView.transform

            UIView.performWithoutAnimation {
                self.scrollView.zoomScale = 1.0
                self.zoomContainerView.frame = CGRect(origin: .zero, size: self.baseFitSize)
                self.scrollView.contentSize = self.baseFitSize
                self.applyImageTransform()
                self.scrollView.minimumZoomScale = minScale
                self.scrollView.zoomScale = targetZoom
                self.updateScrollInsets(for: targetBox)
                self.scrollView.contentOffset = targetOffset
                self.stageTransformView.layer.removeAllAnimations()
                self.stageTransformView.transform = undoTransform
                    .concatenating(centerShift)
                    .concatenating(currentStageTransform)
                if transition == .flipHorizontal && oldBox == targetBox {
                    self.cropChromeView.frame = targetBox
                    self.cropChromeView.layoutIfNeeded()
                    self.layoutDimViews(around: targetBox)
                }
            }

            UIView.animate(
                withDuration: duration,
                delay: 0,
                usingSpringWithDamping: 0.9,
                initialSpringVelocity: 0.2,
                options: [.allowUserInteraction, .beginFromCurrentState]
            ) {
                self.stageTransformView.transform = .identity
                self.cropChromeView.frame = targetBox
                self.cropChromeView.layoutIfNeeded()
                self.layoutDimViews(around: targetBox)
            }
            return
        }

        if baseSizeChanged && !animated {
            scrollView.zoomScale = 1.0
            zoomContainerView.frame = CGRect(origin: .zero, size: baseFitSize)
            scrollView.contentSize = baseFitSize
        }
        scrollView.minimumZoomScale = minScale

        let applyBlock = {
            if baseSizeChanged && animated {
                self.scrollView.zoomScale = 1.0
                self.zoomContainerView.frame = CGRect(origin: .zero, size: self.baseFitSize)
                self.scrollView.contentSize = self.baseFitSize
            }
            self.stageTransformView.transform = .identity
            self.applyImageTransform()
            self.scrollView.zoomScale = targetZoom
            self.updateScrollInsets(for: targetBox)
            self.scrollView.contentOffset = targetOffset
            self.cropChromeView.frame = targetBox
            self.cropChromeView.layoutIfNeeded()
            self.layoutDimViews(around: targetBox)
        }

        if animated {
            UIView.animate(
                withDuration: duration,
                delay: 0,
                usingSpringWithDamping: 0.9,
                initialSpringVelocity: 0.2,
                options: [.allowUserInteraction, .beginFromCurrentState]
            ) {
                applyBlock()
            }
        } else {
            applyBlock()
        }
    }

    private func updateScrollInsets(for box: CGRect) {
        scrollView.contentInset = UIEdgeInsets(
            top: box.minY,
            left: box.minX,
            bottom: max(0, bounds.height - box.maxY),
            right: max(0, bounds.width - box.maxX)
        )
    }

    private func updateOverlayVisualState(interacting: Bool) {
        let color = UIColor.black.withAlphaComponent(interacting ? 0.48 : 0.82)
        UIView.animate(withDuration: 0.2) {
            self.dimViews.forEach { $0.backgroundColor = color }
        }
        cropChromeView.setGridState(interacting: interacting, straightening: isStraightening)
    }

    private func layoutDimViews(around box: CGRect) {
        let w = bounds.width
        let h = bounds.height
        dimTopView.frame = CGRect(x: 0, y: 0, width: w, height: max(0, box.minY))
        dimBottomView.frame = CGRect(x: 0, y: box.maxY, width: w, height: max(0, h - box.maxY))
        dimLeftView.frame = CGRect(x: 0, y: box.minY, width: max(0, box.minX), height: max(0, box.height))
        dimRightView.frame = CGRect(x: box.maxX, y: box.minY, width: max(0, w - box.maxX), height: max(0, box.height))
    }

    // MARK: - Sync Scroll -> Normalized Rect

    private func syncNormalizedRectFromScroll(commit: Bool) {
        guard baseFitSize.width > 0, baseFitSize.height > 0 else { return }
        let scale = max(0.01, scrollView.zoomScale)
        let totalW = baseFitSize.width * scale
        let totalH = baseFitSize.height * scale

        let rawX = (scrollView.contentOffset.x + cropBoxFrame.minX) / totalW
        let rawY = (scrollView.contentOffset.y + cropBoxFrame.minY) / totalH
        let rawW = cropBoxFrame.width / totalW
        let rawH = cropBoxFrame.height / totalH

        let minNormW = min(0.5, minCropSide / max(1, totalW))
        let minNormH = min(0.5, minCropSide / max(1, totalH))
        let w = min(1.0, max(minNormW, rawW))
        let h = min(1.0, max(minNormH, rawH))
        let x = min(1.0 - w, max(0.0, rawX))
        let y = min(1.0 - h, max(0.0, rawY))

        isUpdatingFromScroll = true
        currentCrop.normalizedRect = CGRect(x: x, y: y, width: w, height: h)
        if commit {
            onCropCommitted?(currentCrop)
        } else {
            onCropChanged?(currentCrop)
        }
        isUpdatingFromScroll = false
    }

    // MARK: - UIScrollViewDelegate

    public func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        zoomContainerView
    }

    public func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        autoFitWorkItem?.cancel()
        isInteracting = true
        updateOverlayVisualState(interacting: true)
    }

    public func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
        autoFitWorkItem?.cancel()
        isInteracting = true
        updateOverlayVisualState(interacting: true)
    }

    public func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard isInteracting else { return }
        syncNormalizedRectFromScroll(commit: false)
    }

    public func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate {
            isInteracting = false
            updateOverlayVisualState(interacting: isStraightening)
            syncNormalizedRectFromScroll(commit: true)
        }
    }

    public func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        isInteracting = false
        updateOverlayVisualState(interacting: isStraightening)
        syncNormalizedRectFromScroll(commit: true)
    }

    public func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        isInteracting = false
        updateOverlayVisualState(interacting: isStraightening)
        syncNormalizedRectFromScroll(commit: true)
    }

    // MARK: - Hit Testing (Intercept handle touches before UIScrollView)

    public override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if hitTestHandle(at: point) != nil {
            return self
        }
        return super.hitTest(point, with: event)
    }

    // MARK: - Handle Dragging (Image-Bounded & Exact Anchor Aspect Lock)

    private func hitTestHandle(at pt: CGPoint) -> CropHandle? {
        let r = cropBoxFrame
        guard !r.isEmpty else { return nil }
        let cornerRadius = min(44, min(r.width, r.height) * 0.38)
        let edgeMargin: CGFloat = 34

        let corners: [(CGPoint, CropHandle)] = [
            (CGPoint(x: r.minX, y: r.minY), .topLeft),
            (CGPoint(x: r.maxX, y: r.minY), .topRight),
            (CGPoint(x: r.minX, y: r.maxY), .bottomLeft),
            (CGPoint(x: r.maxX, y: r.maxY), .bottomRight),
        ]
        var nearestCorner: (CropHandle, CGFloat)?
        for (c, handle) in corners {
            let d = hypot(pt.x - c.x, pt.y - c.y)
            if d <= cornerRadius {
                if nearestCorner == nil || d < nearestCorner!.1 {
                    nearestCorner = (handle, d)
                }
            }
        }
        if let hit = nearestCorner {
            return hit.0
        }

        if abs(pt.y - r.minY) <= edgeMargin && pt.x >= r.minX - edgeMargin && pt.x <= r.maxX + edgeMargin { return .top }
        if abs(pt.y - r.maxY) <= edgeMargin && pt.x >= r.minX - edgeMargin && pt.x <= r.maxX + edgeMargin { return .bottom }
        if abs(pt.x - r.minX) <= edgeMargin && pt.y >= r.minY - edgeMargin && pt.y <= r.maxY + edgeMargin { return .left }
        if abs(pt.x - r.maxX) <= edgeMargin && pt.y >= r.minY - edgeMargin && pt.y <= r.maxY + edgeMargin { return .right }
        return nil
    }

    @objc private func handleCropPan(_ gesture: UIPanGestureRecognizer) {
        let pt = gesture.location(in: self)

        switch gesture.state {
        case .began:
            guard let handle = hitTestHandle(at: pt) else { return }
            autoFitWorkItem?.cancel()
            activeHandle = handle
            dragStartPoint = pt
            dragStartBox = cropBoxFrame
            isInteracting = true
            handleFeedback.impactOccurred()
            updateOverlayVisualState(interacting: true)

        case .changed:
            guard let handle = activeHandle else { return }
            let dx = pt.x - dragStartPoint.x
            let dy = pt.y - dragStartPoint.y

            // 画像の表示範囲とステージパディング枠の交差領域内に厳密に制限
            let stageLimit = bounds.insetBy(dx: stagePadding, dy: stagePadding)
            let imageFrameInSelf = scrollView.convert(zoomContainerView.frame, to: self)
            let allowedRect = stageLimit.intersection(imageFrameInSelf)
            guard !allowedRect.isNull, allowedRect.width >= minCropSide, allowedRect.height >= minCropSide else { return }

            let effSize = effectiveImageSize
            let origRatio = effSize.width / max(1, effSize.height)
            let lockedRatio = currentCrop.aspectRatio.aspectRatio(for: currentCrop.aspectOrientation, originalRatio: origRatio)

            let next: CGRect
            if let ratio = lockedRatio {
                next = computeLockedAspectBox(
                    handle: handle,
                    startBox: dragStartBox,
                    dx: dx,
                    dy: dy,
                    ratio: ratio,
                    allowedRect: allowedRect
                )
            } else {
                next = computeFreeBox(
                    handle: handle,
                    startBox: dragStartBox,
                    dx: dx,
                    dy: dy,
                    allowedRect: allowedRect
                )
            }

            cropBoxFrame = next
            cropChromeView.frame = next
            updateScrollInsets(for: next)
            layoutDimViews(around: next)
            syncNormalizedRectFromScroll(commit: false)

        case .ended, .cancelled:
            guard activeHandle != nil else { return }
            activeHandle = nil
            isInteracting = false
            updateOverlayVisualState(interacting: isStraightening)
            syncNormalizedRectFromScroll(commit: true)

            let work = DispatchWorkItem { [weak self] in
                self?.layoutAndFitCrop(animated: true)
            }
            autoFitWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.28, execute: work)

        default:
            break
        }
    }

    private func computeFreeBox(
        handle: CropHandle,
        startBox: CGRect,
        dx: CGFloat,
        dy: CGFloat,
        allowedRect: CGRect
    ) -> CGRect {
        var minX = startBox.minX
        var maxX = startBox.maxX
        var minY = startBox.minY
        var maxY = startBox.maxY

        switch handle {
        case .topLeft:
            minX = min(maxX - minCropSide, max(allowedRect.minX, startBox.minX + dx))
            minY = min(maxY - minCropSide, max(allowedRect.minY, startBox.minY + dy))
        case .topRight:
            maxX = max(minX + minCropSide, min(allowedRect.maxX, startBox.maxX + dx))
            minY = min(maxY - minCropSide, max(allowedRect.minY, startBox.minY + dy))
        case .bottomLeft:
            minX = min(maxX - minCropSide, max(allowedRect.minX, startBox.minX + dx))
            maxY = max(minY + minCropSide, min(allowedRect.maxY, startBox.maxY + dy))
        case .bottomRight:
            maxX = max(minX + minCropSide, min(allowedRect.maxX, startBox.maxX + dx))
            maxY = max(minY + minCropSide, min(allowedRect.maxY, startBox.maxY + dy))
        case .top:
            minY = min(maxY - minCropSide, max(allowedRect.minY, startBox.minY + dy))
        case .bottom:
            maxY = max(minY + minCropSide, min(allowedRect.maxY, startBox.maxY + dy))
        case .left:
            minX = min(maxX - minCropSide, max(allowedRect.minX, startBox.minX + dx))
        case .right:
            maxX = max(minX + minCropSide, min(allowedRect.maxX, startBox.maxX + dx))
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// 固定アンカー点（コーナーは対角点、辺は対辺の中点）を厳密に保持したアスペクト比ロック計算
    private func computeLockedAspectBox(
        handle: CropHandle,
        startBox: CGRect,
        dx: CGFloat,
        dy: CGFloat,
        ratio: CGFloat,
        allowedRect: CGRect
    ) -> CGRect {
        let minW = max(minCropSide, minCropSide * ratio)
        let minH = minW / ratio

        switch handle {
        case .topLeft:
            let anchorX = startBox.maxX
            let anchorY = startBox.maxY
            let maxW = min(anchorX - allowedRect.minX, (anchorY - allowedRect.minY) * ratio)
            let desiredW = max(minW, min(maxW, startBox.width - dx))
            let desiredH = desiredW / ratio
            return CGRect(x: anchorX - desiredW, y: anchorY - desiredH, width: desiredW, height: desiredH)

        case .topRight:
            let anchorX = startBox.minX
            let anchorY = startBox.maxY
            let maxW = min(allowedRect.maxX - anchorX, (anchorY - allowedRect.minY) * ratio)
            let desiredW = max(minW, min(maxW, startBox.width + dx))
            let desiredH = desiredW / ratio
            return CGRect(x: anchorX, y: anchorY - desiredH, width: desiredW, height: desiredH)

        case .bottomLeft:
            let anchorX = startBox.maxX
            let anchorY = startBox.minY
            let maxW = min(anchorX - allowedRect.minX, (allowedRect.maxY - anchorY) * ratio)
            let desiredW = max(minW, min(maxW, startBox.width - dx))
            let desiredH = desiredW / ratio
            return CGRect(x: anchorX - desiredW, y: anchorY, width: desiredW, height: desiredH)

        case .bottomRight:
            let anchorX = startBox.minX
            let anchorY = startBox.minY
            let maxW = min(allowedRect.maxX - anchorX, (allowedRect.maxY - anchorY) * ratio)
            let desiredW = max(minW, min(maxW, startBox.width + dx))
            let desiredH = desiredW / ratio
            return CGRect(x: anchorX, y: anchorY, width: desiredW, height: desiredH)

        case .top:
            let anchorY = startBox.maxY
            let maxH = min(anchorY - allowedRect.minY, allowedRect.width / ratio)
            let desiredH = max(minH, min(maxH, startBox.height - dy))
            let desiredW = desiredH * ratio
            let x = min(allowedRect.maxX - desiredW, max(allowedRect.minX, startBox.midX - desiredW / 2))
            return CGRect(x: x, y: anchorY - desiredH, width: desiredW, height: desiredH)

        case .bottom:
            let anchorY = startBox.minY
            let maxH = min(allowedRect.maxY - anchorY, allowedRect.width / ratio)
            let desiredH = max(minH, min(maxH, startBox.height + dy))
            let desiredW = desiredH * ratio
            let x = min(allowedRect.maxX - desiredW, max(allowedRect.minX, startBox.midX - desiredW / 2))
            return CGRect(x: x, y: anchorY, width: desiredW, height: desiredH)

        case .left:
            let anchorX = startBox.maxX
            let maxW = min(anchorX - allowedRect.minX, allowedRect.height * ratio)
            let desiredW = max(minW, min(maxW, startBox.width - dx))
            let desiredH = desiredW / ratio
            let y = min(allowedRect.maxY - desiredH, max(allowedRect.minY, startBox.midY - desiredH / 2))
            return CGRect(x: anchorX - desiredW, y: y, width: desiredW, height: desiredH)

        case .right:
            let anchorX = startBox.minX
            let maxW = min(allowedRect.maxX - anchorX, allowedRect.height * ratio)
            let desiredW = max(minW, min(maxW, startBox.width + dx))
            let desiredH = desiredW / ratio
            let y = min(allowedRect.maxY - desiredH, max(allowedRect.minY, startBox.midY - desiredH / 2))
            return CGRect(x: anchorX, y: y, width: desiredW, height: desiredH)
        }
    }

    @objc private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        let r = currentCrop.normalizedRect
        let effSize = effectiveImageSize
        let origRatio = effSize.width / max(1, effSize.height)

        if let lockedRatio = currentCrop.aspectRatio.aspectRatio(for: currentCrop.aspectOrientation, originalRatio: origRatio) {
            // アスペクト比ロックを維持したまま最大フィット ⇔ 2倍ズームをトグル
            let normRatio = lockedRatio / origRatio
            let fullW: CGFloat = normRatio > 1 ? 1.0 : normRatio
            let fullH: CGFloat = normRatio > 1 ? 1.0 / normRatio : 1.0

            if r.width < fullW * 0.9 {
                currentCrop.normalizedRect = CGRect(x: (1 - fullW) / 2, y: (1 - fullH) / 2, width: fullW, height: fullH)
            } else {
                let zw = fullW * 0.5
                let zh = fullH * 0.5
                currentCrop.normalizedRect = CGRect(x: (1 - zw) / 2, y: (1 - zh) / 2, width: zw, height: zh)
            }
        } else {
            if r.width < 0.95 || r.height < 0.95 {
                currentCrop.normalizedRect = CGRect(x: 0, y: 0, width: 1, height: 1)
            } else {
                currentCrop.normalizedRect = CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
            }
        }

        onCropCommitted?(currentCrop)
        layoutAndFitCrop(animated: true)
    }
}

extension CropContainerView: UIGestureRecognizerDelegate {
    public override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer is UIPanGestureRecognizer {
            return hitTestHandle(at: gestureRecognizer.location(in: self)) != nil
        }
        return true
    }
}
#endif
