import SwiftUI

// MARK: - Settings

struct SettingsView: View {
    @AppStorage(FlingSettings.urlKey) private var haURL = ""
    @AppStorage(FlingSettings.hookKey) private var hook = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(FlingSettings.defaultURL, text: $haURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField(FlingSettings.defaultHook.isEmpty ? "Webhook ID" : "Built in (leave blank)", text: $hook)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Home Assistant")
                } footer: {
                    Text("Leave these blank to use the values built into the app. Flinging only works on your home Wi-Fi.")
                }
                Section("About") {
                    LabeledContent("Scores", value: "ESPN")
                    LabeledContent("Streams", value: "Apple TV app listings")
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "-")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
