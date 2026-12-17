export interface ChapterProgress {
  current: number;
  fraction: number;
  scrollable: boolean;
  minutes: number;
  offsets?: number[];
}

// Measure on reflow, not on each scroll. Indices match the outline returned by render().
export function observeChapters(article: HTMLElement, report: (state: ChapterProgress) => void) {
  const nodes = [...article.querySelectorAll("h1,h2,h3,h4,h5,h6")];
  const text = article.textContent ?? "";
  const cjk = /[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}]/gu;
  let characters = 0;
  for (const _ of text.matchAll(cjk)) characters++;
  let words = 0;
  for (const _ of text.replace(cjk, " ").matchAll(/\S+/g)) words++;
  const minutes = characters / 400 + words / 220;
  let positions: number[] = [];
  let previousRange = 0;
  let previousTop = 0;
  let dirty = true;
  let timer = 0;
  let last = "";
  let target = -1;
  function update() {
    timer = 0;
    if (!article.isConnected) return;
    const height = document.documentElement.scrollHeight;
    const range = Math.max(0, height - innerHeight);
    if (dirty && previousRange > 0 && range !== previousRange && Math.abs(scrollY - Math.min(range, previousTop)) < 2) {
      window.scrollTo(0, range * previousTop / previousRange);
    }
    const top = Math.min(range, Math.max(0, scrollY));
    previousRange = range;
    previousTop = top;
    const fraction = range ? top / range : 0;
    if (dirty) positions = nodes.map(node => node.getBoundingClientRect().top + scrollY);
    let low = 0, high = positions.length;
    while (low < high) {
      const mid = (low + high) >>> 1;
      if (positions[mid] <= top + 8) low = mid + 1;
      else high = mid;
    }
    let current = Math.max(0, low - 1);
    if (range > 0 && top >= range - 1) {
      current = target >= 0 && positions[target] >= range - 1 ? target : positions.length - 1;
    } else target = -1;
    const key = `${current}/${Math.round(fraction * 1000)}`;
    if (!dirty && key === last) return;
    last = key;
    const state: ChapterProgress = { current, fraction, minutes, scrollable: range > 1 };
    if (dirty) state.offsets = positions.map(y => Math.max(0, Math.min(1, y / Math.max(1, height))));
    dirty = false;
    report(state);
  }
  // WebKit can suspend animation frames while its window is occluded.
  function schedule() { if (!timer) timer = window.setTimeout(update, 32); }
  function measure() { dirty = true; schedule(); }
  const observer = new ResizeObserver(measure);
  observer.observe(article);
  addEventListener("resize", measure);
  addEventListener("scroll", schedule, { passive: true });
  schedule();
  return {
    measure,
    jump(node: Element) { target = nodes.indexOf(node); schedule(); },
    dispose() {
      clearTimeout(timer);
      observer.disconnect();
      removeEventListener("resize", measure);
      removeEventListener("scroll", schedule);
    }
  };
}
