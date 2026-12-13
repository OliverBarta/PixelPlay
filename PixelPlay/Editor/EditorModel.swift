//
//  EditorModel.swift
//  PixelPlay
//
//  All editing state and tool behavior for one open drawing.
//

import Foundation
import Observation
import SwiftUI
import UIKit

enum Tool: String, CaseIterable, Identifiable {
    case pen, eraser, line, rectangle, ellipse, bucket, eyedropper, select

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pen: "Pen"
        case .eraser: "Eraser"
        case .line: "Line"
        case .rectangle: "Rectangle"
        case .ellipse: "Circle"
        case .bucket: "Bucket"
        case .eyedropper: "Eyedropper"
        case .select: "Select"
        }
    }

    var symbol: String {
        switch self {
        case .pen: "pencil.tip"
        case .eraser: "eraser"
        case .line: "line.diagonal"
        case .rectangle: "rectangle"
        case .ellipse: "circle"
        case .bucket: "drop.fill"
        case .eyedropper: "eyedropper"
        case .select: "rectangle.dashed"
        }
    }

    var usesBrushSize: Bool { self == .pen || self == .eraser }
}

/// A selected area. Once moved, resized or transformed, its pixels are lifted
/// off the canvas into `floating` until the selection is committed.
struct Selection: Equatable {
    var rect: PixelRect
    var floating: PixelCanvas?
}

/// What the current tool would do at the spot the Pencil is hovering over.
enum HoverPreview {
    /// These pixels would be painted, given as one strip per row from top to bottom.
    case paint([PixelRect], PixelColor)
    /// These pixels would be erased, given the same way.
    case erase([PixelRect])
    /// This pixel's color would be picked. The color is nil where the canvas is transparent.
    case pick(PixelRect, PixelColor?)
    /// A new selection would start at this pixel.
    case select(PixelRect)
    /// This corner of the selection would be dragged (a point on the pixel grid).
    case handle(PixelPoint)
}

@MainActor
@Observable
final class EditorModel {
    static let brushRange = 1...16

    // The pixels under any floating selection. The canvas view is told about
    // changes through `onDisplayChange`, so SwiftUI doesn't need to observe it.
    @ObservationIgnored private(set) var canvas: PixelCanvas

    private(set) var tool: Tool = .pen
    var brushSize = 1
    var color: PixelColor = .black
    var shapeFilled = false
    var snapShapes = false
    var fillAllMatching = false
    var showGrid = true
    var fitRequest = 0

    private(set) var selection: Selection?
    private(set) var clipboard: PixelCanvas?
    /// Goes up by one after every finished edit. The editor autosaves when it changes.
    private(set) var revision = 0
    private(set) var recentColors: [PixelColor] = []

    private var undoStack: [PixelCanvas] = []
    private var redoStack: [PixelCanvas] = []

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var canvasWidth: Int { canvas.width }
    var canvasHeight: Int { canvas.height }

    /// Set by the canvas view so it can redraw.
    @ObservationIgnored var onDisplayChange: (() -> Void)?
    /// How close (in canvas pixels) a touch must be to a selection corner to grab it.
    @ObservationIgnored var handleRadius: Double = 1.5

    @ObservationIgnored private var strokeBase: PixelCanvas?
    @ObservationIgnored private var strokeStart = PixelPoint(x: 0, y: 0)
    @ObservationIgnored private var lastPoint = PixelPoint(x: 0, y: 0)
    @ObservationIgnored private var selectionDrag: SelectionDrag = .none
    @ObservationIgnored private var toolBeforeEyedropper: Tool = .pen
    @ObservationIgnored private var toolBeforeEraser: Tool = .pen

    private enum SelectionDrag {
        case none
        case creating(start: PixelPoint)
        case moving(grab: PixelPoint, origin: PixelRect)
        case resizing(anchor: PixelPoint)
    }

    init(canvas: PixelCanvas) {
        self.canvas = canvas
        self.recentColors = EditorModel.loadRecentColors()
    }

    /// What the user sees: the canvas with any floating selection on top.
    var displayCanvas: PixelCanvas {
        guard let selection, let floating = selection.floating else { return canvas }
        var composite = canvas
        composite.draw(floating, scaledInto: selection.rect)
        return composite
    }

    // MARK: Tools

    func selectTool(_ newTool: Tool) {
        guard newTool != tool else { return }
        if tool == .select { commitSelection() }
        if newTool == .eyedropper { toolBeforeEyedropper = tool }
        tool = newTool
    }

