//
//  PixelPlayApp.swift
//  PixelPlay
//
//  Created by Oliver Barta on 2026-12-13.
//

import SwiftUI
import SwiftData

@main
struct PixelPlayApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(for: [Folder.self, Drawing.self, SavedColor.self])
    }
}
