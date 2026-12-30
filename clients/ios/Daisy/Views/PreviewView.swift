import SwiftUI
import WebKit

/// In-chat visualization: HTML renders in WKWebView, other documents
/// render as text/markdown source with a share/open affordance.
struct PreviewView: View {
    let name: String
    let path: String
    @Environment(\.dismiss) private var dismiss
    @State private var data: Data?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Group {
                if let data {
                    if name.lowercased().hasSuffix(".html") || name.lowercased().hasSuffix(".htm") {
                        WebView(html: String(data: data, encoding: .utf8) ?? "")
                    } else if let image = UIImage(data: data), isImage {
                        Image(uiImage: image).resizable().scaledToFit()
                    } else {
                        ScrollView {
                            Text(String(data: data, encoding: .utf8) ?? "（二进制文件）")
                                .font(.system(.footnote, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding()
                                .textSelection(.enabled)
                        }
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
                do { data = try await APIClient.shared.previewData(path: path) }
                catch { self.error = error.localizedDescription }
            }
        }
    }

    private var isImage: Bool {
        ["png", "jpg", "jpeg", "gif", "webp"].contains {
            name.lowercased().hasSuffix(".\($0)")
        }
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
