import SwiftUI

struct LinkCheckSheet: View {
    @ObservedObject var store: BlogStore
    @State private var issues: [LinkIssue] = []
    @State private var isChecking = true
    @State private var errorMessage: String?
    @State private var refreshID = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Check Links & Images").font(.title2.bold())
                Spacer()
                Button("Check Again") { refreshID += 1 }.disabled(isChecking)
            }
            Text("Checks posts in the sidebar, including unsaved changes to the current post. External URLs are skipped.")
                .font(.callout).foregroundStyle(.secondary)
            if isChecking {
                ProgressView("Checking posts…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage {
                Text(errorMessage).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if issues.isEmpty {
                Label("No missing posts or local images found", systemImage: "checkmark.circle")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(issues.indices, id: \.self) { index in
                    let issue = issues[index]
                    Button {
                        store.activeSheet = nil
                        store.selectNode(id: issue.documentID)
                    } label: {
                        HStack {
                            Image(systemName: issue.isImage ? "photo" : "link")
                            VStack(alignment: .leading, spacing: 3) {
                                Text(issue.target).lineLimit(1).truncationMode(.middle)
                                Text("\(issue.path) · \(issue.location)").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                        }.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Open \(issue.path) — \(issue.target)")
                }
            }
            HStack {
                if !isChecking && errorMessage == nil {
                    Text("\(issues.filter { !$0.isImage }.count) broken links · \(issues.filter(\.isImage).count) missing images")
                        .font(.callout)
                }
                Spacer()
                Button(isChecking ? "Cancel" : "Done") { store.activeSheet = nil }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 600, height: 440)
        .task(id: refreshID) {
            isChecking = true
            errorMessage = nil
            do {
                let result = try await store.checkLinks()
                try Task.checkCancellation()
                issues = result
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = error.localizedDescription
            }
            isChecking = false
        }
    }
}
