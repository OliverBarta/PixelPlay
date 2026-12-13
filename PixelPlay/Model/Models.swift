//
//  Models.swift
//  PixelPlay
//
//  Everything saved on the device with SwiftData.
//

import Foundation
import SwiftData

@Model
final class Folder {
    var id: UUID = UUID()
    var name: String = ""
    var createdAt: Date = Date()

    @Relationship(deleteRule: .nullify, inverse: \Drawing.folder)
    var drawings: [Drawing]? = []

    init(name: String) {
        self.id = UUID()
        self.name = name
        self.createdAt = .now
    }
}

@Model
final class Drawing {
    var id: UUID = UUID()
    var name: String = ""
    var width: Int = 32
    var height: Int = 32
    var createdAt: Date = Date()
    var modifiedAt: Date = Date()

    /// RGBA bytes, width × height × 4.
    @Attribute(.externalStorage)
    var pixelData: Data = Data()

    /// A 1× PNG of the drawing for the gallery.
    var thumbnailData: Data?

    var folder: Folder?

    init(name: String, width: Int, height: Int, pixelData: Data, thumbnailData: Data?) {
        self.id = UUID()
        self.name = name
        self.width = width
        self.height = height
        self.createdAt = .now
        self.modifiedAt = .now
        self.pixelData = pixelData
        self.thumbnailData = thumbnailData
    }

    var canvas: PixelCanvas {
        PixelCanvas(width: width, height: height, data: pixelData) ?? PixelCanvas(width: width, height: height)
    }
}

/// A custom color the user saved from the color picker.
@Model
final class SavedColor {
    var packed: Int = 0
    var order: Int = 0
    var createdAt: Date = Date()

    init(color: PixelColor, order: Int) {
        self.packed = Int(color.packed)
        self.order = order
        self.createdAt = .now
    }

    var pixelColor: PixelColor {
        PixelColor(packed: UInt32(truncatingIfNeeded: packed))
    }
}
