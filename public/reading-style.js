// Shared by the reader and the editor. Never interpolate imported text into HTML.
const readingStyle = (() => {
  const applied = new WeakMap();
  function parse(css) {
    const clean = css.replace(/\/\*[\s\S]*?\*\//g, '').trim();
    // The normal reader can display remote document images. Themes must not
    // initiate requests, including through escaped function names or image-set.
    if (/(?:\\|@(?:import|font-face|namespace|charset)\b|(?:url|src|image|image-set|paint)\s*\()/i.test(css)) {
      throw Error('Use local styles only. Imports, resource URLs and CSS escapes are not supported.');
    }
    let depth = 0;
    const tokens = css.replace(/\/\*[\s\S]*?\*\/|"[^"\n]*"|'[^'\n]*'/g, '');
    for (const token of tokens) {
      if (token === '{') depth++;
      if (token === '}' && --depth < 0) break;
    }
    if (depth || /\/\*|["']/.test(tokens)) throw Error('Check closing braces, quotes and comments.');
    const sheet = new CSSStyleSheet();
    sheet.replaceSync(css);
    if (clean && !sheet.cssRules.length) throw Error('No valid CSS rules found.');
    return sheet;
  }
  function apply(doc, css) {
    if (applied.get(doc)?.css === css) return;
    const previous = applied.get(doc)?.node;
    let node;
    if (css) {
      try {
        parse(css);
        node = doc.createElement('style');
        node.textContent = css;
        doc.head.append(node);
      } catch { /* Invalid persisted styles fall back to the original reader. */ }
    }
    previous?.remove();
    applied.set(doc, { css, node });
  }
  return { parse, apply };
})();
