import SwiftUI

/// Liquid Glass のフローティングモード切替タブバー（調整 / フィルタ / 切り取り）
public struct ModeTabBar: View {
    @Binding public var selectedMode: PhotoEditMode
    public let modes: [PhotoEditMode]
    public let onSelectMode: ((PhotoEditMode) -> Void)?

    @Namespace private var indicatorNamespace
    @State private var feedbackTrigger: Int = 0

    public init(
        selectedMode: Binding<PhotoEditMode>,
        modes: [PhotoEditMode] = PhotoEditMode.allCases,
        onSelectMode: ((PhotoEditMode) -> Void)? = nil
    ) {
        self._selectedMode = selectedMode
        self.modes = modes
        self.onSelectMode = onSelectMode
    }

    public var body: some View {
        let content = HStack(spacing: 8) {
            ForEach(modes, id: \.self) { mode in
                let isSelected = (mode == selectedMode)
                Button {
                    guard mode != selectedMode else { return }
                    feedbackTrigger &+= 1
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        selectedMode = mode
                    }
                    onSelectMode?(mode)
                } label: {
                    VStack(spacing: 3) {
                        // 選択中インジケーター（黄色の下向き三角）
                        ZStack {
                            if isSelected {
                                DownTriangle()
                                    .fill(Color.yellow)
                                    .frame(width: 7, height: 4)
                                    .matchedGeometryEffect(id: "modeTabTriangle", in: indicatorNamespace)
                            }
                        }
                        .frame(height: 5)

                        Image(systemName: mode.systemImageName)
                            .font(.system(size: 18, weight: isSelected ? .semibold : .regular))
                        Text(mode.title)
                            .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                    }
                    .foregroundStyle(isSelected ? Color.yellow : Color.white.opacity(0.5))
                    .frame(minWidth: 68, minHeight: 46)
                    .padding(.horizontal, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)

        Group {
            if #available(iOS 26.0, *) {
                content
                    .glassEffect(.regular.interactive(), in: .capsule)
            } else {
                content
                    .background(
                        Capsule()
                            .fill(.ultraThinMaterial)
                            .environment(\.colorScheme, .dark)
                    )
                    .overlay(
                        Capsule()
                            .stroke(Color.white.opacity(0.16), lineWidth: 0.75)
                    )
                    .shadow(color: .black.opacity(0.45), radius: 16, x: 0, y: 8)
            }
        }
        .sensoryFeedback(.selection, trigger: feedbackTrigger)
    }
}

private struct DownTriangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
