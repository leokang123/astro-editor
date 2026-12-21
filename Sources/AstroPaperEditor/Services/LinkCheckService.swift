import Foundation
import JavaScriptCore

struct LinkIssue {
    let documentID: String
    let path: String
    let location: String
    let target: String
    let isImage: Bool
}

struct LinkCheckService {
    func check(root: URL, tree: [BlogNode], draft: BlogDocument?) async throws -> [LinkIssue] {
        let files = BlogFileService()
        let blog = files.blogRoot(for: root)
        let script = Bundle.main.url(forResource: "link-check.bundle", withExtension: "js", subdirectory: "CodeMirror")
            ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("Resources/CodeMirror/link-check.bundle.js")
        guard let context = JSContext() else { throw CheckError.unavailable }
        context.evaluateScript(try String(contentsOf: script, encoding: .utf8))
        guard let api = context.objectForKeyedSubscript("AstroPaperLinkCheck"),
              !api.isUndefined, context.exception == nil else { throw CheckError.unavailable }

        var posts = Set<String>()
        var candidates: [(LinkIssue, String?)] = []
        for node in files.documentNodes(from: tree) {
            try Task.checkCancellation()
            try autoreleasepool {
                let document: BlogDocument
                if let draft, draft.relativePath == node.relativePath {
                    document = draft
                } else {
                    document = try files.readDocument(at: node.url, blogRoot: blog)
                }
                if !node.url.lastPathComponent.hasPrefix("_"), node.url.pathExtension == "md" {
                    var payload = ["relativePath": node.relativePath]
                    payload["slug"] = document.frontmatter.postLinkSlug
                    guard let path = api.invokeMethod("postLinkPath", withArguments: [payload])?.toString(),
                          let decoded = path.removingPercentEncoding, context.exception == nil else {
                        throw CheckError.unavailable
                    }
                    posts.insert(decoded)
                }

                func inspect(_ target: String, image: Bool, location: String) {
                    guard !target.hasPrefix("//"), URLComponents(string: target)?.scheme == nil,
                          let raw = target.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "#" || $0 == "?" }).first,
                          !raw.isEmpty else { return }
                    let path = String(raw).removingPercentEncoding ?? String(raw)
                    let issue = LinkIssue(documentID: node.id, path: node.relativePath, location: location, target: target, isImage: image)
                    if !image && path.hasPrefix("/posts/") {
                        let trimmed = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                        if trimmed != "posts" { candidates.append((issue, "/" + trimmed)) }
                        return
                    }
                    guard image || path.lowercased().hasSuffix(".md") else { return }
                    let url: URL
                    if path.hasPrefix("@/") {
                        url = root.appendingPathComponent("src").appendingPathComponent(String(path.dropFirst(2)))
                    } else if path.hasPrefix("/") {
                        url = root.appendingPathComponent("public").appendingPathComponent(String(path.dropFirst()))
                    } else {
                        url = node.url.deletingLastPathComponent().appendingPathComponent(path)
                    }
                    var directory: ObjCBool = false
                    if !FileManager.default.fileExists(atPath: url.standardizedFileURL.path, isDirectory: &directory) || directory.boolValue {
                        candidates.append((issue, nil))
                    }
                }

                if let image = document.frontmatter.ogImage {
                    inspect(image, image: true, location: "ogImage")
                }
                guard let links = api.invokeMethod("references", withArguments: [document.body])?.toArray() as? [[String: Any]],
                      context.exception == nil else { throw CheckError.unavailable }
                for link in links {
                    try Task.checkCancellation()
                    guard let target = link["target"] as? String, let image = link["image"] as? Bool,
                          let line = link["line"] as? Int else { throw CheckError.unavailable }
                    inspect(target, image: image, location: "Body line \(line)")
                }
            }
        }
        return candidates.compactMap { issue, path in
            if let path, posts.contains(path) { return nil }
            return issue
        }
    }

    private enum CheckError: LocalizedError {
        case unavailable
        var errorDescription: String? { "Could not read post links and images." }
    }
}
