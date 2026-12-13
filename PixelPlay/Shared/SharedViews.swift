//
//  SharedViews.swift
//  PixelPlay
//

import Foundation
import SwiftUI
import UIKit

/// A grey and white checkerboard drawn behind transparent pixels.
struct CheckerboardBackground: View {
    var cell: CGFloat = 8

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
            let columns = Int((size.width / cell).rounded(.up))
            let rows = Int((size.height / cell).rounded(.up))
            var path = Path()
            for row in 0..<max(rows, 0) {
                for column in 0..<max(columns, 0) where (row + column) % 2 == 1 {
                    path.addRect(CGRect(x: CGFloat(column) * cell, y: CGFloat(row) * cell, width: cell, height: cell))
                }
            }
            context.fill(path, with: .color(Color(white: 0.86)))
        }
    }
}

/// A square color chip with a checkerboard showing through transparent colors.
struct ColorSwatch: View {
    let color: PixelColor
    var size: CGFloat = 34
    var selected = false

    var body: some View {
        ZStack {
            CheckerboardBackground(cell: max(4, size / 6))
            Rectangle().fill(color.color)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.18))
        .overlay {
            RoundedRectangle(cornerRadius: size * 0.18)
                .strokeBorder(selected ? Color.accentColor : Color(.separator), lineWidth: selected ? 3 : 1)
        }
        .accessibilityLabel("Color #\(color.hexString)")
    }
}

/// A drawing's thumbnail, drawn with sharp pixels.
struct DrawingThumbnail: View {
    let data: Data?

    var body: some View {
        ZStack {
            Color(.secondarySystemBackground)
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .background(CheckerboardBackground(cell: 6))
                    .padding(10)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12).strokeBorder(Color(.separator), lineWidth: 1)
        }
    }
}

// MARK: Export

struct ExportItem: Identifiable {
    let id = UUID()
    let url: URL
}

enum PNGExporter {
    /// Writes the canvas to a temporary PNG file for the share sheet.
    static func fileURL(for canvas: PixelCanvas, name: String, scale: Int) -> URL? {
        guard let data = canvas.pngData(scale: scale) else { return nil }
        let cleaned = name
            .components(separatedBy: CharacterSet(charactersIn: "/\\:"))
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let base = cleaned.isEmpty ? "Drawing" : cleaned
        let suffix = scale > 1 ? " \(scale)x" : ""
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent("\(base)\(suffix).png")
            try data.write(to: url)
            return url
        } catch {
            return nil
        }
    }
}

/// The system share sheet (Photos, Files, AirDrop, Messages and so on).
struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

extension Binding where Value == Bool {
    /// True while the optional has a value; setting false clears it.
    init<Item>(isPresent item: Binding<Item?>) {
        self.init(get: { item.wrappedValue != nil },
                  set: { if !$0 { item.wrappedValue = nil } })
    }
}
