import XCTest
@testable import AstroPaperEditor

final class LinkCheckTests: XCTestCase {
    func testLocalReferencesSlugsAndDrafts() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let files = BlogFileService()
        let blog = files.blogRoot(for: root)
        try FileManager.default.createDirectory(at: blog, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let post = blog.appendingPathComponent("a.md")
        try "saved".write(to: post, atomically: true, encoding: .utf8)
        try "---\ntitle: B\nslug: custom\n---\n".write(to: blog.appendingPathComponent("b.md"), atomically: true, encoding: .utf8)
        for path in ["public/cover.png", "src/assets/photo 1.jpg", "src/data/blog/sub/test.png"] {
            let file = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: file)
        }
        try "본문".write(to: blog.appendingPathComponent("한글.md"), atomically: true, encoding: .utf8)
        let tree = try await files.scan(projectRoot: root, sortOption: .fileName)
        var draft = try files.readDocument(at: post, blogRoot: blog)
        draft.frontmatter.ogImage = "/missing.jpg"
        draft.body = """
        [ok](/posts/custom/?key=1#part) [ok](b.md) [한글](/posts/%ED%95%9C%EA%B8%80) [bad](/posts/absent/)
        ![one](/cover.png) ![two](@/assets/photo%201.jpg) ![three](./sub/test.png)
        ![external](https://example.com/x.png) [skip](#intro) ![skip](//example.com/image)
        `![](ignore.png)` [bad](other.md)
        ```md
        ![example](ignore.png)
        ```

        <img src="missing.png">

        ![logo][ref]

        [ref]: ./bad.png
        """
        let issues = try await LinkCheckService().check(root: root, tree: tree, draft: draft)
        XCTAssertEqual(issues.map(\.target), ["/missing.jpg", "/posts/absent/", "other.md", "missing.png", "./bad.png"])
        XCTAssertEqual(issues.map(\.isImage), [true, false, false, true, true])
        XCTAssertEqual(issues.first?.documentID, "document:a.md")
        XCTAssertEqual(issues.last?.location, "Body line 11")
        let saved = try await LinkCheckService().check(root: root, tree: tree, draft: nil)
        XCTAssertTrue(saved.isEmpty)
    }
}
