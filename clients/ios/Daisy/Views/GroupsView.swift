import SwiftUI

struct GroupsView: View {
    @EnvironmentObject var state: AppState
    @State private var filter = ""
    @State private var showCreate = false
    @State private var showJoin = false
    @State private var newTitle = ""
    @State private var joinCode = ""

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
                                Text(room.lastMsg ?? "")
                                    .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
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
                    } label: {
                        Image(systemName: "plus.circle.fill").font(.system(size: 22))
                    }
                }
            }
            .refreshable { await state.refreshRooms() }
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
