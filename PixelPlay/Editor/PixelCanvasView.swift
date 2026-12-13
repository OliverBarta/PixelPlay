//
//  PixelCanvasView.swift
//  PixelPlay
//
//  The zoomable drawing surface. UIKit handles the touches so that one finger
//  or the Pencil draws while two fingers pinch, pan and tap.
//

import Foundation
import SwiftUI
import UIKit

struct PixelCanvasView: UIViewRepresentable {
    let model: EditorModel
    let showGrid: Bool
    let pencilOnly: Bool
    let fitRequest: Int
    /// Height of the bar floating over the top of the canvas, below the status bar.
    let topBarHeight: CGFloat
    // Passed in so the hover preview updates when any of them changes.
    let tool: Tool
    let brushSize: Int
    let color: PixelColor

    func makeUIView(context: Context) -> CanvasHostView {
        CanvasHostView(model: model, topBarHeight: topBarHeight)
    }

    func updateUIView(_ view: CanvasHostView, context: Context) {
        view.pencilOnly = pencilOnly
        view.setGridVisible(showGrid)
        view.refreshHover()
        if view.lastFitRequest != fitRequest {
            view.lastFitRequest = fitRequest
            view.zoomToFit(animated: true)
        }
    }
}

final class CanvasHostView: UIView, UIScrollViewDelegate, UIPencilInteractionDelegate {
    /// Size of one canvas pixel, in points, at zoom scale 1.
    static let pointsPerPixel: CGFloat = 16
    /// Width covered by the floating brush size slider, including its padding.
    private static let sliderClearance: CGFloat = 72

    let model: EditorModel
    private let scrollView = UIScrollView()
    private let contentView: CanvasContentView
    private let topBarHeight: CGFloat
    private var didInitialFit = false
    private var renderScheduled = false

    var lastFitRequest = 0
    var pencilOnly = false {
        didSet { contentView.pencilOnly = pencilOnly }
    }

    init(model: EditorModel, topBarHeight: CGFloat) {
        self.model = model
        self.topBarHeight = topBarHeight
        self.contentView = CanvasContentView(model: model)
        super.init(frame: .zero)

        backgroundColor = .secondarySystemBackground

        scrollView.delegate = self
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.delaysContentTouches = false
        scrollView.canCancelContentTouches = true
        scrollView.panGestureRecognizer.minimumNumberOfTouches = 2
        scrollView.bouncesZoom = true
        scrollView.contentInsetAdjustmentBehavior = .never
        addSubview(scrollView)

        let size = CGSize(width: CGFloat(model.canvasWidth) * Self.pointsPerPixel,
                          height: CGFloat(model.canvasHeight) * Self.pointsPerPixel)
        contentView.frame = CGRect(origin: .zero, size: size)
        scrollView.addSubview(contentView)
        scrollView.contentSize = size

        let undoTap = UITapGestureRecognizer(target: self, action: #selector(handleUndoTap))
        undoTap.numberOfTouchesRequired = 2
        scrollView.addGestureRecognizer(undoTap)

        let redoTap = UITapGestureRecognizer(target: self, action: #selector(handleRedoTap))
        redoTap.numberOfTouchesRequired = 3
        scrollView.addGestureRecognizer(redoTap)

        let pencil = UIPencilInteraction()
        pencil.delegate = self
        addInteraction(pencil)

        model.onDisplayChange = { [weak self] in
            self?.scheduleRender()
        }
        contentView.render()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        scrollView.frame = bounds
        guard bounds.width > 0, bounds.height > 0 else { return }
        updateZoomLimits()
        if !didInitialFit {
            didInitialFit = true
            zoomToFit(animated: false)
        }
        centerContent()
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsLayout()
    }

    /// The part of the view not covered by the status bar, top bar or home indicator.
    private var openArea: CGRect {
        bounds.inset(by: UIEdgeInsets(top: safeAreaInsets.top + topBarHeight, left: 0,
                                      bottom: safeAreaInsets.bottom, right: 0))
    }

    // MARK: Rendering

    /// Redraws at most once per run loop pass, however many changes arrive.
    private func scheduleRender() {
        guard !renderScheduled else { return }
        renderScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.renderScheduled = false
            self.contentView.render()
        }
    }

    func setGridVisible(_ visible: Bool) {
        contentView.gridEnabled = visible
    }

    func refreshHover() {
        contentView.refreshHover()
    }

    // MARK: Zoom

    private var fitScale: CGFloat {
        let size = contentView.bounds.size
        guard size.width > 0, size.height > 0 else { return 1 }
        let margin: CGFloat = 40
        return max(0.01, min((openArea.width - margin) / size.width, (openArea.height - margin) / size.height))
    }

    private func updateZoomLimits() {
        let fit = fitScale
        scrollView.minimumZoomScale = fit * 0.5
        // Allow zooming in until one canvas pixel is 96 points wide.
        scrollView.maximumZoomScale = max(fit * 2, 96 / Self.pointsPerPixel)
    }

    func zoomToFit(animated: Bool) {
        guard bounds.width > 0 else { return }
        updateZoomLimits()
        scrollView.setZoomScale(fitScale, animated: animated)
        centerContent()
        contentView.zoomDidChange(scrollView.zoomScale)
    }

    private func centerContent() {
        let content = scrollView.contentSize
        let open = openArea
        let insetX = max(0, (open.width - content.width) / 2)
        let insetY = max(0, (open.height - content.height) / 2)
        // When the canvas runs under the brush size slider, allow panning far enough
        // right to bring its left edge out from beneath it.
        let underSlider = content.width > open.width || content.height > open.height
        let left = underSlider ? max(insetX, Self.sliderClearance) : insetX
        scrollView.contentInset = UIEdgeInsets(top: open.minY + insetY, left: left,
                                               bottom: bounds.maxY - open.maxY + insetY, right: insetX)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        contentView
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerContent()
        contentView.zoomDidChange(scrollView.zoomScale)
    }

    // MARK: Gestures

    @objc private func handleUndoTap() {
        model.undo()
    }

    @objc private func handleRedoTap() {
        model.redo()
    }

    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
        model.toggleEraser()
    }
}

