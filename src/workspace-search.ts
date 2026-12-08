import { readDirectory, readFile, type DirectoryTreeEntry } from "./platform.ts";
import { documentSearchPattern } from "./search.ts";

export function* markdownPaths(entries: DirectoryTreeEntry[]): Generator<string> {
  for (const entry of entries) {
    if (entry.type === "directory") yield* markdownPaths(entry.children ?? []);
    else if (entry.fileKind === "markdown") yield entry.path;
  }
}

export interface WorkspaceSearchResult {
  path: string;
  relative: string;
  excerpt?: string;
}

export async function searchWorkspace(
  root: string,
  query: string,
  renderSearchText: (source: string) => string,
  current: () => boolean,
  addResult: (result: WorkspaceSearchResult) => void,
): Promise<string> {
  query = query.trim();
  if (!query) return "请输入关键词";
  const pattern = documentSearchPattern(query);
  let skipped = 0;
  let count = 0;
  const tree = await readDirectory(root);
  const prefix = (tree.rootName ?? root).replace(/\/$/u, "");
  for (const relative of markdownPaths(tree.entries ?? [])) {
    if (!current()) break;
    const path = `${prefix}/${relative}`;
    const name = relative.split(/[\\/]/u).at(-1) ?? relative;
    let excerpt: string | undefined;
    try {
      const file = await readFile(path);
      if (!current()) break;
      if (file.kind !== "markdown") continue;
      const text = renderSearchText(file.text);
      const match = text.search(pattern);
      if (match >= 0) {
        excerpt = text.slice(Math.max(0, match - 40), match + query.length + 64).replace(/\s+/gu, " ").trim();
      }
    } catch {
      skipped++;
    }
    if (!current()) break;
    if (!excerpt && name.search(pattern) < 0) continue;
    addResult({ path, relative: relative || name, excerpt });
    if (++count === 100) break;
  }
  return `${count === 100 ? "显示前 100 项" : count ? `找到 ${count} 个文件` : "没有匹配文件"}${skipped ? `，${skipped} 个文件无法读取` : ""}`;
}

export function openWorkspaceSearch(
  root: string,
  renderSearchText: (source: string) => string,
  openResult: (path: string, query?: string) => Promise<void>,
): void {
  const dialog = document.createElement("dialog");
  dialog.className = "linguamark-folder-search";
  dialog.dataset.linguamarkUi = "";
  dialog.setAttribute("aria-label", "搜索文件夹");
  const form = document.createElement("form");
  const input = document.createElement("input");
  input.type = "search";
  input.placeholder = "搜索 Markdown 文件名和正文";
  input.setAttribute("aria-label", input.placeholder);
  input.autofocus = true;
  const submit = document.createElement("button");
  submit.textContent = "搜索";
  const cancel = document.createElement("button");
  cancel.type = "button";
  cancel.textContent = "关闭";
  cancel.addEventListener("click", () => dialog.close());
  const status = document.createElement("output");
  status.setAttribute("aria-live", "polite");
  const results = document.createElement("ul");
  form.append(input, submit, cancel);
  dialog.append(form, status, results);
  dialog.addEventListener("close", () => dialog.remove(), { once: true });

  let searchId = 0;
  form.addEventListener("submit", (event) => {
    event.preventDefault();
    void search();
  });

  async function search(): Promise<void> {
    const id = ++searchId;
    const query = input.value.trim();
    results.replaceChildren();
    status.textContent = query ? "正在搜索…" : "请输入关键词";
    const current = (): boolean => dialog.open && searchId === id;
    try {
      const summary = await searchWorkspace(root, query, renderSearchText, current, ({ path, relative, excerpt }) => {
        const row = document.createElement("li");
        const button = document.createElement("button");
        const label = document.createElement("strong");
        label.textContent = relative;
        button.append(label);
        if (excerpt) {
          const snippet = document.createElement("span");
          snippet.textContent = excerpt;
          button.append(snippet);
        }
        button.addEventListener("click", () => {
          dialog.close();
          void openResult(path, excerpt ? query : undefined);
        });
        row.append(button);
        results.append(row);
      });
      if (current()) status.textContent = summary;
    } catch {
      if (current()) status.textContent = "无法读取文件夹";
    }
  }
  document.body.append(dialog);
  dialog.showModal();
}
