import WebKit
import XCTest
@testable import AstroPaperEditor

final class DetailsTests: XCTestCase {
    private func render(_ body: String) -> String {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let document = BlogDocument(
            fileURL: root.appendingPathComponent("post.md"),
            relativePath: "post.md",
            frontmatter: .new(title: "Test", description: "", tags: []),
            body: body
        )
        return MarkdownPreviewHTMLRenderer(document: document, projectRoot: root).html()
    }

    func testMarkdownAndSourceLinesInsideDetails() {
        let html = render("""
        <details open>
        <summary>**문제** 1</summary>

        **정답** [이전 글](/posts/test)

        - 예시

        | A | B |
        | --- | --- |
        | 1 | 2 |

        ![Example](diagram.png)
        </details>
        """)
        XCTAssertTrue(html.contains("<details open data-source-line=\"1\">"))
        XCTAssertTrue(html.contains("<summary data-source-line=\"2\"><strong>문제</strong> 1</summary>"))
        XCTAssertTrue(html.contains("data-source-line=\"4\"><strong>정답</strong>"))
        XCTAssertTrue(html.contains("href=\"/posts/test\""))
        XCTAssertTrue(html.contains("<ul"))
        XCTAssertTrue(html.contains("<table"))
        XCTAssertTrue(html.contains("<img"))
        XCTAssertFalse(html.contains("cdn.jsdelivr.net"))
    }

    func testCodeExampleAndInvalidTagsStayLiteral() {
        let html = render("""
        ```html
        <details>
        <summary>Example</summary>
        </details>
        ```
        <details onclick="bad()">
        </details>
        """)
        XCTAssertFalse(html.contains("<details"))
        XCTAssertTrue(html.contains("&lt;summary&gt;Example&lt;/summary&gt;"))
        XCTAssertTrue(html.contains("&lt;details onclick="))
        XCTAssertTrue(html.contains("&lt;/details&gt;"))
    }

    func testUnfinishedSectionKeepsDraftVisibleAndFencedClosingTagLiteral() {
        let html = render("""
        <details>
        <summary>Draft</summary>

        ```html
        </details>
        ```
        **Still visible**
        """)
        XCTAssertTrue(html.contains("<details open>"))
        XCTAssertTrue(html.contains("&lt;/details&gt;"))
        XCTAssertTrue(html.contains("<strong>Still visible</strong>"))
        XCTAssertTrue(html.contains("highlight.min.js"))
    }

    @MainActor
    func testIndividualAndBulkToggleExcludeHiddenSourceLines() async throws {
        let html = render("""
        <details>
        <summary>첫
        질문</summary>

        정답
        <details open><summary>추가 질문</summary>

        중첩 정답
        </details>
        </details>
        <details><summary>다음</summary>답변</details>
        """)
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 640, height: 400))
        let result = try await web.callAsyncJavaScript("""
        document.body.innerHTML = html;
        document.body.classList.add("preview-ready");
        \(MarkdownPreviewView.sourcePositionScript)
        const sync = window.astroPaperScrollSync;
        const outer = document.querySelector("details");
        const summary = outer.querySelector("summary");
        if (summary.textContent !== "첫 질문") return [];
        const measured = [];
        for (const el of document.querySelectorAll("[data-source-line]")) {
          const rect = el.getBoundingClientRect.bind(el);
          el.getBoundingClientRect = () => { measured.push(+el.dataset.sourceLine); return rect(); };
        }
        function lines() {
          measured.length = 0;
          sync.sourcePositionForPageOffset(0);
          return [...measured];
        }
        const initial = lines();
        const toggled = new Promise(resolve => outer.addEventListener("toggle", resolve, {once:true}));
        summary.click();
        await toggled;
        const clicked = lines();
        sync.setAllDetails(false);
        const collapsed = lines();
        sync.setAllDetails(true);
        return [initial, clicked, collapsed, lines(), [document.querySelectorAll("details[open]").length]];
        """, arguments: ["html": html], in: nil, contentWorld: .page)
        let groups = try XCTUnwrap(result as? [[Int]])
        XCTAssertEqual(groups.count, 5)
        guard groups.count == 5 else { return }
        XCTAssertFalse(groups[0].contains(5))
        XCTAssertFalse(groups[0].contains(6))
        XCTAssertTrue(groups[1].contains(5))
        XCTAssertTrue(groups[1].contains(8))
        XCTAssertEqual(groups[0], groups[2])
        XCTAssertTrue(groups[3].contains(8))
        XCTAssertEqual(groups[4], [3])
    }

    @MainActor
    func testInsertWrapsSelectionAndSelectsSummary() async throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/CodeMirror/editor.bundle.js")
        let script = try String(contentsOf: url, encoding: .utf8)
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 640, height: 400))
        let result = try await web.evaluateJavaScript("""
        document.body.innerHTML = '<div id="editor"></div>';
        \(script)
        (() => {
          const editor = window.astroPaperEditor;
          const text = () => Array.from(document.querySelectorAll(".cm-line"), line => line.textContent).join("\\n");
          editor.setDocument({documentID: "empty", text: ""});
          editor.insertDetails();
          const empty = text();
          editor.setDocument({documentID: "wrap", text: "앞 정답 뒤"});
          editor.setFindQuery("정답");
          editor.setFindQuery("");
          editor.insertDetails();
          document.querySelector(".cm-content").dispatchEvent(new KeyboardEvent("keydown", {
            key: "z", code: "KeyZ", metaKey: true, bubbles: true, cancelable: true
          }));
          const undone = text();
          editor.insertDetails();
          editor.insertText("질문");
          return [empty, undone, text()];
        })()
        """)
        let values = try XCTUnwrap(result as? [String])
        XCTAssertEqual(values, [
            "<details>\n<summary>Summary</summary>\n\nContent\n\n</details>",
            "앞 정답 뒤",
            "앞 \n\n<details>\n<summary>질문</summary>\n\n정답\n\n</details>\n\n 뒤"
        ])
        let source = try XCTUnwrap(values.last)
        let afterPreview = try await web.callAsyncJavaScript("""
        const preview = document.createElement("div");
        preview.innerHTML = html;
        preview.querySelector("summary").click();
        if (!preview.querySelector("details[open]")) return null;
        return Array.from(document.querySelectorAll(".cm-line"), line => line.textContent).join("\\n");
        """, arguments: ["html": render(source)], in: nil, contentWorld: .page)
        XCTAssertEqual(afterPreview as? String, source)
    }
}
