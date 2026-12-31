import SwiftUI
import WebKit
import PDFKit
import AVKit

/// In-chat visualization matching the web PreviewCard
/// (webui/src/components/groupchat/PreviewCard.tsx):
/// glass card, radius-control (12), file header row, body below a
/// hairline, kinds html / image / pdf / markdown / csv / code /
/// audio / video / file, 10 MB cap, 60k text cap, expand to a
/// near-full-screen sheet (web: 92dvh dialog).
enum PreviewKind {
    case html, image, pdf, markdown, csv, code, audio, video, file

    static func of(name: String, mime: String = "") -> PreviewKind {
        let ext = (name as NSString).pathExtension.lowercased()
        let codeExts: Set<String> = [
            "py", "js", "ts", "tsx", "jsx", "go", "rs", "java", "c", "h",
            "cpp", "hpp", "css", "json", "yaml", "yml", "toml", "sh", "sql",
            "xml", "ini", "log",
        ]
        if ext == "html" || ext == "htm" || mime == "text/html" { return .html }
        if mime.hasPrefix("image/")
            || ["png", "jpg", "jpeg", "gif", "webp", "svg", "bmp"].contains(ext) { return .image }
        if ext == "pdf" || mime == "application/pdf" { return .pdf }
        if ext == "md" || ext == "markdown" { return .markdown }
        if ext == "csv" || ext == "tsv" { return .csv }
        if mime.hasPrefix("audio/")
            || (["mp3", "wav", "ogg", "m4a", "webm"].contains(ext) && mime.hasPrefix("audio")) {
            return .audio
        }
        if mime.hasPrefix("video/") || ["mp4", "mov"].contains(ext) { return .video }
        if codeExts.contains(ext) || ext == "txt" || mime.hasPrefix("text/") { return .code }
        return .file
    }
}

private let previewMaxBytes = 10 * 1024 * 1024
private let previewMaxTextChars = 60_000

/// Web formatBytes: B / one-decimal KB / one-decimal MB.
func gcFormatBytes(_ size: Int) -> String {
    if size < 1024 { return "\(size) B" }
    if size < 1024 * 1024 { return String(format: "%.1f KB", Double(size) / 1024) }
    return String(format: "%.1f MB", Double(size) / 1024 / 1024)
}

/// Inline preview card rendered inside the message bubble, like web.
/// Loads lazily when it appears (web: IntersectionObserver, 200px margin).
struct PreviewCardView: View {
    let name: String
    var mime: String = ""
    var size: Int? = nil
    let load: () async throws -> Data

    @State private var data: Data?
    @State private var failed = false
    @State private var expanded = false
    @State private var shareItem: ShareItem?
    @State private var player: AVPlayer?

    private var kind: PreviewKind { .of(name: name, mime: mime) }
    private var tooLarge: Bool { (size ?? 0) > previewMaxBytes }
    private var needsBody: Bool { kind != .file }

