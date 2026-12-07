import SwiftUI
import UIKit
import PhotoEdit

struct ControlGalleryView: View {
    @State private var isPresentingEditor = false
    @State private var sampleImage: UIImage = makeSamplePhoto()
    @State private var editedImage: UIImage?
    @State private var savedState: PhotoEditState = .initial

    var body: some View {
        NavigationStack {
            List {
                Section("Full Editor") {
                    Button {
                        isPresentingEditor = true
                    } label: {
                        HStack(spacing: 14) {
                            Image(uiImage: editedImage ?? sampleImage)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 56, height: 56)
                                .clipShape(RoundedRectangle(cornerRadius: 8))

                            VStack(alignment: .leading, spacing: 4) {
                                Text("Open PhotoEditView")
                                    .font(.headline)
                                    .foregroundStyle(.white)
                                Text(savedState.isModified ? "Edited (Tap to re-edit)" : "Edit sample photo")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section("Controls (SwiftUI)") {
                    NavigationLink("DialCarouselView + RulerSliderView") {
                        DialAndRulerDemoView()
                    }
                    NavigationLink("AspectRatioPanelView") {
                        AspectRatioDemoView()
                    }
                    NavigationLink("FilterStripView") {
                        FilterStripDemoView()
                    }
                    NavigationLink("ModeTabBar (Floating)") {
                        ModeTabBarDemoView()
                    }
                }
            }
            .navigationTitle("PhotoEdit Controls")
            .fullScreenCover(isPresented: $isPresentingEditor) {
                PhotoEditView(
                    image: sampleImage,
                    initialState: savedState,
                    onComplete: { result in
                        editedImage = result.image
                        savedState = result.state
                        isPresentingEditor = false
                    },
                    onCancel: {
                        isPresentingEditor = false
                    }
                )
            }
        }
    }
}

func makeSamplePhoto() -> UIImage {
    let size = CGSize(width: 900, height: 1120)
    let renderer = UIGraphicsImageRenderer(size: size)
    return renderer.image { ctx in
        let cg = ctx.cgContext
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        // Sky gradient
        let skyColors = [
            UIColor(red: 0.11, green: 0.21, blue: 0.34, alpha: 1).cgColor,
            UIColor(red: 0.27, green: 0.48, blue: 0.62, alpha: 1).cgColor,
            UIColor(red: 0.91, green: 0.44, blue: 0.32, alpha: 1).cgColor,
            UIColor(red: 1.00, green: 0.82, blue: 0.40, alpha: 1).cgColor,
        ] as CFArray
        if let grad = CGGradient(colorsSpace: colorSpace, colors: skyColors, locations: [0, 0.38, 0.72, 1]) {
            cg.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 0, y: 720), options: [])
        }

        // Sun glow
        let sunCenter = CGPoint(x: 540, y: 560)
        let sunColors = [
            UIColor(red: 1.0, green: 0.98, blue: 0.86, alpha: 1).cgColor,
            UIColor(red: 1.0, green: 0.88, blue: 0.51, alpha: 0.85).cgColor,
            UIColor(red: 1.0, green: 0.63, blue: 0.35, alpha: 0).cgColor,
        ] as CFArray
        if let sunGrad = CGGradient(colorsSpace: colorSpace, colors: sunColors, locations: [0, 0.3, 1]) {
            cg.drawRadialGradient(sunGrad, startCenter: sunCenter, startRadius: 12, endCenter: sunCenter, endRadius: 190, options: [])
        }

        // Mountain silhouette
        UIColor(red: 0.17, green: 0.18, blue: 0.26, alpha: 1).setFill()
        let mtn = UIBezierPath()
        mtn.move(to: CGPoint(x: 0, y: 720))
        mtn.addLine(to: CGPoint(x: 160, y: 570))
        mtn.addLine(to: CGPoint(x: 320, y: 635))
        mtn.addLine(to: CGPoint(x: 490, y: 510))
        mtn.addLine(to: CGPoint(x: 680, y: 625))
        mtn.addLine(to: CGPoint(x: 900, y: 560))
        mtn.addLine(to: CGPoint(x: 900, y: 720))
        mtn.close()
        mtn.fill()

        // Sea gradient
        let seaColors = [
            UIColor(red: 0.78, green: 0.43, blue: 0.32, alpha: 1).cgColor,
            UIColor(red: 0.24, green: 0.35, blue: 0.50, alpha: 1).cgColor,
            UIColor(red: 0.08, green: 0.13, blue: 0.24, alpha: 1).cgColor,
        ] as CFArray
        if let seaGrad = CGGradient(colorsSpace: colorSpace, colors: seaColors, locations: [0, 0.35, 1]) {
            cg.drawLinearGradient(seaGrad, start: CGPoint(x: 0, y: 720), end: CGPoint(x: 0, y: 1120), options: [])
        }
    }
}

// MARK: - 1. DialCarouselView + RulerSliderView Demo

private struct DialAndRulerDemoView: View {
    @State private var selected: AdjustmentKind = .exposure
    @State private var values: [AdjustmentKind: Double] = [
        .exposure: 25,
        .contrast: -15,
        .saturation: 40
    ]
    @State private var disabled: Set<AdjustmentKind> = []

