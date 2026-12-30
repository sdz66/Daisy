import SwiftUI
import WebKit
import PDFKit
import AVKit

/// In-chat visualization matching the web PreviewCard kinds:
/// html / image / pdf / markdown / csv / code / audio / video / file.
struct PreviewView: View {
    let name: String
    let path: String
    @Environment(\.dismiss) private var dismiss
    @State private var data: Data?
    @State private var error: String?
    @State private var player: AVPlayer?

    private var ext: String { (name as NSString).pathExtension.lowercased() }
    private var kind: String {
        switch ext {
        case "html", "htm": return "html"
        case "png", "jpg", "jpeg", "gif", "webp", "bmp": return "image"
        case "pdf": return "pdf"
        case "md", "markdown": return "markdown"
        case "csv", "tsv": return "csv"
        case "mp3", "wav", "ogg", "m4a", "aac": return "audio"
        case "mp4", "mov": return "video"
        default: return "code"
        }
    }
    private var text: String { String(data: data ?? Data(), encoding: .utf8) ?? "（二进制文件）" }

    var body: some View {
        NavigationStack {
            Group {
                if let data {
                    content(data)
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
                    if kind == "audio" || kind == "video", let data {
                        let url = FileManager.default.temporaryDirectory
                            .appendingPathComponent("preview-\(UUID().uuidString).\(ext)")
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

    @ViewBuilder
    private func content(_ data: Data) -> some View {
        switch kind {
        case "html":
            WebView(html: String(data: data, encoding: .utf8) ?? "")
        case "image":
            if let image = UIImage(data: data) {
                ScrollView([.horizontal, .vertical]) {
                    Image(uiImage: image).resizable().scaledToFit()
                }
            } else { Text("图片加载失败").foregroundStyle(.secondary) }
        case "pdf":
            if let doc = PDFDocument(data: data) {
                PDFKitView(document: doc)
            } else { Text("PDF 加载失败").foregroundStyle(.secondary) }
        case "markdown":
            ScrollView {
                Text(markdownAttributed)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding().textSelection(.enabled)
            }
        case "csv":
            csvTable
        case "audio", "video":
            if let player {
                VideoPlayer(player: player).frame(minHeight: 240)
            } else { ProgressView() }
        default:
            ScrollView {
                Text(text)
                    .font(.system(.footnote, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding().textSelection(.enabled)
            }
        }
    }

    private var markdownAttributed: AttributedString {
        (try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .full))) ?? AttributedString(text)
    }

    private var csvTable: some View {
        let separator: Character = ext == "tsv" ? "\t" : ","
        let rows = text.split(separator: "\n").prefix(200).map {
            $0.split(separator: separator, omittingEmptySubsequences: false).map(String.init)
        }
        return ScrollView([.horizontal, .vertical]) {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                            Text(cell)
                                .font(index == 0 ? .footnote.bold() : .footnote)
                                .lineLimit(1)
                        }
                    }
                    if index == 0 { Divider() }
                }
            }.padding()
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
