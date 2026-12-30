import SwiftUI
import PhotosUI

struct RoomView: View {
    @EnvironmentObject var state: AppState
    let room: GcRoom
    var isHome = false
    @State private var messages: [GcMessage] = []
    @State private var draft = ""
    @State private var sending = false
    @State private var preview: PreviewItem?
    @State private var photo: PhotosPickerItem?
    @State private var eventTask: Task<Void, Never>?

    struct PreviewItem: Identifiable {
        var id = UUID()
        var name: String
        var path: String
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                if room.isPrivateAgent { DaisyMark(size: 34) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(room.title).font(.headline)
                    Text(room.isPrivateAgent ? "和 daisy 私聊" : "\(room.members.count) 人")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.ultraThinMaterial)
            Divider()

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 10) {
                        if messages.isEmpty {
                            VStack(spacing: 12) {
                                DaisyMark(size: 64)
                                Text(isHome ? "今天想完成什么？" : "发第一条消息吧")
                                    .font(.title3.bold())
                                if isHome {
                                    ForEach(["帮我做一个网页", "查一下今天的新闻", "记住我喜欢喝美式"], id: \.self) { s in
                                        Button(s) { draft = s }
                                            .buttonStyle(.bordered)
                                    }
                                }
                            }
                            .padding(.top, 60)
                        }
                        ForEach(messages) { message in
                            MessageRow(message: message, mine: message.senderId == state.me?.id) { name, path in
                                preview = PreviewItem(name: name, path: path)
                            }
                            .id(message.id)
                        }
                    }
                    .padding(14)
                }
                .onChange(of: messages.count) { _ in
                    if let last = messages.last {
                        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }

            HStack(spacing: 10) {
                PhotosPicker(selection: $photo, matching: .images) {
                    Image(systemName: "paperclip").font(.system(size: 20))
                }
                TextField(room.isPrivateAgent ? "有问题，随便问" : "发消息… @daisy", text: $draft, axis: .vertical)
                    .lineLimit(1...4)
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
                Button {
                    Task { await send() }
                } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 30))
                }
                .disabled(sending || draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
        .sheet(item: $preview) { item in
            PreviewView(name: item.name, path: item.path)
        }
        .onChange(of: photo) { item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let message = try? await APIClient.shared.uploadFile(
                       roomId: room.id, data: data, filename: "photo.jpg", mime: "image/jpeg") {
                    append(message)
                }
                photo = nil
            }
        }
        .task { await load() }
        .onDisappear { eventTask?.cancel() }
    }

    private func append(_ message: GcMessage) {
        if !messages.contains(where: { $0.id == message.id }) {
            messages.append(message)
            messages.sort { $0.id < $1.id }
        }
    }

    private func load() async {
        messages = (try? await APIClient.shared.messages(roomId: room.id)) ?? []
        await APIClient.shared.markRead(roomId: room.id)
        eventTask?.cancel()
        eventTask = Task {
            await APIClient.shared.streamEvents { event in
                guard let raw = event["message"] as? [String: Any],
                      let data = try? JSONSerialization.data(withJSONObject: raw),
                      let message = try? JSONDecoder().decode(GcMessage.self, from: data),
                      message.roomId == room.id else { return }
                Task { @MainActor in append(message) }
            }
        }
    }

    private func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        sending = true
        defer { sending = false }
        let content = room.isPrivateAgent || text.contains("@daisy") ? text : text
        do {
            let message = try await APIClient.shared.send(roomId: room.id, content: content)
            draft = ""
            append(message)
            // Agent reply arrives over SSE; poll once as a safety net.
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if let fresh = try? await APIClient.shared.messages(roomId: room.id, after: messages.last?.id) {
                fresh.forEach(append)
            }
        } catch {
            state.errorMessage = error.localizedDescription
        }
    }
}

struct MessageRow: View {
    let message: GcMessage
    let mine: Bool
    var onPreview: (String, String) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if mine { Spacer(minLength: 48) }
            if !mine {
                if message.senderName == "daisy" {
                    DaisyMark(size: 30)
                } else {
                    Circle().fill(Color.daisyBlue)
                        .frame(width: 30, height: 30)
                        .overlay(Image(systemName: "person.fill").foregroundStyle(.white).font(.system(size: 14)))
                }
            }
            VStack(alignment: mine ? .trailing : .leading, spacing: 6) {
                if !mine {
                    Text(message.senderName).font(.caption).foregroundStyle(.secondary)
                }
                if message.recalled == true {
                    Text("消息已撤回").font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text(message.displayText)
                        .padding(.horizontal, 13).padding(.vertical, 9)
                        .background(mine ? Color.daisyBlue : Color(.secondarySystemBackground),
                                    in: RoundedRectangle(cornerRadius: 18))
                        .foregroundStyle(mine ? .white : .primary)
                    ForEach(message.previewLinks, id: \.path) { link in
                        Button {
                            onPreview(link.name, link.path)
                        } label: {
                            Label(link.name, systemImage: "eye.fill")
                                .font(.footnote.bold())
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                        }
                    }
                    if let file = message.file {
                        Label("\(file.name) · \(file.size / 1024) KB", systemImage: "doc.fill")
                            .font(.footnote)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                    }
                }
            }
            if !mine { Spacer(minLength: 48) }
        }
    }
}
