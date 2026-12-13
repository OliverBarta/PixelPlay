//
//  PixelCanvas.swift
//  PixelPlay
//

import Foundation
import UIKit

struct PixelPoint: Hashable, Sendable {
    var x: Int
    var y: Int
}

/// A rectangle of whole pixels. `maxX` and `maxY` are inclusive.
struct PixelRect: Hashable, Sendable {
    var x: Int
    var y: Int
    var width: Int
    var height: Int
}

extension PixelRect {
    /// The rectangle spanning two corner pixels, in any order.
    init(corner a: PixelPoint, _ b: PixelPoint) {
        self.init(x: min(a.x, b.x),
                  y: min(a.y, b.y),
                  width: abs(a.x - b.x) + 1,
                  height: abs(a.y - b.y) + 1)
    }

    var maxX: Int { x + width - 1 }
    var maxY: Int { y + height - 1 }

    func contains(_ p: PixelPoint) -> Bool {
        p.x >= x && p.x <= maxX && p.y >= y && p.y <= maxY
    }

    /// The part of this rectangle inside a canvas of the given size, or nil if none of it is.
    func clamped(width canvasWidth: Int, height canvasHeight: Int) -> PixelRect? {
        let left = max(x, 0)
        let top = max(y, 0)
        let right = min(maxX, canvasWidth - 1)
        let bottom = min(maxY, canvasHeight - 1)
        guard left <= right, top <= bottom else { return nil }
        return PixelRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
    }
}

/// The pixels of a drawing, stored as RGBA bytes, row by row from the top left.
struct PixelCanvas: Equatable, Sendable {
    let width: Int
    let height: Int
    var bytes: [UInt8]

    init(width: Int, height: Int, fill: PixelColor = .clear) {
        self.width = width
        self.height = height
        let count = width * height
        if fill == .clear {
            bytes = [UInt8](repeating: 0, count: count * 4)
        } else {
            var buffer = [UInt8]()
            buffer.reserveCapacity(count * 4)
            for _ in 0..<count {
                buffer.append(fill.r)
                buffer.append(fill.g)
                buffer.append(fill.b)
                buffer.append(fill.a)
            }
            bytes = buffer
        }
    }

    init?(width: Int, height: Int, data: Data) {
        self.init(width: width, height: height, bytes: [UInt8](data))
    }

    init?(width: Int, height: Int, bytes: [UInt8]) {
        guard width > 0, height > 0, bytes.count == width * height * 4 else { return nil }
        self.width = width
        self.height = height
        self.bytes = bytes
    }

    var data: Data { Data(bytes) }

    @inline(__always)
    func contains(_ x: Int, _ y: Int) -> Bool {
        x >= 0 && y >= 0 && x < width && y < height
    }

    func color(at x: Int, _ y: Int) -> PixelColor {
        guard contains(x, y) else { return .clear }
        let i = (y * width + x) * 4
        return PixelColor(r: bytes[i], g: bytes[i + 1], b: bytes[i + 2], a: bytes[i + 3])
    }

    mutating func set(_ x: Int, _ y: Int, _ c: PixelColor) {
        guard contains(x, y) else { return }
        let i = (y * width + x) * 4
        bytes[i] = c.r
        bytes[i + 1] = c.g
        bytes[i + 2] = c.b
        bytes[i + 3] = c.a
    }

    // MARK: Drawing

    /// The pixels a round brush covers when centered on the point, as one strip per row from
    /// top to bottom. Painting and the hover preview both use this, so they always match.
    static func brushRows(at p: PixelPoint, size: Int) -> [PixelRect] {
        let insets = size < cachedBrushInsets.count ? cachedBrushInsets[size] : brushInsets(size: size)
        let offset = -(size - 1) / 2
        return insets.enumerated().map { row, inset in
            PixelRect(x: p.x + offset + inset, y: p.y + offset + row, width: size - 2 * inset, height: 1)
        }
    }

    private static let cachedBrushInsets = (0...16).map { brushInsets(size: $0) }

    /// How many pixels are left out at each end of every row to make a size × size box round.
    private static func brushInsets(size: Int) -> [Int] {
        // A pixel is in when its center is inside the circle. Distances are doubled to stay whole.
        // At size 3 that would keep the corners, so the limit is tighter to make a plus shape.
        let limit = size == 3 ? 7 : size * size
        return (0..<size).map { row in
            let dy = 2 * row + 1 - size
            return (0..<size).first { column in
                let dx = 2 * column + 1 - size
                return dx * dx + dy * dy <= limit
            } ?? 0
        }
    }

    /// Paints a round dot, `size` pixels across, centered on the point.
    mutating func stamp(_ p: PixelPoint, size: Int, color: PixelColor) {
        for r in PixelCanvas.brushRows(at: p, size: size) {
            for x in r.x..<(r.x + r.width) {
                set(x, r.y, color)
            }
        }
    }

    mutating func line(from a: PixelPoint, to b: PixelPoint, size: Int = 1, color: PixelColor) {
        for p in PixelCanvas.linePoints(from: a, to: b) {
            stamp(p, size: size, color: color)
        }
    }

    /// Bresenham's line algorithm.
    static func linePoints(from a: PixelPoint, to b: PixelPoint) -> [PixelPoint] {
        var points: [PixelPoint] = []
        var x = a.x
        var y = a.y
        let dx = abs(b.x - a.x)
        let dy = -abs(b.y - a.y)
        let sx = a.x < b.x ? 1 : -1
        let sy = a.y < b.y ? 1 : -1
        var err = dx + dy
        while true {
            points.append(PixelPoint(x: x, y: y))
            if x == b.x && y == b.y { break }
            let e2 = 2 * err
            if e2 >= dy {
                err += dy
                x += sx
            }
            if e2 <= dx {
                err += dx
                y += sy
            }
        }
        return points
    }

