import SwiftUI

/// iOS純正写真アプリ風の目盛り付き精密ルーラースライダー（SwiftUI）
public struct RulerSliderView: View {
    @Binding public var value: Double
    public let range: ClosedRange<Double>
    public let tickStep: Double
    public let snapsToZero: Bool
    public let onEditingEnded: ((Double) -> Void)?

    @State private var dragStartValue: Double?
    @State private var tickTrigger: Int = 0
    @State private var zeroSnapTrigger: Int = 0

    private let tickSpacing: CGFloat = 9

    public init(
        value: Binding<Double>,
        in range: ClosedRange<Double> = -100...100,
        tickStep: Double = 5,
        snapsToZero: Bool = true,
        onEditingEnded: ((Double) -> Void)? = nil
    ) {
        self._value = value
        self.range = range
        self.tickStep = tickStep
        self.snapsToZero = snapsToZero
        self.onEditingEnded = onEditingEnded
    }

    private var tickCount: Int {
        max(1, Int(round((range.upperBound - range.lowerBound) / max(0.1, tickStep))))
    }

    private var totalTicksWidth: CGFloat {
        CGFloat(tickCount) * tickSpacing
    }

    private var activeTickIndex: Int {
        let idx = Int(round((value - range.lowerBound) / max(0.1, tickStep)))
        return min(tickCount, max(0, idx))
    }

    public var body: some View {
        GeometryReader { proxy in
            let midX = proxy.size.width / 2
            let span = max(0.001, range.upperBound - range.lowerBound)
            let ratio = CGFloat((value - range.lowerBound) / span)
            let offsetX = midX - ratio * totalTicksWidth
            let currentActive = activeTickIndex

            ZStack {
                // Bottom-aligned ticks (active tick turns yellow & grows taller, previous shrinks smoothly)
                HStack(alignment: .bottom, spacing: tickSpacing - 2.0) {
                    ForEach(0...tickCount, id: \.self) { index in
                        let tickVal = range.lowerBound + Double(index) * tickStep
                        let isZero = abs(tickVal) < 0.0001
                        let isMajor = !isZero && (index % 5 == 0)
                        let isActive = (index == currentActive)

                        let maxBarHeight: CGFloat = 28
                        let targetHeight: CGFloat = isActive ? maxBarHeight : (isZero ? 18 : (isMajor ? 15 : 10))
                        let scaleY = targetHeight / maxBarHeight
                        let scaleX: CGFloat = isActive ? 1.0 : 0.65
                        let barColor: Color = isActive
                            ? .yellow
                            : (isZero ? Color.white.opacity(0.85) : Color.white.opacity(isMajor ? 0.6 : 0.3))

                        Capsule()
                            .fill(barColor)
                            .frame(width: 2.5, height: maxBarHeight)
                            .scaleEffect(x: scaleX, y: scaleY, anchor: .bottom)
                            .animation(isActive ? nil : .easeOut(duration: 0.42), value: isActive)
                    }
                }
                .position(x: offsetX + totalTicksWidth / 2, y: proxy.size.height - 17)
            }
            .contentShape(Rectangle())
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .black, location: 0.18),
                        .init(color: .black, location: 0.82),
                        .init(color: .clear, location: 1.0),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let startVal = dragStartValue ?? value
                        if dragStartValue == nil {
                            dragStartValue = value
                        }
                        let deltaValue = -Double(gesture.translation.width / max(1, totalTicksWidth)) * span
                        var next = round(startVal + deltaValue)
                        next = min(range.upperBound, max(range.lowerBound, next))

                        if snapsToZero && range.lowerBound < 0 && abs(next) <= 1 && abs(startVal) > 1 {
                            next = 0
                        }

                        if Int(next) != Int(round(value)) {
                            if next == 0 && range.lowerBound < 0 {
                                zeroSnapTrigger &+= 1
                            } else {
                                tickTrigger &+= 1
                            }
                        }
                        value = next
                    }
                    .onEnded { _ in
                        dragStartValue = nil
                        onEditingEnded?(value)
                    }
            )
        }
        .frame(height: 44)
        .sensoryFeedback(.selection, trigger: tickTrigger)
        .sensoryFeedback(.impact(weight: .light), trigger: zeroSnapTrigger)
    }
}
