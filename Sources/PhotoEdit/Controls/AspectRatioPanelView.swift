import SwiftUI

/// iOS純正写真アプリ風の縦横比選択パネル（SwiftUI）
public struct AspectRatioPanelView: View {
    @Binding public var preset: AspectRatioPreset
    @Binding public var orientation: AspectOrientation
    public let onChange: ((AspectRatioPreset, AspectOrientation) -> Void)?

    @State private var feedbackTrigger: Int = 0

    public init(
        preset: Binding<AspectRatioPreset>,
        orientation: Binding<AspectOrientation>,
        onChange: ((AspectRatioPreset, AspectOrientation) -> Void)? = nil
    ) {
        self._preset = preset
        self._orientation = orientation
        self.onChange = onChange
    }

    private var canToggleOrientation: Bool {
        preset.supportsOrientationToggle
    }

    public var body: some View {
        VStack(spacing: 10) {
            // 上段: 縦向き / 横向きアイコン
            HStack(spacing: 14) {
                orientationButton(
                    target: .portrait,
                    symbol: "rectangle.portrait",
                    accessibilityLabel: String(localized: "aspect.portrait", bundle: .module)
                )
                orientationButton(
                    target: .landscape,
                    symbol: "rectangle",
                    accessibilityLabel: String(localized: "aspect.landscape", bundle: .module)
                )
            }
            .padding(.top, 4)

            // 下段: 横スクロール比率ピル一覧
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(AspectRatioPreset.allCases, id: \.self) { item in
                            let isSelected = item == preset
                            Button {
                                preset = item
                                feedbackTrigger &+= 1
                                withAnimation(.snappy(duration: 0.22)) {
                                    proxy.scrollTo(item, anchor: .center)
                                }
                                onChange?(item, orientation)
                            } label: {
                                Text(item.title(for: orientation))
                                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                                    .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.55))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(
                                        Capsule()
                                            .fill(isSelected ? Color.white.opacity(0.22) : Color.clear)
                                    )
                            }
                            .buttonStyle(.plain)
                            .id(item)
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }
        }
        .frame(height: 92)
        .sensoryFeedback(.selection, trigger: feedbackTrigger)
    }

    private func orientationButton(
        target: AspectOrientation,
        symbol: String,
        accessibilityLabel: String
    ) -> some View {
        let isActive = canToggleOrientation && orientation == target
        return Button {
            guard canToggleOrientation else { return }
            orientation = target
            feedbackTrigger &+= 1
            onChange?(preset, target)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(isActive ? Color.black : Color.white.opacity(0.6))
                .frame(width: 36, height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isActive ? Color.white.opacity(0.92) : Color.white.opacity(0.06))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(isActive ? Color.white : Color.white.opacity(0.28), lineWidth: 1.5)
                )
        }
        .buttonStyle(.plain)
        .disabled(!canToggleOrientation)
        .opacity(canToggleOrientation ? 1.0 : 0.25)
        .accessibilityLabel(accessibilityLabel)
    }
}
