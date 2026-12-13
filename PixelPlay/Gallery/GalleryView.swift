//
//  GalleryView.swift
//  PixelPlay
//
//  The home screen: folders and drawings in a grid.
//

import Foundation
import SwiftData
import SwiftUI
import UIKit

struct GalleryView: View {
    var body: some View {
        NavigationStack {
            GalleryGridView(folder: nil)
                .navigationDestination(for: Folder.self) { folder in
                    GalleryGridView(folder: folder)
                }
        }
    }
}

/// Shows the main gallery (folder == nil) or the contents of one folder.
struct GalleryGridView: View {
    let folder: Folder?

    private enum Renaming {
        case drawing(Drawing)
        case folder(Folder)
    }

    @Environment(\.modelContext) private var context
    @Query(sort: \Drawing.modifiedAt, order: .reverse) private var allDrawings: [Drawing]
    @Query(sort: \Folder.name) private var folders: [Folder]

    @State private var showCreate = false
    @State private var pendingOpen: Drawing?
    @State private var openDrawing: Drawing?
    @State private var showNewFolder = false
    @State private var newFolderName = ""
    @State private var renaming: Renaming?
    @State private var renameText = ""
    @State private var drawingToDelete: Drawing?
    @State private var folderToDelete: Folder?
    @State private var isSelecting = false
    @State private var selectedIDs: Set<UUID> = []
    @State private var confirmBulkDelete = false
    @State private var exportItem: ExportItem?
    @State private var showSettings = false

    private var drawings: [Drawing] {
        allDrawings.filter { $0.folder?.id == folder?.id }
    }

    private var selectedDrawings: [Drawing] {
        drawings.filter { selectedIDs.contains($0.id) }
    }

    private var isEmpty: Bool {
        drawings.isEmpty && (folder != nil || folders.isEmpty)
    }

    var body: some View {
        let screen = gridContent
            .navigationTitle(folder?.name ?? "Gallery")
            .toolbar { toolbarContent }
            .safeAreaInset(edge: .bottom) {
                if isSelecting { selectionBar }
            }
        return withDeleteDialogs(withAlerts(withSheets(screen)))
    }

    // MARK: Body pieces
    // The body is split into small functions so the compiler can type-check each one quickly.

