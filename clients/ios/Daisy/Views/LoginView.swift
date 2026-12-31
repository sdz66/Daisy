import SwiftUI

struct LoginView: View {
    @EnvironmentObject var state: AppState
    @AppStorage("daisy.serverURL") private var serverURL = "https://daisy-shan.duckdns.org"
    @State private var username = ""
    @State private var password = ""
    @State private var displayName = ""
    @State private var registering = false
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Spacer(minLength: 60)
                DaisyMark(size: 84)
                Text("daisy").font(.largeTitle.bold())
                Text(registering ? "创建群聊账号" : "登录群聊账号，和网站密码不是同一个")
                    .font(.subheadline).foregroundStyle(.secondary)
                VStack(spacing: 12) {
                    TextField("服务器地址", text: $serverURL)
                        .textContentType(.URL).keyboardType(.URL).autocapitalization(.none).autocorrectionDisabled()
                    TextField("用户名", text: $username)
                        .textContentType(.username)
                        .autocapitalization(.none).autocorrectionDisabled()
                    if registering {
                        TextField("显示名", text: $displayName)
                    }
                    SecureField("密码", text: $password)
                        .textContentType(registering ? .newPassword : .password)
                        .onSubmit { Task { await submit() } }
                }
                .textFieldStyle(.roundedBorder)
                if let error {
                    Text(error).font(.footnote).foregroundStyle(.red)
                }
                Button {
                    Task { await submit() }
                } label: {
                    if busy { ProgressView() } else { Text(registering ? "注册" : "登录").frame(maxWidth: .infinity) }
                }
                .buttonStyle(.borderedProminent)
                .disabled(busy || username.isEmpty || password.isEmpty)
                Button(registering ? "已有账号？去登录" : "还没有账号？去注册") {
                    registering.toggle(); error = nil
                }
                .font(.footnote)
            }
            .padding(24)
        }
    }

    private func submit() async {
        busy = true; error = nil
        defer { busy = false }
        do {
            let user = registering
                ? try await APIClient.shared.register(username: username, password: password,
                                                      displayName: displayName.isEmpty ? username : displayName)
                : try await APIClient.shared.login(username: username, password: password)
            await state.signedIn(user)
        } catch {
            self.error = error.localizedDescription
        }
    }
}
