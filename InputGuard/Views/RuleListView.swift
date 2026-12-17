import SwiftUI

struct RuleListView: View {
    @EnvironmentObject var ruleEngine: RuleEngine
    @EnvironmentObject var inputSourceManager: InputSourceManager

    @State private var showingAddRule = false
    @State private var editingRule: AppRule?
    @State private var showingResetConfirm = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(String(localized: "Rule Management"))
                    .font(.headline)
                Spacer()
                Button {
                    showingAddRule = true
                } label: {
                    Label(String(localized: "Add Rule"), systemImage: "plus")
                }
            }

            if ruleEngine.rules.isEmpty {
                VStack(spacing: 16) {
                    Spacer()
                    Image(systemName: "keyboard.badge.ellipsis")
                        .font(.system(size: 48))
                        .foregroundStyle(.secondary)
                    Text(String(localized: "No Rules Yet"))
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    Text(String(localized: "Add a rule to automatically switch input sources when an app is active."))
                        .font(.body)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                    Button(String(localized: "Create First Rule")) {
                        showingAddRule = true
                    }
                    .buttonStyle(.borderedProminent)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                List {
                    ForEach(ruleEngine.rules) { rule in
                        RuleRow(rule: rule)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                editingRule = rule
                            }
                            .contextMenu {
                                Button(String(localized: "Edit")) {
                                    editingRule = rule
                                }
                                Button(String(localized: "Delete"), role: .destructive) {
                                    ruleEngine.removeRule(rule)
                                }
                            }
                    }
                    .onDelete { offsets in
                        ruleEngine.removeRules(at: offsets)
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }

            HStack {
                Text("\(ruleEngine.rules.count) \(String(localized: "rules"))")
                    .foregroundStyle(.secondary)
                    .font(.caption)
                Spacer()

                Button(String(localized: "Reset to Defaults")) {
                    showingResetConfirm = true
                }

                Button(String(localized: "Export")) {
                    exportRules()
                }
                .disabled(ruleEngine.rules.isEmpty)

                Button(String(localized: "Import")) {
                    importRules()
                }
            }
            .alert(String(localized: "Reset to default rules?"), isPresented: $showingResetConfirm) {
                Button(String(localized: "Reset"), role: .destructive) {
                    ruleEngine.resetToDefaults()
                }
                Button(String(localized: "Cancel"), role: .cancel) {}
            } message: {
                Text(String(localized: "This will replace all current rules with defaults based on your installed apps."))
            }
        }
        .padding()
        .sheet(isPresented: $showingAddRule) {
            AddRuleView(editingRule: nil)
        }
        .sheet(item: $editingRule) { rule in
            AddRuleView(editingRule: rule)
        }
    }

    private func exportRules() {
        guard let data = ruleEngine.exportRules() else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "InputGuard_Rules.json"
        panel.begin { response in
            if response == .OK, let url = panel.url {
                try? data.write(to: url)
            }
        }
    }

    private func importRules() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.begin { response in
            if response == .OK, let url = panel.url {
                do {
                    let data = try Data(contentsOf: url)
                    try ruleEngine.importRules(from: data)
                } catch {
                    Logger.shared.error("Import failed: \(error)")
                }
            }
        }
    }
}

struct RuleRow: View {
    let rule: AppRule

    var body: some View {
        HStack(spacing: 12) {
            if let icon = appIcon(for: rule.appBundleID) {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 32, height: 32)
            } else {
                Image(systemName: "app")
                    .font(.title)
                    .frame(width: 32, height: 32)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(rule.appName)
                    .font(.body)
                    .fontWeight(.medium)
                Text(rule.appBundleID)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Image(systemName: "arrow.right")
                .foregroundStyle(.secondary)

            Text(rule.inputSourceName)
                .font(.body)
                .foregroundStyle(Color.accentColor)
        }
        .padding(.vertical, 4)
    }

    private func appIcon(for bundleID: String) -> NSImage? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return nil
        }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}