    private var gridContent: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170, maximum: 240), spacing: 20)],
                      alignment: .leading,
                      spacing: 24) {
                if folder == nil {
                    ForEach(folders) { f in
                        folderTile(f)
                    }
                }
                ForEach(drawings) { d in
                    drawingTile(d)
                }
            }
            .padding(24)
        }
        .overlay {
            if isEmpty { emptyState }
        }
    }

    private var emptyTitle: String {
        folder == nil ? "No Drawings Yet" : "This Folder Is Empty"
    }

    private var emptyMessage: String {
        if folder == nil {
            return "Tap Create Drawing to start your first piece."
        }
        return "Create a drawing here, or drag drawings onto this folder from the gallery."
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label(emptyTitle, systemImage: "square.grid.3x3")
        } description: {
            Text(emptyMessage)
        } actions: {
            Button("Create Drawing") { showCreate = true }
                .buttonStyle(.borderedProminent)
        }
    }

    private func openPendingDrawing() {
        if let drawing = pendingOpen {
            pendingOpen = nil
            openDrawing = drawing
        }
    }

    private func withSheets<Content: View>(_ content: Content) -> some View {
        content
            .sheet(isPresented: $showCreate, onDismiss: openPendingDrawing) {
                CreateDrawingSheet(suggestedName: suggestedName()) { name, width, height, background in
                    createDrawing(name: name, width: width, height: height, background: background)
                }
            }
            .fullScreenCover(item: $openDrawing) { drawing in
                EditorView(drawing: drawing)
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            .sheet(item: $exportItem) { item in
                ActivityView(items: [item.url])
            }
    }

    private func withAlerts<Content: View>(_ content: Content) -> some View {
        content
            .alert("New Folder", isPresented: $showNewFolder) {
                TextField("Folder name", text: $newFolderName)
                Button("Cancel", role: .cancel) {}
                Button("Create") { createFolder() }
            }
            .alert("Rename", isPresented: Binding(isPresent: $renaming)) {
                TextField("Name", text: $renameText)
                Button("Cancel", role: .cancel) {}
                Button("Save") { applyRename() }
            }
    }

    private func withDeleteDialogs<Content: View>(_ content: Content) -> some View {
        content
            .confirmationDialog("Delete this drawing?",
                                isPresented: Binding(isPresent: $drawingToDelete),
                                titleVisibility: .visible,
                                presenting: drawingToDelete) { (drawing: Drawing) in
                Button("Delete \"\(drawing.name)\"", role: .destructive) {
                    deleteDrawing(drawing)
                }
            } message: { (_: Drawing) in
                Text("This can't be undone.")
            }
            .confirmationDialog("Delete this folder?",
                                isPresented: Binding(isPresent: $folderToDelete),
                                titleVisibility: .visible,
                                presenting: folderToDelete) { (f: Folder) in
                Button("Delete Folder and Its Drawings", role: .destructive) {
                    deleteFolder(f, deleteDrawings: true)
                }
                Button("Delete Folder, Keep Drawings") {
                    deleteFolder(f, deleteDrawings: false)
                }
            } message: { (_: Folder) in
                Text("Kept drawings move back to the main gallery.")
            }
            .confirmationDialog(bulkDeleteTitle,
                                isPresented: $confirmBulkDelete,
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) { deleteSelected() }
            } message: {
                Text("This can't be undone.")
            }
    }

    private var bulkDeleteTitle: String {
        selectedDrawings.count == 1 ? "Delete 1 drawing?" : "Delete \(selectedDrawings.count) drawings?"
    }

    private func deleteDrawing(_ drawing: Drawing) {
        context.delete(drawing)
        try? context.save()
    }

    private func deleteSelected() {
        for drawing in selectedDrawings { context.delete(drawing) }
        try? context.save()
        selectedIDs.removeAll()
        isSelecting = false
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if isSelecting {
                Button("Done") {
                    isSelecting = false
                    selectedIDs.removeAll()
                }
                .bold()
            } else {
                Button {
                    showSettings = true
                } label: {
                    Label("Settings", systemImage: "gearshape")
                }
                if !drawings.isEmpty {
                    Button("Select") { isSelecting = true }
                }
                if folder == nil {
                    Button {
                        newFolderName = ""
                        showNewFolder = true
                    } label: {
                        Label("New Folder", systemImage: "folder.badge.plus")
                    }
                }
                Button {
                    showCreate = true
                } label: {
                    Label("Create Drawing", systemImage: "plus")
                        .labelStyle(.titleAndIcon)
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    // MARK: Tiles

    private func folderTile(_ f: Folder) -> some View {
        let count = allDrawings.filter { $0.folder?.id == f.id }.count
        return NavigationLink(value: f) {
            VStack(alignment: .leading, spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.accentColor.opacity(0.12))
                    Image(systemName: "folder.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(Color.accentColor)
                }
                .aspectRatio(1, contentMode: .fit)
                Text(f.name)
                    .font(.headline)
                    .lineLimit(1)
                Text(count == 1 ? "1 drawing" : "\(count) drawings")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
        .disabled(isSelecting)
        .contextMenu {
            Button {
                renameText = f.name
                renaming = .folder(f)
            } label: {
                Label("Rename", systemImage: "character.cursor.ibeam")
            }
            Button(role: .destructive) {
                folderToDelete = f
            } label: {
                Label("Delete Folder", systemImage: "trash")
            }
        }
        .dropDestination(for: String.self) { ids, _ in
            let moving = allDrawings.filter { ids.contains($0.id.uuidString) }
            move(moving, to: f)
            return !moving.isEmpty
        }
    }

    private func drawingTile(_ d: Drawing) -> some View {
        let selected = selectedIDs.contains(d.id)
        return VStack(alignment: .leading, spacing: 6) {
            DrawingThumbnail(data: d.thumbnailData)
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 3)
                }
                .overlay(alignment: .topTrailing) {
                    if isSelecting {
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .font(.title2)
                            .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                            .background(Circle().fill(Color(.systemBackground)))
                            .padding(8)
                    }
                }
            Text(d.name)
                .font(.headline)
                .lineLimit(1)
            Text("\(d.width) × \(d.height)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if isSelecting {
                if selected { selectedIDs.remove(d.id) } else { selectedIDs.insert(d.id) }
            } else {
                openDrawing = d
            }
        }
        .contextMenu {
            if !isSelecting {
                Button {
                    openDrawing = d
                } label: {
                    Label("Open", systemImage: "pencil")
                }
                Button {
                    renameText = d.name
                    renaming = .drawing(d)
                } label: {
                    Label("Rename", systemImage: "character.cursor.ibeam")
                }
                Button {
                    duplicate(d)
                } label: {
                    Label("Duplicate", systemImage: "plus.square.on.square")
                }
                Menu {
                    moveMenuItems(for: [d])
                } label: {
                    Label("Move to Folder", systemImage: "folder")
                }
                Menu {
                    ForEach([1, 4, 8, 16], id: \.self) { scale in
                        Button("\(scale)× size") { export(d, scale: scale) }
                    }
                } label: {
                    Label("Export PNG", systemImage: "square.and.arrow.up")
                }
                Divider()
                Button(role: .destructive) {
                    drawingToDelete = d
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        }
        .draggable(d.id.uuidString) {
            DrawingThumbnail(data: d.thumbnailData)
                .frame(width: 90, height: 90)
        }
    }

    @ViewBuilder
    private func moveMenuItems(for items: [Drawing]) -> some View {
        Button("Main Gallery") { move(items, to: nil) }
        ForEach(folders) { f in
            Button(f.name) { move(items, to: f) }
        }
    }

    private var selectionBar: some View {
        let chosen = selectedDrawings
        return HStack(spacing: 20) {
            Text(chosen.isEmpty ? "Tap drawings to select them" : "\(chosen.count) selected")
                .foregroundStyle(.secondary)
            Spacer()
            Menu {
                moveMenuItems(for: chosen)
            } label: {
                Label("Move", systemImage: "folder")
            }
            .disabled(chosen.isEmpty)
            Button(role: .destructive) {
                confirmBulkDelete = true
            } label: {
                Label("Delete", systemImage: "trash")
            }
            .disabled(chosen.isEmpty)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
        .background(.bar)
    }

    // MARK: Actions

    private func suggestedName() -> String {
        let names = Set(allDrawings.map(\.name))
        var n = 1
        while names.contains("Untitled \(n)") { n += 1 }
        return "Untitled \(n)"
    }

    private func createDrawing(name: String, width: Int, height: Int, background: PixelColor) {
        let canvas = PixelCanvas(width: width, height: height, fill: background)
        let drawing = Drawing(name: name, width: width, height: height,
                              pixelData: canvas.data, thumbnailData: canvas.pngData())
        context.insert(drawing)
        drawing.folder = folder
        try? context.save()
        pendingOpen = drawing
    }

    private func createFolder() {
        let name = newFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        context.insert(Folder(name: name))
        try? context.save()
    }

    private func applyRename() {
        let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let target = renaming else { return }
        switch target {
        case .drawing(let d): d.name = name
        case .folder(let f): f.name = name
        }
        try? context.save()
    }

    private func duplicate(_ d: Drawing) {
        let copy = Drawing(name: "\(d.name) copy", width: d.width, height: d.height,
                           pixelData: d.pixelData, thumbnailData: d.thumbnailData)
        context.insert(copy)
        copy.folder = d.folder
        try? context.save()
    }

    private func move(_ items: [Drawing], to destination: Folder?) {
        for d in items { d.folder = destination }
        try? context.save()
        selectedIDs.removeAll()
        isSelecting = false
    }

    private func deleteFolder(_ f: Folder, deleteDrawings: Bool) {
        for d in allDrawings where d.folder?.id == f.id {
            if deleteDrawings {
                context.delete(d)
            } else {
                d.folder = nil
            }
        }
        context.delete(f)
        try? context.save()
    }

    private func export(_ d: Drawing, scale: Int) {
        if let url = PNGExporter.fileURL(for: d.canvas, name: d.name, scale: scale) {
            exportItem = ExportItem(url: url)
        }
    }
}