    /// Apple Pencil double-tap: switch to the eraser and back.
    func toggleEraser() {
        if tool == .eraser {
            selectTool(toolBeforeEraser)
        } else {
            toolBeforeEraser = tool
            selectTool(.eraser)
        }
    }

    // MARK: Undo

    private var maxUndoSteps: Int {
        max(10, min(100, 64_000_000 / max(1, canvas.bytes.count)))
    }

    private func pushUndo(_ snapshot: PixelCanvas) {
        undoStack.append(snapshot)
        if undoStack.count > maxUndoSteps {
            undoStack.removeFirst(undoStack.count - maxUndoSteps)
        }
        redoStack.removeAll()
    }

    func undo() {
        commitSelection()
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(canvas)
        canvas = previous
        didEdit()
    }

    func redo() {
        commitSelection()
        guard let next = redoStack.popLast() else { return }
        undoStack.append(canvas)
        canvas = next
        didEdit()
    }

    private func didEdit() {
        revision += 1
        notifyDisplay()
    }

    private func notifyDisplay() {
        onDisplayChange?()
    }

    // MARK: Hover

    /// What touching down at this location would do, or nil if there is nothing to show.
    func hoverPreview(at location: CGPoint) -> HoverPreview? {
        let p = pixel(location)
        if tool == .select, let current = selection {
            if let handle = cornerHandle(near: location, in: current.rect) { return .handle(handle.corner) }
            if current.rect.contains(p) { return nil }
        }
        guard canvas.contains(p.x, p.y) else { return nil }
        let single = PixelRect(x: p.x, y: p.y, width: 1, height: 1)
        switch tool {
        case .pen, .eraser:
            let rows = PixelCanvas.brushRows(at: p, size: brushSize)
                .compactMap { $0.clamped(width: canvas.width, height: canvas.height) }
            return tool == .eraser || color.a == 0 ? .erase(rows) : .paint(rows, color)
        case .line, .rectangle, .ellipse, .bucket:
            return .paint([single], color)
        case .eyedropper:
            let picked = canvas.color(at: p.x, p.y)
            return .pick(single, picked.a > 0 ? picked : nil)
        case .select:
            return .select(single)
        }
    }

    // MARK: Touches (positions are in canvas pixels, fractional)

    func touchBegan(at location: CGPoint) {
        let p = pixel(location)
        switch tool {
        case .pen, .eraser:
            strokeBase = canvas
            lastPoint = p
            canvas.stamp(p, size: brushSize, color: strokeColor)
            notifyDisplay()
        case .line, .rectangle, .ellipse:
            strokeBase = canvas
            strokeStart = p
            drawShapePreview(to: p)
        case .bucket:
            guard canvas.contains(p.x, p.y) else { return }
            let before = canvas
            let changed: Bool
            if fillAllMatching {
                changed = canvas.replaceAll(canvas.color(at: p.x, p.y), with: color)
            } else {
                changed = canvas.floodFill(from: p, with: color)
            }
            if changed {
                pushUndo(before)
                recordRecent(color)
                didEdit()
            }
        case .eyedropper:
            pickColor(at: p)
        case .select:
            selectionBegan(at: location)
        }
    }

    func touchMoved(to location: CGPoint) {
        let p = pixel(location)
        switch tool {
        case .pen, .eraser:
            guard strokeBase != nil else { return }
            canvas.line(from: lastPoint, to: p, size: brushSize, color: strokeColor)
            lastPoint = p
            notifyDisplay()
        case .line, .rectangle, .ellipse:
            guard strokeBase != nil else { return }
            drawShapePreview(to: p)
        case .eyedropper:
            pickColor(at: p)
        case .select:
            selectionMoved(to: p)
        case .bucket:
            break
        }
    }

    func touchEnded(at location: CGPoint) {
        switch tool {
        case .pen, .eraser, .line, .rectangle, .ellipse:
            guard let base = strokeBase else { return }
            strokeBase = nil
            if base != canvas {
                pushUndo(base)
                if tool != .eraser { recordRecent(color) }
                didEdit()
            }
        case .eyedropper:
            selectTool(toolBeforeEyedropper)
        case .select:
            selectionEnded(at: pixel(location))
        case .bucket:
            break
        }
    }

