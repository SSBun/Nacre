import { observeChapters, type ChapterProgress } from "./chapters.ts";
import { createArticle, renderDiagrams, replaceCustomStyle, slugify } from "./article.ts";
import { prepareDocumentImages } from "./images.ts";
import { createJsonArticle } from "./json.ts";

declare const readingStyle: { apply(doc: Document, css: string): void };

interface Preferences {
  readingCSS?: string;
  font: string;
  fontSize: number;
  lineHeight: number;
  readingWidth: string;
  paper?: string;
  columnWidth?: number;
  paragraphSpacing?: number;
  appearance: string;
}

interface DocumentContent {
  ticket: number;
  kind: "markdown" | "html" | "json" | "image" | "text";
  path: string;
  source: string;
  scrollTop: number;
  fraction?: number;
  heading?: string;
  editing?: boolean;
  preferences: Preferences;
}

interface Heading { id: string; title: string; level: number }

type NativeWebKit = Window & {
  webkit: { messageHandlers: { nacreDocument: { postMessage(body: object): Promise<unknown> } } };
};

const host = document.querySelector<HTMLElement>("#document")!;
let active: DocumentContent | undefined;
let headings: Heading[] = [];
let positionTimer = 0;
let initialScroll = 0;
let positionArmed = false;
let positionOwner = 0;

let chapters: ReturnType<typeof observeChapters> | undefined;

function send(command: string, content: DocumentContent, value?: string | number | ChapterProgress): Promise<unknown> {
  return (window as unknown as NativeWebKit).webkit.messageHandlers.nacreDocument
    .postMessage({ command, ticket: content.ticket, value,
      ...(command === "position" && document.documentElement.scrollHeight > innerHeight
        ? { fraction: Math.max(0, Math.min(1, scrollY / (document.documentElement.scrollHeight - innerHeight))) } : {}) });
}

function applyPreferences(preferences: Preferences): void {
  chapters?.measure();
  const root = document.documentElement;
  const dark = preferences.appearance === "system" ? matchMedia("(prefers-color-scheme: dark)").matches
    : preferences.appearance === "dark";
  root.dataset.appearance = dark ? "dark" : "light";
  root.dataset.width = preferences.readingWidth;
  root.dataset.paper = preferences.paper ?? "classic";
  readingStyle.apply(document, active?.kind === "markdown" || active?.kind === "html" ? preferences.readingCSS ?? "" : "");
  root.style.setProperty("--column-width", `${preferences.columnWidth ?? 940}px`);
  root.style.setProperty("--paragraph-gap", `${preferences.paragraphSpacing ?? 0.72}em`);
  root.style.setProperty("--reader-size", `${preferences.fontSize}px`);
  root.style.setProperty("--reader-leading", String(preferences.lineHeight));
  root.style.removeProperty("--reader-font");
  if (preferences.font === "system") root.style.setProperty("--reader-font", "system-ui, sans-serif");
  if (preferences.font === "serif") root.style.setProperty("--reader-font", '"Songti SC", Georgia, serif');
  if (preferences.font.startsWith("installed:")) {
    const fontName = preferences.font.slice(10);
    root.style.setProperty("--reader-font", `"${CSS.escape(fontName)}", system-ui`);
  }
}

matchMedia("(prefers-color-scheme: dark)").addEventListener("change", () => {
  if (active) applyPreferences(active.preferences);
});

function collectHeadings(article: HTMLElement): Heading[] {
  const seen = new Set<string>();
  return [...article.querySelectorAll<HTMLHeadingElement>("h1,h2,h3,h4,h5,h6")].map(heading => {
    const title = heading.textContent?.trim() ?? "";
    const base = heading.id || slugify(title) || "section";
    let id = base;
    for (let suffix = 2; seen.has(id); suffix++) id = `${base}-${suffix}`;
    seen.add(id);
    heading.id = id;
    return { id, title: title || id, level: Number(heading.tagName.slice(1)) };
  });
}

function replaceTOC(article: HTMLElement, outline: Heading[]): void {
  for (const marker of article.querySelectorAll("p")) {
    if (shared && !marker.closest('.original-block')) continue;
    if (marker.childElementCount !== 0 || marker.textContent?.trim().toUpperCase() !== "[TOC]") continue;
    if (outline.length === 0) { marker.remove(); continue; }
    const list = document.createElement("ul");
    list.className = "article-toc";
    for (const item of outline) {
      const row = document.createElement("li");
      const link = document.createElement("a");
      link.href = `#${encodeURIComponent(item.id)}`;
      link.textContent = item.title;
      row.append(link);
      list.append(row);
    }
    marker.replaceWith(list);
  }
}

