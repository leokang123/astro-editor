import WebKit
import XCTest

final class EditorFindTests: XCTestCase {
    @MainActor
    func testFindNavigationReplaceAndClear() async throws {
        let bundle = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/CodeMirror/editor.bundle.js")
        let script = try String(contentsOf: bundle, encoding: .utf8)
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 640, height: 400))
        let result = try await web.evaluateJavaScript("""
        document.body.innerHTML = '<div id="editor"></div>';
        \(script)
        (() => {
          const editor = window.astroPaperEditor;
          editor.setDocument({documentID: "test", text: "한글 Apple 한글 apple 한글"});
          editor.setFindQuery("한글");
          editor.find("한글", -1);
          editor.replaceCurrent("한글", "마지막");
          editor.find("한글", 1);
          editor.replaceCurrent("한글", "두번째");
          const count = editor.replaceAll("apple", "사과");
          editor.setFindQuery("");
          return [count, document.querySelector(".cm-content").textContent,
                  document.querySelectorAll(".cm-searchMatch").length];
        })()
        """)
        let values = try XCTUnwrap(result as? [Any])
        XCTAssertEqual(values[0] as? Int, 2)
        XCTAssertEqual(values[1] as? String, "한글 사과 두번째 사과 마지막")
        XCTAssertEqual(values[2] as? Int, 0)
    }
}
