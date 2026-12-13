//
//  EditorView.swift
//  PixelPlay
//
//  The drawing screen: top bar, tools on the left, canvas in the middle,
//  colors on the right. Changes autosave.
//

import Foundation
import SwiftData
import SwiftUI
import UIKit

struct EditorView: View {
    let drawing: Drawing

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("pencilOnly") private var pencilOnly = false
    @AppStorage("gridDefault") private var gridDefault = true
    @AppStorage("brushSize") private var storedBrushSize = 1

    @State private var model: EditorModel
    @State private var saveTask: Task<Void, Never>?
    @State private var savedRevision = 0
    @State private var showColorPicker = false
    @State private var showRename = false
    @State private var renameText = ""
    @State private var exportItem: ExportItem?

    init(drawing: Drawing) {
        self.drawing = drawing
        _model = State(initialValue: EditorModel(canvas: drawing.canvas))
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            HStack(spacing: 0) {
                ToolPanel(model: model)
                    .frame(width: 84)
                Divider()
                ZStack(alignment: .top) {
                    PixelCanvasView(model: model,
                                    showGrid: model.showGrid,
                                    pencilOnly: pencilOnly,
                                    fitRequest: model.fitRequest)
                    ToolOptionsBar(model: model)
                        .padding(.top, 12)
                }
                Divider()
                ColorPanel(model: model, showPicker: $showColorPicker)
                    .frame(width: 100)
            }
        }
        .background(Color(.systemBackground))
        .onAppear {
            model.showGrid = gridDefault
            model.brushSize = min(max(storedBrushSize, EditorModel.brushRange.lowerBound), EditorModel.brushRange.upperBound)
        }
        .onChange(of: model.revision) {
            scheduleSave()
        }
        .onChange(of: model.brushSize) { _, newValue in
            storedBrushSize = newValue
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { saveNow() }
        }
        .alert("Rename Drawing", isPresented: $showRename) {
            TextField("Name", text: $renameText)
            Button("Cancel", role: .cancel) {}
            Button("Save") { applyRename() }
        }
        .sheet(item: $exportItem) { item in
            ActivityView(items: [item.url])
        }
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack(spacing: 18) {
            Button {
                close()
            } label: {
                Label("Gallery", systemImage: "chevron.left")
            }
            .labelStyle(.titleAndIcon)

            Spacer()

            Button {
                renameText = drawing.name
                showRename = true
            } label: {
                HStack(spacing: 6) {
                    Text(drawing.name)
                        .font(.headline)
                        .lineLimit(1)
                    Image(systemName: "pencil")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)

            Text("\(drawing.width) × \(drawing.height)")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Spacer()

            Button {
                model.undo()
            } label: {
                Label("Undo", systemImage: "arrow.uturn.backward")
            }
            .disabled(!model.canUndo)

            Button {
                model.redo()
            } label: {
                Label("Redo", systemImage: "arrow.uturn.forward")
            }
            .disabled(!model.canRedo)

            Button {
                model.showGrid.toggle()
            } label: {
                Label("Grid", systemImage: model.showGrid ? "square.grid.3x3.fill" : "square.grid.3x3")
            }

            Button {
                model.fitRequest += 1
            } label: {
                Label("Fit to Screen", systemImage: "arrow.up.left.and.arrow.down.right")
            }

            Menu {
                ForEach([1, 4, 8, 16], id: \.self) { scale in
                    Button("PNG at \(scale)× size") { export(scale: scale) }
                }
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
            }
        }
        .labelStyle(.iconOnly)
        .font(.title3)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    // MARK: Actions

    private func close() {
        model.commitSelection()
        saveNow()
        dismiss()
    }

    private func applyRename() {
        let trimmed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        drawing.name = trimmed
        try? context.save()
    }

    private func export(scale: Int) {
        if let url = PNGExporter.fileURL(for: model.displayCanvas, name: drawing.name, scale: scale) {
            exportItem = ExportItem(url: url)
        }
    }

    // MARK: Autosave

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            writeToStore()
        }
    }

    private func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        if model.revision != savedRevision {
            writeToStore()
        }
    }

    private func writeToStore() {
        let canvas = model.displayCanvas
        drawing.pixelData = canvas.data
        drawing.thumbnailData = canvas.pngData()
        drawing.modifiedAt = .now
        try? context.save()
        savedRevision = model.revision
    }
}

// MARK: - Tool panel

struct ToolPanel: View {
    @Bindable var model: EditorModel

    var body: some View {
        VStack(spacing: 6) {
            ForEach(Tool.allCases) { tool in
                Button {
                    model.selectTool(tool)
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: tool.symbol)
                            .font(.system(size: 20))
                            .frame(height: 24)
                        Text(tool.title)
                            .font(.system(size: 9))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .frame(width: 64, height: 50)
                    .background {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(model.tool == tool ? Color.accentColor.opacity(0.18) : Color.clear)
                    }
                    .foregroundStyle(model.tool == tool ? Color.accentColor : Color.primary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tool.title)
                .accessibilityAddTraits(model.tool == tool ? .isSelected : [])
            }

            Divider()
                .padding(.horizontal, 14)
                .padding(.vertical, 4)

            VStack(spacing: 6) {
                Text("\(model.brushSize) px")
                    .font(.caption.monospacedDigit())
                VerticalSizeSlider(value: $model.brushSize, range: EditorModel.brushRange)
                    .frame(width: 44)
                    .frame(maxHeight: .infinity)
                RoundedRectangle(cornerRadius: 2)
                    .fill(model.color.a == 0 ? Color.secondary : model.color.color)
                    .frame(width: CGFloat(4 + model.brushSize * 2), height: CGFloat(4 + model.brushSize * 2))
                    .frame(height: 40)
            }
            .opacity(model.tool.usesBrushSize ? 1 : 0.35)
            .accessibilityElement(children: .combine)
        }
        .padding(.vertical, 12)
    }
}

