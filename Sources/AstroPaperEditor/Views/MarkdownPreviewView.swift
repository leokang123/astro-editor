import AppKit
import SwiftUI
import WebKit

struct MarkdownPreviewView: NSViewRepresentable {
    typealias DetailsToggle = (Bool) -> Void

    let document: BlogDocument
    let projectRoot: URL
    let sourcePosition: Double
    let isActive: Bool
    var onSourcePositionChange: (Double) -> Void
    var onOpenPostLink: (URL) -> Void
    var onPreviewReady: (DetailsToggle?, WKWebView?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onSourcePositionChange: onSourcePositionChange, onOpenPostLink: onOpenPostLink, onPreviewReady: onPreviewReady)
    }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(context.coordinator.resourceSchemeHandler, forURLScheme: "astro-paper-resource")
        configuration.userContentController.add(context.coordinator, name: "sourcePosition")
        configuration.userContentController.add(context.coordinator, name: "previewReady")
        configuration.userContentController.add(context.coordinator, name: "openPostLink")
        configuration.userContentController.addUserScript(WKUserScript(
            source: Self.postLinkNavigationScript,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        ))
        configuration.userContentController.addUserScript(WKUserScript(
            source: Self.sourcePositionScript,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        ))
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.setValue(false, forKey: "drawsBackground")
        webView.navigationDelegate = context.coordinator
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        let previousSourcePosition = context.coordinator.sourcePosition
        let didChangeActiveState = context.coordinator.isActive != isActive
        context.coordinator.sourcePosition = sourcePosition
        context.coordinator.isActive = isActive
        context.coordinator.onSourcePositionChange = onSourcePositionChange
        context.coordinator.onOpenPostLink = onOpenPostLink
        context.coordinator.onPreviewReady = onPreviewReady
        // Keep the loaded document as the comparison point until Preview is requested.
        guard isActive else {
            if didChangeActiveState {
                context.coordinator.cancelRender()
                context.coordinator.setPreviewActive(false, in: webView)
            }
            return
        }
        context.coordinator.resourceSchemeHandler.projectRoot = projectRoot.standardizedFileURL
        let metadataKey = [
            document.fileURL.path,
            document.frontmatter.title,
            document.frontmatter.description
        ].joined(separator: "\u{1F}")

        guard context.coordinator.metadataKey != metadataKey || context.coordinator.body != document.body else {
            guard !context.coordinator.isLoading else { return }
            if didChangeActiveState {
                context.coordinator.setPreviewActive(true, in: webView)
                context.coordinator.scrollToSourcePosition(in: webView)
                return
            }
            if previousSourcePosition != sourcePosition {
                if context.coordinator.didReportSourcePosition(sourcePosition) {
                    context.coordinator.clearReportedSourcePosition()
                } else {
                    context.coordinator.scrollToSourcePosition(in: webView)
                }
            }
            return
        }
        context.coordinator.metadataKey = metadataKey
        context.coordinator.body = document.body

        let coordinator = context.coordinator
        coordinator.renderTask?.cancel()
        let renderer = MarkdownPreviewHTMLRenderer(document: document, projectRoot: projectRoot)
        coordinator.renderTask = Task { @MainActor [weak coordinator, weak webView, projectRoot] in
            let html = await renderer.renderPreview()
            guard !Task.isCancelled, let coordinator, let webView else { return }
            coordinator.renderTask = nil
            coordinator.navigation = webView.loadHTMLString(html, baseURL: projectRoot)
        }
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        coordinator.cancelRender()
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "sourcePosition")
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "previewReady")
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "openPostLink")
    }

    static let postLinkNavigationScript = """
    document.addEventListener("click", event => {
      const anchor = event.target.closest?.("a[href]");
      if (!anchor) return;
      const url = new URL(anchor.href, document.baseURI);
      if (url.protocol !== "file:" || !url.pathname.startsWith("/posts/")) return;
      event.preventDefault();
      const position = window.astroPaperScrollSync?.sourcePositionForPageOffset(window.scrollY);
      if (position != null) {
        window.webkit.messageHandlers.sourcePosition.postMessage(position);
      }
      window.webkit.messageHandlers.openPostLink.postMessage(url.href);
    });
    """

    static let sourcePositionScript = """
    (() => {
      var scheduled = false;
      var lastReportTime = 0;
      var pendingReportTimer = 0;
      var resizeReportTimer = 0;
      var isActive = false;
      var isRestoring = false;
      var isResizing = false;
      var restoreToken = 0;
      const canReport = () => isActive && !isRestoring && !isResizing;
      window.astroPaperScrollSync = (() => {
        let cachedEntries = null;
        const invalidatePositions = () => { cachedEntries = null; };
        new ResizeObserver(invalidatePositions).observe(document.body);
        document.addEventListener("load", invalidatePositions, true);
        document.fonts.addEventListener("loadingdone", invalidatePositions);
        Promise.resolve(window.previewEnhancementsReady).then(invalidatePositions, invalidatePositions);
        const details = document.querySelectorAll("details");
        const markerSelector = details.length
          ? "[data-source-line]:not(details:not([open]) > :not(summary), details:not([open]) > :not(summary) *)"
          : "[data-source-line]";
        const setAllDetails = open => {
          endRestore();
          for (const element of details) {
            if (element.open !== open) element.open = open;
          }
          invalidatePositions();
        };
        if (details.length) {
          document.addEventListener("toggle", event => {
            if (event.target.tagName !== "DETAILS") return;
            invalidatePositions();
            scheduleReport();
          }, true);
        }
        const clampedProgress = value => Math.max(0, Math.min(1, value));
        // Cache page coordinates, not viewport rectangles that change on every scroll.
        const sourceEntries = () => {
          const width = document.body.offsetWidth;
          const height = document.body.offsetHeight;
          if (cachedEntries && cachedEntries.width === width && cachedEntries.height === height) {
            return cachedEntries.entries;
          }
          const scrollY = window.scrollY;
          const byLine = new Map();
          for (const element of document.querySelectorAll(markerSelector)) {
            const line = Number(element.dataset.sourceLine || "1");
            if (!Number.isFinite(line)) continue;
            const rect = element.getBoundingClientRect();
            if (rect.height <= 0 || rect.width <= 0) continue;
            const existing = byLine.get(line);
            if (!existing || rect.height < existing.height) {
              byLine.set(line, { element, line, top: scrollY + rect.top, height: rect.height });
            }
          }
          const entries = Array.from(byLine.values());
          cachedEntries = { width, height, entries };
          return entries;
        };
        const isCollapsedSummary = entry =>
          entry.element.tagName === "SUMMARY" && !entry.element.parentElement.open;
        const sourcePositionForPageOffset = offset => {
          const entries = sourceEntries();
          if (!entries.length) return null;
          let previous = null;
          let next = null;
          for (const entry of entries) {
            if (entry.top <= offset) {
              previous = entry;
            } else {
              next = entry;
              break;
            }
          }
          if (!previous) return entries[0].line;
          if (isCollapsedSummary(previous)) return previous.line;
          if (next && next.line !== previous.line) {
            const height = next.top - previous.top;
            const progress = height > 0 ? clampedProgress((offset - previous.top) / height) : 0;
            return previous.line + progress * (next.line - previous.line);
          }
          const progress = previous.height > 0 ? clampedProgress((offset - previous.top) / previous.height) : 0;
          return previous.line + progress;
        };
        const scrollToSourcePosition = targetPosition => {
          if (targetPosition <= 1) {
            window.scrollTo({ top: 0 });
            return;
          }
          const entries = sourceEntries();
          if (!entries.length) return;
          let previous = entries[0];
          let next = null;
          for (const entry of entries) {
            if (entry.line <= targetPosition) {
              previous = entry;
            } else {
              next = entry;
              break;
            }
          }
          const previousTop = previous.top;
          if (isCollapsedSummary(previous)) {
            window.scrollTo({ top: previousTop });
            return;
          }
          let top = previousTop;
          if (next && next.line !== previous.line) {
            const nextTop = next.top;
            const progress = clampedProgress((targetPosition - previous.line) / (next.line - previous.line));
            top = previousTop + (nextTop - previousTop) * progress;
          } else {
            const progress = clampedProgress(targetPosition - Math.floor(targetPosition));
            top = previousTop + previous.height * progress;
          }
          window.scrollTo({ top });
        };
        const headings = () => Array.from(
          document.querySelectorAll("main :is(h1,h2,h3,h4,h5,h6)[data-source-line]"),
          element => ({
            line: Number(element.dataset.sourceLine),
            level: Number(element.tagName[1]),
            title: element.textContent.trim()
          })
        );
        const jumpToHeading = line => {
          const heading = document.querySelector('main :is(h1,h2,h3,h4,h5,h6)[data-source-line="' + line + '"]');
          if (!heading) return;
          endRestore();
          for (let parent = heading.closest("details"); parent; parent = parent.parentElement.closest("details")) {
            parent.open = true;
          }
          invalidatePositions();
          heading.scrollIntoView({ block: "start" });
          scheduleReport();
        };
        const setActive = active => {
          isActive = Boolean(active);
        };
        const beginRestore = () => {
          isRestoring = true;
          restoreToken += 1;
          return restoreToken;
        };
        const endRestore = () => {
          if (isRestoring) {
            isRestoring = false;
            restoreToken += 1;
          }
        };
        const isRestoreTokenActive = token => isRestoring && token === restoreToken;
        return { headings, jumpToHeading, setAllDetails, hasDetails: details.length > 0, sourcePositionForPageOffset, scrollToSourcePosition, setActive, beginRestore, endRestore, isRestoreTokenActive };
      })();
      const report = () => {
        scheduled = false;
        lastReportTime = Date.now();
        if (!canReport()) return;
        const position = window.astroPaperScrollSync.sourcePositionForPageOffset(window.scrollY);
        if (position !== null) {
          window.webkit.messageHandlers.sourcePosition.postMessage(position);
        }
      };
      const scheduleReport = () => {
        if (!canReport()) return;
        if (scheduled) return;
        const elapsed = Date.now() - lastReportTime;
        scheduled = true;
        if (elapsed >= 50) {
          window.requestAnimationFrame(report);
          return;
        }
        window.clearTimeout(pendingReportTimer);
        pendingReportTimer = window.setTimeout(() => window.requestAnimationFrame(report), 50 - elapsed);
      };
      window.addEventListener("scroll", () => {
        scheduleReport();
      }, { passive: true });
      const finishUserRestore = () => {
        if (isRestoring) {
          window.astroPaperScrollSync.endRestore();
        }
      };
      window.addEventListener("wheel", finishUserRestore, { passive: true });
      window.addEventListener("keydown", finishUserRestore);
      window.addEventListener("resize", () => {
        isResizing = true;
        window.clearTimeout(resizeReportTimer);
        resizeReportTimer = window.setTimeout(() => {
          isResizing = false;
          scheduleReport();
        }, 120);
      }, { passive: true });
    })();
    """

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var renderTask: Task<Void, Never>?
        var navigation: WKNavigation?
        var isLoading: Bool { renderTask != nil || navigation != nil }

        func cancelRender() {
            guard let renderTask else { return }
            renderTask.cancel()
            self.renderTask = nil
            metadataKey = ""
            body = ""
        }

        var metadataKey = ""
        var body = ""
        var sourcePosition = 1.0
        var isActive = false
        var reportedSourcePosition: Double?
        var onSourcePositionChange: (Double) -> Void
        var onOpenPostLink: (URL) -> Void
        var onPreviewReady: (DetailsToggle?, WKWebView?) -> Void
        let resourceSchemeHandler = PreviewResourceSchemeHandler()

        init(onSourcePositionChange: @escaping (Double) -> Void, onOpenPostLink: @escaping (URL) -> Void, onPreviewReady: @escaping (DetailsToggle?, WKWebView?) -> Void) {
            self.onSourcePositionChange = onSourcePositionChange
            self.onOpenPostLink = onOpenPostLink
            self.onPreviewReady = onPreviewReady
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard navigationAction.navigationType == .linkActivated,
                  let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }

            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard !isLoading else { return }
            if message.name == "openPostLink",
               let href = message.body as? String,
               let url = URL(string: href),
               url.isFileURL, url.path.hasPrefix("/posts/") {
                DispatchQueue.main.async {
                    self.onOpenPostLink(url)
                }
            } else if message.name == "previewReady" {
                guard isActive else { return }
                if message.body as? Bool == true, let webView = message.webView {
                    onPreviewReady({ [weak webView] open in
                        webView?.evaluateJavaScript("window.astroPaperScrollSync?.setAllDetails(\(open));")
                    }, webView)
                } else {
                    onPreviewReady(nil, message.webView)
                }
            } else if message.name == "sourcePosition", let position = message.body as? Double {
                reportedSourcePosition = position
                onSourcePositionChange(position)
            } else if message.name == "sourcePosition", let number = message.body as? NSNumber {
                let position = number.doubleValue
                reportedSourcePosition = position
                onSourcePositionChange(position)
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard self.navigation === navigation else { return }
            self.navigation = nil
            guard isActive, renderTask == nil else { return }
            setPreviewActive(true, in: webView)
            scrollToSourcePosition(in: webView)
        }

        func setPreviewActive(_ isActive: Bool, in webView: WKWebView) {
            let script = "window.astroPaperScrollSync?.setActive(\(isActive ? "true" : "false"));"
            DispatchQueue.main.async {
                webView.evaluateJavaScript(script)
            }
        }

        func scrollToSourcePosition(in webView: WKWebView) {
            let position = max(sourcePosition, 1)
            let script = """
            (() => {
              const targetPosition = \(position);
              const scrollSync = window.astroPaperScrollSync;
              var didRevealReady = false;
              const reveal = () => document.body.classList.add("preview-ready");
              const postReadyAfterPaint = () => {
                if (didRevealReady) return;
                didRevealReady = true;
                requestAnimationFrame(() => {
                  requestAnimationFrame(() => {
                    window.webkit.messageHandlers.previewReady.postMessage(Boolean(scrollSync?.hasDetails));
                  });
                });
              };
              const revealReady = () => {
                reveal();
                postReadyAfterPaint();
              };
              const restoreToken = scrollSync?.beginRestore();
              const shouldRestore = () => scrollSync?.isRestoreTokenActive(restoreToken) !== false;
              const scrollToTargetPosition = () => {
                if (!shouldRestore()) return;
                scrollSync?.scrollToSourcePosition(targetPosition);
              };
              const finishRestore = () => {
                if (!shouldRestore()) return;
                scrollToTargetPosition();
                scrollSync?.endRestore();
              };
              const correctAfterImages = () => {
                for (const image of Array.from(document.images).filter(image => !image.complete)) {
                  image.addEventListener("load", scrollToTargetPosition, { once: true });
                  image.addEventListener("error", scrollToTargetPosition, { once: true });
                }
              };
              scrollToTargetPosition();
              requestAnimationFrame(() => {
                scrollToTargetPosition();
                revealReady();
                correctAfterImages();
                window.setTimeout(finishRestore, 160);
              });
              Promise.resolve(window.previewEnhancementsReady)
                .catch(() => {})
                .finally(() => {
                  requestAnimationFrame(() => {
                    scrollToTargetPosition();
                    window.setTimeout(finishRestore, 40);
                  });
                });
            })();
            """
            DispatchQueue.main.async {
                webView.evaluateJavaScript(script)
            }
        }

        func didReportSourcePosition(_ position: Double) -> Bool {
            guard let reportedSourcePosition else { return false }
            return abs(reportedSourcePosition - position) < 0.0001
        }

        func clearReportedSourcePosition() {
            reportedSourcePosition = nil
        }
    }
}

