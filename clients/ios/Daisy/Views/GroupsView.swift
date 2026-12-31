import SwiftUI

struct GroupsView: View {
    @EnvironmentObject var state: AppState
    @State private var filter = ""
    @State private var showCreate = false
    @State private var showJoin = false
    @State private var newTitle = ""
    @State private var joinCode = ""
    @State private var showDmPicker = false

    var body: some View {
        NavigationStack {
            List {
                ForEach(state.groupRooms.filter {
                    filter.isEmpty || $0.title.localizedCaseInsensitiveContains(filter)
                }) { room in
                    NavigationLink {
                        RoomView(room: room)
                    } label: {
                        HStack(spacing: 12) {
                            Circle().fill(Color.daisyBlue)
                                .frame(width: 44, height: 44)
                                .overlay(Image(systemName: room.kind == "group" ? "person.2.fill" : "person.fill")
                                    .foregroundStyle(.white))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(room.title).font(.body.weight(room.unread > 0 ? .bold : .regular))
                                Text(lastLine(room))
                                    .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            if room.mentioned == true && room.unread > 0 {
                                Text("@我").font(.caption.bold()).foregroundStyle(.white)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Color.daisyBlue, in: Capsule())
                            }
                            if room.unread > 0 {
                                Text("\(room.unread)").font(.caption.bold()).foregroundStyle(.white)
                                    .padding(.horizontal, 7).padding(.vertical, 2)
                                    .background(Color.daisyBlue, in: Capsule())
                            }
                        }
                    }
                }
            }
            .navigationTitle("群聊")
            .searchable(text: $filter, prompt: "搜索聊天")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { showCreate = true } label: { Label("建群", systemImage: "plus") }
                        Button { showJoin = true } label: { Label("邀请码加入", systemImage: "ticket.fill") }
                        Button { showDmPicker = true } label: { Label("悄悄话", systemImage: "person.fill") }
                    } label: {
                        Image(systemName: "plus.circle.fill").font(.title3).iconHitTarget()
                    }
                    .accessibilityLabel("新建聊天")
                }
            }
            .refreshable { await state.refreshRooms() }
            .sheet(isPresented: $showDmPicker) { DmPickerView().environmentObject(state) }
            .alert("建群", isPresented: $showCreate) {
                TextField("群名", text: $newTitle)
                Button("取消", role: .cancel) {}
                Button("创建") {
                    Task {
                        _ = try? await APIClient.shared.createRoom(title: newTitle)
                        newTitle = ""
                        await state.refreshRooms()
                    }
                }
            }
            .alert("邀请码加入", isPresented: $showJoin) {
                TextField("邀请码", text: $joinCode)
                Button("取消", role: .cancel) {}
                Button("加入") {
                    Task {
                        _ = try? await APIClient.shared.joinRoom(code: joinCode)
                        joinCode = ""
                        await state.refreshRooms()
                    }
                }
            }
        }
    }
}


private func lastLine(_ room: GcRoom) -> String {
    let msg = room.lastMsg ?? ""
    if let sender = room.lastSender, !sender.isEmpty, !msg.isEmpty {
        return "\(sender)：\(msg)"
    }
    return msg
}

struct DmPickerView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var users: [GcUser] = []
    @State private var dmRoom: GcRoom?

    var body: some View {
        NavigationStack {
            List(users.filter { $0.id != state.me?.id }) { user in
                Button {
                    Task {
                        guard let roomId = try? await APIClient.shared.openDm(userId: user.id)
                        else { return }
                        await state.refreshRooms()
                        dmRoom = state.rooms.first { $0.id == roomId }
                    }
                } label: {
                    HStack(spacing: 12) {
                        Circle().fill(Color.daisyBlue).frame(width: 40, height: 40)
                            .overlay(Image(systemName: "person.fill").foregroundStyle(.white))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(user.displayName).foregroundStyle(.primary)
                            Text("@\(user.username)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("悄悄话")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } }
            }
            .sheet(item: $dmRoom) { room in
                NavigationStack { RoomView(room: room) }.environmentObject(state)
            }
            .task { users = (try? await APIClient.shared.users()) ?? [] }
        }
    }
}
