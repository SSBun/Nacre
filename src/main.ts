import { listen as listenTauri } from "@tauri-apps/api/event";
import { folioWindow, invoke, isNativeMac } from "./native-bridge.ts";
import { setNavigationState } from "./platform.ts";
import DOMPurify from "dompurify";
import hljs from "highlight.js/lib/common";
import katex from "katex";
import MarkdownIt from "markdown-it";
import footnote from "markdown-it-footnote";
import taskLists from "markdown-it-task-lists";
import texmath from "markdown-it-texmath";
import { logWarn } from "./debug.ts";
import { createToolbarIcon } from "./icons.ts";
import { captureImageSources, restoreImageSources, prepareDocumentImages } from "./images.ts";
import { createJsonArticle } from "./json.ts";
import { createPdfArticle, type PdfViewState } from "./pdf.ts";
import { initializeDocumentSearch, searchableDocumentText } from "./search.ts";
import { markdownPaths, openWorkspaceSearch, searchWorkspace, type WorkspaceSearchResult } from "./workspace-search.ts";
import { createQuickOpen, libraryItemKey, type QuickOpenPanel, type ReadingBookmark } from "./quick-open.ts";
import { isTauri } from "@tauri-apps/api/core";
import { getCurrentWindow } from "@tauri-apps/api/window";
import { applyTypography, createSettingsPage, getSettings, subscribeSettings, updateSettings } from "./settings.ts";
import {
  directoryFileKind, pickEntry, pickDirectory, readFile, readFileIfChanged, readDirectory, takeOpenedFile,
  readLibrary, writeLibrary, openExternal, resolveLinkTarget, errorMessage,
  type DirectoryBrowserState, type DirectoryFileContent,
  type DirectoryFileKind, type DirectoryTreeEntry,
} from "./platform.ts";

const VIEWER_FAVORITES_KEY = "markdownViewerFavorites";
const VIEWER_RECENTS_KEY = "markdownViewerRecents";