final class PreviewResourceSchemeHandler: NSObject, WKURLSchemeHandler {
    var projectRoot: URL?

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let fileURL = fileURL(for: urlSchemeTask.request.url),
              let data = try? Data(contentsOf: fileURL) else {
            urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
            return
        }

        let response = URLResponse(
            url: urlSchemeTask.request.url ?? fileURL,
            mimeType: mimeType(for: fileURL.pathExtension),
            expectedContentLength: data.count,
            textEncodingName: nil
        )
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}

    private func fileURL(for requestURL: URL?) -> URL? {
        guard let requestURL,
              requestURL.scheme == "astro-paper-resource",
              let projectRoot else {
            return nil
        }

        let fileURL = URL(fileURLWithPath: requestURL.path).standardizedFileURL
        let projectPath = projectRoot.standardizedFileURL.path
        guard fileURL.path == projectPath || fileURL.path.hasPrefix(projectPath + "/") else {
            return nil
        }
        return fileURL
    }

    private func mimeType(for pathExtension: String) -> String {
        switch pathExtension.lowercased() {
        case "jpg", "jpeg":
            return "image/jpeg"
        case "gif":
            return "image/gif"
        case "svg":
            return "image/svg+xml"
        case "webp":
            return "image/webp"
        case "heic":
            return "image/heic"
        case "woff2":
            return "font/woff2"
        case "woff":
            return "font/woff"
        case "ttf":
            return "font/ttf"
        case "otf":
            return "font/otf"
        default:
            return "image/png"
        }
    }
}
