import SwiftUI
import PhotosUI
import UserNotifications

struct SettingsView: View {
    @EnvironmentObject var state: AppState
    @AppStorage("daisy.serverURL") private var serverURL = "https://daisy-shan.duckdns.org"
    @State private var displayName = ""
    @State private var avatar: UIImage?
    @State private var photo: PhotosPickerItem?
    @State private var confirmLogout = false
    @State private var saved = false

    var body: some View {
        NavigationStack {
            Form {
                Section("个人资料") {
                    HStack(spacing: 14) {
                        if let avatar {
                            Image(uiImage: avatar).resizable().scaledToFill()
                                .frame(width: 56, height: 56).clipShape(Circle())
                        } else {
                            Circle().fill(Color.daisyBlue)
                                .frame(width: 56, height: 56)
                                .overlay(Image(systemName: "person.fill").foregroundStyle(.white)
                                    .font(.title2))
                        }
                        VStack(alignment: .leading) {
                            Text(state.me?.displayName ?? "").font(.headline)
                            Text("@\(state.me?.username ?? "")")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        PhotosPicker(selection: $photo, matching: .images) {
                            Text("换头像")
                        }
                    }
                    TextField("姓名", text: $displayName)
                    Button(saved ? "已保存" : "保存姓名") {
                        Task {
                            if let user = try? await APIClient.shared.updateProfile(displayName: displayName) {
                                state.me = user
                                saved = true
                            }
                        }
                    }
                    .disabled(displayName.isEmpty || displayName == state.me?.displayName)
                }
                Section("服务器") {
                    TextField("后端地址", text: $serverURL)
                        .autocapitalization(.none).autocorrectionDisabled()
                    Text("改地址后重新登录生效").font(.footnote).foregroundStyle(.secondary)
                }
                Section("通知") {
                    Button("开启推送通知") {
                        Task {
                            let center = UNUserNotificationCenter.current()
                            if (try? await center.requestAuthorization(
                                options: [.alert, .sound, .badge])) == true {
                                await MainActor.run {
                                    UIApplication.shared.registerForRemoteNotifications()
                                }
                            }
                        }
                    }
                    Text("后端推送接入后，新消息会通过 APNs 提醒。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section {
                    Button("退出登录", role: .destructive) { confirmLogout = true }
                }
            }
            .navigationTitle("设置")
            .confirmationDialog("退出登录？", isPresented: $confirmLogout) {
                Button("退出", role: .destructive) { Task { await state.signOut() } }
                Button("取消", role: .cancel) {}
            }
            .onAppear {
                displayName = state.me?.displayName ?? ""
                Task {
                    if let id = state.me?.id, let data = await APIClient.shared.avatarData(userId: id) {
                        avatar = UIImage(data: data)
                    }
                }
            }
            .onChange(of: photo) { item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let image = UIImage(data: data),
                       let png = image.pngData(),
                       let user = try? await APIClient.shared.uploadAvatar(png) {
                        avatar = image
                        state.me = user
                    }
                    photo = nil
                }
            }
        }
    }
}
