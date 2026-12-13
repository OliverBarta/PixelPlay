//
//  CreateDrawingSheet.swift
//  PixelPlay
//
//  Name and size for a new drawing, with Create and Cancel.
//  A picture can be imported to draw on.
//

import Foundation
import PhotosUI
import SwiftUI
import UIKit

struct CreateDrawingSheet: View {
    /// The largest width or height of a drawing. Bigger imported pictures are shrunk to fit.
    nonisolated static let maxSide = 512
    static let sizeRange = 1...maxSide
    private static let presets = [16, 32, 64, 128, 256]

    let suggestedName: String
    let onCreate: (_ name: String, _ canvas: PixelCanvas) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var width = 32
    @State private var height = 32
    @State private var keepSquare = true
    @State private var whiteBackground = false

    @State private var imported: ImportedImage?
    @State private var useImageSize = false
    /// The name filled in for the user. Importing a file only replaces the name if it is still this one.
    @State private var automaticName = ""
    @State private var showPhotos = false
    @State private var showFiles = false
    @State private var photo: PhotosPickerItem?
    @State private var importTask: Task<Void, Never>?
    @State private var isImporting = false
    @State private var isCreating = false
    @State private var errorMessage: String?

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isValid: Bool {
        !isImporting && !isCreating && !trimmedName.isEmpty && Self.sizeRange.contains(width) && Self.sizeRange.contains(height)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Drawing name", text: $name)
                }

                Section("Image") {
                    importedImageRow
                    if let shrinkNote {
                        Label(shrinkNote, systemImage: "arrow.down.right.and.arrow.up.left")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    sizeRow("Width", value: $width)
                    sizeRow("Height", value: $height)
                    Toggle("Keep square", isOn: $keepSquare)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            if let imported {
                                Button("Use image's dimensions") { selectImageSize(of: imported) }
                                    .buttonStyle(.bordered)
                                    .tint(useImageSize ? Color.accentColor : Color.secondary)
                                    .accessibilityAddTraits(useImageSize ? .isSelected : [])
                            }
                            ForEach(Self.presets, id: \.self) { preset in
                                let isCurrent = !useImageSize && width == preset && height == preset
                                Button("\(preset) × \(preset)") {
                                    useImageSize = false
                                    width = preset
                                    height = preset
                                }
                                .buttonStyle(.bordered)
                                .tint(isCurrent ? Color.accentColor : Color.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    Text("Size in pixels")
                } footer: {
                    Text("Width and height can each be 1 to \(Self.maxSide) pixels.")
                }

                Section("Background") {
                    Picker("Background", selection: $whiteBackground) {
                        Text("Transparent").tag(false)
                        Text("White").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
            }
            .navigationTitle("New Drawing")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isCreating {
                        ProgressView()
                    } else {
                        Button("Create") { create() }
                            .disabled(!isValid)
                    }
                }
            }
            .onAppear {
                if name.isEmpty {
                    name = suggestedName
                    automaticName = suggestedName
                }
            }
            .onDisappear { importTask?.cancel() }
            .interactiveDismissDisabled(isCreating)
            .photosPicker(isPresented: $showPhotos, selection: $photo, matching: .images,
                          preferredItemEncoding: .current)
            .onChange(of: photo) { _, item in
                guard let item else { return }
                photo = nil // So the same photo can be picked again later.
                startImport(named: nil) { try await item.loadTransferable(type: Data.self) }
            }
            .fileImporter(isPresented: $showFiles, allowedContentTypes: [.image]) { result in
                switch result {
                case .success(let url):
                    startImport(named: url.deletingPathExtension().lastPathComponent) {
                        try await Self.readFile(url)
                    }
                case .failure(let error):
                    errorMessage = error.localizedDescription
                }
            }
            .alert("Couldn't Import Image", isPresented: Binding(isPresent: $errorMessage)) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
            .onChange(of: width) { _, newValue in
                if keepSquare && height != newValue { height = newValue }
                deselectImageSizeIfChanged()
            }
            .onChange(of: height) { _, newValue in
                if keepSquare && width != newValue { width = newValue }
                deselectImageSizeIfChanged()
            }
            .onChange(of: keepSquare) { _, isOn in
                if isOn { height = width }
            }
        }
        .presentationSizing(.page) // Taller than usual, so the note and the sizes are visible together.
    }

    // MARK: Importing

