import WebKit
import XCTest
@testable import AstroPaperEditor

final class MarkdownPreviewTests: XCTestCase {
    private func render(_ body: String, title: String = "Title", description: String = "") -> String {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let document = BlogDocument(
            fileURL: root.appendingPathComponent("post.md"),
            relativePath: "post.md",
            frontmatter: .new(title: title, description: description, tags: []),
            body: body
        )
        return MarkdownPreviewHTMLRenderer(document: document, projectRoot: root).html()
    }

    func testSingleLineParagraphUsesItsOwnSourceMarker() {
        let html = render("**한 줄** [링크](/posts/test)\n\n첫째 줄\n둘째 줄")
        XCTAssertTrue(html.contains(#"<p data-source-line="1"><strong>한 줄</strong> <a href="/posts/test">링크</a></p>"#))
        XCTAssertTrue(html.contains(#"data-source-line="3">첫째 줄</span><br>"#))
        XCTAssertTrue(html.contains(#"data-source-line="4">둘째 줄</span>"#))
    }

    @MainActor
    func testSingleLineParagraphKeepsSourcePositionWhenWrapped() async throws {
        let body = String(repeating: "긴 문장이 여러 줄로 보입니다. ", count: 40) + "\n\n" +
            String(repeating: "다음 문단\n\n", count: 40)
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 360, height: 300))
        let result = try await web.callAsyncJavaScript("""
        document.body.innerHTML = html;
        document.body.classList.add("preview-ready");
        \(MarkdownPreviewView.sourcePositionScript)
        const sync = window.astroPaperScrollSync;
        const first = document.querySelector("p[data-source-line]");
        if (first.offsetHeight <= 100) return [];
        return [1.5, 3, 7.25].map(line => {
          sync.scrollToSourcePosition(line);
          return sync.sourcePositionForPageOffset(window.scrollY);
        });
        """, arguments: ["html": render(body)], in: nil, contentWorld: .page)
        let positions = try XCTUnwrap(result as? [Double])
        XCTAssertEqual(positions.count, 3)
        for (actual, expected) in zip(positions, [1.5, 3, 7.25]) {
            XCTAssertEqual(actual, expected, accuracy: 0.1)
        }
    }

    @MainActor
    func testScrollCoordinatesSurviveScrollingAndRefreshOnLayoutChange() async throws {
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 640, height: 400))
        let result = try await web.evaluateJavaScript("""
        document.body.style.margin = "0";
        document.body.innerHTML = '<div data-source-line="1" style="height:400px"></div>' +
          '<div data-source-line="5" style="height:1200px"></div>';
        \(MarkdownPreviewView.sourcePositionScript)
        (() => {
          const first = document.body.firstElementChild;
          const rect = first.getBoundingClientRect.bind(first);
          let reads = 0;
          first.getBoundingClientRect = () => { reads++; return rect(); };
          const sync = window.astroPaperScrollSync;
          const initial = sync.sourcePositionForPageOffset(200);
          sync.scrollToSourcePosition(3);
          const restored = sync.sourcePositionForPageOffset(window.scrollY);
          const beforeResize = reads;
          first.style.height = "800px";
          const resized = sync.sourcePositionForPageOffset(200);
          const second = first.nextElementSibling;
          first.style.height = "400px";
          second.style.height = "1600px";
          first.dispatchEvent(new Event("load"));
          const loaded = sync.sourcePositionForPageOffset(200);
          return [initial, restored, beforeResize, resized, loaded, reads];
        })()
        """)
        XCTAssertEqual(result as? [Int], [3, 3, 1, 2, 3, 3])
    }

    func testPlainAndFormattedKoreanWithEscaping() {
        let html = render(#"한글 📝 & <예시> "따옴표" *강조* **굵게** `코드` [링크](/posts/a)"#)
        XCTAssertTrue(html.contains("한글 📝 &amp; &lt;예시&gt; &quot;따옴표&quot;"))
        XCTAssertTrue(html.contains("<em>강조</em> <strong>굵게</strong> <code>코드</code>"))
        XCTAssertTrue(html.contains(#"<a href="/posts/a">링크</a>"#))
    }

    func testPlainPostSkipsAllExternalAssets() {
        let html = render("# Example\n\n**Bold** and `mermaid` and [link](/posts/test)")
        XCTAssertFalse(html.contains("cdn.jsdelivr.net"))
        XCTAssertTrue(html.contains("<strong>Bold</strong>"))
        XCTAssertTrue(html.contains("data-source-line=\"3\""))
    }

    func testMathDelimitersAndMetadata() {
        for html in [render("$x$"), render("$$\nx\n$$"), render(#"\[x\]"#),
                     render("", title: #"\(x\)"#), render("", description: "$x$")] {
            XCTAssertTrue(html.contains("katex.min.css"))
            XCTAssertTrue(html.contains("katex.min.js"))
            XCTAssertTrue(html.contains("auto-render.min.js"))
            XCTAssertFalse(html.contains("highlight.min.js"))
            XCTAssertFalse(html.contains("mermaid.min.js"))
        }
    }

    func testQuotedDiagramAndRawHTML() {
        for html in [render("> ```Mermaid\n> graph TD\n> A-->B\n> ```"),
                     render("<div class='diagram mermaid'>graph TD</div>")] {
            XCTAssertTrue(html.contains("mermaid.min.js"))
            XCTAssertFalse(html.contains("highlight.min.js"))
            XCTAssertFalse(html.contains("katex.min.js"))
        }
    }

    func testFencedCodeLoadsBothHighlightThemes() {
        let html = render("```swift\nlet a = 1\n```")
        XCTAssertTrue(html.contains("highlight.min.js"))
        XCTAssertTrue(html.contains("github.min.css"))
        XCTAssertTrue(html.contains("github-dark.min.css"))
        XCTAssertFalse(html.contains("mermaid.min.js"))
        XCTAssertFalse(html.contains("katex.min.js"))
    }

    func testMixedPostLoadsAllAssets() {
        let html = render("$x$\n\n```\nexample\n```\n\n```mermaid\ngraph TD\nA-->B\n```")
        XCTAssertTrue(html.contains("highlight.min.js"))
        XCTAssertTrue(html.contains("mermaid.min.js"))
        XCTAssertTrue(html.contains("katex.min.js"))
    }
}
