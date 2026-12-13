//
//  SettingsView.swift
//  PixelPlay
//

import Foundation
import SwiftUI
import UIKit

struct SettingsView: View {
    @AppStorage("pencilOnly") private var pencilOnly = false
    @AppStorage("gridDefault") private var gridDefault = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Draw with Apple Pencil only", isOn: $pencilOnly)
                } footer: {
                    Text("When this is on, fingers never draw. They still zoom, pan, undo and redo.")
                }

                Section {
                    Toggle("Show pixel grid", isOn: $gridDefault)
                } footer: {
                    Text("Used when you open a drawing. You can also switch the grid on and off in the editor.")
                }

                Section("Gestures") {
                    LabeledContent("Pinch", value: "Zoom")
                    LabeledContent("Two-finger drag", value: "Move around")
                    LabeledContent("Two-finger tap", value: "Undo")
                    LabeledContent("Three-finger tap", value: "Redo")
                    LabeledContent("Double-tap Apple Pencil", value: "Switch to eraser and back")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
