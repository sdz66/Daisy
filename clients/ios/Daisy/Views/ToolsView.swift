import SwiftUI

struct ToolsView: View {
    @State private var caps: GcCapabilities?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                if let caps {
                    Section("模型") {
                        Label(caps.model, systemImage: "cpu.fill")
                    }
                    Section("工具") {
                        ForEach(caps.tools) { tool in
                            toggleRow(tool, kind: "tool")
                        }
                    }
                    Section("技能") {
                        ForEach(caps.skills) { skill in
                            toggleRow(skill, kind: "skill")
                        }
                    }
                    if let note = caps.note, !note.isEmpty {
                        Section { Text(note).font(.footnote).foregroundStyle(.secondary) }
                    }
                } else if let error {
                    Text(error).foregroundStyle(.red)
                } else {
                    ProgressView()
                }
            }
            .navigationTitle("工具技能")
            .task { await load() }
            .refreshable { await load() }
        }
    }

    private func toggleRow(_ item: GcCapability, kind: String) -> some View {
        Toggle(isOn: Binding(
            get: { item.enabled },
            set: { enabled in
                Task {
                    caps = try? await APIClient.shared.setCapability(kind: kind, id: item.id, enabled: enabled)
                }
            })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                if let description = item.description, !description.isEmpty {
                    Text(description).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                }
            }
        }
    }

    private func load() async {
        do { caps = try await APIClient.shared.capabilities() }
        catch { self.error = error.localizedDescription }
    }
}