    mutating func rectangle(_ r: PixelRect, filled: Bool, color: PixelColor) {
        for yy in r.y...r.maxY {
            for xx in r.x...r.maxX {
                if filled || yy == r.y || yy == r.maxY || xx == r.x || xx == r.maxX {
                    set(xx, yy, color)
                }
            }
        }
    }

    /// An ellipse that fits inside the rectangle.
    mutating func ellipse(in r: PixelRect, filled: Bool, color: PixelColor) {
        let rx = Double(r.width) / 2
        let ry = Double(r.height) / 2
        let cx = Double(r.x) + rx
        let cy = Double(r.y) + ry

        func inside(_ x: Int, _ y: Int) -> Bool {
            guard r.contains(PixelPoint(x: x, y: y)) else { return false }
            let nx = (Double(x) + 0.5 - cx) / rx
            let ny = (Double(y) + 0.5 - cy) / ry
            return nx * nx + ny * ny <= 1.0
        }

        for yy in r.y...r.maxY {
            for xx in r.x...r.maxX where inside(xx, yy) {
                let isEdge = !inside(xx - 1, yy) || !inside(xx + 1, yy) || !inside(xx, yy - 1) || !inside(xx, yy + 1)
                if filled || isEdge {
                    set(xx, yy, color)
                }
            }
        }
    }

    /// Fills the connected area of the same color. Returns false if nothing changed.
    @discardableResult
    mutating func floodFill(from p: PixelPoint, with fill: PixelColor) -> Bool {
        guard contains(p.x, p.y) else { return false }
        let target = color(at: p.x, p.y)
        guard target != fill else { return false }

        var stack = [p]
        while let seed = stack.popLast() {
            let y = seed.y
            var x = seed.x
            guard color(at: x, y) == target else { continue }
            while x > 0 && color(at: x - 1, y) == target { x -= 1 }

            var spanAbove = false
            var spanBelow = false
            while x < width && color(at: x, y) == target {
                set(x, y, fill)
                if y > 0 {
                    let match = color(at: x, y - 1) == target
                    if match && !spanAbove {
                        stack.append(PixelPoint(x: x, y: y - 1))
                    }
                    spanAbove = match
                }
                if y < height - 1 {
                    let match = color(at: x, y + 1) == target
                    if match && !spanBelow {
                        stack.append(PixelPoint(x: x, y: y + 1))
                    }
                    spanBelow = match
                }
                x += 1
            }
        }
        return true
    }

    /// Replaces every pixel of one color. Returns false if nothing changed.
    @discardableResult
    mutating func replaceAll(_ target: PixelColor, with fill: PixelColor) -> Bool {
        guard target != fill else { return false }
        var changed = false
        for y in 0..<height {
            for x in 0..<width where color(at: x, y) == target {
                set(x, y, fill)
                changed = true
            }
        }
        return changed
    }

    // MARK: Regions

    func copy(_ r: PixelRect) -> PixelCanvas {
        var out = PixelCanvas(width: r.width, height: r.height)
        for y in 0..<r.height {
            for x in 0..<r.width {
                out.set(x, y, color(at: r.x + x, r.y + y))
            }
        }
        return out
    }

    mutating func clear(_ r: PixelRect) {
        for y in r.y...r.maxY {
            for x in r.x...r.maxX {
                set(x, y, .clear)
            }
        }
    }

    /// Draws another canvas scaled into a rectangle with nearest-neighbor sampling.
    /// Transparent source pixels leave what is underneath.
    mutating func draw(_ source: PixelCanvas, scaledInto r: PixelRect) {
        guard r.width > 0, r.height > 0 else { return }
        for y in 0..<r.height {
            let sy = y * source.height / r.height
            for x in 0..<r.width {
                let sx = x * source.width / r.width
                let c = source.color(at: sx, sy)
                if c.a > 0 {
                    set(r.x + x, r.y + y, c)
                }
            }
        }
    }

    func flippedHorizontally() -> PixelCanvas {
        var out = PixelCanvas(width: width, height: height)
        for y in 0..<height {
            for x in 0..<width {
                out.set(width - 1 - x, y, color(at: x, y))
            }
        }
        return out
    }

    func flippedVertically() -> PixelCanvas {
        var out = PixelCanvas(width: width, height: height)
        for y in 0..<height {
            for x in 0..<width {
                out.set(x, height - 1 - y, color(at: x, y))
            }
        }
        return out
    }

    func rotatedClockwise() -> PixelCanvas {
        var out = PixelCanvas(width: height, height: width)
        for y in 0..<height {
            for x in 0..<width {
                out.set(height - 1 - y, x, color(at: x, y))
            }
        }
        return out
    }

    // MARK: Images

    func makeCGImage() -> CGImage? {
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        return CGImage(width: width,
                       height: height,
                       bitsPerComponent: 8,
                       bitsPerPixel: 32,
                       bytesPerRow: width * 4,
                       space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                       provider: provider,
                       decode: nil,
                       shouldInterpolate: false,
                       intent: .defaultIntent)
    }

    /// PNG data with each pixel drawn as a scale × scale block.
    func pngData(scale: Int = 1) -> Data? {
        guard let image = makeCGImage() else { return nil }
        let s = max(1, scale)
        let size = CGSize(width: width * s, height: height * s)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        format.preferredRange = .standard
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.pngData { context in
            context.cgContext.interpolationQuality = .none
            UIImage(cgImage: image).draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
