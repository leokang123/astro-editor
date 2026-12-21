import WebKit
import XCTest
@testable import AstroPaperEditor

final class OutlineTests: XCTestCase {
    @MainActor
    func testLiveEditorSkipsFencesAndJumpsToDuplicateByLine() async throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/CodeMirror/editor.bundle.js")
        let script = try String(contentsOf: url, encoding: .utf8)
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 640, height: 400))
        _ = try await web.evaluateJavaScript("""
        document.body.innerHTML = '<div id="editor"></div>';
        \(script)
        window.astroPaperEditor.setDocument({documentID:"test", text:""});
        window.astroPaperEditor.insertText("# 제목\\n```md\\n## code\\n```\\n$$\\n# math\\n$$\\n### 제목");
        """)
        let outline = DocumentOutline(documentID: "test", mode: .edit, webView: web)
        let headings = try await outline.headings()
        XCTAssertEqual(headings.map(\.id), [1, 8])
        XCTAssertEqual(headings.map(\.level), [1, 3])
        XCTAssertEqual(headings.map(\.title), ["제목", "제목"])
        outline.jump(to: try XCTUnwrap(headings.last))
        let result = try await web.evaluateJavaScript("""
        window.astroPaperEditor.insertText("target ");
        Array.from(document.querySelectorAll(".cm-line"), el => el.textContent).at(-1)
        """)
        XCTAssertEqual(result as? String, "target ### 제목")
    }

    @MainActor
    func testPreviewRevealsOnlyTargetAncestors() async throws {
        let root = FileManager.default.temporaryDirectory
        let document = BlogDocument(
            fileURL: root.appendingPathComponent("test.md"), relativePath: "test.md",
            frontmatter: .new(title: "Post", description: "", tags: []),
            body: """
            # First
            <details><summary>Outer</summary>
            <details><summary>Inner</summary>
            ## **정답**
            </details>
            </details>
            <details><summary>Other</summary>
            </details>
            """
        )
        let html = MarkdownPreviewHTMLRenderer(document: document, projectRoot: root).html()
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 640, height: 400))
        _ = try await web.callAsyncJavaScript("""
        document.body.innerHTML = html;
        \(MarkdownPreviewView.sourcePositionScript)
        """, arguments: ["html": html], in: nil, contentWorld: .page)
        let outline = DocumentOutline(documentID: "test", mode: .preview, webView: web)
        let headings = try await outline.headings()
        XCTAssertEqual(headings.map(\.title), ["First", "정답"])
        XCTAssertEqual(headings.map(\.id), [1, 4])
        outline.jump(to: try XCTUnwrap(headings.last))
        let result = try await web.evaluateJavaScript("Array.from(document.querySelectorAll('details'), el => el.open)")
        XCTAssertEqual(result as? [Bool], [true, true, false])
    }
}
