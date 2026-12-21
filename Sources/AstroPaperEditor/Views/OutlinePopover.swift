import SwiftUI
import WebKit

struct DocumentOutline {
    let documentID: String
    let mode: EditorMode
    weak var webView: WKWebView?

    private var bridge: String {
        mode == .edit ? "window.astroPaperEditor" : "window.astroPaperScrollSync"
    }

    struct Heading: Identifiable {
        let id: Int
        let level: Int
        let title: String
    }

    @MainActor
    func headings() async throws -> [Heading] {
        let result = try await webView?.evaluateJavaScript("\(bridge).headings()")
        return (result as? [[String: Any]] ?? []).compactMap { item in
            guard let line = item["line"] as? Int, let level = item["level"] as? Int,
                  let title = item["title"] as? String else { return nil }
            return Heading(id: line, level: level, title: title)
        }
    }

    @MainActor
    func jump(to heading: Heading) {
        webView?.evaluateJavaScript("\(bridge).jumpToHeading(\(heading.id))")
    }
}

struct OutlinePopover: View {
    let outline: DocumentOutline
    @Environment(\.dismiss) private var dismiss
    @State private var headings: [DocumentOutline.Heading]?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Table of Contents").font(.headline)
            Divider()
            if let headings {
                if headings.isEmpty {
                    Text("No headings in this post.").foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(headings) { heading in
                                Button {
                                    dismiss()
                                    outline.jump(to: heading)
                                } label: {
                                    Text(heading.title)
                                        .fontWeight(heading.level == 1 ? .semibold : .regular)
                                        .multilineTextAlignment(.leading)
                                        .lineLimit(2)
                                        .padding(.leading, CGFloat(heading.level - 1) * 12)
                                        .padding(.vertical, 5)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help("\(heading.title) · Line \(heading.id)")
                            }
                        }
                    }
                    .frame(height: min(360, CGFloat(headings.count) * 36))
                }
            } else if failed {
                Text("Could not load headings.").foregroundStyle(.secondary)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .padding(14)
        .frame(width: 320)
        .task {
            do {
                headings = try await outline.headings()
            } catch {
                failed = true
            }
        }
    }
}
