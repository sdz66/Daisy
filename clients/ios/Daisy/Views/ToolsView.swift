import SwiftUI

// 1:1 with the original settings pages: SettingsSectionTitle (13pt
// semibold, foreground/85, inset 16, 20pt below), SettingsGroup glass
// card (GlassCard hybrid tinted, rounded-panel 22, overflow hidden),
// SettingsRow (min-height 60, padding 12/16, control-label 14 medium),
// SettingsFeature toggle rows and ToggleButton (36x20 track, 16 knob,
// on = foreground, off = muted-foreground/25). Tokens: tokens.css.

private enum ToolsPalette {
    static func color(_ scheme: ColorScheme, light: (Double, Double, Double),
                      dark: (Double, Double, Double)) -> Color {
        let c = scheme == .dark ? dark : light
        return Color(red: c.0, green: c.1, blue: c.2)
    }
    static func canvas(_ s: ColorScheme) -> Color {     // --settings-canvas
        color(s, light: (0.984, 0.981, 0.976), dark: (0.122, 0.122, 0.122))
    }
    static func foreground(_ s: ColorScheme) -> Color { // --foreground
        color(s, light: (0.144, 0.144, 0.156), dark: (0.875, 0.875, 0.875))
    }
    static func muted(_ s: ColorScheme) -> Color {      // --muted-foreground
        color(s, light: (0.384, 0.384, 0.416), dark: (0.674, 0.674, 0.674))
    }
    static func border(_ s: ColorScheme) -> Color {     // --border
        color(s, light: (0.856, 0.844, 0.824), dark: (0.243, 0.243, 0.243))
    }
    static func destructive(_ s: ColorScheme) -> Color {
        color(s, light: (0.726, 0.110, 0.110), dark: (0.988, 0.648, 0.648))
    }
}

/// SettingsGroup: liquid-glass card on iOS 26+, frosted material with
/// the web fallback's inset border + soft shadow before that.
private struct SettingsGlassCard<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)  // rounded-panel
        Group {
            if #available(iOS 26.0, *) {
                content.glassEffect(.regular, in: shape)
            } else {
                content
                    .background(.ultraThinMaterial, in: shape)
                    .overlay(shape.stroke(ToolsPalette.border(scheme).opacity(0.68), lineWidth: 1))
                    .shadow(color: .black.opacity(scheme == .dark ? 0.24 : 0.035),
                            radius: 3, y: 1)
            }
        }
        .clipShape(shape)
    }
}

private struct SectionTitle: View {
    let title: String
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Text(title)
            .font(.system(size: 13, weight: .semibold))  // text-ui-heading
            .tracking(-0.13)
            .foregroundStyle(ToolsPalette.foreground(scheme).opacity(0.85))
            .padding(.horizontal, 16)                    // --settings-inset
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// ToggleButton: h-5 w-9 track p-0.5, h-4 w-4 knob translating 16pt,
/// 200ms spring; 44pt hit area like the coarse-pointer padding.
private struct WebToggle: View {
    let isOn: Bool
    let label: String
    let action: (Bool) -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button { action(!isOn) } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? ToolsPalette.foreground(scheme)
                               : ToolsPalette.muted(scheme).opacity(0.25))
                    .frame(width: 36, height: 20)
                Circle()
                    .fill(ToolsPalette.canvas(scheme))  // knob: bg-background
                    .frame(width: 16, height: 16)
                    .padding(.horizontal, 2)
            }
            .frame(width: 36, height: 20)
            .animation(.spring(response: 0.2, dampingFraction: 0.72), value: isOn)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? "开" : "关")
        .accessibilityAddTraits(.isButton)
    }
}

