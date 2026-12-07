import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// フィルタサムネイルの表示モデル
public struct FilterThumbnailItem: Identifiable, Sendable {
    public var id: FilterPreset { preset }
    public let preset: FilterPreset
    #if canImport(UIKit)
    public let thumbnail: UIImage?

    public init(preset: FilterPreset, thumbnail: UIImage?) {
        self.preset = preset
        self.thumbnail = thumbnail
    }
    #endif
}

/// フィルタサムネイルの横スクロール一覧（SwiftUI）
public struct FilterStripView: View {
    public let items: [FilterThumbnailItem]
    @Binding public var selected: FilterPreset
    public let onSelect: ((FilterPreset) -> Void)?

    @State private var feedbackTrigger: Int = 0

    public init(
        items: [FilterThumbnailItem],
        selected: Binding<FilterPreset>,
        onSelect: ((FilterPreset) -> Void)? = nil
    ) {
        self.items = items
        self._selected = selected
        self.onSelect = onSelect
    }

    public var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(items) { item in
                        let isSelected = item.preset == selected
                        Button {
                            selected = item.preset
                            feedbackTrigger &+= 1
                            withAnimation(.snappy(duration: 0.22)) {
                                proxy.scrollTo(item.preset, anchor: .center)
                            }
                            onSelect?(item.preset)
                        } label: {
                            VStack(spacing: 6) {
                                Group {
                                    #if canImport(UIKit)
                                    if let uiImage = item.thumbnail {
                                        Image(uiImage: uiImage)
                                            .resizable()
                                            .scaledToFill()
                                    } else {
                                        Color(white: 0.14)
                                    }
                                    #else
                                    Color(white: 0.14)
                                    #endif
                                }
                                .frame(width: 60, height: 60)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(isSelected ? Color.yellow : Color.clear, lineWidth: 2)
                                )
                                .scaleEffect(isSelected ? 1.04 : 1.0)
                                .animation(.snappy(duration: 0.16), value: isSelected)

                                Text(item.preset.title)
                                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                                    .foregroundStyle(isSelected ? Color.yellow : Color.white.opacity(0.55))
                                    .lineLimit(1)
                                    .frame(width: 64)
                            }
                        }
                        .buttonStyle(.plain)
                        .id(item.preset)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 4)
            }
        }
        .frame(height: 88)
        .sensoryFeedback(.selection, trigger: feedbackTrigger)
    }
}
