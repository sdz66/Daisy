import SwiftUI

/// Login / register mirroring the web groupchat `AuthForm`
/// (webui/src/components/groupchat/GroupChatView.tsx): centred card
/// (max-w-sm, rounded-modal, p-6), 56pt mark, 群聊 title, labelled
/// pill fields, full-width primary + ghost toggle. The server-address
/// field is iOS-only (the web form is same-origin). Field/button
/// height is 44pt (HIG) instead of the web 40pt.
struct LoginView: View {
    @EnvironmentObject var state: AppState
    @AppStorage("daisy.serverURL") private var serverURL = "https://daisy-shan.duckdns.org"
    @State private var username = ""
    @State private var password = ""
    @State private var displayName = ""
    @State private var registering = false
    @State private var busy = false
    @State private var error: String?
    @FocusState private var focused: Field?

    private enum Field { case server, username, displayName, password }

    var body: some View {
        ScrollView {
            VStack {
                Spacer(minLength: 32)
                card
                Spacer(minLength: 32)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16) // web px-4 py-8
        }
        .background(DaisyDS.background)
        .scrollDismissesKeyboard(.interactively)
    }

    private var card: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) { // web gap-2, mb-5
                DaisyMark(size: 56) // web h-14 w-14
                Text("群聊")
                    .font(DaisyType.title) // text-title 20 semibold
                    .foregroundStyle(DaisyDS.foreground)
                Text(registering ? "注册群聊账号（和网站密码不是同一个）"
                                 : "这是群聊账号，和网站密码不是同一个")
                    .font(DaisyType.uiLabel)
                    .foregroundStyle(DaisyDS.mutedForeground)
                    .multilineTextAlignment(.center)
            }
            .padding(.bottom, 20)

            VStack(spacing: 12) { // web gap-3
                field(.username, label: "用户名",
                      hint: registering ? "2-32 位字母/数字/._-" : nil) {
                    TextField("", text: $username)
                        .textContentType(.username)
                        .autocapitalization(.none)
                        .autocorrectionDisabled()
                        .focused($focused, equals: .username)
                        .submitLabel(.next)
                        .onSubmit { focused = registering ? .displayName : .password }
                }
                if registering {
                    field(.displayName, label: "显示名", hint: nil) {
                        TextField("", text: $displayName)
                            .textContentType(.name)
                            .focused($focused, equals: .displayName)
                            .submitLabel(.next)
                            .onSubmit { focused = .password }
                    }
                }
                field(.password, label: "密码", hint: registering ? "至少 6 位" : nil) {
                    SecureField("", text: $password)
                        .textContentType(registering ? .newPassword : .password)
                        .focused($focused, equals: .password)
                        .submitLabel(.go)
                        .onSubmit { Task { await submit() } }
                }
                field(.server, label: "服务器地址", hint: nil) {
                    TextField("", text: $serverURL)
                        .textContentType(.URL)
                        .keyboardType(.URL)
                        .autocapitalization(.none)
                        .autocorrectionDisabled()
                        .focused($focused, equals: .server)
                }

                if let error {
                    Text(error)
                        .font(DaisyType.uiLabel)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityAddTraits(.isStaticText)
                }

                Button {
                    Task { await submit() }
                } label: {
                    if busy {
                        ProgressView().tint(.white)
                    } else {
                        Text(registering ? "注册" : "登录")
                    }
                }
                .buttonStyle(DaisyPrimaryButtonStyle())
                .disabled(busy || username.trimmingCharacters(in: .whitespaces).isEmpty
                          || password.isEmpty)
                .padding(.top, 4) // web mt-1

                Button(registering ? "已有账号？去登录" : "还没有账号？去注册") {
                    registering.toggle()
                    error = nil
                }
                .font(DaisyType.controlLabel)
                .foregroundStyle(DaisyDS.foreground)
                .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .padding(24) // web p-6
        .frame(maxWidth: 384) // web max-w-sm
        .background(DaisyDS.card, in: RoundedRectangle(
            cornerRadius: DaisyDS.Radius.modal, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: DaisyDS.Radius.modal, style: .continuous)
            .stroke(DaisyDS.border, lineWidth: 0.5)) // web border-border/60
        .shadow(color: .black.opacity(0.06), radius: 8, y: 2) // web shadow-sm
    }

    /// Web label + Input: 12pt medium label, gap-1, pill field
    /// (rounded-full, px-4, 14pt text), accent focus ring.
    private func field<Content: View>(_ id: Field, label: String, hint: String?,
                                      @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(DaisyType.uiLabel)
                .foregroundStyle(DaisyDS.foreground)
            content()
                .font(DaisyType.uiBody)
                .foregroundStyle(DaisyDS.foreground)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(Color.primary.opacity(0.04), in: Capsule())
                .overlay(Capsule().stroke(focused == id ? DaisyDS.accent : DaisyDS.border,
                                          lineWidth: focused == id ? 1.5 : 0.5))
            if let hint {
                Text(hint)
                    .font(DaisyType.uiMicro)
                    .foregroundStyle(DaisyDS.mutedForeground)
            }
        }
    }

    private func submit() async {
        let name = username.trimmingCharacters(in: .whitespaces)
        guard !busy, !name.isEmpty, !password.isEmpty else { return }
        busy = true
        error = nil
        defer { busy = false }
        do {
            let user = registering
                ? try await APIClient.shared.register(
                    username: name, password: password,
                    displayName: displayName.trimmingCharacters(in: .whitespaces).isEmpty
                        ? name : displayName.trimmingCharacters(in: .whitespaces))
                : try await APIClient.shared.login(username: name, password: password)
            await state.signedIn(user)
        } catch {
            self.error = error.localizedDescription
        }
    }
}
