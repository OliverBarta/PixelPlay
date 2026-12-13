//
//  ContentView.swift
//  PixelPlay
//
//  Created by Oliver Barta on 2026-12-13.
//

import SwiftUI
import SwiftData

struct ContentView: View {
    var body: some View {
        GalleryView()
    }
}

#Preview {
    ContentView()
        .modelContainer(for: [Folder.self, Drawing.self, SavedColor.self], inMemory: true)
}