const VIEWER_SESSION_KEY = "markdownViewerSession";
const MAX_VIEWER_RECENTS = 5;
const HAN_CHARACTER_PATTERN = /\p{Script=Han}/gu;
const ENGLISH_WORD_PATTERN = /\p{Script=Latin}+(?:['’-]\p{Script=Latin}+)*/gu;
const ALERT_LABELS = {
  note: "Note",
  tip: "Tip",
  important: "Important",
  warning: "Warning",
  caution: "Caution",
} as const;

type ViewerItemKind = "directory" | "file";
type SidebarView = "files" | "outline";

interface ViewerItem {
  kind: ViewerItemKind;
  path: string;
  bookmark?: ReadingBookmark;
}

interface ViewerViewState {
  outline?: HTMLElement;
  fileName: string;
  filePath: string;
  count: string;
  countLabel: string;
}

interface ScrollPosition {
  element: HTMLElement;
  top: number;
  left: number;
}

interface RetainedPage {
  article: HTMLElement;
  content: HTMLElement;
  view: ViewerViewState;
  title: string;
  customCss: string;
  hash: string;
  scrolls: ScrollPosition[];
  restoreScroll?: number;
  pdf?: ReturnType<typeof createPdfArticle>;
  ready: Promise<void>;
}

interface ViewerElements {
  toolbar: HTMLElement;
  tabBar: HTMLElement;
  shell: HTMLElement;
  reader: HTMLElement;
  content: HTMLElement;
  contentHost: HTMLElement;
  setContent: (content: HTMLElement) => void;
  fileName: HTMLElement;
  backButton: HTMLButtonElement;
  forwardButton: HTMLButtonElement;
  favoriteButton: HTMLButtonElement;
  backlinksButton: HTMLButtonElement;
  favoriteIcon: HTMLElement;
  favoriteLabel: HTMLElement;
  libraryButton: HTMLButtonElement;
  libraryDialog: HTMLDialogElement;
  settingsDialog: HTMLDialogElement | undefined;
  openSettings: () => void;
  quickOpen: QuickOpenPanel;
  currentItem?: ViewerItem;
  directoryRootName?: string;
  fileTreeRootName?: string;

  findInDocument?: (query: string) => void;
  splitTab?: DocumentTab;
  splitPage?: RetainedPage;
  splitStyle?: HTMLStyleElement;
  setSidebar: (view: SidebarView, sidebar: HTMLElement | undefined, activate?: boolean) => void;
  openSidebar: () => void;
  setPath: (path: string) => void;
  setContentCount: (source: string) => void;
  setActiveFile: () => void;
  captureView: () => ViewerViewState;
  captureScrolls: () => ScrollPosition[];
  restoreView: (state: ViewerViewState) => void;
  hasSidebar: (sidebar: HTMLElement) => boolean;
}

let diagramRenderSequence = 0;
let mermaidInitialization: Promise<typeof import("mermaid").default> | undefined;
let viewerFavorites: ViewerItem[] = [];
let viewerRecents: ViewerItem[] = [];

let folderNavigation = 0;
let viewerLibraryReady: Promise<void> | undefined;
let viewerLibraryLoaded = false;
let closeDirectoryContextMenu: ((restoreFocus?: boolean) => void) | undefined;
const directoryImageCache = new Map<string, string>();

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

interface NavigationEntry {
  item: ViewerItem;
  root?: string;
  hash?: string;
}

interface DocumentTab {
  id: number;
  item?: ViewerItem;
  root?: string;
  scrollTop: number;
  pdf?: PdfViewState;
  revision?: string;
  page?: RetainedPage;
  history: NavigationEntry[];
  historyIndex: number;
}

let nextTabId = 0;
let nextPaneId = 0;
const tabs: DocumentTab[] = [];
let activeTab: DocumentTab | undefined;
let loadingTab: DocumentTab | undefined;
let tabActivationSequence = 0;
let navigationHistory: NavigationEntry[] = [];
let navigationIndex = -1;
let historyNavigating = false;
let historyNavigationSequence = 0;
let menuStateQueue = Promise.resolve();

function updateNavigationMenu(viewer: ViewerElements): void {
  const canBack = !historyNavigating && navigationIndex > 0;
  const canForward = !historyNavigating && navigationIndex < navigationHistory.length - 1;
  viewer.backButton.disabled = !canBack;
  viewer.forwardButton.disabled = !canForward;
  menuStateQueue = menuStateQueue.then(() => setNavigationState(canBack, canForward))
    .catch((error: unknown) => {
      logWarn("content", "navigation.menu.failed", { errorName: errorName(error) });
    });
}

function recordNavigation(viewer: ViewerElements, hash?: string, historyIndex?: number): void {
  if (!viewer.currentItem) return;
  if (historyIndex !== undefined) {
    navigationIndex = historyIndex;
  } else {
    const entry = { item: { ...viewer.currentItem }, root: viewer.directoryRootName, hash };
    const current = navigationHistory[navigationIndex];
    if (!current || viewerItemKey(current.item) !== viewerItemKey(entry.item)
      || current.root !== entry.root || current.hash !== entry.hash) {
      navigationHistory.splice(navigationIndex + 1);
      navigationHistory.push(entry);
      navigationIndex = navigationHistory.length - 1;
    }
  }
  if (activeTab) {
    activeTab.item = { ...viewer.currentItem };
    activeTab.root = viewer.directoryRootName;
    activeTab.historyIndex = navigationIndex;
    renderTabs(viewer);
  }
  updateNavigationMenu(viewer);
}

async function navigateHistory(direction: "back" | "forward", viewer: ViewerElements): Promise<void> {
  if (historyNavigating || pickerOpen) return;
  const index = navigationIndex + (direction === "back" ? -1 : 1);
  const entry = navigationHistory[index];
  if (!entry) return;
  historyNavigating = true;
  const operation = ++historyNavigationSequence;
  updateNavigationMenu(viewer);
  const sequence = ++navigationSequence;
  try {
    if (entry.item.kind === "directory") {
      await openNativeDirectory(entry.item.path, viewer, index);
    } else {
      viewer.directoryRootName = entry.root;
      await openNativeFile(entry.item.path, viewer, entry.hash, index);
    }
  } catch (error: unknown) {
    if (sequence === navigationSequence) showDirectoryNotice(errorMessage(error));
  } finally {
    if (operation === historyNavigationSequence) {
      historyNavigating = false;
      updateNavigationMenu(viewer);
    }
  }
}

let navigationSequence = 0;
let openingDocumentLink = false;
let documentLinkSequence = 0;
let pickerOpen = false;
let restoringSession = false;
let restoreScrollCancelled = false;
let documentRenderReady: Promise<void> = Promise.resolve();
let currentPdf: ReturnType<typeof createPdfArticle> | undefined;
if (isTauri() && location.search === "?settings") {
  const settingsPage = createSettingsPage(() => {
    void getCurrentWindow().close().catch(() => settingsPage.showError("无法关闭设置窗口"));
  });
  document.body.classList.add("folio-settings-window");
  document.body.replaceChildren(settingsPage.dialog);
  document.title = "Nacre 设置";
  settingsPage.open();
} else {
  renderStandaloneViewer();
}

function contentCount(source: string): number {
  return (source.match(HAN_CHARACTER_PATTERN)?.length ?? 0)
    + (source.match(ENGLISH_WORD_PATTERN)?.length ?? 0);
}

function renderStandaloneViewer(): void {
  try {
    const article = createEmptyViewerArticle();
    document.body.classList.add("linguamark-markdown-page", "linguamark-standalone-viewer");
    const viewer = createViewer(article);
    document.body.replaceChildren(viewer.shell, viewer.libraryDialog);
    if (viewer.settingsDialog) document.body.append(viewer.settingsDialog);
    restoringSession = true;
    createTab(viewer);
    restoringSession = false;
    document.documentElement.dataset.linguamarkMarkdown = "ready";
    document.title = "Nacre";
    initializeNativeNavigation(viewer);
    initializeViewerLibrary(viewer);
    void initializeFileOpening(viewer);
  } catch (error: unknown) {
    showDirectoryNotice("阅读器初始化失败，请重启应用");
    document.documentElement.dataset.linguamarkMarkdown = "error";
    logWarn("content", "markdown.standalone.failed", { errorName: errorName(error) });
  }
}

async function initializeFileOpening(viewer: ViewerElements): Promise<void> {
  const initialNavigation = navigationSequence;
  let queue = Promise.resolve(false);
  const drain = (): Promise<boolean> => {
    queue = queue.then(async () => {
      let opened = false;
      do {
        const entry = await takeOpenedFile();
        if (!entry) break;
        await openExternalViewerItem(entry, viewer);
        opened = true;
      } while (isNativeMac);
      return opened;
    }).catch((error: unknown) => {
      ++navigationSequence;
      showDirectoryNotice(errorMessage(error));
      // A failed explicit open must not be replaced by a restored document.
      return true;
    });
    return queue;
  };
  try {
    if (isNativeMac) {
      addEventListener("folio-system-open", () => { void drain(); });
    } else {
      await listenTauri<"back" | "forward">("document-navigation", ({ payload }) => {
        if (payload === "back" || payload === "forward") void navigateHistory(payload, viewer);
      });
      await listenTauri("document-close-tab", () => {
        if (activeTab && (activeTab.item || tabs.length > 1)) closeTab(activeTab, viewer);
      });
      await listenTauri("native-file-opened", () => { void drain(); });
    }
    updateNavigationMenu(viewer);
    const opened = await drain();
    if (!opened && initialNavigation === navigationSequence && getSettings().restoreSession) {
      await restoreSession(viewer);
    }
    await viewerLibraryReady?.catch(() => undefined);

  } catch (error: unknown) {
    showDirectoryNotice(`无法接收系统文件打开请求：${errorMessage(error)}`);
  }
}

function createEmptyViewerArticle(): HTMLElement {
  const article = document.createElement("article");
  article.id = "write";
  article.className = "linguamark-empty-viewer";
  article.dataset.linguamarkIgnore = "";
  const home = document.createElement("div");
  home.className = "linguamark-empty-viewer-home";
  const message = document.createElement("div");
  message.className = "linguamark-empty-viewer-message";
  const title = document.createElement("p");
  title.className = "linguamark-empty-viewer-title";
  title.textContent = "开始阅读";
  const description = document.createElement("p");
  description.textContent = "从侧栏选择文档，或打开文件与目录。";
  const actions = document.createElement("div");
  actions.className = "linguamark-empty-viewer-actions";
  for (const [action, label] of [["file", "打开文件"], ["directory", "打开目录"]] as const) {
    const button = document.createElement("button");
    button.type = "button";
    button.dataset.emptyOpen = action;
    button.textContent = label;
    actions.append(button);
  }
  const formats = document.createElement("p");
  formats.className = "linguamark-empty-viewer-formats";
  formats.textContent = "支持 Markdown、JSON、HTML 和 PDF";
  message.append(title, description, actions, formats);

  const library = document.createElement("div");
  library.className = "linguamark-markdown-library-grid linguamark-empty-viewer-library";
  const favorites = createViewerLibrarySection("收藏");
  favorites.list.dataset.viewerItems = "favorites";
  const recents = createViewerLibrarySection("最近打开");
  recents.list.dataset.viewerItems = "recents";
  library.append(recents.section, favorites.section);
  home.append(message, library);
  article.append(home);
  return article;
}

function createArticle(source: string, kind: "markdown" | "html" = "markdown"): { article: HTMLElement; customCss: string } {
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
    FORBID_ATTR: ["srcdoc", "data-tauri-drag-region"],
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
    scopedRules.length > 0 ? `@scope (.linguamark-markdown-content:not([data-inactive]) > #write) {\n${scopedRules.join("\n")}\n}` : "",
  ].filter(Boolean).join("\n");
}

function replaceCustomStyle(css: string): void {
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

async function renderDiagrams(article: HTMLElement): Promise<void> {
  const panels = [...article.querySelectorAll<HTMLElement>(".md-diagram-panel")];
  if (panels.length === 0) return;

  const renderId = ++diagramRenderSequence;
  const mermaid = await initializeMermaid();
  if (!isRetainedArticle(article)) return;
  for (const [index, panel] of panels.entries()) {
    const source = panel.querySelector("code")?.textContent ?? "";
    const diagramId = `linguamark-mermaid-${renderId}-${index}`;
    try {
      if (!isRetainedArticle(article)) return;
      const { svg } = await mermaid.render(diagramId, source);
      removeMermaidScratch(diagramId);
      if (!isRetainedArticle(article)) {
        removeMermaidScratch(diagramId);
        return;
      }
      panel.innerHTML = svg;
      secureInteractiveContent(panel);
    } catch (error: unknown) {
      removeMermaidScratch(diagramId);
      panel.querySelector("pre")?.setAttribute("data-render-error", "true");
      logWarn("content", "markdown.mermaid.failed", { diagramIndex: index, errorName: errorName(error) });
    }
  }
}

function removeMermaidScratch(diagramId: string): void {
  document.getElementById(`d${diagramId}`)?.remove();
}

function createDocumentPane(article: HTMLElement = createEmptyViewerArticle()): HTMLElement {
  const content = document.createElement("div");
  content.className = "linguamark-markdown-content";
  content.tabIndex = 0;
  content.id = `linguamark-tab-panel-${++nextPaneId}`;
  content.setAttribute("role", "tabpanel");
  content.setAttribute("aria-label", "阅读正文");
  content.append(article);
  return content;
}

function createViewer(article: HTMLElement): ViewerElements {
  const settingsPage = isTauri() || isNativeMac ? undefined : createSettingsPage();
  const openSettings = (): void => {
    if (settingsPage) {
      settingsPage.open();
    } else {
      void invoke("open_settings_window").catch(() => showDirectoryNotice("无法打开设置窗口"));
    }
  };
  const documentSidebar = createTableOfContents(article);
  const toolbar = document.createElement("header");
  toolbar.className = "linguamark-markdown-toolbar";
  toolbar.dataset.linguamarkUi = "";
  toolbar.dataset.tauriDragRegion = "deep";

  const backButton = document.createElement("button");
  backButton.type = "button";
  backButton.className = "linguamark-markdown-directory-button";
  backButton.disabled = true;
  backButton.title = "后退（⌘[ / Ctrl+[）";
  backButton.setAttribute("aria-label", "返回上一个浏览页面");
  backButton.append(createToolbarIcon("back"));
  backButton.addEventListener("click", () => { void navigateHistory("back", viewer); });

  const forwardButton = document.createElement("button");
  forwardButton.type = "button";
  forwardButton.className = "linguamark-markdown-directory-button";
  forwardButton.disabled = true;
  forwardButton.title = "前进（⌘] / Ctrl+]）";
  forwardButton.setAttribute("aria-label", "前进到下一个浏览页面");
  forwardButton.append(createToolbarIcon("forward"));
  forwardButton.addEventListener("click", () => { void navigateHistory("forward", viewer); });

  const sidebarToggle = document.createElement("button");
  sidebarToggle.type = "button";
  sidebarToggle.className = "linguamark-markdown-directory-button";
  sidebarToggle.setAttribute("aria-controls", "linguamark-markdown-toc");
  sidebarToggle.append(createToolbarIcon("sidebar"));
  const sidebarControl = document.createElement("button");
  sidebarControl.type = "button";
  sidebarControl.className = "linguamark-markdown-directory-button";
  sidebarControl.setAttribute("aria-controls", "linguamark-markdown-toc");
  sidebarControl.append(createToolbarIcon("list"));

  const fileName = document.createElement("span");
  fileName.className = "linguamark-markdown-file-name";
  fileName.textContent = "未打开文档";
  fileName.title = fileName.textContent;

  const widthButton = document.createElement("button");
  widthButton.type = "button";
  widthButton.className = "linguamark-markdown-directory-button linguamark-markdown-width-button";
  widthButton.setAttribute("aria-pressed", "false");
  const widthIcon = createToolbarIcon("width");
  const widthLabel = document.createElement("span");
  widthLabel.className = "linguamark-markdown-action-label";
  widthButton.append(widthIcon, widthLabel);
  const setFullWidth = (fullWidth: boolean): void => {
    document.body.classList.toggle("linguamark-full-width", fullWidth);
    widthButton.setAttribute("aria-pressed", String(fullWidth));
    widthLabel.textContent = fullWidth ? "整屏宽度" : "固定宽度";
    const nextMode = fullWidth ? "固定宽度" : "整屏宽度";
    widthButton.setAttribute("aria-label", `当前${widthLabel.textContent}，点击切换为${nextMode}`);
    widthButton.title = `切换为${nextMode}`;
  };
  widthButton.addEventListener("click", () => {
    const readingWidth = getSettings().readingWidth === "full" ? "fixed" : "full";
    const error = updateSettings({ readingWidth });
    if (error) showDirectoryNotice(error);
  });

  subscribeSettings((settings) => {
    applyTypography(settings);
    setFullWidth(settings.readingWidth === "full");
    document.documentElement.classList.toggle("linguamark-reload-scroll-animation", settings.reloadAnimation);
  });

  const favoriteButton = document.createElement("button");
  favoriteButton.type = "button";
  favoriteButton.className = "linguamark-markdown-directory-button linguamark-markdown-favorite-button";
  favoriteButton.disabled = true;
  favoriteButton.setAttribute("aria-pressed", "false");
  const favoriteIcon = document.createElement("span");
  favoriteIcon.className = "linguamark-markdown-action-icon";
  favoriteIcon.setAttribute("aria-hidden", "true");
  favoriteIcon.append(createToolbarIcon("star"));
  const favoriteLabel = document.createElement("span");
  favoriteLabel.className = "linguamark-markdown-action-label";
  favoriteLabel.textContent = "收藏";
  favoriteButton.append(favoriteIcon, favoriteLabel);

  const libraryButton = document.createElement("button");
  libraryButton.type = "button";
  libraryButton.className = "linguamark-markdown-directory-button linguamark-markdown-library-button";
  libraryButton.setAttribute("aria-haspopup", "dialog");
  libraryButton.setAttribute("aria-controls", "linguamark-markdown-library");
  libraryButton.setAttribute("aria-label", "快捷打开收藏与最近项目");
  libraryButton.title = "快捷打开";
  const libraryIcon = createToolbarIcon("library");
  const libraryLabel = document.createElement("span");
  libraryLabel.className = "linguamark-markdown-action-label";
  libraryLabel.textContent = "快捷打开";
  libraryButton.append(libraryIcon, libraryLabel);

  const actions = document.createElement("div");
  actions.className = "linguamark-markdown-toolbar-actions folio-toolbar-group";
  actions.setAttribute("role", "group");
  actions.setAttribute("aria-label", "文件与阅读工具");
  const settingsButton = document.createElement("button");
  settingsButton.type = "button";
  settingsButton.className = "linguamark-markdown-directory-button";
  settingsButton.append(createToolbarIcon("settings"));
  settingsButton.setAttribute("aria-label", "设置");
  settingsButton.title = "设置（⌘, / Ctrl+,）";
  if (settingsPage) {
    settingsButton.setAttribute("aria-haspopup", "dialog");
    settingsButton.setAttribute("aria-controls", "reader-settings");
  }
  settingsButton.addEventListener("click", openSettings);
  const bookmarkButton = document.createElement("button");
  bookmarkButton.type = "button";
  bookmarkButton.className = "linguamark-markdown-directory-button";
  bookmarkButton.append(createToolbarIcon("bookmark"));
  bookmarkButton.title = "收藏当前位置为阅读书签";
  bookmarkButton.setAttribute("aria-label", bookmarkButton.title);
  bookmarkButton.addEventListener("click", () => { void toggleReadingBookmark(viewer); });
  const backlinksButton = document.createElement("button");
  backlinksButton.type = "button";
  backlinksButton.className = "linguamark-markdown-directory-button";
  backlinksButton.textContent = "↩";
  backlinksButton.title = "查看文件夹反向链接";
  backlinksButton.setAttribute("aria-label", backlinksButton.title);
  backlinksButton.setAttribute("aria-haspopup", "dialog");
  backlinksButton.disabled = true;
  backlinksButton.addEventListener("click", () => { void showFolderBacklinks(viewer); });
  actions.append(sidebarControl, widthButton, favoriteButton, bookmarkButton, backlinksButton, libraryButton, settingsButton);
  const history = document.createElement("div");
  history.className = "folio-toolbar-group folio-toolbar-history";
  history.setAttribute("role", "group");
  history.setAttribute("aria-label", "文档历史");
  history.append(backButton, forwardButton);
  const navigation = document.createElement("div");
  navigation.className = "linguamark-markdown-toolbar-navigation";
  navigation.append(sidebarToggle, history);
  sidebarToggle.classList.add("folio-sidebar-toggle");
  toolbar.append(navigation, fileName, actions);

  const tabBar = document.createElement("div");
  tabBar.className = "linguamark-tab-bar";
  tabBar.dataset.linguamarkUi = "";

  const shell = document.createElement("div");
  shell.className = "linguamark-markdown-shell";
  const reader = document.createElement("main");
  reader.className = "linguamark-reader";
  reader.setAttribute("aria-label", "文档阅读区");
  const canSkipHiddenLayout = CSS.supports("content-visibility", "hidden");
  let content = createDocumentPane(article);
  const contentHost = document.createElement("div");
  contentHost.className = "linguamark-page-host";
  contentHost.append(content);
  const resizer = document.createElement("div");
  resizer.className = "linguamark-markdown-toc-resizer";
  resizer.dataset.linguamarkUi = "";
  resizer.tabIndex = -1;
  resizer.setAttribute("role", "separator");
  resizer.setAttribute("aria-controls", "linguamark-markdown-toc");
  resizer.setAttribute("aria-orientation", "vertical");
  resizer.setAttribute("aria-valuemin", "200");
  resizer.title = "拖动调整侧栏宽度";
  const backdrop = document.createElement("button");
  backdrop.type = "button";
  backdrop.className = "linguamark-markdown-toc-backdrop";
  backdrop.dataset.linguamarkUi = "";
  backdrop.setAttribute("aria-label", "关闭侧栏");

  const characterCountLabel = document.createElement("output");
  characterCountLabel.className = "linguamark-markdown-character-count";
  characterCountLabel.dataset.linguamarkUi = "";
  characterCountLabel.setAttribute("aria-live", "polite");
  const setContentCount = (source: string): void => {
    const formatted = contentCount(source).toLocaleString("zh-CN");
    characterCountLabel.textContent = `${formatted} 字词`;
    characterCountLabel.setAttribute("aria-label", `当前内容共 ${formatted} 字词`);
  };
  setContentCount("");

  const library = createQuickOpen(
    (item) => { void openViewerItem(item, viewer); },
    () => {
      if (!document.querySelector("body > dialog[open]")) viewer.content.focus({ preventScroll: true });
    },
  );
  reader.append(toolbar, tabBar, contentHost, characterCountLabel);
  shell.append(reader, resizer, backdrop);

  const narrowScreen = matchMedia("(max-width: 900px)");
  const minimumSidebarWidth = 200;
  const defaultSidebarWidth = 244;
  const sidebars: Record<SidebarView, HTMLElement | undefined> = {
    files: undefined,
    outline: documentSidebar,
  };
  const sidebarLabels: Record<SidebarView, string> = {
    files: "文件树",
    outline: "文章目录",
  };
  let activeSidebar: HTMLElement | undefined;
  let sidebarView: SidebarView = "outline";
  let sidebarOpen = false;
  let sidebarWidth = defaultSidebarWidth;
  let sidebarResizePointer: number | undefined;
  const maximumSidebarWidth = (): number => Math.max(defaultSidebarWidth, Math.floor(innerWidth / 2));
  const setSidebarWidth = (width: number): void => {
    const maximum = maximumSidebarWidth();
    sidebarWidth = Math.min(Math.max(Math.round(width), minimumSidebarWidth), maximum);
    shell.style.setProperty("--linguamark-markdown-toc-width", `${sidebarWidth}px`);
    resizer.setAttribute("aria-valuemax", String(maximum));
    resizer.setAttribute("aria-valuenow", String(sidebarWidth));
    resizer.setAttribute("aria-valuetext", `${sidebarWidth} 像素`);
  };
  const syncSidebar = (): void => {
    const nextSidebar = sidebars[sidebarView];
    if (activeSidebar !== nextSidebar) {
      activeSidebar?.remove();
      activeSidebar = nextSidebar;
      if (activeSidebar) shell.insertBefore(activeSidebar, reader);
    }
    sidebarControl.disabled = !sidebars.files || !sidebars.outline;
    sidebarToggle.disabled = !sidebars.files && !sidebars.outline;
    resizer.setAttribute("aria-label", `调整${sidebarLabels[sidebarView]}宽度`);
    shell.classList.toggle("has-no-toc", !activeSidebar);
  };
  const setSidebarOpen = (open: boolean): void => {
    sidebarOpen = Boolean(activeSidebar) && open;
    document.body.classList.toggle("linguamark-toc-open", sidebarOpen);
    sidebarToggle.setAttribute("aria-expanded", String(sidebarOpen));
    sidebarToggle.title = sidebarOpen ? "隐藏侧栏" : "显示侧栏";
    sidebarToggle.setAttribute("aria-label", sidebarToggle.title);
    const nextView = sidebarView === "files" ? "outline" : "files";
    sidebarControl.title = `当前：${sidebarLabels[sidebarView]}；切换到${sidebarLabels[nextView]}`;
    sidebarControl.setAttribute("aria-label", sidebarControl.title);
    resizer.tabIndex = sidebarOpen && !narrowScreen.matches ? 0 : -1;
    backdrop.hidden = !sidebarOpen;
  };
  let syncNativeReader: (() => void) | undefined;
  const setSidebar = (view: SidebarView, sidebar: HTMLElement | undefined, activate = false): void => {
    const wasOpen = sidebarOpen;
    sidebars[view] = sidebar;
    const shouldActivate = Boolean(activate && sidebar && (view === "files" || !sidebars.files));
    if (shouldActivate) sidebarView = view;
    if (!sidebars[sidebarView]) sidebarView = sidebars.files ? "files" : "outline";
    syncSidebar();
    setSidebarOpen(shouldActivate ? !narrowScreen.matches : wasOpen);
    syncNativeReader?.();
  };

  resizer.addEventListener("pointerdown", (event) => {
    if (event.button !== 0 || sidebarResizePointer !== undefined || narrowScreen.matches || !sidebarOpen) return;
    sidebarResizePointer = event.pointerId;
    resizer.setPointerCapture(event.pointerId);
    document.body.classList.add("linguamark-toc-resizing");
    event.preventDefault();
  });
  resizer.addEventListener("pointermove", (event) => {
    if (event.pointerId !== sidebarResizePointer) return;
    setSidebarWidth(event.clientX - shell.getBoundingClientRect().left);
  });
  const finishSidebarResize = (event: PointerEvent): void => {
    if (event.pointerId !== sidebarResizePointer) return;
    if (resizer.hasPointerCapture(event.pointerId)) resizer.releasePointerCapture(event.pointerId);
    sidebarResizePointer = undefined;
    document.body.classList.remove("linguamark-toc-resizing");
  };
  resizer.addEventListener("pointerup", finishSidebarResize);
  resizer.addEventListener("pointercancel", finishSidebarResize);
  resizer.addEventListener("lostpointercapture", () => {
    sidebarResizePointer = undefined;
    document.body.classList.remove("linguamark-toc-resizing");
  });
  resizer.addEventListener("keydown", (event) => {
    let width: number;
    if (event.key === "ArrowLeft") width = sidebarWidth - 16;
    else if (event.key === "ArrowRight") width = sidebarWidth + 16;
    else if (event.key === "Home") width = minimumSidebarWidth;
    else if (event.key === "End") width = maximumSidebarWidth();
    else return;
    event.preventDefault();
    setSidebarWidth(width);
  });
  sidebarToggle.addEventListener("click", () => setSidebarOpen(!sidebarOpen));
  sidebarControl.addEventListener("click", () => {
    const view = sidebarView === "files" ? "outline" : "files";
    if (!sidebars[view]) return;
    sidebarView = view;
    syncSidebar();
    setSidebarOpen(true);
    syncNativeReader?.();
  });
  backdrop.addEventListener("click", () => setSidebarOpen(false));
  shell.addEventListener("click", (event) => {
    if (narrowScreen.matches
      && event.target instanceof Element
      && event.target.closest("#linguamark-markdown-toc a, #linguamark-markdown-toc button[data-directory-path]")) {
      setSidebarOpen(false);
    }
  });
  narrowScreen.addEventListener("change", (event) => setSidebarOpen(Boolean(activeSidebar) && !event.matches));
  addEventListener("resize", () => {
    if (!narrowScreen.matches) setSidebarWidth(sidebarWidth);
  }, { passive: true });
  addEventListener("keydown", (event) => {
    if (event.key === "Escape" && sidebarOpen && !settingsPage?.dialog.open) setSidebarOpen(false);
  });
  setSidebarWidth(defaultSidebarWidth);
  setSidebar("outline", documentSidebar, true);

  const viewer: ViewerElements = {
    toolbar,
    tabBar,
    shell,
    reader,
    get content() { return content; },
    contentHost,
    setContent(next) {
      if (content === next) return;
      const moveFocus = content.contains(document.activeElement);
      if (canSkipHiddenLayout) content.style.contentVisibility = "hidden";
      else content.inert = true;
      content.dataset.inactive = "";
      content.style.pointerEvents = "none";
      content.tabIndex = -1;
      content.style.opacity = "0";
      content.setAttribute("aria-hidden", "true");
      if (!tabs.some(tab => tab.page?.content === content)) content.remove();
      content = next;
      if (!contentHost.contains(content)) contentHost.append(content);
      content.inert = false;
      content.style.pointerEvents = "";
      content.style.contentVisibility = "";
      delete content.dataset.inactive;
      content.tabIndex = 0;
      content.style.opacity = "";
      content.removeAttribute("aria-hidden");
      content.style.width = "";
      content.style.height = "";
      if (activeTab) content.setAttribute("aria-labelledby", `document-tab-${activeTab.id}`);
      if (moveFocus) content.focus({ preventScroll: true });
    },
    fileName,
    backButton,
    forwardButton,
    favoriteButton,
    backlinksButton,
    favoriteIcon,
    favoriteLabel,
    libraryButton,
    libraryDialog: library.dialog,
    settingsDialog: settingsPage?.dialog,
    openSettings,
    quickOpen: library,
    setSidebar,
    openSidebar() {
      setSidebarOpen(true);
    },
    setPath(path) {
      fileName.textContent = path.replaceAll("\\", "/").split("/").filter(Boolean).at(-1) ?? path;
      fileName.title = path;
    },
    setContentCount,
    setActiveFile() {
      const sidebar = sidebars.files;
      if (sidebar) setActiveDirectoryPath(currentDirectoryPath(viewer.currentItem, viewer.fileTreeRootName, sidebar), sidebar, false);
      syncNativeReader?.();
    },
    captureView() {
      return {
        outline: sidebars.outline,
        fileName: fileName.textContent ?? "", filePath: fileName.title,
        count: characterCountLabel.textContent ?? "", countLabel: characterCountLabel.getAttribute("aria-label") ?? "",
      };
    },
    captureScrolls() {
      // The file tree belongs to the window; only document outlines follow a tab.
      return sidebars.outline ? [{ element: sidebars.outline, top: sidebars.outline.scrollTop, left: sidebars.outline.scrollLeft }] : [];
    },
    restoreView(state) {
      setSidebar("outline", state.outline);
      fileName.textContent = state.fileName;
      fileName.title = state.filePath;
      characterCountLabel.textContent = state.count;
      characterCountLabel.setAttribute("aria-label", state.countLabel);
    },
    hasSidebar: (sidebar) => sidebars.files === sidebar || sidebars.outline === sidebar,
  };
  if (isNativeMac) {
    document.documentElement.classList.add("folio-native-reader");
    const fileRows = (): HTMLButtonElement[] => [...(sidebars.files?.querySelectorAll<HTMLButtonElement>(
      "button.linguamark-directory-file[data-directory-path]",
    ) ?? [])];
    const outlineRows = (): HTMLAnchorElement[] => [...(sidebars.outline?.querySelectorAll<HTMLAnchorElement>(
      ".linguamark-markdown-toc-list a[href]",
    ) ?? [])];
    let pendingState = false;
    const sync = (): void => {
      if (pendingState) return;
      pendingState = true;
      // Native chrome must update even while an empty-state overlay occludes WebKit.
      queueMicrotask(() => {
        pendingState = false;
        void invoke("reader_state", {
          tabs: tabs.map(tab => {
            const item = tab.item;
            const directoryOpen = item?.kind === "directory" && (tab === activeTab
              ? viewer.currentItem?.kind === "directory" && viewer.currentItem.path === item.path
              : Boolean(tab.page));
            return {
              id: tab.id,
              title: item ? item.path.split("/").filter(Boolean).at(-1) ?? item.path : "",
              selected: tab === activeTab,
              file: item?.kind === "file",
              path: directoryOpen ? item.path : undefined,
            };
          }),
          splitTabID: viewer.splitTab?.id ?? null,
          rows: fileRows().map((item, id) => ({id, title: item.querySelector(".linguamark-directory-file-name")?.textContent?.trim() ?? item.textContent?.trim() ?? "",
            selected: item.classList.contains("is-active"), path: item.dataset.directoryPath ?? null })),
          outline: outlineRows().map((item, id) => ({ id, title: item.textContent?.trim() ?? "", selected: false })),
          folder: sidebars.files?.querySelector<HTMLElement>(".linguamark-directory-breadcrumb")?.title ?? "",
          directoryNotice: document.querySelector(".linguamark-directory-notice")?.textContent ?? "",
          documentPath: viewer.currentItem?.kind === "file" ? viewer.currentItem.path : "",
          wordCount: characterCountLabel.textContent ?? "",
          documentOpen: viewer.currentItem?.kind === "file",
          folderOpen: viewer.currentItem?.kind === "directory",
          canAllowFolder: Boolean(sidebars.files?.querySelector(".linguamark-directory-file:not([data-directory-path])")),
          canSearchFolder: Boolean(viewer.fileTreeRootName),
          canShowBacklinks: Boolean(folderBacklinkTarget(viewer)),
          pdf: currentPdf ? { ...currentPdf.getState(), count: currentPdf.pageCount() } : null,
          library: [
            ...viewerFavorites.map(item => ({ item, section: item.bookmark ? "阅读书签" : "收藏" })),
            ...viewerRecents.filter(item => !isViewerFavorite(item)).map(item => ({ item, section: "最近打开" })),
          ].map(({ item, section }) => ({ id: libraryItemKey(item), path: item.path,
            title: item.bookmark?.label ?? displayFileName(item.path), section })),
          sidebarFavorites: viewerFavorites.filter(item => item.kind === "file" && !item.bookmark)
            .map(item => ({ id: libraryItemKey(item), path: item.path, title: displayFileName(item.path), section: "Favorites" })),
          sidebarRecents: viewerRecents.filter(item => item.kind === "file")
            .map(item => ({ id: libraryItemKey(item), path: item.path, title: displayFileName(item.path), section: "Recent reading" })),
          preferences: getSettings(),
        }).catch((error: unknown) => showDirectoryNotice(errorMessage(error)));
      });
    };
    syncNativeReader = sync;
    const observer = new MutationObserver(sync);
    observer.observe(tabBar, { subtree: true, childList: true, attributes: true, attributeFilter: ["aria-selected"] });
    observer.observe(library.dialog, { subtree: true, childList: true });
    shell.addEventListener("folio:pdf-state", sync);
    shell.addEventListener("folio:library-state", sync);
    addEventListener("folio:directory-notice", sync);
    shell.addEventListener("folio:find-state", (event) => {
      if (!(event.target instanceof HTMLElement)) return;
      const summary = event.target.querySelector("output")?.textContent ?? "";
      const hasMatches = event.target.querySelector<HTMLButtonElement>("button")?.disabled === false;
      void invoke("find_state", { summary, hasMatches }).catch(() => undefined);
    });
    addEventListener("linguamark:content-replaced", () => { void invoke("close_find").catch(() => undefined); });
    subscribeSettings(sync);
    const searchResults: WorkspaceSearchResult[] = [];
    let inspectorBacklinks: { source: string; paths: string[] } | undefined;
    let inspectorSequence = 0;
    let searchSequence = 0;
    folioWindow.folioAction = async (action, value) => {
      const tab = typeof value === "number" ? tabs.find(candidate => candidate.id === value) : activeTab;
      switch (action) {
        case "systemOpen": dispatchEvent(new Event("folio-system-open")); break;
        case "open": void chooseNative(false, viewer); break;
        case "openFolder": void chooseNative(true, viewer); break;
        case "newTab": createTab(viewer); break;
        case "selectTab":
          if (tab && tab !== activeTab) await activateTab(tab, viewer);
          sync();
          break;
        case "closeTab": if (tab && (tab.item || tabs.length > 1)) closeTab(tab, viewer); break;
        case "copyTabPath": case "revealTab": {
          if (typeof value === "number" && tab?.item?.kind === "file") {
            await invoke(action === "copyTabPath" ? "copy_path" : "reveal_file", { path: tab.item.path });
          }
          break;
        }
        case "splitTab": if (typeof value === "number" && tab) await toggleSplitTab(tab, viewer); break;
        case "closeSplit": if (viewer.splitTab) await toggleSplitTab(viewer.splitTab, viewer); break;
        case "back": case "forward": void navigateHistory(action, viewer); break;
        case "outlineRow": if (typeof value === "number") outlineRows()[value]?.click(); break;
        case "workspaceFile": {
          if (!isRecord(value) || typeof value.path !== "string" || typeof value.root !== "string"
            || !value.path.startsWith(`${value.root.replace(/\/$/u, "")}/`)) break;
          await openExternalViewerItem({ kind: "file", path: value.path }, viewer, value.root);
          sync();
          return viewer.currentItem?.kind === "file" ? viewer.currentItem.path : "";
        }
        case "openFileNewTab": {
          if (!isRecord(value) || typeof value.path !== "string" || !value.path.startsWith("/")
            || directoryFileKind(value.path) === "other") break;
          const root = typeof value.root === "string" && value.root ? value.root : undefined;
          if (root && !value.path.startsWith(`${root.replace(/\/$/u, "")}/`)) break;
          await openExternalViewerItem({ kind: "file", path: value.path }, viewer, root, true);
          break;
        }
        case "sidebarRow": if (typeof value === "number") fileRows()[value]?.click(); break;
        case "sidebarReveal": {
          if (typeof value === "number") {
            const path = fileRows()[value]?.dataset.directoryPath;
            if (path && viewer.fileTreeRootName) await invoke("reveal_file", { path: `${viewer.fileTreeRootName.replace(/\/$/u, "")}/${path}` });
          }
          break;
        }
        case "favorite": favoriteButton.click(); break;
        case "favoriteFile": {
          if (typeof value === "string" && value.startsWith("/") && directoryFileKind(value) !== "other") {
            await toggleViewerFavorite(viewer, { kind: "file", path: value });
            sync();
          }
          break;
        }
        case "bookmark": bookmarkButton.click(); break;
        case "libraryItem": {
          const item = [...viewerFavorites, ...viewerRecents].find(candidate => libraryItemKey(candidate) === value);
          if (!item) break;
          await openViewerItem(item, viewer);
          sync();
          return viewer.currentItem?.kind === "file" ? viewer.currentItem.path : "";
        }
        case "inspectorBacklinks": {
          const item = viewer.currentItem;
          if (!folderBacklinkTarget(viewer) && item?.kind === "file" && item.path === value
            && directoryFileKind(item.path) === "markdown") {
            const navigation = navigationSequence;
            const parent = item.path.slice(0, item.path.lastIndexOf("/")) || "/";
            const directory = await resolveLinkTarget(item.path, parent);
            if (!directory || navigation !== navigationSequence || viewer.currentItem?.path !== item.path) {
              return { summary: "已取消文件夹访问授权", rows: [] };
            }
            await showFolder(directory.path, viewer, item.path);
          }
          const target = folderBacklinkTarget(viewer);
          if (!target || target.path !== value) return { summary: "没有可用的反向链接", rows: [] };
          const sequence = ++inspectorSequence;
          inspectorBacklinks = undefined;
          const paths: string[] = [];
          const rows: { id: number; title: string; detail: string }[] = [];
          const current = (): boolean => {
            const latest = folderBacklinkTarget(viewer);
            return sequence === inspectorSequence && latest?.path === target.path && latest.root === target.root;
          };
          const summary = await collectFolderBacklinks(target, current, (path, title) => {
            rows.push({ id: paths.length, title, detail: "" });
            paths.push(path);
          }, true);
          if (!current()) return { summary: "", rows: [] };
          inspectorBacklinks = { source: target.path, paths };
          return { summary, rows };
        }
        case "openInspectorBacklink": {
          if (!isRecord(value) || typeof value.id !== "number" || !inspectorBacklinks) break;
          const target = folderBacklinkTarget(viewer);
          if (target?.path !== inspectorBacklinks.source || value.source !== target.path) break;
          const path = inspectorBacklinks.paths[value.id];
          if (path) await openItemInTab({ kind: "file", path }, viewer, target.root);
          break;
        }
        case "folderSearch": case "backlinks": {
          const sequence = ++searchSequence;
          const root = viewer.fileTreeRootName;
          const current = (): boolean => searchSequence === sequence && root === viewer.fileTreeRootName;
          searchResults.length = 0;
          const query = typeof value === "string" ? value.trim() : "";
          const add = (result: WorkspaceSearchResult): void => { if (current()) searchResults.push(result); };
          const target = folderBacklinkTarget(viewer);
          try {
            const summary = action === "backlinks" && target
              ? await collectFolderBacklinks(target, current, (path, relative) => add({ path, relative }), true)
              : action === "folderSearch" && root
                ? await searchWorkspace(root, query, source => searchableDocumentText(createArticle(source).article), current, add)
                : "请先打开当前文件夹";
            if (current()) return { summary, rows: searchResults.map(({ relative, excerpt }, id) => ({ id, title: relative, detail: excerpt ?? "" })) };
          } catch {
            if (current()) return { summary: "无法读取文件夹", rows: [] };
          }
          return { summary: "", rows: [] };
        }
        case "cancelFolderSearch": ++searchSequence; searchResults.length = 0; break;
        case "openSearchResult": {
          if (!isRecord(value) || typeof value.id !== "number") break;
          const result = searchResults[value.id];
          if (result) {
            await openItemInTab({ kind: "file", path: result.path }, viewer, viewer.fileTreeRootName);
            if (result.excerpt && typeof value.query === "string") viewer.findInDocument?.(value.query);
          }
          break;
        }
        case "pdfPage": if (typeof value === "number") currentPdf?.goToPage(value); break;
        case "pdfMode": case "pdfZoom": {
          const selectors = currentPdf?.article.querySelectorAll<HTMLSelectElement>(".linguamark-pdf-toolbar select");
          const control = selectors?.[action === "pdfMode" ? 0 : 1];
          if (control && typeof value === "string" && [...control.options].some(option => option.value === value)) {
            control.value = value;
            control.dispatchEvent(new Event("change"));
          }
          break;
        }
        case "documentFind": {
          if (typeof value === "string") viewer.findInDocument?.(value);
          break;
        }
        case "findNext": case "findPrevious": case "closeFind": {
          const search = viewer.reader.querySelector(".linguamark-document-search");
          const buttons = search?.querySelectorAll<HTMLButtonElement>("button");
          buttons?.[action === "findPrevious" ? 0 : action === "findNext" ? 1 : 2]?.click();
          break;
        }
        case "allowFolder": sidebars.files?.querySelector<HTMLButtonElement>(".linguamark-directory-file:not([data-directory-path])")?.click(); break;
        case "width": widthButton.click(); break;
        case "reload": {
          if (!pickerOpen && viewer.currentItem?.kind === "file") {
            directoryImageCache.clear();
            await openNativeFile(viewer.currentItem.path, viewer);
          }
          break;
        }
        case "settings": {
          if (!isRecord(value)) break;
          const error = updateSettings(value);
          if (error) throw new Error(error);
          break;
        }
      }
    };
    sync();
  }
  return viewer;
}

function createViewerLibrarySection(titleText: string): { section: HTMLElement; list: HTMLUListElement } {
  const section = document.createElement("section");
  section.className = "linguamark-markdown-library-section";
  const title = document.createElement("h3");
  title.textContent = titleText;
  const list = document.createElement("ul");
  list.className = "linguamark-markdown-library-list";
  section.append(title, list);
  return { section, list };
}

function initializeViewerLibrary(viewer: ViewerElements): void {
  renderViewerLibrary(viewer);
  viewer.favoriteButton.addEventListener("click", () => {
    void toggleViewerFavorite(viewer);
  });
  viewer.libraryButton.addEventListener("click", () => {
    openViewerLibrary(viewer);
  });

  viewerLibraryReady = readLibrary().then((stored) => {
    viewerFavorites = readViewerItems(stored[VIEWER_FAVORITES_KEY]);
    viewerRecents = readViewerItems(stored[VIEWER_RECENTS_KEY], MAX_VIEWER_RECENTS);
    // An existing list (even an empty one) is the user's saved choice; only legacy data has no entry.

    viewerLibraryLoaded = true;
    updateViewerFavoriteButton(viewer);
    renderViewerLibrary(viewer);

  });

  void viewerLibraryReady
    .catch((error: unknown) => {
      logWarn("content", "markdown.library.initialize.failed", { errorName: errorName(error) });
      showDirectoryNotice("无法读取收藏与最近浏览记录");
    });
}

async function toggleViewerFavorite(viewer: ViewerElements, item: ViewerItem | undefined = viewer.currentItem): Promise<void> {
  if (!viewerLibraryLoaded || !item) return;
  const previous = viewerFavorites;
  const key = libraryItemKey(item);
  const saved = viewerFavorites.some((favorite) => libraryItemKey(favorite) === key);
  viewerFavorites = saved
    ? viewerFavorites.filter((favorite) => libraryItemKey(favorite) !== key)
    : [item, ...viewerFavorites];
  updateViewerFavoriteButton(viewer);
  renderViewerLibrary(viewer);

  try {
    await writeLibrary({ [VIEWER_FAVORITES_KEY]: viewerFavorites });
  } catch (error: unknown) {
    viewerFavorites = previous;
    updateViewerFavoriteButton(viewer);
    renderViewerLibrary(viewer);
    logWarn("content", "markdown.favorite.save.failed", { errorName: errorName(error) });
    showDirectoryNotice("收藏保存失败");
  }
}

function openViewerLibrary(viewer: ViewerElements): void {
  try {
    viewer.quickOpen.open();
  } catch (error: unknown) {
    logWarn("content", "markdown.library.open.failed", { errorName: errorName(error) });
    showDirectoryNotice("无法打开收藏列表");
  }
}

function setViewerCurrentItem(viewer: ViewerElements, item: ViewerItem): void {
  viewer.currentItem = item;
  updateViewerFavoriteButton(viewer);
}

async function openExternalViewerItem(item: ViewerItem, viewer: ViewerElements, root?: string, newTab = false): Promise<void> {
  const opened = await openItemInTab(item, viewer, root, undefined, newTab);
  const ready = viewerLibraryReady;
  if (!opened || !ready) return;
  try {
    await ready;
    await recordViewerRecent(opened, viewer);
  } catch (error: unknown) {
    logWarn("content", "markdown.recent.save.failed", { errorName: errorName(error) });
  }
}

async function recordViewerRecent(item: ViewerItem, viewer: ViewerElements): Promise<void> {
  const key = viewerItemKey(item);
  if (viewerRecents[0] && viewerItemKey(viewerRecents[0]) === key) return;
  viewerRecents = [item, ...viewerRecents.filter((recent) => viewerItemKey(recent) !== key)]
    .slice(0, MAX_VIEWER_RECENTS);
  renderViewerLibrary(viewer);
  try {
    await writeLibrary({ [VIEWER_RECENTS_KEY]: viewerRecents });
  } catch (error: unknown) {
    logWarn("content", "markdown.recent.save.failed", { errorName: errorName(error) });
  }
}

function updateViewerFavoriteButton(viewer: ViewerElements): void {
  const item = viewer.currentItem;
  const saved = Boolean(item && isViewerFavorite(item));
  viewer.favoriteButton.disabled = !viewerLibraryLoaded || !item;
  viewer.backlinksButton.disabled = !folderBacklinkTarget(viewer);
  viewer.favoriteButton.classList.toggle("is-saved", saved);
  viewer.favoriteButton.setAttribute("aria-pressed", String(saved));
  viewer.favoriteIcon.classList.toggle("is-filled", saved);
  viewer.favoriteLabel.textContent = saved ? "已收藏" : "收藏";
  const action = saved ? "取消收藏" : "收藏";
  viewer.favoriteButton.setAttribute("aria-label", item ? `${action}${viewerItemLabel(item)} ${item.path}` : "请先打开目录或文件");
  viewer.favoriteButton.title = item ? `${action}：${item.path}` : "请先打开目录或文件";
}

function renderViewerLibrary(viewer: ViewerElements): void {
  const favorites = viewerFavorites;
  viewer.quickOpen.update(favorites, viewerRecents);
  const emptyFavorites = viewer.content.querySelector<HTMLUListElement>('[data-viewer-items="favorites"]');
  const emptyRecents = viewer.content.querySelector<HTMLUListElement>('[data-viewer-items="recents"]');
  if (emptyFavorites) renderViewerItems(emptyFavorites, favorites, "暂无收藏", viewer);
  if (emptyRecents) renderViewerItems(emptyRecents, viewerRecents, "暂无浏览记录", viewer);
  viewer.shell.dispatchEvent(new Event("folio:library-state"));
}

function renderViewerItems(
  list: HTMLUListElement,
  items: ViewerItem[],
  emptyText: string,
  viewer: ViewerElements,
): void {
  if (items.length === 0) {
    const empty = document.createElement("li");
    empty.className = "linguamark-markdown-library-empty";
    empty.textContent = emptyText;
    list.replaceChildren(empty);
    return;
  }

  list.replaceChildren(...items.map((item) => {
    const row = document.createElement("li");
    const button = document.createElement("button");
    button.type = "button";
    button.className = "linguamark-markdown-library-item";
    button.title = item.path;
    button.setAttribute("aria-label", `打开${viewerItemLabel(item)} ${item.path}`);
    const icon = createToolbarIcon(item.kind === "directory" ? "folder" : "list");
    const details = document.createElement("span");
    details.className = "linguamark-markdown-library-details";
    const normalized = item.path.replaceAll("\\", "/").replace(/\/+$/u, "");
    const separator = normalized.lastIndexOf("/");
    const name = document.createElement("span");
    name.className = "linguamark-markdown-library-name";
    name.textContent = normalized.slice(separator + 1) || item.path;
    if (item.bookmark) name.textContent += ` · ${item.bookmark.label}`;
    const path = document.createElement("span");
    path.className = "linguamark-markdown-library-path";
    path.textContent = normalized.slice(0, separator) || "/";
    details.append(name, path);
    button.append(icon, details);
    button.addEventListener("click", () => {
      void openViewerItem(item, viewer);
    });
    row.append(button);
    return row;
  }));
}

async function openViewerItem(item: ViewerItem, viewer: ViewerElements): Promise<void> {
  viewer.libraryDialog.close();
  const bookmark = item.bookmark;
  const opened = await openItemInTab({ kind: item.kind, path: item.path }, viewer,
    undefined, bookmark && "heading" in bookmark ? encodeURIComponent(bookmark.heading) : undefined);
  if (opened?.path === item.path && viewer.currentItem?.path === item.path && bookmark && "page" in bookmark) {
    const pdf = currentPdf;
    await pdf?.ready;
    if (pdf === currentPdf) pdf?.goToPage(bookmark.page);
  }
  if (opened && viewerLibraryReady) {
    await viewerLibraryReady;
    await recordViewerRecent(opened, viewer);
  }
}

async function toggleReadingBookmark(viewer: ViewerElements): Promise<void> {
  const item = viewer.currentItem;
  if (!viewerLibraryLoaded || item?.kind !== "file" || loadingTab) return;
  let bookmark: ReadingBookmark | undefined;
  if (currentPdf) {
    const { page } = currentPdf.getState();
    bookmark = { page, label: `第 ${page} 页` };
  } else {
    const top = viewer.content.getBoundingClientRect().top;
    let heading: HTMLElement | undefined;
    for (const candidate of viewer.content.querySelectorAll<HTMLElement>("#write :is(h1,h2,h3,h4,h5,h6)[id]")) {
      if (!candidate.getClientRects().length) continue;
      if (heading && candidate.getBoundingClientRect().top > top + 24) break;
      heading = candidate;
    }
    if (heading) bookmark = { heading: heading.id, label: heading.textContent?.trim() || heading.id };
  }
  if (!bookmark) {
    showDirectoryNotice("此文档没有可收藏的小节");
    return;
  }
  await toggleViewerFavorite(viewer, { ...item, bookmark });
}

function readViewerItems(value: unknown, limit = Number.POSITIVE_INFINITY): ViewerItem[] {
  if (!Array.isArray(value)) return [];
  const items: ViewerItem[] = [];
  const keys = new Set<string>();
  for (const candidate of value) {
    if (!isRecord(candidate)
      || (candidate.kind !== "directory" && candidate.kind !== "file")
      || typeof candidate.path !== "string"
      || !candidate.path.trim()) {
      continue;
    }
    const item: ViewerItem = { kind: candidate.kind, path: candidate.path };
    const bookmark = candidate.bookmark;
    if (item.kind === "file" && isRecord(bookmark) && typeof bookmark.label === "string") {
      if (typeof bookmark.heading === "string" && bookmark.heading) {
        item.bookmark = { heading: bookmark.heading, label: bookmark.label };
      } else if (typeof bookmark.page === "number" && Number.isSafeInteger(bookmark.page) && bookmark.page > 0) {
        item.bookmark = { page: bookmark.page, label: bookmark.label };
      }
    }
    const key = libraryItemKey(item);
    if (keys.has(key)) continue;
    keys.add(key);
    items.push(item);
    if (items.length >= limit) break;
  }
  return items;
}

function viewerItemKey(item: ViewerItem): string {
  return `${item.kind}:${item.path}`;
}

function isViewerFavorite(item: ViewerItem): boolean {
  const key = libraryItemKey(item);
  return viewerFavorites.some((favorite) => libraryItemKey(favorite) === key);
}

function viewerItemLabel(item: ViewerItem): string {
  return item.kind === "directory" ? "目录" : "文件";
}

function createTableOfContents(article: HTMLElement): HTMLElement | undefined {
  if (article.hasAttribute("data-linguamark-ignore")) return undefined;
  const placeholders = [...article.querySelectorAll("p")]
    .filter((paragraph) => paragraph.childElementCount === 0 && paragraph.textContent?.trim().toUpperCase() === "[TOC]");
  for (const placeholder of placeholders) placeholder.remove();

  const headings = [...article.querySelectorAll<HTMLHeadingElement>("h1, h2, h3, h4, h5, h6")];
  if (headings.length === 0) return undefined;

  const usedIds = new Set<string>();
  for (const heading of headings) {
    const base = heading.id || slugify(heading.textContent ?? "") || "section";
    let id = base;
    let suffix = 2;
    while (usedIds.has(id)) {
      id = `${base}-${suffix}`;
      suffix += 1;
    }
    heading.id = id;
    usedIds.add(id);
  }

  const minimumLevel = Math.min(...headings.map(headingLevel));
  const sidebar = document.createElement("aside");
  sidebar.id = "linguamark-markdown-toc";
  sidebar.className = "linguamark-markdown-toc";
  sidebar.dataset.linguamarkUi = "";
  sidebar.setAttribute("aria-label", "文档目录");
  const title = document.createElement("p");
  title.className = "linguamark-markdown-toc-title";
  title.textContent = "目录";
  const navigation = document.createElement("nav");
  const list = document.createElement("ul");
  list.className = "linguamark-markdown-toc-list";
  for (const heading of headings) {
    const item = document.createElement("li");
    item.style.setProperty("--toc-depth", String(headingLevel(heading) - minimumLevel));
    const link = document.createElement("a");
    link.href = `#${heading.id}`;
    link.textContent = heading.textContent?.trim() || "未命名章节";
    link.addEventListener("click", (event) => {
      event.preventDefault();
      heading.scrollIntoView();
      history.replaceState(null, "", `${location.href.split("#")[0]}#${encodeURIComponent(heading.id)}`);
    });
    item.append(link);
    list.append(item);
  }
  navigation.append(list);
  sidebar.append(title, navigation);
  return sidebar;
}

function initializeNativeNavigation(viewer: ViewerElements): void {
  viewer.findInDocument = initializeDocumentSearch(() => viewer.content, viewer.reader, () => !pickerOpen);
  startDocumentRefresh(viewer);
  let saveScrollTimer: number | undefined;
  viewer.contentHost.addEventListener("scroll", (event) => {
    if (!(event.target instanceof Node)
      || (!viewer.content.contains(event.target) && !viewer.splitPage?.content.contains(event.target))) return;
    if (restoringSession || loadingTab || !viewer.currentItem) return;
    clearTimeout(saveScrollTimer);
    saveScrollTimer = window.setTimeout(() => saveSession(viewer), 150);
  }, { passive: true, capture: true });
  addEventListener("pagehide", () => { if (!restoringSession) saveSession(viewer); });
  for (const type of ["wheel", "touchstart", "pointerdown", "keydown"]) {
    addEventListener(type, (event) => {
      if (event instanceof KeyboardEvent && event.target instanceof Element && event.target.closest(".linguamark-tab")
        && ["ArrowLeft", "ArrowRight", "Home", "End", "Delete"].includes(event.key)) return;
      if (restoringSession || loadingTab) restoreScrollCancelled = true;
    }, { passive: true });
  }
  viewer.contentHost.addEventListener("auxclick", (event) => {
    if (event.target instanceof Element && event.target.closest("a[href]") && viewer.splitPage?.content.contains(event.target)) {
      event.preventDefault();
    }
  });
  viewer.contentHost.addEventListener("click", (event) => {
    const button = event.target instanceof Element
      ? event.target.closest<HTMLButtonElement>(".linguamark-empty-viewer button[data-empty-open]") : null;
    if (button) void chooseNative(button.dataset.emptyOpen === "directory", viewer);
  });
  addEventListener("keydown", (event) => {
    if (!pickerOpen && !document.querySelector("body > dialog[open]")) {
      if (!isNativeMac && (event.metaKey || event.ctrlKey) && !event.altKey && !event.shiftKey && event.key.toLowerCase() === "t") {
        event.preventDefault();
        if (!event.repeat) createTab(viewer);
        return;
      }
      if (event.ctrlKey && !event.metaKey && !event.altKey && event.key === "Tab") {
        event.preventDefault();
        const index = tabs.indexOf(activeTab!);
        const next = tabs[(index + (event.shiftKey ? tabs.length - 1 : 1)) % tabs.length];
        if (next) void activateTab(next, viewer);
        return;
      }
    }
    if (!isNativeMac && event.metaKey && !event.ctrlKey && !event.altKey && !event.shiftKey && event.key.toLowerCase() === "r") {
      event.preventDefault();
      if (!event.repeat && !pickerOpen && !document.querySelector("body > dialog[open]")
        && viewer.currentItem?.kind === "file") {
        directoryImageCache.clear();
        void openNativeFile(viewer.currentItem.path, viewer);
      }
      return;
    }
    if (!isNativeMac && (event.metaKey || event.ctrlKey) && event.key === ",") {
      event.preventDefault();
      if (!pickerOpen) {
        viewer.libraryDialog.close();
        viewer.openSettings();
      }
      return;
    }
    if (viewer.settingsDialog?.open) return;
    const target = event.target;
    if (!event.defaultPrevented && !event.metaKey && !event.ctrlKey && !event.altKey
      && ["PageDown", "PageUp", "Home", "End"].includes(event.key)
      && !document.querySelector("body > dialog[open]")
      && getComputedStyle(viewer.content).overflowY !== "hidden"
      && target instanceof Element && (target === document.body || viewer.toolbar.contains(target)
        || viewer.content.querySelector(".linguamark-pdf-toolbar")?.contains(target))
      && !target.closest("input, textarea, select, [contenteditable]")) {
      event.preventDefault();
      const scrollContainer = viewer.content.querySelector<HTMLElement>(".linguamark-pdf-viewport") ?? viewer.content;
      if (event.key === "Home" || event.key === "End") {
        scrollContainer.scrollTo({ top: event.key === "Home" ? 0 : scrollContainer.scrollHeight, behavior: "auto" });
      } else {
        scrollContainer.scrollBy({ top: scrollContainer.clientHeight * 0.9 * (event.key === "PageDown" ? 1 : -1), behavior: "auto" });
      }
    }
    if (!isNativeMac && (event.metaKey || event.ctrlKey) && event.key.toLowerCase() === "o") {
      event.preventDefault();
      void chooseNative(event.shiftKey, viewer);
    }
  });
  document.addEventListener("contextmenu", (event) => {
    const anchor = event.target instanceof Element
      ? event.target.closest<HTMLAnchorElement>(".linguamark-markdown-toc-list a[href]") : null;
    const item = viewer.currentItem;
    if (!anchor || !viewer.shell.contains(anchor) || item?.kind !== "file") return;
    event.preventDefault();
    showContextMenu(event, anchor, [{ label: "Copy Link", action: () => copyToClipboard(item.path) }]);
  });
  document.addEventListener("click", (event) => {
    const anchor = event.target instanceof Element ? event.target.closest<HTMLAnchorElement>("a[href]") : null;
    if (!anchor) return;
    const splitPane = viewer.splitPage?.content;
    const inSplit = splitPane?.contains(anchor) === true;
    const pane = inSplit ? splitPane! : viewer.content;
    if (!pane.contains(anchor)) return;
    const href = (anchor.getAttribute("href") ?? "").trim();
    if (anchor.dataset.blockedLink === "true") {
      event.preventDefault();
      showDirectoryNotice("出于安全原因，不能打开此链接协议");
      return;
    }
    if (href.startsWith("#")) {
      event.preventDefault();
      if (href === "#") pane.scrollTo({ top: 0, behavior: "instant" });
      else pane.querySelector(`#${CSS.escape(decodeURIComponentSafely(href.slice(1)))}`)?.scrollIntoView();
      if (!inSplit) history.replaceState(null, "", `${location.href.split("#")[0]}${href}`);
      return;
    }
    event.preventDefault();
    const source = inSplit ? viewer.splitTab?.item : viewer.currentItem;
    const root = inSplit ? viewer.splitTab?.root : viewer.directoryRootName;
    void openDocumentLink(href, viewer, source, root);
  });
}

async function openDocumentLink(
  reference: string, viewer: ViewerElements, source: ViewerItem | undefined, root: string | undefined,
): Promise<void> {
  if (openingDocumentLink) return;
  openingDocumentLink = true;
  const operation = ++documentLinkSequence;
  const sequence = navigationSequence;
  try {
    reference = reference.trim();
    if (!reference) throw new Error("链接地址为空");
    if (reference.startsWith("//")) {
      await openExternal(`https:${reference}`);
      return;
    }
    if (/^[a-z][a-z\d+.-]*:/iu.test(reference) && !/^file:/iu.test(reference)) {
      await openExternal(reference);
      return;
    }
    if (source?.kind !== "file") throw new Error("请先打开链接所在的文档");
    const url = localDocumentUrl(source.path, reference);
    const path = decodeURIComponent(url.pathname);
    const target = await resolveLinkTarget(source.path, path);
    if (!target || sequence !== navigationSequence) return;
    await openItemInTab(target, viewer, root, url.hash.slice(1) || undefined);
  } catch (error: unknown) {
    if (sequence === navigationSequence) showDirectoryNotice(errorMessage(error));
  } finally {
    if (operation === documentLinkSequence) openingDocumentLink = false;
  }
}

async function chooseNative(directoryOnly: boolean, viewer: ViewerElements): Promise<void> {
  if (pickerOpen) return;
  pickerOpen = true;
  ++navigationSequence;
  try {
    if (directoryOnly) {
      const path = await pickDirectory();
      if (path) await openExternalViewerItem({ kind: "directory", path }, viewer);
      return;
    }
    const entry = await pickEntry();
    if (!entry) return;
    await openExternalViewerItem(entry, viewer);
  } catch (error: unknown) {
    showDirectoryNotice(errorMessage(error));
  } finally {
    pickerOpen = false;
  }
}

function localDocumentUrl(source: string, reference: string): URL {
  const base = `file://${source.split("/").map(encodeURIComponent).join("/")}`;
  const url = new URL(reference, base);
  if (url.protocol !== "file:" || (url.hostname && url.hostname !== "localhost")) {
    throw new Error("仅支持本机文件链接");
  }
  return url;
}

function folderBacklinkTarget(viewer: ViewerElements): { root: string; path: string } | undefined {
  const root = viewer.fileTreeRootName;
  const item = viewer.currentItem;
  if (!root || item?.kind !== "file" || directoryFileKind(item.path) !== "markdown") return;
  if (!item.path.startsWith(`${root.replace(/\/$/u, "")}/`)) return;
  return { root, path: item.path };
}

async function collectFolderBacklinks(
  target: { root: string; path: string },
  current: () => boolean,
  addResult: (source: string, relative: string) => void,
  authorizedOnly = false,
): Promise<string> {
  let count = 0;
  let skipped = 0;
  const tree = await readDirectory(target.root);
  const prefix = (tree.rootName ?? target.root).replace(/\/$/u, "");
  for (const relative of markdownPaths(tree.entries ?? [])) {
    if (!current()) break;
    const source = `${prefix}/${relative}`;
    if (source === target.path) continue;
    try {
      const file = await readFile(source);
      if (!current()) break;
      if (file.kind !== "markdown") continue;
      const { article } = createArticle(file.text);
      const paths = new Set<string>();
      for (const anchor of article.querySelectorAll<HTMLAnchorElement>("a[href]:not([data-blocked-link])")) {
        const href = anchor.getAttribute("href")?.trim();
        if (!href || href.startsWith("#") || href.startsWith("//")) continue;
        try { paths.add(decodeURIComponent(localDocumentUrl(source, href).pathname)); }
        catch { /* Skip malformed and external links. */ }
      }
      for (const path of paths) {
        if (!current()) break;
        const link = await resolveLinkTarget(source, path, authorizedOnly).catch(() => null);
        if (current() && link?.kind === "file" && link.path === target.path) {
          addResult(source, relative);
          count++;
          break;
        }
      }
    } catch {
      skipped++;
    }
  }
  return `${count ? `找到 ${count} 个来源` : "没有反向链接"}${skipped ? `，${skipped} 个文件无法读取` : ""}`;
}

async function showFolderBacklinks(viewer: ViewerElements): Promise<void> {
  const target = folderBacklinkTarget(viewer);
  if (!target) return;
  const dialog = document.createElement("dialog");
  dialog.className = "linguamark-folder-search";
  dialog.dataset.linguamarkUi = "";
  dialog.setAttribute("aria-label", "文件夹反向链接");
  const heading = document.createElement("h2");
  heading.textContent = `链接到 ${displayFileName(target.path)} 的文档`;
  const close = document.createElement("button");
  close.type = "button";
  close.textContent = "关闭";
  close.autofocus = true;
  close.addEventListener("click", () => dialog.close());
  const status = document.createElement("output");
  status.setAttribute("aria-live", "polite");
  status.textContent = "正在查找…";
  const results = document.createElement("ul");
  dialog.append(heading, close, status, results);
  dialog.addEventListener("close", () => dialog.remove(), { once: true });
  document.body.append(dialog);
  dialog.showModal();

  try {
    const summary = await collectFolderBacklinks(target, () => dialog.open, (source, relative) => {
      const row = document.createElement("li");
      const button = document.createElement("button");
      button.type = "button";
      button.textContent = relative;
      button.addEventListener("click", () => {
        dialog.close();
        void openItemInTab({ kind: "file", path: source }, viewer, target.root);
      });
      row.append(button);
      results.append(row);
    });
    if (dialog.open) status.textContent = summary;
  } catch {
    if (dialog.open) status.textContent = "无法读取文件夹";
  }
}

function tabScrollContainer(viewer: ViewerElements): HTMLElement {
  return viewer.content.querySelector<HTMLElement>(".linguamark-pdf-viewport") ?? viewer.content;
}

function captureTab(viewer: ViewerElements): void {
  if (!activeTab || loadingTab || !viewer.currentItem) return;
  activeTab.scrollTop = Math.max(0, tabScrollContainer(viewer).scrollTop);
  activeTab.pdf = currentPdf?.getState();
  activeTab.historyIndex = navigationIndex;
}

function isRetainedArticle(article: HTMLElement): boolean {
  return article.isConnected || tabs.some(tab => tab.page?.article === article);
}

function parkTabPage(viewer: ViewerElements): void {
  if (!activeTab || (!viewer.currentItem && activeTab.item)) return;
  const article = viewer.content.firstElementChild;
  if (!(article instanceof HTMLElement)) return;
  const view = viewer.captureView();
  activeTab.page = {
    article, content: viewer.content, view, title: document.title, hash: location.hash,
    customCss: document.querySelector("style[data-linguamark-markdown-style]")?.textContent ?? "",
    scrolls: viewer.captureScrolls(),
    restoreScroll: loadingTab ? activeTab.scrollTop : undefined,
    pdf: currentPdf, ready: documentRenderReady,
  };
  void currentPdf?.setActive(false);
  const bounds = viewer.content.getBoundingClientRect();
  viewer.content.style.width = `${bounds.width}px`;
  viewer.content.style.height = `${bounds.height}px`;
  currentPdf = undefined;
}

function restoreTabPage(page: RetainedPage, tab: DocumentTab, viewer: ViewerElements): void {
  viewer.currentItem = tab.item;
  viewer.directoryRootName = tab.root;
  viewer.shell.style.transition = "none";
  requestAnimationFrame(() => { viewer.shell.style.transition = ""; });
  viewer.restoreView(page.view);
  viewer.setActiveFile();
  viewer.setContent(page.content);
  currentPdf = page.pdf;
  documentRenderReady = Promise.all([page.ready, currentPdf?.setActive(true)]).then(() => undefined);
  document.title = page.title;
  replaceCustomStyle(page.customCss);
  if (page.hash) history.replaceState(null, "", `${location.href.split("#")[0]}${page.hash}`);
  updateViewerFavoriteButton(viewer);
  renderViewerLibrary(viewer);
  for (const { element, top, left } of page.scrolls) element.scrollTo({ top, left, behavior: "instant" });
  dispatchEvent(new CustomEvent("linguamark:content-replaced"));
}

function showSplitPage(viewer: ViewerElements): void {
  const tab = viewer.splitTab;
  const page = tab?.page;
  if (!page || tab === activeTab) return;
  const { content } = page;
  viewer.splitPage = page;
  viewer.contentHost.classList.add("is-split");
  content.dataset.splitVisible = "";
  content.inert = false;
  content.style.pointerEvents = "";
  content.style.contentVisibility = "";
  content.style.opacity = "";
  content.removeAttribute("aria-hidden");
  content.tabIndex = 0;
  if (page.customCss) {
    const style = document.createElement("style");
    style.textContent = page.customCss.replace(
      "@scope (.linguamark-markdown-content:not([data-inactive]) > #write)",
      `@scope (#${CSS.escape(content.id)} > #write)`,
    );
    document.head.append(style);
    viewer.splitStyle = style;
  }
  for (const { element, top, left } of page.scrolls) element.scrollTo({ top, left, behavior: "instant" });
  void page.pdf?.setActive(true);
}

function captureSplitPage(viewer: ViewerElements): void {
  const { splitPage: page, splitTab: tab } = viewer;
  if (!page || !tab) return;
  for (const position of page.scrolls) {
    position.top = position.element.scrollTop;
    position.left = position.element.scrollLeft;
  }
  tab.scrollTop = (page.content.querySelector<HTMLElement>(".linguamark-pdf-viewport") ?? page.content).scrollTop;
  tab.pdf = page.pdf?.getState();
}

function hideSplitPage(viewer: ViewerElements): void {
  const page = viewer.splitPage;
  if (!page) return;
  captureSplitPage(viewer);
  viewer.splitStyle?.remove();
  viewer.splitStyle = undefined;
  delete page.content.dataset.splitVisible;
  page.content.inert = true;
  page.content.style.pointerEvents = "none";
  page.content.style.contentVisibility = "hidden";
  page.content.style.opacity = "0";
  page.content.setAttribute("aria-hidden", "true");
  page.content.tabIndex = -1;
  viewer.splitPage = undefined;
  viewer.contentHost.classList.remove("is-split");
  void page.pdf?.setActive(false);
}

async function toggleSplitTab(tab: DocumentTab, viewer: ViewerElements): Promise<void> {
  if (tab === activeTab || tab.item?.kind !== "file" || loadingTab) return;
  const collapse = viewer.splitTab === tab;
  hideSplitPage(viewer);
  viewer.splitTab = undefined;
  if (!collapse) {
    const primary = activeTab;
    if (!tab.page && primary) {
      await activateTab(tab, viewer);
      if (activeTab !== tab || !tabs.includes(primary) || !viewer.currentItem) return;
      await activateTab(primary, viewer);
      if (activeTab !== primary || !tabs.includes(tab)) return;
    }
    viewer.splitTab = tab;
    showSplitPage(viewer);
  }
  renderTabs(viewer);
  saveSession(viewer);
}

function renderTabs(viewer: ViewerElements): void {
  const focusedId = document.activeElement instanceof HTMLElement ? document.activeElement.id : "";
  const list = document.createElement("div");
  list.className = "linguamark-tabs";
  list.setAttribute("role", "tablist");
  list.setAttribute("aria-label", "打开的文档");
  for (const tab of tabs) {
    const name = tab.item ? tab.item.path.replaceAll("\\", "/").split("/").filter(Boolean).at(-1) || tab.item.path : "新标签页";
    const row = document.createElement("div");
    row.className = "linguamark-tab";
    row.classList.toggle("is-active", tab === activeTab);
    row.setAttribute("role", "presentation");
    const button = document.createElement("button");
    button.type = "button";
    button.id = `document-tab-${tab.id}`;
    button.className = "linguamark-tab-select";
    button.setAttribute("role", "tab");
    button.setAttribute("aria-selected", String(tab === activeTab));
    button.setAttribute("aria-controls", tab === activeTab ? viewer.content.id : tab.page?.content.id ?? viewer.content.id);
    button.tabIndex = tab === activeTab ? 0 : -1;
    button.textContent = name;
    button.title = tab.item?.path ?? name;
    button.addEventListener("click", () => { void activateTab(tab, viewer); });
    button.addEventListener("keydown", (event) => {
      const index = tabs.indexOf(tab);
      const next = event.key === "Home" ? tabs[0] : event.key === "End" ? tabs.at(-1)
        : event.key === "ArrowRight" ? tabs[(index + 1) % tabs.length]
        : event.key === "ArrowLeft" ? tabs[(index + tabs.length - 1) % tabs.length] : undefined;
      if (next) {
        event.preventDefault();
        void activateTab(next, viewer);
        document.getElementById(`document-tab-${next.id}`)?.focus();
      }
      if (event.key === "Delete") {
        event.preventDefault();
        closeTab(tab, viewer);
      }
    });
    const close = document.createElement("button");
    close.type = "button";
    close.id = `close-tab-${tab.id}`;
    close.className = "linguamark-tab-close";
    close.textContent = "×";
    close.setAttribute("aria-label", `关闭 ${name}`);
    close.title = `关闭 ${name}`;
    close.addEventListener("click", () => closeTab(tab, viewer));
    row.append(button);
    if (tab !== activeTab && tab.item?.kind === "file") {
      const split = document.createElement("button");
      split.type = "button";
      split.id = `split-tab-${tab.id}`;
      split.className = "linguamark-tab-close linguamark-tab-split";
      split.textContent = "◫";
      split.title = `${viewer.splitTab === tab ? "结束并排阅读" : "并排阅读"} ${name}`;
      split.setAttribute("aria-label", split.title);
      split.setAttribute("aria-pressed", String(viewer.splitTab === tab));
      split.addEventListener("click", () => { void toggleSplitTab(tab, viewer); });
      row.append(split);
    }
    row.append(close);
    list.append(row);
  }
  const add = document.createElement("button");
  add.type = "button";
  add.id = "new-document-tab";
  add.className = "linguamark-tab-add";
  add.textContent = "+";
  add.title = "新建标签页（⌘T / Ctrl+T）";
  add.setAttribute("aria-label", "新建标签页");
  add.addEventListener("click", () => createTab(viewer));
  viewer.tabBar.replaceChildren(list, add);
  if (activeTab) viewer.content.setAttribute("aria-labelledby", `document-tab-${activeTab.id}`);
  if (focusedId) document.getElementById(focusedId)?.focus({ preventScroll: true });
  list.querySelector('[aria-selected="true"]')?.scrollIntoView({ block: "nearest", inline: "nearest" });
}

function selectActiveTab(viewer: ViewerElements): void {
  const buttons = [...viewer.tabBar.querySelectorAll<HTMLButtonElement>(".linguamark-tab-select")];
  if (buttons.length !== tabs.length || buttons.some((button, index) => button.id !== `document-tab-${tabs[index].id}`)) {
    renderTabs(viewer);
    return;
  }
  for (const [index, button] of buttons.entries()) {
    const tab = tabs[index];
    const selected = tab === activeTab;
    button.setAttribute("aria-selected", String(selected));
    button.setAttribute("aria-controls", selected ? viewer.content.id : tab.page?.content.id ?? viewer.content.id);
    button.tabIndex = selected ? 0 : -1;
    button.parentElement?.classList.toggle("is-active", selected);
  }
  if (activeTab) {
    viewer.content.setAttribute("aria-labelledby", `document-tab-${activeTab.id}`);
    document.getElementById(`document-tab-${activeTab.id}`)?.scrollIntoView({ block: "nearest", inline: "nearest" });
  }
}

function resetTabContent(viewer: ViewerElements, empty = true): void {
  ++navigationSequence;
  ++diagramRenderSequence;
  historyNavigating = false;
  ++historyNavigationSequence;
  openingDocumentLink = false;
  ++documentLinkSequence;
  closeDirectoryContextMenu?.(false);
  currentPdf?.dispose();
  currentPdf = undefined;
  documentRenderReady = Promise.resolve();
  viewer.currentItem = undefined;
  viewer.directoryRootName = undefined;
  if (!empty) {
    resetLocationHash();
    clearDirectoryNotice();
    return;
  }
  viewer.setSidebar("outline", undefined);
  viewer.setActiveFile();
  viewer.setContent(createDocumentPane());
  viewer.setPath("未打开文档");
  viewer.setContentCount("");
  replaceCustomStyle("");
  resetLocationHash();
  document.title = "Nacre";
  clearDirectoryNotice();
  updateViewerFavoriteButton(viewer);
  renderViewerLibrary(viewer);
  dispatchEvent(new CustomEvent("linguamark:content-replaced"));
}

function createTab(viewer: ViewerElements): DocumentTab {
  const tab: DocumentTab = { id: ++nextTabId, scrollTop: 0, history: [], historyIndex: -1 };
  tabs.push(tab);
  void activateTab(tab, viewer);
  return tab;
}

async function activateTab(tab: DocumentTab, viewer: ViewerElements): Promise<void> {
  if ((tab === activeTab && (viewer.currentItem || loadingTab)) || !tabs.includes(tab)) return;
  const activation = ++tabActivationSequence;
  const previous = activeTab;
  hideSplitPage(viewer);
  if (viewer.splitTab === tab) viewer.splitTab = previous?.item?.kind === "file" ? previous : undefined;
  captureTab(viewer);
  parkTabPage(viewer);
  activeTab = tab;
  loadingTab = tab;
  resetTabContent(viewer, !tab.page);
  navigationHistory = tab.history;
  navigationIndex = tab.historyIndex;
  updateNavigationMenu(viewer);
  selectActiveTab(viewer);
  const sequence = navigationSequence;
  restoreScrollCancelled = false;
  try {
    const page = tab.page;
    let renderSequence = sequence;
    if (page) {
      tab.page = undefined;
      restoreTabPage(page, tab, viewer);
      if (tab.item?.kind === "file") {
        void showDocumentFolder(tab.item.path, viewer);
      } else if (tab.item?.kind === "directory") {
        void showFolder(tab.item.path, viewer);
      } else {
        viewer.fileTreeRootName = undefined;
        viewer.setSidebar("files", undefined);
      }
    } else {
      if (!tab.item) {
        viewer.fileTreeRootName = undefined;
        viewer.setSidebar("files", undefined);
        return;
      }
      viewer.directoryRootName = tab.root;
      const opened = tab.item.kind === "directory"
        ? await openNativeDirectory(tab.item.path, viewer, tab.historyIndex >= 0 ? tab.historyIndex : undefined)
        : await openNativeFile(tab.item.path, viewer, undefined, tab.historyIndex >= 0 ? tab.historyIndex : undefined);
      renderSequence = sequence + 1;
      if (!opened || navigationSequence !== renderSequence) return;
    }
    selectActiveTab(viewer);
    await documentRenderReady;
    await new Promise<void>((resolve) => requestAnimationFrame(() => resolve()));
    if (activeTab === tab && navigationSequence === renderSequence && !restoreScrollCancelled) {
      for (const { element, top, left } of page?.scrolls ?? []) element.scrollTo({ top, left, behavior: "instant" });
      if (!page || page.restoreScroll !== undefined) {
        tabScrollContainer(viewer).scrollTo({ top: page?.restoreScroll ?? tab.scrollTop, behavior: "instant" });
      }
    }
  } catch (error: unknown) {
    if (activeTab === tab && sequence === navigationSequence) showDirectoryNotice(errorMessage(error));
  } finally {
    if (activation === tabActivationSequence && activeTab === tab && loadingTab === tab) {
      loadingTab = undefined;
      showSplitPage(viewer);
      renderTabs(viewer);
      saveSession(viewer);
    }
  }
}

function closeTab(tab: DocumentTab, viewer: ViewerElements): void {
  const index = tabs.indexOf(tab);
  if (index < 0) return;
  if (viewer.splitTab === tab || tab === activeTab) {
    hideSplitPage(viewer);
    if (viewer.splitTab === tab) viewer.splitTab = undefined;
  }
  captureTab(viewer);
  tab.page?.pdf?.dispose();
  tab.page?.content.remove();
  tab.page = undefined;
  if (tab === activeTab) {
    currentPdf?.dispose();
    currentPdf = undefined;
  }
  tabs.splice(index, 1);
  if (tab === activeTab) {
    activeTab = undefined;
    const next = tabs[Math.min(index, tabs.length - 1)];
    if (next) void activateTab(next, viewer);
    else createTab(viewer);
  } else {
    renderTabs(viewer);
    saveSession(viewer);
  }
  document.getElementById(`document-tab-${activeTab?.id}`)?.focus({ preventScroll: true });
}

async function openItemInTab(
  item: ViewerItem, viewer: ViewerElements, root?: string, hash?: string, newTab = false,
): Promise<ViewerItem | undefined> {
  const existing = newTab ? undefined : tabs.find((tab) => tab.item && viewerItemKey(tab.item) === viewerItemKey(item));
  if (existing) {
    await activateTab(existing, viewer);
    if (activeTab !== existing) return;
    if (item.kind === "directory") return openNativeDirectory(item.path, viewer);
    if (hash) viewer.content.querySelector(`#${CSS.escape(decodeURIComponentSafely(hash))}`)?.scrollIntoView();
    return viewer.currentItem;
  }
  if (newTab || activeTab?.item || loadingTab) createTab(viewer);
  const tab = activeTab!;
  tab.item = { ...item };
  tab.root = root;
  renderTabs(viewer);
  viewer.directoryRootName = root;
  // A new file tab inherits the directory context only when opened from its tree.
  const sequence = navigationSequence;
  try {
    return item.kind === "directory" ? await openNativeDirectory(item.path, viewer)
      : await openNativeFile(item.path, viewer, hash);
  } catch (error: unknown) {
    if (sequence === navigationSequence) showDirectoryNotice(errorMessage(error));
  }
}

function saveSession(viewer: ViewerElements): void {
  if (restoringSession) return;
  captureTab(viewer);
  captureSplitPage(viewer);
  try {
    localStorage.setItem(VIEWER_SESSION_KEY, JSON.stringify({

      tabs: tabs.map(({ item, root, scrollTop, pdf }) => ({ item, root, scrollTop, pdf })),
      activeIndex: tabs.indexOf(activeTab!),
    }));
  } catch { showDirectoryNotice("无法保存阅读位置"); }
}

async function restoreSession(viewer: ViewerElements): Promise<void> {
  restoringSession = true;
  try {
    const session: unknown = JSON.parse(localStorage.getItem(VIEWER_SESSION_KEY) ?? "null");
    if (!isRecord(session)) return;
    // Accept the previous single-document session without migrating unrelated settings.
    const entries: unknown[] = Array.isArray(session.tabs) ? session.tabs : [session];
    const restored: DocumentTab[] = [];
    for (const entry of entries) {
      if (!isRecord(entry)) continue;
      const item = readViewerItems([entry.item])[0];
      if (entry.item !== undefined && !item) continue;
      restored.push({
        id: ++nextTabId, item, root: typeof entry.root === "string" ? entry.root : undefined,
        scrollTop: typeof entry.scrollTop === "number" && Number.isFinite(entry.scrollTop) ? Math.max(0, entry.scrollTop) : 0,
        pdf: isRecord(entry.pdf) && typeof entry.pdf.page === "number" && typeof entry.pdf.mode === "string" && typeof entry.pdf.zoom === "string"
          ? { page: entry.pdf.page, mode: entry.pdf.mode, zoom: entry.pdf.zoom } : undefined,
        history: [], historyIndex: -1,
      });
    }
    if (!restored.length) return;
    tabs.splice(0, tabs.length, ...restored);
    activeTab = undefined;
    const index = typeof session.activeIndex === "number" && Number.isInteger(session.activeIndex) ? session.activeIndex : 0;
    await activateTab(tabs[index] ?? tabs[0], viewer);
  } catch (error: unknown) {
    showDirectoryNotice(`无法恢复阅读位置：${errorMessage(error)}`);
  } finally {
    restoringSession = false;
    saveSession(viewer);
  }
}

function applyDirectoryState(state: DirectoryBrowserState, viewer: ViewerElements): void {
  viewer.fileTreeRootName = state.rootName;
  directoryImageCache.clear();
  viewer.setSidebar("files", createDirectorySidebar(state, viewer), true);
  viewer.setActiveFile();
  updateViewerFavoriteButton(viewer);
  renderViewerLibrary(viewer);
}

async function openNativeDirectory(path: string, viewer: ViewerElements, historyIndex?: number): Promise<ViewerItem | undefined> {
  const sequence = ++navigationSequence;
  try {
    const state = await readDirectory(path, true);
    if (sequence !== navigationSequence) return;
    currentPdf?.dispose();
    currentPdf = undefined;
    ++diagramRenderSequence;
    documentRenderReady = Promise.resolve();
    viewer.content.replaceChildren(createEmptyViewerArticle());
    viewer.setSidebar("outline", undefined);
    viewer.setContentCount("");
    replaceCustomStyle("");
    viewer.directoryRootName = state?.rootName ?? path;
    if (state) applyDirectoryState(state, viewer);
    viewer.setPath(viewer.directoryRootName);
    setViewerCurrentItem(viewer, { kind: "directory", path: viewer.directoryRootName });
    viewer.setActiveFile();
    renderViewerLibrary(viewer);
    document.title = "Nacre";
    clearDirectoryNotice();
    recordNavigation(viewer, undefined, historyIndex);
    saveSession(viewer);
    return { kind: "directory", path: viewer.directoryRootName };
  } catch (error: unknown) {
    if (sequence === navigationSequence) showDirectoryNotice(errorMessage(error));
  }
}

let fileReadsInProgress = 0;

function startDocumentRefresh(viewer: ViewerElements): void {
  let checking = false;
  window.setInterval(() => { void refresh(); }, 1500);

  async function refresh(): Promise<void> {
    const tab = activeTab;
    const item = viewer.currentItem;
    if (checking || document.hidden || loadingTab || pickerOpen || historyNavigating || openingDocumentLink
      || fileReadsInProgress || item?.kind !== "file" || !tab?.revision) return;
    const sequence = navigationSequence;
    checking = true;
    try {
      const file = await readFileIfChanged(item.path, tab.revision);
      if (!file || activeTab !== tab || sequence !== navigationSequence || pickerOpen || historyNavigating || openingDocumentLink) return;
      const pane = viewer.content;
      const container = tabScrollContainer(viewer);
      const scroll = container.scrollTop;
      const top = pane.getBoundingClientRect().top;
      const heading = [...pane.querySelectorAll<HTMLElement>("#write :is(h1,h2,h3,h4,h5,h6)[id]")]
        .filter((element) => element.getClientRects().length && element.getBoundingClientRect().top <= top + 24).at(-1);
      const offset = heading ? heading.getBoundingClientRect().top - top : 0;
      directoryImageCache.clear();
      const opened = await openNativeFile(item.path, viewer, undefined, navigationIndex >= 0 ? navigationIndex : undefined,
        { file, pdf: currentPdf?.getState() });
      await documentRenderReady;
      if (!opened || activeTab !== tab || navigationSequence !== sequence + 1) return;
      const next = heading && pane.querySelector<HTMLElement>(`#${CSS.escape(heading.id)}`);
      if (next) pane.scrollBy({ top: next.getBoundingClientRect().top - pane.getBoundingClientRect().top - offset, behavior: "instant" });
      else if (file.kind !== "pdf") pane.scrollTo({ top: scroll, behavior: "instant" });
      saveSession(viewer);
    } catch {
      // An editor may temporarily remove or truncate the file during a save.
      // Keep the last good preview and try again on the next interval.
    } finally {
      checking = false;
    }
  }
}

async function openNativeFile(
  path: string, viewer: ViewerElements, hash?: string,
  historyIndex?: number,
  refresh?: { file: DirectoryFileContent; pdf?: PdfViewState },
): Promise<ViewerItem | undefined> {
  const sequence = ++navigationSequence;
  fileReadsInProgress++;
  try {
    const file = refresh?.file ?? await readFile(path);
    if (sequence !== navigationSequence) return;
    const root = viewer.directoryRootName;
    const prefix = root ? `${root.replace(/\/$/u, "")}/` : "";
    const relative = prefix && path.startsWith(prefix) ? path.slice(prefix.length) : undefined;
    currentPdf?.dispose();
    currentPdf = undefined;
    if (file.kind === "markdown" || file.kind === "html") {
      if (relative) renderDirectoryMarkdown({ ...file, path: relative }, viewer, hash);
      else {
        const { article, customCss } = createArticle(file.text, file.kind);
        viewer.content.replaceChildren(article);
        const imagesReady = prepareReaderImages(article, path);
        viewer.setContentCount(file.kind === "html" ? article.textContent ?? "" : file.text);
        viewer.setSidebar("outline", createTableOfContents(article), true);
        viewer.setPath(path);
        replaceCustomStyle(customCss);
        document.title = article.querySelector("h1")?.textContent?.trim() || path.split("/").at(-1) || "Markdown";
        resetLocationHash();
        trackDocumentRender(article, imagesReady);
        if (hash) {
          article.querySelector(`#${CSS.escape(decodeURIComponentSafely(hash))}`)?.scrollIntoView();
        }
      }
    } else if (file.kind === "json") renderJson(file, viewer);
    else if (file.kind === "pdf") renderPdf(file, viewer, refresh?.pdf);
    else renderDirectoryImage(file, viewer);
    setViewerCurrentItem(viewer, { kind: "file", path });
    if (activeTab) activeTab.revision = file.revision;
    viewer.setActiveFile();
    if (!hash) viewer.content.scrollTo({ top: 0, behavior: "instant" });
    clearDirectoryNotice();
    recordNavigation(viewer, hash, historyIndex);
    saveSession(viewer);
    if (!refresh) void showDocumentFolder(path, viewer);
    return { kind: "file", path };
  } catch (error: unknown) {
    if (sequence === navigationSequence) showDirectoryNotice(errorMessage(error));
  } finally {
    fileReadsInProgress--;
  }
}

function displayFileName(path: string): string {
  return path.replaceAll("\\", "/").split("/").filter(Boolean).at(-1) ?? path;
}

async function showDocumentFolder(path: string, viewer: ViewerElements): Promise<void> {
  const separator = path.lastIndexOf("/");
  if (separator < 0) return;
  const parent = path.slice(0, separator) || "/";
  const directory = /^[A-Za-z]:$/u.test(parent) ? `${parent}/` : parent;
  await showFolder(directory, viewer, path);
}

async function showFolder(directory: string, viewer: ViewerElements, source?: string): Promise<void> {
  const navigation = navigationSequence;
  const folder = ++folderNavigation;
  const isCurrent = (): boolean => navigation === navigationSequence && folder === folderNavigation;
  if (viewer.fileTreeRootName === directory) return;

  const placeholder: DirectoryBrowserState = { status: "none", rootName: directory };
  viewer.fileTreeRootName = undefined;
  viewer.setSidebar("files", createDirectorySidebar(placeholder, viewer), true);
  updateViewerFavoriteButton(viewer);
  try {
    const state = await readDirectory(directory, true, false);
    if (isCurrent()) applyDirectoryState(state, viewer);
  } catch (error: unknown) {
    if (!isCurrent()) return;
    const requestAccess = source ? async () => {
      try {
        const target = await resolveLinkTarget(source, directory);
        if (target && isCurrent()) await showFolder(target.path, viewer, source);
      } catch (accessError: unknown) {
        if (isCurrent()) showDirectoryNotice(errorMessage(accessError));
      }
    } : undefined;
    viewer.setSidebar("files", createDirectorySidebar(placeholder, viewer, requestAccess, errorMessage(error)), true);
  }
}

function createSidebarToolbar(): HTMLDivElement {
  const controls = document.createElement("div");
  controls.className = "linguamark-directory-toolbar";
  controls.dataset.tauriDragRegion = "deep";
  const brand = document.createElement("span");
  brand.className = "folio-sidebar-brand";
  brand.textContent = "Nacre";
  controls.append(brand);
  return controls;
}

function createDirectorySidebar(
  state: DirectoryBrowserState, viewer: ViewerElements, requestAccess?: () => Promise<void>, error?: string,
): HTMLElement {
  const sidebar = document.createElement("aside");
  sidebar.id = "linguamark-markdown-toc";
  sidebar.className = "linguamark-markdown-toc linguamark-directory-sidebar";
  sidebar.dataset.linguamarkUi = "";
  sidebar.setAttribute("aria-label", "当前文件夹");
  const panel = document.createElement("div");
  panel.className = "linguamark-directory-tree";
  const title = document.createElement("p");
  title.className = "linguamark-markdown-toc-title linguamark-directory-breadcrumb";
  const breadcrumbs = (state.rootName ?? "").split("/").filter(Boolean);
  title.textContent = breadcrumbs.join(" › ") || state.rootName || "文件";
  title.title = state.rootName ?? "文件";
  title.setAttribute("aria-label", `目录路径 ${title.title}`);
  panel.append(title);
  if (requestAccess) {
    const button = document.createElement("button");
    button.type = "button";
    button.className = "linguamark-directory-file";
    button.textContent = "允许访问所在目录";
    button.addEventListener("click", async () => {
      button.disabled = true;
      try { await requestAccess(); } finally { button.disabled = false; }
    });
    panel.append(button);
    sidebar.append(createSidebarToolbar(), panel);
    return sidebar;
  }
  if (state.status === "none") {
    const message = document.createElement("p");
    message.className = "linguamark-directory-empty";
    message.role = "status";
    message.textContent = error ?? "正在加载文件列表…";
    panel.append(message);
    sidebar.append(createSidebarToolbar(), panel);
    return sidebar;
  }
  title.dataset.directoryPath = "";
  title.tabIndex = 0;
  title.setAttribute("aria-haspopup", "menu");
  panel.addEventListener("contextmenu", (event) => {
    const target = event.target instanceof Element
      ? event.target.closest<HTMLElement>("[data-directory-path]")
      : null;
    if (!target || !panel.contains(target)) return;
    event.preventDefault();
    showDirectoryContextMenu(event, target, viewer, state.rootName);
  });

  const files = state.entries?.filter((entry) => entry.type === "file") ?? [];
  if (!files.length) {
    const empty = document.createElement("p");
    empty.className = "linguamark-directory-empty";
    empty.textContent = "此文件夹没有文件";
    panel.append(empty);
    sidebar.append(createSidebarToolbar(), panel);
    return sidebar;
  }

  const tree = document.createElement("ul");
  tree.className = "linguamark-directory-list";
  tree.setAttribute("aria-busy", "true");
  const progress = document.createElement("p");
  progress.className = "linguamark-directory-empty";
  progress.role = "status";
  progress.textContent = "正在加载文件列表…";

  const controls = createSidebarToolbar();
  controls.setAttribute("role", "toolbar");
  controls.setAttribute("aria-label", "文件树控制");
  const focusButton = document.createElement("button");
  focusButton.type = "button";
  focusButton.className = "linguamark-markdown-directory-button linguamark-directory-toolbar-button linguamark-directory-focus-button";
  focusButton.append(createToolbarIcon("locate"));
  focusButton.setAttribute("aria-label", "定位当前文件");
  focusButton.title = "在文件列表中定位当前打开的文件";
  focusButton.disabled = true;
  focusButton.addEventListener("click", () => {
    const path = tree.querySelector<HTMLButtonElement>(".linguamark-directory-file.is-active")?.dataset.directoryPath;
    if (path) setActiveDirectoryPath(path);
  });
  controls.append(focusButton);
  if (state.rootName) {
    const root = state.rootName;
    const search = document.createElement("button");
    search.type = "button";
    search.className = "linguamark-markdown-directory-button linguamark-directory-toolbar-button";
    search.textContent = "⌕";
    search.title = "搜索当前文件夹";
    search.setAttribute("aria-label", search.title);
    search.addEventListener("click", () => openWorkspaceSearch(root,
      (source) => searchableDocumentText(createArticle(source).article), async (path, query) => {
        const opened = await openItemInTab({ kind: "file", path }, viewer, root);
        if (query && opened?.path === path && viewer.currentItem?.path === path) viewer.findInDocument?.(query);
      }));
    controls.append(search);
  }
  panel.append(progress, tree);
  sidebar.append(controls, panel);
  void (async () => {
    for (let offset = 0; offset < files.length; offset += 200) {
      await new Promise<void>((resolve) => window.setTimeout(resolve, 0));
      if (!viewer.hasSidebar(sidebar)) return;
      tree.append(...files.slice(offset, offset + 200).map((entry) => createDirectoryFileItem(entry, viewer, state.rootName)));
    }
    tree.removeAttribute("aria-busy");
    progress.remove();
    if (viewer.hasSidebar(sidebar)) viewer.setActiveFile();
  })();
  return sidebar;
}

function createDirectoryFileItem(entry: DirectoryTreeEntry, viewer: ViewerElements, root?: string): HTMLLIElement {
  const item = document.createElement("li");
  const kind = entry.fileKind ?? "other";
  const button = document.createElement("button");
  button.type = "button";
  button.className = `linguamark-directory-file is-${kind}`;
  button.dataset.directoryPath = entry.path;
  button.dataset.fileKind = kind;
  button.setAttribute("aria-haspopup", "menu");
  button.title = entry.path;
  if (kind === "other") {
    button.setAttribute("aria-disabled", "true");
    button.setAttribute("aria-label", `${entry.name}，不支持打开`);
    button.addEventListener("click", (event) => event.stopPropagation());
  }
  const badge = document.createElement("span");
  badge.className = "linguamark-directory-file-badge";
  badge.setAttribute("aria-hidden", "true");
  badge.append(createToolbarIcon("document"));
  const name = document.createElement("span");
  name.className = "linguamark-directory-file-name";
  name.textContent = entry.name;
  button.append(badge, name);
  if (kind !== "other") {
    button.addEventListener("click", () => {
      void openDirectoryEntry(entry.path, kind, viewer, root);
    });
  }
  item.append(button);
  return item;
}

function showDirectoryContextMenu(event: MouseEvent, target: HTMLElement, viewer: ViewerElements, root?: string): void {
  const relativePath = target.dataset.directoryPath;
  if (relativePath === undefined || !root) return;
  const actions: { label: string; action: () => void }[] = [];
  const addButton = (label: string, action: () => void): void => {
    actions.push({ label, action });
  };

  addButton("Copy Relative Path", () => copyToClipboard(relativePath || "."));
  const item: ViewerItem = {
    kind: target.dataset.fileKind !== undefined ? "file" : "directory",
    path: relativePath ? `${root.replace(/\/$/u, "")}/${relativePath}` : root,
  };
  addButton("Copy Name", () => copyToClipboard(item.path.split("/").filter(Boolean).at(-1) ?? item.path));
  const saved = isViewerFavorite(item);
  const addLabel = item.kind === "directory" ? "Add to Favorite" : "Add to Favorites";
  addButton(saved ? "Remove from Favorites" : addLabel, () => {
    void toggleViewerFavorite(viewer, item);
  });

  showContextMenu(event, target, actions);
}

function copyToClipboard(value: string): void {
  void navigator.clipboard.writeText(value).catch((error: unknown) => {
    logWarn("directory", "viewer.clipboard.copy.failed", { errorName: errorName(error) });
    showDirectoryNotice("无法复制到剪贴板");
  });
}

function showContextMenu(
  event: MouseEvent, target: HTMLElement, actions: { label: string; action: () => void }[],
): void {
  closeDirectoryContextMenu?.(false);

  const menu = document.createElement("div");
  menu.className = "linguamark-directory-context-menu";
  menu.dataset.linguamarkUi = "";
  menu.popover = "manual";
  menu.role = "menu";
  menu.setAttribute("aria-label", "项目操作");

  const controller = new AbortController();
  let restoreFocus = true;
  const closeMenu = (shouldRestoreFocus = true): void => {
    restoreFocus = shouldRestoreFocus;
    controller.abort();
    if (closeDirectoryContextMenu === closeMenu) closeDirectoryContextMenu = undefined;
    if (menu.matches(":popover-open")) menu.hidePopover();
    else menu.remove();
  };
  closeDirectoryContextMenu = closeMenu;

  const buttons: HTMLButtonElement[] = [];
  for (const { label, action } of actions) {
    const button = document.createElement("button");
    button.type = "button";
    button.role = "menuitem";
    button.textContent = label;
    button.addEventListener("click", () => {
      closeMenu();
      action();
    });
    buttons.push(button);
  }

  menu.addEventListener("keydown", (keyboardEvent) => {
    if (keyboardEvent.key !== "ArrowDown" && keyboardEvent.key !== "ArrowUp") return;
    keyboardEvent.preventDefault();
    const currentIndex = buttons.indexOf(document.activeElement as HTMLButtonElement);
    const offset = keyboardEvent.key === "ArrowDown" ? 1 : -1;
    buttons[(currentIndex + offset + buttons.length) % buttons.length].focus();
  });
  menu.addEventListener("toggle", (toggleEvent) => {
    if (toggleEvent.newState !== "closed") return;
    menu.remove();
    if (restoreFocus && target.isConnected) target.focus({ preventScroll: true });
  });
  menu.append(...buttons);

  const targetBounds = target.getBoundingClientRect();
  const fromKeyboard = event.clientX === 0 && event.clientY === 0;
  menu.style.left = `${fromKeyboard ? targetBounds.left : event.clientX}px`;
  menu.style.top = `${fromKeyboard ? targetBounds.bottom : event.clientY}px`;
  document.body.append(menu);
  menu.showPopover();
  document.addEventListener("pointerdown", (pointerEvent) => {
    if (!(pointerEvent.target instanceof Node) || !menu.contains(pointerEvent.target)) closeMenu(false);
  }, { capture: true, signal: controller.signal });
  document.addEventListener("keydown", (keyboardEvent) => {
    if (keyboardEvent.key !== "Escape") return;
    keyboardEvent.preventDefault();
    keyboardEvent.stopPropagation();
    closeMenu();
  }, { capture: true, signal: controller.signal });
  const menuBounds = menu.getBoundingClientRect();
  menu.style.left = `${Math.max(8, Math.min(menuBounds.left, innerWidth - menuBounds.width - 8))}px`;
  menu.style.top = `${Math.max(8, Math.min(menuBounds.top, innerHeight - menuBounds.height - 8))}px`;
  buttons[0].focus();
}

async function openDirectoryEntry(
  path: string, _kind: DirectoryFileKind, viewer: ViewerElements, root?: string,
): Promise<void> {
  if (!root) return;
  await openItemInTab({ kind: "file", path: `${root.replace(/\/$/u, "")}/${path}` }, viewer, root);
}

function renderDirectoryMarkdown(file: Extract<DirectoryFileContent, { kind: "markdown" | "html" }>, viewer: ViewerElements, hash?: string): void {
  const { article, customCss } = createArticle(file.text, file.kind);
  viewer.setSidebar("outline", createTableOfContents(article));
  viewer.content.replaceChildren(article);
  const documentPath = `${viewer.directoryRootName!.replace(/\/$/u, "")}/${file.path}`;
  const imagesReady = prepareReaderImages(article, documentPath);
  viewer.setContentCount(file.kind === "html" ? article.textContent ?? "" : file.text);
  viewer.setPath(file.path);
  replaceCustomStyle(customCss);
  document.title = article.querySelector("h1")?.textContent?.trim() || file.path.split("/").at(-1) || "Markdown";
  resetLocationHash();
  dispatchEvent(new CustomEvent("linguamark:content-replaced"));
  trackDocumentRender(article, imagesReady);
  if (hash) {
    window.setTimeout(() => {
      article.querySelector(`#${CSS.escape(decodeURIComponentSafely(hash))}`)?.scrollIntoView();
    }, 0);
  }
}

function renderJson(file: Extract<DirectoryFileContent, { kind: "json" }>, viewer: ViewerElements): void {
  const article = createJsonArticle(file.text);
  ++diagramRenderSequence;
  viewer.content.replaceChildren(article);
  viewer.setSidebar("outline", undefined);
  viewer.setContentCount(file.text);
  viewer.setPath(file.path);
  replaceCustomStyle("");
  document.title = file.path.split("/").at(-1) || "JSON";
  documentRenderReady = Promise.resolve();
  resetLocationHash();
  dispatchEvent(new CustomEvent("linguamark:content-replaced"));
}

function renderPdf(file: Extract<DirectoryFileContent, { kind: "pdf" }>, viewer: ViewerElements, position?: PdfViewState): void {
  currentPdf = createPdfArticle(file.base64, position ?? (loadingTab === activeTab ? activeTab?.pdf : undefined));
  const { article, ready } = currentPdf;
  ++diagramRenderSequence;
  viewer.content.replaceChildren(article);
  viewer.setSidebar("outline", undefined);
  viewer.setContentCount("");
  viewer.setPath(file.path);
  replaceCustomStyle("");
  document.title = file.path.split("/").at(-1) || "PDF";
  documentRenderReady = ready;
  resetLocationHash();
  dispatchEvent(new CustomEvent("linguamark:content-replaced"));
}

function renderDirectoryImage(file: Extract<DirectoryFileContent, { kind: "image" }>, viewer: ViewerElements): void {
  diagramRenderSequence += 1;
  viewer.setSidebar("outline", undefined);
  const article = document.createElement("article");
  article.id = "write";
  article.className = "linguamark-directory-image-preview";
  article.dataset.linguamarkIgnore = "";
  const figure = document.createElement("figure");
  const image = document.createElement("img");
  image.src = file.dataUrl;
  image.alt = file.path.split("/").at(-1) ?? "图片";
  const caption = document.createElement("figcaption");
  caption.textContent = file.path;
  figure.append(image, caption);
  article.append(figure);
  viewer.content.replaceChildren(article);
  viewer.setContentCount("");
  viewer.setPath(file.path);
  replaceCustomStyle("");
  document.title = image.alt;
  documentRenderReady = prepareReaderImages(article, file.path);
  resetLocationHash();
  dispatchEvent(new CustomEvent("linguamark:content-replaced"));
}

function trackDocumentRender(article: HTMLElement, imagesReady: Promise<void> = Promise.resolve()): void {
  documentRenderReady = Promise.all([imagesReady, renderDiagrams(article), document.fonts.ready])
    .then(() => undefined)
    .catch((error: unknown) => {
      logWarn("content", "markdown.enhancements.failed", { errorName: errorName(error) });
    });
}

function prepareReaderImages(article: HTMLElement, documentPath: string): Promise<void> {
  return prepareDocumentImages(article, documentPath, async path => {
    if (!isRetainedArticle(article)) throw new Error("文档已关闭");
    const cached = directoryImageCache.get(path);
    if (cached) return cached;
    const target = await resolveLinkTarget(documentPath, path);
    if (!target || target.kind !== "file") throw new Error("图片访问未获授权");
    if (!isRetainedArticle(article)) throw new Error("文档已关闭");
    const file = await readFile(target.path);
    if (file.kind !== "image") throw new Error("引用的文件不是支持的图片格式");
    directoryImageCache.set(path, file.dataUrl);
    return file.dataUrl;
  }, () => isRetainedArticle(article));
}

function currentDirectoryPath(item: ViewerItem | undefined, root: string | undefined, sidebar: HTMLElement): string {
  if (item?.kind !== "file" || !root) return "";
  const prefix = `${root.replace(/\/$/u, "")}/`;
  if (!item.path.startsWith(prefix)) return "";
  const relative = item.path.slice(prefix.length);
  return [...sidebar.querySelectorAll<HTMLElement>("[data-directory-path]")]
    .some((element) => element.dataset.directoryPath === relative) ? relative : "";
}

function setActiveDirectoryPath(path: string, scope: ParentNode = document, reveal = true): void {
  let activeFile: HTMLButtonElement | undefined;
  for (const button of scope.querySelectorAll<HTMLButtonElement>(".linguamark-directory-file[data-directory-path]")) {
    const isActive = button.dataset.directoryPath === path;
    button.classList.toggle("is-active", isActive);
    if (isActive) {
      button.setAttribute("aria-current", "page");
      activeFile = button;
    } else {
      button.removeAttribute("aria-current");
    }
  }
  for (const button of scope.querySelectorAll<HTMLButtonElement>(".linguamark-directory-focus-button")) {
    button.disabled = !activeFile;
  }
  if (!activeFile || !reveal) return;
  for (let folder = activeFile.closest("details"); folder; folder = folder.parentElement?.closest("details") ?? null) {
    folder.open = true;
  }
  if (activeFile.isConnected) {
    activeFile.scrollIntoView({ block: "center", inline: "nearest" });
    activeFile.focus({ preventScroll: true });
  }
}

function resetLocationHash(): void {
  if (!location.hash) return;
  try {
    history.replaceState(null, "", location.href.slice(0, -location.hash.length));
  } catch {
    location.hash = "";
  }
}

function showDirectoryNotice(message: string): void {
  const existing = document.querySelector<HTMLElement>(".linguamark-directory-notice");
  if (existing?.textContent === message) return;
  const notice = existing ?? document.createElement("aside");
  notice.className = "linguamark-markdown-error linguamark-directory-notice";
  notice.dataset.linguamarkUi = "";
  notice.role = "status";
  notice.textContent = message;
  if (!existing) document.body.append(notice);
  if (isNativeMac) dispatchEvent(new Event("folio:directory-notice"));
}

function clearDirectoryNotice(): void {
  const notice = document.querySelector(".linguamark-directory-notice");
  if (!notice) return;
  notice.remove();
  if (isNativeMac) dispatchEvent(new Event("folio:directory-notice"));
}

function decodeURIComponentSafely(value: string): string {
  try {
    return decodeURIComponent(value);
  } catch {
    return value;
  }
}

function headingLevel(heading: HTMLHeadingElement): number {
  return Number.parseInt(heading.tagName.slice(1), 10);
}

function slugify(value: string): string {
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

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function errorName(error: unknown): string {
  return error instanceof Error ? error.name : "UnknownError";
}
