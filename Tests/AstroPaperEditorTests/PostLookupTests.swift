import XCTest
@testable import AstroPaperEditor

final class PostLookupTests: XCTestCase {
    func testSummaryMatchesDocumentFields() {
        for text in [
            "No frontmatter",
            "---\ntitle: '한글: 제목'\nfeatured: yes\nslug: 'custom-path'\n---",
            "---\ntitle: >-\n  first line\n  second line\ndescription: |\n  featured: true\n  slug: ignored\n---",
            "---\r\ntitle: \"A \\\"quote\\\"\"\r\nfeatured: true\r\n---",
            "---\ntitle: A\nstray yaml\nfeatured: 1\n---",
            "---\ntitle: missing delimiter"
        ] {
            let full = Frontmatter.parseFrontmatter(from: text, fallbackTitle: "fallback")
            let summary = Frontmatter.postSummary(from: text, fallbackTitle: "fallback")
            XCTAssertEqual(summary.title, full.title)
            XCTAssertEqual(summary.featured, full.featured == true)
            XCTAssertEqual(summary.slug, full.postLinkSlug)
        }
    }

    func testNestedPostsFilteringAndRefresh() async throws {
        let files = BlogFileService()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let blog = files.blogRoot(for: root)
        let folder = blog.appendingPathComponent("기록")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let post = folder.appendingPathComponent("one.md")
        let current = blog.appendingPathComponent("two.md")
        let hidden = blog.appendingPathComponent("_three.md")
        try "---\ntitle: 첫 글\nslug: custom\nfeatured: true\n---\nbody".write(to: post, atomically: true, encoding: .utf8)
        try "body".write(to: current, atomically: true, encoding: .utf8)
        try "body".write(to: hidden, atomically: true, encoding: .utf8)

        let tree = try await files.scan(projectRoot: root, sortOption: .fileName)
        let links = try await files.postLinkDocuments(in: tree, excluding: "two.md")
        XCTAssertEqual(links.map(\.title), ["첫 글"])
        XCTAssertEqual(links.first?.slug, "custom")
        let all = try await files.postLinkDocuments(in: tree, excluding: nil)
        XCTAssertEqual(all.map(\.title), ["첫 글", "two"])
        let url = try XCTUnwrap(URL(string: "https://example.org/posts/%EA%B8%B0%EB%A1%9D/custom/"))
        let id = try await PostLinkService().documentID(for: url, in: all)
        XCTAssertEqual(id, links.first?.id)
        let featured = try await files.featuredDocuments(in: tree)
        XCTAssertEqual(featured.map(\.title), ["첫 글"])
        try "---\ntitle: 변경\nfeatured: false\n---".write(to: post, atomically: true, encoding: .utf8)
        let refreshed = try await files.featuredDocuments(in: tree)
        XCTAssertTrue(refreshed.isEmpty)
    }

    func testCancelledScanStopsBeforeDirectoryRead() async throws {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await BlogFileService().scan(
                projectRoot: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
                sortOption: .fileName
            )
        }
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {}
    }
}
