import SwiftUI
import UniformTypeIdentifiers

struct DocumentSaveExperiment: View {
    @State private var selectedSample = SyntheticDocumentSample.short
    @State private var showingPicker = false
    @State private var verifying = false
    @State private var status = ""

    var body: some View {
        Picker("Synthetic test document sample", selection: $selectedSample) {
            ForEach(SyntheticDocumentSample.allCases) { sample in
                Text(sample.label).tag(sample)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .disabled(showingPicker || verifying)

        Button("Save synthetic test document") {
            status = ""
            showingPicker = true
        }
        .disabled(showingPicker || verifying)
        .fileExporter(isPresented: $showingPicker, item: selectedSample.data, contentTypes: [.data],
                      defaultFilename: selectedSample.filename) { result in
            guard case let .success(destination) = result else {
                status = "Save failed."
                return
            }
            let expected = selectedSample.data
            verifying = true
            status = "Checking the saved document…"
            Task {
                do {
                    try await Task.detached {
                        try VerifiedDocument.check(at: destination, against: expected)
                    }.value
                    status = "Synthetic document saved and verified."
                } catch {
                    status = "Save failed. The selected document could not be verified."
                }
                verifying = false
            }
        } onCancellation: {
            status = "Save cancelled."
        }

        if !status.isEmpty { Text(status) }
    }
}
