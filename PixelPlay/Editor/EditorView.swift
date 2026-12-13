//
//  EditorView.swift
//  PixelPlay
//
//  The drawing screen: the canvas with a see-through bar of buttons floating
//  over it, and colors on the right. Changes autosave.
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
        ZStack(alignment: .top) {
            HStack(spacing: 0) {
                ZStack(alignment: .top) {
                    PixelCanvasView(model: model,
                                    showGrid: model.showGrid,
                                    pencilOnly: pencilOnly,
                                    fitRequest: model.fitRequest,
                                    topBarHeight: EditorTopBar.height,
                                    tool: model.tool,
                                    brushSize: model.brushSize,
                                    color: model.color)
                        .ignoresSafeArea(.container, edges: .vertical)
                    ToolOptionsBar(model: model)
                        .padding(.top, EditorTopBar.height + 8)
                }
                .overlay(alignment: .bottomLeading) {
                    BrushSizeControl(model: model)
                        .padding(12)
                }
                Divider()
                    .padding(.top, EditorTopBar.height)
                ColorPanel(model: model, showPicker: $showColorPicker)
                    .frame(width: 100)
                    .padding(.top, EditorTopBar.height)
            }
            EditorTopBar(model: model,
                         name: drawing.name,
                         onClose: close,
                         onRename: startRename,
                         onExport: export(scale:))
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

    // MARK: Actions

    private func close() {
        model.commitSelection()
        saveNow()
        dismiss()
    }

    private func startRename() {
        renameText = drawing.name
        showRename = true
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

// MARK: - Top bar

/// A row of glass buttons that floats over the canvas. It has no background of its own.
struct EditorTopBar: View {
    static let height: CGFloat = 56

    let model: EditorModel
    let name: String
    let onClose: () -> Void
    let onRename: () -> Void
    let onExport: (Int) -> Void

    var body: some View {
        // Use the roomiest layout that fits, and scroll on the narrowest screens.
        ViewThatFits(in: .horizontal) {
            row(compact: false, nameWidth: 260)
            row(compact: true, nameWidth: 180)
            row(compact: true, nameWidth: 82)
            ScrollView(.horizontal, showsIndicators: false) {
                row(compact: true, nameWidth: 82)
            }
            .scrollClipDisabled()
        }
        .frame(height: Self.height)
    }

    private func row(compact: Bool, nameWidth: CGFloat) -> some View {
        HStack(spacing: 8) {
            backButton
            titleBox(compact: compact, nameWidth: nameWidth)
            tools(compact: compact)
            Spacer(minLength: 0)
            actions(compact: compact)
        }
        .padding(.horizontal, 12)
    }

    private var backButton: some View {
        Button(action: onClose) {
            Image(systemName: "chevron.left")
                .font(.title3.weight(.semibold))
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .barGlass()
        .accessibilityLabel("Back to Gallery")
    }

    private func titleBox(compact: Bool, nameWidth: CGFloat) -> some View {
        HStack(spacing: 8) {
            Button(action: onRename) {
                Text(name)
                    .font(.headline)
                    .lineLimit(1)
                    .frame(maxWidth: nameWidth)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Renames the drawing")

            Text("\(model.canvasWidth) × \(model.canvasHeight)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .fixedSize()
        }
        .padding(.horizontal, compact ? 10 : 16)
        .barGlass()
    }

    private func tools(compact: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(Tool.allCases) { tool in
                let selected = model.tool == tool
                Button {
                    model.selectTool(tool)
                } label: {
                    icon(tool.symbol, compact: compact)
                        .foregroundStyle(selected ? Color.accentColor : Color.primary)
                        .background {
                            RoundedRectangle(cornerRadius: 10)
                                .fill(selected ? Color.accentColor.opacity(0.18) : Color.clear)
                                .padding(.vertical, 5)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tool.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, compact ? 6 : 8)
        .barGlass()
    }

    private func actions(compact: Bool) -> some View {
        HStack(spacing: 0) {
            Button { model.undo() } label: { icon("arrow.uturn.backward", compact: compact) }
                .disabled(!model.canUndo)
                .accessibilityLabel("Undo")
            Button { model.redo() } label: { icon("arrow.uturn.forward", compact: compact) }
                .disabled(!model.canRedo)
                .accessibilityLabel("Redo")
            Button { model.showGrid.toggle() } label: {
                icon(model.showGrid ? "square.grid.3x3.fill" : "square.grid.3x3", compact: compact)
            }
            .accessibilityLabel("Grid")
            Button { model.fitRequest += 1 } label: {
                icon("arrow.up.left.and.arrow.down.right", compact: compact)
            }
            .accessibilityLabel("Fit to Screen")
            Menu {
                ForEach([1, 4, 8, 16], id: \.self) { scale in
                    Button("PNG at \(scale)× size") { onExport(scale) }
                }
            } label: {
                icon("square.and.arrow.up", compact: compact)
            }
            .accessibilityLabel("Export")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, compact ? 6 : 8)
        .barGlass()
    }

    private func icon(_ symbol: String, compact: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: compact ? 17 : 19))
            .frame(width: compact ? 32 : 40, height: 44)
            .contentShape(Rectangle())
    }
}

// MARK: - Brush size

/// The glass brush size slider that floats in the bottom left corner of the canvas.
struct BrushSizeControl: View {
    @Bindable var model: EditorModel

    var body: some View {
        VStack(spacing: 0) {
            Text("\(model.brushSize) px")
                .font(.caption.monospacedDigit())
                .lineLimit(1)
                .fixedSize()
                .padding(.top, 16)
                .padding(.bottom, 4)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .onTapGesture {} // Keeps taps on the label from moving the slider.
                .accessibilityHidden(true)
            VerticalSizeSlider(value: $model.brushSize, range: EditorModel.brushRange)
                .frame(height: 140)
        }
        .opacity(model.tool.usesBrushSize ? 1 : 0.35)
        .padding(.bottom, 8)
        .frame(width: 48)
        .contentShape(Capsule())
        .barGlass()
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

private extension View {
    /// Liquid Glass on iOS 26 and later, a blurred capsule before that.
    @ViewBuilder
    func barGlass() -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular.interactive(), in: Capsule())
        } else {
            background(.regularMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.1), radius: 6, y: 2)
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
            // This panel is at the right edge of the screen, so the picker has to open to its left.
            .popover(isPresented: $showPicker, arrowEdge: .trailing) {
                ColorPickerView(model: model)
                    .presentationCompactAdaptation(.popover)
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