    @ViewBuilder
    private var importedImageRow: some View {
        if isImporting {
            HStack(spacing: 12) {
                ProgressView()
                Text("Importing…")
                    .foregroundStyle(.secondary)
            }
        } else if let imported {
            HStack(spacing: 14) {
                Image(decorative: imported.image, scale: 1)
                    .interpolation(max(imported.width, imported.height) <= 128 ? .none : .medium)
                    .resizable()
                    .scaledToFit()
                    .background(CheckerboardBackground(cell: 5))
                    .frame(width: 64, height: 64)
                Text("\(String(imported.width)) × \(String(imported.height))")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Remove", role: .destructive) { removeImage() }
                    .buttonStyle(.borderless)
            }
        } else {
            Menu {
                Button {
                    showPhotos = true
                } label: {
                    Label("Photos", systemImage: "photo.on.rectangle")
                }
                Button {
                    showFiles = true
                } label: {
                    Label("Files", systemImage: "folder")
                }
            } label: {
                Label("Import Image", systemImage: "square.and.arrow.down")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
        }
    }

    /// Tells the user when the imported picture will be shrunk at the chosen size.
    private var shrinkNote: String? {
        guard !isImporting, let imported, Self.sizeRange.contains(width), Self.sizeRange.contains(height),
              imported.mustShrink(toFitWidth: width, height: height) else { return nil }
        let original = "\(String(imported.width)) × \(String(imported.height))"
        if useImageSize {
            return "Your image (\(original)) will be shrunk to \(width) × \(height) to fit the \(Self.maxSide) limit."
        }
        let note = "Your image (\(original)) will be shrunk to fit \(width) × \(height)."
        if imported.drawnSize(onWidth: width, height: height) == (width, height) { return note }
        return note + " Leftover space will be \(whiteBackground ? "white" : "transparent")."
    }

    private func startImport(named fileName: String?, load: @escaping () async throws -> Data?) {
        importTask?.cancel()
        isImporting = true
        importTask = Task {
            var result: ImportedImage?
            var message = "This file isn't an image PixelPlay can open."
            do {
                if let data = try await load() {
                    result = await Task.detached { ImportedImage(data: data) }.value
                }
            } catch {
                message = error.localizedDescription
            }
            guard !Task.isCancelled else { return }
            isImporting = false
            guard let result else {
                errorMessage = message
                return
            }
            imported = result
            if let fileName, !fileName.isEmpty, name == automaticName {
                name = fileName
                automaticName = fileName
            }
            selectImageSize(of: result)
        }
    }

    private nonisolated static func readFile(_ url: URL) async throws -> Data {
        try await Task.detached {
            let hasAccess = url.startAccessingSecurityScopedResource()
            defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
            return try Data(contentsOf: url)
        }.value
    }

    private func selectImageSize(of image: ImportedImage) {
        let size = image.size(fittingIn: Self.maxSide)
        keepSquare = false
        useImageSize = true
        width = size.width
        height = size.height
    }

    /// Typing another size, or turning on Keep square, means the image's size is no longer used.
    private func deselectImageSizeIfChanged() {
        guard useImageSize, let imported else { return }
        if (width, height) != imported.size(fittingIn: Self.maxSide) { useImageSize = false }
    }

    private func removeImage() {
        imported = nil
        if name == automaticName {
            name = suggestedName
            automaticName = suggestedName
        }
        if useImageSize {
            useImageSize = false
            width = 32
            height = 32
            keepSquare = true
        }
    }

    private func create() {
        let drawingName = trimmedName
        let (w, h, white) = (width, height, whiteBackground)
        guard let imported else {
            onCreate(drawingName, PixelCanvas(width: w, height: h, fill: white ? .white : .clear))
            dismiss()
            return
        }
        isCreating = true
        Task {
            let bytes = await Task.detached {
                imported.canvasBytes(width: w, height: h, whiteBackground: white)
            }.value
            isCreating = false
            guard let bytes, let canvas = PixelCanvas(width: w, height: h, bytes: bytes) else {
                errorMessage = "The image couldn't be turned into a drawing."
                return
            }
            onCreate(drawingName, canvas)
            dismiss()
        }
    }

    private func sizeRow(_ label: String, value: Binding<Int>) -> some View {
        HStack {
            Text(label)
            Spacer()
            TextField(label, value: value, format: .number)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .textFieldStyle(.roundedBorder)
                .frame(width: 90)
            Stepper(label, value: value, in: Self.sizeRange)
                .labelsHidden()
        }
    }
}