/// A tall slider for brush size. Up is bigger.
struct VerticalSizeSlider: View {
    @Binding var value: Int
    let range: ClosedRange<Int>

    var body: some View {
        GeometryReader { geo in
            let thumb: CGFloat = 28
            let usable = max(geo.size.height - thumb, 1)
            let span = CGFloat(range.upperBound - range.lowerBound)
            let fraction = span > 0 ? CGFloat(value - range.lowerBound) / span : 0
            ZStack(alignment: .top) {
                Capsule()
                    .fill(Color(.systemFill))
                    .frame(width: 8)
                    .padding(.vertical, thumb / 2)
                    .frame(maxHeight: .infinity)
                Circle()
                    .fill(Color.white)
                    .overlay(Circle().strokeBorder(Color(.separator)))
                    .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
                    .frame(width: thumb, height: thumb)
                    .offset(y: (1 - fraction) * usable)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let f = 1 - (gesture.location.y - thumb / 2) / usable
                        let clamped = min(max(f, 0), 1)
                        value = range.lowerBound + Int((clamped * span).rounded())
                    }
            )
        }
        .accessibilityElement()
        .accessibilityLabel("Brush size")
        .accessibilityValue("\(value) pixels")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min(value + 1, range.upperBound)
            case .decrement: value = max(value - 1, range.lowerBound)
            @unknown default: break
            }
        }
    }
}

// MARK: - Tool options

/// The small floating bar above the canvas with options for the current tool.
struct ToolOptionsBar: View {
    @Bindable var model: EditorModel

    private var hasOptions: Bool {
        switch model.tool {
        case .line, .rectangle, .ellipse, .bucket, .select: true
        default: false
        }
    }

    var body: some View {
        if hasOptions {
            options
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(.regularMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.1), radius: 6, y: 2)
        }
    }

    @ViewBuilder
    private var options: some View {
        switch model.tool {
        case .line:
            Toggle("Snap to 45°", isOn: $model.snapShapes)
                .fixedSize()
        case .rectangle, .ellipse:
            HStack(spacing: 16) {
                Picker("Style", selection: $model.shapeFilled) {
                    Text("Outline").tag(false)
                    Text("Filled").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 180)
                Toggle(model.tool == .rectangle ? "Square" : "Perfect circle", isOn: $model.snapShapes)
                    .fixedSize()
            }
        case .bucket:
            Picker("Fill", selection: $model.fillAllMatching) {
                Text("Connected area").tag(false)
                Text("All of this color").tag(true)
            }
            .pickerStyle(.segmented)
            .frame(width: 320)
        case .select:
            selectOptions
        default:
            EmptyView()
        }
    }

    private var selectOptions: some View {
        HStack(spacing: 18) {
            Button("Select All") { model.selectAll() }
            if model.selection != nil {
                Group {
                    Button { model.copySelection() } label: { Label("Copy", systemImage: "doc.on.doc") }
                    Button { model.cutSelection() } label: { Label("Cut", systemImage: "scissors") }
                    Button { model.flipSelectionHorizontally() } label: {
                        Label("Flip Horizontal", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                    }
                    Button { model.flipSelectionVertically() } label: {
                        Label("Flip Vertical", systemImage: "arrow.up.and.down.righttriangle.up.righttriangle.down")
                    }
                    Button { model.rotateSelectionClockwise() } label: { Label("Rotate", systemImage: "rotate.right") }
                    Button(role: .destructive) { model.deleteSelection() } label: { Label("Delete", systemImage: "trash") }
                }
                .labelStyle(.iconOnly)
            } else {
                Text("Drag to select")
                    .foregroundStyle(.secondary)
            }
            Button { model.paste() } label: { Label("Paste", systemImage: "doc.on.clipboard") }
                .labelStyle(.iconOnly)
                .disabled(model.clipboard == nil)
            if model.selection != nil {
                Button("Done") { model.commitSelection() }
                    .bold()
            }
        }
    }
}

// MARK: - Color panel

struct ColorPanel: View {
    let model: EditorModel
    @Binding var showPicker: Bool
    @Query(sort: \SavedColor.order) private var savedColors: [SavedColor]

    var body: some View {
        VStack(spacing: 8) {
            Button {
                showPicker = true
            } label: {
                ColorSwatch(color: model.color, size: 64)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open color picker")
            .popover(isPresented: $showPicker, arrowEdge: .leading) {
                ColorPickerView(model: model)
            }

            Text("#\(model.color.hexString)")
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if !savedColors.isEmpty {
                        sectionLabel("Mine")
                        swatches(savedColors.map(\.pixelColor))
                    }
                    if !model.recentColors.isEmpty {
                        sectionLabel("Recent")
                        swatches(model.recentColors)
                    }
                    sectionLabel("Palette")
                    swatches(Palette.colors)
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 12)
            }
        }
        .padding(.top, 12)
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.caption.bold())
            .foregroundStyle(.secondary)
    }

    private func swatches(_ colors: [PixelColor]) -> some View {
        LazyVGrid(columns: [GridItem(.fixed(36), spacing: 6), GridItem(.fixed(36), spacing: 6)], spacing: 6) {
            ForEach(Array(colors.enumerated()), id: \.offset) { _, c in
                Button {
                    model.color = c
                } label: {
                    ColorSwatch(color: c, size: 36, selected: c == model.color)
                }
                .buttonStyle(.plain)
            }
        }
    }
}
