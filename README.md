# AstroPaperEditor

A focused macOS editor for AstroPaper blogs.

AstroPaperEditor is a local file editor, not a database-backed writing app. It opens an AstroPaper project, reads posts from `src/data/blog`, edits Markdown and frontmatter, and leaves the project as normal files on disk.

![AstroPaperEditor preview mode](docs/images/preview-mode.png)

## Download

Download the latest build from GitHub Releases:

[AstroPaperEditor releases](https://github.com/leokang123/astro-editor/releases)

The release includes:

- `AstroPaperEditor-v0.6.5.dmg`
- `AstroPaperEditor-v0.6.5.zip`

Open the DMG and move `AstroPaperEditor.app` to your Applications folder.

## macOS Security Notice

AstroPaperEditor is not notarized yet, so macOS may block it the first time you open it.

If this happens:

1. Try opening `AstroPaperEditor.app` once.
2. When macOS blocks it, open **System Settings**.
3. Go to **Privacy & Security**.
4. Scroll to the bottom of the page.
5. Click **Open Anyway** for AstroPaperEditor.
6. Confirm the prompt to launch the app.

Only use **Open Anyway** if you downloaded the app from this repository's official GitHub Releases page.

## What It Is For

AstroPaperEditor is built for editing an AstroPaper v5-style blog project from a native macOS app.

It helps with:

- Opening an existing AstroPaper project folder
- Creating a new starter project in an empty folder
- Browsing `src/data/blog` as a post/category tree
- Creating categories and Markdown posts
- Editing Markdown body text
- Previewing rendered posts locally inside the app
- Editing title, description, dates, tags, and featured status
- Managing About, Home, Social, Assets, Git, and Developer settings
- Opening the generated site in the browser

It intentionally does not use a database or autosave. Files are read when selected, edited in memory, and written when you save.

## Start A Project

Open AstroPaperEditor and choose an AstroPaper project folder. If the selected folder is empty, the app can create a starter project for you.

![Open project screen](docs/images/open-project.png)

Choose or create a folder for the project.

![Choose project folder](docs/images/choose-folder.png)

If the folder is empty, create a new AstroPaper project from the bundled starter.

![Create project dialog](docs/images/create-project.png)

## Edit Posts

Folders under `src/data/blog` appear as categories in the sidebar. Markdown files appear as posts.

![Markdown editor](docs/images/edit-mode.png)

The editor keeps the Markdown file structure visible:

```text
src/data/blog/
  examples/
    welcome.md
```

Use the sidebar to select a post, edit the Markdown body in the center, and update frontmatter from the inspector on the right.

Useful shortcuts:

- `Command + N`: create a new post
- `Command + S`: save the current document
- `Command + E`: switch between Edit and Preview
- `Command + F`: open Find, including from Preview mode

## Link Between Posts

In Edit mode, click **Insert Post Link**, search by title or filename, and select a post to insert its Markdown link at the cursor. Korean and other letter-based paths stay readable in the editor.

In Preview mode, click a `/posts/...` link to open that post inside the app. Use the toolbar's **Back** button to return to the previous document, reading position, and Edit/Preview mode. Sidebar document changes are also included in the history. History lasts for the current app session and is cleared when switching projects.

Unsaved changes use the existing Save/Discard/Cancel prompt before navigation. Links are not automatically updated when a target file is renamed or moved.

## Preview Posts

Preview mode renders the current Markdown post inside the app.

![Rendered post preview](docs/images/preview-mode.png)

The preview supports common Markdown output, local images, tables, Mermaid diagrams, and math rendering when the project includes the required AstroPaper assets.

In Edit mode, use **Insert Details** beside **Insert Post Link** to wrap selected text or insert an empty template. Type over the selected summary to name the section.

```markdown
<details>
<summary>What does this term mean?</summary>

Write the **answer** here.

</details>
```

In Preview, click a summary to toggle its answer. **Expand All** and **Collapse All** also affect nested sections. These controls leave the Markdown unchanged. Use `<details open>` in the file to start a section expanded.

### Table of Contents

Click the indented list icon in the document bar to see headings from the current post. In Edit mode, choosing a heading moves the cursor to its line, including unsaved edits. In Preview, choosing a heading opens any enclosing details sections and scrolls to the heading. The outline is collected when you open it.

### Check Links & Images

Click **Check Links & Images** (document with a magnifying glass) in the toolbar to scan posts in the sidebar. The current post includes unsaved edits. Use **Rescan** first if files have changed outside the app. Click a result to open the source post. Line numbers count from the start of the Markdown body.

The check covers AstroPaper `/posts/…` routes, relative `.md` links, local Markdown images, quoted HTML image sources and local `ogImage` paths. It skips external URLs and does not validate section anchors. It runs only on request and does not modify files.

### Known Preview Limitations

The in-app preview currently renders Markdown with a line-based parser. AST-based renderers such as `swift-markdown` parse the document structure first, so they can handle nested Markdown more reliably. Because of this difference, some Markdown syntax inside lists, code blocks, or complex nested documents may not render the same way in the app preview.

## AstroPaper Base And Site Customizations

AstroPaperEditor works with a starter site based on [AstroPaper](https://github.com/satnaing/astro-paper), an Astro blog theme by Sat Naing and contributors. AstroPaperEditor is a separate editor app, not an official AstroPaper project.

The bundled starter keeps the AstroPaper foundation, then customizes the blog structure for a more organized writing workflow:

- Nested folders under `src/data/blog` are used as category paths.
- `order` frontmatter can be used to control post and category ordering.
- Post list pages can show preview images instead of text-only entries.

These customizations belong to the AstroPaper starter site. The macOS app edits that structure, but the final website is still produced by the AstroPaper/Astro project itself.

## Site Output

AstroPaperEditor edits the local project. The actual website is still generated by AstroPaper.

![Generated AstroPaper site](docs/images/site-preview.png)

Use **Open Website** from the app when you want to open the configured site URL in your browser.

## Preferences

Project preferences show the important local paths and editor options.

![Project preferences](docs/images/preferences-project.png)

### About

Edit the About page body and replace the profile image.

![About preferences](docs/images/preferences-about.png)

### Home

Edit site title, description, author, website URL, profile URL, and home page labels.

![Home preferences](docs/images/preferences-home.png)

### Social

Enable and configure social links used by the AstroPaper site.

![Social preferences](docs/images/preferences-social.png)

### Assets

Scan site images and move unused files to the macOS Trash.

![Asset preferences](docs/images/preferences-assets.png)

Unused images are not permanently deleted.

### Git

Configure the Git repository used by Commit & Push.

![Git preferences](docs/images/preferences-git.png)

The app can initialize a repository, set a remote, and push the selected project when you are ready to deploy.

Use **Pull** in the toolbar to fetch and merge remote changes. If Commit & Push is rejected because the remote has new commits, use Pull, then Commit & Push again. Pull requires a clean working tree and preserves local commits. If a merge conflicts, the app cancels the merge and reports the conflict for resolution in a Git client.

### Frontmatter Validation

The app checks YAML syntax before saving a post and checks all Markdown and MDX posts before Commit & Push. Errors identify the affected file and parser location. Open the post and edit **Additional YAML fields** in Post Details to correct preserved invalid lines, then save again. Invalid saves leave the original file untouched.

Titles, descriptions, image paths, and tags are escaped safely when saved, including quotes, backslashes, and line breaks. These checks validate YAML syntax; they do not replace Astro's content schema checks.

### Developer

Run the manual Docker preview build for local development checks.

![Developer preferences](docs/images/preferences-developer.png)

Docker build is intentionally manual. The app does not run background builds automatically.

## Expected Project Layout

AstroPaperEditor expects this post root:

```text
src/data/blog/
```

Folder paths become category paths. For example:

```text
src/data/blog/network/tcp.md
```

is shown as:

```text
network -> tcp
```

The app also reads and writes site settings through:

```text
src/user-settings.json
```

If `src/user-settings.json` is missing, AstroPaperEditor creates a starter file when settings are loaded.

## Build From Source

This is a Swift Package based macOS app.

Build:

```bash
swift build
```

Run as an app bundle:

```bash
./script/build_and_run.sh
```

Create a local app bundle:

```bash
./script/package_app.sh
```

Create release assets:

```bash
./script/create_release_assets.sh
```

Generated files are written to:

```text
dist/
```

## Requirements

- macOS
- An AstroPaper project, or an empty folder for a new starter project
- Git, if you want Commit & Push
- Docker, only if you want the manual local preview build
- Swift toolchain / Xcode command line tools, only if building from source

## Status

AstroPaperEditor is a small local-first tool for editing AstroPaper blogs. It is intentionally conservative: no database, no autosave, no background watcher, and no automatic build process.

## Acknowledgement

AstroPaperEditor was developed with help from OpenAI Codex.
