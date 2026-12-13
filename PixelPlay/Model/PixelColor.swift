//
//  PixelColor.swift
//  PixelPlay
//

import Foundation
import SwiftUI
import UIKit

/// One RGBA color with 8 bits per channel. This is the color type used for every pixel.
struct PixelColor: Hashable, Codable, Sendable {
    var r: UInt8
    var g: UInt8
    var b: UInt8
    var a: UInt8

    init(r: UInt8, g: UInt8, b: UInt8, a: UInt8 = 255) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    static let clear = PixelColor(r: 0, g: 0, b: 0, a: 0)
    static let black = PixelColor(r: 0, g: 0, b: 0)
    static let white = PixelColor(r: 255, g: 255, b: 255)

    /// Packed as 0xRRGGBBAA.
    init(packed: UInt32) {
        r = UInt8(truncatingIfNeeded: packed >> 24)
        g = UInt8(truncatingIfNeeded: packed >> 16)
        b = UInt8(truncatingIfNeeded: packed >> 8)
        a = UInt8(truncatingIfNeeded: packed)
    }

    var packed: UInt32 {
        (UInt32(r) << 24) | (UInt32(g) << 16) | (UInt32(b) << 8) | UInt32(a)
    }

    /// Accepts "RRGGBB" or "RRGGBBAA", with or without a leading "#".
    init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6 || text.count == 8, let value = UInt32(text, radix: 16) else { return nil }
        if text.count == 6 {
            self.init(packed: (value << 8) | 0xFF)
        } else {
            self.init(packed: value)
        }
    }

    /// "RRGGBB" for opaque colors, "RRGGBBAA" otherwise.
    var hexString: String {
        if a == 255 {
            return String(format: "%02X%02X%02X", Int(r), Int(g), Int(b))
        }
        return String(format: "%02X%02X%02X%02X", Int(r), Int(g), Int(b), Int(a))
    }

    var color: Color {
        Color(.sRGB,
              red: Double(r) / 255,
              green: Double(g) / 255,
              blue: Double(b) / 255,
              opacity: Double(a) / 255)
    }

    var uiColor: UIColor {
        UIColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: CGFloat(a) / 255)
    }

    // MARK: HSV

    /// hue is in degrees (0...360); saturation, value and alpha are 0...1.
    init(hue: Double, saturation: Double, value: Double, alpha: Double = 1) {
        let wrapped = (hue.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        let h = wrapped / 60
        let s = min(max(saturation, 0), 1)
        let v = min(max(value, 0), 1)
        let c = v * s
        let x = c * (1 - abs(h.truncatingRemainder(dividingBy: 2) - 1))
        let m = v - c
        var rgb: (Double, Double, Double)
        switch h {
        case 0..<1: rgb = (c, x, 0)
        case 1..<2: rgb = (x, c, 0)
        case 2..<3: rgb = (0, c, x)
        case 3..<4: rgb = (0, x, c)
        case 4..<5: rgb = (x, 0, c)
        default: rgb = (c, 0, x)
        }
        self.init(r: PixelColor.byte(rgb.0 + m),
                  g: PixelColor.byte(rgb.1 + m),
                  b: PixelColor.byte(rgb.2 + m),
                  a: PixelColor.byte(alpha))
    }

    /// Hue in degrees (0..<360), saturation and value in 0...1.
    var hsv: (h: Double, s: Double, v: Double) {
        let rd = Double(r) / 255
        let gd = Double(g) / 255
        let bd = Double(b) / 255
        let maxV = max(rd, gd, bd)
        let minV = min(rd, gd, bd)
        let delta = maxV - minV
        var h: Double = 0
        if delta > 0 {
            if maxV == rd {
                h = 60 * ((gd - bd) / delta).truncatingRemainder(dividingBy: 6)
            } else if maxV == gd {
                h = 60 * ((bd - rd) / delta + 2)
            } else {
                h = 60 * ((rd - gd) / delta + 4)
            }
        }
        if h < 0 { h += 360 }
        let s = maxV == 0 ? 0 : delta / maxV
        return (h, s, maxV)
    }

    private static func byte(_ value: Double) -> UInt8 {
        UInt8(min(max((value * 255).rounded(), 0), 255))
    }
}

/// The built-in palette shown in the color panel and picker.
enum Palette {
    static let colors: [PixelColor] = [
        // Greys
        "000000", "3B3B46", "6E6E7A", "A3A3AD", "D6D6DE", "FFFFFF",
        // Browns and skin tones
        "5C2A1E", "8E4A2C", "C47A45", "E8B07D", "F6D9B5",
        // Reds
        "7A1E2C", "C2283A", "F05A4A", "FF9A8A",
        // Oranges and yellows
        "B8561B", "F08A24", "FFC24B", "FFE89A",
        // Greens
        "1E5631", "2F8F46", "6CC24A", "B7E36A",
        // Blues
        "123A6B", "1F6FB2", "3FA7E8", "9AD8FF",
        // Purples and pinks
        "3A1F5C", "6B3FA0", "A66BD6", "F08AC9", "FFC8E6",
    ].compactMap { PixelColor(hex: $0) }
}
