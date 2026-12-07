import SwiftUI

/// フローティングカプセル型のメインモード切替タブバー（調整 / フィルタ / 切り取り）
public struct ModeTabBar: View {
    @Binding public var selectedMode: PhotoEditMode
    public let modes: [PhotoEditMode]
    public let onSelectMode: ((PhotoEditMode) -> Void)?

    @Namespace private var selectionNamespace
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
        HStack(spacing: 4) {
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
                        Image(systemName: mode.systemImageName)
                            .font(.system(size: 17, weight: isSelected ? .semibold : .regular))
                        Text(mode.title)
                            .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                    }
                    .foregroundStyle(isSelected ? Color.yellow : Color.white.opacity(0.65))
                    .frame(minWidth: 74, minHeight: 46)
                    .padding(.horizontal, 6)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(Color.white.opacity(0.16))
                                .matchedGeometryEffect(id: "modeTabHighlight", in: selectionNamespace)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(5)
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
        .sensoryFeedback(.selection, trigger: feedbackTrigger)
    }
}