function jump(heading: string): boolean {
  let id: string;
  try { id = decodeURIComponent(heading); } catch { id = heading; }
  const destination = host.querySelector(`#${CSS.escape(id)}`);
  if (destination) {
    positionArmed = true;
    chapters?.jump(destination);
    destination.scrollIntoView();
  }
  return destination !== null;
}

function currentPosition(): number {
  return positionArmed ? window.scrollY : initialScroll;
}

let shared: ReturnType<typeof import('./live-editor.ts').mountLiveEditor> | undefined;

function setEditing(previous: number, ticket: number, enabled: boolean) {
  if (!shared || active?.ticket !== previous || ticket < previous) return null;
  // Pending image and scroll callbacks keep the same document owner.
  active.ticket = positionOwner = ticket;
  active.editing = enabled;
  positionArmed = true;
  shared.setEditing(enabled);
  headings = collectHeadings(shared.root);
  chapters?.measure();
  return headings;
}

async function render(content: DocumentContent): Promise<Heading[]> {
  if (active && content.ticket < active.ticket) return [];
  shared?.destroy();
  shared = undefined;
  chapters?.dispose();
  chapters = undefined;
  active = content;
  clearTimeout(positionTimer);
  initialScroll = content.scrollTop;
  positionOwner = content.ticket;
  positionArmed = false;
  document.documentElement.dataset.kind = content.kind;
  applyPreferences(content.preferences);
  let article: HTMLElement;
  let css = "";
  if (content.kind === "json") {
    article = createJsonArticle(content.source);
  } else if (content.kind === "text") {
    article = document.createElement("article");
    article.id = "write";
    const source = document.createElement("pre");
    source.textContent = content.source;
    article.append(source);
  } else if (content.kind === "image") {
    article = document.createElement("article");
    article.id = "write";
    const image = document.createElement("img");
    image.alt = content.path.split("/").at(-1) ?? "Image";
    image.src = content.source;
    image.addEventListener("error", () => {
      const message = document.createElement("p");
      message.role = "status";
      message.textContent = "Could not display this image.";
      image.replaceWith(message);
    }, { once: true });
    article.append(image);
  } else if (content.editing !== undefined && content.kind === 'markdown') {
    if (/<style\b/i.test(content.source)) css = createArticle(content.source).customCss;
    const { mountLiveEditor } = await import('./live-editor.ts');
    if (active !== content) return [];
    shared = mountLiveEditor(host, content.source, value => {
      content.source = value;
      void send('edit', content, value);
    }, () => void send('exitEditing', content), content.editing);
    article = shared.root;
  } else {
    const result = createArticle(content.source, content.kind);
    article = result.article;
    css = result.customCss;
  }
  if (!shared) host.replaceChildren(article);
  article.dataset.kind = content.kind;
  headings = collectHeadings(article);
  if (content.kind === "markdown") replaceTOC(article, headings);
  replaceCustomStyle(css);
  window.scrollTo(0, 0);
  const isCurrent = () => active === content && article.isConnected;
  if (content.kind !== "image") {
    chapters = observeChapters(article, state => {
      if (isCurrent()) void send("chapters", content, state).catch(() => undefined);
    });
  }
  const outline = headings;
  const restore = () => {
    if (!isCurrent() || positionArmed) return;
    if (content.heading && jump(content.heading)) { positionArmed = true; return; }
    const range = Math.max(0, document.documentElement.scrollHeight - innerHeight);
    const target = content.fraction === undefined ? content.scrollTop : range * content.fraction;
    window.scrollTo(0, target);
    if ((range > 0 || !content.fraction) && Math.abs(window.scrollY - target) < 2) positionArmed = true;
  };
  // Set the initial viewport in the same turn as the DOM replacement.
  restore();
  positionArmed = false;
  // Start enhancement after returning the outline. A local-image permission sheet can stay open.
  void (async () => {
    if (document.fonts) await document.fonts.ready;
    restore();
    if (!isCurrent()) return;
    const images = content.kind === "markdown" || content.kind === "html"
      ? prepareDocumentImages(article, content.path, async path => {
        const result = await send("image", content, path);
        if (typeof result !== "string") throw new Error("Image access was unavailable.");
        return result;
      }, isCurrent) : Promise.resolve();
    const diagrams = content.kind === "markdown" ? renderDiagrams(article) : Promise.resolve();
    await Promise.allSettled([images, diagrams]);
    if (!isCurrent()) return;
    chapters?.measure();
    restore();
    positionArmed = true;
    await send("position", content, currentPosition()).catch(() => undefined);
  })();
  return outline;
}

