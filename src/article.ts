import DOMPurify from "dompurify";
import hljs from "highlight.js/lib/common";
import katex from "katex";
import MarkdownIt from "markdown-it";
import footnote from "markdown-it-footnote";
import taskLists from "markdown-it-task-lists";
import texmath from "markdown-it-texmath";
import { captureImageSources, restoreImageSources } from "./images.ts";

const ALERT_LABELS = {
  note: "Note",
  tip: "Tip",
  important: "Important",
  warning: "Warning",
  caution: "Caution",
} as const;

const markdown = new MarkdownIt({
  html: true,
  linkify: true,
  highlight(source, language) {
    if (!language || !hljs.getLanguage(language)) return escapeHtml(source);
    return hljs.highlight(source, { language, ignoreIllegals: true }).value;
  },
})
  .use(footnote)
  .use(taskLists, { enabled: false })
  .use(texmath, {
    engine: katex,
    delimiters: ["dollars", "beg_end"],
    katexOptions: { throwOnError: false, strict: "ignore", trust: false },
  });

const validateMarkdownLink = markdown.validateLink.bind(markdown);
markdown.validateLink = (url: string): boolean => /^file:/iu.test(url) || validateMarkdownLink(url);

let diagramRenderSequence = 0;
let mermaidInitialization: Promise<typeof import("mermaid").default> | undefined;

export function createArticle(source: string, kind: "markdown" | "html" = "markdown"): { article: HTMLElement; customCss: string } {
  const { body, frontMatter } = kind === "markdown" ? splitFrontMatter(source) : { body: source, frontMatter: undefined };
  const template = document.createElement("template");
  template.innerHTML = kind === "html" ? body
    : `${frontMatter ? `<pre class="md-meta-block">${escapeHtml(frontMatter)}</pre>` : ""}${markdown.render(body)}`;

  const customCss = [...template.content.querySelectorAll("style")]
    .map((style) => style.textContent ?? "")
    .map(scopeCustomCss)
    .filter(Boolean)
    .join("\n");
  for (const style of template.content.querySelectorAll("style")) style.remove();

  // Preserve link destinations through sanitization without allowing active URL schemes.
  const linkDestinations = new Map<string, string>();
  for (const anchor of template.content.querySelectorAll<HTMLAnchorElement>("a")) {
    anchor.removeAttribute("data-reader-link");
    anchor.removeAttribute("data-blocked-link");
    const href = anchor.getAttribute("href");
    if (href === null) continue;
    const id = String(linkDestinations.size);
    linkDestinations.set(id, href);
    anchor.dataset.readerLink = id;
  }
  const imageSources = captureImageSources(template.content);
  const purified = DOMPurify.sanitize(template.innerHTML, {
    RETURN_DOM_FRAGMENT: true,
    USE_PROFILES: { html: true, svg: true, svgFilters: true, mathMl: true },
    ADD_TAGS: ["eq", "eqn"],
    ADD_ATTR: ["sandbox", "loading", "referrerpolicy", "target", "rel"],
    FORBID_TAGS: ["script", "style", "object", "embed", "base", "meta", "link", "iframe", "audio", "video"],
    FORBID_ATTR: ["srcdoc"],
  }) as DocumentFragment;
  const clean = purified.cloneNode(true) as DocumentFragment;

  const article = document.createElement("article");
  article.id = "write";
  article.append(clean);
  restoreImageSources(article, imageSources);
  for (const anchor of article.querySelectorAll<HTMLAnchorElement>("a[data-reader-link]")) {
    const href = linkDestinations.get(anchor.dataset.readerLink ?? "");
    anchor.removeAttribute("data-reader-link");
    if (href === undefined) continue;
    // The dispatcher reports unsafe schemes; never restore them as navigable hrefs.
    if (/^(?:javascript|vbscript|data|blob):/iu.test(href.replace(/[\s\u0000-\u001f\u007f]/gu, ""))) {
      anchor.href = "#";
      anchor.dataset.blockedLink = "true";
    } else {
      anchor.setAttribute("href", href);
    }
  }
  secureInteractiveContent(article);
  if (kind === "markdown") {
    for (const table of article.querySelectorAll("table")) {
      const container = document.createElement("div");
      container.className = "linguamark-table-scroll";
      container.tabIndex = 0;
      container.setAttribute("role", "region");
      container.setAttribute("aria-label", "表格（可横向滚动）");
      table.replaceWith(container);
      container.append(table);
    }
    decorateAlerts(article);
    decorateMath(article);
    prepareDiagrams(article);
  }
  return { article, customCss };
}

