import Foundation
import Observation

/// 編集状態と Undo / Redo 履歴を管理するストア
@MainActor
@Observable
public final class PhotoEditStore {
    public var state: PhotoEditState
    public var activeMode: PhotoEditMode
    public var selectedAdjustment: AdjustmentKind = .exposure
    public var isAspectPanelOpen: Bool = false
    public var isShowingOriginal: Bool = false

    private var history: [PhotoEditState]
    private var historyIndex: Int

    public init(
        initialState: PhotoEditState = .initial,
        initialMode: PhotoEditMode = .adjust
    ) {
        self.state = initialState
        self.activeMode = initialMode
        self.history = [initialState]
        self.historyIndex = 0
    }

    public var canUndo: Bool {
        historyIndex > 0
    }

    public var canRedo: Bool {
        historyIndex < history.count - 1
    }

    public var canReset: Bool {
        state.isModified
    }

    public func commitHistory() {
        guard history[historyIndex] != state else { return }
        if historyIndex < history.count - 1 {
            history.removeSubrange((historyIndex + 1)...)
        }
        history.append(state)
        historyIndex = history.count - 1
    }

    public func undo() {
        guard canUndo else { return }
        historyIndex -= 1
        state = history[historyIndex]
    }

    public func redo() {
        guard canRedo else { return }
        historyIndex += 1
        state = history[historyIndex]
    }

    public func reset() {
        state = .initial
        commitHistory()
    }

    public func setAdjustment(_ kind: AdjustmentKind, value: Double) {
        state.adjustments[kind] = value
        state.disabledAdjustments.remove(kind)
    }

    public func toggleAdjustmentDisabled(_ kind: AdjustmentKind) {
        if state.disabledAdjustments.contains(kind) {
            state.disabledAdjustments.remove(kind)
        } else {
            state.disabledAdjustments.insert(kind)
        }
        commitHistory()
    }

    public func rotate90CounterClockwise() {
        state.crop.rotationQuarterTurns = (state.crop.rotationQuarterTurns + 1) % 4
        commitHistory()
    }

    public func toggleFlipHorizontal() {
        state.crop.isFlippedHorizontally.toggle()
        commitHistory()
    }

    public func applyAspectRatio(
        _ preset: AspectRatioPreset,
        orientation: AspectOrientation,
        originalAspectRatio: CGFloat
    ) {
        state.crop.aspectRatio = preset
        state.crop.aspectOrientation = orientation

        if let targetRatio = preset.aspectRatio(for: orientation, originalRatio: originalAspectRatio),
           originalAspectRatio > 0 {
            let normRatio = targetRatio / originalAspectRatio
            let w: CGFloat
            let h: CGFloat
            if normRatio > 1 {
                w = 1
                h = 1 / normRatio
            } else {
                h = 1
                w = normRatio
            }
            state.crop.normalizedRect = CGRect(
                x: (1 - w) / 2,
                y: (1 - h) / 2,
                width: w,
                height: h
            )
        } else {
            state.crop.normalizedRect = CGRect(x: 0, y: 0, width: 1, height: 1)
        }
        commitHistory()
    }
}