for (const event of ["wheel", "touchmove", "pointerdown", "keydown"]) {
  addEventListener(event, () => { if (active) positionArmed = true; }, { passive: true });
}
addEventListener("scroll", () => {
  const content = active;
  if (!content || !positionArmed || positionOwner !== content.ticket) return;
  clearTimeout(positionTimer);
  positionTimer = window.setTimeout(() => {
    if (active === content) void send("position", content, window.scrollY).catch(() => undefined);
  }, 130);
}, { passive: true });

host.addEventListener("click", event => {
  const anchor = event.target instanceof Element ? event.target.closest<HTMLElement>("a[href], a[xlink\\:href]") : null;
  if (!anchor || !active) return;
  event.preventDefault();
  if (active.editing) return;
  const href = anchor.getAttribute("href") ?? anchor.getAttribute("xlink:href");
  if (!href || anchor.dataset.blockedLink === "true") return;
  if (href.startsWith("#")) { jump(href.slice(1)); return; }
  void send("link", active, href).catch(() => undefined);
});

function legacyData(): string {
  const read = (key: string): unknown => {
    const value = localStorage.getItem(key);
    try { return value === null ? null : JSON.parse(value); } catch { return null; }
  };
  type RecordValue = Record<string, unknown>;
  const record = (value: unknown): RecordValue => value && typeof value === "object" ? value as RecordValue : {};
  const library = record(read("linguamark-reader-library-v1"));
  const session = record(read("markdownViewerSession"));
  const settings = record(read("linguamark-reader-settings-v1"));
  const items = (value: unknown): RecordValue[] => (Array.isArray(value) ? value : [])
    .map(record).filter(item => typeof item.path === "string" && (item.kind === "directory" || item.kind === "file"))
    .map(item => {
      const mark = record(item.bookmark);
      const bookmark = typeof mark.label === "string" && (typeof mark.heading === "string" || Number.isSafeInteger(mark.page))
        ? { label: mark.label, heading: typeof mark.heading === "string" ? mark.heading : undefined,
          page: Number.isSafeInteger(mark.page) ? mark.page : undefined } : undefined;
      return { kind: item.kind, path: item.path, bookmark };
    });
  const tabs = (Array.isArray(session.tabs) ? session.tabs : session.item ? [session] : []).map(record).map(tab => {
    const pdf = record(tab.pdf);
    return {
      item: items([tab.item])[0], root: typeof tab.root === "string" ? tab.root : undefined,
      scrollTop: typeof tab.scrollTop === "number" ? tab.scrollTop : 0,
      pdf: Number.isSafeInteger(pdf.page) && typeof pdf.mode === "string" && typeof pdf.zoom === "string" ? pdf : undefined,
    };
  });
  return JSON.stringify({
    favorites: items(library.markdownViewerFavorites), recents: items(library.markdownViewerRecents), tabs,
    activeIndex: Number.isSafeInteger(session.activeIndex) ? session.activeIndex : 0,
    preferences: {
      font: typeof settings.font === "string" ? settings.font : "theme",
      fontSize: typeof settings.fontSize === "number" ? settings.fontSize : 18,
      lineHeight: typeof settings.lineHeight === "number" ? settings.lineHeight : 1.78,
      readingWidth: settings.readingWidth === "full" ? "full" : "fixed",
      restoreSession: settings.restoreSession !== false,
      appearance: typeof settings.appearance === "string" ? settings.appearance : "system",
      reduceTransparency: settings.reduceTransparency === true,
    },
  });
}

Object.assign(window, { readerDocument: {
  render, setEditing, jump, legacyData, currentPosition,
  currentHeading: () => {
    let current = headings[0];
    for (const item of headings) {
      if ((host.querySelector(`#${CSS.escape(item.id)}`)?.getBoundingClientRect().top ?? Infinity) > 32) break;
      current = item;
    }
    return current ?? null;
  },
  prepareFind: () => {
    host.firstElementChild?.dispatchEvent(new Event("linguamark:prepare-search"));
    for (const details of host.querySelectorAll<HTMLDetailsElement>("details")) details.open = true;
  },
  settings: (preferences: Preferences) => {
    if (active) active.preferences = preferences;
    applyPreferences(preferences);
  },
} });
