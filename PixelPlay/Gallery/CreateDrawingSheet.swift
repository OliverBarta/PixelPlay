//
//  CreateDrawingSheet.swift
//  PixelPlay
//
//  Name and size for a new drawing, with Create and Cancel.
//

import Foundation
import SwiftUI
import UIKit

struct CreateDrawingSheet: View {
    static let sizeRange = 1...512
    private static let presets = [16, 32, 64, 128, 256]

    let suggestedName: String
    let onCreate: (_ name: String, _ width: Int, _ height: Int, _ background: PixelColor) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var width = 32
    @State private var height = 32
    @State private var keepSquare = true
    @State private var whiteBackground = false

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isValid: Bool {
        !trimmedName.isEmpty && Self.sizeRange.contains(width) && Self.sizeRange.contains(height)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Drawing name", text: $name)
                }

                Section {
                    sizeRow("Width", value: $width)
                    sizeRow("Height", value: $height)
                    Toggle("Keep square", isOn: $keepSquare)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(Self.presets, id: \.self) { preset in
                                let isCurrent = width == preset && height == preset
                                Button("\(preset) × \(preset)") {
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
                    Text("Width and height can each be 1 to 512 pixels.")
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
                    Button("Create") {
                        onCreate(trimmedName, width, height, whiteBackground ? .white : .clear)
                        dismiss()
                    }
                    .disabled(!isValid)
                }
            }
            .onAppear {
                if name.isEmpty { name = suggestedName }
            }
            .onChange(of: width) { _, newValue in
                if keepSquare && height != newValue { height = newValue }
            }
            .onChange(of: height) { _, newValue in
                if keepSquare && width != newValue { width = newValue }
            }
            .onChange(of: keepSquare) { _, isOn in
                if isOn { height = width }
            }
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
