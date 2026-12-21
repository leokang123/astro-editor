import {parser} from "@lezer/markdown";
export {postLinkPath} from "./post-link.mjs";

// Parse only when a project check is requested. Code examples aren't references.
export function references(text) {
  const results = [];
  const definitions = new Map();
  const pending = [];
  const label = value => value.slice(1, -1).trim().replace(/\s+/g, " ").toLowerCase();
  const value = node => text.slice(node.from, node.to);
  const add = (from, image, source) => {
    const target = source.replace(/^<(.*)>$/, "$1").replace(/\\([()])/g, "$1").replace(/&amp;/g, "&");
    results.push({from, image, target});
  };
  parser.parse(text).iterate({enter(ref) {
    const name = ref.name;
    if (name === "Link" || name === "Image" || name === "LinkReference") {
      const node = ref.node;
      const url = node.getChild("URL");
      const key = node.getChild("LinkLabel");
      if (name === "LinkReference") {
        if (key && url) definitions.set(label(value(key)), value(url));
      } else if (url) {
        add(ref.from, name === "Image", value(url));
      } else {
        const title = value(node).replace(/^!/, "").replace(/\[\]$/, "");
        pending.push([ref.from, name === "Image", label(key && value(key) !== "[]" ? value(key) : title)]);
      }
    } else if (name === "HTMLBlock" || name === "HTMLTag") {
      const html = value(ref);
      for (const match of html.matchAll(/<!--[\s\S]*?-->|<(img|a)\b[^>]*>/gi)) {
        if (!match[1]) continue;
        const image = match[1].toLowerCase() === "img";
        const attr = match[0].match(image ? /\ssrc\s*=\s*(["'])(.*?)\1/i : /\shref\s*=\s*(["'])(.*?)\1/i);
        if (attr) add(ref.from + match.index, image, attr[2]);
      }
    }
  }});
  for (const [from, image, key] of pending) {
    if (definitions.has(key)) add(from, image, definitions.get(key));
  }
  let line = 1, offset = 0;
  return results.sort((a, b) => a.from - b.from).map(({from, target, image}) => {
    while (offset < from) if (text[offset++] === "\n") line++;
    return {line, target, image};
  });
}