    private var currentValueBinding: Binding<Double> {
        Binding(
            get: { values[selected] ?? 0 },
            set: { newVal in
                values[selected] = newVal
                disabled.remove(selected)
            }
        )
    }

    var body: some View {
        VStack(spacing: 20) {
            Spacer()

            VStack(spacing: 6) {
                Text(selected.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(String(format: "%+.0f", values[selected] ?? 0))
                    .font(.system(size: 44, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(disabled.contains(selected) ? Color.secondary : Color.yellow)
                if disabled.contains(selected) {
                    Text("Temporarily Off (Tap icon again to re-enable)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            DialCarouselView(
                items: AdjustmentKind.allCases.map { kind in
                    DialItemModel(
                        id: kind.rawValue,
                        title: kind.title,
                        systemImageName: kind.systemImageName,
                        value: values[kind] ?? 0,
                        maxAbsValue: 100,
                        isDisabled: disabled.contains(kind)
                    )
                },
                selectedID: selected.rawValue,
                onSelectItem: { id, isToggle in
                    guard let kind = AdjustmentKind(rawValue: id) else { return }
                    if isToggle {
                        if disabled.contains(kind) { disabled.remove(kind) }
                        else { disabled.insert(kind) }
                    } else {
                        selected = kind
                    }
                }
            )

            RulerSliderView(
                value: currentValueBinding,
                in: -100...100,
                tickStep: 5
            )
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
        }
        .background(Color.black.ignoresSafeArea())
        .navigationTitle("Dial + Ruler")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 3. AspectRatioPanelView Demo

private struct AspectRatioDemoView: View {
    @State private var preset: AspectRatioPreset = .free
    @State private var orientation: AspectOrientation = .portrait

    private var previewRatio: CGFloat {
        preset.aspectRatio(for: orientation, originalRatio: 3.0 / 4.0) ?? 3.0 / 4.0
    }

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            ZStack {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.white.opacity(0.08))
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(Color.white, lineWidth: 1.5)
                    )
                    .aspectRatio(previewRatio, contentMode: .fit)
                    .frame(maxWidth: 260, maxHeight: 280)
                    .animation(.spring(response: 0.32, dampingFraction: 0.85), value: previewRatio)

                VStack(spacing: 4) {
                    Text(preset.title(for: orientation))
                        .font(.headline)
                    Text(orientation == .portrait ? "Portrait" : "Landscape")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            AspectRatioPanelView(preset: $preset, orientation: $orientation)
                .padding(.bottom, 24)
        }
        .background(Color.black.ignoresSafeArea())
        .navigationTitle("AspectRatioPanelView")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 4. FilterStripView Demo

private struct FilterStripDemoView: View {
    @State private var selected: FilterPreset = .original
    @State private var intensity: Double = 100

    private let sampleItems: [FilterThumbnailItem] = FilterPreset.allCases.enumerated().map { idx, preset in
        let hue = CGFloat(idx) / CGFloat(FilterPreset.allCases.count)
        let img = makeSampleThumbnail(hue: hue)
        return FilterThumbnailItem(preset: preset, thumbnail: img)
    }

    var body: some View {
        VStack(spacing: 20) {
            Spacer()

            VStack(spacing: 6) {
                Text(selected.title)
                    .font(.title2.weight(.semibold))
                Text("Intensity: \(Int(intensity))%")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.yellow)
            }

            Spacer()

            FilterStripView(items: sampleItems, selected: $selected)

            RulerSliderView(
                value: $intensity,
                in: 0...100,
                tickStep: 5,
                snapsToZero: false
            )
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
        }
        .background(Color.black.ignoresSafeArea())
        .navigationTitle("FilterStripView")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private func makeSampleThumbnail(hue: CGFloat) -> UIImage {
    let renderer = UIGraphicsImageRenderer(size: CGSize(width: 120, height: 120))
    return renderer.image { ctx in
        let color = UIColor(hue: hue, saturation: 0.65, brightness: 0.78, alpha: 1)
        color.setFill()
        ctx.fill(CGRect(x: 0, y: 0, width: 120, height: 120))
        UIColor.white.withAlphaComponent(0.25).setFill()
        ctx.cgContext.fillEllipse(in: CGRect(x: 24, y: 24, width: 72, height: 72))
    }
}

// MARK: - 5. ModeTabBar (Floating) Demo

private struct ModeTabBarDemoView: View {
    @State private var mode: PhotoEditMode = .adjust

    var body: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(
                colors: [Color(red: 0.11, green: 0.21, blue: 0.34), Color(red: 0.78, green: 0.42, blue: 0.32), .black],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 8) {
                Image(systemName: mode.systemImageName)
                    .font(.system(size: 44))
                    .foregroundStyle(.yellow)
                Text(mode.title)
                    .font(.title3.weight(.semibold))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            ModeTabBar(selectedMode: $mode)
                .padding(.bottom, 24)
        }
        .navigationTitle("ModeTabBar (Floating)")
        .navigationBarTitleDisplayMode(.inline)
    }
}
