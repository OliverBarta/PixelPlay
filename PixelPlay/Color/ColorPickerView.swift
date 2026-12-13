//
//  ColorPickerView.swift
//  PixelPlay
//
//  Palette and custom HSV color picker, with saved custom colors.
//

import Foundation
import SwiftData
import SwiftUI
import UIKit

struct ColorPickerView: View {
    let model: EditorModel

    @Environment(\.modelContext) private var context
    @Query(sort: \SavedColor.order) private var savedColors: [SavedColor]

    @State private var tab = 1
    @State private var hue: Double = 0
    @State private var saturation: Double = 0
    @State private var brightness: Double = 0
    @State private var alpha: Double = 1
    @State private var original: PixelColor = .black
    @State private var hexText = ""

    var body: some View {
        // Scrolls only when the content doesn't fit, such as when the keyboard is up in landscape.
        ScrollView {
            content
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: 380)
        .onAppear {
            original = model.color
            load(model.color)
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker("Mode", selection: $tab) {
                Text("Palette").tag(0)
                Text("Custom").tag(1)
            }
            .pickerStyle(.segmented)

            if tab == 0 {
                paletteGrid
            } else {
                customEditor
            }

            Divider()

            savedSection
        }
        .padding(20)
    }

    // MARK: Palette

    private var paletteGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 8), count: 8), spacing: 8) {
            ForEach(Array(Palette.colors.enumerated()), id: \.offset) { _, c in
                Button {
                    choose(c)
                } label: {
                    ColorSwatch(color: c, size: 34, selected: c == model.color)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: Custom

    private var customEditor: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                HStack(spacing: 0) {
                    ColorSwatchHalf(color: original)
                    ColorSwatchHalf(color: model.color)
                }
                .frame(width: 72, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(.separator)))
                .onTapGesture { choose(original) }
                .accessibilityLabel("Previous and new color")

                Spacer()

                HStack(spacing: 6) {
                    Text("#")
                        .foregroundStyle(.secondary)
                    TextField("RRGGBB", text: $hexText)
                        .font(.body.monospaced())
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .onSubmit(applyHex)
                        .frame(width: 100)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(.secondarySystemBackground)))
            }

            SaturationBrightnessSquare(
                hue: hue,
                saturation: Binding(get: { saturation }, set: { update(s: $0) }),
                brightness: Binding(get: { brightness }, set: { update(v: $0) })
            )
            .frame(height: 200)

            ChannelSlider(label: "H",
                          value: Binding(get: { hue }, set: { update(h: $0) }),
                          range: 0...360,
                          isPercent: false,
                          colors: stride(from: 0.0, through: 360.0, by: 30.0).map {
                              Color(hue: $0 / 360, saturation: 1, brightness: 1)
                          })
            ChannelSlider(label: "S",
                          value: Binding(get: { saturation }, set: { update(s: $0) }),
                          range: 0...1,
                          isPercent: true,
                          colors: [PixelColor(hue: hue, saturation: 0, value: brightness).color,
                                   PixelColor(hue: hue, saturation: 1, value: brightness).color])
            ChannelSlider(label: "V",
                          value: Binding(get: { brightness }, set: { update(v: $0) }),
                          range: 0...1,
                          isPercent: true,
                          colors: [PixelColor(hue: hue, saturation: saturation, value: 0).color,
                                   PixelColor(hue: hue, saturation: saturation, value: 1).color])
            ChannelSlider(label: "A",
                          value: Binding(get: { alpha }, set: { update(a: $0) }),
                          range: 0...1,
                          isPercent: true,
                          colors: [PixelColor(hue: hue, saturation: saturation, value: brightness, alpha: 0).color,
                                   PixelColor(hue: hue, saturation: saturation, value: brightness, alpha: 1).color],
                          checkerboard: true)
        }
    }

    // MARK: Saved colors

    private var savedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("My Colors")
                    .font(.headline)
                Spacer()
                Button {
                    saveCurrentColor()
                } label: {
                    Label("Save Color", systemImage: "plus")
                }
                .disabled(savedColors.contains { $0.pixelColor == model.color })
            }

            if savedColors.isEmpty {
                Text("Tap Save Color to keep the current color here. Saved colors appear in every drawing.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 8), count: 8), spacing: 8) {
                    ForEach(savedColors) { saved in
                        Button {
                            choose(saved.pixelColor)
                        } label: {
                            ColorSwatch(color: saved.pixelColor, size: 34, selected: saved.pixelColor == model.color)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                moveSaved(saved, by: -1)
                            } label: {
                                Label("Move Earlier", systemImage: "arrow.left")
                            }
                            Button {
                                moveSaved(saved, by: 1)
                            } label: {
                                Label("Move Later", systemImage: "arrow.right")
                            }
                            Button(role: .destructive) {
                                context.delete(saved)
                                try? context.save()
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: Logic

    private func load(_ c: PixelColor) {
        let hsv = c.hsv
        // Keep the current hue for greys, where hue is meaningless.
        if hsv.s > 0 { hue = hsv.h }
        saturation = hsv.s
        brightness = hsv.v
        alpha = Double(c.a) / 255
        hexText = c.hexString
    }

    private func choose(_ c: PixelColor) {
        model.color = c
        load(c)
    }

    private func update(h: Double? = nil, s: Double? = nil, v: Double? = nil, a: Double? = nil) {
        if let h { hue = h }
        if let s { saturation = s }
        if let v { brightness = v }
        if let a { alpha = a }
        let c = PixelColor(hue: h ?? hue, saturation: s ?? saturation, value: v ?? brightness, alpha: a ?? alpha)
        model.color = c
        hexText = c.hexString
    }

    private func applyHex() {
        if let c = PixelColor(hex: hexText) {
            choose(c)
        } else {
            hexText = model.color.hexString
        }
    }

    private func saveCurrentColor() {
        let color = model.color
        guard !savedColors.contains(where: { $0.pixelColor == color }) else { return }
        let nextOrder = (savedColors.map(\.order).max() ?? -1) + 1
        context.insert(SavedColor(color: color, order: nextOrder))
        try? context.save()
    }

    private func moveSaved(_ saved: SavedColor, by offset: Int) {
        guard let index = savedColors.firstIndex(where: { $0.persistentModelID == saved.persistentModelID }) else { return }
        let target = index + offset
        guard savedColors.indices.contains(target) else { return }
        var reordered = savedColors
        reordered.swapAt(index, target)
        for (i, item) in reordered.enumerated() {
            item.order = i
        }
        try? context.save()
    }
}

/// One half of the old/new color preview.
private struct ColorSwatchHalf: View {
    let color: PixelColor

    var body: some View {
        ZStack {
            CheckerboardBackground(cell: 6)
            Rectangle().fill(color.color)
        }
    }
}

/// The big rectangle: saturation left to right, brightness bottom to top.
struct SaturationBrightnessSquare: View {
    let hue: Double
    @Binding var saturation: Double
    @Binding var brightness: Double

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack(alignment: .topLeading) {
                ZStack {
                    Color(hue: hue / 360, saturation: 1, brightness: 1)
                    LinearGradient(colors: [.white, .white.opacity(0)], startPoint: .leading, endPoint: .trailing)
                    LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom)
                }
                .clipShape(RoundedRectangle(cornerRadius: 6))

                Rectangle()
                    .strokeBorder(Color.white, lineWidth: 2)
                    .background(Rectangle().strokeBorder(Color.black, lineWidth: 3).padding(-1))
                    .frame(width: 14, height: 14)
                    .offset(x: CGFloat(saturation) * size.width - 7,
                            y: CGFloat(1 - brightness) * size.height - 7)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let s = min(max(gesture.location.x / max(size.width, 1), 0), 1)
                        let v = 1 - min(max(gesture.location.y / max(size.height, 1), 0), 1)
                        saturation = Double(s)
                        brightness = Double(v)
                    }
            )
        }
        .accessibilityElement()
        .accessibilityLabel("Saturation and brightness")
        .accessibilityValue("Saturation \(Int(saturation * 100)) percent, brightness \(Int(brightness * 100)) percent")
    }
}

