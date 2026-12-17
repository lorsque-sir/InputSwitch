import SwiftUI
import AppKit

struct AddRuleView: View {
    @EnvironmentObject var ruleEngine: RuleEngine
    @EnvironmentObject var inputSourceManager: InputSourceManager
    @Environment(\.dismiss) private var dismiss

    let editingRule: AppRule?

    @State private var selectedAppBundleID: String = ""
    @State private var selectedAppName: String = ""
    @State private var selectedInputSourceID: String = ""
    @State private var runningApps: [AppInfo] = []

    struct AppInfo: Identifiable, Hashable {
        let id: String
        let name: String
        let icon: NSImage?
    }

    var body: some View {
        VStack(spacing: 16) {
            Text(editingRule == nil ? String(localized: "Add New Rule") : String(localized: "Edit Rule"))
                .font(.headline)

            Form {
                Section(String(localized: "Target App")) {
                    Picker(String(localized: "Running Apps"), selection: $selectedAppBundleID) {
                        Text(String(localized: "Select Running App")).tag("")
                        ForEach(runningApps) { app in
                            HStack {
                                if let icon = app.icon {
                                    Image(nsImage: icon)
                                        .resizable()
                                        .frame(width: 16, height: 16)
                                }
                                Text(app.name)
                            }
                            .tag(app.id)
                        }
                    }
                    .onChange(of: selectedAppBundleID) { _, newValue in
                        if let app = runningApps.first(where: { $0.id == newValue }) {
                            selectedAppName = app.name
                        }
                    }

                    Button(String(localized: "Choose from Applications...")) {
                        chooseApp()
                    }

                    if !selectedAppName.isEmpty {
                        HStack {
                            Text(String(localized: "Selected:"))
                                .foregroundStyle(.secondary)
                            Text(selectedAppName)
                                .fontWeight(.medium)
                        }
                    }
                }

                Section(String(localized: "Switch To")) {
                    Picker(String(localized: "Input Source"), selection: $selectedInputSourceID) {
                        Text(String(localized: "Select Input Source")).tag("")
                        ForEach(inputSourceManager.installedInputSources) { source in
                            Text(source.localizedName).tag(source.id)
                        }
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Button(String(localized: "Cancel")) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button(editingRule == nil ? String(localized: "Add Rule") : String(localized: "Save")) {
                    saveRule()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selectedAppBundleID.isEmpty || selectedInputSourceID.isEmpty)
            }
            .padding(.horizontal)
        }
        .padding()
        .frame(width: 450, height: 360)
        .onAppear {
            loadRunningApps()
            if let rule = editingRule {
                selectedAppBundleID = rule.appBundleID
                selectedAppName = rule.appName
                selectedInputSourceID = rule.inputSourceID
            }
        }
    }

    private func loadRunningApps() {
        let apps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app -> AppInfo? in
                guard let bundleID = app.bundleIdentifier,
                      let name = app.localizedName else { return nil }
                return AppInfo(id: bundleID, name: name, icon: app.icon)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        runningApps = apps
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(filePath: "/Applications")
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        if panel.runModal() == .OK, let url = panel.url {
            if let bundle = Bundle(url: url),
               let bundleID = bundle.bundleIdentifier {
                selectedAppBundleID = bundleID
                selectedAppName = bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
                    ?? url.deletingPathExtension().lastPathComponent
            }
        }
    }

    private func saveRule() {
        let inputSourceName = inputSourceManager.inputSourceName(for: selectedInputSourceID)
            ?? selectedInputSourceID

        let rule = AppRule(
            id: editingRule?.id ?? UUID(),
            appBundleID: selectedAppBundleID,
            appName: selectedAppName,
            inputSourceID: selectedInputSourceID,
            inputSourceName: inputSourceName
        )
        if editingRule != nil {
            ruleEngine.updateRule(rule)
        } else {
            ruleEngine.addRule(rule)
        }
    }
}