// Line maps come from the same Markdown dialect as the reader. Keep unmapped
// source (including reference definitions) out of editable prose.
export function sourceBlocks(source: string) {
  const {body} = splitFrontMatter(source);
  const prefix = source.slice(0, source.length - body.length);
  const starts = [0];
  for (const match of body.matchAll(/\r\n?|\n/g)) starts.push(match.index + match[0].length);
  const blocks: { raw: string; gap: string; type: string }[] = [];
  let cursor = 0;
  const add = (end: number, type: string) => {
    const chunk = body.slice(cursor, end);
    const gap = chunk.match(/^(?:[ \t]*(?:\r\n?|\n))*/)?.[0] ?? '';
    const raw = chunk.slice(gap.length).replace(/(?:\r\n?|\n)+$/, '');
    if (raw) {
      blocks.push({raw, gap, type});
      cursor += gap.length + raw.length;
    }
  };
  for (const token of markdown.parse(body, {})) {
    if (token.level || !token.map || token.nesting === -1) continue;
    const start = starts[token.map[0]] ?? body.length;
    if (start < cursor) continue;
    add(start, 'raw');
    add(starts[token.map[1]] ?? body.length, token.type);
  }
  add(body.length, 'raw');
  return {prefix, blocks, tail: body.slice(cursor)};
}

function splitFrontMatter(source: string): { body: string; frontMatter?: string } {
  const match = source.match(/^---\r?\n([\s\S]*?)\r?\n---(?:\r?\n|$)/u);
  if (!match) return { body: source };
  return { body: source.slice(match[0].length), frontMatter: match[1] };
}

function scopeCustomCss(source: string): string {
  if (!("CSSScopeRule" in window)) return "";
  const sheet = new CSSStyleSheet();
  try {
    sheet.replaceSync(source);
  } catch {
    return "";
  }

  const scopedRules: string[] = [];
  for (const rule of sheet.cssRules) {
    if (rule.type === CSSRule.IMPORT_RULE
      || rule.type === CSSRule.KEYFRAMES_RULE
      || rule.type === CSSRule.NAMESPACE_RULE) {
      continue;
    }
    if (rule.type === CSSRule.FONT_FACE_RULE) continue;
    else scopedRules.push(rule.cssText);
  }
  return [
    scopedRules.length > 0 ? `@scope (#document > #write) {\n${scopedRules.join("\n")}\n}` : "",
  ].filter(Boolean).join("\n");
}

export function replaceCustomStyle(css: string): void {
  for (const existing of document.querySelectorAll("style[data-linguamark-markdown-style]")) existing.remove();
  if (!css) return;
  const style = document.createElement("style");
  style.dataset.linguamarkMarkdownStyle = "";
  style.textContent = css;
  document.head.append(style);
}

function secureInteractiveContent(article: HTMLElement): void {
  for (const active of article.querySelectorAll("script, object, embed")) active.remove();
  for (const element of article.querySelectorAll("*")) {
    for (const attribute of [...element.attributes]) {
      if (attribute.name.toLowerCase().startsWith("on")
        || (isUrlAttribute(attribute.name) && isExecutableUrl(attribute.value))) {
        element.removeAttribute(attribute.name);
      }
    }
  }
  for (const iframe of article.querySelectorAll("iframe")) {
    iframe.setAttribute("sandbox", "");
    iframe.removeAttribute("allow");
    iframe.removeAttribute("srcdoc");
    iframe.loading = "lazy";
    iframe.referrerPolicy = "no-referrer";
  }
  for (const form of article.querySelectorAll("form")) form.inert = true;
  for (const anchor of article.querySelectorAll<HTMLAnchorElement>("a[target='_blank']")) {
    anchor.rel = "noopener noreferrer";
  }
}

function isUrlAttribute(name: string): boolean {
  return ["href", "src", "action", "formaction", "poster", "xlink:href"].includes(name.toLowerCase());
}

function isExecutableUrl(value: string): boolean {
  return /^(?:javascript|vbscript):|^data:text\/html/iu.test(value.replaceAll(/[\u0000-\u0020]+/gu, ""));
}