    /// A second finger landed or the system took over: throw away the stroke in progress.
    func touchCancelled() {
        switch tool {
        case .pen, .eraser, .line, .rectangle, .ellipse:
            if let base = strokeBase {
                canvas = base
                strokeBase = nil
                notifyDisplay()
            }
        case .select:
            if case .creating = selectionDrag {
                selection = nil
                notifyDisplay()
            }
            selectionDrag = .none
        case .bucket, .eyedropper:
            break
        }
    }

    private var strokeColor: PixelColor {
        tool == .eraser ? .clear : color
    }

    private func pixel(_ location: CGPoint) -> PixelPoint {
        PixelPoint(x: Int(floor(location.x)), y: Int(floor(location.y)))
    }

    private func clampToCanvas(_ p: PixelPoint) -> PixelPoint {
        PixelPoint(x: min(max(p.x, 0), canvas.width - 1),
                   y: min(max(p.y, 0), canvas.height - 1))
    }

    private func drawShapePreview(to p: PixelPoint) {
        guard let base = strokeBase else { return }
        let end = snapShapes ? snapped(from: strokeStart, to: p) : p
        var preview = base
        switch tool {
        case .line:
            preview.line(from: strokeStart, to: end, color: color)
        case .rectangle:
            preview.rectangle(PixelRect(corner: strokeStart, end), filled: shapeFilled, color: color)
        case .ellipse:
            preview.ellipse(in: PixelRect(corner: strokeStart, end), filled: shapeFilled, color: color)
        default:
            break
        }
        canvas = preview
        notifyDisplay()
    }

    /// Lines snap to 0°, 45° and 90°. Rectangles and circles become squares and circles.
    private func snapped(from start: PixelPoint, to p: PixelPoint) -> PixelPoint {
        let dx = p.x - start.x
        let dy = p.y - start.y
        let sx = dx < 0 ? -1 : 1
        let sy = dy < 0 ? -1 : 1
        if tool == .line {
            if abs(dx) > 2 * abs(dy) { return PixelPoint(x: p.x, y: start.y) }
            if abs(dy) > 2 * abs(dx) { return PixelPoint(x: start.x, y: p.y) }
        }
        let d = max(abs(dx), abs(dy))
        return PixelPoint(x: start.x + sx * d, y: start.y + sy * d)
    }

    private func pickColor(at p: PixelPoint) {
        guard canvas.contains(p.x, p.y) else { return }
        let picked = displayCanvas.color(at: p.x, p.y)
        if picked.a > 0 { color = picked }
    }

    // MARK: Recent colors

    private static let recentKey = "recentColors"

    private static func loadRecentColors() -> [PixelColor] {
        let stored = UserDefaults.standard.stringArray(forKey: recentKey) ?? []
        return stored.compactMap { PixelColor(hex: $0) }
    }

    private func recordRecent(_ c: PixelColor) {
        guard c.a > 0 else { return }
        var list = recentColors.filter { $0 != c }
        list.insert(c, at: 0)
        if list.count > 8 { list.removeLast(list.count - 8) }
        guard list != recentColors else { return }
        recentColors = list
        UserDefaults.standard.set(list.map(\.hexString), forKey: Self.recentKey)
    }

    // MARK: Selection

    private func selectionBegan(at location: CGPoint) {
        let p = pixel(location)
        if let current = selection {
            if let anchor = cornerHandle(near: location, in: current.rect)?.anchor {
                liftSelectionIfNeeded()
                selectionDrag = .resizing(anchor: anchor)
                return
            }
            if current.rect.contains(p) {
                liftSelectionIfNeeded()
                selectionDrag = .moving(grab: p, origin: selection?.rect ?? current.rect)
                return
            }
            commitSelection()
        }
        let start = clampToCanvas(p)
        selectionDrag = .creating(start: start)
        selection = Selection(rect: PixelRect(corner: start, start), floating: nil)
        notifyDisplay()
    }

    private func selectionMoved(to p: PixelPoint) {
        guard var current = selection else { return }
        switch selectionDrag {
        case .creating(let start):
            current.rect = PixelRect(corner: start, clampToCanvas(p))
        case .moving(let grab, let origin):
            current.rect.x = origin.x + p.x - grab.x
            current.rect.y = origin.y + p.y - grab.y
        case .resizing(let anchor):
            current.rect = PixelRect(corner: anchor, p)
        case .none:
            return
        }
        selection = current
        notifyDisplay()
    }

