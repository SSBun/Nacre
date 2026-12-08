type ImageSources = { src?: string; srcset?: string };
type ImageElement = HTMLImageElement | HTMLSourceElement;
const sources = new WeakMap<ImageElement, ImageSources>();

// Keep document URLs inert until the reader has classified their protocol and path.
export function captureImageSources(root: ParentNode): Map<string, ImageSources> {
  const captured = new Map<string, ImageSources>();
  for (const element of root.querySelectorAll<ImageElement>("img, picture > source")) {
    element.removeAttribute("data-reader-image");
    const id = String(captured.size);
    captured.set(id, {
      src: element.getAttribute("src") ?? undefined,
      srcset: element.getAttribute("srcset") ?? undefined,
    });
    element.removeAttribute("src");
    element.removeAttribute("srcset");
    element.dataset.readerImage = id;
  }
  return captured;
}

export function restoreImageSources(root: ParentNode, captured: Map<string, ImageSources>): void {
  for (const element of root.querySelectorAll<ImageElement>("img[data-reader-image], picture > source[data-reader-image]")) {
    const original = captured.get(element.dataset.readerImage ?? "");
    element.removeAttribute("data-reader-image");
    if (original) sources.set(element, original);
  }
}

// Follow the srcset token boundaries, including commas inside data URLs.
function imageCandidates(value: string): { url: string; descriptor: string }[] {
  const result: { url: string; descriptor: string }[] = [];
  let index = 0;
  while (index < value.length) {
    while (/[\s,]/u.test(value[index] ?? "") && index < value.length) index++;
    const start = index;
    while (index < value.length && !/\s/u.test(value[index])) index++;
    let url = value.slice(start, index);
    if (!url) break;
    if (url.endsWith(",")) {
      result.push({ url: url.replace(/,+$/u, ""), descriptor: "" });
      continue;
    }
    const descriptorStart = index;
    while (index < value.length && value[index] !== ",") index++;
    const descriptor = value.slice(descriptorStart, index).trim();
    index++;
    if (!descriptor || /^(?:\d+w|(?:\d+(?:\.\d+)?|\.\d+)x)$/u.test(descriptor)) {
      result.push({ url, descriptor });
    }
  }
  return result;
}

export async function prepareDocumentImages(
  article: HTMLElement,
  documentPath: string,
  readLocalImage: (path: string) => Promise<string>,
  isCurrent: () => boolean,
): Promise<void> {
  const base = `file://${documentPath.split("/").map(encodeURIComponent).join("/")}`;
  const localReads = new Map<string, Promise<string>>();
  const resolve = async (reference: string): Promise<string> => {
    const value = reference.trim();
    if (!value || value.startsWith("#")) throw new Error("图片地址为空或不是图片资源");
    if (/^data:image\//iu.test(value)) return value;
    const url = new URL(value.startsWith("//") ? `https:${value}` : value, base);
    if (["https:", "http:"].includes(url.protocol)) {
      if (!url.hostname || url.username || url.password) throw new Error("图片网址无效");
      return url.href;
    }
    if (url.protocol !== "file:" || (url.hostname && url.hostname !== "localhost")) {
      throw new Error("不支持此图片地址协议");
    }
    const path = decodeURIComponent(url.pathname);
    if (path.includes("\0")) throw new Error("图片路径无效");
    if (!isCurrent()) throw new Error("文档已关闭");
    let pending = localReads.get(path);
    if (!pending) {
      pending = readLocalImage(path);
      localReads.set(path, pending);
    }
    return pending;
  };
  const resolveSet = async (value: string): Promise<string> => {
    const candidates = await Promise.all(imageCandidates(value).map(async candidate => {
      try {
        const url = await resolve(candidate.url);
        return `${url}${candidate.descriptor ? ` ${candidate.descriptor}` : ""}`;
      } catch {
        return "";
      }
    }));
    return candidates.filter(Boolean).join(", ");
  };

  await Promise.all([...article.querySelectorAll<HTMLImageElement>("img")].map(async image => {
    const original = sources.get(image) ?? { src: image.getAttribute("src") ?? undefined };
    const originallyHidden = image.hidden;
    let message: HTMLSpanElement | undefined;
    let settle = (): void => {};
    const ready = new Promise<void>(resolveReady => { settle = resolveReady; });
    const loaded = (): void => {
      settle();
      if (!isCurrent()) return;
      image.hidden = originallyHidden;
      message?.remove();
      message = undefined;
      image.classList.remove("linguamark-directory-image-loading");
      image.classList.toggle("folio-inline-image", image.naturalHeight <= 40
        && image.naturalWidth >= image.naturalHeight * 2);
    };
    const failed = (error: unknown): void => {
      settle();
      if (!isCurrent()) return;
      image.hidden = true;
      image.classList.remove("linguamark-directory-image-loading");
      if (!message) {
        message = document.createElement("span");
        message.className = "folio-image-error";
        message.setAttribute("role", "status");
        (image.closest("picture") ?? image).after(message);
      }
      const reason = error instanceof Error ? error.message : "无法读取或解码图片";
      message.textContent = `图片加载失败${image.alt ? `（${image.alt}）` : ""}：${reason}`;
      message.title = image.currentSrc || original.src || original.srcset || "";
    };
    // Responsive candidates can change after the initial render, including after an error.
    image.addEventListener("load", loaded);
    image.addEventListener("error", () => failed(new Error("网络请求失败或图片无法解码")));
    image.referrerPolicy = "no-referrer";
    image.removeAttribute("crossorigin");
    image.loading = "eager";
    image.classList.add("linguamark-directory-image-loading");
    try {
      const picture = image.parentElement?.tagName === "PICTURE" ? image.parentElement : undefined;
      let hasSource = false;
      for (const element of picture?.querySelectorAll<HTMLSourceElement>("source") ?? []) {
        const sourceSet = sources.get(element)?.srcset;
        if (!sourceSet) continue;
        const resolved = await resolveSet(sourceSet);
        if (!isCurrent()) return;
        if (resolved) { element.srcset = resolved; hasSource = true; }
      }
      const sourceSet = original.srcset ? await resolveSet(original.srcset) : "";
      if (!isCurrent()) return;
      if (sourceSet) { image.srcset = sourceSet; hasSource = true; }
      if (original.src) {
        try {
          const source = await resolve(original.src);
          if (!isCurrent()) return;
          image.src = source;
          hasSource = true;
        } catch (error) {
          if (!hasSource) throw error;
        }
      }
      if (!hasSource) throw new Error("图片没有可用地址，或本地访问未获授权");
      if (image.complete && image.naturalWidth > 0) loaded();
      await ready;
    } catch (error: unknown) {
      failed(error);
    }
  }));
}