function decorateAlerts(article: HTMLElement): void {
  for (const quote of article.querySelectorAll("blockquote")) {
    const firstParagraph = quote.querySelector(":scope > p:first-child");
    const firstText = firstParagraph ? document.createTreeWalker(firstParagraph, NodeFilter.SHOW_TEXT).nextNode() as Text | null : null;
    const match = firstText?.data.match(/^\s*\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\]\s*/iu);
    if (!firstParagraph || !firstText || !match) continue;

    const kind = match[1].toLowerCase() as keyof typeof ALERT_LABELS;
    firstText.data = firstText.data.slice(match[0].length);
    quote.classList.add("md-alert", `md-alert-${kind}`);
    quote.role = "note";
    const heading = document.createElement("div");
    heading.className = "md-alert-text-container";
    const label = document.createElement("span");
    label.className = "md-alert-text";
    label.textContent = ALERT_LABELS[kind];
    heading.append(label);
    quote.prepend(heading);
    if (!firstParagraph.textContent?.trim()) firstParagraph.remove();
  }
}

function decorateMath(article: HTMLElement): void {
  for (const equation of article.querySelectorAll<HTMLElement>("eq")) {
    equation.classList.add("md-inline-math");
    equation.dataset.linguamarkIgnore = "";
  }
  for (const equation of article.querySelectorAll<HTMLElement>("eqn")) {
    const block = equation.closest<HTMLElement>("section") ?? equation;
    block.classList.add("md-math-block");
    block.dataset.linguamarkIgnore = "";
  }
}

function prepareDiagrams(article: HTMLElement): void {
  const blocks = [...article.querySelectorAll<HTMLElement>("pre > code.language-mermaid")];
  for (const code of blocks) {
    const pre = code.parentElement;
    if (!pre) continue;
    pre.classList.add("linguamark-mermaid-source");
    const panel = document.createElement("div");
    panel.className = "md-diagram-panel";
    panel.dataset.linguamarkIgnore = "";
    pre.replaceWith(panel);
    panel.append(pre);
  }
}

async function initializeMermaid(): Promise<typeof import("mermaid").default> {
  mermaidInitialization ??= (async () => {
    const [{ default: mermaid }, { default: zenuml }] = await Promise.all([
      import("mermaid"), import("@mermaid-js/mermaid-zenuml"),
    ]);
    await mermaid.registerExternalDiagrams([zenuml]);
    mermaid.initialize({
      startOnLoad: false,
      securityLevel: "strict",
      theme: "base",
      fontFamily: '"LXGW WenKai", "PingFang SC", system-ui, sans-serif',
      themeVariables: {
        background: "#faf7ef",
        primaryColor: "#faf7ef",
        primaryTextColor: "#2c3a32",
        primaryBorderColor: "#2f5a40",
        lineColor: "#4a7c59",
        secondaryColor: "#ecefe6",
        tertiaryColor: "#f7f3e8",
      },
    });
    return mermaid;
  })();
  return mermaidInitialization;
}

export async function renderDiagrams(article: HTMLElement): Promise<void> {
  const panels = [...article.querySelectorAll<HTMLElement>(".md-diagram-panel")];
  if (panels.length === 0) return;

  const renderId = ++diagramRenderSequence;
  const mermaid = await initializeMermaid();
  if (!article.isConnected) return;
  for (const [index, panel] of panels.entries()) {
    const source = panel.querySelector("code")?.textContent ?? "";
    const diagramId = `linguamark-mermaid-${renderId}-${index}`;
    try {
      if (!article.isConnected) return;
      const { svg } = await mermaid.render(diagramId, source);
      removeMermaidScratch(diagramId);
      if (!article.isConnected) {
        removeMermaidScratch(diagramId);
        return;
      }
      panel.innerHTML = svg;
      secureInteractiveContent(panel);
    } catch {
      removeMermaidScratch(diagramId);
      panel.querySelector("pre")?.setAttribute("data-render-error", "true");
    }
  }
}

function removeMermaidScratch(diagramId: string): void {
  document.getElementById(`d${diagramId}`)?.remove();
}

export function slugify(value: string): string {
  return value
    .normalize("NFKD")
    .toLocaleLowerCase()
    .replaceAll(/[^\p{Letter}\p{Number}\s-]/gu, "")
    .trim()
    .replaceAll(/\s+/gu, "-")
    .replaceAll(/-+/gu, "-");
}

function escapeHtml(value: string): string {
  return value.replaceAll(/[&<>"']/gu, (character) => ({
    "&": "&amp;",
    "<": "&lt;",
    ">": "&gt;",
    '"': "&quot;",
    "'": "&#039;",
  })[character]!);
}
