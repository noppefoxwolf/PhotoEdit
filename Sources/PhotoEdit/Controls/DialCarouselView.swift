import SwiftUI

/// ダイヤル項目の表示データ
public struct DialItemModel: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let systemImageName: String
    public let value: Double
    public let maxAbsValue: Double
    public let unit: String
    public let isDisabled: Bool

    public init(
        id: String,
        title: String,
        systemImageName: String,
        value: Double = 0,
        maxAbsValue: Double = 100,
        unit: String = "",
        isDisabled: Bool = false
    ) {
        self.id = id
        self.title = title
        self.systemImageName = systemImageName
        self.value = value
        self.maxAbsValue = maxAbsValue
        self.unit = unit
        self.isDisabled = isDisabled
    }
}

/// iOS純正写真アプリ風の丸型円弧プログレス付き調整ダイヤルカルーセル（SwiftUI）
public struct DialCarouselView: View {
    public let items: [DialItemModel]
    public let selectedID: String?
    public let onSelectItem: (_ id: String, _ isToggle: Bool) -> Void

    @State private var feedbackTrigger: Int = 0

    public init(
        items: [DialItemModel],
        selectedID: String?,
        onSelectItem: @escaping (_ id: String, _ isToggle: Bool) -> Void
    ) {
        self.items = items
        self.selectedID = selectedID
        self.onSelectItem = onSelectItem
    }

    public var body: some View {
        GeometryReader { geometry in
            let sideMargin = max(16, (geometry.size.width - 54) / 2)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(items) { item in
                            DialItemView(
                                item: item,
                                isSelected: item.id == selectedID
                            )
                            .id(item.id)
                            .onTapGesture {
                                let isToggle = (item.id == selectedID) && (abs(item.value) > 0.0001)
                                feedbackTrigger &+= 1
                                withAnimation(.snappy(duration: 0.25)) {
                                    proxy.scrollTo(item.id, anchor: .center)
                                }
                                onSelectItem(item.id, isToggle)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .contentMargins(.horizontal, sideMargin, for: .scrollContent)
            }
        }
        .frame(height: 64)
        .sensoryFeedback(.selection, trigger: feedbackTrigger)
    }
}

private struct DialItemView: View {
    let item: DialItemModel
    let isSelected: Bool

    private var hasValue: Bool {
        abs(item.value) > 0.0001 && !item.isDisabled
    }

    private var progress: CGFloat {
        item.isDisabled ? 0 : CGFloat(min(1.0, abs(item.value) / max(1, item.maxAbsValue)))
    }

    private var formattedValue: String {
        let intVal = Int(round(item.value))
        return (intVal > 0 ? "+" : "") + "\(intVal)\(item.unit)"
    }

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                Circle()
                    .fill(Color.white.opacity(isSelected ? 0.18 : 0.08))

                Circle()
                    .stroke(Color.white.opacity(0.14), lineWidth: 2)

                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(
                        item.value < 0 ? Color.white : Color.yellow,
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))

                if isSelected && hasValue {
                    Text(formattedValue)
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color.yellow)
                } else {
                    Image(systemName: item.systemImageName)
                        .font(.system(size: 18, weight: .regular))
                        .foregroundStyle(Color.white)
                }
            }
            .frame(width: 48, height: 48)
            .scaleEffect(isSelected ? 1.06 : 1.0)
            .opacity(item.isDisabled ? 0.45 : 1.0)
            .animation(.snappy(duration: 0.18), value: isSelected)

            Circle()
                .fill(hasValue ? Color.yellow : Color.clear)
                .frame(width: 4, height: 4)
        }
        .frame(width: 54)
        .contentShape(Rectangle())
    }
}
