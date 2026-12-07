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

    public var body: some View {
        GeometryReader { proxy in
            let midX = proxy.size.width / 2
            let span = max(0.001, range.upperBound - range.lowerBound)
            let ratio = CGFloat((value - range.lowerBound) / span)
            let offsetX = midX - ratio * totalTicksWidth

            ZStack {
                // Ticks
                HStack(spacing: tickSpacing - 1.5) {
                    ForEach(0...tickCount, id: \.self) { index in
                        let tickVal = range.lowerBound + Double(index) * tickStep
                        let isZero = abs(tickVal) < 0.0001
                        let isMajor = !isZero && (index % 5 == 0)

                        Capsule()
                            .fill(
                                isZero
                                    ? Color.yellow
                                    : Color.white.opacity(isMajor ? 0.78 : 0.35)
                            )
                            .frame(
                                width: isZero ? 2 : 1.5,
                                height: isZero ? 20 : (isMajor ? 16 : 10)
                            )
                    }
                }
                .position(x: offsetX + totalTicksWidth / 2, y: proxy.size.height / 2)

                // Center Indicator
                Capsule()
                    .fill(Color.white)
                    .frame(width: 2, height: max(12, proxy.size.height - 12))
                    .shadow(color: .black.opacity(0.8), radius: 3)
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