struct ToolsView: View {
    @Environment(\.colorScheme) private var scheme
    @State private var caps: GcCapabilities?
    @State private var error: String?
    @State private var toggling: Set<String> = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {  // --settings-module-gap
                    SectionTitle(title: "工具技能")
                        .padding(.bottom, -8)
                    if let caps {
                        modelSection(caps)
                        capabilitySection(title: "工具", items: caps.tools, kind: "tool")
                        capabilitySection(title: "技能", items: caps.skills, kind: "skill")
                        if let note = caps.note, !note.isEmpty {
                            Text(note)
                                .font(.system(size: 12))  // text-caption
                                .foregroundStyle(ToolsPalette.muted(scheme))
                                .padding(.horizontal, 16)
                        }
                    } else if let error {
                        Text(error)
                            .font(.system(size: 13))
                            .foregroundStyle(ToolsPalette.destructive(scheme))
                            .padding(.horizontal, 16)
                    } else {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 32)
                    }
                    if let error, caps != nil {
                        Text(error)
                            .font(.system(size: 13))
                            .foregroundStyle(ToolsPalette.destructive(scheme))
                            .padding(.horizontal, 16)
                    }
                }
                .padding(.horizontal, 16)  // --settings-margin
                .padding(.vertical, 16)
            }
            .background(ToolsPalette.canvas(scheme))
            .toolbar(.hidden, for: .navigationBar)
            .task { await load() }
            .refreshable { await load() }
        }
    }

    // ReadOnlyRow: title left, muted value right, one SettingsGroup.
    private func modelSection(_ caps: GcCapabilities) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            SectionTitle(title: "模型")
            SettingsGlassCard {
                HStack(spacing: 16) {
                    Text("模型")
                        .font(.system(size: 14, weight: .medium))  // control-label
                        .foregroundStyle(ToolsPalette.foreground(scheme))
                    Spacer(minLength: 0)
                    Text(caps.model)
                        .font(.system(size: 13))                   // text-ui
                        .foregroundStyle(ToolsPalette.muted(scheme))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(minHeight: 60)
            }
        }
    }

    // SettingsFeature: each capability is its own glass card + toggle row.
    @ViewBuilder
    private func capabilitySection(title: String, items: [GcCapability], kind: String) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 20) {
                SectionTitle(title: title)
                VStack(spacing: 12) {
                    ForEach(items) { item in
                        SettingsGlassCard {
                            HStack(spacing: 16) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(ToolsPalette.foreground(scheme))
                                    if let description = item.description, !description.isEmpty {
                                        Text(description)
                                            .font(.system(size: 12))  // text-caption
                                            .foregroundStyle(ToolsPalette.muted(scheme))
                                            .lineLimit(2)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                WebToggle(isOn: item.enabled, label: item.name) { enabled in
                                    setEnabled(kind: kind, item: item, enabled: enabled)
                                }
                                .disabled(toggling.contains("\(kind):\(item.id)"))
                                .opacity(toggling.contains("\(kind):\(item.id)") ? 0.6 : 1)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .frame(minHeight: 60)
                        }
                    }
                }
            }
        }
    }

    private func setEnabled(kind: String, item: GcCapability, enabled: Bool) {
        let key = "\(kind):\(item.id)"
        guard !toggling.contains(key) else { return }
        toggling.insert(key)
        // Optimistic, like the web switch; server payload replaces it.
        applyLocal(kind: kind, id: item.id, enabled: enabled)
        Task {
            defer { toggling.remove(key) }
            do {
                caps = try await APIClient.shared.setCapability(
                    kind: kind, id: item.id, enabled: enabled)
                error = nil
            } catch {
                applyLocal(kind: kind, id: item.id, enabled: item.enabled)
                self.error = error.localizedDescription
            }
        }
    }

    private func applyLocal(kind: String, id: String, enabled: Bool) {
        guard var updated = caps else { return }
        if kind == "tool", let i = updated.tools.firstIndex(where: { $0.id == id }) {
            updated.tools[i].enabled = enabled
        }
        if kind == "skill", let i = updated.skills.firstIndex(where: { $0.id == id }) {
            updated.skills[i].enabled = enabled
        }
        caps = updated
    }

    private func load() async {
        do {
            caps = try await APIClient.shared.capabilities()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}