/// The canvas itself, plus the grid and selection overlays.
final class CanvasContentView: UIView {
    private let model: EditorModel
    private let imageLayer = CALayer()
    private let gridLayer = CAShapeLayer()
    /// The hover preview: a white outline with the fill, then a thin dark outline on top,
    /// so it shows on any background.
    private let hoverHaloLayer = CAShapeLayer()
    private let hoverLineLayer = CAShapeLayer()
    private let hoverSwatchLayer = CAShapeLayer()
    private let selectionLayer = CAShapeLayer()
    private let handleLayer = CAShapeLayer()
    private var zoomScale: CGFloat = 1
    private var activeTouch: UITouch?
    private var builtGridSize: CGSize = .zero
    /// Where the Pencil or pointer is hovering, in this view's coordinates.
    private var hoverLocation: CGPoint?
    private lazy var hoverRecognizer = UIHoverGestureRecognizer(target: self, action: #selector(handleHover))
    private lazy var defaultHoverTouchTypes = hoverRecognizer.allowedTouchTypes

    var pencilOnly = false {
        didSet {
            guard pencilOnly != oldValue else { return }
            let all = defaultHoverTouchTypes
            hoverRecognizer.allowedTouchTypes = pencilOnly ? [NSNumber(value: UITouch.TouchType.pencil.rawValue)] : all
        }
    }
    var gridEnabled = true {
        didSet { updateGridVisibility() }
    }

    private var P: CGFloat { CanvasHostView.pointsPerPixel }

    init(model: EditorModel) {
        self.model = model
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        backgroundColor = UIColor(patternImage: CanvasContentView.checkerImage(cell: CanvasHostView.pointsPerPixel))

        imageLayer.magnificationFilter = .nearest
        imageLayer.minificationFilter = .trilinear
        layer.addSublayer(imageLayer)

        gridLayer.strokeColor = UIColor.black.withAlphaComponent(0.18).cgColor
        gridLayer.fillColor = nil
        layer.addSublayer(gridLayer)

        hoverHaloLayer.strokeColor = UIColor.white.cgColor
        hoverLineLayer.strokeColor = UIColor.black.cgColor
        hoverLineLayer.fillColor = nil
        hoverSwatchLayer.strokeColor = UIColor.white.cgColor
        layer.addSublayer(hoverHaloLayer)
        layer.addSublayer(hoverLineLayer)
        layer.addSublayer(hoverSwatchLayer)

        selectionLayer.strokeColor = UIColor.systemBlue.cgColor
        selectionLayer.fillColor = UIColor.systemBlue.withAlphaComponent(0.06).cgColor
        layer.addSublayer(selectionLayer)

        handleLayer.strokeColor = UIColor.systemBlue.cgColor
        handleLayer.fillColor = UIColor.white.cgColor
        layer.addSublayer(handleLayer)

        addGestureRecognizer(hoverRecognizer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for sublayer in [imageLayer, gridLayer, hoverHaloLayer, hoverLineLayer, hoverSwatchLayer, selectionLayer, handleLayer] {
            sublayer.frame = bounds
        }
        if builtGridSize != bounds.size {
            buildGridPath()
        }
        CATransaction.commit()
    }

    func render() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.contents = model.displayCanvas.makeCGImage()
        updateSelectionOverlay()
        CATransaction.commit()
        refreshHover()
    }

    func zoomDidChange(_ scale: CGFloat) {
        zoomScale = max(scale, 0.0001)
        model.handleRadius = Double(26 / (P * zoomScale))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gridLayer.lineWidth = 1 / zoomScale
        updateGridVisibility()
        updateSelectionOverlay()
        CATransaction.commit()
        hideHover()
    }

    private func updateGridVisibility() {
        // Hide the grid when pixels are too small on screen for it to help.
        gridLayer.isHidden = !(gridEnabled && P * zoomScale >= 6)
    }

    private func buildGridPath() {
        builtGridSize = bounds.size
        let path = UIBezierPath()
        for x in 0...model.canvasWidth {
            let px = CGFloat(x) * P
            path.move(to: CGPoint(x: px, y: 0))
            path.addLine(to: CGPoint(x: px, y: bounds.height))
        }
        for y in 0...model.canvasHeight {
            let py = CGFloat(y) * P
            path.move(to: CGPoint(x: 0, y: py))
            path.addLine(to: CGPoint(x: bounds.width, y: py))
        }
        gridLayer.path = path.cgPath
    }

    private func updateSelectionOverlay() {
        guard let selection = model.selection else {
            selectionLayer.path = nil
            handleLayer.path = nil
            return
        }
        let r = CGRect(x: CGFloat(selection.rect.x) * P,
                       y: CGFloat(selection.rect.y) * P,
                       width: CGFloat(selection.rect.width) * P,
                       height: CGFloat(selection.rect.height) * P)
        selectionLayer.path = UIBezierPath(rect: r).cgPath
        selectionLayer.lineWidth = 2 / zoomScale
        selectionLayer.lineDashPattern = [NSNumber(value: Double(6 / zoomScale)), NSNumber(value: Double(4 / zoomScale))]

        let handleSize = 14 / zoomScale
        let handles = UIBezierPath()
        let corners = [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
                       CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY)]
        for corner in corners {
            handles.append(UIBezierPath(rect: CGRect(x: corner.x - handleSize / 2,
                                                     y: corner.y - handleSize / 2,
                                                     width: handleSize,
                                                     height: handleSize)))
        }
        handleLayer.path = handles.cgPath
        handleLayer.lineWidth = 1.5 / zoomScale
    }