/// A labeled slider over a gradient, with a number box, like the H, S, V and A rows.
struct ChannelSlider: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let isPercent: Bool
    let colors: [Color]
    var checkerboard = false

    private let thumbWidth: CGFloat = 14

    var body: some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.headline.monospaced())
                .frame(width: 18)

            GeometryReader { geo in
                let width = geo.size.width
                let fraction = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
                ZStack(alignment: .leading) {
                    ZStack {
                        if checkerboard { CheckerboardBackground(cell: 6) }
                        LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
                    }
                    .frame(height: 22)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(.separator)))

                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.white)
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color(.separator)))
                        .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
                        .frame(width: thumbWidth, height: 30)
                        .offset(x: CGFloat(fraction) * (width - thumbWidth))
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            let f = (gesture.location.x - thumbWidth / 2) / max(width - thumbWidth, 1)
                            let clamped = Double(min(max(f, 0), 1))
                            value = range.lowerBound + clamped * (range.upperBound - range.lowerBound)
                        }
                )
            }
            .frame(height: 32)

            TextField(label, value: numberBinding, format: .number)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .font(.body.monospacedDigit())
                .textFieldStyle(.roundedBorder)
                .frame(width: 60)

            Text(isPercent ? "%" : "°")
                .foregroundStyle(.secondary)
                .frame(width: 18, alignment: .leading)
        }
    }

    private var numberBinding: Binding<Int> {
        Binding(
            get: { Int((isPercent ? value * 100 : value).rounded()) },
            set: { number in
                let v = isPercent ? Double(number) / 100 : Double(number)
                value = min(max(v, range.lowerBound), range.upperBound)
            }
        )
    }
}
