import SwiftUI

struct PresetLibrarySheet: View {
    @Bindable var viewModel: EditorViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var presetName = ""

    var body: some View {
        NavigationStack {
            List {
                Section("Save Current Edits") {
                    TextField("Preset Name", text: $presetName)
                    Button("Save Preset") {
                        let name = presetName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !name.isEmpty else { return }
                        Task {
                            await viewModel.savePreset(named: name)
                            presetName = ""
                        }
                    }
                    .disabled(presetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                Section("Presets") {
                    if viewModel.presets.isEmpty {
                        Text("No presets saved yet.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(viewModel.presets) { preset in
                            Button {
                                viewModel.applyPreset(preset)
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(preset.name)
                                    Text("Apply compatible edits to the current photo")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                            .swipeActions {
                                Button("Delete", role: .destructive) {
                                    Task { await viewModel.deletePreset(preset) }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Presets")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }
}