    // MARK: Hover preview

    @objc private func handleHover(_ recognizer: UIHoverGestureRecognizer) {
        switch recognizer.state {
        case .began, .changed:
            guard activeTouch == nil else { return }
            hoverLocation = recognizer.location(in: self)
            refreshHover()
        default:
            hideHover()
        }
    }

    private func hideHover() {
        hoverLocation = nil
        refreshHover()
    }

    /// Redraws the preview for the current tool, size and color. Only touches the preview layers.
    func refreshHover() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        hoverSwatchLayer.path = nil
        guard let location = hoverLocation,
              let preview = model.hoverPreview(at: CGPoint(x: location.x / P, y: location.y / P)) else {
            hoverHaloLayer.path = nil
            hoverLineLayer.path = nil
            return
        }

        let path: CGPath
        var fill: UIColor?
        switch preview {
        case .paint(let rows, let color):
            path = outline(of: rows)
            fill = color.uiColor.withAlphaComponent(CGFloat(color.a) / 255 * 0.5)
        case .erase(let rows):
            path = outline(of: rows)
            fill = UIColor.white.withAlphaComponent(0.6)
        case .pick(let r, let color):
            path = outline(of: [r])
            if let color { showSwatch(color, beside: viewRect(r)) }
        case .select(let r):
            path = outline(of: [r])
        case .handle(let corner):
            let size = 22 / zoomScale
            path = CGPath(rect: CGRect(x: CGFloat(corner.x) * P - size / 2, y: CGFloat(corner.y) * P - size / 2,
                                       width: size, height: size), transform: nil)
            fill = UIColor.systemBlue.withAlphaComponent(0.5)
        }
        hoverHaloLayer.path = path
        hoverHaloLayer.fillColor = fill?.cgColor
        hoverHaloLayer.lineWidth = 3 / zoomScale
        hoverLineLayer.path = path
        hoverLineLayer.lineWidth = 1 / zoomScale
    }

    /// The stepped outline around a stack of pixel rows: down the right side, then up the left.
    private func outline(of rows: [PixelRect]) -> CGPath {
        let rects = rows.map(viewRect)
        let right = rects.flatMap { [CGPoint(x: $0.maxX, y: $0.minY), CGPoint(x: $0.maxX, y: $0.maxY)] }
        let left = rects.reversed().flatMap { [CGPoint(x: $0.minX, y: $0.maxY), CGPoint(x: $0.minX, y: $0.minY)] }
        let path = CGMutablePath()
        guard !rects.isEmpty else { return path }
        path.addLines(between: right + left)
        path.closeSubpath()
        return path
    }

    private func viewRect(_ r: PixelRect) -> CGRect {
        CGRect(x: CGFloat(r.x) * P, y: CGFloat(r.y) * P, width: CGFloat(r.width) * P, height: CGFloat(r.height) * P)
    }

    /// A chip of the color the eyedropper would pick, up and to the right of the pixel
    /// (or on the other side near the canvas edge). It stays the same size at any zoom.
    private func showSwatch(_ color: PixelColor, beside pixel: CGRect) {
        let size = 32 / zoomScale
        let gap = 8 / zoomScale
        let x = pixel.maxX + gap + size <= bounds.maxX ? pixel.maxX + gap : pixel.minX - gap - size
        let y = pixel.minY - gap - size >= bounds.minY ? pixel.minY - gap - size : pixel.maxY + gap
        hoverSwatchLayer.path = UIBezierPath(roundedRect: CGRect(x: x, y: y, width: size, height: size),
                                             cornerRadius: 6 / zoomScale).cgPath
        hoverSwatchLayer.fillColor = color.uiColor.cgColor
        hoverSwatchLayer.lineWidth = 3 / zoomScale
        hoverSwatchLayer.shadowOpacity = 0.4
        hoverSwatchLayer.shadowRadius = 3 / zoomScale
        hoverSwatchLayer.shadowOffset = .zero
    }

    // MARK: Touches

    private func canvasLocation(of touch: UITouch) -> CGPoint {
        let point = touch.type == .pencil ? touch.preciseLocation(in: self) : touch.location(in: self)
        return CGPoint(x: point.x / P, y: point.y / P)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        hideHover()
        let touchCount = event?.allTouches?.count ?? touches.count
        if activeTouch != nil || touchCount > 1 {
            // More than one finger means zoom, pan or a tap gesture, not drawing.
            if activeTouch != nil {
                activeTouch = nil
                model.touchCancelled()
            }
            return
        }
        guard let touch = touches.first else { return }
        if pencilOnly && touch.type != .pencil { return }
        activeTouch = touch
        model.touchBegan(at: canvasLocation(of: touch))
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        model.touchMoved(to: canvasLocation(of: touch))
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        activeTouch = nil
        model.touchEnded(at: canvasLocation(of: touch))
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        activeTouch = nil
        model.touchCancelled()
    }

    // MARK: Checkerboard

    private static func checkerImage(cell: CGFloat) -> UIImage {
        let size = CGSize(width: cell * 2, height: cell * 2)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor(white: 0.86, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: cell, height: cell))
            context.fill(CGRect(x: cell, y: cell, width: cell, height: cell))
        }
    }
}