    private func selectionEnded(at p: PixelPoint) {
        if case .creating(let start) = selectionDrag, start == clampToCanvas(p) {
            // A tap with nothing dragged clears the selection.
            selection = nil
            notifyDisplay()
        }
        selectionDrag = .none
    }

    /// The corner handle at the location, if any: its grid position, and the opposite
    /// corner pixel, which stays fixed while the handle is dragged.
    private func cornerHandle(near location: CGPoint, in r: PixelRect) -> (corner: PixelPoint, anchor: PixelPoint)? {
        let left = Double(r.x)
        let top = Double(r.y)
        let right = Double(r.x + r.width)
        let bottom = Double(r.y + r.height)
        let corners: [(Double, Double, PixelPoint)] = [
            (left, top, PixelPoint(x: r.maxX, y: r.maxY)),
            (right, top, PixelPoint(x: r.x, y: r.maxY)),
            (left, bottom, PixelPoint(x: r.maxX, y: r.y)),
            (right, bottom, PixelPoint(x: r.x, y: r.y)),
        ]
        var best: (distance: Double, corner: PixelPoint, anchor: PixelPoint)?
        for (cx, cy, anchor) in corners {
            let distance = hypot(Double(location.x) - cx, Double(location.y) - cy)
            if distance <= handleRadius, distance < (best?.distance ?? .infinity) {
                best = (distance, PixelPoint(x: Int(cx), y: Int(cy)), anchor)
            }
        }
        return best.map { ($0.corner, $0.anchor) }
    }

    /// Moves the selected pixels off the canvas so they can be moved or transformed.
    private func liftSelectionIfNeeded() {
        guard var current = selection, current.floating == nil else { return }
        guard let r = current.rect.clamped(width: canvas.width, height: canvas.height) else { return }
        pushUndo(canvas)
        current.floating = canvas.copy(r)
        current.rect = r
        canvas.clear(r)
        selection = current
        notifyDisplay()
    }

    /// Drops a floating selection into the canvas and clears the selection.
    func commitSelection() {
        guard let current = selection else { return }
        selection = nil
        selectionDrag = .none
        if let floating = current.floating {
            canvas.draw(floating, scaledInto: current.rect)
            didEdit()
        } else {
            notifyDisplay()
        }
    }

    func selectAll() {
        commitSelection()
        selection = Selection(rect: PixelRect(x: 0, y: 0, width: canvas.width, height: canvas.height), floating: nil)
        notifyDisplay()
    }

    func copySelection() {
        guard let current = selection else { return }
        if let floating = current.floating {
            if current.rect.width == floating.width && current.rect.height == floating.height {
                clipboard = floating
            } else {
                var scaled = PixelCanvas(width: current.rect.width, height: current.rect.height)
                scaled.draw(floating, scaledInto: PixelRect(x: 0, y: 0, width: current.rect.width, height: current.rect.height))
                clipboard = scaled
            }
        } else if let r = current.rect.clamped(width: canvas.width, height: canvas.height) {
            clipboard = canvas.copy(r)
        }
    }

    func cutSelection() {
        copySelection()
        deleteSelection()
    }

    func deleteSelection() {
        guard let current = selection else { return }
        if current.floating != nil {
            // The pixels were already lifted (and undo recorded), so just drop them.
            selection = nil
            didEdit()
        } else if let r = current.rect.clamped(width: canvas.width, height: canvas.height) {
            pushUndo(canvas)
            canvas.clear(r)
            selection = nil
            didEdit()
        }
    }

    func paste() {
        guard let clip = clipboard else { return }
        commitSelection()
        selectTool(.select)
        pushUndo(canvas)
        selection = Selection(rect: PixelRect(x: 0, y: 0, width: clip.width, height: clip.height), floating: clip)
        notifyDisplay()
    }

    func flipSelectionHorizontally() {
        transformFloating { $0.flippedHorizontally() }
    }

    func flipSelectionVertically() {
        transformFloating { $0.flippedVertically() }
    }

    func rotateSelectionClockwise() {
        transformFloating { $0.rotatedClockwise() }
        if var current = selection {
            let w = current.rect.width
            current.rect.width = current.rect.height
            current.rect.height = w
            selection = current
            notifyDisplay()
        }
    }

    private func transformFloating(_ transform: (PixelCanvas) -> PixelCanvas) {
        liftSelectionIfNeeded()
        guard var current = selection, let floating = current.floating else { return }
        current.floating = transform(floating)
        selection = current
        notifyDisplay()
    }
}