    struct ShareItem: Identifiable {
        var id = UUID()
        var url: URL
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if needsBody {
                Divider().opacity(0.5)
                bodyContent(full: false)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .padding(.top, 6)
        .task { await loadIfNeeded() }
        .onDisappear { player?.pause() }
        .sheet(isPresented: $expanded) {
            NavigationStack {
                ScrollView {
                    bodyContent(full: true)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Color.primary.opacity(0.12), lineWidth: 0.5))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .padding(12)
                }
                .navigationTitle(name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("完成") { expanded = false }
                    }
                }
            }
            .presentationDetents([.large])
        }
        .sheet(item: $shareItem) { item in
            ShareSheet(url: item.url)
        }
    }

    // Web header: px-2.5 py-1.5, 16pt file icon, label-medium name
    // truncated, micro size at 60%, 14pt icon buttons (expand/open/download).
    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "doc")
                .font(.system(size: 16))
                .opacity(0.8)
            Text(name)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 4)
            if let size {
                Text(gcFormatBytes(size))
                    .font(.system(size: 11, weight: .medium))
                    .opacity(0.6)
            }
            if needsBody && !tooLarge {
                headerButton("arrow.up.left.and.arrow.down.right", label: "展开预览") {
                    expanded = true
                }
            }
            // Web's open-in-new-window + download both map to the iOS
            // share sheet (open in app / save to Files).
            headerButton("square.and.arrow.up", label: "打开或保存") {
                Task { await prepareShare() }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    private func headerButton(
        _ icon: String, label: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 14))
                .frame(width: 28, height: 28)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    @ViewBuilder
    private func bodyContent(full: Bool) -> some View {
        if tooLarge {
            stateText("文件太大无法预览")
        } else if failed {
            stateText("预览不可用")
        } else if let data {
            PreviewBody(name: name, kind: kind, data: data, full: full, player: $player)
        } else {
            stateText("预览加载中…")
        }
    }

    private func stateText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .opacity(0.7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 16)
    }

    private func loadIfNeeded() async {
        guard needsBody, !tooLarge, data == nil, !failed else { return }
        do {
            let loaded = try await load()
            if loaded.count > previewMaxBytes {
                failed = true
                return
            }
            data = loaded
            if kind == .audio || kind == .video {
                player = makePlayer(data: loaded)
            }
        } catch {
            failed = true
        }
    }

    private func makePlayer(data: Data) -> AVPlayer {
        let ext = (name as NSString).pathExtension
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("preview-\(UUID().uuidString).\(ext.isEmpty ? "bin" : ext)")
        try? data.write(to: url)
        return AVPlayer(url: url)
    }

    private func prepareShare() async {
        if data == nil, !tooLarge {
            data = try? await load()
        }
        guard let data else {
            failed = true
            return
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try? data.write(to: url)
        shareItem = ShareItem(url: url)
    }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// Card body at web heights: html 256, pdf 288, image/video/csv/code
/// max 288, markdown max 320; expanded 78dvh.
private struct PreviewBody: View {
    let name: String
    let kind: PreviewKind
    let data: Data
    let full: Bool
    @Binding var player: AVPlayer?

    private var text: String {
        let raw = String(data: data, encoding: .utf8) ?? "（二进制文件）"
        return raw.count > previewMaxTextChars
            ? String(raw.prefix(previewMaxTextChars)) + "\n…" : raw
    }

    var body: some View {
        switch kind {
        case .html:
            WebView(html: String(data: data, encoding: .utf8) ?? "")
                .frame(height: full ? 640 : 256)
                .background(Color.white)
        case .pdf:
            if let doc = PDFDocument(data: data) {
                PDFKitView(document: doc)
                    .frame(height: full ? 640 : 288)
                    .background(Color.white)
            } else { unavailable }
        case .image:
            if let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: full ? 640 : 288)
            } else { unavailable }
        case .audio:
            if let player {
                VideoPlayer(player: player).frame(height: 40)
            } else { unavailable }
        case .video:
            if let player {
                VideoPlayer(player: player)
                    .frame(maxWidth: .infinity, maxHeight: full ? 640 : 288)
            } else { unavailable }
        case .markdown:
            ScrollView {
                Text(markdownAttributed)
                    .font(.system(size: 14))
                    .lineSpacing(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .textSelection(.enabled)
            }
            .frame(maxHeight: full ? 640 : 320)
        case .csv:
            CsvTable(text: text, full: full)
        case .code:
            ScrollView([.horizontal, .vertical]) {
                Text(text)
                    .font(.system(size: 11, design: .monospaced))
                    .lineSpacing(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .textSelection(.enabled)
            }
            .frame(maxHeight: full ? 640 : 288)
        case .file:
            EmptyView()
        }
    }

    private var unavailable: some View {
        Text("预览不可用")
            .font(.system(size: 12, weight: .medium))
            .opacity(0.7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 16)
    }

    private var markdownAttributed: AttributedString {
        (try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }
}

/// Web CsvTable: header row semibold on card, zebra rows, micro text,
/// px-2.5 py-1 cells, first 101 lines, quotes stripped.
private struct CsvTable: View {
    let text: String
    let full: Bool

    var body: some View {
        let delimiter: Character =
            text.contains("\t") && !(text.split(separator: "\n").first?.contains(",") ?? false)
            ? "\t" : ","
        let rows = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: "\n").prefix(101).map { line in
                line.split(separator: delimiter, omittingEmptySubsequences: false).map {
                    $0.trimmingCharacters(in: .whitespaces)
                        .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                }
            }
        ScrollView([.horizontal, .vertical]) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                            Text(cell)
                                .font(.system(size: 11, weight: index == 0 ? .semibold : .medium))
                                .lineLimit(1)
                                .padding(.horizontal, 10)
                                .padding(.vertical, index == 0 ? 6 : 4)
                        }
                    }
                    .background(
                        index == 0
                            ? Color(.systemBackground)
                            : (index % 2 == 1 ? Color.primary.opacity(0.03) : Color.clear))
                    if index == 0 { Divider().opacity(0.6) }
                }
            }
        }
        .frame(maxHeight: full ? 640 : 288)
    }
}

/// Full-screen preview sheet (kept for callers that open a workspace
/// file directly); body matches the expanded card.
struct PreviewView: View {
    let name: String
    let path: String
    @Environment(\.dismiss) private var dismiss
    @State private var data: Data?
    @State private var error: String?
    @State private var player: AVPlayer?

    private var kind: PreviewKind { .of(name: name) }

    var body: some View {
        NavigationStack {
            Group {
                if let data {
                    ScrollView {
                        PreviewBody(name: name, kind: kind, data: data,
                                    full: true, player: $player)
                    }
                } else if let error {
                    Text(error).foregroundStyle(.red).padding()
                } else {
                    ProgressView()
                }
            }
            .navigationTitle(name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .task {
                do {
                    data = try await APIClient.shared.previewData(path: path)
                    if kind == .audio || kind == .video, let data {
                        let ext = (name as NSString).pathExtension
                        let url = FileManager.default.temporaryDirectory
                            .appendingPathComponent(
                                "preview-\(UUID().uuidString).\(ext.isEmpty ? "bin" : ext)")
                        try? data.write(to: url)
                        player = AVPlayer(url: url)
                    }
                } catch {
                    self.error = error.localizedDescription
                }
            }
            .onDisappear { player?.pause() }
        }
    }
}

struct PDFKitView: UIViewRepresentable {
    let document: PDFDocument
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.document = document
        view.autoScales = true
        return view
    }
    func updateUIView(_ view: PDFView, context: Context) {
        view.document = document
    }
}

struct WebView: UIViewRepresentable {
    let html: String
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        return WKWebView(frame: .zero, configuration: config)
    }
    func updateUIView(_ webView: WKWebView, context: Context) {
        webView.loadHTMLString(html, baseURL: nil)
    }
}
