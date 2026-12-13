//
//  ImportedImage.swift
//  PixelPlay
//
//  Reads a picture from Photos or Files and turns it into canvas pixels.
//

import CoreGraphics
import Foundation
import ImageIO

/// A picture the user picked, turned the right way up.
nonisolated struct ImportedImage: @unchecked Sendable {
    /// May be smaller than the original for very large photos, to save memory.
    let image: CGImage
    /// The original size in pixels.
    let width: Int
    let height: Int

    /// Returns nil if the data isn't a picture that can be read.
    init?(data: Data) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let storedWidth = info[kCGImagePropertyPixelWidth] as? Int,
              let storedHeight = info[kCGImagePropertyPixelHeight] as? Int,
              storedWidth > 0, storedHeight > 0 else { return nil }

        // Photos are often stored sideways with a note saying how to turn them. 5 to 8 are quarter turns.
        let orientation = info[kCGImagePropertyOrientation] as? Int ?? 1
        width = orientation >= 5 ? storedHeight : storedWidth
        height = orientation >= 5 ? storedWidth : storedHeight

        let longSide = max(storedWidth, storedHeight)
        let longSideLimit = max(2048, CreateDrawingSheet.maxSide * 2)
        let decoded: CGImage?
        if orientation == 1 && longSide <= longSideLimit {
            decoded = CGImageSourceCreateImageAtIndex(source, 0, nil)
        } else {
            decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: min(longSide, longSideLimit),
            ] as CFDictionary)
        }
        guard let decoded else { return nil }
        image = decoded
    }

    /// The original size, or the largest size with the same shape that fits in maxSide × maxSide.
    func size(fittingIn maxSide: Int) -> (width: Int, height: Int) {
        guard max(width, height) > maxSide else { return (width, height) }
        return shrunkSize(boxWidth: maxSide, boxHeight: maxSide)
    }

    private func shrunkSize(boxWidth: Int, boxHeight: Int) -> (width: Int, height: Int) {
        let scale = min(Double(boxWidth) / Double(width), Double(boxHeight) / Double(height))
        return (min(boxWidth, max(1, Int((Double(width) * scale).rounded()))),
                min(boxHeight, max(1, Int((Double(height) * scale).rounded()))))
    }

    func mustShrink(toFitWidth canvasWidth: Int, height canvasHeight: Int) -> Bool {
        width > canvasWidth || height > canvasHeight
    }

    /// How big the picture is drawn on a canvas of the given size. It is never stretched.
    /// Bigger pictures are shrunk to fit. Smaller ones are only enlarged by whole numbers
    /// (2×, 3× and so on), so pixel art stays sharp and even.
    func drawnSize(onWidth canvasWidth: Int, height canvasHeight: Int) -> (width: Int, height: Int) {
        if mustShrink(toFitWidth: canvasWidth, height: canvasHeight) {
            return shrunkSize(boxWidth: canvasWidth, boxHeight: canvasHeight)
        }
        let times = min(canvasWidth / width, canvasHeight / height)
        return (width * times, height * times)
    }

    /// RGBA bytes for a canvas of the given size with the picture centered on it.
    func canvasBytes(width canvasWidth: Int, height canvasHeight: Int, whiteBackground: Bool) -> [UInt8]? {
        let drawn = drawnSize(onWidth: canvasWidth, height: canvasHeight)

        // 16 bits per channel, so see-through colors lose as little as possible here. (The system's
        // decoder has already rounded them slightly. Solid colors stay exact.)
        let format = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: canvasWidth, height: canvasHeight,
                                      bitsPerComponent: 16, bytesPerRow: canvasWidth * 8,
                                      space: space, bitmapInfo: format) else { return nil }
        if whiteBackground {
            context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight))
        }
        context.interpolationQuality = mustShrink(toFitWidth: canvasWidth, height: canvasHeight) ? .high : .none
        // CoreGraphics counts y from the bottom, so round the top margin down to match the left one.
        let left = (canvasWidth - drawn.width) / 2
        let top = (canvasHeight - drawn.height) / 2
        context.draw(image, in: CGRect(x: left, y: canvasHeight - top - drawn.height,
                                       width: drawn.width, height: drawn.height))

        guard let pixels = context.data?.assumingMemoryBound(to: UInt16.self) else { return nil }
        let count = canvasWidth * canvasHeight * 4
        var bytes = [UInt8](repeating: 0, count: count)
        for i in stride(from: 0, to: count, by: 4) {
            let a = UInt32(pixels[i + 3])
            let alphaByte = (a * 255 + 32767) / 65535
            guard alphaByte > 0 else { continue }
            // The context stores colors multiplied by alpha; the canvas wants them plain.
            for channel in 0..<3 {
                bytes[i + channel] = UInt8(min(255, (UInt32(pixels[i + channel]) * 255 + a / 2) / a))
            }
            bytes[i + 3] = UInt8(alphaByte)
        }
        return bytes
    }
}
